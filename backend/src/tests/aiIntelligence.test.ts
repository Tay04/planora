import request from 'supertest';
import { describe, expect, it, vi } from 'vitest';
import { createApp } from '../app.js';
import { ProviderError } from '../services/ai/gemini.js';
import { classifyAiIntent } from '../services/ai/intentRouter.js';
import { AiOrchestrator } from '../services/ai/orchestrator.js';
import {
  TRAVEL_PREFERENCES_SETUP_PROMPT_MESSAGE,
  UserPreferencesService,
} from '../services/ai/preferencesService.js';
import type { AiTextProvider, TravelTasteInput } from '../services/ai/schemas.js';
import { CurrencyExchangeService } from '../services/currency/fxService.js';
import { GeoapifyService, type FetchLike } from '../services/geo/geoapify.js';
import {
  FirestorePlacePriceStore,
  PlacePriceCache,
} from '../services/pricing/price-cache.js';
import { PriceResearchService } from '../services/pricing/price-research.js';
import { DeepSeekSearchService } from '../services/search/deepseek-search.js';

const mockVerifier = async () => ({
  uid: 'user-intel-test',
  email: 'alex@planora.dev',
});

function createMockFx() {
  const fxFetch = vi.fn<FetchLike>().mockResolvedValue(
    new Response(
      JSON.stringify({
        rates: { USD: 1, MYR: 4.5, JPY: 150, SGD: 1.35, EUR: 0.92 },
      }),
      { status: 200 },
    ),
  );
  return new CurrencyExchangeService(fxFetch, () => undefined);
}

function createMockImageFetch() {
  return vi.fn<FetchLike>().mockResolvedValue(
    new Response(
      JSON.stringify({
        thumbnail: { source: 'https://upload.wikimedia.org/city-thumb.jpg' },
      }),
      { status: 200 },
    ),
  );
}

const sampleDestinationJson = JSON.stringify({
  reply: 'Here are three great destinations matching your request.',
  destinations: [
    {
      city: 'Kyoto',
      country: 'Japan',
      interestTags: ['Culture', 'Food'],
      highlights: ['Historic shrines', 'Traditional tea houses'],
      whyRecommended: 'Blends serene temples with iconic seasonal cuisine.',
      popularAttractions: ['Fushimi Inari Taisha', 'Gion'],
      bestTimeToVisit: 'March-May or October-November',
      estimatedBudgetRange: 'Approx. US$100-150 / person / day (est.)',
    },
    {
      city: 'George Town',
      country: 'Malaysia',
      interestTags: ['Food', 'Culture'],
      highlights: ['UNESCO heritage streets', 'Legendary hawker stalls'],
      whyRecommended: 'Walkable cultural quarter with unbeatable local food.',
      popularAttractions: ['Armenian Street', 'Khoo Kongsi'],
      bestTimeToVisit: 'December-March',
      estimatedBudgetRange: 'Approx. US$45-70 / person / day (est.)',
    },
    {
      city: 'Queenstown',
      country: 'New Zealand',
      interestTags: ['Adventure', 'Relaxation'],
      highlights: ['Alpine hiking trails', 'Lake Wakatipu views'],
      whyRecommended: 'Top destination for outdoor adventure and mountain scenery.',
      popularAttractions: ['Milford Sound', 'Skyline Gondola'],
      bestTimeToVisit: 'December-February',
      estimatedBudgetRange: 'Approx. US$140-210 / person / day (est.)',
    },
  ],
});

describe('Planora AI Intelligence, Intent Routing, Preferences Validation & Web Search', () => {
  it('1. Unset Travel Preferences + Personalized Recommendations returns TRAVEL_PREFERENCES_SETUP with exact message', async () => {
    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn(),
    };
    const prefsService = new UserPreferencesService({
      // Empty arrays / empty doc in Firestore MUST be treated as NOT_SET
      loader: async () => ({
        companions: [],
        interests: [],
        surprises: [],
        avoidances: [],
        specialNeeds: [],
      }),
    });

    const orchestrator = new AiOrchestrator({
      primary,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      preferencesService: prefsService,
      imageFetch: createMockImageFetch(),
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt: 'Recommend destinations based on my travel preferences',
        structuredSelection: { destinationAction: 'RECOMMEND' },
      });

    expect(res.status).toBe(200);
    expect(res.body.data.intent).toBe('PERSONALIZED_RECOMMENDATION');
    expect(res.body.data.responseType).toBe('TRAVEL_PREFERENCES_SETUP');
    expect(res.body.data.uiAction).toBe('TRAVEL_PREFERENCES_SETUP');
    expect(res.body.data.preferencesStatus).toBe('NOT_SET');
    expect(res.body.data.reply).toBe(TRAVEL_PREFERENCES_SETUP_PROMPT_MESSAGE);
    expect(res.body.data.pendingRequestPrompt).toBe(
      'Recommend destinations based on my travel preferences',
    );
    expect(res.body.data.destinationRecommendations).toEqual([]);
    expect(primary.generateJson).not.toHaveBeenCalled();
  });

  it('2. Completed Travel Preferences in Firestore generates personalized destinations using real saved preferences', async () => {
    let capturedPrompt = '';
    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn().mockImplementation(async (_sys, user) => {
        capturedPrompt = user;
        return sampleDestinationJson;
      }),
    };
    const prefsService = new UserPreferencesService({
      loader: async () => ({
        companions: ['Partner / Couple'],
        interests: ['Local Food', 'Heritage Walks'],
        surprises: ['Hidden Neighborhood Gems'],
        avoidances: ['Early 6 AM Starts'],
        specialNeeds: ['Halal-Friendly'],
      }),
    });

    const orchestrator = new AiOrchestrator({
      primary,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      preferencesService: prefsService,
      imageFetch: createMockImageFetch(),
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt: 'Recommend destinations based on my travel preferences',
      });

    expect(res.status).toBe(200);
    expect(res.body.data.intent).toBe('PERSONALIZED_RECOMMENDATION');
    expect(res.body.data.responseType).toBe('DESTINATION_RECOMMENDATIONS');
    expect(res.body.data.preferencesStatus).toBe('COMPLETED');
    expect(res.body.data.destinationRecommendations.length).toBeGreaterThanOrEqual(3);
    expect(capturedPrompt).toContain('Halal-Friendly');
    expect(capturedPrompt).toContain('Local Food');
  });

  it('3. Continue without preferences returns general destination recommendations without claiming profile personalization', async () => {
    let capturedPrompt = '';
    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn().mockImplementation(async (_sys, user) => {
        capturedPrompt = user;
        return sampleDestinationJson;
      }),
    };
    const prefsService = new UserPreferencesService({
      loader: async () => null, // NOT_SET in Firestore
    });

    const orchestrator = new AiOrchestrator({
      primary,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      preferencesService: prefsService,
      imageFetch: createMockImageFetch(),
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt: 'Continue without preferences',
        structuredSelection: {
          destinationAction: 'CONTINUE_WITHOUT_PREFERENCES',
          ignorePreferences: true,
          originalRequestPrompt:
            'Recommend destinations based on my travel preferences',
        },
      });

    expect(res.status).toBe(200);
    expect(res.body.data.intent).toBe('DESTINATION_RECOMMENDATION');
    expect(res.body.data.responseType).toBe('DESTINATION_RECOMMENDATIONS');
    expect(res.body.data.uiAction).toBe('DESTINATION_RECOMMENDATIONS');
    expect(res.body.data.preferencesStatus).toBe('NOT_SET');
    expect(capturedPrompt).toContain('Recommendation Mode: GENERAL');
    expect(capturedPrompt).toContain('DO NOT claim these were personalized');
  });

  it('4 & 5. Completing and modifying Travel Preferences immediately updates AI context, while explicit prompt overrides Profile', async () => {
    let storedTaste: Partial<TravelTasteInput> | null = null;
    const capturedPrompts: string[] = [];

    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn().mockImplementation(async (_sys, user) => {
        capturedPrompts.push(user);
        return sampleDestinationJson;
      }),
    };
    const prefsService = new UserPreferencesService({
      loader: async () => storedTaste,
    });

    const orchestrator = new AiOrchestrator({
      primary,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      preferencesService: prefsService,
      imageFetch: createMockImageFetch(),
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    // Before saving -> blocked with TRAVEL_PREFERENCES_SETUP
    const before = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: 'Recommend destinations based on my travel preferences' });
    expect(before.body.data.uiAction).toBe('TRAVEL_PREFERENCES_SETUP');

    // User completes preferences in Profile -> saved to Firestore
    storedTaste = {
      companions: ['Solo'],
      interests: ['Heritage & Culture'],
      surprises: [],
      avoidances: [],
      specialNeeds: [],
    };
    const afterSave = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: 'Recommend destinations based on my travel preferences' });
    expect(afterSave.body.data.uiAction).toBe('DESTINATION_RECOMMENDATIONS');
    expect(capturedPrompts[0]).toContain('Heritage & Culture');

    // User modifies preferences + asks explicitly for Adventure -> latest profile loaded AND explicit Adventure has highest priority
    storedTaste = {
      companions: ['Friends'],
      interests: ['Heritage & Culture'],
      surprises: ['Scenic Detours'],
      avoidances: [],
      specialNeeds: [],
    };
    const overrideRes = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt:
          'Recommend adventure and hiking destinations for me based on my preferences',
      });
    expect(overrideRes.body.data.uiAction).toBe('DESTINATION_RECOMMENDATIONS');
    expect(capturedPrompts[1]).toContain('Friends');
    expect(capturedPrompts[1]).toContain('HIGHEST PRIORITY');
    expect(capturedPrompts[1]).toContain('Adventure');
  });

  it('6. "Malaysia must visit places" answers directly via DeepSeek Search with verified Attraction List (never asks which city)', async () => {
    const deepSeekFetch = vi.fn<FetchLike>().mockResolvedValue(
      new Response(
        JSON.stringify({
          results: [
            {
              title: 'Top Attractions in Malaysia - Tourism Malaysia',
              url: 'https://www.malaysia.travel/explore',
              snippet: 'Explore Kuala Lumpur, Penang, Melaka, Langkawi and Sabah.',
              summary: 'Official Malaysia attractions guide.',
              content: 'Petronas Twin Towers, George Town, Langkawi, Mount Kinabalu.',
              site_name: 'Tourism Malaysia',
              authority: 0.95,
              rerank_score: 0.92,
            },
          ],
        }),
        { status: 200 },
      ),
    );
    const searchService = new DeepSeekSearchService({
      apiKeyProvider: () => 'test-deepseek-key',
      enabled: true,
      fetchFn: deepSeekFetch,
    });

    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn().mockResolvedValue(
        JSON.stringify({
          reply:
            'Here are top must-visit places across Malaysia spanning cities, heritage towns, and islands.',
          attractions: [
            {
              name: 'Petronas Twin Towers',
              location: 'Kuala Lumpur',
              description: 'Iconic twin skyscrapers with a skybridge and city skyline views.',
              category: 'Landmark',
              sourceUrl: 'https://www.malaysia.travel/explore',
              sourceName: 'Tourism Malaysia',
            },
            {
              name: 'George Town UNESCO Heritage Zone',
              location: 'Penang',
              description: 'Historic shophouses, vibrant street art, and famous hawker food.',
              category: 'Culture',
              sourceUrl: 'https://www.malaysia.travel/explore',
              sourceName: 'Tourism Malaysia',
            },
            {
              name: 'Langkawi SkyCab & Sky Bridge',
              location: 'Kedah',
              description: 'Scenic cable car and suspension bridge overlooking rainforests and sea.',
              category: 'Nature',
              // Deliberate hallucinated URL to confirm backend strips unverified URLs!
              sourceUrl: 'https://fake-hallucinated-url.example/langkawi',
              sourceName: 'Fake Blog',
            },
          ],
          suggestions: ['Best food in Penang', 'Plan a 3-day trip to Kuala Lumpur'],
        }),
      ),
    };

    const orchestrator = new AiOrchestrator({
      primary,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      searchService,
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: 'Malaysia must visit places' });

    expect(res.status).toBe(200);
    expect(res.body.data.intent).toBe('ATTRACTION_RECOMMENDATION');
    expect(res.body.data.responseType).toBe('ATTRACTION_LIST');
    expect(res.body.data.uiAction).toBe('NONE');
    expect(res.body.data.reply).not.toContain('Which city in Malaysia');
    expect(res.body.data.attractions).toHaveLength(3);
    expect(res.body.data.attractions[0].sourceUrl).toBe(
      'https://www.malaysia.travel/explore',
    );
    expect(res.body.data.attractions[0].verified).toBe(true);
    // Hallucinated URL MUST be stripped!
    expect(res.body.data.attractions[2].sourceUrl).toBeNull();
    expect(res.body.data.attractions[2].verified).toBe(false);
    expect(deepSeekFetch).toHaveBeenCalledTimes(1);
  });

  it('7 & 8. "Japan must visit places" and "Best food in Penang" answer directly without entering itinerary wizard', async () => {
    const deepSeekFetch = vi.fn<FetchLike>().mockResolvedValue(
      new Response(
        JSON.stringify({
          results: [
            {
              title: 'Official Guide',
              url: 'https://www.japan.travel/en/destinations/',
              snippet: 'Tokyo, Kyoto, Osaka, Mount Fuji.',
              summary: 'Japan highlights.',
              content: 'Top sights across Japan and Penang food.',
              site_name: 'JNTO',
            },
          ],
        }),
        { status: 200 },
      ),
    );
    const searchService = new DeepSeekSearchService({
      apiKeyProvider: () => 'test-deepseek-key',
      enabled: true,
      fetchFn: deepSeekFetch,
    });
    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi
        .fn()
        .mockResolvedValueOnce(
          JSON.stringify({
            reply: 'Here are iconic must-visit destinations across Japan.',
            attractions: [
              {
                name: 'Fushimi Inari Taisha',
                location: 'Kyoto',
                description: 'Famous hillside Shinto shrine lined with thousands of vermilion torii gates.',
                category: 'Culture',
                sourceUrl: 'https://www.japan.travel/en/destinations/',
                sourceName: 'JNTO',
              },
              {
                name: 'Shibuya & Meiji Jingu',
                location: 'Tokyo',
                description: 'Forested Shinto shrine steps away from Tokyo’s iconic crossing.',
                category: 'Landmark',
                sourceUrl: 'https://www.japan.travel/en/destinations/',
                sourceName: 'JNTO',
              },
            ],
            suggestions: ['Plan a 5-day trip to Kyoto'],
          }),
        )
        .mockResolvedValueOnce(
          JSON.stringify({
            reply: 'Penang is famous for its street food and hawker classics.',
            attractions: [
              {
                name: 'Penang Road Famous Teochew Chendul',
                location: 'George Town, Penang',
                description: 'Iconic shaved ice dessert with pandan jelly, red beans, and gula melaka.',
                category: 'Food',
                sourceUrl: null,
                sourceName: null,
              },
              {
                name: 'Siam Road Charcoal Char Kuey Teow',
                location: 'George Town, Penang',
                description: 'Smoky wok-fried flat rice noodles cooked over charcoal with prawns.',
                category: 'Food',
                sourceUrl: null,
                sourceName: null,
              },
            ],
            suggestions: ['Plan a 3-day trip to Penang'],
          }),
        ),
    };

    const orchestrator = new AiOrchestrator({
      primary,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      searchService,
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const japanRes = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: 'Japan must visit places' });

    expect(japanRes.status).toBe(200);
    expect(japanRes.body.data.intent).toBe('ATTRACTION_RECOMMENDATION');
    expect(japanRes.body.data.responseType).toBe('ATTRACTION_LIST');
    expect(japanRes.body.data.uiAction).toBe('NONE');

    const penangFoodRes = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: 'Best food in Penang' });

    expect(penangFoodRes.status).toBe(200);
    expect(penangFoodRes.body.data.intent).toBe('ATTRACTION_RECOMMENDATION');
    expect(penangFoodRes.body.data.responseType).toBe('ATTRACTION_LIST');
    expect(penangFoodRes.body.data.attractions[0].category).toBe('Food');
  });

  it('9. "Plan a 3-day trip to Penang" enters itinerary planning workflow cleanly and preserves destination + duration', async () => {
    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn(),
    };
    const orchestrator = new AiOrchestrator({
      primary,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: 'Plan a 3-day trip to Penang' });

    expect(res.status).toBe(200);
    expect(res.body.data.intent).toBe('ITINERARY_GENERATION');
    expect(res.body.data.responseType).toBe('CLARIFICATION');
    expect(res.body.data.planningState.destination).toContain('Penang');
    expect(res.body.data.planningState.tripDuration).toBe(3);
    expect(res.body.data.uiAction).toBe('GROUP_SIZE_SELECTOR');
  });

  it('10. "How much is Universal Studios Singapore?" routes to PLACE_PRICE_INQUIRY using PriceResearchService', async () => {
    const deepSeekFetch = vi.fn<FetchLike>().mockResolvedValue(
      new Response(
        JSON.stringify({
          results: [
            {
              title: 'Universal Studios Singapore Official Tickets',
              url: 'https://www.rwsentosa.com/en/attractions/universal-studios-singapore/tickets',
              snippet: 'One-Day Ticket Adult from SGD 83.',
              summary: 'Universal Studios Singapore One-Day Adult ticket starts from SGD 83.',
              content: 'One-Day Ticket Adult from SGD 83, Child from SGD 62.',
              site_name: 'Resorts World Sentosa',
              authority: 0.96,
              rerank_score: 0.95,
            },
          ],
        }),
        { status: 200 },
      ),
    );
    const searchService = new DeepSeekSearchService({
      apiKeyProvider: () => 'test-deepseek-key',
      enabled: true,
      fetchFn: deepSeekFetch,
    });
    const pricingExtractorAi: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn().mockImplementation(async (_sys, userPrompt) => {
        const match = /<untrusted_web_data>\n([\s\S]*?)\n<\/untrusted_web_data>/.exec(
          userPrompt,
        );
        const inputItems = JSON.parse(match![1]!) as Array<{
          placeKey: string;
          placeName: string;
        }>;
        return JSON.stringify({
          items: inputItems.map((it) => ({
            placeKey: it.placeKey,
            type: 'FROM',
            minAmount: 83,
            maxAmount: null,
            currency: 'SGD',
            unit: 'adult',
            description: 'From SGD 83 / adult',
            childPriceText: 'Child from SGD 62',
            sourceName: 'Resorts World Sentosa',
            sourceUrl:
              'https://www.rwsentosa.com/en/attractions/universal-studios-singapore/tickets',
            dateDependent: true,
            evidenceText: 'One-Day Ticket Adult from SGD 83',
          })),
        });
      }),
    };
    const priceResearchService = new PriceResearchService({
      searchService,
      cache: new PlacePriceCache({
        enabled: true,
        store: new FirestorePlacePriceStore(() => null),
      }),
      primaryAi: pricingExtractorAi,
      fallbackAi: pricingExtractorAi,
      maxFetchesPerPlace: 0,
    });

    const orchestrator = new AiOrchestrator({
      primary: pricingExtractorAi,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      priceResearchService,
      searchService,
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: 'How much is Universal Studios Singapore?' });

    expect(res.status).toBe(200);
    expect(res.body.data.intent).toBe('PLACE_PRICE_INQUIRY');
    expect(res.body.data.responseType).toBe('PLACE_PRICING');
    expect(res.body.data.pricingCards).toHaveLength(1);
    expect(res.body.data.pricingCards[0].pricing.currency).toBe('SGD');
    expect(res.body.data.pricingCards[0].pricing.minAmount).toBe(83);
    expect(res.body.data.pricingCards[0].pricing.sourceUrl).toBe(
      'https://www.rwsentosa.com/en/attractions/universal-studios-singapore/tickets',
    );
    expect(res.body.data.reply).toContain('SGD 83');
  });

  it('11. Switching topic mid-planning answers directly without forcing itinerary steps and preserves planningState', async () => {
    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn().mockResolvedValue(
        JSON.stringify({
          reply: 'Here are the top food spots in Penang.',
          attractions: [
            {
              name: 'Gurney Drive Hawker Centre',
              location: 'George Town, Penang',
              description: 'Seaside hawker center known for Penang laksa and rojak.',
              category: 'Food',
              sourceUrl: null,
              sourceName: null,
            },
            {
              name: 'Chulia Street Night Hawker Stalls',
              location: 'George Town, Penang',
              description: 'Bustling evening street stalls serving wanton mee and lok lok.',
              category: 'Food',
              sourceUrl: null,
              sourceName: null,
            },
          ],
          suggestions: ['Continue planning my Tokyo trip'],
        }),
      ),
    };
    const orchestrator = new AiOrchestrator({
      primary,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    // Start planning Tokyo -> waiting for dates
    const step1 = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: 'I want to visit Tokyo' });
    expect(step1.body.data.uiAction).toBe('DATE_MODE_SELECTOR');
    expect(step1.body.data.planningState.destination).toBe('Tokyo, Japan');

    // User switches topic mid-planning -> answered directly AND Tokyo planningState preserved!
    const switchRes = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt: 'Best food in Penang',
        planningState: step1.body.data.planningState,
      });

    expect(switchRes.status).toBe(200);
    expect(switchRes.body.data.intent).toBe('ATTRACTION_RECOMMENDATION');
    expect(switchRes.body.data.responseType).toBe('ATTRACTION_LIST');
    expect(switchRes.body.data.uiAction).toBe('NONE');
    expect(switchRes.body.data.planningState.destination).toBe('Tokyo, Japan');
  });

  it('12. Gemini fails -> Groq fallback preserves Intent, Preferences, DeepSeek sources, and structured schema', async () => {
    const deepSeekFetch = vi.fn<FetchLike>().mockResolvedValue(
      new Response(
        JSON.stringify({
          results: [
            {
              title: 'Visit Singapore',
              url: 'https://www.visitsingapore.com/see-do-singapore/',
              snippet: 'Gardens by the Bay, Marina Bay Sands, Sentosa.',
              summary: 'Official Singapore travel guide.',
              content: 'Top attractions in Singapore.',
              site_name: 'Visit Singapore',
            },
          ],
        }),
        { status: 200 },
      ),
    );
    const searchService = new DeepSeekSearchService({
      apiKeyProvider: () => 'test-deepseek-key',
      enabled: true,
      fetchFn: deepSeekFetch,
    });

    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi
        .fn()
        .mockRejectedValue(new ProviderError('gemini-2.5-flash', 429, 'Quota exceeded')),
    };
    const fallback: AiTextProvider = {
      name: 'groq-llama-3.3-70b',
      generateJson: vi.fn().mockResolvedValue(
        JSON.stringify({
          reply: 'Here are the top things to do in Singapore.',
          attractions: [
            {
              name: 'Gardens by the Bay',
              location: 'Marina Bay, Singapore',
              description: 'Futuristic waterfront nature park with Supertrees and biodomes.',
              category: 'Nature',
              sourceUrl: 'https://www.visitsingapore.com/see-do-singapore/',
              sourceName: 'Visit Singapore',
            },
            {
              name: 'Kampong Glam',
              location: 'Central Singapore',
              description: 'Historic Malay-Arab heritage enclave with Sultan Mosque and indie cafes.',
              category: 'Culture',
              sourceUrl: 'https://www.visitsingapore.com/see-do-singapore/',
              sourceName: 'Visit Singapore',
            },
          ],
          suggestions: ['Plan a 3-day trip to Singapore'],
        }),
      ),
    };

    const orchestrator = new AiOrchestrator({
      primary,
      fallback,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      searchService,
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: 'Things to do in Singapore' });

    expect(res.status).toBe(200);
    expect(res.body.meta.provider).toBe('groq-llama-3.3-70b');
    expect(res.body.meta.fallbackUsed).toBe(true);
    expect(res.body.data.intent).toBe('ATTRACTION_RECOMMENDATION');
    expect(res.body.data.responseType).toBe('ATTRACTION_LIST');
    expect(res.body.data.attractions[0].sourceUrl).toBe(
      'https://www.visitsingapore.com/see-do-singapore/',
    );
  });

  it('13. DeepSeek Web Search failure degrades gracefully without crashing or fabricating URLs', async () => {
    const failingSearchFetch = vi
      .fn<FetchLike>()
      .mockResolvedValue(new Response('Service Unavailable', { status: 503 }));
    const searchService = new DeepSeekSearchService({
      apiKeyProvider: () => 'test-deepseek-key',
      enabled: true,
      fetchFn: failingSearchFetch,
      maxRetries: 0,
    });

    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn().mockResolvedValue(
        JSON.stringify({
          reply: 'Here are popular must-visit spots in Malaysia (live web search is temporarily unavailable).',
          attractions: [
            {
              name: 'Petronas Twin Towers',
              location: 'Kuala Lumpur',
              description: 'Landmark twin skyscrapers in central Kuala Lumpur.',
              category: 'Landmark',
              sourceUrl: 'https://should-be-stripped.example',
              sourceName: null,
            },
            {
              name: 'Jonker Street',
              location: 'Melaka',
              description: 'Heritage street famous for Peranakan culture and weekend night market.',
              category: 'Culture',
              sourceUrl: null,
              sourceName: null,
            },
          ],
          suggestions: [],
        }),
      ),
    };

    const orchestrator = new AiOrchestrator({
      primary,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      searchService,
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: 'Malaysia must visit places' });

    expect(res.status).toBe(200);
    expect(res.body.data.attractions).toHaveLength(2);
    expect(res.body.data.attractions[0].sourceUrl).toBeNull();
    expect(res.body.data.sources).toEqual([]);
  });

  it('14. Firestore Travel Preferences read failure returns UNAVAILABLE gracefully without crashing or assuming defaults', async () => {
    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn(),
    };
    const failingPrefsService = new UserPreferencesService({
      loader: async () => {
        throw new Error('Firestore permission-denied / deadline exceeded');
      },
    });

    const orchestrator = new AiOrchestrator({
      primary,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      preferencesService: failingPrefsService,
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: 'Recommend destinations based on my travel preferences' });

    expect(res.status).toBe(200);
    expect(res.body.data.preferencesStatus).toBe('UNAVAILABLE');
    expect(res.body.data.uiAction).toBe('TRAVEL_PREFERENCES_SETUP');
    expect(res.body.data.reply).toContain('could not load your saved travel preferences');
    expect(primary.generateJson).not.toHaveBeenCalled();
  });

  it('15. General conversation ("Hi", "Translate hello to Japanese") NEVER calls DeepSeek Web Search', async () => {
    const deepSeekFetch = vi.fn<FetchLike>();
    const searchService = new DeepSeekSearchService({
      apiKeyProvider: () => 'test-deepseek-key',
      enabled: true,
      fetchFn: deepSeekFetch,
    });
    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn().mockResolvedValue(
        JSON.stringify({
          reply: '"Hello" in Japanese is "Konnichiwa" (こんにちは).',
          suggestions: [],
          sources: [],
        }),
      ),
    };

    const orchestrator = new AiOrchestrator({
      primary,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      searchService,
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: 'Translate hello to Japanese' });

    expect(res.status).toBe(200);
    expect(res.body.data.intent).toBe('GENERAL_CONVERSATION');
    expect(res.body.data.responseType).toBe('TEXT_REPLY');
    expect(res.body.data.reply).toContain('Konnichiwa');
    expect(deepSeekFetch).not.toHaveBeenCalled();
  });

  it('16. Budget-constrained general query ("Where can I travel with RM1500?") classifies as DESTINATION_RECOMMENDATION without blocking on profile setup', () => {
    const classified = classifyAiIntent({
      prompt: 'Where can I travel with RM1500?',
    });
    expect(classified.intent).toBe('DESTINATION_RECOMMENDATION');
    expect(classified.budgetHint).toBe('RM1500');
    expect(classified.ignoreMissingPreferences).toBe(true);
  });
});
