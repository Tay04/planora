import { GeminiProvider, RequestCancelledError } from '../ai/gemini.js';
import { GroqProvider } from '../ai/groq.js';
import type { AiTextProvider } from '../ai/schemas.js';
import {
  DeepSeekApiError,
  DeepSeekSearchService,
} from '../search/deepseek-search.js';
import { PlacePriceCache } from './price-cache.js';
import {
  buildPlacePriceQuery,
  extractBatchPricingWithAi,
  rankSearchResults,
  selectUrlToFetch,
  validateExtractedPricing,
  type PriceEvidenceDocument,
} from './price-extractor.js';
import {
  createUnavailablePricing,
  type PlacePriceResearchItem,
  type PlacePricing,
} from './pricing-schema.js';

export interface PlaceResearchOutcome {
  placeKey: string;
  query: string | null;
  pricing: PlacePricing;
  cacheHit: boolean;
  deduplicated: boolean;
  fetchCount: number;
  resultCount: number;
  httpStatus: number | null;
  extractionStatus:
    | 'CACHE_HIT'
    | 'VERIFIED'
    | 'NO_SEARCH_RESULTS'
    | 'PRICE_EXTRACTION_FAILED'
    | 'PRICE_VALIDATION_FAILED'
    | 'TEMPORARILY_UNAVAILABLE';
  errorCode?: string;
  durationMs: number;
}

export interface BatchPriceResearchResult {
  byKey: Map<string, PlacePricing>;
  outcomes: PlaceResearchOutcome[];
  summary: {
    totalPlaces: number;
    cacheHits: number;
    cacheMisses: number;
    deduplicatedCount: number;
    searchCalls: number;
    fetchCalls: number;
    verifiedCount: number;
    temporarilyUnavailableCount: number;
    unavailableCount: number;
    durationMs: number;
  };
}

export interface PriceResearchServiceOptions {
  searchService?: DeepSeekSearchService;
  cache?: PlacePriceCache;
  primaryAi?: AiTextProvider;
  fallbackAi?: AiTextProvider;
  extractionBatchSize?: number;
  maxFetchesPerPlace?: number;
}

/**
 * End-to-end Place-Based Pricing Research Service:
 * 1. Checks Firestore/Memory PlacePriceCache (24h standard, 7d FREE, date-aware)
 * 2. Deduplicates concurrent requests for the same place
 * 3. Calls DeepSeek Official Search API (1 request/place, `need_content: true`)
 * 4. Conditionally calls DeepSeek Official Fetch API (max 1 trusted URL/place when needed)
 * 5. Batch-extracts pricing via Gemini (primary) -> Groq (fallback)
 * 6. Deterministically validates `sourceUrl` and `evidenceText` before caching & returning
 */
export class PriceResearchService {
  private readonly searchService: DeepSeekSearchService;
  private readonly cache: PlacePriceCache;
  private readonly primaryAi: AiTextProvider;
  private readonly fallbackAi: AiTextProvider;
  private readonly extractionBatchSize: number;
  private readonly maxFetchesPerPlace: number;

  constructor(options: PriceResearchServiceOptions = {}) {
    this.searchService = options.searchService ?? new DeepSeekSearchService();
    this.cache = options.cache ?? new PlacePriceCache();
    this.primaryAi = options.primaryAi ?? new GeminiProvider();
    this.fallbackAi = options.fallbackAi ?? new GroqProvider();
    this.extractionBatchSize = Math.max(1, options.extractionBatchSize ?? 6);
    this.maxFetchesPerPlace = Math.min(Math.max(0, options.maxFetchesPerPlace ?? 1), 2);
  }

  get isSearchEnabled(): boolean {
    return this.searchService.isConfigured;
  }

  getUsageStats() {
    return this.searchService.getUsageStats();
  }

  buildItemKey(item: PlacePriceResearchItem): string {
    return [
      item.placeName.trim().toLowerCase(),
      item.city.trim().toLowerCase(),
      item.country.trim().toLowerCase(),
      item.travelDate ?? 'any',
      item.hasChildren ? 'adult+child' : (item.ticketType ?? 'adult').toLowerCase(),
    ].join('|');
  }

  /**
   * Researches real-time pricing for a list of places cleanly, sharing cache entries
   * and deduplicating identical concurrent requests across users.
   */
  async researchPlaces(
    items: PlacePriceResearchItem[],
    opts: {
      signal?: AbortSignal;
      onProgress?: (message: string) => void;
    } = {},
  ): Promise<BatchPriceResearchResult> {
    const batchStartedAt = Date.now();
    const byKey = new Map<string, PlacePricing>();
    const outcomes: PlaceResearchOutcome[] = [];

    let cacheHits = 0;
    let cacheMisses = 0;
    let deduplicatedCount = 0;
    let searchCalls = 0;
    let fetchCalls = 0;

    // Deduplicate identical places within the same itinerary request
    const uniqueItems = new Map<string, PlacePriceResearchItem>();
    for (const item of items) {
      const key = this.buildItemKey(item);
      if (!uniqueItems.has(key)) {
        uniqueItems.set(key, item);
      }
    }

    // Step 1: Check PlacePriceCache for every unique place
    const misses: Array<{ key: string; item: PlacePriceResearchItem }> = [];
    for (const [key, item] of uniqueItems.entries()) {
      if (opts.signal?.aborted) {
        throw new RequestCancelledError();
      }
      const started = Date.now();
      const cached = await this.cache.get(item);
      if (cached) {
        cacheHits++;
        byKey.set(key, cached);
        outcomes.push({
          placeKey: key,
          query: null,
          pricing: cached,
          cacheHit: true,
          deduplicated: false,
          fetchCount: 0,
          resultCount: 0,
          httpStatus: null,
          extractionStatus: 'CACHE_HIT',
          durationMs: Date.now() - started,
        });
      } else {
        cacheMisses++;
        misses.push({ key, item });
      }
    }

    if (misses.length === 0) {
      return this._finalizeResult(
        byKey,
        outcomes,
        batchStartedAt,
        cacheHits,
        cacheMisses,
        deduplicatedCount,
        searchCalls,
        fetchCalls,
      );
    }

    // If DeepSeek Search is disabled or missing API key, report TEMPORARILY_UNAVAILABLE cleanly
    if (!this.searchService.isConfigured) {
      const checkedAt = new Date().toISOString();
      for (const { key, item } of misses) {
        const fallback = createUnavailablePricing(
          'TEMPORARILY_UNAVAILABLE',
          checkedAt,
          item.travelDate ?? null,
        );
        byKey.set(key, fallback);
        outcomes.push({
          placeKey: key,
          query: null,
          pricing: fallback,
          cacheHit: false,
          deduplicated: false,
          fetchCount: 0,
          resultCount: 0,
          httpStatus: 401,
          extractionStatus: 'TEMPORARILY_UNAVAILABLE',
          errorCode: 'SEARCH_UNCONFIGURED',
          durationMs: 0,
        });
      }
      return this._finalizeResult(
        byKey,
        outcomes,
        batchStartedAt,
        cacheHits,
        cacheMisses,
        deduplicatedCount,
        searchCalls,
        fetchCalls,
      );
    }

    // Step 2: Claim in-flight deduplication slots synchronously so concurrent users
    // requesting identical places share ONE DeepSeek Search + ONE AI extraction!
    opts.onProgress?.('Searching live ticket and menu prices...');

    type OwnedMiss = {
      key: string;
      item: PlacePriceResearchItem;
      dedupKey: string;
      startedAt: number;
      resolve: (pricing: PlacePricing) => void;
      reject: (err: unknown) => void;
      settled: boolean;
    };

    type GatheredMiss = {
      owned: OwnedMiss;
      query: string;
      docs: PriceEvidenceDocument[];
      fetchCount: number;
      resultCount: number;
      httpStatus: number;
    };

    const ownedMisses: OwnedMiss[] = [];
    const dedupWaiters: Array<{
      key: string;
      startedAt: number;
      promise: Promise<PlacePricing>;
    }> = [];

    for (const { key, item } of misses) {
      const startedAt = Date.now();
      const dedupKey = this.cache.buildCacheKey(item, Boolean(item.travelDate));
      const existingInFlight = this.cache.getInFlight(dedupKey);
      if (existingInFlight) {
        dedupWaiters.push({ key, startedAt, promise: existingInFlight });
        continue;
      }

      let resolveFn!: (pricing: PlacePricing) => void;
      let rejectFn!: (err: unknown) => void;
      const promise = new Promise<PlacePricing>((resolve, reject) => {
        resolveFn = resolve;
        rejectFn = reject;
      });
      // Prevent unhandled rejection warnings if a waiter cancels before settlement
      void promise.catch(() => undefined);
      this.cache.trackInFlight(dedupKey, promise);

      ownedMisses.push({
        key,
        item,
        dedupKey,
        startedAt,
        resolve: resolveFn,
        reject: rejectFn,
        settled: false,
      });
    }

    const settleOwned = (owned: OwnedMiss, pricing: PlacePricing) => {
      if (!owned.settled) {
        owned.settled = true;
        owned.resolve(pricing);
      }
      byKey.set(owned.key, pricing);
    };

    const readyForExtraction: GatheredMiss[] = [];

    try {
      // Gather Search + conditional Fetch evidence in parallel (queue caps concurrency!)
      await Promise.all(
        ownedMisses.map(async (owned) => {
          const gathered = await this._gatherEvidenceForPlace(
            owned.item,
            opts.signal,
          );
          searchCalls += gathered.searchCount;
          fetchCalls += gathered.fetchCount;

          if (gathered.temporaryError) {
            const temp = createUnavailablePricing(
              'TEMPORARILY_UNAVAILABLE',
              new Date().toISOString(),
              owned.item.travelDate ?? null,
            );
            outcomes.push({
              placeKey: owned.key,
              query: gathered.query,
              pricing: temp,
              cacheHit: false,
              deduplicated: false,
              fetchCount: gathered.fetchCount,
              resultCount: gathered.resultCount,
              httpStatus: gathered.httpStatus,
              extractionStatus: 'TEMPORARILY_UNAVAILABLE',
              errorCode: gathered.temporaryError.code,
              durationMs: Date.now() - owned.startedAt,
            });
            settleOwned(owned, temp);
            return;
          }

          if (gathered.docs.length === 0) {
            const none = createUnavailablePricing(
              'UNAVAILABLE',
              new Date().toISOString(),
              owned.item.travelDate ?? null,
            );
            outcomes.push({
              placeKey: owned.key,
              query: gathered.query,
              pricing: none,
              cacheHit: false,
              deduplicated: false,
              fetchCount: gathered.fetchCount,
              resultCount: 0,
              httpStatus: gathered.httpStatus,
              extractionStatus: 'NO_SEARCH_RESULTS',
              durationMs: Date.now() - owned.startedAt,
            });
            settleOwned(owned, none);
            return;
          }

          readyForExtraction.push({
            owned,
            query: gathered.query,
            docs: gathered.docs,
            fetchCount: gathered.fetchCount,
            resultCount: gathered.resultCount,
            httpStatus: gathered.httpStatus,
          });
        }),
      );

      // Step 3: Batched Gemini -> Groq price extraction + strict backend validation + Firestore cache write
      if (readyForExtraction.length > 0) {
        opts.onProgress?.('Verifying place prices and official sources...');
        for (
          let i = 0;
          i < readyForExtraction.length;
          i += this.extractionBatchSize
        ) {
          const chunk = readyForExtraction.slice(
            i,
            i + this.extractionBatchSize,
          );
          const extractedMap = await this._extractValidateAndCacheBatch(
            chunk.map((c) => ({
              key: c.owned.key,
              item: c.owned.item,
              query: c.query,
              docs: c.docs,
              fetchCount: c.fetchCount,
              resultCount: c.resultCount,
              httpStatus: c.httpStatus,
              startedAt: c.owned.startedAt,
            })),
            outcomes,
            opts.signal,
          );
          for (const c of chunk) {
            const resolved =
              extractedMap.get(c.owned.key) ??
              createUnavailablePricing(
                'UNAVAILABLE',
                new Date().toISOString(),
                c.owned.item.travelDate ?? null,
              );
            settleOwned(c.owned, resolved);
          }
        }
      }
    } catch (err) {
      // Settle any remaining owned promises so concurrent waiters never deadlock
      for (const owned of ownedMisses) {
        if (!owned.settled) {
          owned.settled = true;
          owned.reject(err);
        }
      }
      throw err;
    } finally {
      for (const owned of ownedMisses) {
        if (!owned.settled) {
          settleOwned(
            owned,
            createUnavailablePricing(
              'TEMPORARILY_UNAVAILABLE',
              new Date().toISOString(),
              owned.item.travelDate ?? null,
            ),
          );
        }
      }
    }

    // Await any concurrent sibling lookups we deduplicated against
    if (dedupWaiters.length > 0) {
      await Promise.all(
        dedupWaiters.map(async (w) => {
          try {
            const pricing = await w.promise;
            deduplicatedCount++;
            byKey.set(w.key, pricing);
            outcomes.push({
              placeKey: w.key,
              query: null,
              pricing,
              cacheHit: true,
              deduplicated: true,
              fetchCount: 0,
              resultCount: 0,
              httpStatus: null,
              extractionStatus: 'CACHE_HIT',
              durationMs: Date.now() - w.startedAt,
            });
          } catch {
            const temp = createUnavailablePricing(
              'TEMPORARILY_UNAVAILABLE',
              new Date().toISOString(),
              null,
            );
            byKey.set(w.key, temp);
            outcomes.push({
              placeKey: w.key,
              query: null,
              pricing: temp,
              cacheHit: false,
              deduplicated: true,
              fetchCount: 0,
              resultCount: 0,
              httpStatus: null,
              extractionStatus: 'TEMPORARILY_UNAVAILABLE',
              durationMs: Date.now() - w.startedAt,
            });
          }
        }),
      );
    }

    return this._finalizeResult(
      byKey,
      outcomes,
      batchStartedAt,
      cacheHits,
      cacheMisses,
      deduplicatedCount,
      searchCalls,
      fetchCalls,
    );
  }

  private async _gatherEvidenceForPlace(
    item: PlacePriceResearchItem,
    signal?: AbortSignal,
  ): Promise<{
    query: string;
    docs: PriceEvidenceDocument[];
    searchCount: number;
    fetchCount: number;
    resultCount: number;
    httpStatus: number;
    temporaryError?: DeepSeekApiError;
  }> {
    const query = buildPlacePriceQuery(item);
    let searchCount = 0;
    let fetchCount = 0;

    try {
      const searchRes = await this.searchService.search({
        query,
        needContent: true,
        oriQuestion: `What is the current admission or menu price for ${item.placeName} in ${item.city}?`,
        signal,
      });
      searchCount = 1;

      const ranked = rankSearchResults(searchRes.results, item);
      if (ranked.length === 0) {
        return {
          query,
          docs: [],
          searchCount,
          fetchCount: 0,
          resultCount: searchRes.results.length,
          httpStatus: searchRes.statusCode,
        };
      }

      // Conditional Fetch: max 1 trusted URL per place ONLY when Search content lacks reliable price details
      if (this.maxFetchesPerPlace > 0) {
        const target = selectUrlToFetch(ranked);
        if (target) {
          try {
            const fetched = await this.searchService.fetchPage({
              url: target.url,
              signal,
            });
            fetchCount = 1;
            if (fetched.content.length > target.text.length) {
              target.text = `${fetched.title ? `Title: ${fetched.title}\n` : ''}${fetched.content.slice(0, 4500)}`;
              target.fromFetch = true;
            }
          } catch (fetchErr) {
            if (fetchErr instanceof DeepSeekApiError) {
              // 404/403 on an individual site is non-fatal — keep the Search snippets/summaries!
              console.warn('[PriceResearch] Optional DeepSeek Fetch skipped/failed:', {
                url: target.url,
                code: fetchErr.code,
                httpStatus: fetchErr.statusCode,
              });
            }
          }
        }
      }

      return {
        query,
        docs: ranked,
        searchCount,
        fetchCount,
        resultCount: searchRes.results.length,
        httpStatus: searchRes.statusCode,
      };
    } catch (err) {
      if (err instanceof RequestCancelledError) throw err;
      if (err instanceof DeepSeekApiError) {
        if (err.code === 'CANCELLED') {
          throw new RequestCancelledError();
        }
        console.warn('[PriceResearch] DeepSeek Search failed:', {
          query,
          code: err.code,
          httpStatus: err.statusCode,
        });
        return {
          query,
          docs: [],
          searchCount,
          fetchCount,
          resultCount: 0,
          httpStatus: err.statusCode,
          temporaryError: err,
        };
      }
      throw err;
    }
  }

  private async _extractValidateAndCacheBatch(
    chunk: Array<{
      key: string;
      item: PlacePriceResearchItem;
      query: string;
      docs: PriceEvidenceDocument[];
      fetchCount: number;
      resultCount: number;
      httpStatus: number;
      startedAt: number;
    }>,
    outcomes: PlaceResearchOutcome[],
    signal?: AbortSignal,
  ): Promise<Map<string, PlacePricing>> {
    const out = new Map<string, PlacePricing>();
    const checkedAt = new Date().toISOString();

    const batchRes = await extractBatchPricingWithAi({
      batch: chunk.map((c) => ({
        placeKey: c.key,
        item: c.item,
        docs: c.docs,
      })),
      primary: this.primaryAi,
      fallback: this.fallbackAi,
      signal,
    });

    for (const entry of chunk) {
      if (batchRes.failed) {
        const temp = createUnavailablePricing(
          'TEMPORARILY_UNAVAILABLE',
          checkedAt,
          entry.item.travelDate ?? null,
        );
        out.set(entry.key, temp);
        outcomes.push({
          placeKey: entry.key,
          query: entry.query,
          pricing: temp,
          cacheHit: false,
          deduplicated: false,
          fetchCount: entry.fetchCount,
          resultCount: entry.resultCount,
          httpStatus: entry.httpStatus,
          extractionStatus: 'PRICE_EXTRACTION_FAILED',
          durationMs: Date.now() - entry.startedAt,
        });
        continue;
      }

      const raw = batchRes.extracted.get(entry.key);
      const validated = validateExtractedPricing({
        extracted: raw,
        docs: entry.docs,
        item: entry.item,
        checkedAt,
      });

      out.set(entry.key, validated.pricing);
      if (
        validated.pricing.verificationStatus === 'VERIFIED' ||
        validated.pricing.verificationStatus === 'DATE_DEPENDENT_ESTIMATE'
      ) {
        await this.cache.set(entry.item, validated.pricing);
      }

      outcomes.push({
        placeKey: entry.key,
        query: entry.query,
        pricing: validated.pricing,
        cacheHit: false,
        deduplicated: false,
        fetchCount: entry.fetchCount,
        resultCount: entry.resultCount,
        httpStatus: entry.httpStatus,
        extractionStatus: validated.validationFailed
          ? 'PRICE_VALIDATION_FAILED'
          : validated.pricing.type === 'UNKNOWN'
            ? 'NO_SEARCH_RESULTS'
            : 'VERIFIED',
        errorCode: validated.reason,
        durationMs: Date.now() - entry.startedAt,
      });
    }

    return out;
  }

  private _finalizeResult(
    byKey: Map<string, PlacePricing>,
    outcomes: PlaceResearchOutcome[],
    batchStartedAt: number,
    cacheHits: number,
    cacheMisses: number,
    deduplicatedCount: number,
    searchCalls: number,
    fetchCalls: number,
  ): BatchPriceResearchResult {
    let verifiedCount = 0;
    let temporarilyUnavailableCount = 0;
    let unavailableCount = 0;
    for (const p of byKey.values()) {
      if (
        p.verificationStatus === 'VERIFIED' ||
        p.verificationStatus === 'DATE_DEPENDENT_ESTIMATE'
      ) {
        verifiedCount++;
      } else if (p.verificationStatus === 'TEMPORARILY_UNAVAILABLE') {
        temporarilyUnavailableCount++;
      } else {
        unavailableCount++;
      }
    }

    const summary = {
      totalPlaces: byKey.size,
      cacheHits,
      cacheMisses,
      deduplicatedCount,
      searchCalls,
      fetchCalls,
      verifiedCount,
      temporarilyUnavailableCount,
      unavailableCount,
      durationMs: Date.now() - batchStartedAt,
    };

    console.log('[PriceResearchSummary]', summary);
    return { byKey, outcomes, summary };
  }
}
