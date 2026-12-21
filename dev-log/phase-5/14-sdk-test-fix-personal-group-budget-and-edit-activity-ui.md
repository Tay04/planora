# Phase 5.14 — Widget Test Fix, Personal vs. Group Budget Optimization & Edit Activity UI Cleanup

**Date:** 2026-12-20  
**Flutter SDK:** `3.50.3` (Dart `3.14.3`)  
**Firebase Project:** `planora-456d0` (`firestore.rules` deployed)

---

## 1. Widget Test Fix (`Phase 4 flow` — `StateError: Bad state: No element`)

### Root Cause
In `lib/features/ask_ai/presentation/widgets/phase4_ai_modals.dart`, the Parse Travel Link bottom sheet (`_ParseLinkDialog`) intentionally removed/commented out the secondary itinerary notes input (`ValueKey('parse-link-text-input')`) so that only the primary URL input (`ValueKey('parse-link-url-input')`, `Travel Blog URL`) and the `Extract` button (`ValueKey('parse-link-extract-btn')`) remain active inside the `DraggableScrollableSheet`.

`test/widget_test.dart` (line 1308) was still attempting to call `tester.enterText(find.byKey(const ValueKey('parse-link-text-input')), ...)`, causing `WidgetTester.showKeyboard` → `Iterable.single` to throw `StateError: Bad state: No element`.

### Fix
- Updated `test/widget_test.dart` in `Phase 4 flow: 6-step Travel Preferences wizard, Parse Link, Itinerary Judge & zero sample-demo vision buttons` to enter a valid travel blog URL into `ValueKey('parse-link-url-input')`, ensure `ValueKey('parse-link-extract-btn')` is visible inside the `DraggableScrollableSheet` viewport before tapping, and keep all Travel Preferences wizard, Parse Link extraction/import, and Overview assertions intact.
- Preserved all `FakeTripRepository` / `FakeProfileRepository` `permission-denied` retry tests and zero sample-demo vision checks.

---

## 2. Personal & Group Spending Budget and Splitting Logic Optimization

### Core Domain Rules
- **`lib/features/expense_tracker/domain/expense_models.dart`**:
  - Added `ExpenseItem.isPersonal` (`isPrivate || splitMode == ExpenseSplitMode.personal`) and `ExpenseItem.incurredMinorForUser(uid, settlementCurrency, rateToTarget: ...)` so `My Spending` strictly sums the logged-in user's Equal share + Manual share + own Personal expenses (distinguishing Paid Amount from Expense Share).
  - Added `TripBudgetBreakdown` and `ExpenseMath.computeTripBudgetBreakdown(...)`:
    - `PER_PERSON`: `Personal Budget = entered`, `Group Budget = Personal Budget × Number of Travellers`.
    - `TOTAL_GROUP`: `Group Budget = entered`, `Personal Budget = round(Group Budget ÷ Number of Travellers)`.
    - Always converts from the trip's `budgetCurrency` into `settlementCurrency` via live FX rates (`fxRatesProvider`) when currencies differ (no hardcoded rates).
  - Added `ExpenseMath.formatBudgetUsagePercent(spentMinor, budgetMinor)` formatting clean percentages (`10%`, `11.5%`, `9%`).
  - Hardened `ExpenseMath.computeMinimumCashFlow` to skip `exp.isPersonal` (`visibility == private || splitMode == personal`), guaranteeing `Balance = Paid Shared - Assigned Shared` sums to `0`.
- **`lib/features/plan_hub/domain/trip_models.dart`**:
  - Added `Trip.effectiveTravellerCount` strictly from `groupSize` (never `memberIds.length`), `Trip.isPerPersonBudget`, `Trip.effectiveBudgetCurrency`, `Trip.effectiveEnteredBudgetMinor`, and `Trip.resolveBudgetBreakdown(...)`.
- **`lib/features/plan_hub/data/trip_repository.dart`** & **`lib/features/plan_hub/presentation/widgets/edit_trip_budget_dialog.dart`**:
  - Extended `updateTripBudget` to atomically persist `ledgerConfig.budgetMinor`, `userBudgetMinor`, `budgetCurrency`, and `budgetType` (enforcing `ownerUid == createdBy`).
  - Updated `EditTripBudgetDialog` to prefill in the active Settlement Currency, display a `Per Person` / `Total Group` selector when `effectiveTravellerCount > 1`, and preview both Personal Budget and Group Budget live.
- **`lib/features/expense_tracker/presentation/overall_spending_screen.dart`**:
  - Renamed `Group Recorded` tab to **`Group Spending`**.
  - `My Spending` tab displays **`PERSONAL BUDGET`** and **`REMAINING BUDGET`** (or `OVER BUDGET`), using only the current user's incurred expenses (`Equal Share + Manual Share + own Personal`).
  - `Group Spending` tab displays **`GROUP BUDGET`** and **`BUDGET AFTER SHARED SPENDING`** (or `OVER BUDGET`), counts shared bills (`Equal` + `Manual`) once at full bill amount, excludes all `Personal` expenses, and displays the helper note: **`Includes shared expenses only. Private personal expenses are excluded.`**
  - Enhanced `_OverallSettlementCard` to display per-member Paid vs. Share net balances above minimum settlement transfers.
- **`lib/features/itinerary/presentation/trip_detail_screen.dart`**, **`lib/features/expense_tracker/presentation/expense_screen.dart`**, **`lib/features/expense_tracker/presentation/record_book_settings_screen.dart`**, and **`lib/features/ask_ai/presentation/ask_ai_screen.dart`**:
  - Aligned all budget displays, currency conversions, and AI trip creation with `Trip.resolveBudgetBreakdown(...)`.

### Privacy & Security Enforcement
- **`firebase/firestore.rules`** (deployed to `planora-456d0`):
  - Tightened `canReadExpense` and `expenses` `create` / `update` / `delete` rules so Personal/Private expenses (`visibility == 'private' || splitMode == 'personal'`) are strictly readable, editable, and deletable ONLY by their creator (`createdBy == request.auth.uid`) — not even the Trip Owner can view, edit, or delete another member's personal expenses.
  - Hardened `trips/{tripId}` `update` rule to block non-owners from modifying `ledgerConfig.budgetMinor`, `userBudgetMinor`, `budgetType`, and `budgetCurrency`.
- **`lib/features/expense_tracker/data/expense_repository.dart`** & **`lib/app/app_providers.dart`**:
  - Removed cross-user private expense watching (`sharedPersonalUids`) so clients strictly stream only `visibility == 'group'` and `visibility == 'private' && createdBy == uid`.

---

## 3. Edit Activity Bottom Sheet UI Cleanup

- **`lib/features/itinerary/presentation/widgets/itinerary_sheets.dart`**:
  - Removed the top-right `X` Close `IconButton` and its surrounding `Row`/`Expanded` next to `edit-activity-title-input` inside `_EditActivitySheet`, allowing the Activity Title field to span full width directly below the top Drag Handle.
  - Preserved the Drag Handle (swipe down to dismiss), location address row, notes input, time pill, `Clear time`, and `Save` button and all save/Firestore logic untouched.

---

## 4. Verification Results

- `firebase deploy --only firestore:rules --project planora-456d0`: **Compiled & released successfully**
- `flutter analyze`: **`No issues found!`**
- `flutter test`: **`71 / 71 tests passed`**
  - Fixed `Phase 4 flow: 6-step Travel Preferences wizard, Parse Link, Itinerary Judge & zero sample-demo vision buttons`
  - Added unit tests in `test/expense_split_utils_test.dart` covering Image 2 (`Per Person` & `Total Group` × `groupSize`, multi-currency FX conversion) and Image 3 (`Zhao Xin`, `Tay Zhao Xin`, `Group Spending`, and zero-sum `Group Settlement`)
  - Added widget tests in `test/widget_test.dart` covering `OverallSpendingScreen` Personal vs. Group Budget, strict personal expense privacy (hidden even from Trip Owner), and the Edit Activity Bottom Sheet without the top-right `X` Close icon.
