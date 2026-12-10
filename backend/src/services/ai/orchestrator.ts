import { env } from '../../config/env.js';
import { AppError } from '../../middleware/errorHandler.js';
import { HOUR_MS, TtlLruCache } from '../../utils/ttlCache.js';
import {
  CurrencyExchangeService,
  type ExchangeRateSnapshot,
} from '../currency/fxService.js';
import {
  haversineDistanceMeters,
  type GeoapifyService,
  type PlaceSearchResult,
} from '../geo/geoapify.js';
import type { OpenMeteoService } from '../geo/openMeteo.js';
import { GeminiProvider, RequestCancelledError } from './gemini.js';
import { GroqProvider } from './groq.js';
import { buildMockItineraryFromState } from './mockFixtures.js';
import {
  computeMissingFields,
  diffDaysInclusive,
  evaluateTravelPlanningTurn,
} from './planningEngine.js';
import {
  llmItineraryOutputSchema,
  verifiedDateConfigSchema,
  type AiChatRequest,
  type AiChatResponse,
  type AiGeneratePlanRequest,
  type AiProgressEvent,
  type AiRouteCard,
  type AiRouteStop,
  type AiTextProvider,
  type BudgetSummary,
  type LlmItineraryOutput,
  type TravelPlanningState,
} from './schemas.js';

export interface OrchestratedAiResult {
  data: AiChatResponse;
  meta: {
    provider: string;
    cached: boolean;
    isMock: boolean;
    fallbackUsed: boolean;
  };
}

export interface AiOrchestratorOptions {
  primary?: AiTextProvider;
  fallback?: AiTextProvider;
  geoapify: GeoapifyService;
  fxService?: CurrencyExchangeService;
  openMeteo?: OpenMeteoService;
  isMockMode?: () => boolean;
}

/**
 * Shared system prompt used identically by BOTH Gemini 2.5 Flash and Groq Llama 3.3 70B
 * so provider failover produces the exact same JSON schema, date-mode rules, and USD cost basis.
 */
const ITINERARY_SYSTEM_PROMPT = `You are Planora, a precise English-only travel planning specialist.
All required travel inputs have already been validated by the backend. Your job is to return ONLY valid JSON (no markdown fences, no commentary) matching:
{
  "reply": "Clear, helpful 2-4 sentence English summary.",
  "suggestions": ["Up to 3 short follow-up suggestions"],
  "routeCard": {
    "title": "Concise trip title",
    "highlights": ["Up to 4 short tags"],
    "stops": [
      {
        "dayIndex": 1,
        "title": "Real Place Name",
        "category": "Culture|Food|Adventure|Nightlife|Relaxation|Landmark",
        "startTime": "09:30",
        "endTime": "11:00",
        "note": "Practical 1-2 sentence tip.",
        "address": "Street or neighborhood address",
        "lat": 35.7148,
        "lng": 139.7967,
        "estimatedCostUsd": 20,
        "requiresAdvanceBooking": false
      }
    ]
  }
}
Strict Rules:
1. English only. Zero emojis.
2. Cover EVERY day from dayIndex 1 through the requested tripDuration.
3. All stop costs ("estimatedCostUsd") MUST be realistic per-person estimates in USD (do NOT invent exchange rates and do NOT fabricate unrealistically cheap $0-$1 prices just to fit a budget).
4. Only recommend real, geographically clustered places matching the traveller's Travel Interests.
5. If travelDateMode is FLEXIBLE_DURATION: NEVER invent specific calendar dates or weather forecasts. Mark advance-reservation attractions with "requiresAdvanceBooking": true.
6. If travelDateMode is SPECIFIC_DATES: respect weekday opening hours and seasonal availability for the provided date range.`;

/** Strips email addresses and phone numbers before sending text to free-tier LLMs. */
export function stripPii(text: string): string {
  return text
    .replace(/[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}/g, '[redacted-email]')
    .replace(/(?:\+?\d[\d\s\-()]{7,}\d)/g, '[redacted-phone]');
}

/**
 * Central AI orchestrator implementing Planora's 20-step workflow:
 * 1-8. Structured TravelPlanningState extraction, validation & missing-field gate
 * 9-10. Smart currency detection & consistent USD FX snapshot conversion
 * 11-12. Geoapify place search & date-appropriate Open-Meteo check
 * 13-16. Gemini 2.5 Flash (+ 1x Zod self-repair) -> Groq Llama 3.3 70B fallback
 * 17-19. Grounding, local+user currency conversion, remaining budget & estimates
 */
export class AiOrchestrator {
  private readonly primary: AiTextProvider;
  private readonly fallback: AiTextProvider;
  private readonly geoapify: GeoapifyService;
  private readonly fxService: CurrencyExchangeService;
  private readonly openMeteo?: OpenMeteoService;
  private readonly isMockMode: () => boolean;
  private readonly cache = new TtlLruCache<AiRouteCard>(12 * HOUR_MS, 250);

  constructor(options: AiOrchestratorOptions) {
    this.primary = options.primary ?? new GeminiProvider();
    this.fallback = options.fallback ?? new GroqProvider();
    this.geoapify = options.geoapify;
    this.fxService = options.fxService ?? new CurrencyExchangeService();
    this.openMeteo = options.openMeteo;
    this.isMockMode = options.isMockMode ?? (() => Boolean(env.AI_MOCK_MODE));
  }

  async chat(
    req: AiChatRequest,
    opts: {
      userId?: string;
      onProgress?: (event: AiProgressEvent) => void;
      signal?: AbortSignal;
      now?: Date;
    } = {},
  ): Promise<OrchestratedAiResult> {
    const emit = (status: AiProgressEvent['status'], message: string) => {
      opts.onProgress?.({ status, message });
    };
    const checkCancelled = () => {
      if (opts.signal?.aborted) {
        throw new RequestCancelledError();
      }
    };

    emit('VALIDATING_INPUT', 'Understanding your request...');
    checkCancelled();

    const sanitizedReq: AiChatRequest = {
      ...req,
      prompt: stripPii(req.prompt),
      history: req.history.map((h) => ({ ...h, text: stripPii(h.text) })),
    };

    emit('VALIDATING_INPUT', 'Checking your travel preferences...');
    const evaluation = await evaluateTravelPlanningTurn({
      request: sanitizedReq,
      userId: opts.userId ?? '',
      geoapify: this.geoapify,
      now: opts.now,
    });
    checkCancelled();

    // Pause immediately whenever required info is missing or invalid (NEVER generate prematurely!)
    if (!evaluation.isComplete) {
      return {
        data: {
          reply:
            evaluation.followUpMessage ??
            'Could you share a bit more about your travel plans?',
          suggestions: evaluation.suggestions,
          planningState: evaluation.state,
          uiAction: evaluation.uiAction,
          currencyOptions: evaluation.currencyOptions,
          routeCard: null,
        },
        meta: {
          provider: 'planning-engine',
          cached: false,
          isMock: false,
          fallbackUsed: false,
        },
      };
    }

    // All required fields are validated -> execute Steps 9-19!
    return this._generateGroundedItinerary(evaluation.state, {
      userPrompt: sanitizedReq.prompt,
      travelTaste: sanitizedReq.travelTaste,
      inferredCurrencyNotice: evaluation.inferredCurrencyNotice,
      emit,
      signal: opts.signal,
      now: opts.now,
    });
  }

  async generatePlan(
    req: AiGeneratePlanRequest,
    opts: {
      onProgress?: (event: AiProgressEvent) => void;
      signal?: AbortSignal;
      now?: Date;
    } = {},
  ): Promise<OrchestratedAiResult> {
    const emit = (status: AiProgressEvent['status'], message: string) => {
      opts.onProgress?.({ status, message });
    };

    const missing = computeMissingFields(req.planningState);
    if (missing.length > 0) {
      throw new AppError(
        400,
        'INCOMPLETE_PLANNING_STATE',
        `Cannot generate itinerary until required fields are complete: ${missing.join(', ')}.`,
      );
    }

    const dateCheck = verifiedDateConfigSchema.safeParse({
      travelDateMode: req.planningState.travelDateMode,
      startDate:
        req.planningState.travelDateMode === 'FLEXIBLE_DURATION'
          ? null
          : req.planningState.startDate,
      endDate:
        req.planningState.travelDateMode === 'FLEXIBLE_DURATION'
          ? null
          : req.planningState.endDate,
      tripDuration: req.planningState.tripDuration,
    });
    if (!dateCheck.success) {
      throw new AppError(
        400,
        'INVALID_DATE_CONFIG',
        dateCheck.error.issues[0]?.message ?? 'Invalid travel date configuration.',
      );
    }

    return this._generateGroundedItinerary(req.planningState, {
      userPrompt: req.prompt ? stripPii(req.prompt) : undefined,
      travelTaste: req.travelTaste,
      emit,
      signal: opts.signal,
      now: opts.now,
    });
  }

  private async _generateGroundedItinerary(
    state: TravelPlanningState,
    ctx: {
      userPrompt?: string;
      travelTaste?: AiChatRequest['travelTaste'];
      inferredCurrencyNotice?: string;
      emit: (status: AiProgressEvent['status'], message: string) => void;
      signal?: AbortSignal;
      now?: Date;
    },
  ): Promise<OrchestratedAiResult> {
    const checkCancelled = () => {
      if (ctx.signal?.aborted) {
        throw new RequestCancelledError();
      }
    };

    const now = ctx.now ?? new Date();
    const destination = state.destination!;
    const days = state.tripDuration!;
    const groupSize = state.groupSize!;
    const userBudgetAmount = state.budgetAmount!;
    const userCurrency = state.budgetCurrency ?? state.destinationCurrency ?? 'USD';
    const destCurrency = state.destinationCurrency ?? userCurrency;
    const budgetType = state.budgetType ?? 'PER_PERSON';

    // -------------------------------------------------------------------------
    // Step 9 & 10: Smart Currency Snapshot & USD Budget Normalization
    // -------------------------------------------------------------------------
    ctx.emit('CONVERTING_CURRENCY', 'Calculating your travel budget...');
    ctx.emit('CONVERTING_CURRENCY', 'Converting your currency...');
    checkCancelled();

    let snapshot: ExchangeRateSnapshot;
    try {
      snapshot = await this.fxService.createSnapshot({
        baseCurrency: userCurrency,
        destinationCurrency: destCurrency,
      });
    } catch (err) {
      // If reliable exchange rate cannot be obtained, pause generation and notify user cleanly!
      if (err instanceof AppError) throw err;
      throw new AppError(
        503,
        'FX_UNAVAILABLE',
        'Live exchange rates are currently unavailable, so itinerary generation is paused. Please retry shortly.',
        true,
      );
    }

    const totalBudgetInBase =
      budgetType === 'PER_PERSON' ? userBudgetAmount * groupSize : userBudgetAmount;
    const perPersonBudgetInBase =
      budgetType === 'PER_PERSON' ? userBudgetAmount : userBudgetAmount / groupSize;

    const totalBudgetUsd = this.fxService.convertToUsd(totalBudgetInBase, snapshot);
    const perPersonBudgetUsd = this.fxService.convertToUsd(
      perPersonBudgetInBase,
      snapshot,
    );
    const perPersonPerDayUsd = perPersonBudgetUsd / days;

    state.budgetInUSD = totalBudgetUsd;

    // Realistic Budget Guard — never fabricate unrealistically cheap $1 places to hide an infeasible budget!
    if (perPersonPerDayUsd < 10) {
      state.currentQuestion = 'budgetAmount';
      state.validationStatus = 'INVALID';
      state.generationStatus = 'WAITING_FOR_USER';
      return {
        data: {
          reply: `Your current budget (${userCurrency} ${userBudgetAmount.toLocaleString('en-US')} ${budgetType === 'PER_PERSON' ? 'per person' : 'total'} ≈ US$${perPersonPerDayUsd.toFixed(2)} per person/day) is too tight for realistic meals, transport, and activities in ${destination}. Please enter a higher budget or shorten the trip duration.`,
          suggestions: [
            `Increase budget to ${userCurrency} ${Math.ceil((25 * days * (budgetType === 'TOTAL_GROUP' ? groupSize : 1)) * snapshot.usdToBaseRate).toLocaleString('en-US')}`,
            'Shorten trip duration',
          ],
          planningState: state,
          uiAction: 'NONE',
          currencyOptions: [],
          routeCard: null,
        },
        meta: {
          provider: 'planning-engine',
          cached: false,
          isMock: false,
          fallbackUsed: false,
        },
      };
    }

    // -------------------------------------------------------------------------
    // Step 11 & 12: Place Grounding & Date-Accurate Weather Check
    // -------------------------------------------------------------------------
    ctx.emit('SEARCHING_PLACES', 'Searching for places and activities...');
    checkCancelled();

    let nearbyPlaces: PlaceSearchResult[] = [];
    try {
      const searchRes = await this.geoapify.searchPlaces({
        query: `${destination} ${state.travelInterests.slice(0, 2).join(' ')}`,
        lat: state.destinationLat ?? undefined,
        lng: state.destinationLng ?? undefined,
        limit: 8,
      });
      nearbyPlaces = searchRes.data;
    } catch {
      nearbyPlaces = [];
    }

    ctx.emit('SEARCHING_PLACES', 'Finding restaurants within your budget...');
    checkCancelled();

    let weatherNotice: string | null = null;
    let dateFlexibilityNote: string | null = null;

    if (state.travelDateMode === 'FLEXIBLE_DURATION') {
      weatherNotice = null;
      dateFlexibilityNote =
        'Flexible itinerary: opening hours, seasonal availability, and weather depend on your final travel dates. Attractions flagged for advance booking should be reserved once you lock in dates.';
    } else if (state.startDate) {
      const todayStr = now.toISOString().slice(0, 10);
      const daysUntilStart = diffDaysInclusive(todayStr, state.startDate) - 1;
      if (daysUntilStart > 7) {
        weatherNotice =
          'Weather forecast is not yet available because your travel dates are beyond the 7-day forecast window.';
      } else if (
        this.openMeteo &&
        state.destinationLat !== null &&
        state.destinationLng !== null
      ) {
        try {
          const wx = await this.openMeteo.getForecast({
            lat: state.destinationLat,
            lng: state.destinationLng,
            date: state.startDate,
          });
          weatherNotice = `${wx.data.condition} (${Math.round(wx.data.minTempC)}°–${Math.round(wx.data.maxTempC)}°C): ${wx.data.rainAlert.summary}`;
        } catch {
          weatherNotice =
            'Live weather forecast is temporarily unavailable for these dates.';
        }
      }
    }

    // Check 12h cache for identical complete planning parameters
    const cacheKey = this._buildCacheKey(state);
    const cachedCard = !this.isMockMode() ? this.cache.get(cacheKey) : undefined;
    if (cachedCard) {
      state.generationStatus = 'COMPLETED';
      ctx.emit('COMPLETED', 'Your itinerary is ready!');
      return {
        data: {
          reply: `${ctx.inferredCurrencyNotice ? `${ctx.inferredCurrencyNotice} ` : ''}Your personalized ${days}-day itinerary for ${destination} is ready.`,
          suggestions: ['Adjust daily pacing', 'Modify budget or interests'],
          planningState: state,
          uiAction: 'NONE',
          currencyOptions: [],
          routeCard: cachedCard,
        },
        meta: {
          provider: 'cache',
          cached: true,
          isMock: false,
          fallbackUsed: false,
        },
      };
    }

    // -------------------------------------------------------------------------
    // Step 13-15: Generate Structured Itinerary (Mock OR Gemini -> Groq Fallback)
    // -------------------------------------------------------------------------
    ctx.emit('GENERATING_ITINERARY', 'Generating your personalized itinerary...');
    checkCancelled();

    let llmOutput: LlmItineraryOutput;
    let providerName: string;
    let isMock = false;
    let fallbackUsed = false;

    if (this.isMockMode()) {
      llmOutput = buildMockItineraryFromState(state);
      providerName = 'mock-ai';
      isMock = true;
    } else {
      const llmPrompt = this._composeItineraryPrompt({
        state,
        perPersonBudgetUsd,
        totalBudgetUsd,
        nearbyPlaces,
        weatherNotice,
        travelTaste: ctx.travelTaste,
        extraNotes: ctx.userPrompt,
      });

      const generated = await this._runProvidersWithFallback(
        llmPrompt,
        ctx.signal,
      );
      llmOutput = generated.output;
      providerName = generated.provider;
      fallbackUsed = generated.fallbackUsed;
    }

    checkCancelled();

    // -------------------------------------------------------------------------
    // Step 16-19: Validate, Ground Coordinates & Convert Costs Consistently
    // -------------------------------------------------------------------------
    ctx.emit('VALIDATING_ITINERARY', 'Optimizing your travel plan...');
    const verifiedCard = await this._buildVerifiedRouteCard({
      state,
      llmOutput,
      nearbyPlaces,
      snapshot,
      weatherNotice,
      dateFlexibilityNote,
      totalBudgetUsd,
      totalBudgetInBase,
    });
    checkCancelled();

    if (!isMock) {
      this.cache.set(cacheKey, verifiedCard);
    }

    state.generationStatus = 'COMPLETED';
    ctx.emit('COMPLETED', 'Your itinerary is ready!');

    const prefix = ctx.inferredCurrencyNotice ? `${ctx.inferredCurrencyNotice} ` : '';
    return {
      data: {
        reply: `${prefix}${llmOutput.reply}`,
        suggestions: llmOutput.suggestions,
        planningState: state,
        uiAction: 'NONE',
        currencyOptions: [],
        routeCard: verifiedCard,
      },
      meta: {
        provider: providerName,
        cached: false,
        isMock,
        fallbackUsed,
      },
    };
  }

  private async _runProvidersWithFallback(
    userPrompt: string,
    signal?: AbortSignal,
  ): Promise<{
    output: LlmItineraryOutput;
    provider: string;
    fallbackUsed: boolean;
  }> {
    let primaryErrSummary = '';
    // 1. Primary: Gemini (+ 1x Zod self-repair)
    try {
      const raw = await this.primary.generateJson(
        ITINERARY_SYSTEM_PROMPT,
        userPrompt,
        signal,
      );
      const parsed = await this._parseAndRepair(
        this.primary,
        userPrompt,
        raw,
        signal,
      );
      return { output: parsed, provider: this.primary.name, fallbackUsed: false };
    } catch (err) {
      if (err instanceof RequestCancelledError) throw err;
      primaryErrSummary = err instanceof Error ? err.message : String(err);
      console.error(
        `[Planora AI] Primary provider (${this.primary.name}) failed; falling back to ${this.fallback.name}:`,
        primaryErrSummary,
      );
    }

    // 2. Fallback: Groq (uses exact same state & schema rules + 1x Zod self-repair!)
    try {
      const compactPrompt = userPrompt.slice(0, 4800);
      const rawFallback = await this.fallback.generateJson(
        ITINERARY_SYSTEM_PROMPT,
        compactPrompt,
        signal,
      );
      const parsedFallback = await this._parseAndRepair(
        this.fallback,
        compactPrompt,
        rawFallback,
        signal,
      );
      return {
        output: parsedFallback,
        provider: this.fallback.name,
        fallbackUsed: true,
      };
    } catch (err) {
      if (err instanceof RequestCancelledError) throw err;
      const fallbackErrSummary = err instanceof Error ? err.message : String(err);
      console.error(
        `[Planora AI] Fallback provider (${this.fallback.name}) also failed:`,
        fallbackErrSummary,
      );
      throw new AppError(
        503,
        'AI_PROVIDERS_UNAVAILABLE',
        'AI itinerary providers are temporarily unavailable. Please retry in a moment.',
        true,
      );
    }
  }

  private async _parseAndRepair(
    provider: AiTextProvider,
    originalPrompt: string,
    rawText: string,
    signal?: AbortSignal,
  ): Promise<LlmItineraryOutput> {
    try {
      return _parseLlmJson(rawText);
    } catch (firstErr) {
      const errDetail =
        firstErr instanceof Error ? firstErr.message : 'Invalid JSON structure';
      const repairPrompt = `${originalPrompt}\n\nYour previous JSON failed schema validation: ${errDetail}\nReturn corrected valid JSON matching the exact schema.`;
      const repairedRaw = await provider.generateJson(
        ITINERARY_SYSTEM_PROMPT,
        repairPrompt,
        signal,
      );
      return _parseLlmJson(repairedRaw);
    }
  }

  private async _buildVerifiedRouteCard(params: {
    state: TravelPlanningState;
    llmOutput: LlmItineraryOutput;
    nearbyPlaces?: PlaceSearchResult[];
    snapshot: ExchangeRateSnapshot;
    weatherNotice: string | null;
    dateFlexibilityNote: string | null;
    totalBudgetUsd: number;
    totalBudgetInBase: number;
  }): Promise<AiRouteCard> {
    const { state, llmOutput, snapshot } = params;
    const nearbyPlaces = params.nearbyPlaces ?? [];
    const dest = state.destination!;
    const cityParts = dest.split(',').map((s) => s.trim());
    const city = cityParts[0] || dest;
    const country = cityParts[1] || '';
    const days = state.tripDuration!;
    const groupSize = state.groupSize!;
    const budgetType = state.budgetType ?? 'PER_PERSON';
    const destLat = state.destinationLat;
    const destLng = state.destinationLng;
    const hasDestCoords =
      typeof destLat === 'number' &&
      typeof destLng === 'number' &&
      (destLat !== 0 || destLng !== 0);

    const isValidStopCoord = (lat: number, lng: number): boolean => {
      if (!Number.isFinite(lat) || !Number.isFinite(lng)) return false;
      if (lat === 0 && lng === 0) return false;
      if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return false;
      if (hasDestCoords) {
        return haversineDistanceMeters(lat, lng, destLat!, destLng!) <= 120_000;
      }
      return true;
    };

    // Clamp dayIndex into 1..days and ground coordinates via Geoapify (preferring
    // verified Geoapify pins over raw LLM coordinates to prevent wrong-location navigation).
    const groundedStops: AiRouteStop[] = await Promise.all(
      llmOutput.routeCard.stops.map(async (rawStop) => {
        const clampedDay = Math.min(Math.max(rawStop.dayIndex, 1), days);
        let lat = isValidStopCoord(rawStop.lat, rawStop.lng) ? rawStop.lat : 0;
        let lng = isValidStopCoord(rawStop.lat, rawStop.lng) ? rawStop.lng : 0;
        let address = rawStop.address;

        // 1. Check already-fetched Geoapify nearbyPlaces first (zero extra API quota)
        const normalizedTitle = rawStop.title.trim().toLowerCase();
        const cachedNearby = nearbyPlaces.find(
          (p) =>
            p.title.trim().toLowerCase() === normalizedTitle &&
            isValidStopCoord(p.lat, p.lng),
        );
        if (cachedNearby) {
          lat = cachedNearby.lat;
          lng = cachedNearby.lng;
          address = cachedNearby.address || address;
        } else {
          // 2. Always attempt proximity-biased Geoapify verification so navigation uses exact coordinates
          try {
            const query = country
              ? `${rawStop.title}, ${city}, ${country}`
              : `${rawStop.title}, ${city}`;
            const lookup = await this.geoapify.searchPlaces({
              query,
              lat: hasDestCoords ? destLat! : undefined,
              lng: hasDestCoords ? destLng! : undefined,
              limit: 3,
            });
            const verified = lookup.data.find((item) =>
              isValidStopCoord(item.lat, item.lng),
            );
            if (verified) {
              lat = verified.lat;
              lng = verified.lng;
              address = verified.address || address;
            }
          } catch {
            // Retain validated LLM coordinates (or 0,0 if out-of-region) when Geoapify is unavailable
          }
        }

        // Convert USD per-person stop estimate -> destination currency minor units using the single snapshot
        const stopDestMinor = this.fxService.convertUsdToDestinationMinor(
          rawStop.estimatedCostUsd,
          snapshot,
        );

        return {
          dayIndex: clampedDay,
          title: rawStop.title,
          category: rawStop.category,
          startTime: rawStop.startTime,
          endTime: rawStop.endTime,
          note: rawStop.note,
          address,
          lat,
          lng,
          estimatedCostUsd: rawStop.estimatedCostUsd,
          estimatedCostMinor: stopDestMinor,
          requiresAdvanceBooking: Boolean(rawStop.requiresAdvanceBooking),
        };
      }),
    );

    // Attach real walking transit legs per day
    const byDay = new Map<number, number[]>();
    groundedStops.forEach((s, idx) => {
      const list = byDay.get(s.dayIndex) ?? [];
      list.push(idx);
      byDay.set(s.dayIndex, list);
    });

    for (const indices of byDay.values()) {
      if (indices.length < 2) continue;
      const valid = indices
        .map((i) => groundedStops[i]!)
        .filter((s) => s.lat !== 0 || s.lng !== 0);
      if (valid.length !== indices.length) continue;

      const route = await this.geoapify.getRouteDirections(
        valid.map((s) => ({ lat: s.lat, lng: s.lng, title: s.title })),
        'walk',
      );
      route.data.legs.forEach((leg, legIdx) => {
        const idx = indices[legIdx];
        if (idx !== undefined && groundedStops[idx]) {
          groundedStops[idx] = {
            ...groundedStops[idx]!,
            transitToNext: {
              mode: leg.mode,
              distanceM: leg.distanceM,
              durationMin: leg.durationMin,
            },
          };
        }
      });
    }

    // Deterministic USD -> Destination & User Currency budget summary using the exact same snapshot
    const perPersonEstimatedUsd = groundedStops.reduce(
      (sum, stop) => sum + Math.max(0, stop.estimatedCostUsd),
      0,
    );
    const totalEstimatedUsd =
      budgetType === 'TOTAL_GROUP'
        ? perPersonEstimatedUsd * groupSize
        : perPersonEstimatedUsd;

    const estimatedTotalDestMinor = this.fxService.convertUsdToDestinationMinor(
      totalEstimatedUsd,
      snapshot,
    );
    const estimatedTotalUserMinor = this.fxService.convertUsdToBaseMinor(
      totalEstimatedUsd,
      snapshot,
    );
    const userBudgetMinor = Math.round(state.budgetAmount! * 100);
    const remainingUserMinor = userBudgetMinor - estimatedTotalUserMinor;

    const budgetSummary: BudgetSummary = {
      userBudgetAmount: state.budgetAmount!,
      userBudgetCurrency: snapshot.baseCurrency,
      budgetType,
      groupSize,
      budgetInUSD: params.totalBudgetUsd,
      destinationCurrency: snapshot.destinationCurrency,
      estimatedTotalUsd: Math.round(totalEstimatedUsd * 100) / 100,
      estimatedTotalDestinationMinor: estimatedTotalDestMinor,
      estimatedTotalUserCurrencyMinor: estimatedTotalUserMinor,
      remainingUserCurrencyMinor: remainingUserMinor,
      exchangeRateProvider: snapshot.provider,
      exchangeRateFetchedAt: snapshot.fetchedAt,
      usdToDestinationRate: snapshot.usdToDestinationRate,
      baseToUsdRate: snapshot.baseToUsdRate,
      isEstimate: true,
    };

    const isFlexible = state.travelDateMode === 'FLEXIBLE_DURATION';

    return {
      title: llmOutput.routeCard.title,
      city,
      country,
      countryCode: state.countryCode ?? '',
      travelDateMode: state.travelDateMode!,
      startDate: isFlexible ? null : state.startDate,
      endDate: isFlexible ? null : state.endDate,
      tripDuration: days,
      preferredTravelPeriod: state.preferredTravelPeriod,
      days,
      currency: snapshot.destinationCurrency,
      totalEstimatedBudgetMinor: estimatedTotalDestMinor,
      budgetSummary,
      weatherNotice: params.weatherNotice,
      dateFlexibilityNote: params.dateFlexibilityNote,
      highlights: llmOutput.routeCard.highlights,
      stops: groundedStops,
    };
  }

  private _composeItineraryPrompt(input: {
    state: TravelPlanningState;
    perPersonBudgetUsd: number;
    totalBudgetUsd: number;
    nearbyPlaces: PlaceSearchResult[];
    weatherNotice: string | null;
    travelTaste?: AiChatRequest['travelTaste'];
    extraNotes?: string;
  }): string {
    const s = input.state;
    const lines = [
      `Destination: ${s.destination} (${s.countryCode ?? 'N/A'})`,
      `Travel Date Mode: ${s.travelDateMode}`,
      s.travelDateMode === 'SPECIFIC_DATES'
        ? `Dates: ${s.startDate} to ${s.endDate} (${s.tripDuration} days inclusive)`
        : `Trip Duration: ${s.tripDuration} days (Flexible — NO specific calendar dates${s.preferredTravelPeriod ? `; preferred period: ${s.preferredTravelPeriod}` : ''})`,
      `Group Size: ${s.groupSize} traveller(s)`,
      `Normalized Budget (USD): US$${input.perPersonBudgetUsd.toFixed(2)} per person (Total group: US$${input.totalBudgetUsd.toFixed(2)})`,
      `Travel Interests (fixed categories): ${s.travelInterests.join(', ')}`,
      s.additionalPreferences.length > 0
        ? `Additional Preferences: ${s.additionalPreferences.join(', ')}`
        : null,
      input.weatherNotice ? `Weather Context: ${input.weatherNotice}` : null,
      input.travelTaste
        ? `User Travel Taste Profile: ${JSON.stringify(input.travelTaste)}`
        : null,
      input.nearbyPlaces.length > 0
        ? `Verified Real Places Nearby:\n${input.nearbyPlaces
            .map((p) => `- ${p.title} (${p.category}) [${p.lat.toFixed(4)}, ${p.lng.toFixed(4)}] ${p.address}`)
            .join('\n')}`
        : null,
      input.extraNotes ? `Latest User Message: ${input.extraNotes}` : null,
    ].filter(Boolean);

    return lines.join('\n');
  }

  private _buildCacheKey(state: TravelPlanningState): string {
    return [
      state.destination?.toLowerCase() ?? '',
      state.travelDateMode ?? '',
      state.startDate ?? 'flex',
      state.endDate ?? 'flex',
      state.tripDuration ?? 0,
      state.groupSize ?? 1,
      state.budgetAmount ?? 0,
      state.budgetCurrency ?? '',
      state.budgetType ?? '',
      [...state.travelInterests].sort().join(','),
      [...state.additionalPreferences].sort().join(','),
    ].join('|');
  }

  clearCache(): void {
    this.cache.clear();
  }
}

function _parseLlmJson(raw: string): LlmItineraryOutput {
  const cleaned = raw
    .trim()
    .replace(/^```json\s*/i, '')
    .replace(/^```\s*/i, '')
    .replace(/```\s*$/i, '')
    .trim();

  const json = JSON.parse(cleaned) as unknown;
  const validated = llmItineraryOutputSchema.safeParse(json);
  if (!validated.success) {
    throw new Error(
      validated.error.issues
        .map((i) => `${i.path.join('.')}: ${i.message}`)
        .join('; '),
    );
  }
  return validated.data;
}
