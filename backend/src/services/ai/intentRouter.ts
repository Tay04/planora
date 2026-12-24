import { COUNTRY_ONLY_NAMES, KNOWN_CITIES } from '../currency/fxService.js';
import type { AiChatRequest, TravelPlanningState } from './schemas.js';

export const AI_INTENT_TYPES = [
  'GENERAL_TRAVEL_INQUIRY',
  'ATTRACTION_RECOMMENDATION',
  'DESTINATION_RECOMMENDATION',
  'PERSONALIZED_RECOMMENDATION',
  'ITINERARY_GENERATION',
  'ITINERARY_MODIFICATION',
  'PLACE_PRICE_INQUIRY',
  'IMAGE_UNDERSTANDING',
  'TRAVEL_LINK_PARSING',
  'GENERAL_CONVERSATION',
  'CLARIFICATION_REQUIRED',
] as const;

export type AiIntentType = (typeof AI_INTENT_TYPES)[number];

export interface IntentClassificationResult {
  intent: AiIntentType;
  confidence: 'HIGH' | 'MEDIUM';
  reason: string;
  needsWebSearch: boolean;
  /** True when the user switched topics while mid-way through an itinerary planning flow. */
  switchedTopicMidPlanning: boolean;
  /** Optional place/city/country scope extracted for targeted search & grounding. */
  locationScope: string | null;
  /** Optional specific venue/attraction extracted for PLACE_PRICE_INQUIRY. */
  targetPlaceName: string | null;
  /** Sub-focus for ATTRACTION_RECOMMENDATION (food, landmarks, activities, general). */
  attractionFocus: 'food' | 'attractions' | 'activities' | 'general';
  /** Explicit style or interest override mentioned in the current message (outranks Profile). */
  explicitStyleOverride: string | null;
  /** Explicit budget hint mentioned in a general destination query (e.g. "RM 1500"). */
  budgetHint: string | null;
  /** True when user explicitly asked to continue without saved preferences. */
  ignoreMissingPreferences: boolean;
}

export interface ClassifyIntentInput {
  prompt: string;
  history?: AiChatRequest['history'];
  planningState?: TravelPlanningState | null;
  structuredSelection?: AiChatRequest['structuredSelection'];
  currentRouteCard?: AiChatRequest['currentRouteCard'];
  hasImageAttachment?: boolean;
}

const KNOWN_CITY_KEYS_SORTED = Object.keys(KNOWN_CITIES).sort(
  (a, b) => b.length - a.length,
);
const COUNTRY_KEYS_SORTED = Object.keys(COUNTRY_ONLY_NAMES).sort(
  (a, b) => b.length - a.length,
);

function escapeRegex(value: string): string {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function extractLocationScope(
  text: string,
  fallbackDestination?: string | null,
): string | null {
  const lower = text.toLowerCase();

  // Check known cities first (longest match wins, e.g. "kuala lumpur" before "kl")
  for (const key of KNOWN_CITY_KEYS_SORTED) {
    if (key.length < 3) continue;
    const regex = new RegExp(`\\b${escapeRegex(key)}\\b`, 'i');
    if (regex.test(lower)) {
      const info = KNOWN_CITIES[key]!;
      return info.city.toLowerCase() === info.country.toLowerCase()
        ? info.city
        : `${info.city}, ${info.country}`;
    }
  }

  // Check explicit "<City>, <Country>" before falling back to country-only
  for (const key of COUNTRY_KEYS_SORTED) {
    if (key.length < 3) continue;
    const cityCountryRegex = new RegExp(
      `([A-Za-z][A-Za-z\\s'-]{1,30})\\s*,\\s*${escapeRegex(key)}\\b`,
      'i',
    );
    const match = cityCountryRegex.exec(text);
    if (match?.[1]) {
      const cityCandidate = match[1]
        .replace(/^(?:visit|go\s+to|trip\s+to|in|around|near|for|to|choose)\s+/i, '')
        .trim();
      if (cityCandidate.length >= 2 && cityCandidate.toLowerCase() !== key) {
        return `${cityCandidate}, ${COUNTRY_ONLY_NAMES[key]!.country}`;
      }
    }
  }

  // Check country names (e.g. "Malaysia", "Japan", "Thailand")
  for (const key of COUNTRY_KEYS_SORTED) {
    if (key.length < 3) continue;
    const regex = new RegExp(`\\b${escapeRegex(key)}\\b`, 'i');
    if (regex.test(lower)) {
      return COUNTRY_ONLY_NAMES[key]!.country;
    }
  }

  // Generic "in <Place>" or "<Place> must visit" extraction for less common states/cities
  const inPlaceMatch =
    /\b(?:in|around|near|for|at|to)\s+([A-Z][a-zA-Z'-]+(?:\s+[A-Z][a-zA-Z'-]+){0,2})\b/.exec(
      text,
    );
  if (inPlaceMatch?.[1]) {
    const candidate = inPlaceMatch[1].trim();
    if (
      !/^(Malaysia|My|The|This|That|Your|Our|All|Any|Some|Best|Top|Good|Great|Universal|Disney|Ticket|Price|Food|Trip|Day|Days|Plan|Budget)$/i.test(
        candidate,
      )
    ) {
      return candidate;
    }
  }

  return fallbackDestination?.trim() || null;
}

function extractExplicitStyleOverride(text: string): string | null {
  const lower = text.toLowerCase();
  const matches: string[] = [];
  if (/\b(adventure|hiking|trekking|diving|thrill|extreme|outdoor|surfing|climbing)\b/.test(lower)) {
    matches.push('Adventure');
  }
  if (/\b(food|foodie|street food|culinary|dining|hawker|cafe|cafes|restaurant|eat)\b/.test(lower)) {
    matches.push('Food');
  }
  if (/\b(culture|cultural|heritage|museum|museums|temple|temples|history|historic)\b/.test(lower)) {
    matches.push('Culture');
  }
  if (/\b(relax|relaxing|relaxation|spa|beach|beaches|slow|chill|resort|wellness)\b/.test(lower)) {
    matches.push('Relaxation');
  }
  if (/\b(nightlife|club|clubs|bar|bars|party|rooftop|pub)\b/.test(lower)) {
    matches.push('Nightlife');
  }
  if (/\b(shopping|mall|malls|boutique|outlet)\b/.test(lower)) {
    matches.push('Shopping');
  }
  if (/\b(nature|wildlife|national park|island|islands|scenic|waterfall|mountains?)\b/.test(lower)) {
    matches.push('Nature');
  }
  return matches.length > 0 ? matches.join(', ') : null;
}

function extractBudgetHint(text: string): string | null {
  const match =
    /(?:(?:RM|MYR|USD|SGD|JPY|THB|EUR|GBP|AUD|KRW|CNY|TWD|IDR|VND|HKD|US\$|S\$|\$|€|£|¥)\s*\d[\d,]*(?:\.\d{1,2})?\s*k?|\d[\d,]*(?:\.\d{1,2})?\s*k?\s*(?:RM|MYR|USD|SGD|JPY|THB|EUR|GBP|AUD|KRW|CNY|TWD|IDR|VND|HKD|ringgit|dollars?|yen|baht))/i.exec(
      text,
    );
  return match ? match[0].trim() : null;
}

function extractPriceTargetPlace(text: string): string | null {
  // Strip common question prefixes and price suffixes to isolate the actual venue/attraction name
  const cleaned = text
    .replace(/[?!.]+$/g, '')
    .replace(
      /^(?:how much (?:is|does|are|to (?:enter|visit|go to|get into))|what(?:'s| is) the (?:ticket|admission|entrance|entry|pass|day pass)?\s*(?:price|cost|fee|rate)s?\s*(?:for|of|at|to)?|check (?:the )?(?:ticket |admission |entrance )?(?:price|cost|fee)s?\s*(?:for|of|at)?|ticket (?:price|cost|fee)s?\s*(?:for|of|at)?|(?:admission|entrance|entry) (?:fee|price|cost)s?\s*(?:for|of|at)?|price (?:for|of|at))\s+/i,
      '',
    )
    .replace(
      /\s+(?:ticket(?:s)?\s*(?:price|cost|fee)s?|admission\s*(?:fee|price|cost)s?|entrance\s*(?:fee|price|cost)s?|entry\s*(?:fee|price|cost)s?|pass\s*(?:price|cost)|day pass|price(?:s)?|cost(?:s)?|fee(?:s)?|menu price(?:s)?|right now|today|in \d{4})$/i,
      '',
    )
    .replace(/\b(?:ticket(?:s)?|cost|price|fee|admission|entrance)\b$/i, '')
    .replace(/^(?:the|a|an|for|of|at|to)\s+/i, '')
    .trim();

  if (cleaned.length >= 2 && cleaned.length <= 100) {
    return cleaned;
  }
  return null;
}

function isActivePlanningSession(state?: TravelPlanningState | null): boolean {
  if (!state) return false;
  return (
    state.currentQuestion !== null ||
    state.generationStatus === 'WAITING_FOR_USER' ||
    state.generationStatus === 'INVALID_INPUT' ||
    state.generationStatus === 'COLLECTING_INFORMATION'
  );
}

/**
 * Unified, deterministic, context-aware Backend Intent Router executed BEFORE
 * any LLM provider (Gemini or Groq) or the itinerary planning engine.
 *
 * Ensures general travel questions, attraction discovery, ticket price checks,
 * destination recommendations, and simple chitchat are answered directly instead
 * of being forced into the itinerary planning workflow.
 */
export function classifyAiIntent(
  input: ClassifyIntentInput,
): IntentClassificationResult {
  const prompt = input.prompt.trim();
  const lower = prompt.toLowerCase();
  const state = input.planningState ?? null;
  const sel = input.structuredSelection;
  const inActivePlanning = isActivePlanningSession(state);
  const hasCompletedItinerary =
    state?.generationStatus === 'COMPLETED' || input.currentRouteCard != null;

  const locationScope = extractLocationScope(prompt, state?.destination);
  const explicitStyleOverride = extractExplicitStyleOverride(prompt);
  const budgetHint = extractBudgetHint(prompt);

  // ---------------------------------------------------------------------------
  // 1. Multimodal Image Attachment
  // ---------------------------------------------------------------------------
  if (input.hasImageAttachment) {
    return {
      intent: 'IMAGE_UNDERSTANDING',
      confidence: 'HIGH',
      reason: 'Request includes an attached image.',
      needsWebSearch: false,
      switchedTopicMidPlanning: inActivePlanning,
      locationScope,
      targetPlaceName: null,
      attractionFocus: 'general',
      explicitStyleOverride,
      budgetHint: null,
      ignoreMissingPreferences: false,
    };
  }

  // ---------------------------------------------------------------------------
  // 2. Explicit Structured UI Actions
  // ---------------------------------------------------------------------------
  if (sel) {
    if (sel.destinationAction === 'CONTINUE_WITHOUT_PREFERENCES') {
      return {
        intent: 'DESTINATION_RECOMMENDATION',
        confidence: 'HIGH',
        reason: 'User explicitly chose to continue without saved travel preferences.',
        needsWebSearch: false,
        switchedTopicMidPlanning: false,
        locationScope: sel.regionPreference?.trim() || locationScope,
        targetPlaceName: null,
        attractionFocus: 'general',
        explicitStyleOverride,
        budgetHint,
        ignoreMissingPreferences: true,
      };
    }

    if (
      sel.destinationAction === 'RECOMMEND' ||
      sel.destinationAction === 'SHOW_MORE' ||
      sel.destinationAction === 'REFINE_PREFERENCES'
    ) {
      return {
        intent: sel.ignorePreferences
          ? 'DESTINATION_RECOMMENDATION'
          : 'PERSONALIZED_RECOMMENDATION',
        confidence: 'HIGH',
        reason: `Structured destination action: ${sel.destinationAction}.`,
        needsWebSearch: false,
        switchedTopicMidPlanning: false,
        locationScope: sel.regionPreference?.trim() || locationScope,
        targetPlaceName: null,
        attractionFocus: 'general',
        explicitStyleOverride,
        budgetHint,
        ignoreMissingPreferences: Boolean(sel.ignorePreferences),
      };
    }

    // Any itinerary planning selector confirmation (destination card, dates, group size, budget, interests)
    if (
      sel.selectedDestination ||
      sel.travelDateMode ||
      sel.startDate ||
      sel.tripDuration ||
      sel.groupSize ||
      sel.budgetType ||
      sel.budgetCurrency ||
      (sel.travelInterests && sel.travelInterests.length > 0)
    ) {
      return {
        intent: hasCompletedItinerary
          ? 'ITINERARY_MODIFICATION'
          : 'ITINERARY_GENERATION',
        confidence: 'HIGH',
        reason: 'Structured itinerary planning selector submitted.',
        needsWebSearch: false,
        switchedTopicMidPlanning: false,
        locationScope,
        targetPlaceName: null,
        attractionFocus: 'general',
        explicitStyleOverride,
        budgetHint,
        ignoreMissingPreferences: false,
      };
    }
  }

  // ---------------------------------------------------------------------------
  // 3. Travel Link Parsing (URL pasted with extraction intent)
  // ---------------------------------------------------------------------------
  if (
    /https?:\/\/\S+/i.test(prompt) &&
    /\b(parse|extract|import|places|stops|itinerary|blog|link|url|from this)\b/i.test(
      lower,
    )
  ) {
    return {
      intent: 'TRAVEL_LINK_PARSING',
      confidence: 'HIGH',
      reason: 'User provided a travel URL with extraction intent.',
      needsWebSearch: false,
      switchedTopicMidPlanning: inActivePlanning,
      locationScope,
      targetPlaceName: null,
      attractionFocus: 'general',
      explicitStyleOverride,
      budgetHint: null,
      ignoreMissingPreferences: false,
    };
  }

  // ---------------------------------------------------------------------------
  // 4. Place Price Inquiry (e.g. "How much is Universal Studios Singapore?",
  //    "Universal Studios ticket price", "Petronas Towers admission fee")
  //    Evaluated BEFORE active-planning slot extraction so topic switches work!
  // ---------------------------------------------------------------------------
  const isBudgetTravelDestinationQuery =
    /\b(where can i|where to|where should i|destinations?|places to travel|countries|cities)\b/i.test(
      lower,
    ) && Boolean(budgetHint);

  const isPriceInquiry =
    !isBudgetTravelDestinationQuery &&
    !/\b(my budget|our budget|budget is|plan a|create an? itinerary|trip plan)\b/i.test(
      lower,
    ) &&
    (/\b(ticket(?:s)?\s*(?:price|cost|fee)s?|admission\s*(?:fee|price|cost)s?|entrance\s*(?:fee|price|cost)s?|entry\s*(?:fee|price|cost)s?|day pass price|menu price(?:s)?|price of|cost of|fee for)\b/i.test(
      lower,
    ) ||
      /^how much (?:is|does|are|to (?:enter|visit|go to|get into))\b/i.test(
        lower,
      ) ||
      /\b(?:how much)\b.*\b(?:ticket|entry|entrance|admission|pass|visit|enter|cost|costs|studios|park|museum|tower|zoo|aquarium|temple|cable car|skybridge|garden|gardens|island|cruise|ride|restaurant|cafe|buffet)\b/i.test(
        lower,
      ));

  if (isPriceInquiry) {
    const targetPlaceName = extractPriceTargetPlace(prompt);
    return {
      intent: 'PLACE_PRICE_INQUIRY',
      confidence: 'HIGH',
      reason: 'User is asking for the real-time price or ticket fee of a specific place.',
      needsWebSearch: true,
      switchedTopicMidPlanning: inActivePlanning,
      locationScope,
      targetPlaceName,
      attractionFocus: 'general',
      explicitStyleOverride: null,
      budgetHint: null,
      ignoreMissingPreferences: false,
    };
  }

  // ---------------------------------------------------------------------------
  // 5. Explicit Itinerary Creation / Modification Signals
  // ---------------------------------------------------------------------------
  const hasExplicitItineraryRequest =
    /\b(?:plan|create|build|generate|make|design)\s+(?:a|an|my|our)?\s*(?:\d+\s*-?\s*days?\s*)?(?:(?:solo|couple|family|group|personalized|budget|cultural|food|travel|detailed|custom)\s+){0,3}(?:trip|itinerary|travel\s+plan|travel\s+itinerary|holiday|vacation)\b/i.test(
      lower,
    ) ||
    /\b(?:help me plan (?:a|my|our)|day-by-day itinerary|\d+\s*-?\s*day\s+(?:(?:solo|couple|family|group|travel|cultural|food)\s+){0,2}(?:trip|itinerary|plan|holiday|vacation))\b/i.test(
      lower,
    ) ||
    /\b(?:i|we)\s+(?:want to|would like to|plan to|am planning to|are planning to|'d like to)\s+(?:visit|spend|travel to|go to|take a trip to)\s+[a-z0-9]/i.test(
      lower,
    );

  const isPostItineraryModifyOrFollowUp =
    hasCompletedItinerary &&
    /\b(modify|change|update|adjust|swap|replace|remove|delete|reorder|add more|add .+ to|my existing trip|this itinerary|my itinerary|current itinerary|daily pacing|budget or interests|day \d|transfer|transition|transport for)\b/i.test(
      lower,
    );

  // ---------------------------------------------------------------------------
  // 6. Attraction / Food / Things-to-Do Recommendation
  //    (e.g. "Malaysia must visit places", "Japan must visit places",
  //     "Best food in Penang", "Things to do in Singapore")
  //    Must NOT fire if the user explicitly asked to plan/create an itinerary!
  // ---------------------------------------------------------------------------
  const asksForFood =
    /\b(best food|must[- ]?(?:eat|try)\s*(?:food|dishes|spots|places)?|what to eat|where to eat|famous food|local food|street food|top restaurants?|best restaurants?|best cafes?|hawker|food recommendations?|food spots?)\b/i.test(
      lower,
    );

  const asksForAttractions =
    /\b(must[- ]?visit(?:\s+places|\s+spots|\s+attractions|\s+landmarks)?|top(?:\s+\d+)?\s+(?:places|attractions|spots|landmarks|sights|things to do)|best(?:\s+\d+)?\s+(?:places to visit|attractions|spots|landmarks|sights|things to do|beaches|islands|temples|museums|markets|hidden gems)|things to do|what to (?:do|see|visit)|places to (?:visit|see|go|explore)|famous (?:places|attractions|landmarks|spots)|sightseeing|tourist (?:spots|attractions))\b/i.test(
      lower,
    );

  if (
    !hasExplicitItineraryRequest &&
    !isPostItineraryModifyOrFollowUp &&
    (asksForFood || asksForAttractions)
  ) {
    // Distinguish "where can I travel with RM1500?" (destinations) from "Malaysia must visit places" (attractions)
    const isWhereToTravelDestination =
      /\b(where should i (?:go|travel)|where to travel|which (?:country|countries|city|cities) should i visit|recommend (?:me )?(?:a )?destinations?)\b/i.test(
        lower,
      );
    if (!isWhereToTravelDestination) {
      return {
        intent: 'ATTRACTION_RECOMMENDATION',
        confidence: 'HIGH',
        reason: asksForFood
          ? 'User asked directly for food/dining recommendations.'
          : 'User asked directly for must-visit places, attractions, or things to do.',
        needsWebSearch: true,
        switchedTopicMidPlanning: inActivePlanning,
        locationScope,
        targetPlaceName: null,
        attractionFocus: asksForFood
          ? 'food'
          : /\bthings to do|what to do\b/i.test(lower)
            ? 'activities'
            : 'attractions',
        explicitStyleOverride,
        budgetHint,
        ignoreMissingPreferences: false,
      };
    }
  }

  // ---------------------------------------------------------------------------
  // 7. Personalized vs General Destination Recommendations
  // ---------------------------------------------------------------------------
  const mentionsPreferencesExplicitly =
    /\b(my (?:travel )?preferences|my profile|my taste|tailored to me|personalized destination|match(?:ing)? my|for me)\b/i.test(
      lower,
    );

  const asksForDestinations =
    /\b(recommend(?:ed)?\s+(?:me\s+)?(?:some\s+)?(?:[a-z0-9,&/-]+\s+){0,4}(?:destinations?|cities|places to travel|countries)|suggest\s+(?:some\s+)?(?:[a-z0-9,&/-]+\s+){0,4}(?:destinations?|cities|places to travel|countries)|destination recommendations?|where should i (?:go|travel)|where can i (?:go|travel)|where to (?:go|travel)|not sure where to go|undecided|don'?t know where to go|help me (?:choose|pick|find) a destination|show more destinations?)\b/i.test(
      lower,
    );

  if (!hasExplicitItineraryRequest && asksForDestinations) {
    // If user explicitly gave a budget/season/constraint WITHOUT mentioning "my preferences"
    // (e.g. "Where can I travel with RM1500?", "Where to go in December?"), answer directly
    // as DESTINATION_RECOMMENDATION without blocking on Profile Travel Preferences!
    const hasExplicitConstraintOnly =
      !mentionsPreferencesExplicitly &&
      (Boolean(budgetHint) ||
        /\b(in (?:january|february|march|april|may|june|july|august|september|october|november|december|spring|summer|autumn|fall|winter)|cheap|budget[- ]friendly|visa[- ]free|short getaway|weekend trip|from (?:malaysia|singapore|kl))\b/i.test(
          lower,
        ));

    if (hasExplicitConstraintOnly) {
      return {
        intent: 'DESTINATION_RECOMMENDATION',
        confidence: 'HIGH',
        reason:
          'User asked for destination ideas using explicit constraints (budget/season/criteria).',
        needsWebSearch: false,
        switchedTopicMidPlanning: inActivePlanning,
        locationScope,
        targetPlaceName: null,
        attractionFocus: 'general',
        explicitStyleOverride,
        budgetHint,
        ignoreMissingPreferences: true,
      };
    }

    return {
      intent: 'PERSONALIZED_RECOMMENDATION',
      confidence: 'HIGH',
      reason: mentionsPreferencesExplicitly
        ? 'User explicitly requested personalized destination recommendations based on travel preferences.'
        : 'User requested destination recommendations suited to them.',
      needsWebSearch: false,
      switchedTopicMidPlanning: inActivePlanning,
      locationScope,
      targetPlaceName: null,
      attractionFocus: 'general',
      explicitStyleOverride,
      budgetHint,
      ignoreMissingPreferences: false,
    };
  }

  // ---------------------------------------------------------------------------
  // 8. Itinerary Modification (Post-Generation Follow-ups)
  // ---------------------------------------------------------------------------
  if (isPostItineraryModifyOrFollowUp) {
    return {
      intent: 'ITINERARY_MODIFICATION',
      confidence: 'HIGH',
      reason: 'User is modifying or following up on an existing itinerary.',
      needsWebSearch: false,
      switchedTopicMidPlanning: false,
      locationScope,
      targetPlaceName: null,
      attractionFocus: 'general',
      explicitStyleOverride,
      budgetHint,
      ignoreMissingPreferences: false,
    };
  }

  // ---------------------------------------------------------------------------
  // 9. Explicit Itinerary Generation Request
  // ---------------------------------------------------------------------------
  if (hasExplicitItineraryRequest) {
    return {
      intent: 'ITINERARY_GENERATION',
      confidence: 'HIGH',
      reason: 'User explicitly requested creating or planning a trip/itinerary.',
      needsWebSearch: false,
      switchedTopicMidPlanning: false,
      locationScope,
      targetPlaceName: null,
      attractionFocus: 'general',
      explicitStyleOverride,
      budgetHint,
      ignoreMissingPreferences: false,
    };
  }

  // ---------------------------------------------------------------------------
  // 10. General Conversation (Greetings, Thanks, Simple Text Translation, Meta)
  //     Never triggers web search or itinerary planning!
  // ---------------------------------------------------------------------------
  const isSimpleTranslation =
    /\btranslate\b/i.test(lower) && !/https?:\/\//i.test(prompt);
  const isGreetingOrChitchat =
    /^(?:hi|hello|hey|good morning|good afternoon|good evening|thanks|thank you|thx|ok|okay|cool|great|awesome|bye|goodbye|who are you|what can you do|how can you help|help me)[!.\s?]*$/i.test(
      lower,
    );

  if (isSimpleTranslation || isGreetingOrChitchat) {
    return {
      intent: 'GENERAL_CONVERSATION',
      confidence: 'HIGH',
      reason: isSimpleTranslation
        ? 'Simple text translation request (no web search required).'
        : 'Greeting, acknowledgement, or assistant capability question.',
      needsWebSearch: false,
      switchedTopicMidPlanning: inActivePlanning,
      locationScope: null,
      targetPlaceName: null,
      attractionFocus: 'general',
      explicitStyleOverride: null,
      budgetHint: null,
      ignoreMissingPreferences: false,
    };
  }

  // ---------------------------------------------------------------------------
  // 11. General Travel Inquiry (Visa, Weather/Best Time, Transport, Opening Hours,
  //     Packing, Etiquette, Currency, Safety, SIM Cards)
  //     Also escapes active planning when the user asks a clear question!
  // ---------------------------------------------------------------------------
  const isGeneralTravelQuestion =
    /\b(do i need a visa|visa requirement|visa[- ]free|best time to visit|when is the best time|weather in|rainy season|monsoon|how to get (?:from|to)|airport transfer|train from|bus from|public transport|metro|subway|opening hours|what time does .+ open|what time does .+ close|is .+ open|packing list|what to pack|what should i pack|tipping|sim card|esim|plug type|power adapter|currency in|is .+ safe|safety tips|local customs|etiquette|dress code|language spoken|halal food availability)\b/i.test(
      lower,
    ) ||
    /^(?:what|how|when|why|is|are|can|do|does|should|which)\b.+\?$/i.test(
      prompt,
    );

  // If we're NOT answering a pending itinerary question, or if the user asked an
  // explicit question (with "?" or travel-info keywords), handle as GENERAL_TRAVEL_INQUIRY.
  const looksLikePlanningSlotAnswer =
    inActivePlanning &&
    !prompt.includes('?') &&
    !/\b(visa|opening hours|what time|how to get|best time|weather|packing|etiquette|sim card)\b/i.test(
      lower,
    );

  if (isGeneralTravelQuestion && !looksLikePlanningSlotAnswer) {
    const needsLiveFacts =
      /\b(opening hours|what time does|is .+ open|visa|entry requirement|current|today|202\d|schedule|timetable|ferry|train|bus|airport|fare|pass|weather|forecast)\b/i.test(
        lower,
      );
    return {
      intent: 'GENERAL_TRAVEL_INQUIRY',
      confidence: 'HIGH',
      reason: 'User asked a general travel question rather than requesting itinerary creation.',
      needsWebSearch: needsLiveFacts,
      switchedTopicMidPlanning: inActivePlanning,
      locationScope,
      targetPlaceName: null,
      attractionFocus: 'general',
      explicitStyleOverride,
      budgetHint,
      ignoreMissingPreferences: false,
    };
  }

  // ---------------------------------------------------------------------------
  // 12. Active Itinerary Planning Continuation
  // ---------------------------------------------------------------------------
  if (inActivePlanning) {
    return {
      intent: 'ITINERARY_GENERATION',
      confidence: 'HIGH',
      reason: `Continuing active itinerary planning (pending question: ${state?.currentQuestion ?? 'in-progress'}).`,
      needsWebSearch: false,
      switchedTopicMidPlanning: false,
      locationScope,
      targetPlaceName: null,
      attractionFocus: 'general',
      explicitStyleOverride,
      budgetHint,
      ignoreMissingPreferences: false,
    };
  }

  // Post-itinerary general follow-up (keeps existing ai.test.ts follow-up handler behavior!)
  if (hasCompletedItinerary) {
    return {
      intent: 'ITINERARY_MODIFICATION',
      confidence: 'MEDIUM',
      reason: 'Follow-up message in a conversation with a completed itinerary.',
      needsWebSearch: false,
      switchedTopicMidPlanning: false,
      locationScope,
      targetPlaceName: null,
      attractionFocus: 'general',
      explicitStyleOverride,
      budgetHint,
      ignoreMissingPreferences: false,
    };
  }

  // ---------------------------------------------------------------------------
  // 13. Truly Ambiguous / Unclear Input vs General Travel Inquiry Fallback
  // ---------------------------------------------------------------------------
  if (prompt.length < 3 || /^[^a-zA-Z0-9]+$/.test(prompt)) {
    return {
      intent: 'CLARIFICATION_REQUIRED',
      confidence: 'HIGH',
      reason: 'Message is too short or ambiguous to classify.',
      needsWebSearch: false,
      switchedTopicMidPlanning: false,
      locationScope: null,
      targetPlaceName: null,
      attractionFocus: 'general',
      explicitStyleOverride: null,
      budgetHint: null,
      ignoreMissingPreferences: false,
    };
  }

  // Default for natural-language queries with no planning trigger: answer helpfully
  // as a general travel inquiry rather than trapping the user in the trip-planning wizard!
  const mentionsTravelContext =
    Boolean(locationScope) ||
    Boolean(explicitStyleOverride) ||
    /\b(travel|trip|flight|hotel|hostel|food|beach|island|temple|museum|mountain|city|country|vacation|holiday|passport|airport|train|bus)\b/i.test(
      lower,
    );

  if (mentionsTravelContext) {
    return {
      intent: 'GENERAL_TRAVEL_INQUIRY',
      confidence: 'MEDIUM',
      reason: 'General travel-related query without explicit itinerary planning request.',
      needsWebSearch: /\b(hours|open|visa|price|cost|ticket|current|latest|202\d)\b/i.test(
        lower,
      ),
      switchedTopicMidPlanning: false,
      locationScope,
      targetPlaceName: null,
      attractionFocus: 'general',
      explicitStyleOverride,
      budgetHint,
      ignoreMissingPreferences: false,
    };
  }

  return {
    intent: 'GENERAL_CONVERSATION',
    confidence: 'MEDIUM',
    reason: 'General conversational message.',
    needsWebSearch: false,
    switchedTopicMidPlanning: false,
    locationScope: null,
    targetPlaceName: null,
    attractionFocus: 'general',
    explicitStyleOverride: null,
    budgetHint: null,
    ignoreMissingPreferences: false,
  };
}
