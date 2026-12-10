interface CacheEntry<T> {
  value: T;
  expiresAt: number;
}

/**
 * Lightweight, zero-dependency in-memory LRU cache with per-entry TTL.
 * Protects free-tier third-party API quotas (Geoapify 24h, Open-Meteo 3h, AI 12h).
 */
export class TtlLruCache<T> {
  private readonly store = new Map<string, CacheEntry<T>>();

  constructor(
    private readonly defaultTtlMs: number,
    private readonly maxEntries = 500,
  ) {}

  get(key: string, now = Date.now()): T | undefined {
    const entry = this.store.get(key);
    if (!entry) return undefined;

    if (now >= entry.expiresAt) {
      this.store.delete(key);
      return undefined;
    }

    // Refresh insertion order for LRU eviction.
    this.store.delete(key);
    this.store.set(key, entry);
    return entry.value;
  }

  set(key: string, value: T, ttlMs = this.defaultTtlMs, now = Date.now()): void {
    if (this.store.has(key)) {
      this.store.delete(key);
    } else if (this.store.size >= this.maxEntries) {
      const oldestKey = this.store.keys().next().value;
      if (oldestKey !== undefined) {
        this.store.delete(oldestKey);
      }
    }
    this.store.set(key, { value, expiresAt: now + ttlMs });
  }

  clear(): void {
    this.store.clear();
  }

  get size(): number {
    return this.store.size;
  }
}

export const HOUR_MS = 60 * 60 * 1000;
