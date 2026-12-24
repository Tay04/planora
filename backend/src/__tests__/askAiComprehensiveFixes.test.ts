import { describe, expect, it, vi } from 'vitest';
import {
  CurrencyExchangeService,
  type ExchangeRateSnapshot,
} from '../services/currency/fxService.js';
import {
  GeoapifyService,
  type RouteDirectionsResult,
} from '../services/geo/geoapify.js';
import { planItineraryTransport } from '../services/geo/transport-planner.js';
import {
  AiOrchestrator,
  _formatStructuredPreferencesForPrompt,
  _mergeTripAndProfileTaste,
} from '../services/ai/orchestrator.js';
import { evaluateTravelPlanningTurn } from '../services/ai/planningEngine.js';
import {
  createEmptyPlanningState,
  type AiRouteStop,
  type AiTextProvider,
  type TransportSegment,
  type TravelTasteInput,
} from '../services/ai/schemas.js';
import { calculateItineraryBudget } from '../services/pricing/budget-calculator.js';

function makeSnapshot(
  baseCurrency = 'MYR',
  destinationCurrency = 'MYR',
): ExchangeRateSnapshot {
  return {
    baseCurrency,
    destinationCurrency,
    baseToUsdRate: baseCurrency === 'MYR' ? 0.225 : 1,
    usdToDestinationRate: destinationCurrency === 'MYR' ? 4.4444 : 1,
    usdToBaseRate: baseCurrency === 'MYR' ? 4.4444 : 1,
    provider: 'test-fx',
    cached: true,
    fetchedAt: '2026-12-24T00:00:00.000Z',
  };
}

function makeMockFxService(snapshot: ExchangeRateSnapshot): CurrencyExchangeService {
  const svc = new CurrencyExchangeService(async () => new Response('{}'));
  vi.spyOn(svc, 'createSnapshot').mockResolvedValue(snapshot);
  vi.spyOn(svc, 'getUsdRates').mockResolvedValue({
    table: {
      rates: { USD: 1, MYR: 4.4444, JPY: 150, SGD: 1.35 },
      provider: 'test-fx',
      fetchedAt: snapshot.fetchedAt,
    },
    cached: true,
  });
  return svc;
}

function makeStop(overrides: Partial<AiRouteStop> = {}): AiRouteStop {
  return {
    dayIndex: 1,
    title: 'Concubine Lane',
    category: 'Culture',
    startTime: '09:30',
    endTime: '11:00',
    durationMin: 90,
    note: 'Historic alleyways and heritage shophouses.',
    address: 'Concubine Lane, Ipoh Old Town, Perak',
    lat: 4.5967,
    lng: 101.0772,
    estimatedCostUsd: 0,
    estimatedCostMinUsd: null,
    estimatedCostMaxUsd: null,
    estimatedTransportCostUsd: 0,
    costScope: 'PER_PERSON',
    openingHoursNote: 'Open daily 08:00-18:00',
    estimatedCostMinor: 0,
    requiresAdvanceBooking: false,
    imageUrl: null,
    pricing: {
      type: 'FREE',
      minAmount: 0,
      maxAmount: 0,
      currency: 'MYR',
      unit: 'per person',
      description: 'Free admission',
      childPriceText: null,
      sourceName: 'Tourism Perak',
      sourceUrl: 'https://tourismperakmalaysia.com/',
      sourceType: 'OFFICIAL',
      checkedAt: '2026-12-24T00:00:00.000Z',
      applicableDate: null,
      dateDependent: false,
      verificationStatus: 'VERIFIED',
      evidenceText: 'Free admission',
    },
    ...overrides,
  };
}

describe('Ask AI Comprehensive Fixes (Destination, Preferences, Transport & Budget)', () => {
  // ---------------------------------------------------------------------------
  // Case 1: Ipoh, Malaysia destination context preservation (and unknown "<City>, <Country>")
  // ---------------------------------------------------------------------------
  it('1. Preserves Ipoh, Malaysia and any "<City>, <Country>" across turns without re-asking city', async () => {
    const turn1 = await evaluateTravelPlanningTurn({
      userId: 'u1',
      request: {
        prompt: 'Plan a trip to Ipoh, Malaysia',
        history: [],
      },
      now: new Date('2026-12-20T00:00:00Z'),
    });

    expect(turn1.state.destination).toBe('Ipoh, Malaysia');
    expect(turn1.state.destinationCity).toBe('Ipoh');
    expect(turn1.state.destinationCountry).toBe('Malaysia');
    expect(turn1.state.destinationLevel).toBe('CITY');
    expect(turn1.state.countryCode).toBe('MY');
    expect(turn1.state.pendingCountryOnly).toBeNull();
    expect(turn1.state.missingFields).not.toContain('destination');
    expect(turn1.state.missingFields).not.toContain('destinationCity');
    expect(turn1.followUpMessage?.toLowerCase()).not.toContain('which city in malaysia');

    // Follow-up turn answering dates & travellers must never downgrade destination to Malaysia
    const turn2 = await evaluateTravelPlanningTurn({
      userId: 'u1',
      request: {
        prompt: '3 days flexible, solo, MYR 2000',
        planningState: turn1.state,
        history: [],
      },
      now: new Date('2026-12-20T00:00:00Z'),
    });
    expect(turn2.state.destination).toBe('Ipoh, Malaysia');
    expect(turn2.state.pendingCountryOnly).toBeNull();
    expect(turn2.followUpMessage?.toLowerCase()).not.toContain('which city in malaysia');

    // Generic "<City>, <Country>" NOT in KNOWN_CITIES must also resolve as CITY, never country-only
    const customCity = await evaluateTravelPlanningTurn({
      userId: 'u1',
      request: {
        prompt: 'I want to visit Sandakan, Malaysia',
        history: [],
      },
      now: new Date('2026-12-20T00:00:00Z'),
    });
    expect(customCity.state.destination).toBe('Sandakan, Malaysia');
    expect(customCity.state.destinationCity).toBe('Sandakan');
    expect(customCity.state.destinationCountry).toBe('Malaysia');
    expect(customCity.state.destinationLevel).toBe('CITY');
    expect(customCity.state.pendingCountryOnly).toBeNull();
  });

  // ---------------------------------------------------------------------------
  // Cases 2 & 3: Profile prefill & temporary trip override (unchecking Profile items NEVER resurrects them!)
  // ---------------------------------------------------------------------------
  it('2-3. Respects trip-confirmed preferences and NEVER resurrects unchecked Profile items', async () => {
    const profileTaste: TravelTasteInput = {
      companions: ['Solo'],
      interests: ['Local Food', 'Heritage Walks', 'Cafes & Slow Living'],
      surprises: ['Pop-Up Markets & Festivals'],
      avoidances: ['Overcrowded Schedules', 'Early 6 AM Starts'],
      specialNeeds: ['Halal-Friendly'],
    };

    // User unchecks "Pop-Up Markets & Festivals" and "Halal-Friendly" for THIS trip,
    // and adds "Long Queue Traps" temporarily
    const confirmedForTrip: TravelTasteInput = {
      companions: ['Solo'],
      interests: ['Local Food', 'Heritage Walks', 'Food', 'Culture'],
      surprises: [],
      avoidances: ['Overcrowded Schedules', 'Early 6 AM Starts', 'Long Queue Traps'],
      specialNeeds: [],
    };

    const merged = _mergeTripAndProfileTaste(confirmedForTrip, profileTaste, true);
    expect(merged).toBeDefined();
    expect(merged!.surprises).toEqual([]); // Unchecked item NOT resurrected!
    expect(merged!.specialNeeds).toEqual([]); // Unchecked item NOT resurrected!
    expect(merged!.avoidances).toEqual([
      'Overcrowded Schedules',
      'Early 6 AM Starts',
      'Long Queue Traps',
    ]);
    // Profile object itself remains untouched
    expect(profileTaste.surprises).toEqual(['Pop-Up Markets & Festivals']);
    expect(profileTaste.specialNeeds).toEqual(['Halal-Friendly']);
  });

  // ---------------------------------------------------------------------------
  // Case 5 & 6: Avoidance semantics + full preference forwarding to Gemini & Groq
  // ---------------------------------------------------------------------------
  it('5-6. Formats Avoidances with explicit MUST AVOID semantics and forwards all preferences to Gemini & Groq', async () => {
    const effectiveTaste: TravelTasteInput = {
      companions: ['Solo'],
      interests: ['Local Food', 'Heritage Walks', 'Cafes & Slow Living', 'Food', 'Culture', 'Relaxation'],
      surprises: ['Hidden Neighborhood Gems'],
      avoidances: ['Overcrowded Schedules', 'Early 6 AM Starts', 'Long Queue Traps'],
      specialNeeds: ['Halal-Friendly', 'Wheelchair Accessible'],
    };

    const blocks = _formatStructuredPreferencesForPrompt(
      ['Food', 'Culture', 'Relaxation'],
      effectiveTaste,
      [],
    );
    const joined = blocks.join('\n');

    expect(joined).toContain('Travel Interests (core categories): Food, Culture, Relaxation');
    expect(joined).toContain('Preferred Travel Experiences: Local Food, Heritage Walks, Cafes & Slow Living');
    expect(joined).toContain('Preferred Surprises & Extras: Hidden Neighborhood Gems');
    expect(joined).toContain('STRICT AVOIDANCES (MUST AVOID — NEVER INCLUDE THESE)');
    expect(joined).toContain('Early 6 AM Starts (NEVER schedule stops before 09:00)');
    expect(joined).toContain('Overcrowded Schedules');
    expect(joined).toContain('Long Queue Traps');
    expect(joined).toContain('STRICT DIETARY REQUIREMENTS: Halal-Friendly');
    expect(joined).toContain('STRICT ACCESSIBILITY REQUIREMENTS: Wheelchair Accessible');
  });

  // ---------------------------------------------------------------------------
  // Case 7: Avoid Heavy Walking / Rain -> NEVER recommends 29-min walk!
  // ---------------------------------------------------------------------------
  it('7. Never recommends 29-min walk when Avoid Heavy Walking or rain applies', async () => {
    const geoapify = new GeoapifyService();
    vi.spyOn(geoapify, 'getRouteDirections').mockImplementation(
      async (waypoints, mode) => {
        const res: RouteDirectionsResult = {
          mode,
          totalDistanceM: mode === 'walk' ? 2400 : 2800,
          totalDurationMin: mode === 'walk' ? 29 : 7,
          legs: [
            {
              fromIndex: 0,
              toIndex: 1,
              mode,
              distanceM: mode === 'walk' ? 2400 : 2800,
              durationMin: mode === 'walk' ? 29 : 7,
            },
          ],
          polyline: waypoints.map((w) => [w.lat, w.lng]),
          provider: 'geoapify',
          fallbackUsed: mode === 'transit', // Ipoh has no Geoapify transit coverage
        };
        return { data: res, provider: 'geoapify', cached: false };
      },
    );

    const stops: AiRouteStop[] = [
      makeStop({ title: 'Han Chin Pet Soo', lat: 4.596, lng: 101.077 }),
      makeStop({ title: 'Kellie Castle Cafe', lat: 4.616, lng: 101.095 }),
    ];

    const plan = await planItineraryTransport({
      stops,
      geoapify,
      effectiveTaste: {
        companions: ['Solo'],
        interests: ['Culture'],
        surprises: [],
        avoidances: ['Heavy Walking (>15k steps)'],
        specialNeeds: [],
      },
      weatherNotice: 'Light Drizzle (24-27C): 100% rain likelihood between 08:00 and 21:00.',
      groupSize: 1,
    });

    expect(plan.segments).toHaveLength(1);
    expect(plan.segments[0]!.mode).toBe('drive');
    expect(plan.segments[0]!.modeLabel).toBe('Ride-hailing / Taxi');
    expect(plan.segments[0]!.durationMin).toBe(7);
    expect(plan.segments[0]!.pricingStatus).toBe('UNAVAILABLE');
    expect(plan.segments[0]!.estimatedCostMinUserMinor).toBeNull();
    expect(plan.segments[0]!.reason.toLowerCase()).toContain('rain');
    expect(plan.segments[0]!.reason.toLowerCase()).toContain('heavy walking');
    expect(plan.stops[0]!.transitToNext?.mode).toBe('drive');
  });

  // ---------------------------------------------------------------------------
  // Case 8: Walking-only itinerary -> Transportation cost MUST be 0 (FREE)
  // ---------------------------------------------------------------------------
  it('8. Walking-only itinerary calculates Transportation = 0 even if LLM had non-zero estimatedTransportCostUsd', async () => {
    const snapshot = makeSnapshot('MYR', 'MYR');
    const fxService = makeMockFxService(snapshot);

    const stops: AiRouteStop[] = [
      makeStop({
        title: 'Concubine Lane',
        estimatedTransportCostUsd: 15, // Fabricated LLM guess must be IGNORED!
        transitToNext: {
          mode: 'walk',
          modeLabel: 'Walk',
          distanceM: 120,
          durationMin: 2,
          pricingStatus: 'FREE',
          costScope: 'FREE',
          estimatedCostMinUserMinor: 0,
          estimatedCostMaxUserMinor: 0,
          reason: 'Short 120 m walk (2 min) between nearby stops.',
          sourceMethod: 'Geoapify Routing (walk)',
        },
      }),
      makeStop({
        title: 'Restoran Ipoh Kong Heng',
        estimatedTransportCostUsd: 12,
      }),
    ];

    const budget = await calculateItineraryBudget({
      stops,
      userBudgetAmount: 2000,
      budgetType: 'PER_PERSON',
      groupSize: 1,
      pricingStatus: 'COMPLETE',
      snapshot,
      fxService,
    });

    const transportCat = budget.categoryBreakdown.find(
      (c) => c.key === 'TRANSPORTATION',
    );
    expect(transportCat).toBeDefined();
    expect(transportCat!.minUserCurrencyMinor).toBe(0);
    expect(transportCat!.maxUserCurrencyMinor).toBe(0);
    expect(transportCat!.missingPriceCount).toBe(0);
    expect(budget.transportSegments).toHaveLength(1);
    expect(budget.transportSegments[0]!.pricingStatus).toBe('FREE');
    expect(budget.transportSegments[0]!.estimatedCostMinUserMinor).toBe(0);
    expect(budget.budgetStatus).toBe('WITHIN_BUDGET');
  });

  // ---------------------------------------------------------------------------
  // Case 9 & 11: Mixed Walking + Verified Paid Transport -> exact sum invariant
  // ---------------------------------------------------------------------------
  it('9 & 11. Mixed Walking + Paid Transport sums strictly to segment total (PER_VEHICLE vs PER_PERSON)', async () => {
    const snapshot = makeSnapshot('MYR', 'MYR');
    const fxService = makeMockFxService(snapshot);

    const segments: TransportSegment[] = [
      {
        dayIndex: 1,
        fromIndex: 0,
        toIndex: 1,
        fromTitle: 'Stop A',
        toTitle: 'Stop B',
        mode: 'walk',
        modeLabel: 'Walk',
        distanceM: 250,
        durationMin: 3,
        estimatedCostMinUserMinor: 0,
        estimatedCostMaxUserMinor: 0,
        costScope: 'FREE',
        pricingStatus: 'FREE',
        reason: 'Short walk',
        sourceMethod: 'Geoapify Routing (walk)',
        sourceUrl: null,
        fxBasis: null,
      },
      {
        dayIndex: 1,
        fromIndex: 1,
        toIndex: 2,
        fromTitle: 'Stop B',
        toTitle: 'Stop C',
        mode: 'transit',
        modeLabel: 'Public Transit',
        distanceM: 4200,
        durationMin: 18,
        estimatedCostMinUserMinor: 300, // MYR 3.00 per person
        estimatedCostMaxUserMinor: 500, // MYR 5.00 per person
        costScope: 'PER_PERSON',
        pricingStatus: 'VERIFIED',
        reason: 'Direct rail link',
        sourceMethod: 'RapidKL official fare table',
        sourceUrl: 'https://myrapid.com.my/',
        fxBasis: null,
      },
      {
        dayIndex: 1,
        fromIndex: 2,
        toIndex: 3,
        fromTitle: 'Stop C',
        toTitle: 'Stop D',
        mode: 'drive',
        modeLabel: 'Ride-hailing / Taxi',
        distanceM: 6000,
        durationMin: 14,
        estimatedCostMinUserMinor: 1500, // MYR 15.00 per vehicle
        estimatedCostMaxUserMinor: 2000, // MYR 20.00 per vehicle
        costScope: 'PER_VEHICLE',
        pricingStatus: 'ESTIMATED',
        reason: 'Shared vehicle for 2 travellers',
        sourceMethod: 'Verified local taxi tariff',
        sourceUrl: null,
        fxBasis: null,
      },
    ];

    const budget = await calculateItineraryBudget({
      stops: [makeStop({ title: 'Stop A' }), makeStop({ title: 'Stop B' }), makeStop({ title: 'Stop C' }), makeStop({ title: 'Stop D' })],
      transportSegments: segments,
      userBudgetAmount: 2000,
      budgetType: 'TOTAL_GROUP',
      groupSize: 2,
      adultsCount: 2,
      childrenCount: 0,
      pricingStatus: 'COMPLETE',
      snapshot,
      fxService,
    });

    // Transit PER_PERSON x 2 = 600..1000; Taxi PER_VEHICLE x 1 = 1500..2000; Walk = 0
    // Total Transportation = 2100..3000 minor MYR (MYR 21.00 - MYR 30.00)
    const transportCat = budget.categoryBreakdown.find(
      (c) => c.key === 'TRANSPORTATION',
    )!;
    const sumMin = budget.transportSegments.reduce(
      (acc, s) => acc + (s.estimatedCostMinUserMinor ?? 0),
      0,
    );
    const sumMax = budget.transportSegments.reduce(
      (acc, s) => acc + (s.estimatedCostMaxUserMinor ?? 0),
      0,
    );
    expect(transportCat.minUserCurrencyMinor).toBe(2100);
    expect(transportCat.maxUserCurrencyMinor).toBe(3000);
    expect(transportCat.minUserCurrencyMinor).toBe(sumMin);
    expect(transportCat.maxUserCurrencyMinor).toBe(sumMax);
  });

  // ---------------------------------------------------------------------------
  // Case 10: Paid transport with unverified fare -> Price Unavailable + Partial Estimate
  // ---------------------------------------------------------------------------
  it('10. Unverified paid transport marks Partial Estimate and never fabricates fare', async () => {
    const snapshot = makeSnapshot('MYR', 'MYR');
    const fxService = makeMockFxService(snapshot);

    const stops: AiRouteStop[] = [
      makeStop({
        title: 'Han Chin Pet Soo',
        transitToNext: {
          mode: 'drive',
          modeLabel: 'Ride-hailing / Taxi',
          distanceM: 2800,
          durationMin: 7,
          pricingStatus: 'UNAVAILABLE',
          costScope: 'PER_VEHICLE',
          estimatedCostMinUserMinor: null,
          estimatedCostMaxUserMinor: null,
          reason: 'Rain expected',
          sourceMethod: 'Geoapify Routing (drive) · Live fare not verified',
        },
      }),
      makeStop({ title: 'Kek Lok Tong' }),
    ];

    const budget = await calculateItineraryBudget({
      stops,
      userBudgetAmount: 2000,
      budgetType: 'PER_PERSON',
      groupSize: 1,
      pricingStatus: 'COMPLETE',
      snapshot,
      fxService,
    });

    const transportCat = budget.categoryBreakdown.find(
      (c) => c.key === 'TRANSPORTATION',
    )!;
    expect(transportCat.minUserCurrencyMinor).toBe(0);
    expect(transportCat.maxUserCurrencyMinor).toBe(0);
    expect(transportCat.missingPriceCount).toBe(1);
    expect(budget.isPartialEstimate).toBe(true);
    expect(budget.budgetStatus).toBe('INCOMPLETE_ESTIMATE');
    expect(budget.missingPriceItems).toContain(
      'Han Chin Pet Soo → Kek Lok Tong (Ride-hailing / Taxi)',
    );
  });

  // ---------------------------------------------------------------------------
  // Case 12: Reordering / deleting stops recalculates affected routes & transport cost
  // ---------------------------------------------------------------------------
  it('12. Reordering stops with recomputeRoutes=true updates transportSegments and transitToNext', async () => {
    const snapshot = makeSnapshot('MYR', 'MYR');
    const fxService = makeMockFxService(snapshot);
    const geoapify = new GeoapifyService();
    const routeSpy = vi
      .spyOn(geoapify, 'getRouteDirections')
      .mockImplementation(async (waypoints, mode) => ({
        data: {
          mode,
          totalDistanceM: 320,
          totalDurationMin: 4,
          legs: [
            {
              fromIndex: 0,
              toIndex: 1,
              mode,
              distanceM: 320,
              durationMin: 4,
            },
          ],
          polyline: waypoints.map((w) => [w.lat, w.lng]),
          provider: 'geoapify',
          fallbackUsed: false,
        },
        provider: 'geoapify',
        cached: false,
      }));

    const dummyProvider: AiTextProvider = {
      name: 'mock-gemini',
      generateJson: async () => '{}',
    };
    const orchestrator = new AiOrchestrator({
      primary: dummyProvider,
      fallback: dummyProvider,
      geoapify,
      fxService,
      imageFetch: async () => new Response('{}'),
    });

    const reorderedStops = [
      makeStop({ title: 'Stop B', lat: 4.598, lng: 101.078 }),
      makeStop({ title: 'Stop A', lat: 4.596, lng: 101.077 }),
    ];

    const res = await orchestrator.recalculateBudgetWithRoutes({
      stops: reorderedStops,
      userBudgetAmount: 2000,
      userBudgetCurrency: 'MYR',
      destinationCurrency: 'MYR',
      budgetType: 'PER_PERSON',
      groupSize: 1,
      recomputeRoutes: true,
    });

    expect(routeSpy).toHaveBeenCalled();
    expect(res.budgetSummary.transportSegments).toHaveLength(1);
    expect(res.budgetSummary.transportSegments[0]!.fromTitle).toBe('Stop B');
    expect(res.budgetSummary.transportSegments[0]!.toTitle).toBe('Stop A');
    expect(res.stops[0]!.transitToNext?.distanceM).toBe(320);
    expect(res.stops[1]!.transitToNext).toBeUndefined();
  });

  // ---------------------------------------------------------------------------
  // Case 14: Gemini -> Groq failover preserves full destination & preference context
  // ---------------------------------------------------------------------------
  it('14. Gemini to Groq failover preserves full Ipoh destination and all confirmed preferences', async () => {
    const snapshot = makeSnapshot('MYR', 'MYR');
    const fxService = makeMockFxService(snapshot);
    const geoapify = new GeoapifyService();
    vi.spyOn(geoapify, 'searchPlaces').mockResolvedValue({
      data: [],
      provider: 'geoapify',
      cached: false,
    });
    vi.spyOn(geoapify, 'getRouteDirections').mockResolvedValue({
      data: {
        mode: 'walk',
        totalDistanceM: 250,
        totalDurationMin: 3,
        legs: [{ fromIndex: 0, toIndex: 1, mode: 'walk', distanceM: 250, durationMin: 3 }],
        polyline: [[4.596, 101.077], [4.597, 101.078]],
        provider: 'geoapify',
        fallbackUsed: false,
      },
      provider: 'geoapify',
      cached: false,
    });

    let capturedGroqPrompt = '';
    const failingGemini: AiTextProvider = {
      name: 'gemini',
      generateJson: async () => {
        throw new Error('429 RESOURCE_EXHAUSTED');
      },
    };
    const succeedingGroq: AiTextProvider = {
      name: 'groq',
      generateJson: async (_sys, userPrompt) => {
        capturedGroqPrompt = userPrompt;
        return JSON.stringify({
          reply: 'Here is your relaxed Ipoh itinerary starting at 09:30.',
          suggestions: ['Adjust daily pacing'],
          routeCard: {
            title: 'Ipoh',
            highlights: ['Old Town Heritage', 'Ipoh White Coffee'],
            pacingNote: 'Starts at 09:30 daily to avoid early 6 AM starts.',
            stops: [
              {
                dayIndex: 1,
                title: 'Concubine Lane',
                category: 'Culture',
                startTime: '09:30',
                endTime: '11:00',
                durationMin: 90,
                note: 'Heritage alleyway in Ipoh Old Town.',
                address: 'Concubine Lane, Ipoh, Perak',
                lat: 4.5967,
                lng: 101.0772,
                estimatedCostUsd: 0,
                estimatedTransportCostUsd: 0,
                costScope: 'PER_PERSON',
                openingHoursNote: 'Open daily 08:00-18:00',
                requiresAdvanceBooking: false,
              },
              {
                dayIndex: 1,
                title: 'Restoran Ipoh Kong Heng',
                category: 'Food',
                startTime: '11:15',
                endTime: '12:45',
                durationMin: 90,
                note: 'Classic Ipoh white coffee and local dishes.',
                address: '75 Panglima Lane, Ipoh Old Town',
                lat: 4.5971,
                lng: 101.0779,
                estimatedCostUsd: 5,
                estimatedTransportCostUsd: 0,
                costScope: 'PER_PERSON',
                openingHoursNote: 'Open daily 07:30-16:00',
                requiresAdvanceBooking: false,
              },
            ],
          },
        });
      },
    };

    const orchestrator = new AiOrchestrator({
      primary: failingGemini,
      fallback: succeedingGroq,
      geoapify,
      fxService,
      imageFetch: async () => new Response('{}'),
    });

    const state = {
      ...createEmptyPlanningState('conv-ipoh', 'user-1'),
      destination: 'Ipoh, Malaysia',
      destinationCity: 'Ipoh',
      destinationCountry: 'Malaysia',
      destinationLevel: 'CITY' as const,
      countryCode: 'MY',
      destinationCurrency: 'MYR',
      travelDateMode: 'FLEXIBLE_DURATION' as const,
      tripDuration: 1,
      groupSize: 1,
      adultsCount: 1,
      childrenCount: 0,
      budgetAmount: 2000,
      budgetCurrency: 'MYR',
      budgetCurrencySource: 'USER_EXPLICIT' as const,
      budgetType: 'PER_PERSON' as const,
      travelInterests: [],
      tripPreferences: null,
      tripPreferencesConfirmed: false,
      currentQuestion: 'travelInterests',
      generationStatus: 'WAITING_FOR_USER' as const,
    };

    const result = await orchestrator.chat(
      {
        conversationId: 'conv-ipoh',
        prompt: 'Travel Interests: Food, Culture\nAvoid: Early 6 AM Starts, Overcrowded Schedules',
        planningState: state,
        structuredSelection: {
          travelInterests: ['Food', 'Culture'],
          tripPreferences: {
            companions: ['Solo'],
            interests: ['Local Food', 'Heritage Walks', 'Food', 'Culture'],
            surprises: [],
            avoidances: ['Early 6 AM Starts', 'Overcrowded Schedules'],
            specialNeeds: ['Halal-Friendly'],
          },
          tripPreferencesConfirmed: true,
        },
        travelTaste: {
          companions: ['Solo'],
          interests: ['Local Food', 'Heritage Walks'],
          surprises: ['Pop-Up Markets & Festivals'], // Unchecked for this trip!
          avoidances: ['Early 6 AM Starts'],
          specialNeeds: ['Halal-Friendly'],
        },
        history: [],
      },
      { userId: 'user-1' },
    );

    expect(result.meta.provider).toBe('groq');
    expect(result.data.routeCard).toBeDefined();
    expect(result.data.routeCard!.city).toBe('Ipoh');
    expect(capturedGroqPrompt).toContain('Destination: Ipoh, Malaysia');
    expect(capturedGroqPrompt).toContain('Early 6 AM Starts (NEVER schedule stops before 09:00)');
    expect(capturedGroqPrompt).toContain('STRICT DIETARY REQUIREMENTS: Halal-Friendly');
    expect(capturedGroqPrompt).not.toContain('Pop-Up Markets & Festivals');
    expect(result.data.routeCard!.confirmedAvoidances).toEqual([
      'Early 6 AM Starts',
      'Overcrowded Schedules',
    ]);
    expect(result.data.routeCard!.travelPreferencesSummary).toContain(
      'Avoid: Early 6 AM Starts',
    );
  });
});
