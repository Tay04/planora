# Ask AI — Structured Travel Planning State Management

## 1. Problem Identification
Relying purely on raw chat history caused the LLM to lose track of previously provided details, forget currency preferences during Gemini → Groq fallback, or prematurely generate itineraries with missing required parameters.

## 2. Root Cause Analysis
Neither the Express backend nor Flutter maintained a structured, persisted `TravelPlanningState` object per conversation.

## 3. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `backend/src/services/ai/schemas.ts` | Modified | Defined `travelPlanningStateSchema`, `aiConversationStatusSchema` (12 explicit states), `travelDateModeSchema`, `budgetTypeSchema`, `budgetCurrencySourceSchema`, and `verifiedDateConfigSchema` Discriminated Union. |
| `backend/src/services/ai/planningEngine.ts` | Created | Deterministic state extractor, updater, and `computeMissingFields()` running identically before both Gemini and Groq. |
| `lib/features/ask_ai/data/ask_ai_repository.dart` | Modified | Mirrored `TravelPlanningState` in Dart with `fromMap`/`toMap` persisted inside Firestore `users/{uid}/ai_conversations/{conversationId}`. |

## 4. State Schema & Conversation Lifecycle
`TravelPlanningState` tracks: `conversationId`, `userId`, `destination`, `pendingCountryOnly`, `countryCode`, `destinationLat`, `destinationLng`, `travelDateMode`, `startDate`, `endDate`, `tripDuration`, `preferredTravelPeriod`, `pendingDurationConfirmation`, `groupSize`, `budgetAmount`, `budgetCurrency`, `budgetCurrencySource`, `budgetType`, `destinationCurrency`, `budgetInUSD`, `travelInterests`, `additionalPreferences`, `missingFields`, `currentQuestion`, `validationStatus`, and `generationStatus`.

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> VALIDATING_INPUT : User sends message
    VALIDATING_INPUT --> WAITING_FOR_USER : Required field missing
    VALIDATING_INPUT --> INVALID_INPUT : Invalid or irrelevant answer
    WAITING_FOR_USER --> VALIDATING_INPUT : User replies / uses selector
    INVALID_INPUT --> VALIDATING_INPUT : User retries
    VALIDATING_INPUT --> CONVERTING_CURRENCY : All fields valid
    CONVERTING_CURRENCY --> SEARCHING_PLACES : Consistent FX snapshot ready
    SEARCHING_PLACES --> GENERATING_ITINERARY : Places & weather checked
    GENERATING_ITINERARY --> VALIDATING_ITINERARY : Gemini / Groq JSON received
    VALIDATING_ITINERARY --> COMPLETED : Grounded & converted
    GENERATING_ITINERARY --> CANCELLED : User cancels request
    CONVERTING_CURRENCY --> ERROR : FX unavailable (503)
    GENERATING_ITINERARY --> ERROR : Both Gemini & Groq fail (503)
```

## 5. Cross-Provider Consistency & Persistence
- Because `planningState` is stored inside Firestore `users/{uid}/ai_conversations/{conversationId}`, leaving Ask AI, restarting the app, or signing back in restores unfinished planning conversations cleanly.
- If Gemini returns `429` or times out, Groq receives the exact same validated `TravelPlanningState` — never losing user inputs or re-asking answered questions.
- Modifying destination, date mode, duration, group size, or budget automatically re-validates affected fields and recalculates inferred currency / USD budget.

## 6. Testing Results
- Verified across `backend/src/tests/planningEngine.test.ts` (8 tests) and `backend/src/tests/ai.test.ts` (7 tests) including Gemini `429` → Groq failover preserving full `planningState`.

## 7. Known Limitations
- Concurrent edits to the same Ask AI conversation from two devices at the exact same second follow last-write-wins at the conversation document level.
