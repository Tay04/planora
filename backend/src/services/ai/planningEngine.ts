import {
  COUNTRY_ONLY_NAMES,
  KNOWN_CITIES,
  detectCurrencyFromCountry,
  getCurrencyName,
  isSupportedCurrency,
} from '../currency/fxService.js';
import type { GeoapifyService } from '../geo/geoapify.js';
import {
  TRAVEL_INTEREST_CATEGORIES,
  createEmptyPlanningState,
  verifiedDateConfigSchema,
  type AiChatRequest,
  type AiPrefillHint,
  type TravelInterestCategory,
  type TravelPlanningState,
  type TravelTasteInput,
  type UiPromptAction,
} from './schemas.js';

export interface DestinationRecommendationIntent {
  mode: 'RECOMMEND' | 'SHOW_MORE';
  regionHint?: string;
}

export interface PlanningEvaluationResult {
  state: TravelPlanningState;
  isComplete: boolean;
  /** Prompt/clarification message when missing or invalid info prevents itinerary generation. */
  followUpMessage?: string;
  uiAction: UiPromptAction;
  suggestions: string[];
  currencyOptions: string[];
  /** AI pre-selected suggestion metadata derived from Profile Travel Preferences (requires Confirm). */
  prefillHint?: AiPrefillHint | null;
  /** Set when the user asks for city recommendations or is undecided on destination. */
  recommendationIntent?: DestinationRecommendationIntent;
  /** True when the itinerary is already generated and the user sent a follow-up question or tweak. */
  followUpIntent?: boolean;
  /** Informational note (e.g. "I'll use Japanese Yen (JPY) since you're travelling to Japan."). */
  inferredCurrencyNotice?: string;
}

const WORD_NUMBERS: Record<string, number> = {
  one: 1,
  a: 1,
  an: 1,
  two: 2,
  three: 3,
  four: 4,
  five: 5,
  six: 6,
  seven: 7,
  eight: 8,
  nine: 9,
  ten: 10,
  eleven: 11,
  twelve: 12,
  thirteen: 13,
  fourteen: 14,
  fifteen: 15,
  twenty: 20,
  thirty: 30,
};

const MONTH_MAP: Record<string, number> = {
  jan: 1,
  january: 1,
  feb: 2,
  february: 2,
  mar: 3,
  march: 3,
  apr: 4,
  april: 4,
  may: 5,
  jun: 6,
  june: 6,
  jul: 7,
  july: 7,
  aug: 8,
  august: 8,
  sep: 9,
  sept: 9,
  september: 9,
  oct: 10,
  october: 10,
  nov: 11,
  november: 11,
  dec: 12,
  december: 12,
};

function todayYmd(referenceNow = new Date()): string {
  const y = referenceNow.getUTCFullYear();
  const m = String(referenceNow.getUTCMonth() + 1).padStart(2, '0');
  const d = String(referenceNow.getUTCDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

function parseYmdUtc(ymd: string): Date | null {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(ymd);
  if (!match) return null;
  const y = Number(match[1]);
  const m = Number(match[2]);
  const d = Number(match[3]);
  const dt = new Date(Date.UTC(y, m - 1, d));
  if (
    dt.getUTCFullYear() !== y ||
    dt.getUTCMonth() !== m - 1 ||
    dt.getUTCDate() !== d
  ) {
    return null;
  }
  return dt;
}

function formatYmdUtc(dt: Date): string {
  const y = dt.getUTCFullYear();
  const m = String(dt.getUTCMonth() + 1).padStart(2, '0');
  const d = String(dt.getUTCDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function diffDaysInclusive(startYmd: string, endYmd: string): number {
  const s = parseYmdUtc(startYmd);
  const e = parseYmdUtc(endYmd);
  if (!s || !e) return -1;
  return Math.round((e.getTime() - s.getTime()) / 86400000) + 1;
}

function addDaysYmd(ymd: string, deltaDays: number): string | null {
  const dt = parseYmdUtc(ymd);
  if (!dt) return null;
  dt.setUTCDate(dt.getUTCDate() + deltaDays);
  return formatYmdUtc(dt);
}

/**
 * Deterministic Travel Information Extraction & Validation Engine.
 * Shared identically before BOTH Gemini and Groq so provider failover never
 * loses state or repeats already-validated questions.
 */
export async function evaluateTravelPlanningTurn(params: {
  request: AiChatRequest;
  userId: string;
  geoapify?: GeoapifyService;
  now?: Date;
}): Promise<PlanningEvaluationResult> {
  const now = params.now ?? new Date();
  const today = todayYmd(now);
  const text = params.request.prompt.trim();
  const lower = text.toLowerCase();

  // Start from persisted conversation state or clean empty state
  const state: TravelPlanningState = params.request.planningState
    ? {
        ...params.request.planningState,
        travelInterests: [...params.request.planningState.travelInterests],
        additionalPreferences: [...params.request.planningState.additionalPreferences],
        recommendedDestinations: [
          ...(params.request.planningState.recommendedDestinations ?? []),
        ],
        tripPreferences: params.request.planningState.tripPreferences
          ? {
              companions: [...params.request.planningState.tripPreferences.companions],
              interests: [...params.request.planningState.tripPreferences.interests],
              surprises: [...params.request.planningState.tripPreferences.surprises],
              avoidances: [...params.request.planningState.tripPreferences.avoidances],
              specialNeeds: [...params.request.planningState.tripPreferences.specialNeeds],
            }
          : null,
        missingFields: [...params.request.planningState.missingFields],
      }
    : createEmptyPlanningState(params.request.conversationId ?? '', params.userId);

  if (!state.conversationId && params.request.conversationId) {
    state.conversationId = params.request.conversationId;
  }
  if (!state.userId && params.userId) {
    state.userId = params.userId;
  }

  const previousQuestion = state.currentQuestion;
  const previousDestination = state.destination;
  const wasCompleted = state.generationStatus === 'COMPLETED';
  const validationErrors: string[] = [];
  let inferredCurrencyNotice: string | undefined;
  let stateMutated = false;

  // ---------------------------------------------------------------------------
  // 0. Handle explicit structured UI selections (Date Picker, Group Size, Chips, Destination Cards)
  // ---------------------------------------------------------------------------
  const sel = params.request.structuredSelection;
  let explicitRecommendationIntent: DestinationRecommendationIntent | undefined;

  if (sel) {
    if (sel.selectedDestination) {
      const sd = sel.selectedDestination;
      const formatted =
        sd.city.toLowerCase() === sd.country.toLowerCase() || !sd.country
          ? sd.city
          : `${sd.city}, ${sd.country}`;
      state.destination = formatted;
      state.destinationCity = sd.city;
      state.destinationCountry = sd.country || null;
      state.destinationPlaceId = sd.placeId ?? null;
      state.destinationLevel = 'CITY';
      state.pendingCountryOnly = null;
      if (sd.countryCode) state.countryCode = sd.countryCode.toUpperCase();
      if (typeof sd.lat === 'number' && Number.isFinite(sd.lat)) {
        state.destinationLat = sd.lat;
      }
      if (typeof sd.lng === 'number' && Number.isFinite(sd.lng)) {
        state.destinationLng = sd.lng;
      }
      const resolvedCur =
        (sd.destinationCurrency && isSupportedCurrency(sd.destinationCurrency)
          ? sd.destinationCurrency.toUpperCase()
          : null) ??
        detectCurrencyFromCountry(sd.countryCode || sd.country);
      if (resolvedCur) {
        state.destinationCurrency = resolvedCur;
      }
      stateMutated = true;
    }
    if (sel.travelDateMode) {
      if (sel.travelDateMode === 'FLEXIBLE_DURATION') {
        state.travelDateMode = 'FLEXIBLE_DURATION';
        state.startDate = null;
        state.endDate = null;
        state.pendingDurationConfirmation = null;
        stateMutated = true;
      } else if (sel.travelDateMode === 'SPECIFIC_DATES') {
        if (state.travelDateMode === 'FLEXIBLE_DURATION') {
          state.tripDuration = null;
        }
        state.travelDateMode = 'SPECIFIC_DATES';
        state.pendingDurationConfirmation = null;
        stateMutated = true;
      }
    }
    if (sel.startDate !== undefined && sel.endDate !== undefined && sel.startDate && sel.endDate) {
      const dateErr = _applySpecificDates(state, sel.startDate, sel.endDate, today);
      if (dateErr) validationErrors.push(dateErr);
      else stateMutated = true;
    } else if (sel.tripDuration !== undefined && state.travelDateMode !== 'SPECIFIC_DATES') {
      const durErr = _applyFlexibleDuration(state, sel.tripDuration);
      if (durErr) validationErrors.push(durErr);
      else stateMutated = true;
    }
    if (sel.adults !== undefined || sel.children !== undefined) {
      const a = Math.max(0, Math.round(sel.adults ?? 0));
      const c = Math.max(0, Math.round(sel.children ?? 0));
      if (a + c >= 1 && a + c <= 50) {
        state.adultsCount = a;
        state.childrenCount = c;
        if (sel.groupSize === undefined) {
          state.groupSize = a + c;
        }
        stateMutated = true;
      }
    }
    if (sel.groupSize !== undefined) {
      if (!Number.isInteger(sel.groupSize) || sel.groupSize < 1 || sel.groupSize > 50) {
        validationErrors.push('Group size must be a whole number of at least 1 traveller.');
      } else {
        state.groupSize = sel.groupSize;
        if (sel.adults === undefined && sel.children === undefined) {
          state.adultsCount = sel.groupSize;
          state.childrenCount = 0;
        }
        stateMutated = true;
      }
    }
    if (sel.companionLabel) {
      const existingPrefs = state.tripPreferences ?? {
        companions: [],
        interests: [],
        surprises: [],
        avoidances: [],
        specialNeeds: [],
      };
      state.tripPreferences = {
        ...existingPrefs,
        companions: [sel.companionLabel],
      };
      stateMutated = true;
    }
    if (sel.tripPreferences) {
      state.tripPreferences = {
        companions: [...sel.tripPreferences.companions],
        interests: [...sel.tripPreferences.interests],
        surprises: [...sel.tripPreferences.surprises],
        avoidances: [...sel.tripPreferences.avoidances],
        specialNeeds: [...sel.tripPreferences.specialNeeds],
      };
      if (
        sel.tripPreferencesConfirmed === true ||
        sel.travelInterests !== undefined ||
        sel.destinationAction === 'REFINE_PREFERENCES'
      ) {
        state.tripPreferencesConfirmed = true;
      }
      stateMutated = true;
    }
    if (sel.travelInterests && sel.travelInterests.length > 0) {
      state.travelInterests = Array.from(new Set(sel.travelInterests));
      stateMutated = true;
    }
    if (sel.budgetType) {
      state.budgetType = sel.budgetType;
      stateMutated = true;
    }
    if (sel.budgetCurrency && isSupportedCurrency(sel.budgetCurrency)) {
      state.budgetCurrency = sel.budgetCurrency.toUpperCase();
      state.budgetCurrencySource = 'USER_EXPLICIT';
      stateMutated = true;
    }
    if (sel.destinationAction === 'REFINE_PREFERENCES') {
      // If user clicked "Refine Preferences" to open the inline preference editor (no updated prefs yet)
      if (!sel.tripPreferences && !sel.travelInterests && !sel.regionPreference) {
        state.currentQuestion = 'refinePreferences';
        state.validationStatus = 'PENDING';
        state.generationStatus = 'WAITING_FOR_USER';
        const effectiveTaste = _effectiveTasteForPrefill(
          state.tripPreferences,
          params.request.travelTaste,
        );
        return {
          state,
          isComplete: false,
          followUpMessage:
            'Adjust your preferences for this trip below—your Profile preferences will stay unchanged—and tap Confirm to see updated city recommendations.',
          uiAction: 'REFINE_PREFERENCES_SELECTOR',
          suggestions: [],
          currencyOptions: [],
          prefillHint: _buildPrefillHint('refinePreferences', effectiveTaste),
        };
      }
      // User confirmed refined preferences -> trigger fresh recommendations!
      explicitRecommendationIntent = {
        mode: 'RECOMMEND',
        regionHint: sel.regionPreference?.trim() || state.pendingCountryOnly || undefined,
      };
    } else if (sel.destinationAction === 'SHOW_MORE') {
      explicitRecommendationIntent = {
        mode: 'SHOW_MORE',
        regionHint: sel.regionPreference?.trim() || state.pendingCountryOnly || undefined,
      };
    } else if (sel.destinationAction === 'RECOMMEND') {
      // Fresh recommendation request (e.g. after updating Profile -> Travel Preferences):
      // Clear stale trip-level preference overrides & previous exclusions while preserving
      // every already-collected trip field (dates, duration, group size, budget, etc.).
      state.tripPreferences = null;
      state.tripPreferencesConfirmed = false;
      state.recommendedDestinations = [];
      explicitRecommendationIntent = {
        mode: 'RECOMMEND',
        regionHint: sel.regionPreference?.trim() || state.pendingCountryOnly || undefined,
      };
    }
  }

  // ---------------------------------------------------------------------------
  // 1. Handle confirmation of pending "one month" -> 30 days question
  // ---------------------------------------------------------------------------
  if (state.pendingDurationConfirmation !== null) {
    if (/^(yes|yeah|yep|correct|confirm|sure|ok|okay|30\s*days?)\b/i.test(text)) {
      state.travelDateMode = 'FLEXIBLE_DURATION';
      state.startDate = null;
      state.endDate = null;
      state.tripDuration = state.pendingDurationConfirmation;
      state.pendingDurationConfirmation = null;
      stateMutated = true;
    } else if (/^(no|nope|nah)\b/i.test(text)) {
      state.pendingDurationConfirmation = null;
      state.currentQuestion = 'tripDuration';
      state.generationStatus = 'WAITING_FOR_USER';
      return {
        state,
        isComplete: false,
        followUpMessage: 'No problem. How many days would you like to spend on this trip (between 1 and 30 days)?',
        uiAction: 'FLEXIBLE_DURATION_SELECTOR',
        suggestions: ['5 days', '7 days', '14 days'],
        currencyOptions: [],
      };
    }
  }

  // ---------------------------------------------------------------------------
  // 1.5. Post-Itinerary Follow-Up Gate (when itinerary was ALREADY generated)
  // ---------------------------------------------------------------------------
  if (wasCompleted && !sel?.destinationAction && !sel?.selectedDestination) {
    const asksModifyBudgetOrInterests =
      /\b(?:modify|change|update|edit|adjust)\s+(?:my\s+)?(?:budget\s+or\s+interests|interests\s+or\s+budget|budget\s+and\s+interests)\b/i.test(
        lower,
      );
    const asksModifyBudgetOnly =
      /\b(?:modify|change|update|edit|increase|lower|reduce)\s+(?:my\s+)?budget\b/i.test(
        lower,
      ) && !/\d/.test(text);
    const asksModifyInterestsOnly =
      /\b(?:modify|change|update|edit)\s+(?:my\s+)?(?:travel\s+)?interests?\b/i.test(
        lower,
      );

    if (asksModifyBudgetOrInterests && !sel?.travelInterests) {
      state.currentQuestion = 'travelInterests';
      state.validationStatus = 'PENDING';
      state.generationStatus = 'WAITING_FOR_USER';
      const effectiveTaste = _effectiveTasteForPrefill(
        state.tripPreferences,
        params.request.travelTaste,
        state.tripPreferencesConfirmed,
      );
      return {
        state,
        isComplete: false,
        followUpMessage: `Your current plan for ${state.destination ?? 'your trip'} has a budget of ${state.budgetCurrency ?? ''} ${state.budgetAmount?.toLocaleString('en-US') ?? ''} and interests (${state.travelInterests.join(', ')}). Update your interests below and tap Confirm, or type a new budget with currency (for example, "MYR 6000").`,
        uiAction: 'TRAVEL_INTERESTS_SELECTOR',
        suggestions: [],
        currencyOptions: [],
        prefillHint: _buildPrefillHint('travelInterests', effectiveTaste),
      };
    }

    if (asksModifyBudgetOnly) {
      state.currentQuestion = 'budgetAmount';
      state.validationStatus = 'PENDING';
      state.generationStatus = 'WAITING_FOR_USER';
      return {
        state,
        isComplete: false,
        followUpMessage: `Your current budget for ${state.destination ?? 'this trip'} is ${state.budgetCurrency ?? ''} ${state.budgetAmount?.toLocaleString('en-US') ?? ''}. What new budget and currency would you like to use (for example, "MYR 6000" or "USD 1500")?`,
        uiAction: 'NONE',
        suggestions: [],
        currencyOptions: [],
      };
    }

    if (asksModifyInterestsOnly && !sel?.travelInterests) {
      state.currentQuestion = 'travelInterests';
      state.validationStatus = 'PENDING';
      state.generationStatus = 'WAITING_FOR_USER';
      const effectiveTaste = _effectiveTasteForPrefill(
        state.tripPreferences,
        params.request.travelTaste,
        state.tripPreferencesConfirmed,
      );
      return {
        state,
        isComplete: false,
        followUpMessage:
          'Update your travel interests or trip preferences below and tap Confirm to refresh your itinerary.',
        uiAction: 'TRAVEL_INTERESTS_SELECTOR',
        suggestions: [],
        currencyOptions: [],
        prefillHint: _buildPrefillHint('travelInterests', effectiveTaste),
      };
    }

    const hasExplicitStructuredEdit =
      Boolean(sel?.travelInterests?.length) ||
      Boolean(sel?.startDate) ||
      Boolean(sel?.tripDuration) ||
      Boolean(sel?.groupSize) ||
      Boolean(sel?.budgetCurrency) ||
      Boolean(sel?.budgetType);

    if (!hasExplicitStructuredEdit) {
      const typedBudgetEdit =
        /\b(?:budget(?:\s+to|\s+is|\s+of)?|increase\s+budget\s+to|change\s+budget\s+to)\s+/i.test(
          lower,
        ) && /\d/.test(text);
      if (!typedBudgetEdit) {
        return {
          state,
          isComplete: true,
          followUpIntent: true,
          uiAction: 'NONE',
          suggestions: [],
          currencyOptions: [],
        };
      }
    }
  }

  // ---------------------------------------------------------------------------
  // 2. Destination Recommendation Intent OR Destination Extraction
  // ---------------------------------------------------------------------------
  const detectedRecIntent =
    explicitRecommendationIntent ??
    (!sel?.selectedDestination
      ? _detectDestinationRecommendationIntent(text, lower, state, previousQuestion)
      : undefined);

  if (!sel?.selectedDestination) {
    const destResult = await _extractDestination(
      text,
      state,
      params.geoapify,
      previousQuestion,
      Boolean(detectedRecIntent),
    );
    if (destResult.error) {
      validationErrors.push(destResult.error);
    } else if (destResult.changed) {
      stateMutated = true;
    }
  }

  // If destination changed and currency was destination-inferred, re-infer currency automatically!
  if (
    state.destination &&
    previousDestination &&
    state.destination !== previousDestination &&
    state.destinationCurrency &&
    state.budgetCurrencySource === 'DESTINATION_INFERRED'
  ) {
    state.budgetCurrency = state.destinationCurrency;
    inferredCurrencyNotice = `Updated budget currency to ${getCurrencyName(state.destinationCurrency)} (${state.destinationCurrency}) for ${state.destination}.`;
  }

  // ---------------------------------------------------------------------------
  // 3. Travel Date Mode, Specific Dates & Flexible Duration Extraction
  // ---------------------------------------------------------------------------
  const dateOutcome = _extractDatesAndDuration(text, lower, state, today, previousQuestion);
  if (dateOutcome.error) {
    validationErrors.push(dateOutcome.error);
  } else if (dateOutcome.needsConfirmationMessage) {
    state.validationStatus = 'PENDING';
    state.generationStatus = 'WAITING_FOR_USER';
    state.currentQuestion = 'tripDuration';
    return {
      state,
      isComplete: false,
      followUpMessage: dateOutcome.needsConfirmationMessage,
      uiAction: 'FLEXIBLE_DURATION_SELECTOR',
      suggestions: ['Yes, 30 days', '14 days', '21 days'],
      currencyOptions: [],
    };
  } else if (dateOutcome.changed) {
    stateMutated = true;
  }

  // ---------------------------------------------------------------------------
  // 4. Group Size Extraction
  // ---------------------------------------------------------------------------
  const groupOutcome = _extractGroupSize(text, lower, state, previousQuestion);
  if (groupOutcome.error) {
    validationErrors.push(groupOutcome.error);
  } else if (groupOutcome.changed) {
    stateMutated = true;
  }

  // ---------------------------------------------------------------------------
  // 5. Budget Amount, Smart Currency & Budget Type Extraction
  // ---------------------------------------------------------------------------
  const budgetOutcome = _extractBudgetAndCurrency(text, lower, state, previousQuestion);
  if (budgetOutcome.error) {
    validationErrors.push(budgetOutcome.error);
  } else {
    if (budgetOutcome.changed) stateMutated = true;
    if (budgetOutcome.inferredNotice) {
      inferredCurrencyNotice = budgetOutcome.inferredNotice;
    }
  }

  // Never auto-assume budget currency when user only enters a bare amount (e.g., "5000" or "5k").
  // Currency must always be explicitly specified or confirmed before moving to the next step.

  // Solo traveler budget is unambiguously Per Person
  if (state.groupSize === 1 && !state.budgetType && state.budgetAmount !== null) {
    state.budgetType = 'PER_PERSON';
  }

  // ---------------------------------------------------------------------------
  // 6. Travel Interests (Exact 5 Fixed Categories) + Additional Preferences
  // ---------------------------------------------------------------------------
  const interestOutcome = _extractInterests(lower, state);
  if (interestOutcome.changed) {
    stateMutated = true;
  }

  // ---------------------------------------------------------------------------
  // 7. Handle Explicit Validation Errors Immediately (do not corrupt state)
  // ---------------------------------------------------------------------------
  if (validationErrors.length > 0) {
    state.validationStatus = 'INVALID';
    state.generationStatus = 'INVALID_INPUT';
    state.missingFields = computeMissingFields(state);
    return {
      state,
      isComplete: false,
      followUpMessage: validationErrors[0]!,
      uiAction: _uiActionForQuestion(state.currentQuestion),
      suggestions: _suggestionsForQuestion(state.currentQuestion, state),
      currencyOptions: _currencyOptionsForState(state),
      prefillHint: _buildPrefillHint(
        state.currentQuestion,
        _effectiveTasteForPrefill(
          state.tripPreferences,
          params.request.travelTaste,
          state.tripPreferencesConfirmed,
        ),
      ),
    };
  }

  // ---------------------------------------------------------------------------
  // 7.5. Destination Recommendation Short-Circuit (before demanding a city!)
  // ---------------------------------------------------------------------------
  if (detectedRecIntent && (!state.destination || explicitRecommendationIntent)) {
    // If user explicitly asked for recommendations even when destination wasn't chosen,
    // allow recommending immediately using all collected context + Profile Travel Preferences.
    state.missingFields = computeMissingFields(state);
    state.currentQuestion = 'destination';
    state.validationStatus = 'PENDING';
    state.generationStatus = 'SEARCHING_PLACES';
    return {
      state,
      isComplete: false,
      uiAction: 'DESTINATION_RECOMMENDATIONS',
      suggestions: [],
      currencyOptions: [],
      recommendationIntent: {
        mode: detectedRecIntent.mode,
        regionHint: detectedRecIntent.regionHint ?? state.pendingCountryOnly ?? undefined,
      },
    };
  }

  // ---------------------------------------------------------------------------
  // 8. Irrelevant Answer Detection (when waiting on a specific question & nothing matched)
  // ---------------------------------------------------------------------------
  if (previousQuestion && !stateMutated && !sel) {
    state.validationStatus = 'INVALID';
    state.generationStatus = 'INVALID_INPUT';
    state.missingFields = computeMissingFields(state);
    return {
      state,
      isComplete: false,
      followUpMessage: _irrelevantAnswerReply(previousQuestion, state),
      uiAction: _uiActionForQuestion(previousQuestion),
      suggestions: _suggestionsForQuestion(previousQuestion, state),
      currencyOptions: _currencyOptionsForState(state),
      prefillHint: _buildPrefillHint(
        previousQuestion,
        _effectiveTasteForPrefill(
          state.tripPreferences,
          params.request.travelTaste,
          state.tripPreferencesConfirmed,
        ),
      ),
    };
  }

  // ---------------------------------------------------------------------------
  // 9. Missing Information Detection & Conditional Date Schema Check
  // ---------------------------------------------------------------------------
  const missing = computeMissingFields(state);
  state.missingFields = missing;

  if (missing.length > 0) {
    const nextField = missing[0]!;
    state.currentQuestion = nextField;
    state.validationStatus = 'PENDING';
    state.generationStatus = 'WAITING_FOR_USER';

    const effectiveTaste = _effectiveTasteForPrefill(
      state.tripPreferences,
      params.request.travelTaste,
      state.tripPreferencesConfirmed,
    );
    const prefillHint = _buildPrefillHint(nextField, effectiveTaste);

    const question = _questionForMissingField(nextField, state, prefillHint);
    const message = inferredCurrencyNotice
      ? `${inferredCurrencyNotice} ${question}`
      : question;

    return {
      state,
      isComplete: false,
      followUpMessage: message,
      uiAction: _uiActionForQuestion(nextField),
      suggestions: _suggestionsForQuestion(nextField, state),
      currencyOptions: _currencyOptionsForState(state),
      prefillHint,
      inferredCurrencyNotice,
    };
  }

  // Final strict Discriminated Union check on Date Mode before allowing itinerary generation
  const dateCheck = verifiedDateConfigSchema.safeParse({
    travelDateMode: state.travelDateMode,
    startDate: state.travelDateMode === 'FLEXIBLE_DURATION' ? null : state.startDate,
    endDate: state.travelDateMode === 'FLEXIBLE_DURATION' ? null : state.endDate,
    tripDuration: state.tripDuration,
  });

  if (!dateCheck.success) {
    state.validationStatus = 'INVALID';
    state.generationStatus = 'INVALID_INPUT';
    state.currentQuestion =
      state.travelDateMode === 'SPECIFIC_DATES' ? 'specificDates' : 'tripDuration';
    return {
      state,
      isComplete: false,
      followUpMessage:
        dateCheck.error.issues[0]?.message ?? 'Please confirm your travel dates or duration (1–30 days).',
      uiAction: _uiActionForQuestion(state.currentQuestion),
      suggestions: _suggestionsForQuestion(state.currentQuestion, state),
      currencyOptions: [],
    };
  }

  state.currentQuestion = null;
  state.validationStatus = 'VALID';
  state.generationStatus = 'COLLECTING_INFORMATION';

  return {
    state,
    isComplete: true,
    uiAction: 'NONE',
    suggestions: [],
    currencyOptions: [],
    inferredCurrencyNotice,
  };
}

export function computeMissingFields(state: TravelPlanningState): string[] {
  const missing: string[] = [];

  if (!state.destination) {
    missing.push(state.pendingCountryOnly ? 'destinationCity' : 'destination');
  }

  if (!state.travelDateMode) {
    missing.push('travelDateMode');
  } else if (state.travelDateMode === 'SPECIFIC_DATES') {
    if (!state.startDate || !state.endDate || !state.tripDuration) {
      missing.push('specificDates');
    }
  } else if (state.travelDateMode === 'FLEXIBLE_DURATION') {
    if (!state.tripDuration) {
      missing.push('tripDuration');
    }
  }

  if (!state.groupSize) {
    missing.push('groupSize');
  }

  if (state.budgetAmount === null) {
    missing.push('budgetAmount');
  } else if (
    state.budgetCurrencySource === 'AMBIGUOUS_PENDING' ||
    !state.budgetCurrency
  ) {
    missing.push('budgetCurrency');
  } else if (!state.budgetType && (state.groupSize ?? 0) > 1) {
    missing.push('budgetType');
  }

  if (state.travelInterests.length === 0) {
    missing.push('travelInterests');
  }

  return missing;
}

// =============================================================================
// Internal Extractors & Validators
// =============================================================================

async function _extractDestination(
  text: string,
  state: TravelPlanningState,
  geoapify: GeoapifyService | undefined,
  previousQuestion: string | null,
  isRecommendationQuery = false,
): Promise<{ changed: boolean; error?: string }> {
  const lower = text.toLowerCase();
  const askingDest =
    previousQuestion === 'destination' || previousQuestion === 'destinationCity';
  const hasConfirmedCity =
    Boolean(state.destination) &&
    (state.destinationLevel === 'CITY' || state.pendingCountryOnly == null);

  // Never let non-destination answers (dates, budget, travellers, preferences) overwrite
  // an already-confirmed city unless the user explicitly asks to change/switch destination.
  const explicitDestinationChange =
    /\b(?:change\s+destination|switch\s+destination|instead\s+(?:visit|go\s+to)|plan\s+(?:a\s+)?(?:new\s+)?trip\s+to)\b/i.test(
      lower,
    );
  if (hasConfirmedCity && !askingDest && !explicitDestinationChange && !isRecommendationQuery) {
    // Still allow explicit known city if user explicitly says "trip to <OtherCity>"
    const explicitOtherCity =
      /\b(?:visit|go\s+to|going\s+to|travel(?:ling|ing)?\s+to|trip\s+to|fly(?:ing)?\s+to)\s+([A-Za-z][A-Za-z\s'-]{1,40})/i.exec(
        text,
      );
    if (!explicitOtherCity) {
      return { changed: false };
    }
  }

  // 1. Check known cities first (longest name match first so "kuala lumpur" beats shorter tokens)
  if (!isRecommendationQuery) {
    const cityKeys = Object.keys(KNOWN_CITIES).sort((a, b) => b.length - a.length);
    for (const key of cityKeys) {
      const regex = new RegExp(`\\b${_escapeRegex(key)}\\b`, 'i');
      if (regex.test(lower)) {
        const info = KNOWN_CITIES[key]!;
        const formatted =
          info.city.toLowerCase() === info.country.toLowerCase()
            ? info.city
            : `${info.city}, ${info.country}`;
        const changed = state.destination !== formatted;
        state.destination = formatted;
        state.destinationCity = info.city;
        state.destinationCountry = info.country;
        state.destinationLevel = 'CITY';
        state.pendingCountryOnly = null;
        state.countryCode = info.countryCode;
        state.destinationCurrency = info.currency;
        if (changed) {
          state.destinationLat = null;
          state.destinationLng = null;
          state.destinationPlaceId = null;
        }
        return { changed };
      }
    }
  }

  // 1.5. Check explicit "<City>, <Country>" pattern BEFORE country-only fallback!
  // Prevents cities outside KNOWN_CITIES (e.g., "Ipoh, Malaysia", "Sandakan, Malaysia", "Da Lat, Vietnam")
  // from being misclassified as country-only "Malaysia" / "Japan" / "Vietnam".
  const countryKeys = Object.keys(COUNTRY_ONLY_NAMES).sort((a, b) => b.length - a.length);
  if (!isRecommendationQuery) {
    for (const countryKey of countryKeys) {
      const cityCommaCountryRegex = new RegExp(
        `([A-Za-z][A-Za-z\\s'-]{1,50})\\s*,\\s*${_escapeRegex(countryKey)}\\b`,
        'i',
      );
      const commaMatch = cityCommaCountryRegex.exec(text.trim());
      if (commaMatch?.[1]) {
        const beforeComma = commaMatch[1].trim();
        // Extract only the city portion after any leading conversational phrase
        const afterVerb = beforeComma.replace(
          /^.*\b(?:visit|go\s+to|going\s+to|travel(?:ling|ing)?\s+to|trip\s+to|heading\s+to|fly(?:ing)?\s+to|plan\s+(?:a\s+)?trip\s+to|in|choose|select|pick)\s+/i,
          '',
        );
        const rawCity = afterVerb
          .replace(/^(?:a|an|the|my|our|to|in|for)\s+/i, '')
          .trim();
        const info = COUNTRY_ONLY_NAMES[countryKey]!;
        if (
          rawCity.length >= 2 &&
          rawCity.length <= 40 &&
          rawCity.toLowerCase() !== countryKey &&
          !/^(tomorrow|today|yesterday|next week|yes|no|solo|food|culture|flexible|specific|\d+(\s*days?)?)$/i.test(
            rawCity,
          )
        ) {
          const titledCity = _toTitleCase(rawCity);
          const formatted = `${titledCity}, ${info.country}`;
          state.destination = formatted;
          state.destinationCity = titledCity;
          state.destinationCountry = info.country;
          state.destinationLevel = 'CITY';
          state.pendingCountryOnly = null;
          state.countryCode = info.countryCode;
          state.destinationCurrency = detectCurrencyFromCountry(info.countryCode);

          // Opportunistically ground exact lat/lng/placeId via Geoapify without ever downgrading to country-only
          if (geoapify) {
            try {
              const search = await geoapify.searchPlaces({ query: formatted, limit: 1 });
              const top = search.data[0];
              if (top) {
                state.destinationLat = top.lat;
                state.destinationLng = top.lng;
                state.destinationPlaceId = top.placeId ?? null;
                if (top.city && top.city.trim().length >= 2) {
                  state.destinationCity = top.city.trim();
                  state.destination = `${top.city.trim()}, ${info.country}`;
                }
              }
            } catch {
              // Keep parsed "<City>, <Country>" cleanly
            }
          }
          return { changed: true };
        }
      }
    }
  }

  // 2. Check country-only mention (ONLY when no city was matched and no city is already confirmed)
  for (const key of countryKeys) {
    const regex = new RegExp(`\\b${_escapeRegex(key)}\\b`, 'i');
    if (regex.test(lower)) {
      const info = COUNTRY_ONLY_NAMES[key]!;
      if ((!state.destination && !hasConfirmedCity) || previousQuestion === 'destination' || isRecommendationQuery) {
        if (!hasConfirmedCity || previousQuestion === 'destination' || isRecommendationQuery) {
          state.pendingCountryOnly = info.country;
          state.destinationCountry = info.country;
          if (!state.destination) {
            state.destinationLevel = 'COUNTRY';
          }
          state.countryCode = info.countryCode;
          state.destinationCurrency = detectCurrencyFromCountry(info.countryCode);
          return { changed: true };
        }
      }
    }
  }

  // When user is asking for destination recommendations, do not attempt Geoapify lookup on conversational text
  if (isRecommendationQuery) {
    return { changed: false };
  }

  // 3. Explicit destination phrase or direct answer to destination / destinationCity question
  const explicitMatch =
    /(?:visit|go to|going to|travel(?:ling|ing)? to|trip to|heading to|fly(?:ing)? to|in)\s+([A-Za-z][A-Za-z\s'-]{1,40})(?=\s+(?:from|for|with|on|in|next|this|my|budget|\d)|[.,!?]|$)/i.exec(
      text,
    );

  const candidateRaw = explicitMatch?.[1]?.trim() || (askingDest ? text.replace(/[.!?]+$/, '').trim() : '');
  if (!candidateRaw || candidateRaw.length < 2) {
    return { changed: false };
  }

  // Reject obvious non-destination words when answering destination prompt
  if (
    /^(tomorrow|today|yesterday|next week|yes|no|solo|food|culture|flexible|specific|\d+(\s*days?)?)$/i.test(
      candidateRaw,
    )
  ) {
    return { changed: false };
  }

  // Verify via Geoapify when available
  const query = state.pendingCountryOnly
    ? `${candidateRaw}, ${state.pendingCountryOnly}`
    : candidateRaw;

  if (geoapify) {
    try {
      const search = await geoapify.searchPlaces({ query, limit: 1 });
      const top = search.data[0];
      if (top) {
        const city = top.city || top.title || candidateRaw;
        const country = top.country || state.pendingCountryOnly || '';
        const formatted = country && !city.toLowerCase().includes(country.toLowerCase())
          ? `${city}, ${country}`
          : city;
        state.destination = formatted;
        state.destinationCity = city;
        state.destinationCountry = country || null;
        state.destinationPlaceId = top.placeId ?? null;
        state.destinationLevel = 'CITY';
        state.pendingCountryOnly = null;
        state.destinationLat = top.lat;
        state.destinationLng = top.lng;
        const detectedCur = detectCurrencyFromCountry(country);
        if (detectedCur) state.destinationCurrency = detectedCur;
        return { changed: true };
      }
      if (askingDest) {
        // Only reject as unrecognized if Geoapify is configured and actively returned 0 matches
        if (search.provider === 'geoapify') {
          return {
            changed: false,
            error: `I couldn't recognize "${candidateRaw}" as a travel destination. Could you check the spelling or provide a city and country (for example, "Tokyo, Japan")?`,
          };
        }
      }
    } catch {
      // Fall through cleanly if Geoapify is temporarily unavailable
    }
  }

  // If answering city inside a known country without Geoapify configured (e.g. "Nara" in Japan)
  if (state.pendingCountryOnly && askingDest && /^[A-Za-z][A-Za-z\s'-]{1,35}$/.test(candidateRaw)) {
    const titled = _toTitleCase(candidateRaw);
    state.destination = `${titled}, ${state.pendingCountryOnly}`;
    state.destinationCity = titled;
    state.destinationCountry = state.pendingCountryOnly;
    state.destinationLevel = 'CITY';
    state.pendingCountryOnly = null;
    return { changed: true };
  }

  return { changed: false };
}

function _extractDatesAndDuration(
  text: string,
  lower: string,
  state: TravelPlanningState,
  today: string,
  previousQuestion: string | null,
): { changed: boolean; error?: string; needsConfirmationMessage?: string } {
  let changed = false;

  // Capture optional rough travel period (e.g., "next April", "in December", "this autumn") without inventing exact dates
  const periodMatch =
    /\b((?:next|this)\s+(?:january|february|march|april|may|june|july|august|september|october|november|december|spring|summer|autumn|fall|winter)|in\s+(?:january|february|march|april|may|june|july|august|september|october|november|december))\b/i.exec(
      text,
    );
  if (periodMatch && !/\d{1,2}\s+(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)/i.test(text)) {
    state.preferredTravelPeriod = periodMatch[1]!.trim();
    changed = true;
  }

  // Explicit mode switches via natural language
  if (/\bflexible(?:\s+duration|\s+dates?)?\b/i.test(lower) || /\bhaven'?t decided on (?:the )?dates?\b/i.test(lower)) {
    state.travelDateMode = 'FLEXIBLE_DURATION';
    state.startDate = null;
    state.endDate = null;
    changed = true;
  } else if (/\bspecific\s+dates?\b/i.test(lower)) {
    if (state.travelDateMode === 'FLEXIBLE_DURATION') {
      state.tripDuration = null;
    }
    state.travelDateMode = 'SPECIFIC_DATES';
    changed = true;
  }

  // 1. Check Specific Date Range first (ISO or Month-Name formats)
  const parsedRange = _parseDateRangeFromText(text, today);
  if (parsedRange.error) {
    return { changed: false, error: parsedRange.error };
  }
  if (parsedRange.startDate && parsedRange.endDate) {
    const err = _applySpecificDates(state, parsedRange.startDate, parsedRange.endDate, today);
    if (err) return { changed: false, error: err };
    return { changed: true };
  }

  // 2. Check "one month" / "a month" -> must ask user to confirm 30 days (never silently assume!)
  if (/\b(?:one|a|1)\s+month\b/i.test(lower)) {
    state.pendingDurationConfirmation = 30;
    return {
      changed: false,
      needsConfirmationMessage:
        'When you say "one month", do you mean 30 days? Our trips support up to 30 days.',
    };
  }

  // 3. Check invalid numeric duration inputs FIRST (negative, zero, decimal, > 30)
  const invalidDecimalMatch = /(-?\d+\.\d+)\s*(?:days?|nights?)/i.exec(lower);
  if (invalidDecimalMatch) {
    state.currentQuestion = 'tripDuration';
    return {
      changed: false,
      error: 'Please enter a whole number of days between 1 and 30 (decimals like 2.5 days are not supported).',
    };
  }
  const negativeOrZeroMatch = /(?<!\d)(-\d+|0)\s*(?:days?|day-trip)/i.exec(lower);
  if (negativeOrZeroMatch) {
    state.currentQuestion = 'tripDuration';
    return {
      changed: false,
      error: 'Please choose a trip duration between 1 and 30 days.',
    };
  }
  if (previousQuestion === 'tripDuration') {
    const bareNum = /^(-?\d+(?:\.\d+)?)$/.exec(text.trim());
    if (bareNum) {
      const val = Number(bareNum[1]);
      if (!Number.isInteger(val)) {
        return {
          changed: false,
          error: 'Please enter a whole number of days between 1 and 30.',
        };
      }
      if (val < 1 || val > 30) {
        return {
          changed: false,
          error: 'Please choose a trip duration between 1 and 30 days.',
        };
      }
      const err = _applyFlexibleDuration(state, val);
      return err ? { changed: false, error: err } : { changed: true };
    }
  }

  // 4. Parse valid duration expressions ("5 days", "7-day trip", "two weeks", "1 week")
  const durationVal = _parseDurationDays(lower);
  if (durationVal !== null) {
    if (durationVal < 1 || durationVal > 30) {
      state.currentQuestion = 'tripDuration';
      return {
        changed: false,
        error: 'Please choose a trip duration between 1 and 30 days.',
      };
    }

    // If user gave a single start date OR single end date alongside duration, compute the missing date!
    if (parsedRange.singleStartDate) {
      const computedEnd = addDaysYmd(parsedRange.singleStartDate, durationVal - 1);
      if (computedEnd) {
        const err = _applySpecificDates(state, parsedRange.singleStartDate, computedEnd, today);
        return err ? { changed: false, error: err } : { changed: true };
      }
    }
    if (parsedRange.singleEndDate) {
      const computedStart = addDaysYmd(parsedRange.singleEndDate, -(durationVal - 1));
      if (computedStart) {
        const err = _applySpecificDates(state, computedStart, parsedRange.singleEndDate, today);
        return err ? { changed: false, error: err } : { changed: true };
      }
    }
    if (state.travelDateMode === 'SPECIFIC_DATES' && state.startDate && !state.endDate) {
      const computedEnd = addDaysYmd(state.startDate, durationVal - 1);
      if (computedEnd) {
        const err = _applySpecificDates(state, state.startDate, computedEnd, today);
        return err ? { changed: false, error: err } : { changed: true };
      }
    }

    const err = _applyFlexibleDuration(state, durationVal);
    return err ? { changed: false, error: err } : { changed: true };
  }

  // 5. Single start date without end date or duration -> save startDate & ask for End Date or Duration
  if (parsedRange.singleStartDate) {
    if (parsedRange.singleStartDate < today) {
      state.currentQuestion = 'specificDates';
      return {
        changed: false,
        error: 'The start date cannot be earlier than today. Please choose a current or future start date.',
      };
    }
    state.travelDateMode = 'SPECIFIC_DATES';
    state.startDate = parsedRange.singleStartDate;
    state.endDate = null;
    state.tripDuration = null;
    return { changed: true };
  }

  return { changed };
}

function _applySpecificDates(
  state: TravelPlanningState,
  startYmd: string,
  endYmd: string,
  today: string,
): string | null {
  if (!parseYmdUtc(startYmd) || !parseYmdUtc(endYmd)) {
    state.currentQuestion = 'specificDates';
    return 'One of those travel dates is invalid. Please provide a valid start and end date.';
  }
  if (startYmd < today) {
    state.currentQuestion = 'specificDates';
    return 'Your start date cannot be in the past. Please choose today or a future date.';
  }
  if (endYmd < startYmd) {
    state.currentQuestion = 'specificDates';
    return 'Your end date cannot be earlier than your start date. Please select a valid date range.';
  }
  const days = diffDaysInclusive(startYmd, endYmd);
  if (days < 1 || days > 30) {
    state.currentQuestion = 'specificDates';
    return `That date range is ${days} days long. Please select a trip between 1 and 30 days.`;
  }
  state.travelDateMode = 'SPECIFIC_DATES';
  state.startDate = startYmd;
  state.endDate = endYmd;
  state.tripDuration = days;
  state.pendingDurationConfirmation = null;
  return null;
}

function _applyFlexibleDuration(
  state: TravelPlanningState,
  days: number,
): string | null {
  if (!Number.isInteger(days) || days < 1 || days > 30) {
    state.currentQuestion = 'tripDuration';
    return 'Please choose a trip duration between 1 and 30 days.';
  }
  state.travelDateMode = 'FLEXIBLE_DURATION';
  state.startDate = null;
  state.endDate = null;
  state.tripDuration = days;
  state.pendingDurationConfirmation = null;
  return null;
}

function _parseDurationDays(lower: string): number | null {
  // Weeks ("two weeks", "2 weeks", "a week", "1 week")
  const weekMatch = /\b(\d+|one|two|three|four|a|an)\s*[-]?\s*weeks?\b/i.exec(lower);
  if (weekMatch) {
    const raw = weekMatch[1]!.toLowerCase();
    const n = WORD_NUMBERS[raw] ?? Number(raw);
    if (Number.isFinite(n)) return Math.round(n * 7);
  }

  // Days ("5 days", "7-day", "1 day", "five days")
  const dayMatch = /\b(\d+|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|twenty|thirty)\s*[-]?\s*days?\b/i.exec(
    lower,
  );
  if (dayMatch) {
    const raw = dayMatch[1]!.toLowerCase();
    const n = WORD_NUMBERS[raw] ?? Number(raw);
    if (Number.isFinite(n)) return n;
  }

  return null;
}

function _parseDateRangeFromText(
  text: string,
  today: string,
): {
  startDate?: string;
  endDate?: string;
  singleStartDate?: string;
  singleEndDate?: string;
  error?: string;
} {
  const currentYear = Number(today.slice(0, 4));

  // Pattern A: Two ISO dates ("2027-01-15 to 2027-01-20")
  const isoMatches = Array.from(text.matchAll(/\b(\d{4}-\d{2}-\d{2})\b/g)).map((m) => m[1]!);
  if (isoMatches.length >= 2) {
    return { startDate: isoMatches[0], endDate: isoMatches[1] };
  }
  if (isoMatches.length === 1) {
    if (/\b(?:ending|until|till|to)\s+\d{4}-\d{2}-\d{2}/i.test(text)) {
      return { singleEndDate: isoMatches[0] };
    }
    return { singleStartDate: isoMatches[0] };
  }

  // Pattern B: Natural English date range:
  // "15 January to 20 January 2027" | "Jan 15 to Jan 20, 2027" | "15 Jan 2027 - 20 Jan 2027" | "January 15 - 20, 2027"
  const monthNames = Object.keys(MONTH_MAP).join('|');
  const dmyRange = new RegExp(
    `\\b(\\d{1,2})\\s+(${monthNames})(?:\\s+(\\d{4}))?\\s*(?:to|-|–|until)\\s*(\\d{1,2})\\s+(${monthNames})(?:[,\\s]+(\\d{4}))?\\b`,
    'i',
  ).exec(text);
  if (dmyRange) {
    const d1 = Number(dmyRange[1]);
    const m1 = MONTH_MAP[dmyRange[2]!.toLowerCase()]!;
    const y2 = dmyRange[6] ? Number(dmyRange[6]) : dmyRange[3] ? Number(dmyRange[3]) : currentYear;
    const y1 = dmyRange[3] ? Number(dmyRange[3]) : y2;
    const d2 = Number(dmyRange[4]);
    const m2 = MONTH_MAP[dmyRange[5]!.toLowerCase()]!;
    return {
      startDate: _buildYmd(y1, m1, d1),
      endDate: _buildYmd(y2, m2, d2),
    };
  }

  const mdyRange = new RegExp(
    `\\b(${monthNames})\\s+(\\d{1,2})(?:[,\\s]+(\\d{4}))?\\s*(?:to|-|–|until)\\s*(?:(${monthNames})\\s+)?(\\d{1,2})(?:[,\\s]+(\\d{4}))?\\b`,
    'i',
  ).exec(text);
  if (mdyRange) {
    const m1 = MONTH_MAP[mdyRange[1]!.toLowerCase()]!;
    const d1 = Number(mdyRange[2]);
    const m2 = mdyRange[4] ? MONTH_MAP[mdyRange[4].toLowerCase()]! : m1;
    const d2 = Number(mdyRange[5]);
    const y2 = mdyRange[6] ? Number(mdyRange[6]) : mdyRange[3] ? Number(mdyRange[3]) : currentYear;
    const y1 = mdyRange[3] ? Number(mdyRange[3]) : y2;
    return {
      startDate: _buildYmd(y1, m1, d1),
      endDate: _buildYmd(y2, m2, d2),
    };
  }

  // Single natural date ("15 January 2027" or "January 15, 2027")
  const singleDmy = new RegExp(`\\b(\\d{1,2})\\s+(${monthNames})(?:[,\\s]+(\\d{4}))?\\b`, 'i').exec(text);
  if (singleDmy) {
    const d = Number(singleDmy[1]);
    const m = MONTH_MAP[singleDmy[2]!.toLowerCase()]!;
    const y = singleDmy[3] ? Number(singleDmy[3]) : currentYear;
    const ymd = _buildYmd(y, m, d);
    if (/\b(?:ending|until|till)\s+/i.test(text)) {
      return { singleEndDate: ymd };
    }
    return { singleStartDate: ymd };
  }

  const singleMdy = new RegExp(`\\b(${monthNames})\\s+(\\d{1,2})(?:[,\\s]+(\\d{4}))?\\b`, 'i').exec(text);
  if (singleMdy) {
    const m = MONTH_MAP[singleMdy[1]!.toLowerCase()]!;
    const d = Number(singleMdy[2]);
    const y = singleMdy[3] ? Number(singleMdy[3]) : currentYear;
    const ymd = _buildYmd(y, m, d);
    if (/\b(?:ending|until|till)\s+/i.test(text)) {
      return { singleEndDate: ymd };
    }
    return { singleStartDate: ymd };
  }

  return {};
}

function _buildYmd(y: number, m: number, d: number): string {
  return `${y}-${String(m).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
}

function _extractGroupSize(
  text: string,
  lower: string,
  state: TravelPlanningState,
  previousQuestion: string | null,
): { changed: boolean; error?: string } {
  // Invalid negative / zero traveller count
  const invalidGroup = /(?<!\d)(-\d+|0)\s*(?:people|persons?|travell?ers?|friends?|adults?|guests?)/i.exec(
    lower,
  );
  if (invalidGroup) {
    state.currentQuestion = 'groupSize';
    return {
      changed: false,
      error: 'Group size must be a whole number of at least 1 traveller.',
    };
  }

  // Solo
  if (/\b(solo|just me|by myself|alone|only me)\b/i.test(lower)) {
    const changed =
      state.groupSize !== 1 || state.adultsCount !== 1 || state.childrenCount !== 0;
    state.groupSize = 1;
    state.adultsCount = 1;
    state.childrenCount = 0;
    return { changed };
  }

  // Explicit adults + children breakdown (e.g., "2 adults and 2 children", "2 adults, 1 kid")
  const adultChildMatch =
    /\b(\d+|one|two|three|four|five|six|seven|eight|nine|ten)\s*adults?\b[\s,&+]*(?:and\s+)?(\d+|one|two|three|four|five|six|seven|eight|nine|ten)\s*(?:children|child|kids?)\b/i.exec(
      lower,
    );
  if (adultChildMatch) {
    const aRaw = adultChildMatch[1]!.toLowerCase();
    const cRaw = adultChildMatch[2]!.toLowerCase();
    const adults = WORD_NUMBERS[aRaw] ?? Number(aRaw);
    const children = WORD_NUMBERS[cRaw] ?? Number(cRaw);
    const total = adults + children;
    if (Number.isInteger(adults) && Number.isInteger(children) && total >= 1 && total <= 50) {
      const changed =
        state.groupSize !== total ||
        state.adultsCount !== adults ||
        state.childrenCount !== children;
      state.groupSize = total;
      state.adultsCount = adults;
      state.childrenCount = children;
      return { changed };
    }
  }

  // Couple / Me and my boyfriend/girlfriend/partner/spouse/wife/husband
  if (
    /\b(?:just\s+)?(?:me\s+and\s+(?:my\s+)?|with\s+my\s+)(?:boyfriend|girlfriend|partner|husband|wife|spouse|fiance|fiancee|best\s+friend)\b/i.test(
      lower,
    ) ||
    /\b(?:a\s+)?couple\b/i.test(lower)
  ) {
    const changed = state.groupSize !== 2;
    state.groupSize = 2;
    return { changed };
  }

  // "me and 3 friends" / "with 3 friends" / "me and two friends" -> N + 1
  const withFriends =
    /\b(?:me\s+and|with)\s+(\d+|one|two|three|four|five|six|seven|eight|nine|ten)\s+(?:other\s+)?(?:friends?|companions?|colleagues?|buddies|family\s+members?|people|others)\b/i.exec(
      lower,
    );
  if (withFriends) {
    const raw = withFriends[1]!.toLowerCase();
    const extra = WORD_NUMBERS[raw] ?? Number(raw);
    if (Number.isInteger(extra) && extra >= 1) {
      const total = extra + 1;
      const changed = state.groupSize !== total;
      state.groupSize = total;
      return { changed };
    }
  }

  // "my family of 5" / "group of 4" / "4 travellers" / "4 people"
  const explicitTotal =
    /\b(?:family\s+of|group\s+of|party\s+of)\s+(\d+|one|two|three|four|five|six|seven|eight|nine|ten)\b/i.exec(
      lower,
    ) ||
    /\b(\d+|one|two|three|four|five|six|seven|eight|nine|ten)\s*(?:travell?ers?|people|persons?|adults?|of\s+us)\b/i.exec(
      lower,
    );
  if (explicitTotal) {
    const raw = explicitTotal[1]!.toLowerCase();
    const total = WORD_NUMBERS[raw] ?? Number(raw);
    if (Number.isInteger(total) && total >= 1 && total <= 50) {
      const changed = state.groupSize !== total;
      state.groupSize = total;
      return { changed };
    }
  }

  // Bare number ONLY when we specifically asked for groupSize
  if (previousQuestion === 'groupSize') {
    const bare = /^(-?\d+(?:\.\d+)?)$/.exec(text.trim());
    if (bare) {
      const n = Number(bare[1]);
      if (!Number.isInteger(n) || n < 1 || n > 50) {
        return {
          changed: false,
          error: 'Group size must be a whole number of at least 1 traveller.',
        };
      }
      state.groupSize = n;
      return { changed: true };
    }
  }

  return { changed: false };
}

function _extractBudgetAndCurrency(
  text: string,
  lower: string,
  state: TravelPlanningState,
  previousQuestion: string | null,
): { changed: boolean; error?: string; inferredNotice?: string } {
  let changed = false;
  let inferredNotice: string | undefined;

  // 1. Budget type detection (natural-language synonyms + case-insensitive)
  const perPersonPattern =
    /\b(?:per\s*(?:person|pax|travell?er|head|guest)|\/(?:person|pax|head)|each|pp|individually|a\s+person|for\s+each(?:\s+person)?)\b|每人|一位|一个人/i;
  const totalGroupPattern =
    /\b(?:whole\s+group|total(?:\s+group)?|altogether|all\s+together|in\s+total|grand\s+total|combined|group\s+budget|for\s+(?:(?:a|the|our|my)\s+)?(?:whole\s+)?group|for\s+(?:everyone|all(?:\s+of\s+us)?|us(?:\s+all)?|the\s+(?:whole\s+)?(?:family|team|trip|party)))\b|总共|一共|全团|大家一起/i;

  if (perPersonPattern.test(lower)) {
    if (state.budgetType !== 'PER_PERSON') {
      state.budgetType = 'PER_PERSON';
      changed = true;
    }
  } else if (totalGroupPattern.test(lower)) {
    if (state.budgetType !== 'TOTAL_GROUP') {
      state.budgetType = 'TOTAL_GROUP';
      changed = true;
    }
  }

  // 2. Direct answer when confirming ambiguous or unset currency (e.g. "SGD", "USD", "JPY", "RM")
  if (previousQuestion === 'budgetCurrency') {
    const codeMatch = /\b(USD|MYR|SGD|JPY|KRW|THB|EUR|GBP|AUD|NZD|CAD|CHF|CNY|HKD|TWD|IDR|VND|PHP|INR|AED|TRY)\b/i.exec(
      text,
    );
    if (codeMatch) {
      state.budgetCurrency = codeMatch[1]!.toUpperCase();
      state.budgetCurrencySource = 'USER_EXPLICIT';
      return { changed: true };
    }
    if (/\brm\b|ringgit/i.test(lower)) {
      state.budgetCurrency = 'MYR';
      state.budgetCurrencySource = 'USER_EXPLICIT';
      return { changed: true };
    }
    if (/\byen\b/i.test(lower)) {
      state.budgetCurrency = 'JPY';
      state.budgetCurrencySource = 'USER_EXPLICIT';
      return { changed: true };
    }
  }

  // 3. Reject explicit negative budget ("budget is -500", "-1000", "RM -200", "-3k for group")
  if (
    /(?:budget\s*(?:is|of|:)?\s*|rm|usd|myr|sgd|jpy|eur|gbp|[$€£¥₩฿])\s*-\d+/i.test(text) ||
    (previousQuestion === 'budgetAmount' && /(?:^|\s)-\d/.test(text.trim()))
  ) {
    state.currentQuestion = 'budgetAmount';
    return {
      changed: false,
      error: 'Your budget must be a positive amount greater than 0. Please enter a valid travel budget.',
    };
  }

  // 4. Parse explicit prefixed/suffixed currency + amount
  //    Supports abbreviations like "RM3k", "SGD 2.5k", "Around RM5k total", "US$2k", "5000 THB"
  const explicitPrefix =
    /\b(RM|MYR|SGD|USD|JPY|KRW|THB|EUR|GBP|AUD|NZD|CAD|CHF|CNY|HKD|TWD|IDR|VND|PHP|INR|AED|TRY|US\$|S\$|A\$|C\$|HK\$|NT\$|NZ\$)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s*(k)?\b/i.exec(
      text,
    );
  const symbolPrefix = /([€£¥₩฿₱₹])\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s*(k)?\b/i.exec(text);
  const suffixCode =
    /\b([0-9][0-9,]*(?:\.[0-9]+)?)\s*(k)?\s*(MYR|RM|SGD|USD|JPY|KRW|THB|EUR|GBP|AUD|NZD|CAD|CHF|CNY|HKD|TWD|IDR|VND|PHP|INR|AED|TRY|yen|ringgit|baht|won|euros?|pounds?)\b/i.exec(
      text,
    );
  const ambiguousDollar = /(?<![A-Za-z])\$([0-9][0-9,]*(?:\.[0-9]+)?)\s*(k)?\b/i.exec(text);

  let amount: number | null = null;
  let explicitCurrency: string | null = null;
  let ambiguousDollarHit = false;

  if (explicitPrefix) {
    explicitCurrency = _normalizeCurrencyToken(explicitPrefix[1]!);
    amount = _parseCompactNumber(explicitPrefix[2]!, Boolean(explicitPrefix[3]));
  } else if (symbolPrefix) {
    explicitCurrency = _normalizeCurrencyToken(symbolPrefix[1]!);
    amount = _parseCompactNumber(symbolPrefix[2]!, Boolean(symbolPrefix[3]));
  } else if (suffixCode) {
    amount = _parseCompactNumber(suffixCode[1]!, Boolean(suffixCode[2]));
    explicitCurrency = _normalizeCurrencyToken(suffixCode[3]!);
  } else if (ambiguousDollar) {
    amount = _parseCompactNumber(ambiguousDollar[1]!, Boolean(ambiguousDollar[2]));
    ambiguousDollarHit = true;
  } else {
    // Natural budget-qualified expressions anywhere in the sentence:
    // e.g. "3k for group", "3k for a group", "3000 for group", "1.5k per person", "5k whole group", "2.5k each"
    const budgetQualifiedAmount =
      /\b([0-9][0-9,]*(?:\.[0-9]+)?)\s*(k)?\s*(?:for\s+(?:(?:a|the|our|my)\s+)?(?:whole\s+)?group|for\s+(?:everyone|all(?:\s+of\s+us)?|us(?:\s+all)?|the\s+(?:whole\s+)?(?:family|team|trip|party))|whole\s+group|total(?:\s+group)?|in\s+total|altogether|all\s+together|combined|per\s*(?:person|pax|travell?er|head|guest)|\/(?:person|pax|head)|each|pp|a\s+person)\b/i.exec(
        text,
      );
    // Contextual budget phrasing ("budget is 150,000", "spend 10k", "around 3k", "up to 4000")
    const budgetContext =
      /\b(?:budget(?:\s+(?:is|of|around|about))?|spend(?:ing)?(?:\s+(?:around|about|up\s+to))?|around|about|roughly|approx(?:imately)?|up\s+to|max(?:imum)?(?:\s+of)?)\s*:?\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s*(k)?\b(?!\s*(?:days?|nights?|weeks?|months?|people|persons?|pax|travell?ers?|adults?|kids?|children|friends?|hours?|mins?|minutes?)\b)/i.exec(
        text,
      );

    if (budgetQualifiedAmount) {
      amount = _parseCompactNumber(
        budgetQualifiedAmount[1]!,
        Boolean(budgetQualifiedAmount[2]),
      );
    } else if (budgetContext) {
      amount = _parseCompactNumber(budgetContext[1]!, Boolean(budgetContext[2]));
    } else if (previousQuestion === 'budgetAmount') {
      // Direct answer to the budget question (handles "3000", "3k", "1.5k", "about 3k total", etc.)
      const bareInReply =
        /\b([0-9][0-9,]*(?:\.[0-9]+)?)\s*(k)?\b(?!\s*(?:days?|nights?|weeks?|months?|people|persons?|travell?ers?|adults?|kids?|children|friends?)\b)/i.exec(
          text.trim(),
        );
      if (bareInReply) {
        amount = _parseCompactNumber(bareInReply[1]!, Boolean(bareInReply[2]));
      }
    }
  }

  if (amount !== null) {
    if (!Number.isFinite(amount) || amount <= 0) {
      state.currentQuestion = 'budgetAmount';
      return {
        changed: false,
        error: 'Your budget must be a positive amount greater than 0. Please enter a valid travel budget.',
      };
    }

    state.budgetAmount = amount;
    changed = true;

    if (explicitCurrency && isSupportedCurrency(explicitCurrency)) {
      state.budgetCurrency = explicitCurrency;
      state.budgetCurrencySource = 'USER_EXPLICIT';
    } else if (ambiguousDollarHit) {
      // "$" is ambiguous across USD, SGD, AUD, CAD, etc. — ask user to confirm!
      state.budgetCurrency = null;
      state.budgetCurrencySource = 'AMBIGUOUS_PENDING';
    } else if (
      state.budgetCurrencySource !== 'USER_EXPLICIT' ||
      !state.budgetCurrency
    ) {
      // Bare amount without currency (e.g., "5000", "3k for group") -> NEVER assume currency; ask user explicitly!
      state.budgetCurrency = null;
      state.budgetCurrencySource = 'UNSET';
    }
  }

  if (/\b(?:includ(?:e|es|ing)|with|covers?)\s+(?:hotel|hotels|accommodation|lodging|stay)\b/i.test(lower)) {
    if (state.budgetIncludesAccommodation !== true) {
      state.budgetIncludesAccommodation = true;
      changed = true;
    }
  } else if (/\b(?:exclud(?:e|es|ing)|without|no|not\s+including)\s+(?:hotel|hotels|accommodation|lodging|stay)\b/i.test(lower)) {
    if (state.budgetIncludesAccommodation !== false) {
      state.budgetIncludesAccommodation = false;
      changed = true;
    }
  }
  if (/\b(?:includ(?:e|es|ing)|with|covers?)\s+(?:flight|flights|airfare)\b/i.test(lower)) {
    if (state.budgetIncludesFlights !== true) {
      state.budgetIncludesFlights = true;
      changed = true;
    }
  } else if (/\b(?:exclud(?:e|es|ing)|without|no|not\s+including)\s+(?:flight|flights|airfare)\b/i.test(lower)) {
    if (state.budgetIncludesFlights !== false) {
      state.budgetIncludesFlights = false;
      changed = true;
    }
  }

  return { changed, inferredNotice };
}

function _extractInterests(
  lower: string,
  state: TravelPlanningState,
): { changed: boolean } {
  const found = new Set<TravelInterestCategory>(state.travelInterests);
  const extras = new Set<string>(state.additionalPreferences);
  const beforeCount = found.size + extras.size;

  const interestPatterns: Array<[TravelInterestCategory, RegExp]> = [
    ['Culture', /\b(culture|cultural|history|historical|museums?|temples?|shrines?|heritage|architecture|art|galleries)\b/i],
    ['Food', /\b(food|foodies?|dining|restaurants?|street\s+food|hawker|culinary|cafes?|coffee|ramen|sushi|local\s+cuisine|eat(?:ing)?)\b/i],
    ['Adventure', /\b(adventure|hiking|hikes?|outdoor|trekking|diving|snorkeling|surfing|nature|mountains?|cycling|kayak)\b/i],
    ['Nightlife', /\b(nightlife|bars?|clubs?|pubs?|rooftop\s+bars?|live\s+music|night\s+markets?|izakaya|cocktail)\b/i],
    ['Relaxation', /\b(relaxation|relax(?:ing)?|spa|beaches?|beach|wellness|onsen|slow\s+pace|chill|resort|leisure)\b/i],
  ];

  for (const [category, pattern] of interestPatterns) {
    if (pattern.test(lower)) {
      found.add(category);
    }
  }

  const extraPatterns: Array<[string, RegExp]> = [
    ['Shopping', /\b(shopping|malls?|boutiques?|markets?|souvenirs?)\b/i],
    ['Photography', /\b(photography|photo\s+spots?|scenic|views?)\b/i],
    ['Theme Parks', /\b(theme\s+parks?|disneyland|universal\s+studios)\b/i],
    ['Family-Friendly', /\b(kid[- ]friendly|family[- ]friendly|children|kids)\b/i],
    ['Avoid Heavy Walking', /\b(avoid\s+heavy\s+walking|less\s+walking|minimal\s+walking|light\s+walking|not\s+too\s+much\s+walking|prefer\s+not\s+to\s+walk\s+too\s+much)\b/i],
    ['No Early Starts', /\b(avoid\s+early|no\s+early\s+starts?|sleep\s+in|late\s+start)\b/i],
    ['Halal-Friendly', /\b(halal)\b/i],
    ['Vegetarian / Vegan', /\b(vegetarian|vegan|plant[- ]based)\b/i],
    ['Wheelchair Accessible', /\b(wheelchair|step[- ]free|accessible)\b/i],
    ['Stroller Friendly', /\b(stroller|pram)\b/i],
  ];

  for (const [label, pattern] of extraPatterns) {
    if (pattern.test(lower)) {
      extras.add(label);
    }
  }

  state.travelInterests = Array.from(found);
  state.additionalPreferences = Array.from(extras);

  return { changed: found.size + extras.size > beforeCount };
}

function _parseCompactNumber(raw: string, hasK: boolean): number {
  const cleaned = raw.replace(/,/g, '');
  const base = Number(cleaned);
  return hasK ? base * 1000 : base;
}

function _normalizeCurrencyToken(token: string): string {
  const upper = token.toUpperCase();
  if (upper === 'RM' || upper === 'RINGGIT') return 'MYR';
  if (upper === 'US$') return 'USD';
  if (upper === 'S$') return 'SGD';
  if (upper === 'A$') return 'AUD';
  if (upper === 'C$') return 'CAD';
  if (upper === 'HK$') return 'HKD';
  if (upper === 'NT$') return 'TWD';
  if (upper === 'NZ$') return 'NZD';
  if (upper === '€' || upper.startsWith('EURO')) return 'EUR';
  if (upper === '£' || upper.startsWith('POUND')) return 'GBP';
  if (upper === '¥' || upper === 'YEN') return 'JPY';
  if (upper === '₩' || upper === 'WON') return 'KRW';
  if (upper === '฿' || upper === 'BAHT') return 'THB';
  if (upper === '₱') return 'PHP';
  if (upper === '₹') return 'INR';
  return upper;
}

function _questionForMissingField(
  field: string,
  state: TravelPlanningState,
  prefillHint?: AiPrefillHint | null,
): string {
  switch (field) {
    case 'destination':
      return 'Which destination (city and country) would you like to visit? If you are undecided, ask me to recommend destinations based on your preferences.';
    case 'destinationCity':
      return `Which city in ${state.pendingCountryOnly ?? 'that country'} would you like to visit?`;
    case 'travelDateMode':
      return 'Do you have specific travel dates, or would you prefer a flexible trip duration?';
    case 'specificDates':
      return state.startDate
        ? `Got your start date (${state.startDate}). What is your end date or how many days will the trip last (1–30 days)?`
        : 'Please pick your start and end dates (up to 30 days), or type them below.';
    case 'tripDuration':
      return `How many days would you like to spend in ${state.destination ?? 'your destination'}? (1–30 days)`;
    case 'groupSize':
      if ((prefillHint?.suggestedGroupSize || prefillHint?.suggestedCompanionLabel) && prefillHint?.reason) {
        return `How many people will be travelling, including yourself? ${prefillHint.reason}`;
      }
      return 'How many people will be travelling, including yourself?';
    case 'budgetAmount':
      return state.groupSize === 1
        ? 'What is your travel budget for this trip? Please include the currency (for example, MYR 5000 or USD 1500).'
        : 'What is your travel budget (with currency), and is it per person or for the whole group?';
    case 'budgetCurrency': {
      if (state.budgetCurrencySource === 'AMBIGUOUS_PENDING') {
        return 'Which currency did you mean by "$"? Please select or type the currency code (for example, USD, SGD, or AUD).';
      }
      const formattedAmount = state.budgetAmount?.toLocaleString('en-US') ?? '';
      if (state.budgetType === 'TOTAL_GROUP') {
        return `Got it! Your total group budget is ${formattedAmount}. Which currency would you like to use?`;
      }
      if (state.budgetType === 'PER_PERSON') {
        return `Got it! Your per-person budget is ${formattedAmount}. Which currency would you like to use?`;
      }
      return `Got it! Your budget is ${formattedAmount}. Which currency would you like to use?`;
    }
    case 'budgetType':
      return `Is your budget of ${state.budgetCurrency ?? ''} ${state.budgetAmount?.toLocaleString('en-US') ?? ''} per person or for the whole group (${state.groupSize} travellers)?`;
    case 'travelInterests':
      if (prefillHint && prefillHint.suggestedInterests.length > 0 && prefillHint.reason) {
        return `What are your travel interests for this trip? ${prefillHint.reason}`;
      }
      return 'What are your travel interests? You can choose one or more categories below.';
    default:
      return 'Could you share a bit more detail about your trip preferences?';
  }
}

function _irrelevantAnswerReply(
  question: string,
  state: TravelPlanningState,
): string {
  switch (question) {
    case 'groupSize':
      return 'Sorry, I need to know the number of travellers. Are you travelling solo or with other people (for example, "Solo" or "Me and 2 friends")?';
    case 'budgetAmount':
      return 'Sorry, I need a positive budget amount (for example, "3,000", "RM 3,000 per person", or "100,000").';
    case 'budgetCurrency':
      return 'Please specify a supported 3-letter currency code such as USD, MYR, SGD, JPY, EUR, or GBP.';
    case 'budgetType':
      return 'Please let me know whether your budget is Per Person or Whole Group.';
    case 'tripDuration':
      return 'Please enter a trip duration between 1 and 30 days (for example, "5 days" or "two weeks").';
    case 'specificDates':
      return 'Please provide valid future start and end dates (for example, "15 January to 20 January 2027") or use the date picker.';
    case 'travelInterests':
      return `Please choose at least one travel interest from: ${TRAVEL_INTEREST_CATEGORIES.join(', ')}.`;
    case 'destinationCity':
      return `Please enter a city in ${state.pendingCountryOnly ?? 'your chosen country'} (for example, "Tokyo" or "Kyoto").`;
    default:
      return _questionForMissingField(question, state);
  }
}

function _uiActionForQuestion(question: string | null): UiPromptAction {
  switch (question) {
    case 'travelDateMode':
      return 'DATE_MODE_SELECTOR';
    case 'specificDates':
      return 'SPECIFIC_DATE_RANGE_PICKER';
    case 'tripDuration':
      return 'FLEXIBLE_DURATION_SELECTOR';
    case 'groupSize':
      return 'GROUP_SIZE_SELECTOR';
    case 'travelInterests':
      return 'TRAVEL_INTERESTS_SELECTOR';
    case 'budgetType':
      return 'BUDGET_TYPE_SELECTOR';
    case 'budgetCurrency':
      return 'CURRENCY_CONFIRM_SELECTOR';
    case 'refinePreferences':
      return 'REFINE_PREFERENCES_SELECTOR';
    default:
      return 'NONE';
  }
}

function _suggestionsForQuestion(
  question: string | null,
  state: TravelPlanningState,
): string[] {
  switch (question) {
    case 'destination':
      return ['Recommend destinations for me'];
    case 'destinationCity':
      if (state.countryCode === 'JP') return ['Tokyo', 'Kyoto', 'Osaka', 'Recommend cities in Japan'];
      if (state.countryCode === 'KR') return ['Seoul', 'Busan', 'Jeju', 'Recommend cities in South Korea'];
      if (state.countryCode === 'TH') return ['Bangkok', 'Chiang Mai', 'Phuket', 'Recommend cities in Thailand'];
      if (state.countryCode === 'MY') return ['Kuala Lumpur', 'George Town, Penang', 'Melaka'];
      return ['Recommend cities for me'];
    case 'groupSize':
      return [];
    case 'budgetType':
      // Rendered directly via uiAction = BUDGET_TYPE_SELECTOR (Per Person / Whole Group);
      // never duplicate as suggestion chips.
      return [];
    default:
      return [];
  }
}

// =============================================================================
// Travel Preferences Prefill & Destination Recommendation Intent Helpers
// =============================================================================

function _effectiveTasteForPrefill(
  tripPreferences: TravelTasteInput | null | undefined,
  profileTaste: TravelTasteInput | undefined,
  tripPreferencesConfirmed = false,
): TravelTasteInput | undefined {
  // Once user explicitly confirmed trip-scoped preferences in Ask AI, treat them as
  // authoritative for THIS trip so unchecked Profile items are NEVER resurrected.
  if (tripPreferencesConfirmed && tripPreferences) {
    const confirmed: TravelTasteInput = {
      companions:
        tripPreferences.companions.length > 0
          ? tripPreferences.companions
          : (profileTaste?.companions ?? []),
      interests: [...tripPreferences.interests],
      surprises: [...tripPreferences.surprises],
      avoidances: [...tripPreferences.avoidances],
      specialNeeds: [...tripPreferences.specialNeeds],
    };
    const hasAny =
      confirmed.companions.length > 0 ||
      confirmed.interests.length > 0 ||
      confirmed.surprises.length > 0 ||
      confirmed.avoidances.length > 0 ||
      confirmed.specialNeeds.length > 0;
    return hasAny ? confirmed : undefined;
  }

  const merged: TravelTasteInput = {
    companions:
      tripPreferences && tripPreferences.companions.length > 0
        ? tripPreferences.companions
        : (profileTaste?.companions ?? []),
    interests:
      tripPreferences && tripPreferences.interests.length > 0
        ? tripPreferences.interests
        : (profileTaste?.interests ?? []),
    surprises:
      tripPreferences && tripPreferences.surprises.length > 0
        ? tripPreferences.surprises
        : (profileTaste?.surprises ?? []),
    avoidances:
      tripPreferences && tripPreferences.avoidances.length > 0
        ? tripPreferences.avoidances
        : (profileTaste?.avoidances ?? []),
    specialNeeds:
      tripPreferences && tripPreferences.specialNeeds.length > 0
        ? tripPreferences.specialNeeds
        : (profileTaste?.specialNeeds ?? []),
  };

  const hasAny =
    merged.companions.length > 0 ||
    merged.interests.length > 0 ||
    merged.surprises.length > 0 ||
    merged.avoidances.length > 0 ||
    merged.specialNeeds.length > 0;

  return hasAny ? merged : undefined;
}

export function mapProfileInterestsToCategories(
  rawInterests: string[],
): TravelInterestCategory[] {
  const mapped = new Set<TravelInterestCategory>();
  for (const raw of rawInterests) {
    const low = raw.toLowerCase();
    if (
      low.includes('food') ||
      low.includes('dining') ||
      low.includes('cafe') ||
      low.includes('eat')
    ) {
      mapped.add('Food');
    }
    if (
      low.includes('heritage') ||
      low.includes('cultur') ||
      low.includes('museum') ||
      low.includes('art') ||
      low.includes('craft') ||
      low.includes('shop')
    ) {
      mapped.add('Culture');
    }
    if (
      low.includes('nature') ||
      low.includes('hik') ||
      low.includes('advent') ||
      low.includes('outdoor')
    ) {
      mapped.add('Adventure');
    }
    if (low.includes('night') || low.includes('market') || low.includes('bar')) {
      mapped.add('Nightlife');
    }
    if (
      low.includes('wellness') ||
      low.includes('beach') ||
      low.includes('relax') ||
      low.includes('slow')
    ) {
      mapped.add('Relaxation');
    }
  }
  return Array.from(mapped);
}

function _mapCompanionsToLabels(companions: string[]): string[] {
  const out: string[] = [];
  const addOnce = (label: string) => {
    if (!out.includes(label)) out.push(label);
  };
  for (const raw of companions) {
    const low = raw.toLowerCase().trim();
    if (low === 'solo') addOnce('Solo');
    else if (low.includes('partner') || low.includes('couple')) {
      addOnce('Partner / Couple');
    } else if (low === 'friends' || low.includes('friends')) {
      addOnce('Friends');
    } else if (low.includes('family')) {
      addOnce('Family with Kids');
    }
  }
  return out;
}

function _mapCompanionToGroupSize(companions: string[]): {
  size: number | null;
  label: string;
  labels: string[];
} | null {
  const labels = _mapCompanionsToLabels(companions);
  if (labels.length === 0) return null;
  const first = labels[0]!;
  return {
    size: first === 'Solo' && labels.length === 1 ? 1 : null,
    label: first,
    labels,
  };
}

function _buildPrefillHint(
  question: string | null,
  taste: TravelTasteInput | undefined,
): AiPrefillHint | null {
  if (!taste || !question) return null;

  if (question === 'groupSize') {
    const mapped = _mapCompanionToGroupSize(taste.companions);
    if (!mapped) return null;
    const labelSummary = mapped.labels.join(', ');
    return {
      source: 'PROFILE',
      reason: `Pre-selected from your Profile Travel Preferences (${labelSummary}). Choose your travel type and number of travellers, then tap Confirm.`,
      suggestedGroupSize: mapped.size,
      suggestedCompanionLabel: mapped.label,
      suggestedCompanionLabels: mapped.labels,
      suggestedInterests: [],
      suggestedSurprises: [],
      suggestedAvoidances: [],
      suggestedSpecialNeeds: [],
    };
  }

  if (question === 'travelInterests' || question === 'refinePreferences') {
    const categories = mapProfileInterestsToCategories(taste.interests);
    const hasExtras =
      taste.surprises.length > 0 ||
      taste.avoidances.length > 0 ||
      taste.specialNeeds.length > 0;
    const companionMapped = _mapCompanionToGroupSize(taste.companions);

    if (question === 'travelInterests' && categories.length === 0 && !hasExtras) {
      return null;
    }
    if (categories.length === 0 && !hasExtras && !companionMapped) {
      return null;
    }

    const reasonParts: string[] = [];
    if (taste.interests.length > 0) {
      reasonParts.push(taste.interests.slice(0, 3).join(', '));
    }
    if (taste.specialNeeds.length > 0) {
      reasonParts.push(taste.specialNeeds.slice(0, 2).join(', '));
    } else if (taste.avoidances.length > 0) {
      reasonParts.push(`avoiding ${taste.avoidances[0]}`);
    }

    return {
      source: 'PROFILE',
      reason:
        reasonParts.length > 0
          ? `Pre-selected from your Profile Travel Preferences (${reasonParts.join(' · ')}). Adjust freely for this trip and tap Confirm.`
          : 'Pre-selected from your Profile Travel Preferences. Adjust freely for this trip and tap Confirm.',
      suggestedGroupSize: companionMapped?.size ?? null,
      suggestedCompanionLabel: companionMapped?.label ?? null,
      suggestedCompanionLabels: companionMapped?.labels ?? [],
      suggestedInterests: categories,
      suggestedSurprises: [...taste.surprises],
      suggestedAvoidances: [...taste.avoidances],
      suggestedSpecialNeeds: [...taste.specialNeeds],
    };
  }

  return null;
}

function _detectDestinationRecommendationIntent(
  text: string,
  lower: string,
  state: TravelPlanningState,
  previousQuestion: string | null,
): DestinationRecommendationIntent | undefined {
  // Never hijack an explicit city selection when answering another question unless user explicitly asks for recommendations
  const explicitShowMore =
    /\b(show\s+more\s+(?:destinations?|cities|places)|more\s+(?:destinations?|city\s+recommendations?|options))\b/i.test(
      lower,
    );
  if (explicitShowMore) {
    return { mode: 'SHOW_MORE', regionHint: state.pendingCountryOnly ?? undefined };
  }

  const hasRecTrigger =
    /\b(recommend|suggest|ideas?\s+for\s+(?:where|a\s+trip|destinations?)|where\s+should\s+i\s+(?:go|travel|visit)|which\s+(?:city|cities|country|destination|place)s?\s+should\s+i|not\s+sure\s+where|don'?t\s+know\s+where|haven'?t\s+decided\s+(?:on\s+)?(?:a\s+)?(?:destination|where|city)|undecided\s+(?:on\s+)?(?:destination|where)|help\s+me\s+(?:choose|pick|find)\s+(?:a\s+)?(?:destination|city|place)|surprise\s+me|best\s+(?:cities|places|destinations?)\s+(?:in|for|to))\b/i.test(
      lower,
    );

  if (!hasRecTrigger) return undefined;

  // If user already chose a city and is answering a non-destination question (like budget), ignore unless clearly asking for destinations
  if (
    state.destination &&
    previousQuestion &&
    previousQuestion !== 'destination' &&
    previousQuestion !== 'destinationCity' &&
    !/\b(destination|cities|where\s+should\s+i\s+go)\b/i.test(lower)
  ) {
    return undefined;
  }

  // Extract optional region / country focus (e.g., "in Japan", "in Southeast Asia", "in Europe")
  const regionMatch =
    /\b(?:in|around|across)\s+(southeast\s+asia|east\s+asia|europe|asia|oceania|japan|south\s+korea|korea|thailand|malaysia|vietnam|indonesia|taiwan|italy|france|spain|portugal|australia|new\s+zealand|united\s+kingdom|uk)\b/i.exec(
      text,
    );

  return {
    mode: 'RECOMMEND',
    regionHint: regionMatch?.[1]?.trim() ?? state.pendingCountryOnly ?? undefined,
  };
}

function _currencyOptionsForState(state: TravelPlanningState): string[] {
  if (state.currentQuestion !== 'budgetCurrency') return [];
  const opts = new Set<string>(['USD', 'SGD', 'MYR', 'AUD']);
  if (state.destinationCurrency) opts.add(state.destinationCurrency);
  return Array.from(opts);
}

function _escapeRegex(str: string): string {
  return str.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function _toTitleCase(str: string): string {
  return str
    .split(/\s+/)
    .filter(Boolean)
    .map((w) => w[0]!.toUpperCase() + w.slice(1).toLowerCase())
    .join(' ');
}
