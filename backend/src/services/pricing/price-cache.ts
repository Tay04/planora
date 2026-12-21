import crypto from 'node:crypto';
import type { Firestore } from '@google-cloud/firestore';
import { env } from '../../config/env.js';
import { getAdminFirestore } from '../../config/firebaseAdmin.js';
import { HOUR_MS, TtlLruCache } from '../../utils/ttlCache.js';
import {
  placePricingSchema,
  type PlacePriceResearchItem,
  type PlacePricing,
} from './pricing-schema.js';

export interface CachedPlacePricingRecord {
  cacheKey: string;
  placeId: string | null;
  placeName: string;
  city: string;
  country: string;
  pricing: PlacePricing;
  sourceUrl: string | null;
  checkedAt: string;
  expiresAt: string;
  applicableDate: string | null;
  ticketType: string;
}

export interface PlacePriceCacheStore {
  get(key: string): Promise<CachedPlacePricingRecord | null>;
  set(record: CachedPlacePricingRecord): Promise<void>;
}

/**
 * Firestore-backed Place Pricing Cache store (`place_pricing_cache/{cacheKey}`).
 * Stores ONLY public place pricing facts — NEVER private user budgets, expenses, or PII.
 */
export class FirestorePlacePriceStore implements PlacePriceCacheStore {
  private readonly collectionName: string;
  private readonly firestoreProvider: () => Firestore | null;

  constructor(
    firestoreProvider: () => Firestore | null = getAdminFirestore,
    collectionName = 'place_pricing_cache',
  ) {
    this.firestoreProvider = firestoreProvider;
    this.collectionName = collectionName;
  }

  async get(key: string): Promise<CachedPlacePricingRecord | null> {
    const db = this.firestoreProvider();
    if (!db) return null;

    try {
      const snap = await db.collection(this.collectionName).doc(key).get();
      if (!snap.exists) return null;
      const raw = snap.data() as Record<string, unknown> | undefined;
      if (!raw) return null;

      const parsedPricing = placePricingSchema.safeParse(raw.pricing);
      if (!parsedPricing.success) return null;

      return {
        cacheKey: key,
        placeId: typeof raw.placeId === 'string' ? raw.placeId : null,
        placeName: String(raw.placeName ?? ''),
        city: String(raw.city ?? ''),
        country: String(raw.country ?? ''),
        pricing: parsedPricing.data,
        sourceUrl: typeof raw.sourceUrl === 'string' ? raw.sourceUrl : null,
        checkedAt: String(raw.checkedAt ?? parsedPricing.data.checkedAt),
        expiresAt: String(raw.expiresAt ?? ''),
        applicableDate:
          typeof raw.applicableDate === 'string' ? raw.applicableDate : null,
        ticketType: String(raw.ticketType ?? 'adult'),
      };
    } catch (err) {
      console.warn(
        '[PlacePriceCache] Firestore read failed; falling back to live lookup:',
        err instanceof Error ? err.message : String(err),
      );
      return null;
    }
  }

  async set(record: CachedPlacePricingRecord): Promise<void> {
    const db = this.firestoreProvider();
    if (!db) return;

    try {
      await db
        .collection(this.collectionName)
        .doc(record.cacheKey)
        .set({
          placeId: record.placeId,
          placeName: record.placeName,
          city: record.city,
          country: record.country,
          pricing: record.pricing,
          sourceUrl: record.sourceUrl,
          checkedAt: record.checkedAt,
          expiresAt: record.expiresAt,
          applicableDate: record.applicableDate,
          ticketType: record.ticketType,
        });
    } catch (err) {
      console.warn(
        '[PlacePriceCache] Firestore write failed (non-fatal):',
        err instanceof Error ? err.message : String(err),
      );
    }
  }
}

export interface PlacePriceCacheOptions {
  enabled?: boolean;
  standardTtlHours?: number;
  freeTtlHours?: number;
  store?: PlacePriceCacheStore;
  maxMemoryEntries?: number;
  nowProvider?: () => number;
}

/**
 * Two-tier server-side Place Pricing Cache (in-memory hot cache + Firestore persistence)
 * with concurrent request deduplication:
 * - Standard verified prices: cached 24h (`PRICE_CACHE_TTL_HOURS`)
 * - Verified FREE admission: cached 7 days (`PRICE_FREE_CACHE_TTL_HOURS` = 168h)
 * - Date-dependent tickets: scoped by `applicableDate` + `ticketType`
 * - Failed / UNKNOWN / TEMPORARILY_UNAVAILABLE responses are NEVER persisted long-term!
 */
export class PlacePriceCache {
  private readonly enabled: boolean;
  private readonly standardTtlMs: number;
  private readonly freeTtlMs: number;
  private readonly store: PlacePriceCacheStore;
  private readonly memory: TtlLruCache<CachedPlacePricingRecord>;
  private readonly inFlight = new Map<string, Promise<PlacePricing>>();
  private readonly nowProvider: () => number;

  constructor(options: PlacePriceCacheOptions = {}) {
    this.enabled = options.enabled ?? env.PRICE_CACHE_ENABLED;
    this.standardTtlMs =
      (options.standardTtlHours ?? env.PRICE_CACHE_TTL_HOURS) * HOUR_MS;
    this.freeTtlMs =
      (options.freeTtlHours ?? env.PRICE_FREE_CACHE_TTL_HOURS) * HOUR_MS;
    this.store = options.store ?? new FirestorePlacePriceStore();
    this.memory = new TtlLruCache<CachedPlacePricingRecord>(
      Math.max(this.standardTtlMs, this.freeTtlMs),
      options.maxMemoryEntries ?? 1000,
    );
    this.nowProvider = options.nowProvider ?? (() => Date.now());
  }

  /**
   * Builds a deterministic cache key shared across all users for identical public place queries.
   * When `includeDate` is true, scopes the key to the specific travel date & ticket type.
   */
  buildCacheKey(
    item: Pick<
      PlacePriceResearchItem,
      'placeName' | 'city' | 'country' | 'travelDate' | 'ticketType' | 'hasChildren'
    >,
    includeDate = Boolean(item.travelDate),
  ): string {
    const ticketScope = item.hasChildren
      ? `${(item.ticketType || 'adult').toLowerCase()}+child`
      : (item.ticketType || 'adult').toLowerCase();
    const raw = [
      _norm(item.placeName),
      _norm(item.city),
      _norm(item.country),
      ticketScope,
      includeDate && item.travelDate ? item.travelDate.trim() : 'any-date',
    ].join('|');
    return crypto.createHash('sha256').update(raw).digest('hex').slice(0, 32);
  }

  /**
   * Checks Memory -> Firestore for a valid, non-expired cached entry matching
   * the place, ticket type, and (for date-dependent items) exact travel date.
   */
  async get(item: PlacePriceResearchItem): Promise<PlacePricing | null> {
    if (!this.enabled) return null;

    const candidateKeys = item.travelDate
      ? [this.buildCacheKey(item, true), this.buildCacheKey(item, false)]
      : [this.buildCacheKey(item, false)];

    for (const key of candidateKeys) {
      const record = await this._readRecord(key);
      if (!record) continue;
      if (!this._isValidForRequest(record, item)) continue;
      return record.pricing;
    }
    return null;
  }

  /**
   * Persists verified pricing into Memory and Firestore.
   * Strictly skips UNKNOWN / UNAVAILABLE / TEMPORARILY_UNAVAILABLE so failures
   * are never cached long-term.
   */
  async set(
    item: PlacePriceResearchItem,
    pricing: PlacePricing,
  ): Promise<void> {
    if (!this.enabled) return;
    if (
      pricing.type === 'UNKNOWN' ||
      pricing.verificationStatus === 'UNAVAILABLE' ||
      pricing.verificationStatus === 'TEMPORARILY_UNAVAILABLE'
    ) {
      return;
    }

    const nowMs = this.nowProvider();
    const ttlMs =
      pricing.type === 'FREE' && pricing.verificationStatus === 'VERIFIED'
        ? this.freeTtlMs
        : this.standardTtlMs;
    const expiresAt = new Date(nowMs + ttlMs).toISOString();

    const shouldScopeByDate =
      pricing.dateDependent && Boolean(pricing.applicableDate ?? item.travelDate);
    const cacheKey = this.buildCacheKey(item, shouldScopeByDate);
    const ticketScope = item.hasChildren
      ? `${(item.ticketType || 'adult').toLowerCase()}+child`
      : (item.ticketType || 'adult').toLowerCase();

    const record: CachedPlacePricingRecord = {
      cacheKey,
      placeId: item.placeId ?? null,
      placeName: item.placeName.trim(),
      city: item.city.trim(),
      country: item.country.trim(),
      pricing,
      sourceUrl: pricing.sourceUrl,
      checkedAt: pricing.checkedAt,
      expiresAt,
      applicableDate: shouldScopeByDate
        ? (pricing.applicableDate ?? item.travelDate ?? null)
        : null,
      ticketType: ticketScope,
    };

    this.memory.set(cacheKey, record, ttlMs);
    await this.store.set(record);
  }

  /**
   * Returns an existing in-flight lookup promise if another caller is already
   * researching this exact place key.
   */
  getInFlight(dedupKey: string): Promise<PlacePricing> | undefined {
    return this.inFlight.get(dedupKey);
  }

  /**
   * Registers a caller-owned promise in the deduplication map and auto-cleans on settle.
   */
  trackInFlight(dedupKey: string, promise: Promise<PlacePricing>): void {
    this.inFlight.set(dedupKey, promise);
    void promise.finally(() => {
      if (this.inFlight.get(dedupKey) === promise) {
        this.inFlight.delete(dedupKey);
      }
    });
  }

  /**
   * Deduplicates concurrent lookups for the same place so N simultaneous users
   * trigger only ONE DeepSeek Search + extraction call.
   */
  async deduplicate(
    dedupKey: string,
    loader: () => Promise<PlacePricing>,
  ): Promise<{ pricing: PlacePricing; deduplicated: boolean }> {
    const existing = this.inFlight.get(dedupKey);
    if (existing) {
      const pricing = await existing;
      return { pricing, deduplicated: true };
    }

    const promise = loader();
    this.trackInFlight(dedupKey, promise);
    const pricing = await promise;
    return { pricing, deduplicated: false };
  }

  clearMemory(): void {
    this.memory.clear();
  }

  private async _readRecord(
    key: string,
  ): Promise<CachedPlacePricingRecord | null> {
    const mem = this.memory.get(key);
    if (mem) {
      const expMs = Date.parse(mem.expiresAt);
      if (Number.isFinite(expMs) && expMs > this.nowProvider()) {
        return mem;
      }
    }

    const persisted = await this.store.get(key);
    if (!persisted) return null;

    const expMs = Date.parse(persisted.expiresAt);
    const remainingMs = expMs - this.nowProvider();
    if (!Number.isFinite(expMs) || remainingMs <= 0) {
      return null;
    }

    this.memory.set(key, persisted, remainingMs);
    return persisted;
  }

  private _isValidForRequest(
    record: CachedPlacePricingRecord,
    item: PlacePriceResearchItem,
  ): boolean {
    const expMs = Date.parse(record.expiresAt);
    if (!Number.isFinite(expMs) || expMs <= this.nowProvider()) {
      return false;
    }
    if (
      record.pricing.type === 'UNKNOWN' ||
      record.pricing.verificationStatus === 'UNAVAILABLE' ||
      record.pricing.verificationStatus === 'TEMPORARILY_UNAVAILABLE'
    ) {
      return false;
    }

    // Date-dependent ticket cache MUST match the requested travel date when one is supplied
    if (record.pricing.dateDependent && item.travelDate) {
      if (
        record.applicableDate &&
        record.applicableDate !== item.travelDate
      ) {
        return false;
      }
    }

    return true;
  }
}

function _norm(value: string): string {
  return value.trim().toLowerCase().replace(/\s+/g, ' ');
}
