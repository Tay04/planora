import request from 'supertest';
import { describe, expect, it, vi } from 'vitest';
import { createApp } from '../app.js';
import { ProviderError } from '../services/ai/gemini.js';
import { AiOrchestrator, stripPii } from '../services/ai/orchestrator.js';
import type { AiTextProvider } from '../services/ai/schemas.js';
import { CurrencyExchangeService } from '../services/currency/fxService.js';
import { GeoapifyService, type FetchLike } from '../services/geo/geoapify.js';

const mockVerifier = async () => ({
  uid: 'user-ai-test',
  email: 'maya@planora.dev',
});

function createMockFx() {
  const fxFetch = vi.fn<FetchLike>().mockResolvedValue(
    new Response(
      JSON.stringify({
        rates: { USD: 1, MYR: 4.5, JPY: 150, SGD: 1.35, EUR: 0.92, GBP: 0.79 },
      }),
      { status: 200 },
    ),
  );
  return new CurrencyExchangeService(fxFetch, () => undefined);
}

const validLlmOutput = JSON.stringify({
  reply: 'Here is your personalized 2-day Tokyo food and culture itinerary.',
  suggestions: ['Swap dinner spot', 'Add shopping street'],
  routeCard: {
    title: 'Tokyo Food & Culture Plan',
    highlights: ['Local Food', 'Heritage'],
    stops: [
      {
        dayIndex: 1,
        title: 'Senso-ji Temple',
        category: 'Culture',
        startTime: '09:30',
        endTime: '11:00',
        note: 'Historic temple in Asakusa.',
        address: '',
        lat: 0,
        lng: 0,
        estimatedCostUsd: 10,
        requiresAdvanceBooking: false,
      },
      {
        dayIndex: 2,
        title: 'Tsukiji Outer Market',
        category: 'Food',
        startTime: '10:00',
        endTime: '12:00',
        note: 'Fresh street food and tea.',
        address: '4-16-2 Tsukiji, Tokyo',
        lat: 35.6655,
        lng: 139.7707,
        estimatedCostUsd: 30,
        requiresAdvanceBooking: false,
      },
    ],
  },
});

const completeFlexiblePrompt =
  'I want to spend 2 days in Tokyo with my boyfriend. My budget is RM3,000 per person, and I love food and culture.';

describe('Phase 2 AI Orchestrator, State Gate, FX Conversion & Groq Failover', () => {
  it('strips email addresses and phone numbers before sending prompts to LLMs', () => {
    const cleaned = stripPii('Email me at maya.lin@example.com or call +60 12-345 6789');
    expect(cleaned).not.toContain('maya.lin@example.com');
    expect(cleaned).not.toContain('345 6789');
    expect(cleaned).toContain('[redacted-email]');
    expect(cleaned).toContain('[redacted-phone]');
  });

  it('NEVER generates an itinerary when required planning fields are missing', async () => {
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
      .send({ prompt: 'I want to visit Tokyo' });

    expect(res.status).toBe(200);
    expect(res.body.data.routeCard).toBeNull();
    expect(res.body.data.uiAction).toBe('DATE_MODE_SELECTOR');
    expect(res.body.data.planningState.generationStatus).toBe('WAITING_FOR_USER');
    expect(primary.generateJson).not.toHaveBeenCalled();
  });

  it('generates grounded Flexible Duration itinerary with FX snapshot and zero fake dates', async () => {
    const geoFetch = vi.fn<FetchLike>().mockImplementation(async (input) => {
      const url = String(input);
      if (url.includes('autocomplete')) {
        return new Response(
          JSON.stringify({
            features: [
              {
                properties: {
                  place_id: 'sensoji-1',
                  name: 'Senso-ji Temple',
                  formatted: '2-3-1 Asakusa, Tokyo',
                  lat: 35.7148,
                  lon: 139.7967,
                },
              },
            ],
          }),
          { status: 200 },
        );
      }
      return new Response('', { status: 429 });
    });

    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn().mockResolvedValue(validLlmOutput),
    };
    const fallback: AiTextProvider = {
      name: 'groq-llama-3.3-70b',
      generateJson: vi.fn(),
    };

    const orchestrator = new AiOrchestrator({
      primary,
      fallback,
      geoapify: new GeoapifyService(() => 'test-geo-key', geoFetch),
      fxService: createMockFx(),
    });

    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: completeFlexiblePrompt });

    expect(res.status).toBe(200);
    expect(res.body.meta.provider).toBe('gemini-2.5-flash');
    expect(res.body.data.routeCard.travelDateMode).toBe('FLEXIBLE_DURATION');
    expect(res.body.data.routeCard.startDate).toBeNull();
    expect(res.body.data.routeCard.endDate).toBeNull();
    expect(res.body.data.routeCard.weatherNotice).toBeNull();
    expect(res.body.data.routeCard.dateFlexibilityNote).toContain('Flexible itinerary');
    // Grounded lat/lng from Geoapify
    expect(res.body.data.routeCard.stops[0].lat).toBe(35.7148);
    // Consistent FX conversion: $10 + $30 = $40 USD -> JPY 6,000 (600,000 minor) & MYR 180 (18,000 minor)
    expect(res.body.data.routeCard.budgetSummary.userBudgetCurrency).toBe('MYR');
    expect(res.body.data.routeCard.budgetSummary.destinationCurrency).toBe('JPY');
    expect(res.body.data.routeCard.budgetSummary.estimatedTotalUsd).toBe(40);
    expect(res.body.data.routeCard.budgetSummary.estimatedTotalDestinationMinor).toBe(600000);
    expect(res.body.data.routeCard.budgetSummary.estimatedTotalUserCurrencyMinor).toBe(18000);
    expect(res.body.data.routeCard.budgetSummary.isEstimate).toBe(true);
  });

  it('automatically fails over from Gemini 429 to Groq Llama 3.3 70B without losing state', async () => {
    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi
        .fn()
        .mockRejectedValue(new ProviderError('gemini-2.5-flash', 429, 'Quota exceeded')),
    };
    const fallback: AiTextProvider = {
      name: 'groq-llama-3.3-70b',
      generateJson: vi.fn().mockResolvedValue(validLlmOutput),
    };

    const orchestrator = new AiOrchestrator({
      primary,
      fallback,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
    });

    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: completeFlexiblePrompt });

    expect(res.status).toBe(200);
    expect(res.body.meta.provider).toBe('groq-llama-3.3-70b');
    expect(res.body.meta.fallbackUsed).toBe(true);
    expect(res.body.data.planningState.destination).toBe('Tokyo, Japan');
    expect(fallback.generateJson).toHaveBeenCalledTimes(1);
  });

  it('streams real backend status events and final result via POST /api/v1/ai/chat/stream', async () => {
    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn().mockResolvedValue(validLlmOutput),
    };
    const orchestrator = new AiOrchestrator({
      primary,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat/stream')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: completeFlexiblePrompt });

    expect(res.status).toBe(200);
    const lines = res.text
      .trim()
      .split('\n')
      .map((l) => JSON.parse(l) as { type: string; status?: string; ok?: boolean });

    const statuses = lines.filter((l) => l.type === 'status').map((l) => l.status);
    expect(statuses).toContain('VALIDATING_INPUT');
    expect(statuses).toContain('CONVERTING_CURRENCY');
    expect(statuses).toContain('GENERATING_ITINERARY');
    expect(statuses).toContain('COMPLETED');
    expect(lines[lines.length - 1]).toMatchObject({ type: 'result', ok: true });
  });

  it('returns HTTP 503 retryable error when FX service fails during itinerary generation', async () => {
    const failingFx = new CurrencyExchangeService(
      vi.fn<FetchLike>().mockRejectedValue(new Error('FX offline')),
      () => undefined,
    );
    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn(),
    };
    const orchestrator = new AiOrchestrator({
      primary,
      geoapify: new GeoapifyService(() => undefined),
      fxService: failingFx,
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: completeFlexiblePrompt });

    expect(res.status).toBe(503);
    expect(res.body.error.code).toBe('FX_UNAVAILABLE');
  });

  it('returns HTTP 503 when both Gemini and Groq fail', async () => {
    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi
        .fn()
        .mockRejectedValue(new ProviderError('gemini-2.5-flash', 429, 'Rate limited')),
    };
    const fallback: AiTextProvider = {
      name: 'groq-llama-3.3-70b',
      generateJson: vi
        .fn()
        .mockRejectedValue(new ProviderError('groq-llama-3.3-70b', 503, 'Down')),
    };

    const orchestrator = new AiOrchestrator({
      primary,
      fallback,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
    });

    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: completeFlexiblePrompt });

    expect(res.status).toBe(503);
    expect(res.body.error.code).toBe('AI_PROVIDERS_UNAVAILABLE');
    expect(res.body.error.retryable).toBe(true);
  });

  it('pre-selects groupSize and travelInterests from Profile Travel Preferences without auto-confirming', async () => {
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

    const profileTaste = {
      companions: ['Partner / Couple'],
      interests: ['Local Food', 'Heritage Walks'],
      surprises: ['Hidden Neighborhood Gems'],
      avoidances: ['Early 6 AM Starts'],
      specialNeeds: ['Halal-Friendly'],
    };

    // 1. User gives destination & duration -> AI asks for groupSize with Profile companion label (NO forced preset count!), never auto-confirms!
    const step1 = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt: 'Plan a 5-day trip to Tokyo',
        travelTaste: profileTaste,
      });

    expect(step1.status).toBe(200);
    expect(step1.body.data.uiAction).toBe('GROUP_SIZE_SELECTOR');
    expect(step1.body.data.planningState.groupSize).toBeNull();
    expect(step1.body.data.prefillHint.source).toBe('PROFILE');
    expect(step1.body.data.prefillHint.suggestedGroupSize).toBeNull();
    expect(step1.body.data.prefillHint.suggestedCompanionLabel).toBe('Partner / Couple');
    expect(step1.body.data.prefillHint.suggestedCompanionLabels).toEqual(['Partner / Couple']);

    // 1b. When Profile has MULTIPLE companion styles (Friends + Solo), ALL are returned in suggestedCompanionLabels!
    const stepMultiComp = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt: 'Plan a 5-day trip to Tokyo',
        travelTaste: {
          ...profileTaste,
          companions: ['Friends', 'Solo'],
        },
      });
    expect(stepMultiComp.status).toBe(200);
    expect(stepMultiComp.body.data.prefillHint.suggestedCompanionLabels).toEqual([
      'Friends',
      'Solo',
    ]);
    expect(stepMultiComp.body.data.prefillHint.reason).toContain('Friends, Solo');

    // 2. User explicitly confirms 3 travellers + enters budget -> AI asks travelInterests with Profile prefill!
    const step2 = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt: '3 travellers, budget RM 3,000 per person',
        planningState: step1.body.data.planningState,
        travelTaste: profileTaste,
        structuredSelection: { groupSize: 3, companionLabel: 'Friends' },
      });

    expect(step2.status).toBe(200);
    expect(step2.body.data.planningState.groupSize).toBe(3);
    expect(step2.body.data.uiAction).toBe('TRAVEL_INTERESTS_SELECTOR');
    expect(step2.body.data.planningState.travelInterests).toEqual([]);
    expect(step2.body.data.prefillHint.suggestedInterests).toEqual(
      expect.arrayContaining(['Food', 'Culture']),
    );
    expect(step2.body.data.prefillHint.suggestedSpecialNeeds).toContain('Halal-Friendly');
    expect(primary.generateJson).not.toHaveBeenCalled();
  });

  it('recommends 3-5 grounded cities, avoids duplicates on Show More, and advances cleanly on Select Destination', async () => {
    const firstBatch = JSON.stringify({
      reply: 'Based on your love for local food and heritage, here are 3 great cities to consider.',
      destinations: [
        {
          city: 'Kyoto',
          country: 'Japan',
          interestTags: ['Culture', 'Food'],
          highlights: ['Historic temple quarters', 'Seasonal street snacks'],
          whyRecommended: 'Ideal for heritage walks and authentic local food without rushed pacing.',
          popularAttractions: ['Fushimi Inari Taisha', 'Nishiki Market'],
          bestTimeToVisit: 'March-May or October-November',
          estimatedBudgetRange: 'Approx. US$95-145 / person / day (est.)',
        },
        {
          city: 'George Town',
          country: 'Malaysia',
          interestTags: ['Food', 'Culture'],
          highlights: ['UNESCO heritage shophouses', 'Renowned hawker cuisine'],
          whyRecommended: 'Combines vibrant halal-friendly street food with walkable historic streets.',
          popularAttractions: ['Armenian Street', 'Penang Peranakan Mansion'],
          bestTimeToVisit: 'December-March',
          estimatedBudgetRange: 'Approx. US$45-75 / person / day (est.)',
        },
        {
          city: 'Seoul',
          country: 'South Korea',
          interestTags: ['Food', 'Culture', 'Nightlife'],
          highlights: ['Royal palaces and hanok villages', 'Late-night food markets'],
          whyRecommended: 'Great blend of cultural heritage and lively evening markets.',
          popularAttractions: ['Gyeongbokgung Palace', 'Gwangjang Market'],
          bestTimeToVisit: 'April-June or September-November',
          estimatedBudgetRange: 'Approx. US$85-135 / person / day (est.)',
        },
      ],
    });

    const secondBatch = JSON.stringify({
      reply: 'Here are 3 more fresh cities tailored to your preferences.',
      destinations: [
        {
          city: 'Kyoto', // Intentional duplicate to verify backend deduplication!
          country: 'Japan',
          interestTags: ['Culture'],
          highlights: ['Temples', 'Tea houses'],
          whyRecommended: 'Duplicate check.',
          popularAttractions: ['Gion', 'Kiyomizu-dera'],
          bestTimeToVisit: 'Spring',
          estimatedBudgetRange: null,
        },
        {
          city: 'Chiang Mai',
          country: 'Thailand',
          interestTags: ['Culture', 'Food', 'Relaxation'],
          highlights: ['Old City temples', 'Northern Thai cuisine'],
          whyRecommended: 'Relaxed pace with rich cultural temples and markets.',
          popularAttractions: ['Wat Phra Singh', 'Sunday Walking Street'],
          bestTimeToVisit: 'November-February',
          estimatedBudgetRange: 'Approx. US$40-65 / person / day (est.)',
        },
        {
          city: 'Taipei',
          country: 'Taiwan',
          interestTags: ['Food', 'Culture'],
          highlights: ['Night market snacks', 'Easy metro transit'],
          whyRecommended: 'Outstanding local food scene with effortless public transit.',
          popularAttractions: ['Shilin Night Market', 'Longshan Temple'],
          bestTimeToVisit: 'October-April',
          estimatedBudgetRange: 'Approx. US$70-110 / person / day (est.)',
        },
        {
          city: 'Hoi An',
          country: 'Vietnam',
          interestTags: ['Culture', 'Relaxation'],
          highlights: ['Lantern-lit riverside old town', 'Tailor workshops'],
          whyRecommended: 'Charming walkable heritage town with calm coastal mornings.',
          popularAttractions: ['Ancient Town', 'Japanese Covered Bridge'],
          bestTimeToVisit: 'February-May',
          estimatedBudgetRange: 'Approx. US$45-70 / person / day (est.)',
        },
      ],
    });

    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi
        .fn()
        .mockResolvedValueOnce(firstBatch)
        .mockResolvedValueOnce(secondBatch),
    };

    const imageFetch = vi.fn<FetchLike>().mockResolvedValue(
      new Response(
        JSON.stringify({
          thumbnail: { source: 'https://upload.wikimedia.org/city-photo.jpg' },
        }),
        { status: 200 },
      ),
    );

    const orchestrator = new AiOrchestrator({
      primary,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      imageFetch,
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    // 1. User is undecided -> AI recommends 3 grounded cities with real Wikipedia thumbnails
    const recRes = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt: 'Where should I go? Recommend some cities for me',
        travelTaste: {
          companions: ['Partner / Couple'],
          interests: ['Local Food', 'Heritage Walks'],
          surprises: [],
          avoidances: [],
          specialNeeds: ['Halal-Friendly'],
        },
      });

    expect(recRes.status).toBe(200);
    expect(recRes.body.data.uiAction).toBe('DESTINATION_RECOMMENDATIONS');
    expect(recRes.body.data.destinationRecommendations).toHaveLength(3);
    expect(recRes.body.data.destinationRecommendations[0].city).toBe('Kyoto');
    expect(recRes.body.data.destinationRecommendations[0].imageUrl).toBe(
      'https://upload.wikimedia.org/city-photo.jpg',
    );
    expect(recRes.body.data.planningState.recommendedDestinations).toContain('Kyoto, Japan');

    // 2. Show More Destinations -> deduplicates Kyoto and returns 3 fresh cities
    const moreRes = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt: 'Show more destination recommendations',
        planningState: recRes.body.data.planningState,
        structuredSelection: { destinationAction: 'SHOW_MORE' },
      });

    expect(moreRes.status).toBe(200);
    expect(moreRes.body.data.uiAction).toBe('DESTINATION_RECOMMENDATIONS');
    const returnedCities = moreRes.body.data.destinationRecommendations.map(
      (d: { city: string }) => d.city,
    );
    expect(returnedCities).not.toContain('Kyoto');
    expect(returnedCities).toEqual(['Chiang Mai', 'Taipei', 'Hoi An']);

    // 3. Refine Preferences -> opens inline refiner pre-populated from Profile
    const refineOpen = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt: 'Refine preferences',
        planningState: moreRes.body.data.planningState,
        structuredSelection: { destinationAction: 'REFINE_PREFERENCES' },
      });
    expect(refineOpen.status).toBe(200);
    expect(refineOpen.body.data.uiAction).toBe('REFINE_PREFERENCES_SELECTOR');

    // 4. Select Destination -> saves city, country, coords & currency and immediately asks next missing info (dates)!
    const selectRes = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt: 'I choose Kyoto, Japan',
        planningState: moreRes.body.data.planningState,
        structuredSelection: {
          selectedDestination: {
            city: 'Kyoto',
            country: 'Japan',
            countryCode: 'JP',
            lat: 35.0116,
            lng: 135.7681,
            destinationCurrency: 'JPY',
          },
        },
      });

    expect(selectRes.status).toBe(200);
    expect(selectRes.body.data.planningState.destination).toBe('Kyoto, Japan');
    expect(selectRes.body.data.planningState.countryCode).toBe('JP');
    expect(selectRes.body.data.planningState.destinationCurrency).toBe('JPY');
    expect(selectRes.body.data.destinationLat ?? selectRes.body.data.planningState.destinationLat).toBeCloseTo(35.0116, 4);
    expect(selectRes.body.data.uiAction).toBe('DATE_MODE_SELECTOR');
  });

  it('asks for currency when user enters a bare budget amount (5000 / 5k) and skips asking when currency is explicit', async () => {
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

    // Step 1: Provide destination, duration, solo -> AI asks for budget
    const step1 = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: 'Plan a 4-day solo trip to Tokyo' });

    expect(step1.status).toBe(200);
    expect(step1.body.data.planningState.currentQuestion).toBe('budgetAmount');

    // Step 2: Bare numeric budget "5000" -> MUST ask for currency (never auto-assume JPY!)
    const step2 = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt: '5000',
        planningState: step1.body.data.planningState,
      });

    expect(step2.status).toBe(200);
    expect(step2.body.data.planningState.budgetAmount).toBe(5000);
    expect(step2.body.data.planningState.budgetCurrency).toBeNull();
    expect(step2.body.data.uiAction).toBe('CURRENCY_CONFIRM_SELECTOR');
    expect(step2.body.data.currencyOptions).toContain('JPY');
    expect(step2.body.data.currencyOptions).toContain('MYR');

    // Step 2b: Explicit currency "MYR 5000" from the same step1 state -> skips currency prompt straight to Travel Interests!
    const stepExplicit = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt: 'MYR 5000',
        planningState: step1.body.data.planningState,
      });

    expect(stepExplicit.status).toBe(200);
    expect(stepExplicit.body.data.planningState.budgetAmount).toBe(5000);
    expect(stepExplicit.body.data.planningState.budgetCurrency).toBe('MYR');
    expect(stepExplicit.body.data.uiAction).toBe('TRAVEL_INTERESTS_SELECTOR');
    expect(primary.generateJson).not.toHaveBeenCalled();
  });

  it('handles post-itinerary follow-ups via AI follow-up handler (never stale cache) and supports Modify budget or interests', async () => {
    const followUpAnswer = JSON.stringify({
      mode: 'ANSWER',
      reply:
        'For the Guilin to Yangshuo transfer, you can book a private car (~CNY 250-350, ~1.5 hours) or take the morning Li River cruise directly to Yangshuo West Street.',
      suggestions: ['Add Li River Cruise to Day 2', 'Adjust daily pacing'],
      updatedPlan: null,
    });

    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi
        .fn()
        .mockResolvedValueOnce(validLlmOutput)
        .mockResolvedValueOnce(followUpAnswer),
    };

    const imageFetch = vi.fn<FetchLike>().mockResolvedValue(
      new Response(
        JSON.stringify({
          title: 'Senso-ji Temple',
          extract: 'Senso-ji is an ancient Buddhist temple located in Tokyo, Japan.',
          thumbnail: { source: 'https://upload.wikimedia.org/sensoji.jpg' },
        }),
        { status: 200 },
      ),
    );

    const orchestrator = new AiOrchestrator({
      primary,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      imageFetch,
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    // 1. Generate initial itinerary -> stops enriched with real verified Wikipedia imageUrl
    const genRes = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: completeFlexiblePrompt });

    expect(genRes.status).toBe(200);
    expect(genRes.body.data.planningState.generationStatus).toBe('COMPLETED');
    expect(genRes.body.data.routeCard.stops[0].imageUrl).toBe(
      'https://upload.wikimedia.org/sensoji.jpg',
    );

    // 2. Click a post-itinerary follow-up suggestion -> MUST bypass cache & answer cleanly!
    const followRes = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt: 'Arrange private transport for the transition to Yangshuo',
        planningState: genRes.body.data.planningState,
        currentRouteCard: genRes.body.data.routeCard,
      });

    expect(followRes.status).toBe(200);
    expect(followRes.body.data.provider).not.toBe('cache');
    expect(followRes.body.data.reply).toContain('private car');
    expect(followRes.body.data.routeCard).toBeNull();
    expect(primary.generateJson).toHaveBeenCalledTimes(2);

    // 3. Click "Modify budget or interests" -> opens interactive selector without re-asking collected fields
    const modifyRes = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt: 'Modify budget or interests',
        planningState: genRes.body.data.planningState,
        currentRouteCard: genRes.body.data.routeCard,
      });

    expect(modifyRes.status).toBe(200);
    expect(modifyRes.body.data.uiAction).toBe('TRAVEL_INTERESTS_SELECTOR');
    expect(modifyRes.body.data.planningState.destination).toBe('Tokyo, Japan');
    expect(modifyRes.body.data.planningState.tripDuration).toBe(2);
  });
});
