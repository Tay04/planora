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
  type TravelInterestCategory,
  type TravelPlanningState,
  type UiPromptAction,
} from './schemas.js';

export interface PlanningEvaluationResult {
  state: TravelPlanningState;
  isComplete: boolean;
  /** Prompt/clarification message when missing or invalid info prevents itinerary generation. */
  followUpMessage?: string;
  uiAction: UiPromptAction;
  suggestions: string[];
  currencyOptions: string[];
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
  const validationErrors: string[] = [];
  let inferredCurrencyNotice: string | undefined;
  let stateMutated = false;

  // ---------------------------------------------------------------------------
  // 0. Handle explicit structured UI selections (Date Range Picker, Duration Selector, Chips)
  // ---------------------------------------------------------------------------
  const sel = params.request.structuredSelection;
  if (sel) {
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
  // 2. Destination Extraction (Known cities + Country-only detection + Geoapify verification)
  // ---------------------------------------------------------------------------
  const destResult = await _extractDestination(text, state, params.geoapify, previousQuestion);
  if (destResult.error) {
    validationErrors.push(destResult.error);
  } else if (destResult.changed) {
    stateMutated = true;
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

  // Auto-resolve destination-inferred currency if user already provided an amount earlier and destination just became known
  if (
    state.budgetAmount !== null &&
    !state.budgetCurrency &&
    state.budgetCurrencySource !== 'AMBIGUOUS_PENDING' &&
    state.destinationCurrency
  ) {
    state.budgetCurrency = state.destinationCurrency;
    state.budgetCurrencySource = 'DESTINATION_INFERRED';
    inferredCurrencyNotice = `I'll use ${getCurrencyName(state.destinationCurrency)} (${state.destinationCurrency}) since you're travelling to ${state.destination}.`;
  }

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

    const question = _questionForMissingField(nextField, state);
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
): Promise<{ changed: boolean; error?: string }> {
  const lower = text.toLowerCase();

  // 1. Check known cities first (longest name match first so "kuala lumpur" beats shorter tokens)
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
      state.pendingCountryOnly = null;
      state.countryCode = info.countryCode;
      state.destinationCurrency = info.currency;
      return { changed };
    }
  }

  // 2. Check country-only mention (e.g. "I want to visit Japan" -> ask which city!)
  const countryKeys = Object.keys(COUNTRY_ONLY_NAMES).sort((a, b) => b.length - a.length);
  for (const key of countryKeys) {
    const regex = new RegExp(`\\b${_escapeRegex(key)}\\b`, 'i');
    if (regex.test(lower)) {
      const info = COUNTRY_ONLY_NAMES[key]!;
      if (!state.destination || previousQuestion === 'destination') {
        state.pendingCountryOnly = info.country;
        state.countryCode = info.countryCode;
        state.destinationCurrency = detectCurrencyFromCountry(info.countryCode);
        return { changed: true };
      }
    }
  }

  // 3. Explicit destination phrase or direct answer to destination / destinationCity question
  const askingDest =
    previousQuestion === 'destination' || previousQuestion === 'destinationCity';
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
    const changed = state.groupSize !== 1;
    state.groupSize = 1;
    return { changed };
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

  // 1. Budget type detection
  if (/\b(?:per\s*person|\/person|each|pp|per\s+travell?er|individually)\b/i.test(lower)) {
    if (state.budgetType !== 'PER_PERSON') {
      state.budgetType = 'PER_PERSON';
      changed = true;
    }
  } else if (/\b(?:total(?:\s+group)?|altogether|all\s+together|for\s+(?:everyone|all\s+of\s+us|the\s+group|us\s+all)|combined)\b/i.test(lower)) {
    if (state.budgetType !== 'TOTAL_GROUP') {
      state.budgetType = 'TOTAL_GROUP';
      changed = true;
    }
  }

  // 2. Direct answer when confirming ambiguous currency (e.g. "SGD", "USD", "JPY")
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

  // 3. Reject explicit negative budget ("budget is -500", "-1000", "RM -200")
  if (
    /(?:budget\s*(?:is|of|:)?\s*|rm|usd|myr|sgd|jpy|eur|gbp|[$€£¥₩฿])\s*-\d+/i.test(text) ||
    (previousQuestion === 'budgetAmount' && /^-\d/.test(text.trim()))
  ) {
    state.currentQuestion = 'budgetAmount';
    return {
      changed: false,
      error: 'Your budget must be a positive amount greater than 0. Please enter a valid travel budget.',
    };
  }

  // 4. Parse explicit prefixed currency + amount (RM3,000, MYR 3000, S$1,500, US$2k, ¥150,000, €2,000, £1,500, etc.)
  const explicitPrefix =
    /\b(RM|MYR|SGD|USD|JPY|KRW|THB|EUR|GBP|AUD|NZD|CAD|CHF|CNY|HKD|TWD|IDR|VND|PHP|INR|AED|TRY|US\$|S\$|A\$|C\$|HK\$|NT\$|NZ\$)\s*([0-9][0-9,]*(?:\.[0-9]+)?)(k)?\b/i.exec(
      text,
    );
  const symbolPrefix = /([€£¥₩฿₱₹])\s*([0-9][0-9,]*(?:\.[0-9]+)?)(k)?\b/.exec(text);
  const suffixCode =
    /\b([0-9][0-9,]*(?:\.[0-9]+)?)(k)?\s*(MYR|RM|SGD|USD|JPY|KRW|THB|EUR|GBP|AUD|NZD|CAD|CHF|CNY|HKD|TWD|IDR|VND|PHP|INR|AED|TRY|yen|ringgit|baht|won|euros?|pounds?)\b/i.exec(
      text,
    );
  const ambiguousDollar = /(?<![A-Za-z])\$([0-9][0-9,]*(?:\.[0-9]+)?)(k)?\b/.exec(text);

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
    // Bare budget mention ("budget is 150,000", "spend 10k", or direct answer when asked for budget)
    const budgetContext =
      /\b(?:budget(?:\s+is|\s+of)?|spend(?:ing)?|around|about)\s+(?:is\s+)?([0-9][0-9,]*(?:\.[0-9]+)?)(k)?\b/i.exec(
        text,
      );
    if (budgetContext) {
      amount = _parseCompactNumber(budgetContext[1]!, Boolean(budgetContext[2]));
    } else if (previousQuestion === 'budgetAmount') {
      const bareAmount = /^([0-9][0-9,]*(?:\.[0-9]+)?)(k)?(?:\s*(?:per\s*person|total|each))?$/i.exec(
        text.trim(),
      );
      if (bareAmount) {
        amount = _parseCompactNumber(bareAmount[1]!, Boolean(bareAmount[2]));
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
    } else if (state.destinationCurrency) {
      state.budgetCurrency = state.destinationCurrency;
      state.budgetCurrencySource = 'DESTINATION_INFERRED';
      inferredNotice = `I'll use ${getCurrencyName(state.destinationCurrency)} (${state.destinationCurrency}) since you're travelling to ${state.destination ?? 'your destination'}.`;
    } else {
      state.budgetCurrency = null;
      state.budgetCurrencySource = 'UNSET';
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
    ['Family-Friendly', /\b(kid[- ]friendly|family[- ]friendly|children)\b/i],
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
): string {
  switch (field) {
    case 'destination':
      return 'Which destination (city and country) would you like to visit?';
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
      return 'How many people will be travelling, including yourself?';
    case 'budgetAmount':
      return state.groupSize === 1
        ? 'What is your travel budget for this trip?'
        : 'What is your travel budget, and is it per person or a total group budget?';
    case 'budgetCurrency':
      return state.budgetCurrencySource === 'AMBIGUOUS_PENDING'
        ? 'Which currency did you mean by "$"? Please select or type the currency code (for example, USD, SGD, or AUD).'
        : 'Which currency is your budget in (for example, MYR, SGD, JPY, or USD)?';
    case 'budgetType':
      return `Is your budget of ${state.budgetCurrency ?? ''} ${state.budgetAmount?.toLocaleString('en-US') ?? ''} per person or a total budget for all ${state.groupSize} travellers?`;
    case 'travelInterests':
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
      return 'Please let me know whether your budget is Per Person or a Total Group budget.';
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
    case 'travelInterests':
      return 'TRAVEL_INTERESTS_SELECTOR';
    case 'budgetType':
      return 'BUDGET_TYPE_SELECTOR';
    case 'budgetCurrency':
      return 'CURRENCY_CONFIRM_SELECTOR';
    default:
      return 'NONE';
  }
}

function _suggestionsForQuestion(
  question: string | null,
  state: TravelPlanningState,
): string[] {
  switch (question) {
    case 'destinationCity':
      if (state.countryCode === 'JP') return ['Tokyo', 'Kyoto', 'Osaka'];
      if (state.countryCode === 'KR') return ['Seoul', 'Busan', 'Jeju'];
      if (state.countryCode === 'TH') return ['Bangkok', 'Chiang Mai', 'Phuket'];
      if (state.countryCode === 'MY') return ['Kuala Lumpur', 'George Town, Penang', 'Melaka'];
      return [];
    case 'groupSize':
      return ['Solo', '2 travellers', 'Me and 2 friends', 'Family of 4'];
    case 'budgetType':
      return ['Per Person', 'Total Group'];
    default:
      return [];
  }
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
