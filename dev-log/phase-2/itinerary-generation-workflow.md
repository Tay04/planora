# Ask AI — 20-Step Itinerary Generation Workflow & Provider Consistency

## 1. Overview
Documents the unified end-to-end itinerary generation pipeline shared identically across **Google Gemini 2.5 Flash** (primary) and **Groq Llama 3.3 70B Versatile** (automatic fallback), plus **Plans** integration for both `SPECIFIC_DATES` and `FLEXIBLE_DURATION` trips.

## 2. Complete Workflow Sequence
```mermaid
sequenceDiagram
    participant U as Traveler (Flutter)
    participant API as Express BFF (/ai/chat/stream)
    participant PE as PlanningEngine (Code Validation)
    participant FX as CurrencyExchangeService
    participant GEO as Geoapify + Open-Meteo
    participant LLM as Gemini 2.5 Flash -> Groq Fallback

    U->>API: Send message + persisted TravelPlanningState
    API->>PE: Extract & validate destination, dates/duration, groupSize, budget, currency, interests
    alt Missing or Invalid Field
        PE-->>API: WAITING_FOR_USER / INVALID_INPUT + uiAction
        API-->>U: Ask 1 focused question (LLM NOT called)
    else All Required Fields Validated
        API->>FX: createSnapshot(userCurrency, destCurrency)
        FX-->>API: Consistent ExchangeRateSnapshot -> USD budget
        API->>GEO: Search real nearby places & check Open-Meteo (only if Specific Dates <= 7 days)
        API->>LLM: Shared ITINERARY_SYSTEM_PROMPT + TravelPlanningState + USD budget + verified places
        LLM-->>API: Strict JSON itinerary (Zod validated + 1x self-repair; Groq fallback on 429/5xx)
        API->>GEO: Ground missing coords & compute walking legs
        API->>FX: Convert USD stop costs -> Destination & User currencies
        API-->>U: Complete AiRouteCard + BudgetSummary (isEstimate: true)
        U->>U: Tap "Save to Plans" -> Creates Trip (Specific or Flexible) & Stops in Firestore
    end
```

## 3. Shared Gemini & Groq Guarantees
- Both providers receive the exact same `ITINERARY_SYSTEM_PROMPT`, validated `TravelPlanningState`, USD budget bounds, grounded Geoapify place list, and `llmItineraryOutputSchema` Zod contract.
- Switching from Gemini to Groq on `429`/5xx/timeout never drops any previously validated field and never re-asks answered questions.

## 4. Specific Dates vs. Flexible Duration Output Rules
- **Specific Dates (`SPECIFIC_DATES`)**: Daily itinerary associates real calendar dates (`Day 1 — 15 January 2027`), shows real Open-Meteo weather only within the 7-day forecast window, and explicitly discloses unavailability beyond 7 days (never fabricates weather).
- **Flexible Duration (`FLEXIBLE_DURATION`)**: Generates `Day 1`, `Day 2`, ... up to `tripDuration` (`1..30`) with `startDate: null, endDate: null`, zero fake dates, zero fake weather, explicit opening-hour flexibility disclaimer, and `BOOK AHEAD` badges on reservation-required attractions.

## 5. Plans Integration
- Flexible Duration itineraries save directly to Cloud Firestore `trips/{tripId}` (validated by our conditional Firestore Security Rules) and open cleanly in `TripDetailScreen` where users can edit/add/reorder stops and later tap **Set Dates** to convert to Specific Dates without losing any stops.
