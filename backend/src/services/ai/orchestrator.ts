import { AppError } from '../../middleware/errorHandler.js';
import { HOUR_MS, TtlLruCache } from '../../utils/ttlCache.js';
import {
  CurrencyExchangeService,
  KNOWN_CITIES,
  detectCurrencyFromCountry,
  type ExchangeRateSnapshot,
} from '../currency/fxService.js';
import {
  haversineDistanceMeters,
  type FetchLike,
  type GeoapifyService,
  type PlaceSearchResult,
} from '../geo/geoapify.js';
import { planItineraryTransport } from '../geo/transport-planner.js';
import type { OpenMeteoService } from '../geo/openMeteo.js';
import {
  calculateItineraryBudget,
  computeStopDurationMin,
} from '../pricing/budget-calculator.js';
import type { PriceResearchService } from '../pricing/price-research.js';
import {
  createUnavailablePricing,
  type PlacePriceResearchItem,
} from '../pricing/pricing-schema.js';
import type {
  DeepSeekSearchResult,
  DeepSeekSearchService,
} from '../search/deepseek-search.js';
import { GeminiProvider, RequestCancelledError } from './gemini.js';
import { GroqProvider } from './groq.js';
import {
  classifyAiIntent,
  type AiIntentType,
  type IntentClassificationResult,
} from './intentRouter.js';
import {
  computeMissingFields,
  diffDaysInclusive,
  evaluateTravelPlanningTurn,
  type DestinationRecommendationIntent,
} from './planningEngine.js';
import {
  TRAVEL_PREFERENCES_SETUP_PROMPT_MESSAGE,
  UserPreferencesService,
  hasAnyTravelTaste,
  type ResolvedUserPreferences,
  type TravelPreferencesStatus,
} from './preferencesService.js';
import {
  createEmptyPlanningState,
  llmAttractionListSchema,
  llmDestinationRecommendationsSchema,
  llmDirectReplySchema,
  llmFollowUpOutputSchema,
  llmItineraryOutputSchema,
  verifiedDateConfigSchema,
  type AiCallTelemetry,
  type AiChatRequest,
  type AiChatResponse,
  type AiGeneratePlanRequest,
  type AiPerformanceTelemetry,
  type AiProgressEvent,
  type AiRouteCard,
  type AiRouteStop,
  type AiSourceLink,
  type AiTextProvider,
  type AttractionItem,
  type BudgetSummary,
  type DestinationRecommendation,
  type LlmAttractionListOutput,
  type LlmDestinationRecommendationsOutput,
  type LlmDirectReplyOutput,
  type LlmFollowUpOutput,
  type LlmItineraryOutput,
  type PlacePricingCard,
  type TravelPlanningState,
  type TravelTasteInput,
} from './schemas.js';

export interface OrchestratedAiResult {
  data: AiChatResponse;
  meta: {
    provider: string;
    model?: string;
    cached: boolean;
    fallbackUsed: boolean;
    telemetry?: AiPerformanceTelemetry;
  };
}

export interface AiOrchestratorOptions {
  primary?: AiTextProvider;
  fallback?: AiTextProvider;
  geoapify: GeoapifyService;
  fxService?: CurrencyExchangeService;
  openMeteo?: OpenMeteoService;
  priceResearchService?: PriceResearchService;
  searchService?: DeepSeekSearchService;
  preferencesService?: UserPreferencesService;
  imageFetch?: FetchLike;
}

const DESTINATION_RECOMMENDATION_SYSTEM_PROMPT = `You are Planora, a precise English-only travel destination advisor.
Recommend 3 to 5 real, distinct travel cities tailored to the traveller's preferences, known budget, travel dates/season, and group size.
Return ONLY valid JSON (no markdown fences, no commentary) matching:
{
  "reply": "Friendly, concise 1-2 sentence English summary explaining how these cities match the user's preferences.",
  "destinations": [
    {
      "city": "Kyoto",
      "country": "Japan",
      "interestTags": ["Culture", "Food"],
      "highlights": ["Historic temple quarters", "Seasonal kaiseki and street snacks", "Walkable old alleys"],
      "whyRecommended": "Personalized 1-2 sentence reason directly connecting this city to the user's stated preferences, companions, dietary/pacing needs, or budget.",
      "popularAttractions": ["Fushimi Inari Taisha", "Gion Historic District", "Nishiki Market"],
      "bestTimeToVisit": "March-May (spring) or October-November (autumn)",
      "estimatedBudgetRange": "Approx. US$95-150 / person / day (est.)"
    }
  ]
}
Strict Rules:
1. English only. Zero emojis.
2. Return between 3 and 5 REAL cities. NEVER repeat any city listed in "Excluded Destinations".
3. "interestTags" MUST ONLY use values from: "Culture", "Food", "Adventure", "Nightlife", "Relaxation".
4. "popularAttractions" MUST be real, well-known attractions located in that exact city.
5. "estimatedBudgetRange" should give a realistic estimated range (clearly labeled "est.") only when reliable; otherwise set it to null. Never fabricate unrealistically cheap prices.
6. If a target country or region is requested, recommend cities strictly within that country or region.`;

/**
 * Shared system prompt used identically by BOTH Gemini 2.5 Flash and Groq Llama 3.3 70B
 * so provider failover produces the exact same JSON schema, date-mode rules, and USD cost basis.
 */
const ITINERARY_SYSTEM_PROMPT = `You are Planora, a precise, budget-aware English-only travel planning specialist.
All required travel inputs have already been validated by the backend. Your job is to return ONLY valid JSON (no markdown fences, no commentary) matching:
{
  "reply": "Clear, helpful 2-4 sentence English summary referencing the user's destination, budget awareness, interests, and pacing preferences.",
  "suggestions": ["Up to 3 short, specific, actionable follow-up actions (e.g., 'Adjust daily pacing', 'Add more local dining options', 'Modify budget or interests')"],
  "routeCard": {
    "title": "Destination city name only (or country name if whole country; never add themes, days, Trip, Journey, or Exploration)",
    "highlights": ["Up to 4 short tags"],
    "pacingNote": null,
    "stops": [
      {
        "dayIndex": 1,
        "title": "Real Place Name",
        "category": "Culture|Food|Adventure|Nightlife|Relaxation|Landmark|Transport|Stay",
        "startTime": "09:30",
        "endTime": "11:00",
        "durationMin": 90,
        "note": "Practical 1-2 sentence description highlighting why this matches the user's interests/budget.",
        "address": "Street or neighborhood address",
        "lat": 35.7148,
        "lng": 139.7967,
        "estimatedCostUsd": 15,
        "estimatedCostMinUsd": 12,
        "estimatedCostMaxUsd": 18,
        "estimatedTransportCostUsd": 0,
        "costScope": "PER_PERSON",
        "openingHoursNote": "Open daily 09:00-17:00; confirm holiday hours before visiting",
        "requiresAdvanceBooking": false
      }
    ]
  }
}
Strict Rules:
1. English only. Zero emojis.
2. Cover EVERY day from dayIndex 1 through the requested tripDuration.
3. BUDGET-AWARE CURATION: Synthesize destination, duration, number of travellers (adults & children), total budget, interests, preferences, iconic attractions, authentic local cuisine, admission fees, and intra-city transport needs. Select representative, well-loved attractions and authentic local dining that fit the budget WITHOUT sacrificing the user's core interests and WITHOUT ignoring the budget. Prefer free/reasonably priced iconic sights and authentic local eateries over generic expensive tourist traps when budget is modest.
4. GEOGRAPHIC CLUSTERING & DAILY PACING: Group nearby attractions within the same neighborhood/district on each day to minimize transit time and unnecessary walking. Respect opening hours, typical closed days, realistic meal windows, and travel intervals. Plan 4 to 5 realistic stops per day (3 to 4 stops with rest buffers if the user avoids "Overcrowded Schedules" or "Heavy Walking"—explain clearly in "pacingNote"). NEVER overload a day.
5. ZERO DUPLICATES & ZERO FABRICATION: NEVER repeat the same attraction or restaurant on any day. NEVER invent fake places, fake official websites, or unrealistically cheap $0-$1 prices just to appear under budget. Only set estimatedCostUsd to 0 for genuinely free-entry landmarks/parks/temples.
6. STRICT PREFERENCE & AVOIDANCE ALIGNMENT:
   - AVOIDANCES mean things the user strictly DOES NOT WANT (never treat an avoidance as a desired activity!):
     * Avoid "Early 6 AM Starts" -> schedule EVERY day's first stop at 09:00 or later (never 06:00–08:45).
     * Avoid "Overcrowded Schedules" -> keep 3–4 spacious stops per day with relaxed 90–120 min windows and breathing room.
     * Avoid "Long Queue Traps" -> choose off-peak timings, mark "requiresAdvanceBooking": true where reservations help, or pick authentic lower-queue alternatives.
     * Avoid "Heavy Walking (>15k steps)" -> cluster stops tightly within compact districts and avoid long uphill/sprawling walking chains.
     * Avoid "Overpriced Tourist Traps" -> focus on authentic, fair-value local spots.
   - DIETARY & ACCESSIBILITY:
     * "Halal-Friendly" -> prioritize certified Halal / Muslim-friendly eateries (never equate pork-free with halal-certified; note verification in "note").
     * "Vegetarian / Vegan" -> include authentic plant-based / vegetarian dining options.
     * "No Pork / No Lard" -> avoid pork/lard-based dishes and broths.
     * "Nut / Shellfish Allergy" -> include an explicit caveat in food stop notes to confirm allergens with staff.
     * "Wheelchair Accessible" / "Stroller Friendly" -> choose step-free, accessible venues and note elevator/ramp considerations.
7. HONEST COST ESTIMATES:
   - "estimatedCostUsd" (and optional "estimatedCostMinUsd"/"estimatedCostMaxUsd" for ranges) MUST be realistic USD estimates.
   - Set "costScope" to "SHARED_GROUP" ONLY for shared room/hotel/private vehicle costs; use "PER_PERSON" for admission tickets and meals.
   - Always set "estimatedTransportCostUsd" to 0 (Planora computes intra-city routes, modes, and verified transport costs deterministically using Geoapify Routing).
8. DATE & UNCERTAINTY RULES:
   - If travelDateMode is FLEXIBLE_DURATION: NEVER invent specific calendar dates or weather forecasts. Use Day 1, Day 2, etc. Mark advance-reservation spots with "requiresAdvanceBooking": true and note opening-hour/seasonal uncertainty in "openingHoursNote".
   - If travelDateMode is SPECIFIC_DATES: respect weekday opening hours and seasonal availability for the provided date range.`;

const FOLLOW_UP_SYSTEM_PROMPT = `You are Planora, a context-aware English-only travel planning assistant.
The user ALREADY has a generated itinerary and is asking a follow-up question, clicking a suggested action, or requesting a specific modification (such as arranging transport, adjusting daily pacing, swapping stops, or adding dining/tips).
Return ONLY valid JSON (no markdown fences, no commentary) matching:
{
  "mode": "ANSWER" | "PROPOSE_ITINERARY_UPDATE",
  "reply": "Direct, specific, practical English response tailored to the current itinerary and user request (2-6 sentences).",
  "suggestions": ["Up to 3 relevant next-step suggestions"],
  "routeCard": null
}
Strict Rules:
1. English only. Zero emojis.
2. NEVER ask the user to re-enter destination, dates, group size, budget, or interests that are already known.
3. Use "mode": "ANSWER" (with "routeCard": null) when answering logistical questions (transport options, packing, etiquette, dining tips, booking advice, budget breakdown).
4. Use "mode": "PROPOSE_ITINERARY_UPDATE" (with a complete updated "routeCard" containing "title", "highlights", "pacingNote", and updated "stops" with at least 5 realistic stops/day where feasible) ONLY when the user explicitly requests modifying the itinerary schedule, pacing, stops, or activities. The user will review and confirm before saving.
5. Respect all existing Travel Preferences (companions, interests, surprises, avoidances, specialNeeds) and budget constraints.`;

const ATTRACTION_LIST_SYSTEM_PROMPT = `You are Planora, a knowledgeable English-only travel discovery assistant.
The user asked directly for must-visit places, top attractions, food spots, or things to do (NOT a full trip itinerary).
Answer directly right away WITHOUT asking for travel dates, group size, budget, or which city they want to visit first.
Return ONLY valid JSON (no markdown fences, no commentary) matching:
{
  "reply": "Clear, helpful 1-2 sentence English overview answering the user's question directly.",
  "attractions": [
    {
      "name": "Petronas Twin Towers",
      "location": "Kuala Lumpur",
      "description": "Iconic 88-story twin skyscrapers with a skybridge and panoramic city views.",
      "category": "Landmark",
      "sourceUrl": "https://exact-url-from-web-search-results-or-null",
      "sourceName": "Tourism Malaysia"
    }
  ],
  "suggestions": ["Up to 3 short optional next steps (e.g., 'Plan a 3-day trip to Penang', 'Best local food nearby')"]
}
Strict Rules:
1. English only. Zero emojis.
2. Return 5 to 8 real, well-known places covering representative cities/regions when a whole country is asked (e.g., for Malaysia include diverse states/cities such as Kuala Lumpur, Penang, Melaka, Langkawi, Sabah/Sarawak).
3. Keep each description concise (1-2 sentences). Do NOT force ticket prices, weather forecasts, or day-by-day route schedules unless asked.
4. "sourceUrl" MUST be copied verbatim from the provided "Verified Web Search Results" list when a result supports that place; otherwise set "sourceUrl" to null. NEVER invent, guess, or alter a URL.
5. Prioritize the user's explicit request in this message over any background profile preference.`;

const DIRECT_REPLY_SYSTEM_PROMPT = `You are Planora, a helpful, intelligent English-only travel assistant.
Answer the user's question directly, concisely, and accurately without forcing them into an itinerary planning wizard.
Return ONLY valid JSON (no markdown fences, no commentary) matching:
{
  "reply": "Clear, well-structured, practical English answer (2-8 sentences, bullet points allowed inside the string with \\n).",
  "suggestions": ["Up to 3 relevant optional follow-ups"],
  "sources": [
    {
      "title": "Official source title",
      "url": "https://exact-url-from-web-search-results"
    }
  ]
}
Strict Rules:
1. English only. Zero emojis.
2. Answer directly first. Do NOT ask for trip dates, travellers, or budget unless the user explicitly asked to plan an itinerary.
3. If "Verified Web Search Results" are provided, ground time-sensitive facts (opening hours, visa rules, transport, events) in those sources and only list URLs copied verbatim from them in "sources".
4. If no web search results are provided or search was unavailable, return "sources": [] and NEVER fabricate URLs, exact ticket prices, or unverified opening hours—clearly distinguish general travel advice from live verified facts.
5. Respect priority: explicit request in this message > confirmed trip context > saved profile preferences.`;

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
  private readonly priceResearchService?: PriceResearchService;
  private readonly searchService?: DeepSeekSearchService;
  private readonly preferencesService: UserPreferencesService;
  private readonly imageFetch: FetchLike;
  private readonly cache = new TtlLruCache<AiRouteCard>(12 * HOUR_MS, 250);
  private readonly photoCache = new TtlLruCache<string | null>(24 * HOUR_MS, 300);
  private readonly webSearchCache = new TtlLruCache<DeepSeekSearchResult[]>(
    6 * HOUR_MS,
    200,
  );

  constructor(options: AiOrchestratorOptions) {
    this.primary = options.primary ?? new GeminiProvider();
    this.fallback = options.fallback ?? new GroqProvider();
    this.geoapify = options.geoapify;
    this.fxService = options.fxService ?? new CurrencyExchangeService();
    this.openMeteo = options.openMeteo;
    this.priceResearchService = options.priceResearchService;
    this.searchService = options.searchService;
    this.preferencesService =
      options.preferencesService ?? new UserPreferencesService();
    this.imageFetch = options.imageFetch ?? ((input, init) => fetch(input, init));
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

    // -------------------------------------------------------------------------
    // Step 1: Authoritative User Travel Preferences Resolution (Firestore-first)
    // -------------------------------------------------------------------------
    const resolvedPrefs = await this.preferencesService.resolveForUser({
      userId: opts.userId,
      clientTravelTaste: sanitizedReq.travelTaste,
    });
    checkCancelled();

    const authoritativeTaste: TravelTasteInput | undefined =
      resolvedPrefs.status === 'COMPLETED' ||
      resolvedPrefs.status === 'PARTIALLY_COMPLETED'
        ? resolvedPrefs.travelTaste
        : undefined;

    const existingState: TravelPlanningState = sanitizedReq.planningState
      ? {
          ...sanitizedReq.planningState,
          conversationId:
            sanitizedReq.planningState.conversationId ||
            sanitizedReq.conversationId ||
            '',
          userId: sanitizedReq.planningState.userId || opts.userId || '',
        }
      : createEmptyPlanningState(
          sanitizedReq.conversationId ?? '',
          opts.userId ?? '',
        );

    // -------------------------------------------------------------------------
    // Step 2: Unified Backend Intent Classification (shared by Gemini & Groq)
    // -------------------------------------------------------------------------
    const intentResult = classifyAiIntent({
      prompt: sanitizedReq.prompt,
      history: sanitizedReq.history,
      planningState: existingState,
      structuredSelection: sanitizedReq.structuredSelection,
      currentRouteCard: sanitizedReq.currentRouteCard,
    });

    // -------------------------------------------------------------------------
    // Step 3: Route by Classified Intent
    // -------------------------------------------------------------------------
    switch (intentResult.intent) {
      case 'PERSONALIZED_RECOMMENDATION': {
        const destAction = sanitizedReq.structuredSelection?.destinationAction;

        // Preserve existing inline Refine Preferences selector behavior
        if (destAction === 'REFINE_PREFERENCES') {
          break;
        }

        const isShowMore =
          destAction === 'SHOW_MORE' &&
          (existingState.recommendedDestinations?.length ?? 0) > 0;
        const hasTripScopedPrefs = hasAnyTravelTaste(
          existingState.tripPreferences,
        );

        // Strict Travel Preferences Validation before personalized recommendations!
        if (
          !isShowMore &&
          !hasTripScopedPrefs &&
          !intentResult.ignoreMissingPreferences
        ) {
          if (resolvedPrefs.status === 'UNAVAILABLE') {
            return {
              data: {
                reply:
                  'We could not load your saved travel preferences right now. You can open Travel Preferences to review them, or continue with general destination recommendations.',
                suggestions: [],
                planningState: existingState,
                uiAction: 'TRAVEL_PREFERENCES_SETUP',
                currencyOptions: [],
                prefillHint: null,
                destinationRecommendations: [],
                routeCard: null,
                intent: 'PERSONALIZED_RECOMMENDATION',
                responseType: 'TRAVEL_PREFERENCES_SETUP',
                preferencesStatus: 'UNAVAILABLE',
                attractions: [],
                pricingCards: [],
                sources: [],
                pendingRequestPrompt:
                  sanitizedReq.structuredSelection?.originalRequestPrompt ??
                  sanitizedReq.prompt,
              },
              meta: {
                provider: 'preferences-validator',
                cached: false,
                fallbackUsed: false,
              },
            };
          }

          if (resolvedPrefs.status === 'NOT_SET') {
            return {
              data: {
                reply: TRAVEL_PREFERENCES_SETUP_PROMPT_MESSAGE,
                suggestions: [],
                planningState: existingState,
                uiAction: 'TRAVEL_PREFERENCES_SETUP',
                currencyOptions: [],
                prefillHint: null,
                destinationRecommendations: [],
                routeCard: null,
                intent: 'PERSONALIZED_RECOMMENDATION',
                responseType: 'TRAVEL_PREFERENCES_SETUP',
                preferencesStatus: 'NOT_SET',
                attractions: [],
                pricingCards: [],
                sources: [],
                pendingRequestPrompt:
                  sanitizedReq.structuredSelection?.originalRequestPrompt ??
                  sanitizedReq.prompt,
              },
              meta: {
                provider: 'preferences-validator',
                cached: false,
                fallbackUsed: false,
              },
            };
          }
        }

        return this._generateDestinationRecommendations(existingState, {
          intent: {
            mode: isShowMore ? 'SHOW_MORE' : 'RECOMMEND',
            regionHint:
              sanitizedReq.structuredSelection?.regionPreference ??
              intentResult.locationScope ??
              undefined,
          },
          userPrompt: sanitizedReq.prompt,
          travelTaste: authoritativeTaste,
          personalized:
            resolvedPrefs.status === 'COMPLETED' ||
            resolvedPrefs.status === 'PARTIALLY_COMPLETED' ||
            hasTripScopedPrefs,
          preferencesStatus: resolvedPrefs.status,
          classifiedIntent: 'PERSONALIZED_RECOMMENDATION',
          explicitStyleOverride: intentResult.explicitStyleOverride,
          budgetHint: intentResult.budgetHint,
          emit,
          signal: opts.signal,
        });
      }

      case 'DESTINATION_RECOMMENDATION': {
        return this._generateDestinationRecommendations(existingState, {
          intent: {
            mode:
              sanitizedReq.structuredSelection?.destinationAction === 'SHOW_MORE'
                ? 'SHOW_MORE'
                : 'RECOMMEND',
            regionHint:
              sanitizedReq.structuredSelection?.regionPreference ??
              intentResult.locationScope ??
              undefined,
          },
          userPrompt:
            sanitizedReq.structuredSelection?.originalRequestPrompt ??
            sanitizedReq.prompt,
          travelTaste: undefined,
          personalized: false,
          preferencesStatus: resolvedPrefs.status,
          classifiedIntent: 'DESTINATION_RECOMMENDATION',
          explicitStyleOverride: intentResult.explicitStyleOverride,
          budgetHint: intentResult.budgetHint,
          emit,
          signal: opts.signal,
        });
      }

      case 'ATTRACTION_RECOMMENDATION': {
        return this._handleAttractionRecommendation(existingState, {
          userPrompt: sanitizedReq.prompt,
          history: sanitizedReq.history,
          intentResult,
          resolvedPrefs,
          emit,
          signal: opts.signal,
        });
      }

      case 'PLACE_PRICE_INQUIRY': {
        return this._handlePlacePriceInquiry(existingState, {
          userPrompt: sanitizedReq.prompt,
          intentResult,
          resolvedPrefs,
          emit,
          signal: opts.signal,
        });
      }

      case 'CLARIFICATION_REQUIRED': {
        return {
          data: {
            reply:
              'I can help with destination ideas, must-visit attractions, local food recommendations, live ticket prices, or building a full itinerary. What would you like to explore?',
            suggestions: [
              'Malaysia must visit places',
              'Best food in Penang',
              'Plan a 3-day trip to Penang',
            ],
            planningState: existingState,
            uiAction: 'NONE',
            currencyOptions: [],
            prefillHint: null,
            destinationRecommendations: [],
            routeCard: null,
            intent: 'CLARIFICATION_REQUIRED',
            responseType: 'CLARIFICATION',
            preferencesStatus: resolvedPrefs.status,
            attractions: [],
            pricingCards: [],
            sources: [],
            pendingRequestPrompt: null,
          },
          meta: {
            provider: 'intent-router',
            cached: false,
            fallbackUsed: false,
          },
        };
      }

      case 'TRAVEL_LINK_PARSING': {
        return {
          data: {
            reply:
              'To extract places and add stops directly from a travel blog link, tap the Parse Link button in the top-right bar and paste the URL there so I can verify each location on the map.',
            suggestions: [],
            planningState: existingState,
            uiAction: 'NONE',
            currencyOptions: [],
            prefillHint: null,
            destinationRecommendations: [],
            routeCard: null,
            intent: 'TRAVEL_LINK_PARSING',
            responseType: 'TEXT_REPLY',
            preferencesStatus: resolvedPrefs.status,
            attractions: [],
            pricingCards: [],
            sources: [],
            pendingRequestPrompt: null,
          },
          meta: {
            provider: 'intent-router',
            cached: false,
            fallbackUsed: false,
          },
        };
      }

      case 'GENERAL_TRAVEL_INQUIRY':
      case 'GENERAL_CONVERSATION': {
        return this._handleDirectReply(existingState, {
          userPrompt: sanitizedReq.prompt,
          history: sanitizedReq.history,
          intentResult,
          resolvedPrefs,
          emit,
          signal: opts.signal,
        });
      }

      case 'ITINERARY_GENERATION':
      case 'ITINERARY_MODIFICATION':
      case 'IMAGE_UNDERSTANDING':
      default:
        break;
    }

    // -------------------------------------------------------------------------
    // Step 4: Itinerary Planning / Modification Engine (strictly gated)
    // -------------------------------------------------------------------------
    const effectiveReq: AiChatRequest = {
      ...sanitizedReq,
      travelTaste: authoritativeTaste,
    };

    emit('VALIDATING_INPUT', 'Checking your travel preferences...');
    const evaluation = await evaluateTravelPlanningTurn({
      request: effectiveReq,
      userId: opts.userId ?? '',
      geoapify: this.geoapify,
      now: opts.now,
    });
    checkCancelled();

    // Destination Recommendation Flow triggered via planning engine (e.g. REFINE_PREFERENCES submit)
    if (evaluation.recommendationIntent) {
      return this._generateDestinationRecommendations(evaluation.state, {
        intent: evaluation.recommendationIntent,
        userPrompt: effectiveReq.prompt,
        travelTaste: authoritativeTaste,
        personalized:
          resolvedPrefs.status === 'COMPLETED' ||
          resolvedPrefs.status === 'PARTIALLY_COMPLETED' ||
          hasAnyTravelTaste(evaluation.state.tripPreferences),
        preferencesStatus: resolvedPrefs.status,
        classifiedIntent: 'PERSONALIZED_RECOMMENDATION',
        explicitStyleOverride: intentResult.explicitStyleOverride,
        budgetHint: intentResult.budgetHint,
        emit,
        signal: opts.signal,
      });
    }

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
          prefillHint: evaluation.prefillHint ?? null,
          destinationRecommendations: [],
          routeCard: null,
          intent: intentResult.intent,
          responseType: 'CLARIFICATION',
          preferencesStatus: resolvedPrefs.status,
          attractions: [],
          pricingCards: [],
          sources: [],
          pendingRequestPrompt: null,
        },
        meta: {
          provider: 'planning-engine',
          cached: false,
          fallbackUsed: false,
        },
      };
    }

    // Post-Itinerary Follow-Up Flow (never return stale cache; answer or propose confirmed update!)
    if (evaluation.followUpIntent) {
      const followUpRes = await this._handleItineraryFollowUp(evaluation.state, {
        userPrompt: effectiveReq.prompt,
        history: effectiveReq.history,
        currentRouteCard: effectiveReq.currentRouteCard ?? null,
        travelTaste: authoritativeTaste,
        emit,
        signal: opts.signal,
        now: opts.now,
      });
      followUpRes.data.intent = 'ITINERARY_MODIFICATION';
      followUpRes.data.responseType = followUpRes.data.routeCard
        ? 'ITINERARY'
        : 'TEXT_REPLY';
      followUpRes.data.preferencesStatus = resolvedPrefs.status;
      return followUpRes;
    }

    // All required fields are validated -> execute Steps 9-19!
    const itineraryRes = await this._generateGroundedItinerary(
      evaluation.state,
      {
        userPrompt: effectiveReq.prompt,
        travelTaste: authoritativeTaste,
        inferredCurrencyNotice: evaluation.inferredCurrencyNotice,
        emit,
        signal: opts.signal,
        now: opts.now,
      },
    );
    itineraryRes.data.intent = 'ITINERARY_GENERATION';
    itineraryRes.data.responseType = 'ITINERARY';
    itineraryRes.data.preferencesStatus = resolvedPrefs.status;
    return itineraryRes;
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
      bypassCache?: boolean;
      emit: (status: AiProgressEvent['status'], message: string) => void;
      signal?: AbortSignal;
      now?: Date;
    },
  ): Promise<OrchestratedAiResult> {
    const requestStartedAt = Date.now();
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
          prefillHint: null,
          destinationRecommendations: [],
          routeCard: null,
        },
        meta: {
          provider: 'planning-engine',
          cached: false,
          fallbackUsed: false,
        },
      };
    }

    // -------------------------------------------------------------------------
    // Step 11 & 12: Parallel Place Grounding & Date-Accurate Weather Check
    // -------------------------------------------------------------------------
    ctx.emit('SEARCHING_PLACES', 'Searching for places and activities...');
    checkCancelled();

    let weatherNotice: string | null = null;
    let dateFlexibilityNote: string | null = null;

    const geoSearchPromise: Promise<PlaceSearchResult[]> = this.geoapify
      .searchPlaces({
        query: `${destination} landmarks attractions`,
        lat: state.destinationLat ?? undefined,
        lng: state.destinationLng ?? undefined,
        limit: 10,
      })
      .then((res) => res.data)
      .catch(() => []);

    const weatherPromise: Promise<void> = (async () => {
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
    })();

    const [nearbyPlaces] = await Promise.all([geoSearchPromise, weatherPromise]);
    checkCancelled();

    // Check 12h cache for identical complete planning parameters (bypass when explicitly refining)
    const cacheKey = this._buildCacheKey(state, ctx.travelTaste);
    const cachedCard = ctx.bypassCache ? undefined : this.cache.get(cacheKey);
    if (cachedCard) {
      // Refresh any newly cached prices instantly (cache-only, 0ms DeepSeek network)
      let hydratedCachedCard = cachedCard;
      let priceCacheHits = 0;
      if (this.priceResearchService) {
        const effectiveTaste = _mergeTripAndProfileTaste(
          state.tripPreferences,
          ctx.travelTaste,
          state.tripPreferencesConfirmed,
        );
        const hasChildren = Boolean(
          effectiveTaste?.companions.some((c) => /family|kid|child/i.test(c)) ||
            state.additionalPreferences.some((p) => /family|kid|child/i.test(p)),
        );
        const items: PlacePriceResearchItem[] = cachedCard.stops.map((s) => ({
          placeName: s.title,
          city: cachedCard.city,
          country: cachedCard.country,
          category: s.category,
          travelDate: _dayDateForStop(state, s.dayIndex),
          ticketType: 'adult',
          hasChildren,
        }));
        const cachedPrices = await this.priceResearchService.lookupCachedPlaces(
          items,
          ctx.signal,
        );
        priceCacheHits = cachedPrices.cacheHits;
        const updatedStops = cachedCard.stops.map((s, idx) => {
          if (s.pricing != null) return s;
          const k = this.priceResearchService!.buildItemKey(items[idx]!);
          const found = cachedPrices.byKey.get(k);
          return found ? { ...s, pricing: found } : s;
        });
        const anyMissing = updatedStops.some((s) => s.pricing == null);
        const nextPricingStatus: 'PENDING' | 'COMPLETE' =
          anyMissing && this.priceResearchService.isSearchEnabled
            ? 'PENDING'
            : 'COMPLETE';
        const refreshedBudget = await calculateItineraryBudget({
          stops: updatedStops,
          transportSegments: cachedCard.budgetSummary?.transportSegments,
          userBudgetAmount: state.budgetAmount!,
          budgetType,
          groupSize,
          adultsCount: state.adultsCount,
          childrenCount: state.childrenCount,
          budgetIncludesAccommodation: state.budgetIncludesAccommodation,
          budgetIncludesFlights: state.budgetIncludesFlights,
          pricingStatus: nextPricingStatus,
          snapshot,
          fxService: this.fxService,
          optimizationApplied: cachedCard.budgetSummary?.optimizationApplied,
          optimizationNote: cachedCard.budgetSummary?.optimizationNote ?? null,
        });
        hydratedCachedCard = {
          ...cachedCard,
          totalEstimatedBudgetMinor: refreshedBudget.estimatedTotalDestinationMinor,
          budgetSummary: refreshedBudget,
          pricingStatus: nextPricingStatus,
          stops: updatedStops,
        };
      }
      const totalResponseTimeMs = Date.now() - requestStartedAt;
      const telemetry: AiPerformanceTelemetry = {
        aiProvider: 'cache',
        model: 'itinerary-cache',
        timeToFirstTokenMs: 0,
        aiGenerationTimeMs: 0,
        searchTimeMs: 0,
        fetchTimeMs: 0,
        cacheHits: 1 + priceCacheHits,
        totalResponseTimeMs,
      };
      console.log('[PlanoraPerformance]', {
        stage: 'itinerary_generation',
        ...telemetry,
        stopCount: hydratedCachedCard.stops.length,
        pricingStatus: hydratedCachedCard.pricingStatus,
      });

      state.generationStatus = 'COMPLETED';
      ctx.emit('COMPLETED', 'Your itinerary is ready!');
      return {
        data: {
          reply: `${ctx.inferredCurrencyNotice ? `${ctx.inferredCurrencyNotice} ` : ''}Your personalized ${days}-day itinerary for ${destination} is ready.`,
          suggestions: ['Adjust daily pacing', 'Modify budget or interests'],
          planningState: state,
          uiAction: 'NONE',
          currencyOptions: [],
          prefillHint: null,
          destinationRecommendations: [],
          routeCard: hydratedCachedCard,
        },
        meta: {
          provider: 'cache',
          model: 'itinerary-cache',
          cached: true,
          fallbackUsed: false,
          telemetry,
        },
      };
    }

    // -------------------------------------------------------------------------
    // Step 13-15: Generate Structured Itinerary (Gemini Primary -> Groq Fallback)
    // -------------------------------------------------------------------------
    ctx.emit('GENERATING_ITINERARY', 'Generating your personalized itinerary...');
    checkCancelled();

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
    const llmOutput = generated.output;
    const providerName = generated.provider;
    const fallbackUsed = generated.fallbackUsed;
    const llmTelemetry = generated.telemetry;

    checkCancelled();

    // -------------------------------------------------------------------------
    // Step 16-19: Ground Coordinates, Instant Cache-Only Pricing & Parallel Routing
    // (Live DeepSeek Search/Fetch pricing is decoupled and streams asynchronously!)
    // -------------------------------------------------------------------------
    ctx.emit('VALIDATING_ITINERARY', 'Finalizing your route and schedule...');
    let { routeCard: verifiedCard, priceCacheHits } =
      await this._buildVerifiedRouteCard({
        state,
        llmOutput,
        nearbyPlaces,
        snapshot,
        weatherNotice,
        dateFlexibilityNote,
        totalBudgetUsd,
        totalBudgetInBase,
        travelTaste: ctx.travelTaste,
        emit: ctx.emit,
        signal: ctx.signal,
      });
    checkCancelled();

    // Automatic over-budget optimization pass: if initial itinerary exceeds the user's
    // budget, attempt one fast budget-conscious optimization preserving interests & pacing.
    const initialBudget = verifiedCard.budgetSummary;
    const userBudgetMinor = Math.round(state.budgetAmount! * 100);
    const shouldOptimizeBudget =
      initialBudget !== undefined &&
      userBudgetMinor > 0 &&
      (initialBudget.budgetStatus === 'OVER_BUDGET' ||
        (initialBudget.budgetStatus === 'MAY_EXCEED_BUDGET' &&
          initialBudget.estimatedMaxUserCurrencyMinor >
            Math.round(userBudgetMinor * 1.15)));

    let finalReplyText = llmOutput.reply;
    if (shouldOptimizeBudget) {
      ctx.emit(
        'GENERATING_ITINERARY',
        'Optimizing activities and dining to better fit your budget...',
      );
      try {
        const optPrompt = [
          llmPrompt,
          '',
          `BUDGET OPTIMIZATION REQUIRED:`,
          `The first draft's estimated expenditure (${initialBudget.userBudgetCurrency} ${(initialBudget.estimatedMinUserCurrencyMinor / 100).toFixed(0)}–${(initialBudget.estimatedMaxUserCurrencyMinor / 100).toFixed(0)}) exceeds the user's stated budget of ${initialBudget.userBudgetCurrency} ${state.budgetAmount!.toLocaleString('en-US')} (${budgetType}).`,
          `Please revise the itinerary to better fit the budget while preserving the user's interests (${state.travelInterests.join(', ')}) and walking/pacing preferences:`,
          `- Swap expensive restaurants for authentic, budget-friendly local eateries.`,
          `- Replace pricey attractions with iconic free or lower-cost cultural/scenic alternatives.`,
          `- Cluster stops tightly by neighborhood to reduce transit costs.`,
          `- NEVER fabricate fake $0 prices or hide real costs. If the budget is too small to realistically cover ${days} days even with low-cost picks, state that honestly in "reply" and "pacingNote".`,
        ].join('\n');

        const optGenerated = await this._runProvidersWithFallback(
          optPrompt,
          ctx.signal,
        );
        checkCancelled();

        const optBuilt = await this._buildVerifiedRouteCard({
          state,
          llmOutput: optGenerated.output,
          nearbyPlaces,
          snapshot,
          weatherNotice,
          dateFlexibilityNote,
          totalBudgetUsd,
          totalBudgetInBase,
          travelTaste: ctx.travelTaste,
          emit: ctx.emit,
          signal: ctx.signal,
          optimizationApplied: true,
          optimizationNote: null,
        });
        checkCancelled();

        const optBudget = optBuilt.routeCard.budgetSummary;
        const improved =
          optBudget !== undefined &&
          optBudget.estimatedMaxUserCurrencyMinor <
            initialBudget.estimatedMaxUserCurrencyMinor;

        if (improved && optBudget) {
          const stillOver = optBudget.budgetStatus === 'OVER_BUDGET';
          const optNote = stillOver
            ? `Planora optimized dining, free iconic sights, and neighborhood clustering to reduce costs, but ${initialBudget.userBudgetCurrency} ${state.budgetAmount!.toLocaleString('en-US')} remains below the realistic minimum for ${days} days without omitting meals or transit.`
            : 'Planora automatically adjusted dining, free/lower-cost sights, and geographic clustering to fit your budget while keeping your core interests.';
          verifiedCard = {
            ...optBuilt.routeCard,
            budgetSummary: {
              ...optBudget,
              optimizationApplied: true,
              optimizationNote: optNote,
            },
          };
          priceCacheHits += optBuilt.priceCacheHits;
          finalReplyText = optGenerated.output.reply;
        } else {
          verifiedCard = {
            ...verifiedCard,
            budgetSummary: {
              ...initialBudget,
              optimizationApplied: true,
              optimizationNote: `Even with budget-friendly options, realistic costs for ${days} ${days === 1 ? 'day' : 'days'} in ${destination} exceed ${initialBudget.userBudgetCurrency} ${state.budgetAmount!.toLocaleString('en-US')}. Consider increasing your budget, trimming paid stops, or shortening trip duration.`,
            },
          };
        }
      } catch (optErr) {
        if (optErr instanceof RequestCancelledError) throw optErr;
        verifiedCard = {
          ...verifiedCard,
          budgetSummary: {
            ...initialBudget,
            optimizationApplied: false,
            optimizationNote: `Estimated costs exceed your ${initialBudget.userBudgetCurrency} ${state.budgetAmount!.toLocaleString('en-US')} budget. Consider swapping paid attractions for free landmarks or adjusting your budget.`,
          },
        };
      }
    }

    this.cache.set(cacheKey, verifiedCard);

    const totalResponseTimeMs = Date.now() - requestStartedAt;
    const telemetry: AiPerformanceTelemetry = {
      aiProvider: llmTelemetry.provider,
      model: llmTelemetry.model,
      timeToFirstTokenMs: llmTelemetry.timeToFirstTokenMs,
      aiGenerationTimeMs: llmTelemetry.generationTimeMs,
      searchTimeMs: 0, // Decoupled — live DeepSeek Search/Fetch executes asynchronously
      fetchTimeMs: 0,
      cacheHits: priceCacheHits,
      totalResponseTimeMs,
    };
    console.log('[PlanoraPerformance]', {
      stage: 'itinerary_generation',
      ...telemetry,
      fallbackUsed,
      stopCount: verifiedCard.stops.length,
      pricingStatus: verifiedCard.pricingStatus,
    });

    state.generationStatus = 'COMPLETED';
    ctx.emit('COMPLETED', 'Your itinerary is ready!');

    const prefix = ctx.inferredCurrencyNotice ? `${ctx.inferredCurrencyNotice} ` : '';
    return {
      data: {
        reply: `${prefix}${finalReplyText}`,
        suggestions: llmOutput.suggestions,
        planningState: state,
        uiAction: 'NONE',
        currencyOptions: [],
        prefillHint: null,
        destinationRecommendations: [],
        routeCard: verifiedCard,
      },
      meta: {
        provider: providerName,
        model: llmTelemetry.model,
        cached: false,
        fallbackUsed,
        telemetry,
      },
    };
  }

  private async _handleItineraryFollowUp(
    state: TravelPlanningState,
    ctx: {
      userPrompt: string;
      history: AiChatRequest['history'];
      currentRouteCard: AiChatRequest['currentRouteCard'];
      travelTaste?: TravelTasteInput;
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

    ctx.emit('GENERATING_ITINERARY', 'Reviewing your current itinerary and request...');
    checkCancelled();

    const effectiveTaste = _mergeTripAndProfileTaste(
      state.tripPreferences,
      ctx.travelTaste,
      state.tripPreferencesConfirmed,
    );

    const itinerarySummary = ctx.currentRouteCard
      ? [
          `Current Itinerary Title: ${ctx.currentRouteCard.title} (${ctx.currentRouteCard.days} days, ${ctx.currentRouteCard.city}${ctx.currentRouteCard.country ? `, ${ctx.currentRouteCard.country}` : ''})`,
          'Current Stops:',
          ...ctx.currentRouteCard.stops.map(
            (s) =>
              `- Day ${s.dayIndex} ${s.startTime}-${s.endTime}: ${s.title} (${s.category}) — ${s.note}`,
          ),
        ].join('\n')
      : 'Current Itinerary: Previously generated in this conversation.';

    const recentHistory = ctx.history
      .slice(-6)
      .map((h) => `${h.role.toUpperCase()}: ${h.text}`)
      .join('\n');

    const promptBody = [
      `Destination: ${state.destination ?? 'N/A'} (${state.countryCode ?? 'N/A'})`,
      state.travelDateMode === 'SPECIFIC_DATES'
        ? `Dates: ${state.startDate} to ${state.endDate} (${state.tripDuration} days)`
        : `Trip Duration: ${state.tripDuration} days (Flexible)`,
      `Group Size: ${state.groupSize ?? 1} traveller(s)`,
      `Budget: ${state.budgetCurrency ?? ''} ${state.budgetAmount ?? ''} (${state.budgetType ?? 'PER_PERSON'})`,
      ..._formatStructuredPreferencesForPrompt(
        state.travelInterests,
        effectiveTaste,
        state.additionalPreferences,
      ),
      itinerarySummary,
      recentHistory ? `Recent Conversation:\n${recentHistory}` : null,
      `User Follow-Up Request: ${ctx.userPrompt}`,
    ]
      .filter(Boolean)
      .join('\n\n');

    const generated = await this._runFollowUpProviders(promptBody, ctx.signal);
    checkCancelled();

    const out = generated.output;
    let verifiedCard: AiRouteCard | null = null;

    if (out.mode === 'PROPOSE_ITINERARY_UPDATE' && out.routeCard) {
      ctx.emit('VALIDATING_ITINERARY', 'Verifying updated itinerary stops and budget...');
      const userCurrency =
        state.budgetCurrency ?? state.destinationCurrency ?? 'USD';
      const destCurrency = state.destinationCurrency ?? userCurrency;
      const snapshot = await this.fxService.createSnapshot({
        baseCurrency: userCurrency,
        destinationCurrency: destCurrency,
      });
      const groupSize = state.groupSize ?? 1;
      const budgetType = state.budgetType ?? 'PER_PERSON';
      const totalBudgetInBase =
        budgetType === 'PER_PERSON'
          ? (state.budgetAmount ?? 0) * groupSize
          : (state.budgetAmount ?? 0);
      const totalBudgetUsd = this.fxService.convertToUsd(
        totalBudgetInBase,
        snapshot,
      );

      const built = await this._buildVerifiedRouteCard({
        state,
        llmOutput: {
          reply: out.reply,
          suggestions: out.suggestions,
          routeCard: out.routeCard,
        },
        nearbyPlaces: [],
        snapshot,
        weatherNotice: null,
        dateFlexibilityNote:
          state.travelDateMode === 'FLEXIBLE_DURATION'
            ? 'Flexible itinerary: opening hours, seasonal availability, and weather depend on your final travel dates.'
            : null,
        totalBudgetUsd,
        totalBudgetInBase,
        travelTaste: ctx.travelTaste,
        emit: ctx.emit,
        signal: ctx.signal,
      });
      verifiedCard = built.routeCard;
    }

    state.generationStatus = 'COMPLETED';
    ctx.emit('COMPLETED', 'Done!');

    return {
      data: {
        reply: out.reply,
        suggestions: out.suggestions,
        planningState: state,
        uiAction: 'NONE',
        currencyOptions: [],
        prefillHint: null,
        destinationRecommendations: [],
        routeCard: verifiedCard,
      },
      meta: {
        provider: generated.provider,
        cached: false,
        fallbackUsed: generated.fallbackUsed,
      },
    };
  }

  private async _runFollowUpProviders(
    userPrompt: string,
    signal?: AbortSignal,
  ): Promise<{
    output: LlmFollowUpOutput;
    provider: string;
    fallbackUsed: boolean;
  }> {
    try {
      const raw = await this.primary.generateJson(
        FOLLOW_UP_SYSTEM_PROMPT,
        userPrompt,
        signal,
      );
      const parsed = await this._parseAndRepairFollowUp(
        this.primary,
        userPrompt,
        raw,
        signal,
      );
      return { output: parsed, provider: this.primary.name, fallbackUsed: false };
    } catch (err) {
      if (err instanceof RequestCancelledError) throw err;
      console.error(
        `[Planora AI] Primary follow-up (${this.primary.name}) failed; falling back to ${this.fallback.name}:`,
        err instanceof Error ? err.message : String(err),
      );
    }

    try {
      const compactPrompt = userPrompt.slice(0, 4800);
      const rawFallback = await this.fallback.generateJson(
        FOLLOW_UP_SYSTEM_PROMPT,
        compactPrompt,
        signal,
      );
      const parsedFallback = await this._parseAndRepairFollowUp(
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
      throw new AppError(
        503,
        'AI_PROVIDERS_UNAVAILABLE',
        'AI assistant is temporarily unavailable. Please retry in a moment.',
        true,
      );
    }
  }

  private async _parseAndRepairFollowUp(
    provider: AiTextProvider,
    originalPrompt: string,
    rawText: string,
    signal?: AbortSignal,
  ): Promise<LlmFollowUpOutput> {
    try {
      return _parseFollowUpJson(rawText);
    } catch (firstErr) {
      const errDetail =
        firstErr instanceof Error ? firstErr.message : 'Invalid JSON structure';
      const repairPrompt = `${originalPrompt}\n\nYour previous JSON failed schema validation: ${errDetail}\nReturn corrected valid JSON matching the exact follow-up schema.`;
      const repairedRaw = await provider.generateJson(
        FOLLOW_UP_SYSTEM_PROMPT,
        repairPrompt,
        signal,
      );
      return _parseFollowUpJson(repairedRaw);
    }
  }

  /**
   * Fetches a verified real photograph for a specific itinerary stop via
   * Wikipedia REST Page Summary API, checking that the article matches the stop
   * or city so unrelated photos are never attached.
   */
  private async _fetchRealPlaceImageUrl(
    stopTitle: string,
    city: string,
    country: string,
    parentSignal?: AbortSignal,
  ): Promise<string | null> {
    const cleanTitle = stopTitle.trim();
    if (!cleanTitle) return null;
    const cacheKey = `stop|${cleanTitle.toLowerCase()}|${city.toLowerCase()}`;
    const cached = this.photoCache.get(cacheKey);
    if (cached !== undefined) return cached;

    const candidates = [
      cleanTitle,
      city ? `${cleanTitle}, ${city}` : null,
    ].filter((v): v is string => Boolean(v));

    const titleTokens = cleanTitle
      .toLowerCase()
      .split(/[^a-z0-9]+/)
      .filter((t) => t.length >= 4);
    const cityLower = city.toLowerCase();

    for (const candidate of candidates) {
      if (parentSignal?.aborted) return null;
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 1200);
      try {
        const encoded = encodeURIComponent(candidate.replace(/\s+/g, '_'));
        const res = await this.imageFetch(
          `https://en.wikipedia.org/api/rest_v1/page/summary/${encoded}`,
          {
            headers: {
              Accept: 'application/json',
              'User-Agent': 'PlanoraTravelApp/1.0 (https://planora-456d0.web.app)',
            },
            signal: controller.signal,
          },
        );
        if (res.ok) {
          const body = (await res.json()) as {
            type?: string;
            title?: string;
            extract?: string;
            thumbnail?: { source?: string };
            originalimage?: { source?: string };
          };
          if (body.type === 'disambiguation') continue;
          const haystack = `${body.title ?? ''} ${body.extract ?? ''}`.toLowerCase();
          const matchesPlace =
            (cityLower.length >= 3 && haystack.includes(cityLower)) ||
            titleTokens.some((tok) => haystack.includes(tok));
          const url = body.thumbnail?.source ?? body.originalimage?.source ?? null;
          if (matchesPlace && url && /^https?:\/\//i.test(url)) {
            this.photoCache.set(cacheKey, url);
            return url;
          }
        }
      } catch {
        // Silently degrade to null -> unified placeholder in UI
      } finally {
        clearTimeout(timer);
      }
    }

    this.photoCache.set(cacheKey, null);
    return null;
  }

  private async _generateDestinationRecommendations(
    state: TravelPlanningState,
    ctx: {
      intent: DestinationRecommendationIntent;
      userPrompt: string;
      travelTaste?: TravelTasteInput;
      personalized?: boolean;
      preferencesStatus?: TravelPreferencesStatus;
      classifiedIntent?: AiIntentType;
      explicitStyleOverride?: string | null;
      budgetHint?: string | null;
      emit: (status: AiProgressEvent['status'], message: string) => void;
      signal?: AbortSignal;
    },
  ): Promise<OrchestratedAiResult> {
    const checkCancelled = () => {
      if (ctx.signal?.aborted) {
        throw new RequestCancelledError();
      }
    };

    const isPersonalized = ctx.personalized !== false;
    ctx.emit(
      'SEARCHING_PLACES',
      isPersonalized
        ? 'Finding destinations tailored to your preferences...'
        : 'Finding popular destinations matching your request...',
    );
    checkCancelled();

    const effectiveTaste = isPersonalized
      ? _mergeTripAndProfileTaste(
          state.tripPreferences,
          ctx.travelTaste,
          state.tripPreferencesConfirmed,
        )
      : undefined;
    const excluded =
      ctx.intent.mode === 'SHOW_MORE' ? (state.recommendedDestinations ?? []) : [];

    const userPromptLines = [
      `User Request: ${ctx.userPrompt}`,
      ctx.intent.regionHint
        ? `Requested Country / Region Focus: ${ctx.intent.regionHint}`
        : null,
      ctx.explicitStyleOverride
        ? `Explicit Style Requested in Current Message (HIGHEST PRIORITY — override Profile preferences if they differ): ${ctx.explicitStyleOverride}`
        : null,
      ctx.budgetHint
        ? `Explicit Budget Mentioned in Request: ${ctx.budgetHint} (be realistic and clearly note that transport/flight/hotel costs are rough estimates only)`
        : null,
      state.travelDateMode === 'SPECIFIC_DATES' && state.startDate && state.endDate
        ? `Travel Dates: ${state.startDate} to ${state.endDate} (${state.tripDuration ?? ''} days)`
        : state.tripDuration
          ? `Trip Duration: ${state.tripDuration} days (Flexible${state.preferredTravelPeriod ? `; preferred period: ${state.preferredTravelPeriod}` : ''})`
          : state.preferredTravelPeriod
            ? `Preferred Travel Period: ${state.preferredTravelPeriod}`
            : null,
      state.groupSize ? `Group Size: ${state.groupSize} traveller(s)` : null,
      state.budgetAmount
        ? `Budget: ${state.budgetCurrency ?? ''} ${state.budgetAmount} (${state.budgetType ?? 'unspecified'})`
        : null,
      state.travelInterests.length > 0
        ? `Confirmed Trip Interests: ${state.travelInterests.join(', ')}`
        : null,
      isPersonalized && effectiveTaste && hasAnyTravelTaste(effectiveTaste)
        ? `Saved Travel Preferences (Profile / Trip): ${JSON.stringify(effectiveTaste)}`
        : 'Recommendation Mode: GENERAL (user has not applied saved Profile preferences — suggest a diverse, inspiring mix of 3-5 real destinations and DO NOT claim these were personalized from their saved Travel Preferences profile).',
      excluded.length > 0
        ? `Excluded Destinations (DO NOT repeat any of these): ${excluded.join(', ')}`
        : null,
      ctx.intent.mode === 'SHOW_MORE'
        ? 'The user clicked "Show More Destinations". Provide 3-5 completely fresh cities distinct from Excluded Destinations.'
        : 'Recommend 3-5 real cities that strongly fit the context above.',
    ].filter(Boolean);

    const promptBody = userPromptLines.join('\n');

    const generated = await this._runDestinationRecProviders(
      promptBody,
      ctx.signal,
    );
    checkCancelled();

    ctx.emit('VALIDATING_INPUT', 'Verifying recommended cities and photos...');

    const excludedLower = new Set(excluded.map((e) => e.toLowerCase().trim()));
    const seenKeys = new Set<string>();
    const verified: DestinationRecommendation[] = [];

    for (const raw of generated.output.destinations) {
      checkCancelled();
      const cityTrim = raw.city.trim();
      const countryTrim = raw.country.trim();
      const canonicalKey = `${cityTrim.toLowerCase()}, ${countryTrim.toLowerCase()}`;
      if (
        excludedLower.has(canonicalKey) ||
        excludedLower.has(cityTrim.toLowerCase()) ||
        seenKeys.has(canonicalKey)
      ) {
        continue;
      }

      let resolvedCity = cityTrim;
      let resolvedCountry = countryTrim;
      let countryCode = '';
      let lat = 0;
      let lng = 0;
      let destinationCurrency =
        detectCurrencyFromCountry(countryTrim) ?? 'USD';

      // Check known city table for instant metadata fallback
      const known = KNOWN_CITIES[cityTrim.toLowerCase()];
      if (known) {
        countryCode = known.countryCode;
        destinationCurrency = known.currency;
      }

      // Ground coordinates and verify real city existence via Geoapify
      try {
        const query = countryTrim ? `${cityTrim}, ${countryTrim}` : cityTrim;
        const geoRes = await this.geoapify.searchPlaces({ query, limit: 1 });
        const top = geoRes.data[0];
        if (top) {
          resolvedCity = top.city || cityTrim;
          resolvedCountry = top.country || countryTrim;
          lat = top.lat;
          lng = top.lng;
          const detectedCur = detectCurrencyFromCountry(resolvedCountry);
          if (detectedCur) destinationCurrency = detectedCur;
        } else if (geoRes.provider === 'geoapify' && !known) {
          // Geoapify is live and could not verify this city — skip potential hallucination!
          continue;
        }
      } catch {
        // Proceed with validated metadata if Geoapify is temporarily unreachable
      }

      const imageUrl = await this._fetchRealCityImageUrl(
        resolvedCity,
        resolvedCountry,
        ctx.signal,
      );

      seenKeys.add(canonicalKey);
      verified.push({
        city: resolvedCity,
        country: resolvedCountry,
        countryCode,
        destinationCurrency,
        lat,
        lng,
        imageUrl,
        interestTags: raw.interestTags,
        highlights: raw.highlights,
        whyRecommended: raw.whyRecommended,
        popularAttractions: raw.popularAttractions,
        bestTimeToVisit: raw.bestTimeToVisit,
        estimatedBudgetRange: raw.estimatedBudgetRange ?? null,
      });
    }

    if (verified.length === 0) {
      throw new AppError(
        503,
        'NO_VERIFIED_DESTINATIONS',
        'Could not verify fresh destination recommendations right now. Please refine your preferences or try again.',
        true,
      );
    }

    // Track shown cities on conversation state so "Show More Destinations" never repeats them
    const nextRecommended = [
      ...excluded,
      ...verified.map((v) => `${v.city}, ${v.country}`),
    ].slice(-30);
    state.recommendedDestinations = nextRecommended;
    state.currentQuestion = 'destination';
    state.validationStatus = 'PENDING';
    state.generationStatus = 'WAITING_FOR_USER';

    return {
      data: {
        reply: generated.output.reply,
        suggestions: [],
        planningState: state,
        uiAction: 'DESTINATION_RECOMMENDATIONS',
        currencyOptions: [],
        prefillHint: null,
        destinationRecommendations: verified.slice(0, 5),
        routeCard: null,
        intent:
          ctx.classifiedIntent ??
          (isPersonalized
            ? 'PERSONALIZED_RECOMMENDATION'
            : 'DESTINATION_RECOMMENDATION'),
        responseType: 'DESTINATION_RECOMMENDATIONS',
        preferencesStatus: ctx.preferencesStatus,
        attractions: [],
        pricingCards: [],
        sources: [],
        pendingRequestPrompt: null,
      },
      meta: {
        provider: generated.provider,
        cached: false,
        fallbackUsed: generated.fallbackUsed,
      },
    };
  }

  // ===========================================================================
  // Direct Discovery, Live Pricing Inquiry & Conversational Handlers
  // (Shared Gemini Primary -> Groq Fallback + Official DeepSeek Search API)
  // ===========================================================================

  private async _runWebSearch(
    query: string,
    oriQuestion: string,
    signal?: AbortSignal,
  ): Promise<{ results: DeepSeekSearchResult[]; failed: boolean; fromCache: boolean }> {
    const cleanQuery = query.trim();
    if (!cleanQuery || !this.searchService || !this.searchService.isConfigured) {
      return { results: [], failed: false, fromCache: false };
    }

    const cacheKey = cleanQuery.toLowerCase();
    const cached = this.webSearchCache.get(cacheKey);
    if (cached !== undefined) {
      return { results: cached, failed: false, fromCache: true };
    }

    try {
      const response = await this.searchService.search({
        query: cleanQuery,
        count: 5,
        needContent: true,
        oriQuestion,
        signal,
      });
      const ranked = [...response.results].sort((a, b) => {
        const scoreA = (a.authority ?? 0) * 0.6 + (a.rerank_score ?? 0) * 0.4;
        const scoreB = (b.authority ?? 0) * 0.6 + (b.rerank_score ?? 0) * 0.4;
        return scoreB - scoreA;
      });
      this.webSearchCache.set(cacheKey, ranked);
      return { results: ranked, failed: false, fromCache: false };
    } catch (err) {
      if (err instanceof RequestCancelledError) throw err;
      console.warn(
        '[Planora AI] DeepSeek Web Search failed; continuing with graceful fallback:',
        err instanceof Error ? err.message : String(err),
      );
      return { results: [], failed: true, fromCache: false };
    }
  }

  private async _handleAttractionRecommendation(
    state: TravelPlanningState,
    ctx: {
      userPrompt: string;
      history: AiChatRequest['history'];
      intentResult: IntentClassificationResult;
      resolvedPrefs: ResolvedUserPreferences;
      emit: (status: AiProgressEvent['status'], message: string) => void;
      signal?: AbortSignal;
    },
  ): Promise<OrchestratedAiResult> {
    const checkCancelled = () => {
      if (ctx.signal?.aborted) throw new RequestCancelledError();
    };

    ctx.emit('SEARCHING_PLACES', 'Searching verified attractions and travel highlights...');
    checkCancelled();

    const searchQuery = _buildAttractionSearchQuery(
      ctx.userPrompt,
      ctx.intentResult,
    );
    const searchOutcome = await this._runWebSearch(
      searchQuery,
      ctx.userPrompt,
      ctx.signal,
    );
    checkCancelled();

    const allowedUrls = new Map<string, DeepSeekSearchResult>();
    for (const r of searchOutcome.results) {
      allowedUrls.set(r.url.trim(), r);
    }

    const searchEvidenceText =
      searchOutcome.results.length > 0
        ? searchOutcome.results
            .slice(0, 5)
            .map((r, i) => {
              const excerpt = (r.summary || r.snippet || r.content).slice(0, 420);
              return `[${i + 1}] ${r.title} (${r.site_name || 'Web Source'})\nURL: ${r.url}\nExcerpt: ${excerpt}`;
            })
            .join('\n\n')
        : 'No live web search results available for this query. Provide accurate general recommendations and set "sourceUrl": null for every item.';

    const recentHistory = ctx.history
      .slice(-4)
      .map((h) => `${h.role.toUpperCase()}: ${h.text}`)
      .join('\n');

    const promptBody = [
      `User Question: ${ctx.userPrompt}`,
      ctx.intentResult.locationScope
        ? `Location Scope: ${ctx.intentResult.locationScope}`
        : null,
      `Focus Type: ${ctx.intentResult.attractionFocus}`,
      ctx.intentResult.explicitStyleOverride
        ? `Explicit User Style Request (HIGHEST PRIORITY): ${ctx.intentResult.explicitStyleOverride}`
        : null,
      ctx.resolvedPrefs.status === 'COMPLETED' &&
      !ctx.intentResult.explicitStyleOverride
        ? `Optional User Profile Background (light context only, never override the user question): ${JSON.stringify(ctx.resolvedPrefs.travelTaste)}`
        : null,
      recentHistory ? `Recent Conversation:\n${recentHistory}` : null,
      `Verified Web Search Results:\n${searchEvidenceText}`,
    ]
      .filter(Boolean)
      .join('\n\n');

    ctx.emit('GENERATING_ITINERARY', 'Organizing top places for you...');
    const generated = await this._runJsonProvidersWithFallback<LlmAttractionListOutput>({
      systemPrompt: ATTRACTION_LIST_SYSTEM_PROMPT,
      userPrompt: promptBody,
      parse: _parseAttractionListJson,
      repairHint:
        'Return corrected valid JSON with "reply", 3-8 "attractions" (each with name, location, description, category, sourceUrl or null), and "suggestions".',
      signal: ctx.signal,
    });
    checkCancelled();

    // Deterministic URL verification: only allow exact URLs returned by DeepSeek Search!
    const verifiedAttractions: AttractionItem[] = generated.output.attractions.map(
      (item) => {
        const rawUrl = item.sourceUrl?.trim() || '';
        const matchedSource = rawUrl ? allowedUrls.get(rawUrl) : undefined;
        return {
          name: item.name,
          location: item.location,
          description: item.description,
          category: item.category || 'Attraction',
          sourceUrl: matchedSource ? matchedSource.url : null,
          sourceName:
            matchedSource?.site_name ||
            item.sourceName ||
            (matchedSource ? _hostLabel(matchedSource.url) : null),
          verified: Boolean(matchedSource),
        };
      },
    );

    const sources: AiSourceLink[] = searchOutcome.results
      .slice(0, 5)
      .map((r) => ({
        title: r.title || r.site_name || _hostLabel(r.url),
        url: r.url,
        siteName: r.site_name || _hostLabel(r.url),
      }));

    ctx.emit('COMPLETED', 'Done!');
    return {
      data: {
        reply: generated.output.reply,
        suggestions: generated.output.suggestions,
        planningState: state, // Preserve existing planning state intact on topic switch!
        uiAction: 'NONE',
        currencyOptions: [],
        prefillHint: null,
        destinationRecommendations: [],
        routeCard: null,
        intent: 'ATTRACTION_RECOMMENDATION',
        responseType: 'ATTRACTION_LIST',
        preferencesStatus: ctx.resolvedPrefs.status,
        attractions: verifiedAttractions,
        pricingCards: [],
        sources,
        pendingRequestPrompt: null,
      },
      meta: {
        provider: generated.provider,
        cached: false,
        fallbackUsed: generated.fallbackUsed,
      },
    };
  }

  private async _handlePlacePriceInquiry(
    state: TravelPlanningState,
    ctx: {
      userPrompt: string;
      intentResult: IntentClassificationResult;
      resolvedPrefs: ResolvedUserPreferences;
      emit: (status: AiProgressEvent['status'], message: string) => void;
      signal?: AbortSignal;
    },
  ): Promise<OrchestratedAiResult> {
    const checkCancelled = () => {
      if (ctx.signal?.aborted) throw new RequestCancelledError();
    };

    const rawTarget =
      ctx.intentResult.targetPlaceName?.trim() ||
      ctx.userPrompt.replace(/[?!.]+$/g, '').trim();
    const { city, country } = _splitLocationScope(
      ctx.intentResult.locationScope,
    );

    ctx.emit('SEARCHING_PLACES', `Checking live pricing for ${rawTarget}...`);
    checkCancelled();

    if (!this.priceResearchService) {
      return {
        data: {
          reply: `Live ticket price lookup for ${rawTarget} is temporarily unavailable. Please check the official attraction website for current admission rates.`,
          suggestions: [`Things to do near ${city || rawTarget}`],
          planningState: state,
          uiAction: 'NONE',
          currencyOptions: [],
          prefillHint: null,
          destinationRecommendations: [],
          routeCard: null,
          intent: 'PLACE_PRICE_INQUIRY',
          responseType: 'PLACE_PRICING',
          preferencesStatus: ctx.resolvedPrefs.status,
          attractions: [],
          pricingCards: [
            {
              placeName: rawTarget,
              city,
              country,
              pricing: createUnavailablePricing('TEMPORARILY_UNAVAILABLE'),
            },
          ],
          sources: [],
          pendingRequestPrompt: null,
        },
        meta: {
          provider: 'price-research',
          cached: false,
          fallbackUsed: false,
        },
      };
    }

    const item: PlacePriceResearchItem = {
      placeName: rawTarget,
      city: city || rawTarget,
      country,
      category: 'Attraction',
      travelDate: state.startDate ?? null,
      ticketType: 'adult',
      hasChildren: false,
    };

    try {
      const result = await this.priceResearchService.researchPlaces([item], {
        signal: ctx.signal,
        onProgress: (message) => ctx.emit('SEARCHING_PLACES', message),
      });
      checkCancelled();

      const key = this.priceResearchService.buildItemKey(item);
      const pricing =
        result.byKey.get(key) ?? createUnavailablePricing('UNAVAILABLE');

      const card: PlacePricingCard = {
        placeName: rawTarget,
        city,
        country,
        pricing,
      };

      const sources: AiSourceLink[] =
        pricing.sourceUrl
          ? [
              {
                title: pricing.sourceName || `${rawTarget} Official Pricing`,
                url: pricing.sourceUrl,
                siteName: pricing.sourceName || _hostLabel(pricing.sourceUrl),
              },
            ]
          : [];

      let reply: string;
      if (pricing.type === 'FREE' && pricing.verificationStatus === 'VERIFIED') {
        reply = `${rawTarget} has free admission according to verified sources${pricing.sourceName ? ` (${pricing.sourceName})` : ''}.`;
      } else if (
        pricing.verificationStatus === 'VERIFIED' ||
        pricing.verificationStatus === 'DATE_DEPENDENT_ESTIMATE'
      ) {
        reply = `Here is the latest verified pricing for ${rawTarget}: ${pricing.description}${pricing.sourceName ? ` (Source: ${pricing.sourceName})` : ''}. Rates may vary by date or ticket tier.`;
      } else if (pricing.verificationStatus === 'TEMPORARILY_UNAVAILABLE') {
        reply = `Live pricing for ${rawTarget} is temporarily unavailable right now. Please check the official venue website or try again in a moment.`;
      } else {
        reply = `I could not verify an exact published ticket price for ${rawTarget} right now, so I have not guessed an amount. Please check the official website directly for up-to-date rates.`;
      }

      const suggestions = [
        city ? `Things to do in ${city}` : `Plan a trip to ${rawTarget}`,
      ];

      ctx.emit('COMPLETED', 'Done!');
      return {
        data: {
          reply,
          suggestions,
          planningState: state, // Preserve existing planning state intact!
          uiAction: 'NONE',
          currencyOptions: [],
          prefillHint: null,
          destinationRecommendations: [],
          routeCard: null,
          intent: 'PLACE_PRICE_INQUIRY',
          responseType: 'PLACE_PRICING',
          preferencesStatus: ctx.resolvedPrefs.status,
          attractions: [],
          pricingCards: [card],
          sources,
          pendingRequestPrompt: null,
        },
        meta: {
          provider: 'deepseek-pricing',
          model: result.telemetry.model,
          cached: result.summary.cacheHits > 0,
          fallbackUsed: false,
          telemetry: result.telemetry,
        },
      };
    } catch (err) {
      if (err instanceof RequestCancelledError) throw err;
      console.warn(
        '[Planora AI] Place price inquiry failed gracefully:',
        err instanceof Error ? err.message : String(err),
      );
      return {
        data: {
          reply: `Live pricing lookup for ${rawTarget} failed temporarily. Please retry in a moment or check the official website directly.`,
          suggestions: [],
          planningState: state,
          uiAction: 'NONE',
          currencyOptions: [],
          prefillHint: null,
          destinationRecommendations: [],
          routeCard: null,
          intent: 'PLACE_PRICE_INQUIRY',
          responseType: 'PLACE_PRICING',
          preferencesStatus: ctx.resolvedPrefs.status,
          attractions: [],
          pricingCards: [
            {
              placeName: rawTarget,
              city,
              country,
              pricing: createUnavailablePricing('TEMPORARILY_UNAVAILABLE'),
            },
          ],
          sources: [],
          pendingRequestPrompt: null,
        },
        meta: {
          provider: 'deepseek-pricing',
          cached: false,
          fallbackUsed: false,
        },
      };
    }
  }

  private async _handleDirectReply(
    state: TravelPlanningState,
    ctx: {
      userPrompt: string;
      history: AiChatRequest['history'];
      intentResult: IntentClassificationResult;
      resolvedPrefs: ResolvedUserPreferences;
      emit: (status: AiProgressEvent['status'], message: string) => void;
      signal?: AbortSignal;
    },
  ): Promise<OrchestratedAiResult> {
    const checkCancelled = () => {
      if (ctx.signal?.aborted) throw new RequestCancelledError();
    };

    // Selective Web Search: NEVER call DeepSeek Search for chitchat or simple translations!
    let searchResults: DeepSeekSearchResult[] = [];
    if (
      ctx.intentResult.intent === 'GENERAL_TRAVEL_INQUIRY' &&
      ctx.intentResult.needsWebSearch
    ) {
      ctx.emit('SEARCHING_PLACES', 'Checking up-to-date travel information...');
      const searchOutcome = await this._runWebSearch(
        ctx.userPrompt,
        ctx.userPrompt,
        ctx.signal,
      );
      searchResults = searchOutcome.results;
      checkCancelled();
    }

    const allowedUrls = new Map<string, DeepSeekSearchResult>();
    for (const r of searchResults) {
      allowedUrls.set(r.url.trim(), r);
    }

    const recentHistory = ctx.history
      .slice(-6)
      .map((h) => `${h.role.toUpperCase()}: ${h.text}`)
      .join('\n');

    const promptBody = [
      `Intent: ${ctx.intentResult.intent}`,
      `User Message: ${ctx.userPrompt}`,
      ctx.intentResult.locationScope
        ? `Location Context: ${ctx.intentResult.locationScope}`
        : null,
      ctx.intentResult.explicitStyleOverride
        ? `Explicit User Request Focus (HIGHEST PRIORITY): ${ctx.intentResult.explicitStyleOverride}`
        : null,
      state.destination
        ? `Active Trip Context (background only, do NOT force planning): Destination=${state.destination}${state.tripDuration ? `, Duration=${state.tripDuration} days` : ''}`
        : null,
      ctx.resolvedPrefs.status === 'COMPLETED' &&
      ctx.intentResult.intent === 'GENERAL_TRAVEL_INQUIRY' &&
      !ctx.intentResult.explicitStyleOverride
        ? `Saved Profile Preferences (background context only): ${JSON.stringify(ctx.resolvedPrefs.travelTaste)}`
        : null,
      recentHistory ? `Recent Conversation:\n${recentHistory}` : null,
      searchResults.length > 0
        ? `Verified Web Search Results:\n${searchResults
            .slice(0, 4)
            .map(
              (r, i) =>
                `[${i + 1}] ${r.title} (${r.site_name || _hostLabel(r.url)})\nURL: ${r.url}\nExcerpt: ${(r.summary || r.snippet || r.content).slice(0, 380)}`,
            )
            .join('\n\n')}`
        : 'Verified Web Search Results: None (do not invent URLs or exact unverified ticket prices).',
    ]
      .filter(Boolean)
      .join('\n\n');

    const generated = await this._runJsonProvidersWithFallback<LlmDirectReplyOutput>({
      systemPrompt: DIRECT_REPLY_SYSTEM_PROMPT,
      userPrompt: promptBody,
      parse: _parseDirectReplyJson,
      repairHint:
        'Return corrected valid JSON with "reply", "suggestions", and "sources" (array of {title, url} using ONLY exact URLs from Verified Web Search Results, or []).',
      signal: ctx.signal,
    });
    checkCancelled();

    // Filter out any hallucinated URLs not present in DeepSeek Search results
    const verifiedSources: AiSourceLink[] = [];
    const seenUrls = new Set<string>();
    for (const s of generated.output.sources ?? []) {
      const matched = allowedUrls.get(s.url.trim());
      if (matched && !seenUrls.has(matched.url)) {
        seenUrls.add(matched.url);
        verifiedSources.push({
          title: s.title || matched.title || _hostLabel(matched.url),
          url: matched.url,
          siteName: matched.site_name || _hostLabel(matched.url),
        });
      }
    }

    ctx.emit('COMPLETED', 'Done!');
    return {
      data: {
        reply: generated.output.reply,
        suggestions: generated.output.suggestions,
        planningState: state,
        uiAction: 'NONE',
        currencyOptions: [],
        prefillHint: null,
        destinationRecommendations: [],
        routeCard: null,
        intent: ctx.intentResult.intent,
        responseType: 'TEXT_REPLY',
        preferencesStatus: ctx.resolvedPrefs.status,
        attractions: [],
        pricingCards: [],
        sources: verifiedSources,
        pendingRequestPrompt: null,
      },
      meta: {
        provider: generated.provider,
        cached: false,
        fallbackUsed: generated.fallbackUsed,
      },
    };
  }

  /**
   * Unified Gemini Primary -> Groq Fallback runner with 1x Zod self-repair,
   * preserving exact system prompt, context, preferences, and schema across failover.
   */
  private async _runJsonProvidersWithFallback<T>(params: {
    systemPrompt: string;
    userPrompt: string;
    parse: (raw: string) => T;
    repairHint: string;
    signal?: AbortSignal;
  }): Promise<{ output: T; provider: string; fallbackUsed: boolean }> {
    const parseOrRepair = async (
      provider: AiTextProvider,
      prompt: string,
      rawText: string,
    ): Promise<T> => {
      try {
        return params.parse(rawText);
      } catch (firstErr) {
        const errDetail =
          firstErr instanceof Error ? firstErr.message : 'Invalid JSON structure';
        const repairPrompt = `${prompt}\n\nYour previous JSON failed schema validation: ${errDetail}\n${params.repairHint}`;
        const repairedRaw = await provider.generateJson(
          params.systemPrompt,
          repairPrompt,
          params.signal,
        );
        return params.parse(repairedRaw);
      }
    };

    try {
      const raw = await this.primary.generateJson(
        params.systemPrompt,
        params.userPrompt,
        params.signal,
      );
      const parsed = await parseOrRepair(this.primary, params.userPrompt, raw);
      return { output: parsed, provider: this.primary.name, fallbackUsed: false };
    } catch (err) {
      if (err instanceof RequestCancelledError) throw err;
      console.error(
        `[Planora AI] Primary provider (${this.primary.name}) failed; falling back to ${this.fallback.name}:`,
        err instanceof Error ? err.message : String(err),
      );
    }

    try {
      const compactPrompt = params.userPrompt.slice(0, 5200);
      const rawFallback = await this.fallback.generateJson(
        params.systemPrompt,
        compactPrompt,
        params.signal,
      );
      const parsedFallback = await parseOrRepair(
        this.fallback,
        compactPrompt,
        rawFallback,
      );
      return {
        output: parsedFallback,
        provider: this.fallback.name,
        fallbackUsed: true,
      };
    } catch (err) {
      if (err instanceof RequestCancelledError) throw err;
      throw new AppError(
        503,
        'AI_PROVIDERS_UNAVAILABLE',
        'AI assistant is temporarily unavailable. Please retry in a moment.',
        true,
      );
    }
  }

  private async _runDestinationRecProviders(
    userPrompt: string,
    signal?: AbortSignal,
  ): Promise<{
    output: LlmDestinationRecommendationsOutput;
    provider: string;
    fallbackUsed: boolean;
  }> {
    try {
      const raw = await this.primary.generateJson(
        DESTINATION_RECOMMENDATION_SYSTEM_PROMPT,
        userPrompt,
        signal,
      );
      const parsed = await this._parseAndRepairDestinationRecs(
        this.primary,
        userPrompt,
        raw,
        signal,
      );
      return { output: parsed, provider: this.primary.name, fallbackUsed: false };
    } catch (err) {
      if (err instanceof RequestCancelledError) throw err;
      console.error(
        `[Planora AI] Primary destination recommender (${this.primary.name}) failed; falling back to ${this.fallback.name}:`,
        err instanceof Error ? err.message : String(err),
      );
    }

    try {
      const compactPrompt = userPrompt.slice(0, 4000);
      const rawFallback = await this.fallback.generateJson(
        DESTINATION_RECOMMENDATION_SYSTEM_PROMPT,
        compactPrompt,
        signal,
      );
      const parsedFallback = await this._parseAndRepairDestinationRecs(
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
      console.error(
        `[Planora AI] Fallback destination recommender (${this.fallback.name}) failed:`,
        err instanceof Error ? err.message : String(err),
      );
      throw new AppError(
        503,
        'AI_PROVIDERS_UNAVAILABLE',
        'AI destination recommendations are temporarily unavailable. Please retry in a moment.',
        true,
      );
    }
  }

  private async _parseAndRepairDestinationRecs(
    provider: AiTextProvider,
    originalPrompt: string,
    rawText: string,
    signal?: AbortSignal,
  ): Promise<LlmDestinationRecommendationsOutput> {
    try {
      return _parseDestinationRecsJson(rawText);
    } catch (firstErr) {
      const errDetail =
        firstErr instanceof Error ? firstErr.message : 'Invalid JSON structure';
      const repairPrompt = `${originalPrompt}\n\nYour previous JSON failed schema validation: ${errDetail}\nReturn corrected valid JSON with 3 to 5 real destinations matching the exact schema.`;
      const repairedRaw = await provider.generateJson(
        DESTINATION_RECOMMENDATION_SYSTEM_PROMPT,
        repairPrompt,
        signal,
      );
      return _parseDestinationRecsJson(repairedRaw);
    }
  }

  /**
   * Fetches an authentic, free-license city photograph from the official
   * Wikipedia REST Page Summary API (24h cached, 2.5s timeout, zero mock URLs).
   */
  private async _fetchRealCityImageUrl(
    city: string,
    country: string,
    parentSignal?: AbortSignal,
  ): Promise<string | null> {
    const cacheKey = `${city.toLowerCase()}|${country.toLowerCase()}`;
    const cached = this.photoCache.get(cacheKey);
    if (cached !== undefined) return cached;

    const candidates = country
      ? [`${city}, ${country}`, city]
      : [city];

    for (const title of candidates) {
      if (parentSignal?.aborted) return null;
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 2500);
      try {
        const encoded = encodeURIComponent(title.replace(/\s+/g, '_'));
        const res = await this.imageFetch(
          `https://en.wikipedia.org/api/rest_v1/page/summary/${encoded}`,
          {
            headers: {
              Accept: 'application/json',
              'User-Agent': 'PlanoraTravelApp/1.0 (https://planora-456d0.web.app)',
            },
            signal: controller.signal,
          },
        );
        if (res.ok) {
          const body = (await res.json()) as {
            thumbnail?: { source?: string };
            originalimage?: { source?: string };
          };
          const url = body.thumbnail?.source ?? body.originalimage?.source ?? null;
          if (url && /^https?:\/\//i.test(url)) {
            this.photoCache.set(cacheKey, url);
            return url;
          }
        }
      } catch {
        // Silently degrade to null if Wikipedia is unreachable or timed out
      } finally {
        clearTimeout(timer);
      }
    }

    this.photoCache.set(cacheKey, null);
    return null;
  }

  private async _runProvidersWithFallback(
    userPrompt: string,
    signal?: AbortSignal,
  ): Promise<{
    output: LlmItineraryOutput;
    provider: string;
    fallbackUsed: boolean;
    telemetry: AiCallTelemetry;
  }> {
    let primaryErrSummary = '';
    const invokeProvider = async (
      provider: AiTextProvider,
      prompt: string,
    ): Promise<{ raw: string; telemetry: AiCallTelemetry }> => {
      const startedAt = Date.now();
      if (provider.generateJsonWithTelemetry) {
        const res = await provider.generateJsonWithTelemetry(
          ITINERARY_SYSTEM_PROMPT,
          prompt,
          signal,
        );
        return { raw: res.text, telemetry: res.telemetry };
      }
      const raw = await provider.generateJson(
        ITINERARY_SYSTEM_PROMPT,
        prompt,
        signal,
      );
      const genMs = Math.max(0, Date.now() - startedAt);
      return {
        raw,
        telemetry: {
          provider: provider.name.startsWith('groq') ? 'groq' : 'gemini',
          model: provider.name.replace(/^groq:/, ''),
          timeToFirstTokenMs: genMs,
          generationTimeMs: genMs,
        },
      };
    };

    // 1. Primary: Gemini (+ 1x Zod self-repair)
    try {
      const { raw, telemetry } = await invokeProvider(this.primary, userPrompt);
      const parsed = await this._parseAndRepair(
        this.primary,
        userPrompt,
        raw,
        signal,
      );
      return {
        output: parsed,
        provider: telemetry.model || this.primary.name,
        fallbackUsed: false,
        telemetry,
      };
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
      const { raw: rawFallback, telemetry: fallbackTelemetry } =
        await invokeProvider(this.fallback, compactPrompt);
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
        telemetry: fallbackTelemetry,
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
    travelTaste?: TravelTasteInput;
    emit?: (status: AiProgressEvent['status'], message: string) => void;
    signal?: AbortSignal;
    optimizationApplied?: boolean;
    optimizationNote?: string | null;
  }): Promise<{ routeCard: AiRouteCard; priceCacheHits: number }> {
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

    // Deduplicate stops across all days (never repeat the same attraction/restaurant)
    const seenStopTitles = new Set<string>();
    const uniqueRawStops = llmOutput.routeCard.stops.filter((rawStop) => {
      const norm = rawStop.title.trim().toLowerCase().replace(/\s+/g, ' ');
      if (!norm || seenStopTitles.has(norm)) return false;
      seenStopTitles.add(norm);
      return true;
    });

    // Clamp dayIndex into 1..days and ground coordinates via Geoapify (preferring
    // verified Geoapify pins over raw LLM coordinates to prevent wrong-location navigation).
    const groundedStops: AiRouteStop[] = await Promise.all(
      uniqueRawStops.map(async (rawStop) => {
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

        // Fetch verified real place photograph (cached 24h; null -> unified placeholder)
        const imageUrl = await this._fetchRealPlaceImageUrl(
          rawStop.title,
          city,
          country,
        );

        const durationMin = computeStopDurationMin(
          rawStop.startTime,
          rawStop.endTime,
          rawStop.durationMin ?? null,
        );

        return {
          dayIndex: clampedDay,
          title: rawStop.title,
          category: rawStop.category,
          startTime: rawStop.startTime,
          endTime: rawStop.endTime,
          durationMin,
          note: rawStop.note,
          address,
          lat,
          lng,
          estimatedCostUsd: rawStop.estimatedCostUsd,
          estimatedCostMinUsd: rawStop.estimatedCostMinUsd ?? null,
          estimatedCostMaxUsd: rawStop.estimatedCostMaxUsd ?? null,
          estimatedTransportCostUsd: rawStop.estimatedTransportCostUsd ?? 0,
          costScope: rawStop.costScope ?? 'PER_PERSON',
          openingHoursNote: rawStop.openingHoursNote ?? null,
          estimatedCostMinor: stopDestMinor,
          requiresAdvanceBooking: Boolean(rawStop.requiresAdvanceBooking),
          imageUrl,
          pricing: null,
        };
      }),
    );

    const effectiveTaste = _mergeTripAndProfileTaste(
      state.tripPreferences,
      params.travelTaste,
      state.tripPreferencesConfirmed,
    );

    // Instant cache-only pricing hydration + route-based multi-mode transport planning IN PARALLEL
    // (Uncached stops stay `pricing: null` with `pricingStatus: 'PENDING'` so live
    // DeepSeek Search/Fetch never blocks returning the itinerary!)
    let priceCacheHits = 0;
    const cacheHydratePromise = (async () => {
      if (!this.priceResearchService) return;
      const hasChildren = Boolean(
        effectiveTaste?.companions.some((c) => /family|kid|child/i.test(c)) ||
          state.additionalPreferences.some((p) => /family|kid|child/i.test(p)),
      );
      const researchItems: PlacePriceResearchItem[] = groundedStops.map((s) => ({
        placeName: s.title,
        city,
        country,
        category: s.category,
        travelDate: _dayDateForStop(state, s.dayIndex),
        ticketType: 'adult',
        hasChildren,
      }));
      try {
        const cached = await this.priceResearchService.lookupCachedPlaces(
          researchItems,
          params.signal,
        );
        priceCacheHits = cached.cacheHits;
        for (let i = 0; i < groundedStops.length; i++) {
          const key = this.priceResearchService.buildItemKey(researchItems[i]!);
          const found = cached.byKey.get(key) ?? null;
          if (found) {
            groundedStops[i] = {
              ...groundedStops[i]!,
              pricing: found,
            };
          }
        }
      } catch (pricingErr) {
        if (pricingErr instanceof RequestCancelledError) throw pricingErr;
      }
    })();

    const dailyBudgetPerPersonUsd =
      params.totalBudgetUsd > 0
        ? params.totalBudgetUsd / Math.max(1, groupSize) / Math.max(1, days)
        : null;

    const transportPlanPromise = planItineraryTransport({
      stops: groundedStops,
      geoapify: this.geoapify,
      effectiveTaste,
      additionalPreferences: state.additionalPreferences,
      weatherNotice: params.weatherNotice,
      groupSize,
      dailyBudgetPerPersonUsd,
    });

    const [, transportPlan] = await Promise.all([
      cacheHydratePromise,
      transportPlanPromise,
    ]);

    // Merge hydrated pricing from groundedStops onto transportPlan.stops
    const finalStops: AiRouteStop[] = transportPlan.stops.map((s, idx) => ({
      ...s,
      pricing: groundedStops[idx]?.pricing ?? s.pricing ?? null,
    }));

    const anyUnpriced = finalStops.some((s) => s.pricing == null);
    const pricingStatus: 'PENDING' | 'COMPLETE' =
      anyUnpriced && Boolean(this.priceResearchService?.isSearchEnabled)
        ? 'PENDING'
        : 'COMPLETE';

    const inferredChildren =
      state.childrenCount !== null && state.childrenCount !== undefined
        ? state.childrenCount
        : 0;
    const inferredAdults =
      state.adultsCount !== null && state.adultsCount !== undefined
        ? state.adultsCount
        : Math.max(1, groupSize - inferredChildren);

    // Deterministic, category-aware, min-max budget calculation using verified pricing,
    // real route-based transport segments, and live FX
    const budgetSummary: BudgetSummary = await calculateItineraryBudget({
      stops: finalStops,
      transportSegments: transportPlan.segments,
      userBudgetAmount: state.budgetAmount!,
      budgetType,
      groupSize,
      adultsCount: inferredAdults,
      childrenCount: inferredChildren,
      budgetIncludesAccommodation: state.budgetIncludesAccommodation,
      budgetIncludesFlights: state.budgetIncludesFlights,
      pricingStatus,
      snapshot,
      fxService: this.fxService,
      optimizationApplied: params.optimizationApplied,
      optimizationNote: params.optimizationNote ?? null,
    });

    const confirmedExperiences = Array.from(
      new Set(
        (effectiveTaste?.interests ?? []).filter(
          (item) =>
            !state.travelInterests.some(
              (cat) => cat.toLowerCase() === item.toLowerCase(),
            ),
        ),
      ),
    ).slice(0, 12);
    const confirmedAvoidances = Array.from(
      new Set(effectiveTaste?.avoidances ?? []),
    ).slice(0, 10);
    const confirmedSpecialNeeds = Array.from(
      new Set(effectiveTaste?.specialNeeds ?? []),
    ).slice(0, 10);
    const confirmedSurprises = Array.from(
      new Set(effectiveTaste?.surprises ?? []),
    ).slice(0, 10);

    const preferencesSummary = Array.from(
      new Set([
        ...confirmedExperiences,
        ...confirmedSurprises,
        ...confirmedAvoidances.map((a) => `Avoid: ${a}`),
        ...confirmedSpecialNeeds,
        ...state.additionalPreferences,
      ]),
    ).slice(0, 16);

    const isFlexible = state.travelDateMode === 'FLEXIBLE_DURATION';
    const simpleTitle =
      city.trim() || country.trim() || llmOutput.routeCard.title.trim();

    return {
      routeCard: {
        title: simpleTitle,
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
        totalEstimatedBudgetMinor: budgetSummary.estimatedTotalDestinationMinor,
        budgetSummary,
        weatherNotice: params.weatherNotice,
        dateFlexibilityNote: params.dateFlexibilityNote,
        pacingNote: llmOutput.routeCard.pacingNote ?? null,
        highlights: llmOutput.routeCard.highlights,
        travelInterests: [...state.travelInterests],
        travelPreferencesSummary: preferencesSummary,
        confirmedExperiences,
        confirmedAvoidances,
        confirmedSpecialNeeds,
        confirmedSurprises,
        adultsCount: inferredAdults,
        childrenCount: inferredChildren,
        pricingStatus,
        stops: finalStops,
      },
      priceCacheHits,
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
    const effectiveTaste = _mergeTripAndProfileTaste(
      s.tripPreferences,
      input.travelTaste,
      s.tripPreferencesConfirmed,
    );
    const travellerComposition =
      s.childrenCount && s.childrenCount > 0
        ? `${s.groupSize} travellers (${s.adultsCount ?? Math.max(1, (s.groupSize ?? 1) - s.childrenCount)} adults, ${s.childrenCount} children)`
        : `${s.groupSize} traveller(s)`;

    const preferenceBlocks = _formatStructuredPreferencesForPrompt(
      s.travelInterests,
      effectiveTaste,
      s.additionalPreferences,
    );

    const lines = [
      `Destination: ${s.destination} (${s.countryCode ?? 'N/A'})`,
      `Travel Date Mode: ${s.travelDateMode}`,
      s.travelDateMode === 'SPECIFIC_DATES'
        ? `Dates: ${s.startDate} to ${s.endDate} (${s.tripDuration} days inclusive)`
        : `Trip Duration: ${s.tripDuration} days (Flexible — NO specific calendar dates${s.preferredTravelPeriod ? `; preferred period: ${s.preferredTravelPeriod}` : ''})`,
      `Travellers: ${travellerComposition}`,
      `User Budget: ${s.budgetCurrency ?? 'USD'} ${s.budgetAmount?.toLocaleString('en-US') ?? 'N/A'} (${s.budgetType ?? 'PER_PERSON'})`,
      `Normalized Budget (USD): US$${input.perPersonBudgetUsd.toFixed(2)} per person (Total group: US$${input.totalBudgetUsd.toFixed(2)}; ~US$${(input.perPersonBudgetUsd / Math.max(1, s.tripDuration ?? 1)).toFixed(2)}/person/day)`,
      s.budgetIncludesAccommodation !== null && s.budgetIncludesAccommodation !== undefined
        ? `Budget Scope (Accommodation): ${s.budgetIncludesAccommodation ? 'Includes accommodation' : 'Excludes accommodation'}`
        : `Budget Scope: Focus on itinerary attractions, local dining, and intra-city transport (accommodation/flights excluded unless requested).`,
      ...preferenceBlocks,
      input.weatherNotice ? `Weather Context: ${input.weatherNotice}` : null,
      input.nearbyPlaces.length > 0
        ? `Verified Real Places Nearby:\n${input.nearbyPlaces
            .map((p) => `- ${p.title} (${p.category}) [${p.lat.toFixed(4)}, ${p.lng.toFixed(4)}] ${p.address}`)
            .join('\n')}`
        : null,
      input.extraNotes ? `Latest User Message: ${input.extraNotes}` : null,
    ].filter(Boolean);

    return lines.join('\n');
  }

  private _buildCacheKey(
    state: TravelPlanningState,
    profileTaste?: TravelTasteInput,
  ): string {
    const effectiveTaste = _mergeTripAndProfileTaste(
      state.tripPreferences,
      profileTaste,
      state.tripPreferencesConfirmed,
    );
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
      state.tripPreferencesConfirmed ? 'confirmed' : 'prefill',
      effectiveTaste ? JSON.stringify(effectiveTaste) : '',
    ].join('|');
  }

  /**
   * Authoritative backend budget recalculation for:
   * 1. Post-async DeepSeek pricing hydration (exact verified min–max & status).
   * 2. Partial activity selection or stop reordering (recalculates affected routes & transport costs!).
   */
  async recalculateBudget(params: {
    stops: AiRouteStop[];
    userBudgetAmount: number;
    userBudgetCurrency: string;
    destinationCurrency: string;
    budgetType: 'PER_PERSON' | 'TOTAL_GROUP';
    groupSize: number;
    adultsCount?: number | null;
    childrenCount?: number | null;
    budgetIncludesAccommodation?: boolean | null;
    budgetIncludesFlights?: boolean | null;
    pricingStatus?: 'PENDING' | 'COMPLETE';
    optimizationApplied?: boolean;
    optimizationNote?: string | null;
    recomputeRoutes?: boolean;
    weatherNotice?: string | null;
    travelTaste?: TravelTasteInput;
    additionalPreferences?: string[];
  }): Promise<BudgetSummary> {
    const res = await this.recalculateBudgetWithRoutes(params);
    return res.budgetSummary;
  }

  async recalculateBudgetWithRoutes(params: {
    stops: AiRouteStop[];
    userBudgetAmount: number;
    userBudgetCurrency: string;
    destinationCurrency: string;
    budgetType: 'PER_PERSON' | 'TOTAL_GROUP';
    groupSize: number;
    adultsCount?: number | null;
    childrenCount?: number | null;
    budgetIncludesAccommodation?: boolean | null;
    budgetIncludesFlights?: boolean | null;
    pricingStatus?: 'PENDING' | 'COMPLETE';
    optimizationApplied?: boolean;
    optimizationNote?: string | null;
    recomputeRoutes?: boolean;
    weatherNotice?: string | null;
    travelTaste?: TravelTasteInput;
    additionalPreferences?: string[];
  }): Promise<{ budgetSummary: BudgetSummary; stops: AiRouteStop[] }> {
    const snapshot = await this.fxService.createSnapshot({
      baseCurrency: params.userBudgetCurrency,
      destinationCurrency: params.destinationCurrency,
    });

    let workingStops = params.stops;
    let transportSegments = undefined;

    if (params.recomputeRoutes) {
      const budgetUsd =
        params.userBudgetAmount * snapshot.baseToUsdRate;
      const distinctDays = new Set(params.stops.map((s) => s.dayIndex)).size || 1;
      const dailyBudgetPerPersonUsd =
        budgetUsd / Math.max(1, params.groupSize) / distinctDays;
      const planned = await planItineraryTransport({
        stops: params.stops,
        geoapify: this.geoapify,
        effectiveTaste: params.travelTaste,
        additionalPreferences: params.additionalPreferences,
        weatherNotice: params.weatherNotice,
        groupSize: params.groupSize,
        dailyBudgetPerPersonUsd,
      });
      workingStops = planned.stops;
      transportSegments = planned.segments;
    }

    const budgetSummary = await calculateItineraryBudget({
      stops: workingStops,
      transportSegments,
      userBudgetAmount: params.userBudgetAmount,
      budgetType: params.budgetType,
      groupSize: params.groupSize,
      adultsCount: params.adultsCount,
      childrenCount: params.childrenCount,
      budgetIncludesAccommodation: params.budgetIncludesAccommodation,
      budgetIncludesFlights: params.budgetIncludesFlights,
      pricingStatus: params.pricingStatus ?? 'COMPLETE',
      snapshot,
      fxService: this.fxService,
      optimizationApplied: params.optimizationApplied,
      optimizationNote: params.optimizationNote ?? null,
    });

    return { budgetSummary, stops: workingStops };
  }

  clearCache(): void {
    this.cache.clear();
  }
}

function _dayDateForStop(
  state: TravelPlanningState,
  dayIndex: number,
): string | null {
  if (state.travelDateMode !== 'SPECIFIC_DATES' || !state.startDate) {
    return null;
  }
  const base = Date.parse(`${state.startDate}T00:00:00Z`);
  if (!Number.isFinite(base)) return null;
  const target = new Date(base + Math.max(0, dayIndex - 1) * 86_400_000);
  return target.toISOString().slice(0, 10);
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

function _parseDestinationRecsJson(raw: string): LlmDestinationRecommendationsOutput {
  const cleaned = raw
    .trim()
    .replace(/^```json\s*/i, '')
    .replace(/^```\s*/i, '')
    .replace(/```\s*$/i, '')
    .trim();

  const json = JSON.parse(cleaned) as unknown;
  const validated = llmDestinationRecommendationsSchema.safeParse(json);
  if (!validated.success) {
    throw new Error(
      validated.error.issues
        .map((i) => `${i.path.join('.')}: ${i.message}`)
        .join('; '),
    );
  }
  return validated.data;
}

function _parseFollowUpJson(raw: string): LlmFollowUpOutput {
  const cleaned = raw
    .trim()
    .replace(/^```json\s*/i, '')
    .replace(/^```\s*/i, '')
    .replace(/```\s*$/i, '')
    .trim();

  const json = JSON.parse(cleaned) as unknown;
  const validated = llmFollowUpOutputSchema.safeParse(json);
  if (!validated.success) {
    throw new Error(
      validated.error.issues
        .map((i) => `${i.path.join('.')}: ${i.message}`)
        .join('; '),
    );
  }
  return validated.data;
}

function _parseAttractionListJson(raw: string): LlmAttractionListOutput {
  const cleaned = raw
    .trim()
    .replace(/^```json\s*/i, '')
    .replace(/^```\s*/i, '')
    .replace(/```\s*$/i, '')
    .trim();

  const json = JSON.parse(cleaned) as unknown;
  const validated = llmAttractionListSchema.safeParse(json);
  if (!validated.success) {
    throw new Error(
      validated.error.issues
        .map((i) => `${i.path.join('.')}: ${i.message}`)
        .join('; '),
    );
  }
  return validated.data;
}

function _parseDirectReplyJson(raw: string): LlmDirectReplyOutput {
  const cleaned = raw
    .trim()
    .replace(/^```json\s*/i, '')
    .replace(/^```\s*/i, '')
    .replace(/```\s*$/i, '')
    .trim();

  const json = JSON.parse(cleaned) as unknown;
  const validated = llmDirectReplySchema.safeParse(json);
  if (!validated.success) {
    throw new Error(
      validated.error.issues
        .map((i) => `${i.path.join('.')}: ${i.message}`)
        .join('; '),
    );
  }
  return validated.data;
}

function _buildAttractionSearchQuery(
  prompt: string,
  intent: IntentClassificationResult,
): string {
  const clean = prompt.replace(/[?!]+$/g, '').trim();
  if (intent.locationScope && !clean.toLowerCase().includes(intent.locationScope.toLowerCase())) {
    return `${clean} ${intent.locationScope} official tourism guide`;
  }
  return `${clean} official tourism travel guide`;
}

function _splitLocationScope(scope: string | null): {
  city: string;
  country: string;
} {
  if (!scope || !scope.trim()) {
    return { city: '', country: '' };
  }
  const parts = scope
    .split(',')
    .map((p) => p.trim())
    .filter(Boolean);
  if (parts.length >= 2) {
    return { city: parts[0]!, country: parts[parts.length - 1]! };
  }
  return { city: parts[0]!, country: '' };
}

function _hostLabel(url: string): string {
  try {
    return new URL(url).hostname.replace(/^www\./i, '');
  } catch {
    return 'Official Source';
  }
}

/**
 * Merges conversation-confirmed tripPreferences over Profile travelTaste so
 * trip-specific overrides take highest priority without modifying Profile.
 *
 * CRITICAL: Once `tripPreferencesConfirmed === true`, the user's confirmed
 * trip-scoped selections are authoritative for THIS trip — unchecked Profile
 * items MUST NOT be re-injected!
 */
export function _mergeTripAndProfileTaste(
  tripPrefs: TravelTasteInput | null | undefined,
  profileTaste: TravelTasteInput | undefined,
  tripPreferencesConfirmed = false,
): TravelTasteInput | undefined {
  if (!tripPrefs && !profileTaste) return undefined;
  if (!tripPrefs) return profileTaste;
  if (tripPreferencesConfirmed) {
    return {
      companions:
        tripPrefs.companions.length > 0
          ? [...tripPrefs.companions]
          : [...(profileTaste?.companions ?? [])],
      interests: [...tripPrefs.interests],
      surprises: [...tripPrefs.surprises],
      avoidances: [...tripPrefs.avoidances],
      specialNeeds: [...tripPrefs.specialNeeds],
    };
  }
  if (!profileTaste) return tripPrefs;
  return {
    companions:
      tripPrefs.companions.length > 0
        ? tripPrefs.companions
        : profileTaste.companions,
    interests:
      tripPrefs.interests.length > 0
        ? tripPrefs.interests
        : profileTaste.interests,
    surprises:
      tripPrefs.surprises.length > 0
        ? tripPrefs.surprises
        : profileTaste.surprises,
    avoidances:
      tripPrefs.avoidances.length > 0
        ? tripPrefs.avoidances
        : profileTaste.avoidances,
    specialNeeds:
      tripPrefs.specialNeeds.length > 0
        ? tripPrefs.specialNeeds
        : profileTaste.specialNeeds,
  };
}

/**
 * Formats ALL confirmed preference dimensions with explicit semantics so BOTH
 * Gemini and Groq apply Interests, Experiences, Surprises, Avoidances (MUST AVOID),
 * Dietary Requirements, and Accessibility Requirements accurately.
 */
export function _formatStructuredPreferencesForPrompt(
  travelInterests: string[],
  effectiveTaste: TravelTasteInput | undefined,
  additionalPreferences: string[],
): string[] {
  const blocks: string[] = [];
  if (travelInterests.length > 0) {
    blocks.push(`Travel Interests (core categories): ${travelInterests.join(', ')}`);
  }
  if (effectiveTaste) {
    if (effectiveTaste.companions.length > 0) {
      blocks.push(`Travel Companions Style: ${effectiveTaste.companions.join(', ')}`);
    }
    const specificExperiences = effectiveTaste.interests.filter(
      (x) => !travelInterests.some((c) => c.toLowerCase() === x.toLowerCase()),
    );
    if (specificExperiences.length > 0) {
      blocks.push(`Preferred Travel Experiences: ${specificExperiences.join(', ')}`);
    }
    if (effectiveTaste.surprises.length > 0) {
      blocks.push(`Preferred Surprises & Extras: ${effectiveTaste.surprises.join(', ')}`);
    }
    if (effectiveTaste.avoidances.length > 0) {
      const rules = effectiveTaste.avoidances.map((a) => {
        if (/early.*6\s*am/i.test(a)) return `${a} (NEVER schedule stops before 09:00)`;
        if (/overcrowded/i.test(a)) return `${a} (keep 3–4 relaxed stops/day with breaks)`;
        if (/long\s*queue/i.test(a)) return `${a} (prefer off-peak times, reservations, or lower-queue spots)`;
        if (/heavy\s*walking/i.test(a)) return `${a} (tightly cluster nearby stops and avoid long walking chains)`;
        if (/overpriced/i.test(a)) return `${a} (prefer authentic, fair-value local spots)`;
        return a;
      });
      blocks.push(
        `STRICT AVOIDANCES (MUST AVOID — NEVER INCLUDE THESE): ${rules.join('; ')}`,
      );
    }
    if (effectiveTaste.specialNeeds.length > 0) {
      const dietary: string[] = [];
      const accessibility: string[] = [];
      for (const need of effectiveTaste.specialNeeds) {
        if (/wheelchair|stroller|accessible/i.test(need)) {
          accessibility.push(need);
        } else {
          dietary.push(need);
        }
      }
      if (dietary.length > 0) {
        blocks.push(
          `STRICT DIETARY REQUIREMENTS: ${dietary.join(', ')} (respect strictly; never equate pork-free with halal-certified; include allergy verification note if applicable)`,
        );
      }
      if (accessibility.length > 0) {
        blocks.push(
          `STRICT ACCESSIBILITY REQUIREMENTS: ${accessibility.join(', ')} (prioritize step-free, accessible venues and routes)`,
        );
      }
    }
  }
  if (additionalPreferences.length > 0) {
    blocks.push(`Additional Constraints: ${additionalPreferences.join(', ')}`);
  }
  return blocks;
}
