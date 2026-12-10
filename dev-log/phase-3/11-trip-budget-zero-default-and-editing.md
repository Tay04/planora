# Phase 3 — Trip Budget Zero Default & Edit Budget Dialog

## 1. Feature & Bug Overview

This update resolves a default-budget bug on manually created trips and introduces full manual Trip Budget editing across Planora:

1. **Zero Default Budget for Blank Manual Trips**:
   - Previously, creating a new blank Trip Plan without AI (via `NewTripScreen` -> `"Confirm & Create"`) inherited a hardcoded `budgetMinor: 45000` default from `TripLedgerConfig` and `TripRepository.createTrip()`, causing Remaining Budget to display `RM 450` / `RM 450.00 left` (or `450` in any destination currency) even though no budget had been set.
   - Manually created blank trips now default strictly to `0` minor units (`RM 0` / `RM 0.00 left`, `¥0`, `S$0`, etc.).
2. **Manual Budget Editing for All Trips (AI-Generated & Manual)**:
   - Tapping the **Trip Budget** card on `TripDetailScreen` (Overview tab) now opens the **Edit Trip Budget** dialog instead of navigating away to the Expense screen.
   - The **Trip Budget** metric tile on `OverallSpendingScreen` (Expense -> My Spending) also opens the same **Edit Trip Budget** dialog so users can adjust budgets from either workflow.
   - Saving updates `ledgerConfig.budgetMinor` atomically in Firestore and recalculates Remaining Budget in real time across Plan and Expense screens without modifying any existing expenses or group splits.

---

## 2. Files Created / Modified

| File | Purpose |
|---|---|
| `lib/features/plan_hub/domain/trip_models.dart` | Changed `TripLedgerConfig.budgetMinor` constructor and `fromMap()` fallback default from `45000` to `0`. |
| `lib/features/plan_hub/data/trip_repository.dart` | Changed `createTrip()` default `budgetMinor` from `45000` to `0` and added targeted `updateTripBudget(String tripId, int budgetMinor)` to `TripRepository`, `FirestoreTripRepository`, and `OfflineDemoTripRepository`. |
| `lib/features/plan_hub/presentation/new_trip_screen.dart` | Explicitly passed `budgetMinor: 0` when manually creating a blank Trip Plan without AI. |
| `lib/features/ask_ai/presentation/ask_ai_screen.dart` | Replaced legacy `45000` fallback with `0` when an AI route card carries no budget estimate. |
| `lib/features/plan_hub/presentation/widgets/edit_trip_budget_dialog.dart` | Created reusable `EditTripBudgetDialog` and `showEditTripBudgetDialog()` helper with Save/Cancel, strict numeric validation, currency symbol/ISO display, live Remaining Budget preview, and Firestore persistence. |
| `lib/features/itinerary/presentation/trip_detail_screen.dart` | Changed `overview-budget-card` `onTap` from `context.go('/expense')` to `_openEditBudgetDialog(trip, spentMinor)`, updated footer label to `Trip Budget ($currency)` with a Lucide pencil icon, and refined zero-budget progress ratio handling. |
| `lib/features/expense_tracker/presentation/overall_spending_screen.dart` | Made the `TRIP BUDGET` tile tappable (`overall-edit-budget-tile`) to open `EditTripBudgetDialog` and refined zero-budget over-spend progress text (`No budget set`). |
| `test/widget_test.dart` | Updated blank Penang trip assertion to `RM 0.00 left` (zero `450`) and added an end-to-end test covering blank-trip zero default, dialog validation, Cancel/Save, Plan & Expense real-time sync, and editing an AI-generated trip with existing expenses. |

---

## 3. Code Explanation & Implementation Logic

### 3.1 Atomic Firestore Budget Persistence (`trip_repository.dart`)

```dart
@override
Future<void> updateTripBudget(String tripId, int budgetMinor) async {
  await _trips.doc(tripId).update({
    'ledgerConfig.budgetMinor': budgetMinor < 0 ? 0 : budgetMinor,
    'updatedAt': FieldValue.serverTimestamp(),
  });
}
```

- **Why a targeted dot-path update (`ledgerConfig.budgetMinor`) instead of rewriting the whole `Trip` document?**
  - Leaves `totalSpentMinor`, `stopCount`, `members`, `memberIds`, and `personalVisibilityByUid` completely untouched, eliminating race conditions with concurrent expense logging or privacy toggles.
  - Passes `firestore.rules` `allow update` for both trip owners and collaborative editors without touching immutable fields (`createdBy`, `memberIds`, `members`).
  - Never modifies any documents inside `trips/{tripId}/expenses/*`, guaranteeing zero impact on existing expenses or split shares.

### 3.2 Edit Trip Budget Dialog Validation & Live Preview (`edit_trip_budget_dialog.dart`)

```mermaid
flowchart TD
  A["Tap Trip Budget Card (Plan Overview) or Tile (Overall Spending)"] --> B["Open EditTripBudgetDialog"]
  B --> C["User enters amount in trip base currency"]
  C --> D["Live preview recalculates Remaining / Over Budget vs Trip Spent"]
  D --> E{"User action"}
  E -- Cancel --> F["Close dialog with null (no write)"]
  E -- Save --> G{"Validate input"}
  G -- Invalid --> H["Show inline error (empty / non-numeric / negative / > 2 decimals / > limit)"]
  G -- Valid --> I["Convert to integer minor units: (parsed * 100).round()"]
  I --> J["updateTripBudget(tripId, newBudgetMinor) -> Firestore"]
  J --> K["Firestore snapshots push updated Trip to Plan & Expense streams"]
```

- **Validation rules**:
  - Rejects empty input, non-numeric input, negative amounts (`< 0`), more than 2 decimal places, and values exceeding `100,000,000` major units.
  - Accepts `0` so users can intentionally clear a budget back to `0`.
  - Converts strictly to integer minor units (`(parsed * 100).round()`) to match `ExpenseMath` and prevent floating-point drift.

---

## 4. Data Flow

1. User taps **Trip Budget** on `TripDetailScreen` (or `TRIP BUDGET` on `OverallSpendingScreen`).
2. `showEditTripBudgetDialog()` displays `EditTripBudgetDialog` on the root Navigator (`useRootNavigator: true`).
3. On **Save**, `tripRepositoryProvider.updateTripBudget(tripId, newBudgetMinor)` updates `trips/{tripId}.ledgerConfig.budgetMinor` in Cloud Firestore (or in-memory `OfflineDemoTripRepository` in Demo Mode).
4. Both `tripDetailProvider(tripId)` and `tripsStreamProvider` immediately emit the updated `Trip`.
5. `TripDetailScreen` (Overview) and `OverallSpendingScreen` (Expense) recalculate `remainingMinor = budgetMinor - spentMinor` and re-render with the trip's configured currency symbol and ISO code.

---

## 5. Technical Decisions & Dependencies

- **No new dependencies added**: Built using existing Flutter `AlertDialog`, `TextField`, `FilteringTextInputFormatter`, Riverpod `ConsumerStatefulWidget`, `ExpenseMath`, and Lucide SVG icons (`lucide_icons_flutter`).
- **Travel Expense card preserved**: Card #3 (`overview-travel-expense-card` + `"Open Expense Tracker"`) remains dedicated to navigating to `/expense`, giving clear separation between editing the budget and logging/viewing expenses.

---

## 6. Error Handling

- Invalid user inputs display inline validation errors under the `Budget Amount` field without closing the dialog.
- Firestore write failures catch exceptions, reset `_saving = false`, and show the error message inside the dialog so users can retry or cancel safely.

---

## 7. Testing Results

| Check / Test | Command | Actual Result |
|---|---|---|
| Static Analysis | `flutter analyze` | `No issues found!` |
| Full Automated Test Suite | `flutter test` | **21/21 tests passed** |
| Trip Budget End-to-End Test | `Trip Budget: blank manual trip defaults to RM 0, tapping Trip Budget opens Edit Budget Dialog, validates, saves & syncs across Plan and Expense` | Passed: blank Penang trip showed `Trip Budget (MYR)` + `RM 0.00 left` (no `450`); tapping opened `Edit Trip Budget` dialog; empty/negative validation & Cancel verified; saving `1500.50` updated Plan Overview (`RM 1,500.50 left`) and Expense Overall Spending (`RM 1,500.50`); editing from Overall Spending to `2000` updated to `RM 2,000.00`; editing AI-generated Singapore trip (`S$348.50` spent) to `1000` recalculated to `S$651.50 left` with zero exceptions. |
| Production Web Build | `flutter build web --release` | `√ Built build\web` |

---

## 8. Known Limitations

- Existing manually created trips saved to Firestore *prior* to this fix that already stored `budgetMinor: 45000` keep their stored value until the user taps **Trip Budget** to update or reset them to `0`; all newly created blank trips start at `0`.
- Currency code changes remain managed in **Record Book Settings** (`/expense/:tripId/settings`), while **Edit Trip Budget** edits the amount in the trip's active base currency.
