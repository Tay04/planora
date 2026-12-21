# Phase 5 — Expense Tracking, Dual-Currency Settlement, Date Bounds & Owner-Only Trip Budget

## Summary of Changes

Implemented all seven Expense & Budget enhancements end-to-end across Flutter UI, Riverpod state management, Firestore repositories, and Firebase Security Rules:

1. **Automatic Trip Plan Binding (`Open Expense Tracker`)**
   - Added `selectedExpenseTripIdProvider` (`SelectedExpenseTripIdNotifier`) in `lib/app/app_providers.dart`.
   - Updated `/expense` route in `lib/app/router.dart` to accept `tripId` query parameter and pass `initialTripId` into `ExpenseScreen`.
   - Updated `TripDetailScreen` (`overview-travel-expense-card` and `Open Expense Tracker` button) to set `selectedExpenseTripIdProvider` and navigate via `/expense?tripId=<tripId>`.
   - Updated `ExpenseScreen` to sync `_selectedTripId` with `initialTripId` and `selectedExpenseTripIdProvider`, resetting per-trip filters whenever the bound trip changes so expenses, budget, currencies, and members never mix across trips.

2. **Record Book Settings Auto-Save & Simplified ISO Currency UI**
   - Removed Info (`i`) icons and full currency names from `Recording Currency` and `Settlement Currency` rows in `RecordBookSettingsScreen`.
   - Displays full, untruncated titles on the left and ISO currency codes (`CNY`, `MYR`, `USD`, `JPY`, etc.) with a right chevron on the right.
   - Selecting a new currency immediately auto-saves to Firestore per trip (no Save button needed) with a loading indicator and clear English error feedback if saving or FX lookup fails.
   - When the Trip Owner changes `Settlement Currency` and a budget is already set, the budget is converted to the new settlement currency using live FX rates (aborting with an error toast rather than corrupting the budget if FX rates are unavailable).

3. **Recording Currency vs. Settlement Currency & Dual-Currency Display**
   - Updated `TripLedgerConfig` so `settlementCurrency` defaults to `baseCurrency` (Recording Currency) instead of hardcoded `'USD'`.
   - Extended `ExpenseItem` with `settlementCurrency`, `fxRateTimestamp`, `settledMinorFor(...)`, and `settledShareFor(...)` to prevent double conversion and keep original recorded amounts intact.
   - Added `isFallbackIdentity`, `hasValidRateFor`, and `strictRateToBase` to `FxRatesBundle` so missing/offline FX API calls never fabricate a 1:1 exchange rate.
   - Updated `LogExpenseModal`:
     - Defaults to the trip's **Recording Currency** (`baseCurrency`), while still allowing per-expense manual overrides without overwriting the trip default.
     - Converts original amounts into the trip's **Settlement Currency** (`settlementCurrency`) using live/cached Exchange Rate API data, storing original amount, original currency, settled amount, settlement currency, FX rate, and timestamp.
     - Displays an inline error banner with a **Retry** button and disables Save when FX rates are unavailable for cross-currency entries.
   - Updated `_ExpenseListTile` right column to show:
     - **Top**: Settled amount in `Settlement Currency` (larger bold Planora accent color).
     - **Bottom**: Original amount in `Recording Currency` (smaller muted gray), hidden automatically when Recording Currency equals Settlement Currency.
   - Unified `My Spending`, `Group Recorded`, `Overall Spending`, `Trip Budget`, `Remaining Budget`, category/daily charts, and `ExpenseMath.computeMinimumCashFlow` to calculate and display in `Settlement Currency`.

4. **Expense Date Restriction (`Log Expense`)**
   - Restricted `LogExpenseModal`'s date picker (`firstDate`, `lastDate`) strictly to `[trip.startDate, trip.endDate]` inclusive for dated trips.
   - Automatically clamps the default date to the nearest valid date inside the trip window when today falls outside the trip period, and re-clamps if the active trip changes.
   - Added explicit save-time validation rejecting any out-of-range date with a clear English message.

5. **Overall Spending UI Cleanup**
   - Removed the redundant top-right currency badge from `OverallSpendingScreen`'s `AppBar.actions` while preserving Back navigation, title, `My Spending` / `Group Recorded` switcher, and currency symbols on all monetary values.

6. **Owner-Only Trip Budget Editing (UI + Repository + Security Rules)**
   - Restricted Trip Budget editing strictly to the trip **Owner** (`trip.isOwner(currentUid)`) in:
     - `TripDetailScreen` (`overview-budget-card` — hides pencil icon and disables tap for both Editors and Viewers).
     - `OverallSpendingScreen` (`overall-edit-budget-tile` — hides pencil icon and disables tap for both Editors and Viewers).
     - `EditTripBudgetDialog` (validates Owner role and passes `ownerUid` to `TripRepository.updateTripBudget`).
     - `TripRepository.updateTripBudget` (verifies `createdBy == ownerUid` before writing to Firestore).
     - `firebase/firestore.rules` (enforces `isTripOwner(...)` whenever `ledgerConfig.budgetMinor` or `userBudgetMinor` changes, while preserving Editors' ability to log/split expenses and update itinerary stops).

## Modified Files

- `lib/app/app_providers.dart`
- `lib/app/router.dart`
- `lib/features/plan_hub/domain/trip_models.dart`
- `lib/features/plan_hub/data/trip_repository.dart`
- `lib/features/plan_hub/presentation/widgets/edit_trip_budget_dialog.dart`
- `lib/features/itinerary/presentation/trip_detail_screen.dart`
- `lib/features/expense_tracker/domain/expense_models.dart`
- `lib/features/expense_tracker/data/fx_invite_repository.dart`
- `lib/features/expense_tracker/presentation/record_book_settings_screen.dart`
- `lib/features/expense_tracker/presentation/expense_screen.dart`
- `lib/features/expense_tracker/presentation/widgets/log_expense_modal.dart`
- `lib/features/expense_tracker/presentation/overall_spending_screen.dart`
- `firebase/firestore.rules`
- `test/helpers/test_fakes.dart`
- `test/widget_test.dart`

## Verification & Test Results

- `flutter analyze`: **0 issues found**.
- `flutter test`: **48/48 tests passed**, including 3 new end-to-end widget tests verifying:
  - Auto-binding exact Trip ID from `Open Expense Tracker`, ISO-only Record Book Settings auto-save (no info icons), and removal of top-right currency pill on Overall Spending.
  - Dual-currency `CNY → MYR` logging, storage of `settlementCurrency` & `fxRateTimestamp`, dual-line right-column display, trip date bounds clamping `[Dec 20, Dec 24]`, and FX-unavailable Retry/block behavior.
  - Strictly Owner-only Trip Budget editing across Plan Screen, Overall Spending Screen, and Repository guard (hidden and rejected for Editor & Viewer; working and syncing for Owner).

## Deployment Note

Deploy the updated Firestore Security Rules so the Owner-only budget rule and optional `settlementCurrency` / `fxRateTimestamp` fields take effect in production:

```bash
firebase deploy --only firestore:rules
```
