# Phase 3.5 — Standalone New Trip Screen (`/plan/new`)

## 1. Feature Overview
Replaces the compact `Create New Plan` modal dialog with a dedicated, full-page **`NewTripScreen`** (`/plan/new`) whenever the user taps **"New Trip"** in the Plan Hub. Designed with progressive disclosure in Planora's **`A+B+D` Warm Architectural Utility** design system (English-only UI, unified Lucide SVG icons, responsive across Android, iOS, and Flutter Web):
1. **"Where would you like to go?"** — Live destination search with Geoapify autocomplete + instant curated fallback, matched-text highlighting, and removable multi-destination pill chips.
2. **"How long would you like to stay?"** — Smoothly reveals after selecting a destination and opens a responsive duration picker supporting both **Specific Dates** (12-month scrollable range calendar with continuous selection bands) and **Flexible Days** (1–30 day 3D wheel picker with desktop `+` / `−` controls).
3. **Pinned Action Bar** — Offers **"Plan with AI"** (hands off destinations + exact dates/days to Ask AI in a fresh conversation) and **"Confirm & Create"** (creates the real Firestore/Demo `Trip` with smart currency detection and opens `TripDetailScreen`).
4. **Scope Note:** The *"Places You Want to Visit"* module from the visual reference was intentionally omitted per project requirements.

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `lib/features/plan_hub/presentation/new_trip_screen.dart` | Created | Standalone `NewTripScreen`, `_DestinationResultsList`, `_DurationPickerSheet`, and `_MonthCalendarGrid` widgets. |
| `lib/app/router.dart` | Modified | Registered `GoRoute(path: '/plan/new', name: 'new-trip')` on `rootNavigatorKey` **before** `/plan/:tripId` so `"new"` is never matched as a dynamic `tripId`. |
| `lib/features/plan_hub/presentation/plan_screen.dart` | Modified | Updated `_openCreateTripDialog()` to navigate via `context.push('/plan/new')` and removed the obsolete `_CreateTripDialog` widget & unused `PlanoraTextField` import. |
| `lib/features/ask_ai/presentation/ask_ai_screen.dart` | Modified | Updated `_consumePendingPrompt()` to reset `_activeConversationId = null` when receiving a `"Help me plan a ..."` handoff so `"Plan with AI"` always opens a clean new conversation. |
| `test/widget_test.dart` | Modified | Updated the mobile trip-creation test to exercise `/plan/new` + Flexible Days creation, and added a Desktop Web test for Specific Dates calendar range selection + `"Plan with AI"` handoff. |

## 3. Code Explanation
- **`_SelectedDestination` & `_kCuratedDestinations`**: Stores city, country, display label, subtitle, and `(lat, lng)` coordinates. Local curated destinations provide zero-latency autocomplete matches immediately while a `280ms` debounced call to `geoWeatherRepositoryProvider.searchPlaces(query: query)` enriches results with live Geoapify places and deduplicates by `city|country`.
- **`_DurationSelection`**: Discriminated selection object with two named constructors:
  - `_DurationSelection.specific({required DateTime this.startDate, required DateTime this.endDate})` → maps to `TravelDateMode.specificDates`.
  - `_DurationSelection.flexible({required int days})` → maps to `TravelDateMode.flexibleDuration` with `startDate = null`, `endDate = null`, and `tripDuration = 1..30`.
- **`_DurationPickerSheet`**: Adapts automatically to viewport breakpoints:
  - Compact Mobile (`context.isCompact`): opens as a `showModalBottomSheet` (`82%` height, top drag handle, `28px` top radius).
  - Tablet / Desktop Web (`!context.isCompact`): opens as a centered `Dialog` (`maxWidth: 480, maxHeight: 680`).
  - Header pill toggle (`Flexible Days`) switches seamlessly between `_MonthCalendarGrid` (12 scrollable months, local GMT timezone caption, past dates disabled, `Today` highlight, continuous rounded range pill band, strict `<= 30 days` guard) and `ListWheelScrollView` (1–30 day wheel with centered highlight pill and `+` / `−` buttons for mouse/keyboard users on Flutter Web).
- **Smart Currency & Auto Title**: `_detectDestinationCurrency()` maps the primary destination to its local ISO 4217 currency (`JPY`, `KRW`, `MYR`, `SGD`, `THB`, `IDR`, `TWD`, `HKD`, `EUR`, `GBP`, `CHF`, `AUD`, `USD`). `_buildAutoTripTitle()` generates clean titles such as `Tokyo 14-Day Trip` or `Tokyo & Kyoto 10-Day Trip`.

## 4. Implementation Logic
```mermaid
flowchart TD
  A["PlanScreen: Tap 'New Trip'"] --> B["Navigate to /plan/new (NewTripScreen)"]
  B --> C["Type Destination (Debounced Geoapify + Curated Catalog)"]
  C --> D["Add Destination Pill(s) (Multi-city supported)"]
  D --> E["Reveal 'How long would you like to stay?' + Pinned Bottom Bar"]
  E --> F{"Tap Duration Field"}
  F -->|"Flexible Days OFF"| G["12-Month Calendar Range Picker (1-30 days, no past dates)"]
  F -->|"Flexible Days ON"| H["1-30 Day 3D Wheel Picker + Steppers"]
  G --> I["Duration Summary Displayed"]
  H --> I
  I --> J{"User Action"}
  J -->|"Plan with AI"| K["Set pendingAiPromptProvider -> GoRouter /ask-ai (Fresh Conversation)"]
  J -->|"Confirm & Create"| L["TripRepository.createTrip() -> PushReplacement /plan/:tripId"]
```

## 5. Data Flow
1. **Destination Search:** `NewTripScreen` → `geoWeatherRepositoryProvider.searchPlaces(query: query)` (BFF `/api/v1/places/search` → Geoapify Autocomplete) merged with `_kCuratedDestinations`.
2. **Manual Creation:** `NewTripScreen` → `tripRepositoryProvider.createTrip(...)` → Cloud Firestore `trips/{tripId}` (or `OfflineDemoTripRepository`) → `context.pushReplacement('/plan/${created.id}')`.
3. **AI Planning Handoff:** `NewTripScreen` → `pendingAiPromptProvider.setPrompt(prompt)` → `context.go('/ask-ai')` → `AskAiScreen._consumePendingPrompt()` starts a new UID-isolated conversation pre-seeded with the chosen destination and Specific Dates or Flexible Days.

## 6. Technical Decisions
- **Why register `/plan/new` before `/plan/:tripId`?** GoRouter evaluates sibling routes in declaration order; placing `/plan/new` first ensures static path matching before the `:tripId` wildcard parameter.
- **Why never auto-fill default dates on `Confirm & Create`?** Planora's planning rules explicitly forbid inventing fake or default dates. If a user taps `Confirm & Create` before choosing dates or flexible days, the screen highlights a clear guidance banner and opens the Duration Picker directly.
- **Why provide `+` / `−` steppers alongside `ListWheelScrollView`?** While vertical wheel scrolling feels native on iOS/Android touchscreens, mouse and trackpad users on Flutter Web benefit from direct click controls as well.

## 7. Dependencies
- Reuses existing project dependencies only (`flutter_riverpod`, `go_router`, `intl`, `lucide_icons_flutter`) — zero new packages added.

## 8. Error Handling & Input Validation
- Blocks past calendar dates (`date.isBefore(_today)`).
- Rejects Specific Dates ranges exceeding 30 days with an inline error banner (`"Please choose a trip duration between 1 and 30 days."`).
- Clamps Flexible Days strictly within `1..30`.
- Catches Geoapify/network errors silently so curated destinations and `"Add '<custom>'"` always remain usable.
- Prevents double-submission with `_isCreating` loading state and shows inline feedback if Firestore persistence fails.

## 9. Testing Results
| Check | Command / Scenario | Result |
| :--- | :--- | :--- |
| **Static Analysis** | `flutter analyze` | **PASS** — `No issues found!` |
| **Mobile Compact Flow (`393×852`)** | `flutter test` (`test/widget_test.dart`): Tap `New Trip` → `/plan/new` → verify *"Places You Want to Visit"* absent → search `"Penang"` → select `Penang, Malaysia` → open Duration sheet → toggle `Flexible Days` → increment to `6 days` → `Confirm & Create` → lands on `Penang 6-Day Trip` → add Day 1 stop | **PASS** |
| **Desktop Web Flow (`1440×900`)** | `flutter test` (`test/widget_test.dart`): Tap `New Trip` → search `"Japan"` → add `Tokyo, Japan` → open calendar dialog → select 4-day date range (`Confirm · 4 days`) → tap `Plan with AI` → launches fresh `/ask-ai` conversation containing `Tokyo, Japan` | **PASS** |
| **Full Suite** | `flutter test` | **PASS** — **14/14** tests passed |
| **Flutter Web Release Build** | `flutter build web --release` | **PASS** — `√ Built build\web` (Wasm dry run succeeded) |

## 10. Known Limitations
- Multi-city destinations join city names into `destination.city` and center the route map on the primary (first) destination's coordinates; per-stop coordinates still render individually on `PlanoraRouteMap` once stops are added.
