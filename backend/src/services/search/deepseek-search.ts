import { env } from '../../config/env.js';
import { TtlLruCache } from '../../utils/ttlCache.js';
import type { FetchLike } from '../geo/geoapify.js';

const MINUTE_MS = 60 * 1000;

export type DeepSeekErrorCode =
  | 'INVALID_REQUEST'
  | 'INVALID_API_KEY'
  | 'INSUFFICIENT_BALANCE'
  | 'REQUEST_REJECTED'
  | 'PAGE_CONTENT_UNAVAILABLE'
  | 'RATE_LIMIT_EXCEEDED'
  | 'SERVER_ERROR'
  | 'TIMEOUT'
  | 'DAILY_LIMIT_EXCEEDED'
  | 'SPENDING_LIMIT_EXCEEDED'
  | 'SEARCH_DISABLED'
  | 'CANCELLED'
  | 'NETWORK_ERROR';

export class DeepSeekApiError extends Error {
  constructor(
    public readonly statusCode: number,
    public readonly code: DeepSeekErrorCode,
    message: string,
    public readonly retryable = false,
  ) {
    super(message);
    this.name = 'DeepSeekApiError';
  }
}

export interface DeepSeekSearchResult {
  title: string;
  url: string;
  snippet: string;
  summary: string;
  content: string;
  site_name: string;
  date: string | null;
  authority: number | null;
  rerank_score: number | null;
}

export interface DeepSeekSearchResponse {
  query: string;
  results: DeepSeekSearchResult[];
  statusCode: number;
  durationMs: number;
  cacheHit?: boolean;
  deduplicated?: boolean;
}

export interface DeepSeekFetchResponse {
  url: string;
  title: string;
  content: string;
  statusCode: number;
  durationMs: number;
  cacheHit?: boolean;
  deduplicated?: boolean;
}

export interface DeepSeekBalanceInfo {
  currency: string;
  totalBalance: number;
  grantedBalance: number;
  toppedUpBalance: number;
}

export interface DeepSeekBalanceResponse {
  isAvailable: boolean;
  balances: DeepSeekBalanceInfo[];
}

export interface DeepSeekUsageStats {
  dateUtc: string;
  searchCount: number;
  fetchCount: number;
  estimatedCostUsd: number;
  balanceExhausted: boolean;
}

export interface DeepSeekSearchServiceOptions {
  apiKeyProvider?: () => string | undefined;
  baseUrl?: string;
  enabled?: boolean;
  maxResults?: number;
  maxConcurrency?: number;
  timeoutMs?: number;
  /** Independent timeout for optional DeepSeek Fetch calls (defaults to env.FETCH_TIMEOUT_MS). */
  fetchTimeoutMs?: number;
  dailySearchLimit?: number;
  dailyFetchLimit?: number;
  maxCostUsd?: number;
  estimatedSearchCostUsd?: number;
  estimatedFetchCostUsd?: number;
  fetchFn?: FetchLike;
  maxRetries?: number;
  /** Independent retry count for optional DeepSeek Fetch calls (defaults to 0 to fail fast). */
  fetchMaxRetries?: number;
  retryBaseDelayMs?: number;
  /** Enable in-memory search/fetch response caching and in-flight deduplication (default true). */
  cacheEnabled?: boolean;
}

/**
 * Validates that a URL is a safe public HTTP/HTTPS URL suitable for DeepSeek Fetch API.
 * Rejects non-HTTP(S) schemes, embedded credentials, localhost, link-local, and RFC1918/private hosts.
 */
export function validateSafePublicHttpUrl(rawUrl: string): URL {
  const trimmed = rawUrl.trim();
  if (!trimmed || trimmed.length > 8192) {
    throw new DeepSeekApiError(
      400,
      'INVALID_REQUEST',
      'URL must be between 1 and 8192 characters.',
      false,
    );
  }

  let parsed: URL;
  try {
    parsed = new URL(trimmed);
  } catch {
    throw new DeepSeekApiError(
      400,
      'INVALID_REQUEST',
      'URL is not a valid HTTP or HTTPS address.',
      false,
    );
  }

  if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
    throw new DeepSeekApiError(
      400,
      'INVALID_REQUEST',
      'Only http:// and https:// URLs are permitted.',
      false,
    );
  }

  if (parsed.username || parsed.password) {
    throw new DeepSeekApiError(
      400,
      'INVALID_REQUEST',
      'URLs containing embedded credentials are not permitted.',
      false,
    );
  }

  const host = parsed.hostname.toLowerCase().replace(/^\[|\]$/g, '');
  if (!host || _isPrivateOrReservedHost(host)) {
    throw new DeepSeekApiError(
      400,
      'INVALID_REQUEST',
      'Private, loopback, and internal network URLs are not permitted.',
      false,
    );
  }

  return parsed;
}

function _isPrivateOrReservedHost(host: string): boolean {
  if (
    host === 'localhost' ||
    host === '0.0.0.0' ||
    host === '::' ||
    host === '::1' ||
    host.endsWith('.local') ||
    host.endsWith('.localhost') ||
    host.endsWith('.internal') ||
    host.endsWith('.lan')
  ) {
    return true;
  }

  // IPv6 unique local (fc00::/7), link-local (fe80::/10), IPv4-mapped (::ffff:)
  if (host.includes(':')) {
    if (
      host.startsWith('fc') ||
      host.startsWith('fd') ||
      host.startsWith('fe8') ||
      host.startsWith('fe9') ||
      host.startsWith('fea') ||
      host.startsWith('feb') ||
      host.startsWith('::ffff:127.') ||
      host.startsWith('::ffff:10.') ||
      host.startsWith('::ffff:192.168.') ||
      host.startsWith('::ffff:169.254.')
    ) {
      return true;
    }
    return false;
  }

  // IPv4 private / loopback / link-local / CGNAT / metadata ranges
  const ipv4 = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/.exec(host);
  if (ipv4) {
    const a = Number(ipv4[1]);
    const b = Number(ipv4[2]);
    if (a === 0 || a === 10 || a === 127) return true;
    if (a === 169 && b === 254) return true; // AWS/GCP metadata & link-local
    if (a === 172 && b >= 16 && b <= 31) return true;
    if (a === 192 && b === 168) return true;
    if (a === 100 && b >= 64 && b <= 127) return true; // CGNAT
  }

  // Require a dot in public hostnames (rejects bare intranet names like "redis" or "db")
  if (!host.includes('.')) {
    return true;
  }

  return false;
}

class AsyncConcurrencyQueue {
  private active = 0;
  private readonly waiters: Array<{
    resolve: () => void;
    reject: (err: unknown) => void;
    signal?: AbortSignal;
    onAbort?: () => void;
  }> = [];

  constructor(private readonly maxConcurrency: number) {}

  async run<T>(task: () => Promise<T>, signal?: AbortSignal): Promise<T> {
    if (signal?.aborted) {
      throw new DeepSeekApiError(499, 'CANCELLED', 'Search request cancelled.', false);
    }

    if (this.active >= this.maxConcurrency) {
      await new Promise<void>((resolve, reject) => {
        const entry: {
          resolve: () => void;
          reject: (err: unknown) => void;
          signal?: AbortSignal;
          onAbort?: () => void;
        } = { resolve, reject, signal };

        if (signal) {
          const onAbort = () => {
            const idx = this.waiters.indexOf(entry);
            if (idx >= 0) this.waiters.splice(idx, 1);
            reject(
              new DeepSeekApiError(499, 'CANCELLED', 'Search request cancelled.', false),
            );
          };
          entry.onAbort = onAbort;
          signal.addEventListener('abort', onAbort, { once: true });
        }

        this.waiters.push(entry);
      });
    }

    this.active++;
    try {
      return await task();
    } finally {
      this.active--;
      const next = this.waiters.shift();
      if (next) {
        if (next.signal && next.onAbort) {
          next.signal.removeEventListener('abort', next.onAbort);
        }
        next.resolve();
      }
    }
  }
}

/**
 * Official DeepSeek Search & Fetch REST API client:
 * - POST https://api.deepseek.com/v1/tools/search
 * - POST https://api.deepseek.com/v1/tools/fetch
 * - GET  https://api.deepseek.com/user/balance
 *
 * Includes concurrency queueing, AbortSignal propagation, timeout, bounded retry
 * for transient errors only, daily quota & cost caps, and automatic circuit-breaker
 * protection on HTTP 402 Insufficient Balance.
 */
export class DeepSeekSearchService {
  private readonly apiKeyProvider: () => string | undefined;
  private readonly baseUrl: string;
  private readonly enabled: boolean;
  private readonly defaultMaxResults: number;
  private readonly timeoutMs: number;
  private readonly fetchTimeoutMs: number;
  private readonly dailySearchLimit: number;
  private readonly dailyFetchLimit: number;
  private readonly maxCostUsd: number;
  private readonly estimatedSearchCostUsd: number;
  private readonly estimatedFetchCostUsd: number;
  private readonly fetchFn: FetchLike;
  private readonly maxRetries: number;
  private readonly fetchMaxRetries: number;
  private readonly retryBaseDelayMs: number;
  private readonly cacheEnabled: boolean;
  private readonly queue: AsyncConcurrencyQueue;
  private readonly searchCache = new TtlLruCache<DeepSeekSearchResponse>(
    10 * MINUTE_MS,
    400,
  );
  private readonly fetchCache = new TtlLruCache<DeepSeekFetchResponse>(
    15 * MINUTE_MS,
    300,
  );
  private readonly inFlightSearch = new Map<
    string,
    Promise<DeepSeekSearchResponse>
  >();
  private readonly inFlightFetch = new Map<
    string,
    Promise<DeepSeekFetchResponse>
  >();

  private usageDateUtc = _todayUtc();
  private searchCount = 0;
  private fetchCount = 0;
  private estimatedCostUsd = 0;
  private balanceExhausted = false;

  constructor(options: DeepSeekSearchServiceOptions = {}) {
    this.apiKeyProvider =
      options.apiKeyProvider ?? (() => env.DEEPSEEK_API_KEY);
    this.baseUrl = (options.baseUrl ?? env.DEEPSEEK_BASE_URL).replace(/\/$/, '');
    this.enabled = options.enabled ?? env.DEEPSEEK_SEARCH_ENABLED;
    this.defaultMaxResults = options.maxResults ?? env.SEARCH_MAX_RESULTS;
    this.timeoutMs = options.timeoutMs ?? env.SEARCH_TIMEOUT_MS;
    this.fetchTimeoutMs =
      options.fetchTimeoutMs ??
      Math.min(this.timeoutMs, env.FETCH_TIMEOUT_MS);
    this.dailySearchLimit = options.dailySearchLimit ?? env.SEARCH_DAILY_LIMIT;
    this.dailyFetchLimit = options.dailyFetchLimit ?? env.FETCH_DAILY_LIMIT;
    this.maxCostUsd = options.maxCostUsd ?? env.SEARCH_MAX_COST_USD;
    // Conservative cost estimates per request for local spending-cap guardrail
    this.estimatedSearchCostUsd = options.estimatedSearchCostUsd ?? 0.002;
    this.estimatedFetchCostUsd = options.estimatedFetchCostUsd ?? 0.001;
    this.fetchFn = options.fetchFn ?? ((input, init) => fetch(input, init));
    this.maxRetries = options.maxRetries ?? 2;
    this.fetchMaxRetries = options.fetchMaxRetries ?? 0;
    this.retryBaseDelayMs = options.retryBaseDelayMs ?? 350;
    this.cacheEnabled = options.cacheEnabled ?? true;
    this.queue = new AsyncConcurrencyQueue(
      Math.max(1, options.maxConcurrency ?? env.SEARCH_MAX_CONCURRENCY),
    );
  }

  get isConfigured(): boolean {
    return this.enabled && Boolean(this.apiKeyProvider()?.trim());
  }

  getUsageStats(): DeepSeekUsageStats {
    this._rollDailyWindowIfNeeded();
    return {
      dateUtc: this.usageDateUtc,
      searchCount: this.searchCount,
      fetchCount: this.fetchCount,
      estimatedCostUsd: Math.round(this.estimatedCostUsd * 10000) / 10000,
      balanceExhausted: this.balanceExhausted,
    };
  }

  resetBalanceCircuitBreaker(): void {
    this.balanceExhausted = false;
  }

  /**
   * Calls GET /user/balance to inspect available DeepSeek credit without triggering top-ups.
   */
  async checkBalance(signal?: AbortSignal): Promise<DeepSeekBalanceResponse> {
    const apiKey = this._requireApiKey();
    const { res, text } = await this._rawRequest(
      `${this.baseUrl}/user/balance`,
      {
        method: 'GET',
        headers: {
          Authorization: `Bearer ${apiKey}`,
          Accept: 'application/json',
        },
      },
      signal,
    );

    if (!res.ok) {
      throw this._classifyHttpError(res.status, text, 'balance');
    }

    let parsed: {
      is_available?: boolean;
      balance_infos?: Array<{
        currency?: string;
        total_balance?: string | number;
        granted_balance?: string | number;
        topped_up_balance?: string | number;
      }>;
    };
    try {
      parsed = JSON.parse(text) as typeof parsed;
    } catch {
      throw new DeepSeekApiError(
        500,
        'SERVER_ERROR',
        'Invalid JSON returned by DeepSeek balance endpoint.',
        true,
      );
    }

    const balances: DeepSeekBalanceInfo[] = (parsed.balance_infos ?? []).map(
      (b) => ({
        currency: String(b.currency ?? 'USD'),
        totalBalance: Number(b.total_balance ?? 0) || 0,
        grantedBalance: Number(b.granted_balance ?? 0) || 0,
        toppedUpBalance: Number(b.topped_up_balance ?? 0) || 0,
      }),
    );

    const isAvailable = parsed.is_available === true;
    const anyPositive = balances.some((b) => b.totalBalance > 0);
    if (!isAvailable || (balances.length > 0 && !anyPositive)) {
      this.balanceExhausted = true;
    } else {
      this.balanceExhausted = false;
    }

    return { isAvailable, balances };
  }

  /**
   * Calls official POST /v1/tools/search with `need_content: true` by default.
   */
  async search(params: {
    query: string;
    count?: number;
    needContent?: boolean;
    oriQuestion?: string;
    signal?: AbortSignal;
  }): Promise<DeepSeekSearchResponse> {
    const query = params.query.trim();
    if (!query || query.length > 10_000) {
      throw new DeepSeekApiError(
        400,
        'INVALID_REQUEST',
        'Search query must be between 1 and 10,000 characters.',
        false,
      );
    }

    const apiKey = this._requireApiKey();
    this._guardQuotaAndBalance('search');

    const count = Math.min(
      Math.max(1, Math.round(params.count ?? this.defaultMaxResults)),
      50,
    );
    const needContent = params.needContent ?? true;
    const cacheKey = `${query.toLowerCase()}|${count}|${needContent ? '1' : '0'}`;

    if (this.cacheEnabled) {
      const cached = this.searchCache.get(cacheKey);
      if (cached) {
        return {
          ...cached,
          durationMs: 0,
          cacheHit: true,
          deduplicated: false,
        };
      }
      const existing = this.inFlightSearch.get(cacheKey);
      if (existing) {
        const res = await existing;
        return {
          ...res,
          durationMs: 0,
          cacheHit: true,
          deduplicated: true,
        };
      }
    }

    const work = this.queue.run(async () => {
      this._guardQuotaAndBalance('search');
      const startedAt = Date.now();
      const body: Record<string, unknown> = {
        query,
        count,
        need_content: needContent,
      };
      if (params.oriQuestion?.trim()) {
        body.ori_question = params.oriQuestion.trim().slice(0, 1000);
      }

      const { res, text } = await this._requestWithBoundedRetry(
        `${this.baseUrl}/v1/tools/search`,
        {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${apiKey}`,
            'Content-Type': 'application/json',
            Accept: 'application/json',
          },
          body: JSON.stringify(body),
        },
        'search',
        params.signal,
      );

      this.searchCount++;
      this.estimatedCostUsd += this.estimatedSearchCostUsd;

      let json: { results?: Array<Record<string, unknown>> };
      try {
        json = JSON.parse(text) as { results?: Array<Record<string, unknown>> };
      } catch {
        throw new DeepSeekApiError(
          500,
          'SERVER_ERROR',
          'DeepSeek Search API returned malformed JSON.',
          true,
        );
      }

      const rawResults = Array.isArray(json.results) ? json.results : [];
      const results: DeepSeekSearchResult[] = [];
      for (const item of rawResults) {
        const url = typeof item.url === 'string' ? item.url.trim() : '';
        if (!url) continue;
        // Skip non-HTTP(S) or unsafe URLs before downstream consumers ever touch them
        try {
          validateSafePublicHttpUrl(url);
        } catch {
          continue;
        }
        results.push({
          title: typeof item.title === 'string' ? item.title.trim() : '',
          url,
          snippet: typeof item.snippet === 'string' ? item.snippet.trim() : '',
          summary: typeof item.summary === 'string' ? item.summary.trim() : '',
          content: typeof item.content === 'string' ? item.content.trim() : '',
          site_name:
            typeof item.site_name === 'string' ? item.site_name.trim() : '',
          date:
            typeof item.date === 'string' && item.date.trim().length > 0
              ? item.date.trim()
              : null,
          authority:
            typeof item.authority === 'number' && Number.isFinite(item.authority)
              ? item.authority
              : null,
          rerank_score:
            typeof item.rerank_score === 'number' &&
            Number.isFinite(item.rerank_score)
              ? item.rerank_score
              : null,
        });
      }

      const durationMs = Date.now() - startedAt;
      console.log('[DeepSeekSearch]', {
        query,
        httpStatus: res.status,
        resultCount: results.length,
        durationMs,
      });

      const response: DeepSeekSearchResponse = {
        query,
        results,
        statusCode: res.status,
        durationMs,
        cacheHit: false,
        deduplicated: false,
      };
      if (this.cacheEnabled && results.length > 0) {
        this.searchCache.set(cacheKey, response);
      }
      return response;
    }, params.signal);

    if (this.cacheEnabled) {
      this.inFlightSearch.set(cacheKey, work);
      try {
        return await work;
      } finally {
        if (this.inFlightSearch.get(cacheKey) === work) {
          this.inFlightSearch.delete(cacheKey);
        }
      }
    }

    return work;
  }

  /**
   * Calls official POST /v1/tools/fetch for a single validated URL obtained from Search API.
   * Uses an independent shorter timeout (`fetchTimeoutMs`) and fail-fast retry policy so a
   * slow webpage never stalls other places or blocks AI responses.
   */
  async fetchPage(params: {
    url: string;
    signal?: AbortSignal;
    timeoutMs?: number;
  }): Promise<DeepSeekFetchResponse> {
    const validatedUrl = validateSafePublicHttpUrl(params.url).toString();
    const apiKey = this._requireApiKey();
    this._guardQuotaAndBalance('fetch');

    if (this.cacheEnabled) {
      const cached = this.fetchCache.get(validatedUrl);
      if (cached) {
        return {
          ...cached,
          durationMs: 0,
          cacheHit: true,
          deduplicated: false,
        };
      }
      const existing = this.inFlightFetch.get(validatedUrl);
      if (existing) {
        const res = await existing;
        return {
          ...res,
          durationMs: 0,
          cacheHit: true,
          deduplicated: true,
        };
      }
    }

    const effectiveFetchTimeoutMs = Math.max(
      500,
      params.timeoutMs ?? this.fetchTimeoutMs,
    );

    const work = this.queue.run(async () => {
      this._guardQuotaAndBalance('fetch');
      const startedAt = Date.now();

      const { res, text } = await this._requestWithBoundedRetry(
        `${this.baseUrl}/v1/tools/fetch`,
        {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${apiKey}`,
            'Content-Type': 'application/json',
            Accept: 'application/json',
          },
          body: JSON.stringify({ url: validatedUrl }),
        },
        'fetch',
        params.signal,
        effectiveFetchTimeoutMs,
      );

      this.fetchCount++;
      this.estimatedCostUsd += this.estimatedFetchCostUsd;

      let json: { title?: unknown; content?: unknown };
      try {
        json = JSON.parse(text) as { title?: unknown; content?: unknown };
      } catch {
        throw new DeepSeekApiError(
          500,
          'SERVER_ERROR',
          'DeepSeek Fetch API returned malformed JSON.',
          true,
        );
      }

      const title = typeof json.title === 'string' ? json.title.trim() : '';
      const content =
        typeof json.content === 'string' ? json.content.trim() : '';
      const durationMs = Date.now() - startedAt;

      console.log('[DeepSeekFetch]', {
        url: validatedUrl,
        httpStatus: res.status,
        contentLength: content.length,
        durationMs,
        timeoutMs: effectiveFetchTimeoutMs,
      });

      const response: DeepSeekFetchResponse = {
        url: validatedUrl,
        title,
        content,
        statusCode: res.status,
        durationMs,
        cacheHit: false,
        deduplicated: false,
      };
      if (this.cacheEnabled && content.length > 0) {
        this.fetchCache.set(validatedUrl, response);
      }
      return response;
    }, params.signal);

    if (this.cacheEnabled) {
      this.inFlightFetch.set(validatedUrl, work);
      try {
        return await work;
      } finally {
        if (this.inFlightFetch.get(validatedUrl) === work) {
          this.inFlightFetch.delete(validatedUrl);
        }
      }
    }

    return work;
  }

  private _requireApiKey(): string {
    if (!this.enabled) {
      throw new DeepSeekApiError(
        503,
        'SEARCH_DISABLED',
        'DeepSeek Web Search is disabled by configuration.',
        false,
      );
    }
    const key = this.apiKeyProvider()?.trim();
    if (!key) {
      throw new DeepSeekApiError(
        401,
        'INVALID_API_KEY',
        'DEEPSEEK_API_KEY is not configured on the backend server.',
        false,
      );
    }
    return key;
  }

  private _rollDailyWindowIfNeeded(): void {
    const today = _todayUtc();
    if (today !== this.usageDateUtc) {
      this.usageDateUtc = today;
      this.searchCount = 0;
      this.fetchCount = 0;
      this.estimatedCostUsd = 0;
    }
  }

  private _guardQuotaAndBalance(kind: 'search' | 'fetch'): void {
    this._rollDailyWindowIfNeeded();

    if (this.balanceExhausted) {
      throw new DeepSeekApiError(
        402,
        'INSUFFICIENT_BALANCE',
        'DeepSeek account balance is insufficient. Further search requests are paused.',
        false,
      );
    }

    if (kind === 'search' && this.searchCount >= this.dailySearchLimit) {
      throw new DeepSeekApiError(
        429,
        'DAILY_LIMIT_EXCEEDED',
        `Daily DeepSeek Search limit (${this.dailySearchLimit}) reached.`,
        false,
      );
    }

    if (kind === 'fetch' && this.fetchCount >= this.dailyFetchLimit) {
      throw new DeepSeekApiError(
        429,
        'DAILY_LIMIT_EXCEEDED',
        `Daily DeepSeek Fetch limit (${this.dailyFetchLimit}) reached.`,
        false,
      );
    }

    const projectedCost =
      this.estimatedCostUsd +
      (kind === 'search'
        ? this.estimatedSearchCostUsd
        : this.estimatedFetchCostUsd);
    if (projectedCost > this.maxCostUsd) {
      throw new DeepSeekApiError(
        402,
        'SPENDING_LIMIT_EXCEEDED',
        `Configured DeepSeek search spending cap ($${this.maxCostUsd.toFixed(2)}) reached.`,
        false,
      );
    }
  }

  private async _requestWithBoundedRetry(
    url: string,
    init: RequestInit,
    kind: 'search' | 'fetch',
    parentSignal?: AbortSignal,
    timeoutMsOverride?: number,
  ): Promise<{ res: Response; text: string }> {
    let lastError: DeepSeekApiError | null = null;
    const retriesForKind =
      kind === 'fetch' ? this.fetchMaxRetries : this.maxRetries;
    const totalAttempts = 1 + Math.max(0, retriesForKind);
    const effectiveTimeoutMs =
      timeoutMsOverride ?? (kind === 'fetch' ? this.fetchTimeoutMs : this.timeoutMs);

    for (let attempt = 1; attempt <= totalAttempts; attempt++) {
      if (parentSignal?.aborted) {
        throw new DeepSeekApiError(
          499,
          'CANCELLED',
          'DeepSeek request was cancelled.',
          false,
        );
      }

      try {
        const { res, text } = await this._rawRequest(
          url,
          init,
          parentSignal,
          effectiveTimeoutMs,
        );
        if (res.ok) {
          return { res, text };
        }

        const classified = this._classifyHttpError(res.status, text, kind);
        // Never retry non-retryable errors (400, 401, 402, 403, 404)
        if (!classified.retryable || attempt >= totalAttempts) {
          throw classified;
        }
        lastError = classified;

        const retryAfterSec = Number(res.headers.get('retry-after') ?? '');
        const delayMs =
          Number.isFinite(retryAfterSec) && retryAfterSec > 0
            ? Math.min(retryAfterSec * 1000, 3000)
            : this.retryBaseDelayMs * Math.pow(2, attempt - 1);
        await _sleepAbortable(delayMs, parentSignal);
      } catch (err) {
        if (err instanceof DeepSeekApiError) {
          if (!err.retryable || attempt >= totalAttempts) {
            throw err;
          }
          lastError = err;
          await _sleepAbortable(
            this.retryBaseDelayMs * Math.pow(2, attempt - 1),
            parentSignal,
          );
          continue;
        }
        throw err;
      }
    }

    throw (
      lastError ??
      new DeepSeekApiError(500, 'SERVER_ERROR', 'DeepSeek request failed.', true)
    );
  }

  private async _rawRequest(
    url: string,
    init: RequestInit,
    parentSignal?: AbortSignal,
    timeoutMs = this.timeoutMs,
  ): Promise<{ res: Response; text: string }> {
    const controller = new AbortController();
    let timedOut = false;

    const timer = setTimeout(() => {
      timedOut = true;
      controller.abort();
    }, timeoutMs);

    const onParentAbort = () => controller.abort();
    parentSignal?.addEventListener('abort', onParentAbort, { once: true });

    try {
      const res = await this.fetchFn(url, {
        ...init,
        signal: controller.signal,
      });
      const text = await res.text();
      return { res, text };
    } catch (err) {
      if (parentSignal?.aborted) {
        throw new DeepSeekApiError(
          499,
          'CANCELLED',
          'DeepSeek request was cancelled.',
          false,
        );
      }
      if (timedOut || (err instanceof Error && err.name === 'AbortError')) {
        throw new DeepSeekApiError(
          504,
          'TIMEOUT',
          `DeepSeek API request timed out after ${timeoutMs}ms.`,
          true,
        );
      }
      throw new DeepSeekApiError(
        503,
        'NETWORK_ERROR',
        `Network error calling DeepSeek API: ${err instanceof Error ? err.message : 'Unknown error'}`,
        true,
      );
    } finally {
      clearTimeout(timer);
      parentSignal?.removeEventListener('abort', onParentAbort);
    }
  }

  private _classifyHttpError(
    status: number,
    rawBody: string,
    kind: 'search' | 'fetch' | 'balance',
  ): DeepSeekApiError {
    const safeDetail = _extractSafeErrorMessage(rawBody);
    switch (status) {
      case 400:
      case 422:
        return new DeepSeekApiError(
          400,
          'INVALID_REQUEST',
          safeDetail || `Invalid DeepSeek ${kind} request.`,
          false,
        );
      case 401:
        return new DeepSeekApiError(
          401,
          'INVALID_API_KEY',
          'DeepSeek API key is invalid or unauthorized.',
          false,
        );
      case 402:
        // Trip circuit breaker immediately so subsequent places never spam a depleted account!
        this.balanceExhausted = true;
        return new DeepSeekApiError(
          402,
          'INSUFFICIENT_BALANCE',
          'DeepSeek account has insufficient balance.',
          false,
        );
      case 403:
        return new DeepSeekApiError(
          403,
          'REQUEST_REJECTED',
          safeDetail || `DeepSeek ${kind} request was rejected.`,
          false,
        );
      case 404:
        return new DeepSeekApiError(
          404,
          'PAGE_CONTENT_UNAVAILABLE',
          safeDetail || 'Requested page content is unavailable.',
          false,
        );
      case 429:
        return new DeepSeekApiError(
          429,
          'RATE_LIMIT_EXCEEDED',
          'DeepSeek API rate limit exceeded.',
          true,
        );
      case 504:
      case 408:
        return new DeepSeekApiError(
          504,
          'TIMEOUT',
          'DeepSeek API gateway timed out.',
          true,
        );
      default:
        return new DeepSeekApiError(
          status >= 500 ? status : 500,
          'SERVER_ERROR',
          safeDetail || `DeepSeek API returned HTTP ${status}.`,
          status >= 500,
        );
    }
  }
}

function _extractSafeErrorMessage(rawBody: string): string {
  const trimmed = rawBody.trim();
  if (!trimmed) return '';
  try {
    const parsed = JSON.parse(trimmed) as {
      error?: { message?: string } | string;
      message?: string;
    };
    if (typeof parsed.error === 'string') return parsed.error.slice(0, 200);
    if (parsed.error && typeof parsed.error.message === 'string') {
      return parsed.error.message.slice(0, 200);
    }
    if (typeof parsed.message === 'string') return parsed.message.slice(0, 200);
  } catch {
    // Plain text error body
  }
  return trimmed.slice(0, 200);
}

function _todayUtc(): string {
  return new Date().toISOString().slice(0, 10);
}

async function _sleepAbortable(
  ms: number,
  signal?: AbortSignal,
): Promise<void> {
  if (ms <= 0) return;
  await new Promise<void>((resolve, reject) => {
    const timer = setTimeout(() => {
      signal?.removeEventListener('abort', onAbort);
      resolve();
    }, ms);
    const onAbort = () => {
      clearTimeout(timer);
      reject(
        new DeepSeekApiError(499, 'CANCELLED', 'DeepSeek retry cancelled.', false),
      );
    };
    if (signal) {
      if (signal.aborted) {
        clearTimeout(timer);
        reject(
          new DeepSeekApiError(499, 'CANCELLED', 'DeepSeek retry cancelled.', false),
        );
        return;
      }
      signal.addEventListener('abort', onAbort, { once: true });
    }
  });
}
