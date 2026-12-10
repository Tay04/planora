import { GoogleGenAI } from '@google/genai';
import { env } from '../../config/env.js';
import type { AiTextProvider } from './schemas.js';

export class ProviderError extends Error {
  constructor(
    public readonly provider: string,
    public readonly statusCode: number,
    message: string,
  ) {
    super(message);
    this.name = 'ProviderError';
  }
}

export class RequestCancelledError extends Error {
  constructor(message = 'Itinerary generation was cancelled by the user.') {
    super(message);
    this.name = 'RequestCancelledError';
  }
}

/**
 * Primary AI provider using the official `@google/genai` SDK.
 * Uses active `gemini-3.5-flash-lite` (with automatic `gemini-flash-latest` retry on 404),
 * strict JSON response mode, 30-second timeout for multi-day itineraries, and AbortSignal cancellation.
 */
export class GeminiProvider implements AiTextProvider {
  readonly name: string;
  private readonly modelCandidates: string[];

  constructor(
    private readonly getApiKey: () => string | undefined = () => env.GEMINI_API_KEY,
    private readonly timeoutMs = 30000,
    model = process.env.GEMINI_MODEL?.trim() || 'gemini-3.5-flash-lite',
  ) {
    this.name = model;
    this.modelCandidates = Array.from(
      new Set([
        model,
        'gemini-3.5-flash-lite',
        'gemini-3.5-flash',
        'gemini-flash-latest',
      ]),
    );
  }

  async generateJson(
    systemPrompt: string,
    userPrompt: string,
    signal?: AbortSignal,
  ): Promise<string> {
    if (signal?.aborted) {
      throw new RequestCancelledError();
    }

    const apiKey = this.getApiKey();
    if (!apiKey) {
      throw new ProviderError(this.name, 503, 'GEMINI_API_KEY is not configured.');
    }

    const ai = new GoogleGenAI({ apiKey });
    let lastError: ProviderError | null = null;

    for (const modelId of this.modelCandidates) {
      if (signal?.aborted) throw new RequestCancelledError();
      try {
        return await this._callModel(ai, modelId, systemPrompt, userPrompt, signal);
      } catch (err) {
        if (err instanceof RequestCancelledError) throw err;
        const pErr =
          err instanceof ProviderError
            ? err
            : new ProviderError(
                modelId,
                _extractStatusCode(err),
                err instanceof Error ? err.message : 'Gemini API request failed.',
              );
        lastError = pErr;
        // Try next active Gemini model candidate on 404 (retired), 503 (high demand), or 429 (quota)
        if (
          pErr.statusCode !== 404 &&
          pErr.statusCode !== 503 &&
          pErr.statusCode !== 429
        ) {
          throw pErr;
        }
        console.warn(
          `[Planora AI] Gemini model "${modelId}" returned ${pErr.statusCode}, trying next active candidate...`,
        );
      }
    }

    throw lastError ?? new ProviderError(this.name, 502, 'Gemini request failed.');
  }

  /**
   * Multimodal Gemini Vision JSON generation for Receipt OCR (`AI Log`)
   * and Photo Menu/Sign Translation (`Photo Translate`).
   */
  async generateJsonFromImage(params: {
    systemPrompt: string;
    userPrompt: string;
    imageBase64: string;
    mimeType: string;
    signal?: AbortSignal;
  }): Promise<string> {
    if (params.signal?.aborted) {
      throw new RequestCancelledError();
    }

    const apiKey = this.getApiKey();
    if (!apiKey) {
      throw new ProviderError(this.name, 503, 'GEMINI_API_KEY is not configured.');
    }

    const ai = new GoogleGenAI({ apiKey });
    let lastError: ProviderError | null = null;

    for (const modelId of this.modelCandidates) {
      if (params.signal?.aborted) throw new RequestCancelledError();
      try {
        return await this._callVisionModel(
          ai,
          modelId,
          params.systemPrompt,
          params.userPrompt,
          params.imageBase64,
          params.mimeType,
          params.signal,
        );
      } catch (err) {
        if (err instanceof RequestCancelledError) throw err;
        const pErr =
          err instanceof ProviderError
            ? err
            : new ProviderError(
                modelId,
                _extractStatusCode(err),
                err instanceof Error ? err.message : 'Gemini Vision request failed.',
              );
        lastError = pErr;
        if (
          pErr.statusCode !== 404 &&
          pErr.statusCode !== 503 &&
          pErr.statusCode !== 429
        ) {
          throw pErr;
        }
        console.warn(
          `[Planora AI Vision] Gemini model "${modelId}" returned ${pErr.statusCode}, trying next active candidate...`,
        );
      }
    }

    throw lastError ?? new ProviderError(this.name, 502, 'Gemini Vision request failed.');
  }

  private async _callVisionModel(
    ai: GoogleGenAI,
    modelId: string,
    systemPrompt: string,
    userPrompt: string,
    imageBase64: string,
    mimeType: string,
    signal?: AbortSignal,
  ): Promise<string> {
    let timer: NodeJS.Timeout | undefined;
    let onAbort: (() => void) | undefined;

    try {
      const response = await Promise.race([
        ai.models.generateContent({
          model: modelId,
          contents: [
            {
              role: 'user',
              parts: [
                { text: userPrompt },
                {
                  inlineData: {
                    data: imageBase64,
                    mimeType,
                  },
                },
              ],
            },
          ],
          config: {
            systemInstruction: systemPrompt,
            responseMimeType: 'application/json',
            temperature: 0.2,
          },
        }),
        new Promise<never>((_, reject) => {
          timer = setTimeout(
            () =>
              reject(
                new ProviderError(
                  modelId,
                  504,
                  `Gemini Vision (${modelId}) timed out after ${this.timeoutMs}ms.`,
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

      const text = response.text?.trim();
      if (!text) {
        throw new ProviderError(modelId, 502, `Gemini Vision (${modelId}) returned an empty response.`);
      }
      return text;
    } finally {
      if (timer) clearTimeout(timer);
      if (signal && onAbort) signal.removeEventListener('abort', onAbort);
    }
  }

  private async _callModel(
    ai: GoogleGenAI,
    modelId: string,
    systemPrompt: string,
    userPrompt: string,
    signal?: AbortSignal,
  ): Promise<string> {
    let timer: NodeJS.Timeout | undefined;
    let onAbort: (() => void) | undefined;

    try {
      const response = await Promise.race([
        ai.models.generateContent({
          model: modelId,
          contents: userPrompt,
          config: {
            systemInstruction: systemPrompt,
            responseMimeType: 'application/json',
            temperature: 0.35,
          },
        }),
        new Promise<never>((_, reject) => {
          timer = setTimeout(
            () => reject(new ProviderError(modelId, 504, `Gemini (${modelId}) request timed out after ${this.timeoutMs}ms.`)),
            this.timeoutMs,
          );
          if (signal) {
            onAbort = () => reject(new RequestCancelledError());
            signal.addEventListener('abort', onAbort, { once: true });
          }
        }),
      ]);

      const text = response.text?.trim();
      if (!text) {
        throw new ProviderError(modelId, 502, `Gemini (${modelId}) returned an empty response.`);
      }
      return text;
    } finally {
      if (timer) clearTimeout(timer);
      if (signal && onAbort) signal.removeEventListener('abort', onAbort);
    }
  }
}

function _extractStatusCode(err: unknown): number {
  if (typeof err === 'object' && err !== null) {
    const maybeStatus =
      (err as { status?: unknown; statusCode?: unknown }).status ??
      (err as { statusCode?: unknown }).statusCode;
    if (typeof maybeStatus === 'number') return maybeStatus;
  }
  const msg = err instanceof Error ? err.message : String(err);
  if (msg.includes('404') || msg.includes('NOT_FOUND')) return 404;
  if (msg.includes('503') || msg.includes('UNAVAILABLE')) return 503;
  if (msg.includes('429') || msg.toLowerCase().includes('quota')) return 429;
  return 502;
}
