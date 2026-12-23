import request from 'supertest';
import { describe, expect, it, vi } from 'vitest';
import { createApp } from '../app.js';
import { AiOrchestrator } from '../services/ai/orchestrator.js';
import type { AiTextProvider } from '../services/ai/schemas.js';
import { CurrencyExchangeService } from '../services/currency/fxService.js';
import { GeoapifyService, type FetchLike } from '../services/geo/geoapify.js';
import {
  PlacePriceCache,
  type CachedPlacePricingRecord,
  type PlacePriceCacheStore,
} from '../services/pricing/price-cache.js';
import {
  buildPlacePriceQuery,
  validateExtractedPricing,
  type PriceEvidenceDocument,
} from '../services/pricing/price-extractor.js';
import { PriceResearchService } from '../services/pricing/price-research.js';
import {
  DeepSeekApiError,
  DeepSeekSearchService,
  validateSafePublicHttpUrl,
} from '../services/search/deepseek-search.js';

class InMemoryCacheStore implements PlacePriceCacheStore {
  readonly data = new Map<string, CachedPlacePricingRecord>();
  reads = 0;
  writes = 0;

  async get(key: string): Promise<CachedPlacePricingRecord | null> {
    this.reads++;
    return this.data.get(key) ?? null;
  }

  async set(record: CachedPlacePricingRecord): Promise<void> {
    this.writes++;
    this.data.set(record.cacheKey, record);
  }
}

const mockVerifier = async () => ({
  uid: 'user-pricing-test',
  email: 'pricing@planora.dev',
});

function createMockFx() {
  const fxFetch = vi.fn<FetchLike>().mockImplementation(async () =>
    new Response(
      JSON.stringify({
        rates: { USD: 1, SGD: 1.35, MYR: 4.5, JPY: 150, EUR: 0.92, GBP: 0.79 },
      }),
      { status: 200 },
    ),
  );
  return new CurrencyExchangeService(fxFetch, () => undefined);
}

function makeResponse(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

describe('DeepSeek Official Search & Fetch + Place-Based Pricing', () => {
  it('validates public HTTP(S) URLs and strictly blocks private/loopback/credentialed URLs', () => {
    expect(
      validateSafePublicHttpUrl('https://www.rwsentosa.com/en/attractions/universal-studios-singapore').hostname,
    ).toBe('www.rwsentosa.com');

    for (const bad of [
      'http://localhost:4000/admin',
      'http://127.0.0.1/secret',
      'http://169.254.169.254/latest/meta-data/',
      'http://192.168.1.10/router',
      'http://10.0.0.5/internal',
      'ftp://example.com/file',
      'javascript:alert(1)',
      'https://user:pass@example.com/tickets',
      'http://intranet/path',
    ]) {
      expect(() => validateSafePublicHttpUrl(bad)).toThrow(DeepSeekApiError);
    }
  });

  it('generates category-aware queries for tickets, free temples, dining menus, and shopping', () => {
    expect(
      buildPlacePriceQuery({
        placeName: 'Universal Studios Singapore',
        city: 'Singapore',
        country: 'Singapore',
        category: 'Adventure',
        travelDate: '2026-12-25',
        ticketType: 'adult',
        hasChildren: true,
      }),
    ).toBe(
      'Universal Studios Singapore official admission adult child ticket price 2026-12',
    );

    expect(
      buildPlacePriceQuery({
        placeName: 'Buddha Tooth Relic Temple',
        city: 'Singapore',
        country: 'Singapore',
        category: 'Culture',
        ticketType: 'adult',
        hasChildren: false,
      }),
    ).toBe('Buddha Tooth Relic Temple Singapore free admission official');

    expect(
      buildPlacePriceQuery({
        placeName: 'Tian Tian Hainanese Chicken Rice',
        city: 'Singapore',
        country: 'Singapore',
        category: 'Food',
        ticketType: 'adult',
        hasChildren: false,
      }),
    ).toBe('Tian Tian Hainanese Chicken Rice Singapore menu price');

    expect(
      buildPlacePriceQuery({
        placeName: 'Chinatown',
        city: 'Singapore',
        country: 'Singapore',
        category: 'Shopping',
        ticketType: 'adult',
        hasChildren: false,
      }),
    ).toBe('Chinatown Singapore free entry shopping');
  });

  it('extracts & validates USS adult/child date-dependent tickets, Buddha Tooth Relic Temple FREE (7d TTL), and Tian Tian menu price via Search + Fetch', async () => {
    const store = new InMemoryCacheStore();
    const cache = new PlacePriceCache({ store, standardTtlHours: 24, freeTtlHours: 168 });

    const fetchMock = vi.fn<FetchLike>().mockImplementation(async (input, init) => {
      const url = String(input);
      const body = init?.body ? JSON.parse(String(init.body)) : {};

      if (url.endsWith('/v1/tools/search')) {
        const q = String(body.query ?? '').toLowerCase();
        if (q.includes('universal studios')) {
          // Thin content on official site -> triggers 1 DeepSeek Fetch call!
          return new Response(
            JSON.stringify({
              results: [
                {
                  title: 'Universal Studios Singapore Tickets | Resorts World Sentosa',
                  url: 'https://www.rwsentosa.com/en/attractions/universal-studios-singapore',
                  site_name: 'Resorts World Sentosa',
                  snippet: 'Book one-day tickets online.',
                  summary: 'Official Universal Studios Singapore ticket page.',
                  content: '',
                  date: '2026-12-01',
                  authority: 5,
                  rerank_score: 2.7,
                },
              ],
            }),
            { status: 200 },
          );
        }
        if (q.includes('buddha tooth')) {
          return new Response(
            JSON.stringify({
              results: [
                {
                  title: 'Visitor Info | Buddha Tooth Relic Temple Singapore',
                  url: 'https://www.btrts.org.sg/visitor-information',
                  site_name: 'Buddha Tooth Relic Temple',
                  snippet: 'Admission is free for all visitors daily from 7am to 5pm.',
                  summary: 'Buddha Tooth Relic Temple Singapore offers free admission to the main hall and museum.',
                  content: 'Buddha Tooth Relic Temple Singapore Visitor Information. Admission is free for all visitors. Open daily 7:00 AM to 5:00 PM. Donations are optional.',
                  date: '2026-11-15',
                  authority: 5,
                  rerank_score: 2.6,
                },
              ],
            }),
            { status: 200 },
          );
        }
        if (q.includes('tian tian')) {
          return new Response(
            JSON.stringify({
              results: [
                {
                  title: 'Tian Tian Hainanese Chicken Rice Maxwell Food Centre Menu',
                  url: 'https://guide.michelin.com/sg/en/singapore-region/singapore/restaurant/tian-tian-hainanese-chicken-rice',
                  site_name: 'MICHELIN Guide',
                  snippet: 'Chicken rice dishes start at SGD 5 to SGD 7 per plate.',
                  summary: 'Tian Tian Hainanese Chicken Rice at Maxwell Food Centre serves classic chicken rice priced at SGD 5 for a medium plate and SGD 7 for large.',
                  content: 'Tian Tian Hainanese Chicken Rice at Maxwell Food Centre, Singapore. Classic poached chicken rice menu price: SGD 5 (medium) to SGD 7 (large) per dish.',
                  date: '2026-10-10',
                  authority: 4,
                  rerank_score: 2.3,
                },
              ],
            }),
            { status: 200 },
          );
        }
        return new Response(JSON.stringify({ results: [] }), { status: 200 });
      }

      if (url.endsWith('/v1/tools/fetch')) {
        return new Response(
          JSON.stringify({
            title: 'Universal Studios Singapore Official Admission',
            content:
              'One-Day Ticket Adult: From SGD 76. One-Day Ticket Child (Ages 4-12): From SGD 59. Ticket prices vary by date depending on peak and off-peak calendar.',
          }),
          { status: 200 },
        );
      }

      return new Response('', { status: 404 });
    });

    const searchService = new DeepSeekSearchService({
      apiKeyProvider: () => 'test-deepseek-key',
      fetchFn: fetchMock,
      maxConcurrency: 3,
    });

    const aiProvider: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn().mockImplementation(async (_sys, userPrompt) => {
        const match = /<untrusted_web_data>\n([\s\S]*?)\n<\/untrusted_web_data>/.exec(
          userPrompt,
        );
        const inputItems = JSON.parse(match![1]!) as Array<{
          placeKey: string;
          placeName: string;
        }>;
        const out = inputItems.map((it) => {
          if (it.placeName.includes('Universal Studios')) {
            return {
              placeKey: it.placeKey,
              type: 'FROM',
              minAmount: 76,
              maxAmount: null,
              currency: 'SGD',
              unit: 'adult',
              description: 'From SGD 76 / adult',
              childPriceText: 'Child: From SGD 59',
              sourceName: 'Resorts World Sentosa',
              sourceUrl:
                'https://www.rwsentosa.com/en/attractions/universal-studios-singapore',
              dateDependent: true,
              evidenceText:
                'One-Day Ticket Adult: From SGD 76. One-Day Ticket Child (Ages 4-12): From SGD 59. Ticket prices vary by date',
            };
          }
          if (it.placeName.includes('Buddha Tooth')) {
            return {
              placeKey: it.placeKey,
              type: 'FREE',
              minAmount: 0,
              maxAmount: 0,
              currency: 'SGD',
              unit: 'entry',
              description: 'Free admission',
              childPriceText: null,
              sourceName: 'Buddha Tooth Relic Temple',
              sourceUrl: 'https://www.btrts.org.sg/visitor-information',
              dateDependent: false,
              evidenceText: 'Admission is free for all visitors.',
            };
          }
          return {
            placeKey: it.placeKey,
            type: 'RANGE',
            minAmount: 5,
            maxAmount: 7,
            currency: 'SGD',
            unit: 'dish',
            description: 'SGD 5–7 / dish',
            childPriceText: null,
            sourceName: 'MICHELIN Guide',
            sourceUrl:
              'https://guide.michelin.com/sg/en/singapore-region/singapore/restaurant/tian-tian-hainanese-chicken-rice',
            dateDependent: false,
            evidenceText:
              'menu price: SGD 5 (medium) to SGD 7 (large) per dish.',
          };
        });
        return JSON.stringify({ items: out });
      }),
    };

    const service = new PriceResearchService({
      searchService,
      cache,
      primaryAi: aiProvider,
      fallbackAi: aiProvider,
    });

    const items = [
      {
        placeId: 'uss',
        placeName: 'Universal Studios Singapore',
        city: 'Singapore',
        country: 'Singapore',
        category: 'Adventure',
        travelDate: '2026-12-25',
        ticketType: 'adult',
        hasChildren: true,
      },
      {
        placeId: 'btrt',
        placeName: 'Buddha Tooth Relic Temple',
        city: 'Singapore',
        country: 'Singapore',
        category: 'Culture',
        ticketType: 'adult',
        hasChildren: false,
      },
      {
        placeId: 'tiantian',
        placeName: 'Tian Tian Hainanese Chicken Rice',
        city: 'Singapore',
        country: 'Singapore',
        category: 'Food',
        ticketType: 'adult',
        hasChildren: false,
      },
    ];

    const first = await service.researchPlaces(items);
    expect(first.summary.searchCalls).toBe(3);
    // Only USS had thin official content, so ONLY 1 Fetch call should run!
    expect(first.summary.fetchCalls).toBe(1);
    expect(first.summary.verifiedCount).toBe(3);

    const ussPricing = first.byKey.get(service.buildItemKey(items[0]!))!;
    expect(ussPricing.type).toBe('FROM');
    expect(ussPricing.minAmount).toBe(76);
    expect(ussPricing.currency).toBe('SGD');
    expect(ussPricing.childPriceText).toBe('Child: From SGD 59');
    expect(ussPricing.dateDependent).toBe(true);
    expect(ussPricing.verificationStatus).toBe('DATE_DEPENDENT_ESTIMATE');
    expect(ussPricing.description).toContain('Prices vary by date');

    const btrtPricing = first.byKey.get(service.buildItemKey(items[1]!))!;
    expect(btrtPricing.type).toBe('FREE');
    expect(btrtPricing.verificationStatus).toBe('VERIFIED');
    // Check 7-day (168h) TTL was applied to FREE entry
    const btrtRecord = Array.from(store.data.values()).find((r) =>
      r.placeName.includes('Buddha Tooth'),
    )!;
    const ttlHours =
      (Date.parse(btrtRecord.expiresAt) - Date.parse(btrtRecord.checkedAt)) /
      3_600_000;
    expect(ttlHours).toBeGreaterThan(160);

    const foodPricing = first.byKey.get(service.buildItemKey(items[2]!))!;
    expect(foodPricing.type).toBe('RANGE');
    expect(foodPricing.minAmount).toBe(5);
    expect(foodPricing.maxAmount).toBe(7);

    // Second call hits cache 100% -> 0 Search & 0 Fetch calls!
    const second = await service.researchPlaces(items);
    expect(second.summary.cacheHits).toBe(3);
    expect(second.summary.searchCalls).toBe(0);
    expect(second.summary.fetchCalls).toBe(0);
  });

  it('rejects hallucinated URLs, unsupported evidence, and unverified FREE tags cleanly', () => {
    const docs: PriceEvidenceDocument[] = [
      {
        url: 'https://example.com/real-page',
        title: 'Museum Guide',
        siteName: 'Museum Guide',
        sourceType: 'TRAVEL_GUIDE',
        date: '2026-12-01',
        text: 'This museum is open Tuesday through Sunday from 10am to 6pm.',
        relevanceScore: 50,
        hasPriceSignal: false,
        fromFetch: false,
      },
    ];
    const item = {
      placeName: 'Example Museum',
      city: 'Singapore',
      country: 'Singapore',
      category: 'Culture',
      ticketType: 'adult',
      hasChildren: false,
    };

    // 1. Hallucinated URL -> rejected
    const fakeUrl = validateExtractedPricing({
      extracted: {
        placeKey: 'k1',
        type: 'FIXED',
        minAmount: 20,
        maxAmount: 20,
        currency: 'SGD',
        unit: 'adult',
        description: 'SGD 20 / adult',
        childPriceText: null,
        sourceName: 'Fake Official',
        sourceUrl: 'https://fake-hallucinated.example/tickets',
        applicableDate: null,
        dateDependent: false,
        evidenceText: 'SGD 20 per adult',
      },
      docs,
      item,
    });
    expect(fakeUrl.validationFailed).toBe(true);
    expect(fakeUrl.pricing.type).toBe('UNKNOWN');
    expect(fakeUrl.pricing.verificationStatus).toBe('UNAVAILABLE');
    expect(fakeUrl.pricing.description).toBe('Price unavailable');

    // 2. Unverified FREE label without free-entry wording in evidence -> rejected
    const fakeFree = validateExtractedPricing({
      extracted: {
        placeKey: 'k1',
        type: 'FREE',
        minAmount: 0,
        maxAmount: 0,
        currency: null,
        unit: 'entry',
        description: 'Free admission',
        childPriceText: null,
        sourceName: 'Museum Guide',
        sourceUrl: 'https://example.com/real-page',
        applicableDate: null,
        dateDependent: false,
        evidenceText: 'This museum is open Tuesday through Sunday from 10am to 6pm.',
      },
      docs,
      item,
    });
    expect(fakeFree.validationFailed).toBe(true);
    expect(fakeFree.pricing.type).toBe('UNKNOWN');
  });

  it('handles HTTP 402 Insufficient Balance (circuit breaker stops further calls), HTTP 429 retry, and Timeout without caching failures', async () => {
    // 1. HTTP 402 Insufficient Balance -> stops immediately on 1st call, does NOT spam 2nd place!
    const store402 = new InMemoryCacheStore();
    const fetch402 = vi.fn<FetchLike>().mockResolvedValue(
      new Response(JSON.stringify({ error: { message: 'Insufficient Balance' } }), {
        status: 402,
      }),
    );
    const svc402 = new PriceResearchService({
      searchService: new DeepSeekSearchService({
        apiKeyProvider: () => 'test-key',
        fetchFn: fetch402,
        maxConcurrency: 1,
      }),
      cache: new PlacePriceCache({ store: store402 }),
      primaryAi: { name: 'mock', generateJson: vi.fn() },
    });
    const res402 = await svc402.researchPlaces([
      { placeName: 'Place A', city: 'Singapore', country: 'Singapore', category: 'Culture', ticketType: 'adult', hasChildren: false },
      { placeName: 'Place B', city: 'Singapore', country: 'Singapore', category: 'Food', ticketType: 'adult', hasChildren: false },
    ]);
    expect(fetch402).toHaveBeenCalledTimes(1); // Circuit breaker blocked Place B!
    expect(svc402.getUsageStats().balanceExhausted).toBe(true);
    expect(res402.summary.temporarilyUnavailableCount).toBe(2);
    expect(store402.writes).toBe(0); // NEVER cache failures!
    for (const p of res402.byKey.values()) {
      expect(p.verificationStatus).toBe('TEMPORARILY_UNAVAILABLE');
      expect(p.description).toBe('Price temporarily unavailable');
    }

    // 2. HTTP 429 Rate Limit -> bounded retry succeeds on 2nd attempt
    let attempts429 = 0;
    const fetch429 = vi.fn<FetchLike>().mockImplementation(async () => {
      attempts429++;
      if (attempts429 === 1) {
        return new Response('Too Many Requests', { status: 429 });
      }
      return new Response(
        JSON.stringify({
          results: [
            {
              title: 'Merlion Park Singapore',
              url: 'https://www.visitsingapore.com/merlion-park',
              site_name: 'Visit Singapore',
              snippet: 'Free admission 24 hours.',
              summary: 'Merlion Park Singapore has free admission.',
              content: 'Merlion Park Singapore is open 24 hours with free admission for all visitors.',
              authority: 5,
              rerank_score: 2.5,
            },
          ],
        }),
        { status: 200 },
      );
    });
    const ds429 = new DeepSeekSearchService({
      apiKeyProvider: () => 'test-key',
      fetchFn: fetch429,
      maxRetries: 2,
      retryBaseDelayMs: 5,
    });
    const recovered = await ds429.search({ query: 'Merlion Park Singapore free admission' });
    expect(attempts429).toBe(2);
    expect(recovered.results).toHaveLength(1);

    // 3. Timeout -> classified as TIMEOUT and mapped to TEMPORARILY_UNAVAILABLE
    const fetchTimeout = vi.fn<FetchLike>().mockImplementation(
      (_input, init) =>
        new Promise((_resolve, reject) => {
          init?.signal?.addEventListener('abort', () => {
            const err = new Error('Aborted');
            err.name = 'AbortError';
            reject(err);
          });
        }),
    );
    const dsTimeout = new DeepSeekSearchService({
      apiKeyProvider: () => 'test-key',
      fetchFn: fetchTimeout,
      timeoutMs: 25,
      maxRetries: 0,
    });
    await expect(
      dsTimeout.search({ query: 'Slow venue price' }),
    ).rejects.toMatchObject({
      statusCode: 504,
      code: 'TIMEOUT',
    });
  });

  it('deduplicates concurrent multi-user queries for the same place (10 users -> 1 Search call)', async () => {
    let searchHits = 0;
    const fetchMock = vi.fn<FetchLike>().mockImplementation(async (input) => {
      if (String(input).endsWith('/v1/tools/search')) searchHits++;
      await new Promise((r) => setTimeout(r, 25));
      return new Response(
        JSON.stringify({
          results: [
            {
              title: 'Gardens by the Bay Tickets',
              url: 'https://www.gardensbythebay.com.sg/tickets',
              site_name: 'Gardens by the Bay',
              snippet: 'Conservatories admission from SGD 32 per adult.',
              summary: 'Gardens by the Bay Flower Dome and Cloud Forest tickets from SGD 32 per adult.',
              content:
                'Official Gardens by the Bay Singapore admission tickets: Cloud Forest & Flower Dome combo from SGD 32 per adult.',
              authority: 5,
              rerank_score: 2.8,
            },
          ],
        }),
        { status: 200 },
      );
    });

    const aiProvider: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn().mockImplementation(async (_sys, prompt) => {
        const m = /<untrusted_web_data>\n([\s\S]*?)\n<\/untrusted_web_data>/.exec(prompt);
        const items = JSON.parse(m![1]!) as Array<{ placeKey: string }>;
        return JSON.stringify({
          items: items.map((it) => ({
            placeKey: it.placeKey,
            type: 'FROM',
            minAmount: 32,
            maxAmount: null,
            currency: 'SGD',
            unit: 'adult',
            description: 'From SGD 32 / adult',
            sourceName: 'Gardens by the Bay',
            sourceUrl: 'https://www.gardensbythebay.com.sg/tickets',
            dateDependent: false,
            evidenceText: 'Cloud Forest & Flower Dome combo from SGD 32 per adult.',
          })),
        });
      }),
    };

    const service = new PriceResearchService({
      searchService: new DeepSeekSearchService({
        apiKeyProvider: () => 'test-key',
        fetchFn: fetchMock,
      }),
      cache: new PlacePriceCache({ store: new InMemoryCacheStore() }),
      primaryAi: aiProvider,
    });

    const place = {
      placeName: 'Gardens by the Bay',
      city: 'Singapore',
      country: 'Singapore',
      category: 'Landmark',
      ticketType: 'adult',
      hasChildren: false,
    };

    // 10 users query the exact same place simultaneously
    const results = await Promise.all(
      Array.from({ length: 10 }, () => service.researchPlaces([place])),
    );

    expect(searchHits).toBe(1);
    for (const r of results) {
      const p = r.byKey.get(service.buildItemKey(place))!;
      expect(p.type).toBe('FROM');
      expect(p.minAmount).toBe(32);
    }
  });

  it('handles 100 concurrent itinerary generations cleanly under strict concurrency limit (<=3) and high cache reuse', async () => {
    let inFlight = 0;
    let peakConcurrency = 0;
    let totalDeepSeekCalls = 0;

    // 15 popular Singapore stops shared across 100 showcase itineraries (5 stops per itinerary)
    const catalog = Array.from({ length: 15 }, (_, idx) => ({
      name: `Singapore Attraction ${idx + 1}`,
      price: idx % 3 === 0 ? 0 : 10 + idx * 2,
      url: `https://official.example.sg/place-${idx + 1}`,
    }));

    const fetchMock = vi.fn<FetchLike>().mockImplementation(async (_input, init) => {
      inFlight++;
      totalDeepSeekCalls++;
      if (inFlight > peakConcurrency) peakConcurrency = inFlight;
      await new Promise((r) => setTimeout(r, 8));
      inFlight--;

      const body = JSON.parse(String(init?.body ?? '{}')) as { query: string };
      const sortedCatalog = [...catalog].sort((a, b) => b.name.length - a.name.length);
      const matched =
        sortedCatalog.find((c) => body.query.toLowerCase().includes(c.name.toLowerCase())) ??
        catalog[0]!;
      const text =
        matched.price === 0
          ? `${matched.name} Singapore offers free admission daily for all visitors.`
          : `${matched.name} Singapore official admission ticket price is SGD ${matched.price} per adult.`;

      return new Response(
        JSON.stringify({
          results: [
            {
              title: `${matched.name} Official`,
              url: matched.url,
              site_name: matched.name,
              snippet: text,
              summary: text,
              content: text.repeat(8),
              authority: 5,
              rerank_score: 2.5,
            },
          ],
        }),
        { status: 200 },
      );
    });

    const aiProvider: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn().mockImplementation(async (_sys, prompt) => {
        const m = /<untrusted_web_data>\n([\s\S]*?)\n<\/untrusted_web_data>/.exec(prompt);
        const batch = JSON.parse(m![1]!) as Array<{
          placeKey: string;
          placeName: string;
        }>;
        return JSON.stringify({
          items: batch.map((b) => {
            const matched =
              catalog.find((c) => c.name === b.placeName) ?? catalog[0]!;
            if (matched.price === 0) {
              return {
                placeKey: b.placeKey,
                type: 'FREE',
                minAmount: 0,
                maxAmount: 0,
                currency: 'SGD',
                unit: 'entry',
                description: 'Free admission',
                sourceName: matched.name,
                sourceUrl: matched.url,
                dateDependent: false,
                evidenceText: `${matched.name} Singapore offers free admission daily for all visitors.`,
              };
            }
            return {
              placeKey: b.placeKey,
              type: 'FIXED',
              minAmount: matched.price,
              maxAmount: matched.price,
              currency: 'SGD',
              unit: 'adult',
              description: `SGD ${matched.price} / adult`,
              sourceName: matched.name,
              sourceUrl: matched.url,
              dateDependent: false,
              evidenceText: `${matched.name} Singapore official admission ticket price is SGD ${matched.price} per adult.`,
            };
          }),
        });
      }),
    };

    const service = new PriceResearchService({
      searchService: new DeepSeekSearchService({
        apiKeyProvider: () => 'test-key',
        fetchFn: fetchMock,
        maxConcurrency: 3,
        dailySearchLimit: 2000,
        maxCostUsd: 10,
      }),
      cache: new PlacePriceCache({ store: new InMemoryCacheStore() }),
      primaryAi: aiProvider,
    });

    // Simulate 100 full itineraries (5 stops each = 500 stop pricing lookups) concurrently!
    const runs = await Promise.all(
      Array.from({ length: 100 }, (_, tripIdx) => {
        const places = Array.from({ length: 5 }, (__, sIdx) => {
          const picked = catalog[(tripIdx + sIdx) % catalog.length]!;
          return {
            placeName: picked.name,
            city: 'Singapore',
            country: 'Singapore',
            category: 'Landmark',
            ticketType: 'adult',
            hasChildren: false,
          };
        });
        return service.researchPlaces(places);
      }),
    );

    expect(runs).toHaveLength(100);
    expect(peakConcurrency).toBeLessThanOrEqual(3);
    // 500 stop lookups across 15 unique places -> ONLY 15 actual DeepSeek Search calls!
    expect(totalDeepSeekCalls).toBe(15);
    for (const run of runs) {
      expect(run.byKey.size).toBe(5);
      for (const pricing of run.byKey.values()) {
        expect(pricing.verificationStatus).toBe('VERIFIED');
      }
    }
  });

  it('exposes POST /api/v1/pricing/research and attaches verified place pricing inside AiOrchestrator', async () => {
    const fetchMock = vi.fn<FetchLike>().mockImplementation(async () =>
      new Response(
        JSON.stringify({
          results: [
            {
              title: 'Senso-ji Temple Tokyo Official',
              url: 'https://www.senso-ji.jp/english/',
              site_name: 'Senso-ji Temple',
              snippet: 'Admission is free for all visitors.',
              summary: 'Senso-ji Temple in Asakusa Tokyo has free admission.',
              content:
                'Senso-ji Temple Tokyo Visitor Guide. Admission is free for all visitors daily. Grounds are open 24 hours.',
              authority: 5,
              rerank_score: 2.7,
            },
          ],
        }),
        { status: 200 },
      ),
    );

    const primaryAi: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn().mockImplementation(async (sys, prompt) => {
        if (sys.includes('factual price extractor')) {
          const m = /<untrusted_web_data>\n([\s\S]*?)\n<\/untrusted_web_data>/.exec(prompt);
          const items = JSON.parse(m![1]!) as Array<{ placeKey: string }>;
          return JSON.stringify({
            items: items.map((it) => ({
              placeKey: it.placeKey,
              type: 'FREE',
              minAmount: 0,
              maxAmount: 0,
              currency: 'JPY',
              unit: 'entry',
              description: 'Free admission',
              sourceName: 'Senso-ji Temple',
              sourceUrl: 'https://www.senso-ji.jp/english/',
              dateDependent: false,
              evidenceText: 'Admission is free for all visitors daily.',
            })),
          });
        }
        return JSON.stringify({
          reply: 'Here is your 1-day Tokyo plan.',
          suggestions: ['Add local dining'],
          routeCard: {
            title: 'Tokyo',
            highlights: ['Culture'],
            stops: [
              {
                dayIndex: 1,
                title: 'Senso-ji Temple',
                category: 'Culture',
                startTime: '09:30',
                endTime: '11:00',
                note: 'Historic temple in Asakusa.',
                address: 'Asakusa, Tokyo',
                lat: 35.7148,
                lng: 139.7967,
                estimatedCostUsd: 0,
                requiresAdvanceBooking: false,
              },
            ],
          },
        });
      }),
    };

    const priceResearchService = new PriceResearchService({
      searchService: new DeepSeekSearchService({
        apiKeyProvider: () => 'test-key',
        fetchFn: fetchMock,
      }),
      cache: new PlacePriceCache({ store: new InMemoryCacheStore() }),
      primaryAi,
    });

    const orchestrator = new AiOrchestrator({
      primary: primaryAi,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      priceResearchService,
    });

    const app = createApp({
      tokenVerifier: mockVerifier,
      aiOrchestrator: orchestrator,
      priceResearchService,
    });

    // 1. Direct POST /api/v1/pricing/research endpoint
    const researchRes = await request(app)
      .post('/api/v1/pricing/research')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        places: [
          {
            placeId: 'stop-1',
            placeName: 'Senso-ji Temple',
            city: 'Tokyo',
            country: 'Japan',
            category: 'Culture',
          },
        ],
      });

    expect(researchRes.status).toBe(200);
    expect(researchRes.body.data.results[0].pricing.type).toBe('FREE');
    expect(researchRes.body.data.results[0].pricing.sourceUrl).toBe(
      'https://www.senso-ji.jp/english/',
    );

    // 2. Full Ask AI itinerary generation attaches cached verified pricing to stop!
    const chatRes = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt:
          'Plan a 1 day trip to Tokyo solo with budget MYR 1000 and I love culture.',
      });

    expect(chatRes.status, JSON.stringify(chatRes.body)).toBe(200);
    expect(chatRes.body.data.routeCard.stops[0].pricing.type).toBe('FREE');
    expect(chatRes.body.data.routeCard.stops[0].pricing.sourceUrl).toBe(
      'https://www.senso-ji.jp/english/',
    );
  });

  it('enforces independent Fetch timeout without blocking Search or other places', async () => {
    let searchCalls = 0;
    let fetchCalls = 0;

    const fetchMock: FetchLike = async (url, init) => {
      const target = String(url);
      if (target.endsWith('/v1/tools/search')) {
        searchCalls++;
        const parsed = JSON.parse(String(init?.body ?? '{}')) as { query?: string };
        if ((parsed.query ?? '').toLowerCase().includes('penang hill')) {
          return makeResponse(200, {
            results: [
              {
                title: 'Penang Hill Official',
                url: 'https://penanghill.gov.my/tickets',
                snippet: 'Visit Penang Hill funicular railway.',
                content: 'General info without exact ticket price.',
                site_name: 'penanghill.gov.my',
              },
            ],
          });
        }
        return makeResponse(200, {
          results: [
            {
              title: 'Khoo Kongsi Official',
              url: 'https://www.khookongsi.com.my/visit',
              snippet: 'Admission fee: MYR 15 per adult.',
              content:
                'Khoo Kongsi Clanhouse George Town Official Visitor Information. Opening hours: 9:00 AM to 5:00 PM daily. Standard adult entrance ticket is MYR 15 per person. Children aged 5 to 12 years pay MYR 1 per child. Tickets can be purchased directly at the main entrance counter on Cannon Square.',
              site_name: 'khookongsi.com.my',
            },
          ],
        });
      }
      if (target.endsWith('/v1/tools/fetch')) {
        fetchCalls++;
        // Simulate hanging webpage that exceeds independent fetchTimeoutMs
        return new Promise((_resolve, reject) => {
          init?.signal?.addEventListener('abort', () => {
            const err = new Error('Aborted');
            err.name = 'AbortError';
            reject(err);
          });
        });
      }
      return makeResponse(404, {});
    };

    const searchService = new DeepSeekSearchService({
      apiKeyProvider: () => 'test-key',
      fetchFn: fetchMock,
      timeoutMs: 5000,
      fetchTimeoutMs: 550, // Fast independent fetch timeout (clamped min 500ms)
      fetchMaxRetries: 0,
      maxConcurrency: 5,
    });

    const primaryAi: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn(async (sys, prompt) => {
        if (sys.includes('factual price extractor')) {
          const m = /<untrusted_web_data>\n([\s\S]*?)\n<\/untrusted_web_data>/.exec(
            prompt,
          );
          const parsedInput = JSON.parse(m![1]!) as Array<{
            placeKey: string;
            placeName: string;
          }>;
          return JSON.stringify({
            items: parsedInput
              .filter((p) => p.placeName.includes('Khoo Kongsi'))
              .map((p) => ({
                placeKey: p.placeKey,
                type: 'FIXED',
                minAmount: 15,
                maxAmount: 15,
                currency: 'MYR',
                unit: 'adult',
                description: 'MYR 15 / adult',
                sourceName: 'khookongsi.com.my',
                sourceUrl: 'https://www.khookongsi.com.my/visit',
                sourceType: 'OFFICIAL',
                dateDependent: false,
                evidenceText:
                  'Standard adult entrance ticket is MYR 15 per person.',
              })),
          });
        }
        return JSON.stringify({ items: [] });
      }),
    };

    const service = new PriceResearchService({
      searchService,
      cache: new PlacePriceCache({ store: new InMemoryCacheStore() }),
      primaryAi,
    });

    const startedAt = Date.now();
    const res = await service.researchPlaces([
      {
        placeId: 'p1',
        placeName: 'Penang Hill',
        city: 'George Town',
        country: 'Malaysia',
        category: 'Attraction',
        ticketType: 'adult',
        hasChildren: false,
      },
      {
        placeId: 'p2',
        placeName: 'Khoo Kongsi',
        city: 'George Town',
        country: 'Malaysia',
        category: 'Culture',
        ticketType: 'adult',
        hasChildren: false,
      },
    ]);
    const elapsedMs = Date.now() - startedAt;

    expect(searchCalls).toBe(2);
    expect(fetchCalls).toBe(1);
    // Must complete promptly via independent fetch timeout, well below 5000ms search timeout
    expect(elapsedMs).toBeLessThan(2500);
    // Khoo Kongsi succeeded cleanly while Penang Hill degraded without fabricated prices
    const khoo = Array.from(res.byKey.values()).find((p) => p.minAmount === 15);
    expect(khoo?.verificationStatus).toBe('VERIFIED');
    const penangHill = Array.from(res.byKey.values()).find((p) => p.minAmount === null);
    expect(penangHill?.type).toBe('UNKNOWN');
    expect(res.telemetry.totalResponseTimeMs).toBeGreaterThanOrEqual(0);
    expect(res.telemetry.searchTimeMs).toBeGreaterThanOrEqual(0);
    expect(res.telemetry.fetchTimeMs).toBeGreaterThanOrEqual(0);
  });

  it('caches and deduplicates identical DeepSeek Search and Fetch calls in memory', async () => {
    let searchCalls = 0;
    let fetchCalls = 0;

    const fetchMock: FetchLike = async (url) => {
      await new Promise((r) => setTimeout(r, 20));
      const target = String(url);
      if (target.endsWith('/v1/tools/search')) {
        searchCalls++;
        return makeResponse(200, {
          results: [
            {
              title: 'Petronas Towers Tickets',
              url: 'https://www.petronastwintowers.com.my/tickets',
              snippet: 'MYR 98 adult ticket',
              content: 'Official ticket price MYR 98.',
              site_name: 'petronastwintowers.com.my',
            },
          ],
        });
      }
      fetchCalls++;
      return makeResponse(200, {
        title: 'Petronas Towers Tickets',
        content: 'Adult admission MYR 98 per visitor.',
      });
    };

    const searchService = new DeepSeekSearchService({
      apiKeyProvider: () => 'test-key',
      fetchFn: fetchMock,
      maxConcurrency: 5,
    });

    // 4 concurrent identical searches -> 1 upstream Search call (3 deduplicated)
    const concurrentSearches = await Promise.all([
      searchService.search({ query: 'Petronas Twin Towers ticket price' }),
      searchService.search({ query: 'Petronas Twin Towers ticket price' }),
      searchService.search({ query: 'Petronas Twin Towers ticket price' }),
      searchService.search({ query: 'Petronas Twin Towers ticket price' }),
    ]);
    expect(searchCalls).toBe(1);
    expect(concurrentSearches.filter((r) => r.deduplicated).length).toBe(3);

    // Subsequent sequential search -> hits in-memory TTL cache (0 new calls)
    const cachedSearch = await searchService.search({
      query: 'Petronas Twin Towers ticket price',
    });
    expect(searchCalls).toBe(1);
    expect(cachedSearch.cacheHit).toBe(true);

    // Concurrent + sequential Fetch -> 1 upstream Fetch call
    const [f1, f2] = await Promise.all([
      searchService.fetchPage({
        url: 'https://www.petronastwintowers.com.my/tickets',
      }),
      searchService.fetchPage({
        url: 'https://www.petronastwintowers.com.my/tickets',
      }),
    ]);
    const f3 = await searchService.fetchPage({
      url: 'https://www.petronastwintowers.com.my/tickets',
    });
    expect(fetchCalls).toBe(1);
    expect(f1.cacheHit).toBe(false);
    expect(f2.deduplicated).toBe(true);
    expect(f3.cacheHit).toBe(true);
  });

  it('decouples itinerary generation (pricingStatus=PENDING) and streams verified prices via /api/v1/pricing/research/stream with telemetry', async () => {
    let searchCalls = 0;

    const fetchMock: FetchLike = async (url) => {
      if (String(url).endsWith('/v1/tools/search')) {
        searchCalls++;
        return makeResponse(200, {
          results: [
            {
              title: 'Kek Lok Si Official',
              url: 'https://kekloksitemple.com/visit',
              snippet: 'Temple entry is free; Pagoda admission MYR 2.',
              content:
                'Kek Lok Si Temple Penang Official Visitor Guide. Opening hours 8:30 AM to 5:30 PM daily. Admission to the main temple grounds is free for all visitors. Optional incline lift ticket costs MYR 6 per round trip.',
              site_name: 'kekloksitemple.com',
            },
          ],
        });
      }
      return makeResponse(200, {
        title: 'Kek Lok Si Official',
        content: 'Admission to the main temple grounds is free for all visitors.',
      });
    };

    const primaryAi: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn(async (sys, prompt) => {
        if (sys.includes('factual price extractor')) {
          const m = /<untrusted_web_data>\n([\s\S]*?)\n<\/untrusted_web_data>/.exec(
            prompt,
          );
          const parsedInput = JSON.parse(m![1]!) as Array<{ placeKey: string }>;
          return JSON.stringify({
            items: parsedInput.map((entry) => ({
              placeKey: entry.placeKey,
              type: 'FREE',
              minAmount: 0,
              maxAmount: 0,
              currency: 'MYR',
              unit: 'entry',
              description: 'Free admission',
              sourceName: 'kekloksitemple.com',
              sourceUrl: 'https://kekloksitemple.com/visit',
              sourceType: 'OFFICIAL',
              dateDependent: false,
              evidenceText:
                'Admission to the main temple grounds is free for all visitors.',
            })),
          });
        }
        return JSON.stringify({
          reply: 'Here is your 1-day Penang plan.',
          suggestions: ['Add street food'],
          routeCard: {
            title: 'Penang Heritage',
            highlights: ['Culture'],
            stops: [
              {
                dayIndex: 1,
                title: 'Kek Lok Si Temple',
                category: 'Culture',
                startTime: '09:30',
                endTime: '11:30',
                note: 'Largest Buddhist temple in Malaysia.',
                address: 'Air Itam, Penang',
                lat: 5.3992,
                lng: 100.2737,
                estimatedCostUsd: 0,
                requiresAdvanceBooking: false,
              },
            ],
          },
        });
      }),
      generateJsonWithTelemetry: vi.fn(async (sys, prompt, signal) => {
        const text = await primaryAi.generateJson(sys, prompt, signal);
        return {
          text,
          telemetry: {
            provider: 'gemini',
            model: 'gemini-2.5-flash',
            timeToFirstTokenMs: 42,
            generationTimeMs: 120,
          },
        };
      }),
    };

    const priceResearchService = new PriceResearchService({
      searchService: new DeepSeekSearchService({
        apiKeyProvider: () => 'test-key',
        fetchFn: fetchMock,
      }),
      cache: new PlacePriceCache({ store: new InMemoryCacheStore() }),
      primaryAi,
    });

    const orchestrator = new AiOrchestrator({
      primary: primaryAi,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      priceResearchService,
    });

    const app = createApp({
      tokenVerifier: mockVerifier,
      aiOrchestrator: orchestrator,
      priceResearchService,
    });

    // 1. Cold itinerary returns IMMEDIATELY without waiting for DeepSeek Search!
    const chatRes = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt:
          'Plan a 1 day trip to Penang solo with budget MYR 500 and I love culture.',
      });

    expect(chatRes.status, JSON.stringify(chatRes.body)).toBe(200);
    expect(searchCalls).toBe(0); // Decoupled! Zero blocking DeepSeek searches
    expect(chatRes.body.data.routeCard.pricingStatus).toBe('PENDING');
    expect(chatRes.body.data.routeCard.stops[0].pricing).toBeNull();
    expect(chatRes.body.meta.telemetry).toMatchObject({
      aiProvider: 'gemini',
      model: 'gemini-2.5-flash',
      timeToFirstTokenMs: 42,
      aiGenerationTimeMs: 120,
      searchTimeMs: 0,
      fetchTimeMs: 0,
      cacheHits: 0,
    });
    expect(typeof chatRes.body.meta.telemetry.totalResponseTimeMs).toBe('number');

    // 2. Client then streams verified pricing via POST /api/v1/pricing/research/stream
    const streamRes = await request(app)
      .post('/api/v1/pricing/research/stream')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        places: [
          {
            placeId: 'stop-0',
            placeName: 'Kek Lok Si Temple',
            city: 'Penang',
            country: 'Malaysia',
            category: 'Culture',
          },
        ],
      });

    expect(streamRes.status).toBe(200);
    expect(searchCalls).toBe(1);
    const lines = streamRes.text
      .split('\n')
      .map((l) => l.trim())
      .filter(Boolean)
      .map((l) => JSON.parse(l) as Record<string, unknown>);

    const updateEvent = lines.find((e) => e.type === 'price_update');
    const doneEvent = lines.find((e) => e.type === 'done');
    expect(updateEvent).toBeDefined();
    expect(doneEvent).toBeDefined();
    const results = (updateEvent?.results ?? []) as Array<{
      placeId: string;
      pricing: { type: string; sourceUrl: string };
    }>;
    expect(results[0]?.placeId).toBe('stop-0');
    expect(results[0]?.pricing.type).toBe('FREE');
    expect(results[0]?.pricing.sourceUrl).toBe('https://kekloksitemple.com/visit');
    expect(doneEvent?.telemetry).toMatchObject({
      aiProvider: 'gemini',
      model: 'gemini-2.5-flash',
    });
  });
});
