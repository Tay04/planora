# Ask AI & Plans — Specific Dates vs. Flexible Duration Support

## 1. Problem Identification
Users who did not yet know exact calendar dates were previously blocked or given fabricated calendar dates (`DateTime.now().add(Duration(days: 7))`), and both `Trip` models and Firestore Security Rules rejected `startDate: null` / `endDate: null`.

## 2. Root Cause Analysis
1. `Trip.startDate` and `Trip.endDate` were non-nullable `DateTime` fields.
2. `firebase/firestore.rules` enforced `isValidDateYmd(data.startDate)` and `isValidDateYmd(data.endDate)` unconditionally on all trips.
3. `AskAiScreen._buildItineraryFromCard()` always synthesized future start/end dates.

## 3. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `backend/src/services/ai/schemas.ts` | Modified | Added `verifiedDateConfigSchema` Discriminated Union (`SPECIFIC_DATES` vs `FLEXIBLE_DURATION`). |
| `backend/src/services/ai/planningEngine.ts` | Created | Parses both Specific Date ranges (including Start+Duration and End+Duration auto-calculation) and Flexible Duration (`1–30` days, `"two weeks"`, `"next April"`, `"one month"` confirmation). |
| `firebase/firestore.rules` | Modified | Updated `isValidTrip(data)` with conditional validation allowing `startDate: null, endDate: null, tripDuration: 1..30` when `travelDateMode == 'FLEXIBLE_DURATION'` while staying 100% backwards-compatible with legacy Phase 1 trips. |
| `lib/features/plan_hub/domain/trip_models.dart` | Modified | Added `TravelDateMode` enum, nullable `startDate`/`endDate`, `tripDuration`, `preferredTravelPeriod`, and mode-aware `formattedDateRange`, `dayTabLabel`, and `dayHeadingLabel`. |
| `lib/features/plan_hub/data/trip_repository.dart` | Modified | Updated `createTrip()` (Firestore & Demo) to persist `travelDateMode`, nullable dates, and `tripDuration`. |
| `lib/features/itinerary/presentation/trip_detail_screen.dart` | Modified | Added non-destructive `_openSetSpecificDatesDialog()` (converts Flexible → Specific Dates and asks before moving overflow stops to Unscheduled) and updated `_WeatherAlertBanner` to never show fake weather for Flexible or >7-day trips. |

## 4. Conditional Schema Validation Logic
```mermaid
flowchart TD
    Mode{"travelDateMode?"}
    Mode -- "SPECIFIC_DATES" --> S["Require startDate >= today, endDate >= startDate, 1 <= duration <= 30"]
    S --> SOut["Day 1 — 15 January 2027 ... Weather only if within 7 days"]
    Mode -- "FLEXIBLE_DURATION" --> F["Enforce startDate = null, endDate = null, 1 <= tripDuration <= 30"]
    F --> FOut["Day 1, Day 2 ... Zero fake dates, zero fake weather, convertible later in Plans"]
```

## 5. Mode Switching & Non-Destructive Plans Conversion
- Switching `SPECIFIC_DATES` → `FLEXIBLE_DURATION` clears `startDate` and `endDate` to `null`.
- Switching `FLEXIBLE_DURATION` → `SPECIFIC_DATES` clears flexible assumptions and asks for valid Start/End dates.
- Inside **Plans** (`TripDetailScreen`), tapping **Set Dates** lets a user attach real dates later. If the new date range is shorter than existing scheduled days, Planora shows a confirmation dialog and moves overflow stops to **Unscheduled (`dayIndex: 0`)** instead of deleting them.

## 6. Testing Results
- Verified in `backend/src/tests/planningEngine.test.ts`, `backend/src/tests/ai.test.ts`, live Firestore Rules deployment (`planora-456d0`), and `test/widget_test.dart` (saving a 5-day Flexible Tokyo itinerary to Plans and opening Day 1 with `FLEXIBLE DURATION · NO FIXED DATES`).

## 7. Known Limitations
- When converting a Flexible Duration trip to Specific Dates, opening-hour re-checks against specific weekday closures rely on the next user Ask AI consultation or Phase 4 Itinerary Judge.
