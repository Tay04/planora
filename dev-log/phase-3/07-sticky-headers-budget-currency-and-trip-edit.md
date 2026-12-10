# Phase 3.7 — Sticky Headers, Expense Trip Selector, Per-Trip Currency Display, Overview Budget Placement & Edit Trip Title

## 1. Feature Overview
Delivers six polish and functional improvements across **Plan**, **Trip Detail Overview**, **Expense**, and **Profile** screens while preserving Planora's **`A+B+D` Warm Architectural Utility** design system and English-only UI:
1. **Sticky Screen Titles:** Keeps the top header bar fixed while body content scrolls on **Plan**, **Expense**, and **Profile** across Android, iOS, and Flutter Web.
2. **Expense Screen Refinements:** Renames the header to **`Expense`**, removes the standalone **`Invite`** button below the header, and replaces horizontal trip chips with a **newest-first Trip Selector Card** that opens a vertical **Select Trip Plan** modal.
3. **Accurate Per-Trip Currency Formatting:** Replaces all hardcoded `$` symbols with `ExpenseMath.formatSymbolMinor(minor, currency)` so `JPY` (`¥`), `KRW` (`₩`), `MYR` (`RM`), `SGD` (`S$`), `EUR` (`€`), `GBP` (`£`), etc. render accurately everywhere.
4. **Consistent "Created with Planora AI" Card:** Ensures trips created via both `"Plan with AI"` and `"Confirm & Create"` show the same `Created with Planora AI` card and interaction in Overview.
5. **Relocated Per-Trip Budget Section:** Moves the Budget summary card off `PlanScreen` and into each trip's `Overview` section in exact order: **1. Created with Planora AI → 2. Budget → 3. Travel Expense**.
6. **Direct Edit Trip Title:** Adds an Edit pencil button on every trip card in `PlanScreen` (and in `TripDetailScreen`'s AppBar) opening a validated `Edit Trip Title` dialog (`Save` / `Cancel`) that persists to Firestore and syncs live across all views and collaborators.

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `lib/features/plan_hub/presentation/widgets/edit_trip_title_dialog.dart` | Created | Shared `showEditTripTitleDialog(context, trip)` with `Save` / `Cancel`, `2–80` character validation, and live Firestore `tripRepositoryProvider.updateTrip()` persistence. |
| `lib/features/expense_tracker/domain/expense_models.dart` | Modified | Added `ExpenseMath.formatSymbolMinor(int minor, String currency, {bool compact})` using `currencySymbolFor()` and `NumberFormat` grouping. |
| `lib/features/plan_hub/presentation/plan_screen.dart` | Modified | Converted top bar into a sticky header, removed `_BudgetPreviewStrip` from Plan Hub, and added `Edit trip title` pencil buttons to `_ActiveTripHeroCard` and `_TripListCard`. |
| `lib/features/itinerary/presentation/trip_detail_screen.dart` | Modified | Added `Edit trip title` action in `AppBar`, wired live `tripExpensesProvider(trip.id)` inside `_buildOverviewBody`, ordered cards as `Created with Planora AI` → `Budget` → `Travel Expense`, and replaced hardcoded `$` with `ExpenseMath.formatSymbolMinor()`. |
| `lib/features/expense_tracker/presentation/expense_screen.dart` | Modified | Added sticky `"Expense"` header across all states, removed standalone `"Invite"` button, sorted trips newest-first (`updatedAt DESC`), and replaced horizontal trip chips with a full-width selector card + `_TripPickerList` vertical bottom sheet / dialog. |
| `lib/features/profile/presentation/profile_screen.dart` | Modified | Pinned the `"Profile"` header above `Expanded(SingleChildScrollView)` so scrolling keeps the title fixed. |
| `lib/features/itinerary/presentation/widgets/planora_route_map.dart` | Modified | Cleaned up a doc-comment lint warning and restored `--dart-define=GEOAPIFY_TILE_KEY` (no hardcoded key in client source) using the `carto` tile style. |
| `test/widget_test.dart` | Modified | Updated Phase 3 Expense assertions (sticky `"Expense"`, no standalone `"Invite"`, vertical trip selector, Invite via Participants) and added a test verifying Overview card order, `RM` currency display on MYR trips, and `Edit Trip Title` live sync across Plan & Expense. |

## 3. Code Explanation & Implementation Logic
```mermaid
flowchart TD
  A["PlanScreen (Sticky Header)"] -->|"Tap Edit Icon"| B["EditTripTitleDialog (Save / Cancel)"]
  B -->|"updateTrip(title)"| C["Firestore trips/{tripId}"]
  C -->|"Live snapshots"| A
  C -->|"Live snapshots"| D["TripDetailScreen Overview"]
  C -->|"Live snapshots"| E["ExpenseScreen (Sticky 'Expense' Header)"]
  D --> F["1. Created with Planora AI"]
  F --> G["2. Budget (Per-trip Currency & Live Spend)"]
  G --> H["3. Travel Expense (Per-trip Currency)"]
  E --> I["Trip Selector Card (Newest First)"]
  I --> J["Vertical Select Trip Plan Modal (LATEST badge)"]
```

- **Sticky Header Pattern:** Each top-level tab screen (`PlanScreen`, `ExpenseScreen`, `ProfileScreen`) renders a `Column` with a fixed header `Container` (`PlanoraColors.canvas` + `1px` bottom border `PlanoraColors.border`) followed by `Expanded(child: SingleChildScrollView(...))`. This avoids nested scroll conflicts with `PlanoraAdaptiveScaffold` and works identically on Mobile, Tablet, and Flutter Web.
- **Per-Trip Live Budget Telemetry:** Inside `TripDetailScreen._buildOverviewBody()`, `ref.watch(tripExpensesProvider(trip.id))` computes live group spend in integer minor units for that exact trip (falling back to `trip.totalSpentMinor` while loading), then formats `TRIP SPENT`, `DAILY AVG`, `REMAINING`, and `TRAVEL EXPENSE` via `ExpenseMath.formatSymbolMinor(..., trip.ledgerConfig.baseCurrency)`.
- **Newest-First Expense Trip Selection:** `ExpenseScreen` sorts trips by `updatedAt` descending (`orderedTrips`) and defaults to `orderedTrips.first`, so any newly created or recently updated trip is immediately selected without scrolling horizontally.

## 4. Technical Decisions
- **Why keep `Edit Trip Title` in a dedicated reusable widget?** Both `PlanScreen` (hero card & list cards) and `TripDetailScreen` (`AppBar` & compact menu) invoke the exact same validation, loading state, error handling, and Firestore write path without code duplication.
- **Why use a vertical modal/dialog for selecting trips in Expense instead of an inline `DropdownButton`?** A vertical sheet/dialog comfortably fits long trip titles, destination city, date range, base currency, and a `LATEST` badge without text truncation on narrow mobile screens.

## 5. Dependencies
- Reuses existing packages (`flutter_riverpod`, `go_router`, `intl`, `lucide_icons_flutter`) — zero new dependencies added.

## 6. Error Handling & Security
- `EditTripTitleDialog` enforces `2–80` characters, trims whitespace, skips redundant Firestore writes if unchanged, and displays inline error feedback if a write fails.
- Removed a leftover hardcoded Geoapify tile key from `planora_route_map.dart` so all secrets remain outside client Dart code.

## 7. Verified Testing Results
| Check | Command / Scenario | Result |
| :--- | :--- | :--- |
| **Flutter Static Analysis** | `flutter analyze` | **PASS** — `No issues found!` |
| **Flutter Unit & Widget Tests** | `flutter test` | **PASS** — **17/17** passed (including Overview vertical order check `AI < Budget < Travel Expense`, `MYR` → `RM` currency symbol assertion, `Edit Trip Title` rename sync across Plan & Expense, sticky `"Expense"` header, removed `"Invite"` button, and newest-first vertical Trip Selector) |
| **Flutter Web Release Build** | `flutter build web --release` | **PASS** — `√ Built build\web` (Wasm dry run succeeded) |

## 8. Known Limitations
- Editing a trip's target budget amount directly inside the Overview Budget card is not yet a separate modal; budgets are set via AI itinerary generation or default trip creation and can be expanded in a later polish pass if desired.
