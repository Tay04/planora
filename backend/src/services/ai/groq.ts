import Groq from 'groq-sdk';
import { env } from '../../config/env.js';
import { ProviderError, RequestCancelledError } from './gemini.js';
import type { AiCallTelemetry, AiTextProvider } from './schemas.js';

/**
 * Fallback AI provider using the official `groq-sdk`.
 * Uses active `openai/gpt-oss-120b` (with automatic `openai/gpt-oss-20b` retry on 404/429),
 * enforces identical planning state & schema rules as Gemini, trims prompts for free-tier TPM,
 * and respects AbortSignal cancellation.
 */
export class GroqProvider implements AiTextProvider {
  readonly name: string;
  private readonly modelCandidates: string[];

  constructor(
    private readonly getApiKey: () => string | undefined = () => env.GROQ_API_KEY,
    private readonly timeoutMs = 25000,
    model = process.env.GROQ_MODEL?.trim() || 'openai/gpt-oss-120b',
  ) {
    this.name = `groq:${model}`;
    this.modelCandidates = Array.from(
      new Set([model, 'openai/gpt-oss-120b', 'openai/gpt-oss-20b']),
    );
  }

  async generateJson(
    systemPrompt: string,
    userPrompt: string,
    signal?: AbortSignal,
  ): Promise<string> {
    const res = await this.generateJsonWithTelemetry(
      systemPrompt,
      userPrompt,
      signal,
    );
    return res.text;
  }

  async generateJsonWithTelemetry(
    systemPrompt: string,
    userPrompt: string,
    signal?: AbortSignal,
  ): Promise<{ text: string; telemetry: AiCallTelemetry }> {
    if (signal?.aborted) {
      throw new RequestCancelledError();
    }

    const apiKey = this.getApiKey();
    if (!apiKey) {
      throw new ProviderError(this.name, 503, 'GROQ_API_KEY is not configured.');
    }

    const client = new Groq({ apiKey });
    const compactUserPrompt = userPrompt.slice(0, 6000);
    let lastError: ProviderError | null = null;

    for (const modelId of this.modelCandidates) {
      if (signal?.aborted) throw new RequestCancelledError();
      try {
        return await this._callModelStreaming(
          client,
          modelId,
          systemPrompt,
          compactUserPrompt,
          signal,
        );
      } catch (err) {
        if (err instanceof RequestCancelledError) throw err;
        const msg = err instanceof Error ? err.message : 'Groq API request failed.';
        const status = _extractGroqStatus(err, msg);
        const pErr = new ProviderError(`groq:${modelId}`, status, msg);
        lastError = pErr;
        if (status !== 404 && status !== 429) {
          throw pErr;
        }
        console.warn(`[Planora AI] Groq model "${modelId}" failed (${status}), trying next active candidate...`);
      }
    }

    throw lastError ?? new ProviderError(this.name, 502, 'Groq API request failed.');
  }

  private async _callModelStreaming(
    client: Groq,
    modelId: string,
    systemPrompt: string,
    userPrompt: string,
    signal?: AbortSignal,
  ): Promise<{ text: string; telemetry: AiCallTelemetry }> {
    const startedAt = Date.now();
    let timer: NodeJS.Timeout | undefined;
    let onAbort: (() => void) | undefined;

    const runStream = async (): Promise<{
      text: string;
      timeToFirstTokenMs: number;
    }> => {
      const stream = await client.chat.completions.create(
        {
          model: modelId,
          temperature: 0.3,
          stream: true,
          response_format: { type: 'json_object' },
          messages: [
            { role: 'system', content: systemPrompt },
            { role: 'user', content: userPrompt },
          ],
        },
        { signal },
      );
      let firstTokenAt: number | null = null;
      const chunks: string[] = [];
      for await (const chunk of stream) {
        if (signal?.aborted) {
          throw new RequestCancelledError();
        }
        const delta = chunk.choices[0]?.delta?.content ?? '';
        if (delta.length > 0) {
          if (firstTokenAt === null) {
            firstTokenAt = Date.now();
          }
          chunks.push(delta);
        }
      }
      const text = chunks.join('').trim();
      if (!text) {
        throw new ProviderError(
          `groq:${modelId}`,
          502,
          `Groq (${modelId}) returned an empty response.`,
        );
      }
      return {
        text,
        timeToFirstTokenMs: Math.max(0, (firstTokenAt ?? Date.now()) - startedAt),
      };
    };

    try {
      const { text, timeToFirstTokenMs } = await Promise.race([
        runStream(),
        new Promise<never>((_, reject) => {
          timer = setTimeout(
            () =>
              reject(
                new ProviderError(
                  `groq:${modelId}`,
                  504,
                  `Groq (${modelId}) request timed out after ${this.timeoutMs}ms.`,
                ),
              ),
            this.timeoutMs,
          );
          if (signal) {
            onAbort = () => reject(new RequestCancelledError());
            signal.addEventListener('abort', onAbort, { once: true });
          }
        }),
      ]);

      return {
        text,
        telemetry: {
          provider: 'groq',
          model: modelId,
          timeToFirstTokenMs,
          generationTimeMs: Math.max(0, Date.now() - startedAt),
        },
      };
    } catch (err) {
      if (err instanceof RequestCancelledError || err instanceof ProviderError) {
        throw err;
      }
      if (signal?.aborted) {
        throw new RequestCancelledError();
      }
      throw err;
    } finally {
      if (timer) clearTimeout(timer);
      if (signal && onAbort) signal.removeEventListener('abort', onAbort);
    }
  }
}

function _extractGroqStatus(err: unknown, msg: string): number {
  if (typeof err === 'object' && err !== null) {
    const s = (err as { status?: unknown }).status;
    if (typeof s === 'number') return s;
  }
  if (msg.includes('404') || msg.includes('model_not_found')) return 404;
  if (msg.includes('429')) return 429;
  return 502;
}
