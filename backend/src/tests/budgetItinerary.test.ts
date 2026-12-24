import request from 'supertest';
import { describe, expect, it, vi } from 'vitest';
import { createApp } from '../app.js';
import { ProviderError } from '../services/ai/gemini.js';
import { AiOrchestrator } from '../services/ai/orchestrator.js';
import { evaluateTravelPlanningTurn } from '../services/ai/planningEngine.js';
import type { AiRouteStop, AiTextProvider } from '../services/ai/schemas.js';
import { CurrencyExchangeService } from '../services/currency/fxService.js';
import { GeoapifyService, type FetchLike } from '../services/geo/geoapify.js';
import { calculateItineraryBudget } from '../services/pricing/budget-calculator.js';

const mockVerifier = async () => ({
  uid: 'user-budget-test',
  email: 'budget@planora.dev',
});

function createMockFx() {
  const fxFetch = vi.fn<FetchLike>().mockImplementation(async () =>
    new Response(
      JSON.stringify({
        rates: {
          USD: 1,
          JPY: 150,
          MYR: 4.5,
          SGD: 1.35,
          EUR: 0.92,
          GBP: 0.79,
          THB: 35,
        },
      }),
      { status: 200 },
    ),
  );
  return new CurrencyExchangeService(fxFetch, () => undefined);
}

function makeStop(overrides: Partial<AiRouteStop> = {}): AiRouteStop {
  return {
    dayIndex: 1,
    title: 'Sample Stop',
    category: 'Culture',
    startTime: '09:30',
    endTime: '11:00',
    durationMin: 90,
    note: 'Representative cultural stop.',
    address: 'Asakusa, Tokyo',
    lat: 35.7148,
    lng: 139.7967,
    estimatedCostUsd: 0,
    estimatedCostMinUsd: null,
    estimatedCostMaxUsd: null,
    estimatedTransportCostUsd: 0,
    costScope: 'PER_PERSON',
    openingHoursNote: null,
    estimatedCostMinor: 0,
    requiresAdvanceBooking: false,
    imageUrl: null,
    pricing: null,
    ...overrides,
  };
}

describe('Budget-Aware Itinerary Generation, Breakdown & All 10 Evaluation Scenarios', () => {
  it('1 & 4. Solo Traveller with JPY 50,000 budget & Flexible Dates (Tokyo culture + food, avoid heavy walking)', async () => {
    const prompt =
      'Create a 3-day travel itinerary for a solo traveller visiting Tokyo, Japan, with flexible travel dates. My total budget is JPY 50,000. I am interested in Japanese culture and local food, and prefer to avoid heavy walking.';

    const evalRes = await evaluateTravelPlanningTurn({
      request: { prompt, history: [] },
      userId: 'solo-user',
    });

    expect(evalRes.isComplete).toBe(true);
    expect(evalRes.state.destination).toContain('Tokyo');
    expect(evalRes.state.travelDateMode).toBe('FLEXIBLE_DURATION');
    expect(evalRes.state.startDate).toBeNull();
    expect(evalRes.state.endDate).toBeNull();
    expect(evalRes.state.tripDuration).toBe(3);
    expect(evalRes.state.groupSize).toBe(1);
    expect(evalRes.state.adultsCount).toBe(1);
    expect(evalRes.state.childrenCount).toBe(0);
    expect(evalRes.state.budgetAmount).toBe(50000);
    expect(evalRes.state.budgetCurrency).toBe('JPY');
    expect(evalRes.state.travelInterests).toEqual(
      expect.arrayContaining(['Culture', 'Food']),
    );
    expect(evalRes.state.additionalPreferences).toContain('Avoid Heavy Walking');

    const fx = createMockFx();
    const snapshot = await fx.createSnapshot({
      baseCurrency: 'JPY',
      destinationCurrency: 'JPY',
    });

    const stops: AiRouteStop[] = [
      makeStop({
        dayIndex: 1,
        title: 'Senso-ji Temple',
        category: 'Culture',
        estimatedTransportCostUsd: 0,
        transitToNext: {
          mode: 'transit',
          modeLabel: 'Tokyo Metro',
          distanceM: 2200,
          durationMin: 12,
          pricingStatus: 'VERIFIED',
          costScope: 'PER_PERSON',
          estimatedCostMinUserMinor: 30000, // JPY 300 metro
          estimatedCostMaxUserMinor: 30000,
          reason: 'Direct Tokyo Metro link to avoid long walk',
          sourceMethod: 'Tokyo Metro official fare table',
        },
        pricing: {
          type: 'FREE',
          minAmount: 0,
          maxAmount: 0,
          currency: 'JPY',
          unit: 'entry',
          description: 'FREE',
          childPriceText: null,
          sourceName: 'Senso-ji Official',
          sourceUrl: 'https://www.senso-ji.jp/english/',
          sourceType: 'OFFICIAL',
          checkedAt: new Date().toISOString(),
          applicableDate: null,
          dateDependent: false,
          verificationStatus: 'VERIFIED',
          evidenceText: 'Admission is free.',
        },
      }),
      makeStop({
        dayIndex: 1,
        title: 'Asakusa Ramen Yoroiya',
        category: 'Food',
        pricing: {
          type: 'RANGE',
          minAmount: 1000,
          maxAmount: 1800,
          currency: 'JPY',
          unit: 'meal',
          description: 'JPY 1,000–1,800 / meal',
          childPriceText: null,
          sourceName: 'Official Menu',
          sourceUrl: 'https://yoroiya.jp/menu',
          sourceType: 'OFFICIAL',
          checkedAt: new Date().toISOString(),
          applicableDate: null,
          dateDependent: false,
          verificationStatus: 'VERIFIED',
          evidenceText: 'Ramen bowls JPY 1,000–1,800.',
        },
      }),
      makeStop({
        dayIndex: 2,
        title: 'Tokyo National Museum',
        category: 'Culture',
        pricing: {
          type: 'FIXED',
          minAmount: 1000,
          maxAmount: 1000,
          currency: 'JPY',
          unit: 'adult',
          description: 'JPY 1,000 / adult',
          childPriceText: null,
          sourceName: 'Tokyo National Museum',
          sourceUrl: 'https://www.tnm.jp/',
          sourceType: 'OFFICIAL',
          checkedAt: new Date().toISOString(),
          applicableDate: null,
          dateDependent: false,
          verificationStatus: 'VERIFIED',
          evidenceText: 'General admission JPY 1,000.',
        },
      }),
    ];

    const summary = await calculateItineraryBudget({
      stops,
      userBudgetAmount: 50000,
      budgetType: 'PER_PERSON',
      groupSize: 1,
      adultsCount: 1,
      childrenCount: 0,
      pricingStatus: 'COMPLETE',
      snapshot,
      fxService: fx,
    });

    // Dynamic expenditure = Attractions 1,000 + Food 1,000..1,800 + Transit 300 = 2,300..3,100 JPY
    expect(summary.budgetStatus).toBe('WITHIN_BUDGET');
    expect(summary.isPartialEstimate).toBe(false);
    expect(summary.estimatedMinUserCurrencyMinor).toBe(230000);
    expect(summary.estimatedMaxUserCurrencyMinor).toBe(310000);
    expect(summary.remainingMinUserCurrencyMinor).toBe(5000000 - 310000);
    expect(summary.remainingMaxUserCurrencyMinor).toBe(5000000 - 230000);
    expect(summary.planningAssumptions.join(' ')).toContain(
      'accommodation, flights, and airport transfers are not included',
    );
  });

  it('2. Two Travellers with a shared budget: per-person stops x2, shared hotel room counted ONCE', async () => {
    const fx = createMockFx();
    const snapshot = await fx.createSnapshot({
      baseCurrency: 'JPY',
      destinationCurrency: 'JPY',
    });

    const stops: AiRouteStop[] = [
      makeStop({
        title: 'teamLab Planets Tokyo',
        category: 'Culture',
        costScope: 'PER_PERSON',
        pricing: {
          type: 'FIXED',
          minAmount: 4200,
          maxAmount: 4200,
          currency: 'JPY',
          unit: 'adult',
          description: 'JPY 4,200 / adult',
          childPriceText: null,
          sourceName: 'teamLab Official',
          sourceUrl: 'https://www.teamlab.art/e/planets/',
          sourceType: 'OFFICIAL',
          checkedAt: new Date().toISOString(),
          applicableDate: null,
          dateDependent: false,
          verificationStatus: 'VERIFIED',
          evidenceText: 'Adult ticket JPY 4,200.',
        },
      }),
      makeStop({
        title: 'Boutique Hotel Shinjuku (1 Night)',
        category: 'Stay',
        costScope: 'SHARED_GROUP',
        pricing: {
          type: 'FIXED',
          minAmount: 18000,
          maxAmount: 18000,
          currency: 'JPY',
          unit: 'room/night',
          description: 'JPY 18,000 / room/night',
          childPriceText: null,
          sourceName: 'Hotel Official',
          sourceUrl: 'https://hotel.example.jp/rates',
          sourceType: 'OFFICIAL',
          checkedAt: new Date().toISOString(),
          applicableDate: null,
          dateDependent: false,
          verificationStatus: 'VERIFIED',
          evidenceText: 'Double room JPY 18,000 per night.',
        },
      }),
    ];

    const summary = await calculateItineraryBudget({
      stops,
      userBudgetAmount: 60000,
      budgetType: 'TOTAL_GROUP',
      groupSize: 2,
      adultsCount: 2,
      childrenCount: 0,
      budgetIncludesAccommodation: true,
      pricingStatus: 'COMPLETE',
      snapshot,
      fxService: fx,
    });

    // Attractions: 4,200 * 2 = 8,400; Accommodation: 18,000 * 1 (NOT doubled!) -> Total = 26,400 JPY
    const attractions = summary.categoryBreakdown.find((c) => c.key === 'ATTRACTIONS');
    const stay = summary.categoryBreakdown.find((c) => c.key === 'ACCOMMODATION');
    expect(attractions?.minUserCurrencyMinor).toBe(840000);
    expect(stay?.minUserCurrencyMinor).toBe(1800000);
    expect(stay?.isSharedCost).toBe(true);
    expect(summary.estimatedMinUserCurrencyMinor).toBe(2640000);
    expect(summary.estimatedMaxUserCurrencyMinor).toBe(2640000);
    expect(summary.budgetStatus).toBe('WITHIN_BUDGET');
  });

  it('3. Family with 2 adults and 2 children accurately applies verified child ticket rates', async () => {
    const evalRes = await evaluateTravelPlanningTurn({
      request: {
        prompt:
          'Plan a 2-day trip to Singapore with flexible dates for 2 adults and 2 children, total group budget SGD 800, interests Culture and Food.',
        history: [],
      },
      userId: 'family-user',
    });

    expect(evalRes.state.groupSize).toBe(4);
    expect(evalRes.state.adultsCount).toBe(2);
    expect(evalRes.state.childrenCount).toBe(2);

    const fx = createMockFx();
    const snapshot = await fx.createSnapshot({
      baseCurrency: 'SGD',
      destinationCurrency: 'SGD',
    });

    const stops: AiRouteStop[] = [
      makeStop({
        title: 'Universal Studios Singapore',
        category: 'Adventure',
        pricing: {
          type: 'FROM',
          minAmount: 76,
          maxAmount: 88,
          currency: 'SGD',
          unit: 'adult',
          description: 'From SGD 76 / adult',
          childPriceText: 'Child (ages 4-12): SGD 59-68',
          sourceName: 'Resorts World Sentosa',
          sourceUrl: 'https://www.rwsentosa.com/uss',
          sourceType: 'OFFICIAL',
          checkedAt: new Date().toISOString(),
          applicableDate: null,
          dateDependent: true,
          verificationStatus: 'DATE_DEPENDENT_ESTIMATE',
          evidenceText: 'Adult SGD 76-88, Child SGD 59-68.',
        },
      }),
    ];

    const summary = await calculateItineraryBudget({
      stops,
      userBudgetAmount: 800,
      budgetType: 'TOTAL_GROUP',
      groupSize: 4,
      adultsCount: 2,
      childrenCount: 2,
      pricingStatus: 'COMPLETE',
      snapshot,
      fxService: fx,
    });

    // Min: 2*76 + 2*59 = 152 + 118 = SGD 270; Max: 2*88 + 2*68 = 176 + 136 = SGD 312
    expect(summary.adultsCount).toBe(2);
    expect(summary.childrenCount).toBe(2);
    expect(summary.estimatedMinUserCurrencyMinor).toBe(27000);
    expect(summary.estimatedMaxUserCurrencyMinor).toBe(31200);
    expect(summary.budgetStatus).toBe('WITHIN_BUDGET');
  });

  it('5 & 6. Over-budget auto-optimization pass reduces costs when possible & stays transparent when budget is extremely limited', async () => {
    let callNum = 0;
    const primaryAi: AiTextProvider = {
      name: 'gemini-3.5-flash-lite',
      generateJson: vi.fn(async (_sys, prompt) => {
        callNum++;
        // First pass: expensive itinerary exceeding budget
        if (!prompt.includes('BUDGET OPTIMIZATION REQUIRED')) {
          return JSON.stringify({
            reply: 'Initial luxury Tokyo plan.',
            suggestions: ['Modify budget'],
            routeCard: {
              title: 'Tokyo',
              highlights: ['Culture', 'Food'],
              stops: [
                {
                  dayIndex: 1,
                  title: 'Ginza Omakase Counter',
                  category: 'Food',
                  startTime: '12:00',
                  endTime: '14:00',
                  note: 'High-end omakase sushi.',
                  address: 'Ginza, Tokyo',
                  lat: 35.6717,
                  lng: 139.7649,
                  estimatedCostUsd: 120,
                  estimatedCostMinUsd: 100,
                  estimatedCostMaxUsd: 140,
                  requiresAdvanceBooking: true,
                },
                // Duplicate title to verify deduplication too!
                {
                  dayIndex: 1,
                  title: 'Ginza Omakase Counter',
                  category: 'Food',
                  startTime: '18:00',
                  endTime: '20:00',
                  note: 'Duplicate should be removed.',
                  address: 'Ginza, Tokyo',
                  lat: 35.6717,
                  lng: 139.7649,
                  estimatedCostUsd: 120,
                  requiresAdvanceBooking: false,
                },
              ],
            },
          });
        }
        // Second pass (Budget Optimization): lower-cost realistic alternative
        return JSON.stringify({
          reply:
            'I optimized your Tokyo plan with iconic free heritage sights and affordable local ramen to better match your budget.',
          suggestions: ['Add more free landmarks'],
          routeCard: {
            title: 'Tokyo',
            highlights: ['Culture', 'Local Food'],
            stops: [
              {
                dayIndex: 1,
                title: 'Meiji Jingu Shrine',
                category: 'Culture',
                startTime: '09:30',
                endTime: '11:00',
                note: 'Iconic forested Shinto shrine with free entry.',
                address: 'Shibuya, Tokyo',
                lat: 35.6764,
                lng: 139.6993,
                estimatedCostUsd: 0,
                estimatedTransportCostUsd: 2,
                requiresAdvanceBooking: false,
              },
              {
                dayIndex: 1,
                title: 'Local Shinjuku Ramen Shop',
                category: 'Food',
                startTime: '12:00',
                endTime: '13:15',
                note: 'Authentic local tonkotsu ramen.',
                address: 'Shinjuku, Tokyo',
                lat: 35.6895,
                lng: 139.7004,
                estimatedCostUsd: 9,
                estimatedCostMinUsd: 8,
                estimatedCostMaxUsd: 10,
                requiresAdvanceBooking: false,
              },
            ],
          },
        });
      }),
    };

    const orchestrator = new AiOrchestrator({
      primary: primaryAi,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      imageFetch: async () => new Response('{}'),
    });

    // Scenario 6: Moderate budget (JPY 5,000) -> initial JPY 15,000–21,000 triggers auto-optimization down to JPY 1,500–1,800
    const resOpt = await orchestrator.chat(
      {
        conversationId: 'conv-opt',
        prompt:
          'Plan a 1-day solo trip to Tokyo with flexible dates, budget JPY 5000, interests Culture and Food.',
        history: [],
      },
      { userId: 'u1' },
    );

    expect(callNum).toBe(2); // Initial + 1 automatic optimization pass
    expect(resOpt.data.routeCard?.stops.map((s) => s.title)).toEqual([
      'Meiji Jingu Shrine',
      'Local Shinjuku Ramen Shop',
    ]);
    expect(resOpt.data.routeCard?.budgetSummary?.optimizationApplied).toBe(true);
    expect(resOpt.data.routeCard?.budgetSummary?.optimizationNote).toContain(
      'automatically adjusted',
    );
    expect(resOpt.data.routeCard?.budgetSummary?.estimatedMaxUserCurrencyMinor).toBeLessThan(
      500000,
    );

    // Scenario 5a: Impossibly tiny budget (JPY 500 ≈ $3.33/day < $10 guard) -> caught cleanly without fabricating $0 places
    orchestrator.clearCache();
    const resTooTiny = await orchestrator.chat(
      {
        conversationId: 'conv-tiny',
        prompt:
          'Plan a 1-day solo trip to Tokyo with flexible dates, budget JPY 500, interests Culture and Food.',
        history: [],
      },
      { userId: 'u1' },
    );
    expect(resTooTiny.data.routeCard).toBeNull();
    expect(resTooTiny.data.reply.toLowerCase()).toContain('too tight');

    // Scenario 5b: Tight budget straddling min–max (JPY 1,600 vs JPY 1,500–1,800) -> MAY_EXCEED_BUDGET
    orchestrator.clearCache();
    const resStraddle = await orchestrator.chat(
      {
        conversationId: 'conv-straddle',
        prompt:
          'Plan a 1-day solo trip to Tokyo with flexible dates, budget JPY 1600, interests Culture and Food.',
        history: [],
      },
      { userId: 'u1' },
    );
    expect(resStraddle.data.routeCard?.budgetSummary?.budgetStatus).toBe(
      'MAY_EXCEED_BUDGET',
    );
    expect(resStraddle.data.routeCard?.budgetSummary?.optimizationApplied).toBe(true);

    // Scenario 5c: Extremely tight budget where even optimized minimum exceeds budget -> honest OVER_BUDGET
    const highFloorAi: AiTextProvider = {
      name: 'gemini-3.5-flash-lite',
      generateJson: vi.fn(async () =>
        JSON.stringify({
          reply: 'Even budget-conscious options exceed this limit.',
          suggestions: ['Increase budget'],
          routeCard: {
            title: 'Tokyo',
            highlights: ['Culture', 'Food'],
            stops: [
              {
                dayIndex: 1,
                title: 'Tokyo National Museum',
                category: 'Culture',
                startTime: '09:30',
                endTime: '11:30',
                note: 'National museum admission.',
                address: 'Ueno, Tokyo',
                lat: 35.7188,
                lng: 139.7765,
                estimatedCostUsd: 10,
                estimatedCostMinUsd: 10,
                estimatedCostMaxUsd: 10,
                estimatedTransportCostUsd: 3,
                requiresAdvanceBooking: false,
              },
              {
                dayIndex: 1,
                title: 'Ueno Local Soba Shop',
                category: 'Food',
                startTime: '12:00',
                endTime: '13:00',
                note: 'Affordable local soba lunch.',
                address: 'Ueno, Tokyo',
                lat: 35.7138,
                lng: 139.7772,
                estimatedCostUsd: 10,
                estimatedCostMinUsd: 10,
                estimatedCostMaxUsd: 12,
                requiresAdvanceBooking: false,
              },
            ],
          },
        }),
      ),
    };
    const extremeOrchestrator = new AiOrchestrator({
      primary: highFloorAi,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
    });
    const resExtreme = await extremeOrchestrator.chat(
      {
        conversationId: 'conv-extreme-over',
        prompt:
          'Plan a 1-day solo trip to Tokyo with flexible dates, budget JPY 1800, interests Culture and Food.',
        history: [],
      },
      { userId: 'u1' },
    );
    expect(resExtreme.data.routeCard?.budgetSummary?.budgetStatus).toBe('OVER_BUDGET');
    expect(resExtreme.data.routeCard?.budgetSummary?.optimizationApplied).toBe(true);
    expect(resExtreme.data.routeCard?.budgetSummary?.optimizationNote).toContain(
      'exceed JPY 1,800',
    );
  });

  it('7. Missing or unavailable attraction prices produce Partial Estimate (INCOMPLETE_ESTIMATE) and NEVER count as zero', async () => {
    const fx = createMockFx();
    const snapshot = await fx.createSnapshot({
      baseCurrency: 'JPY',
      destinationCurrency: 'JPY',
    });

    const stops: AiRouteStop[] = [
      makeStop({
        title: 'Tokyo National Museum',
        category: 'Culture',
        pricing: {
          type: 'FIXED',
          minAmount: 1000,
          maxAmount: 1000,
          currency: 'JPY',
          unit: 'adult',
          description: 'JPY 1,000 / adult',
          childPriceText: null,
          sourceName: 'TNM',
          sourceUrl: 'https://www.tnm.jp/',
          sourceType: 'OFFICIAL',
          checkedAt: new Date().toISOString(),
          applicableDate: null,
          dateDependent: false,
          verificationStatus: 'VERIFIED',
          evidenceText: 'JPY 1,000',
        },
      }),
      makeStop({
        title: 'Secret Tea House',
        category: 'Food',
        pricing: {
          type: 'UNKNOWN',
          minAmount: null,
          maxAmount: null,
          currency: null,
          unit: null,
          description: 'Price unavailable',
          childPriceText: null,
          sourceName: null,
          sourceUrl: null,
          sourceType: 'UNKNOWN',
          checkedAt: new Date().toISOString(),
          applicableDate: null,
          dateDependent: false,
          verificationStatus: 'UNAVAILABLE',
          evidenceText: null,
        },
      }),
    ];

    const summary = await calculateItineraryBudget({
      stops,
      userBudgetAmount: 30000,
      budgetType: 'PER_PERSON',
      groupSize: 1,
      pricingStatus: 'COMPLETE',
      snapshot,
      fxService: fx,
    });

    expect(summary.budgetStatus).toBe('INCOMPLETE_ESTIMATE');
    expect(summary.isPartialEstimate).toBe(true);
    expect(summary.missingPriceCount).toBe(1);
    expect(summary.missingPriceItems).toEqual(['Secret Tea House']);
    expect(summary.estimatedMinUserCurrencyMinor).toBe(100000);
    expect(summary.planningAssumptions.join(' ')).toContain('never counted as free');
  });

  it('8. Multi-currency conversion accurately converts JPY & SGD stop prices into user MYR budget', async () => {
    const fx = createMockFx(); // USD=1, JPY=150, MYR=4.5, SGD=1.35
    const snapshot = await fx.createSnapshot({
      baseCurrency: 'MYR',
      destinationCurrency: 'JPY',
    });

    const stops: AiRouteStop[] = [
      makeStop({
        title: 'Tokyo Tower Main Deck',
        category: 'Culture',
        pricing: {
          type: 'FIXED',
          minAmount: 1500, // 1500 JPY / 150 = $10 -> 10 * 4.5 = MYR 45.00
          maxAmount: 1500,
          currency: 'JPY',
          unit: 'adult',
          description: 'JPY 1,500 / adult',
          childPriceText: null,
          sourceName: 'Tokyo Tower',
          sourceUrl: 'https://www.tokyotower.co.jp/',
          sourceType: 'OFFICIAL',
          checkedAt: new Date().toISOString(),
          applicableDate: null,
          dateDependent: false,
          verificationStatus: 'VERIFIED',
          evidenceText: 'Main Deck JPY 1,500',
        },
      }),
      makeStop({
        title: 'Regional Rail Pass (priced in SGD)',
        category: 'Transport',
        pricing: {
          type: 'FIXED',
          minAmount: 13.5, // 13.5 SGD / 1.35 = $10 -> 10 * 4.5 = MYR 45.00
          maxAmount: 13.5,
          currency: 'SGD',
          unit: 'person',
          description: 'SGD 13.50 / person',
          childPriceText: null,
          sourceName: 'JR Pass',
          sourceUrl: 'https://www.jreast.co.jp/',
          sourceType: 'OFFICIAL',
          checkedAt: new Date().toISOString(),
          applicableDate: null,
          dateDependent: false,
          verificationStatus: 'VERIFIED',
          evidenceText: 'SGD 13.50',
        },
      }),
    ];

    const summary = await calculateItineraryBudget({
      stops,
      userBudgetAmount: 500,
      budgetType: 'PER_PERSON',
      groupSize: 1,
      pricingStatus: 'COMPLETE',
      snapshot,
      fxService: fx,
    });

    // Total = MYR 45 + MYR 45 = MYR 90.00 (9000 minor)
    expect(summary.userBudgetCurrency).toBe('MYR');
    expect(summary.estimatedMinUserCurrencyMinor).toBe(9000);
    expect(summary.estimatedMaxUserCurrencyMinor).toBe(9000);
    expect(summary.remainingMinUserCurrencyMinor).toBe(50000 - 9000);
    expect(summary.budgetStatus).toBe('WITHIN_BUDGET');
  });

  it('9 & 10. Gemini failure activates Groq fallback with identical schema & POST /api/v1/ai/recalculate-budget recalculates selected subset', async () => {
    const failingGemini: AiTextProvider = {
      name: 'gemini-3.5-flash-lite',
      generateJson: vi.fn(async () => {
        throw new ProviderError('gemini-3.5-flash-lite', 503, 'Overloaded');
      }),
    };

    const workingGroq: AiTextProvider = {
      name: 'groq:openai/gpt-oss-120b',
      generateJson: vi.fn(async () =>
        JSON.stringify({
          reply: 'Generated smoothly by Groq fallback.',
          suggestions: ['Adjust pacing'],
          routeCard: {
            title: 'Tokyo',
            highlights: ['Culture', 'Food'],
            stops: [
              {
                dayIndex: 1,
                title: 'Asakusa Shrine',
                category: 'Culture',
                startTime: '09:30',
                endTime: '10:30',
                durationMin: 60,
                note: 'Historic shrine.',
                address: 'Asakusa, Tokyo',
                lat: 35.7151,
                lng: 139.7975,
                estimatedCostUsd: 0,
                requiresAdvanceBooking: false,
              },
              {
                dayIndex: 1,
                title: 'Tsukiji Seafood Lunch',
                category: 'Food',
                startTime: '12:00',
                endTime: '13:30',
                durationMin: 90,
                note: 'Fresh local seafood.',
                address: 'Tsukiji, Tokyo',
                lat: 35.6655,
                lng: 139.7707,
                estimatedCostUsd: 20,
                estimatedCostMinUsd: 16,
                estimatedCostMaxUsd: 24,
                requiresAdvanceBooking: false,
              },
            ],
          },
        }),
      ),
    };

    const orchestrator = new AiOrchestrator({
      primary: failingGemini,
      fallback: workingGroq,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
    });

    const app = createApp({
      tokenVerifier: mockVerifier,
      aiOrchestrator: orchestrator,
    });

    // Scenario 9: Gemini unavailable -> Groq fallback succeeds with full budgetSummary & breakdown
    const chatRes = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        prompt:
          'Create a 1-day solo itinerary for Tokyo with flexible dates, budget JPY 20000, interests Culture and Food.',
      });

    expect(chatRes.status, JSON.stringify(chatRes.body)).toBe(200);
    expect(chatRes.body.meta.fallbackUsed).toBe(true);
    expect(chatRes.body.data.routeCard.budgetSummary.userBudgetCurrency).toBe('JPY');
    expect(chatRes.body.data.routeCard.budgetSummary.categoryBreakdown.length).toBeGreaterThanOrEqual(
      3,
    );

    // Scenario 10: User selects ONLY 1 of the 2 stops -> POST /api/v1/ai/recalculate-budget recalculates subset!
    const selectedOnlyFood = [
      makeStop({
        title: 'Tsukiji Seafood Lunch',
        category: 'Food',
        pricing: {
          type: 'RANGE',
          minAmount: 1800,
          maxAmount: 2600,
          currency: 'JPY',
          unit: 'meal',
          description: 'JPY 1,800–2,600 / meal',
          childPriceText: null,
          sourceName: 'Tsukiji Market',
          sourceUrl: 'https://www.tsukiji.or.jp/',
          sourceType: 'OFFICIAL',
          checkedAt: new Date().toISOString(),
          applicableDate: null,
          dateDependent: false,
          verificationStatus: 'VERIFIED',
          evidenceText: 'Bowls JPY 1,800–2,600.',
        },
      }),
    ];

    const recalcRes = await request(app)
      .post('/api/v1/ai/recalculate-budget')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        stops: selectedOnlyFood,
        userBudgetAmount: 20000,
        userBudgetCurrency: 'JPY',
        destinationCurrency: 'JPY',
        budgetType: 'PER_PERSON',
        groupSize: 1,
        pricingStatus: 'COMPLETE',
      });

    expect(recalcRes.status, JSON.stringify(recalcRes.body)).toBe(200);
    const recalcSummary = recalcRes.body.data.budgetSummary;
    expect(recalcSummary.estimatedMinUserCurrencyMinor).toBe(180000);
    expect(recalcSummary.estimatedMaxUserCurrencyMinor).toBe(260000);
    expect(recalcSummary.remainingMinUserCurrencyMinor).toBe(2000000 - 260000);
    expect(recalcSummary.budgetStatus).toBe('WITHIN_BUDGET');
  });
});
