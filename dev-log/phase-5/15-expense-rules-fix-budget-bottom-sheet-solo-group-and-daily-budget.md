# Phase 5.15 — Expense Permission Fix, Budget Management Simplification, Solo/Group Adaptation & Daily Budget

**Date:** 2026-12-20  
**Flutter SDK:** `3.50.3` (Dart `3.14.3`)  
**Firebase Project:** `planora-456d0` (`firestore.rules` deployed)

---

## 1. Root Cause & Fix — Expense Load `permission-denied` Error (Image 1)

### Root Cause
In `firebase/firestore.rules`, `canReadExpense` previously checked:
```js
(!isPersonalExpenseData(expenseData) && expenseData.visibility == 'group')
  || expenseData.createdBy == request.auth.uid
```
Because Firestore Security Rules are **not query filters**, Firestore's static query planner rejected `FirestoreExpenseRepository`'s query `.where('visibility', isEqualTo: 'group')` with `[cloud_firestore/permission-denied] Missing or insufficient permissions` — the query constrained only `visibility == 'group'`, not `splitMode != 'personal'`.

Additionally, when `tripExpensesProvider` emitted an error, `ExpenseScreen` displayed raw Firebase technical error text with no Retry button and still showed `RM 0.00` in the `My Spending` summary card.

### Fix
- **`firebase/firestore.rules`** (deployed to `planora-456d0`):
  - Made `canReadExpense` statically provable for BOTH `.where('visibility', '==', 'group')` and `.where('visibility', '==', 'private').where('createdBy', '==', uid)`:
    ```js
    function canReadExpense(expenseData) {
      return expenseData.visibility == 'group'
        || expenseData.createdBy == request.auth.uid;
    }
    ```
  - Enforced invariant on `create` and `update`: `splitMode == 'personal'` MUST have `visibility == 'private'` and `paidBy == request.auth.uid`, while shared splits (`equal`/`exact`) MUST have `visibility == 'group'`. Personal expenses can NEVER leak into group queries and remain strictly private to their creator (not even the Trip Owner can read, edit, or delete another member's personal expenses).
  - Protected `groupSize` alongside `ledgerConfig.budgetMinor`, `userBudgetMinor`, `budgetType`, and `budgetCurrency` as Owner-only fields on `trips/{tripId}` updates.
- **`lib/features/expense_tracker/presentation/expense_screen.dart`** & **`overall_spending_screen.dart`**:
  - Added friendly English error mapping (never exposes raw `[cloud_firestore/...]` strings), added a working **`Retry`** CTA (`ref.invalidate(tripExpensesProvider(tripId))`), and replaced misleading `RM 0.00` with **`Unavailable`** while in an error state.

---

## 2. Parse Travel Link Bottom Sheet Layout Fix (Image 2–3)

- **`lib/features/ask_ai/presentation/widgets/phase4_ai_modals.dart`**:
  - Replaced the fixed low-height `DraggableScrollableSheet(initialChildSize: 0.28)` with a self-sizing `showModalBottomSheet` (`constraints: maxWidth 640`, `maxHeight: 85%`, `SafeArea`, keyboard `viewInsetsOf` padding, `Flexible(SingleChildScrollView)`), matching the Edit Activity Bottom Sheet (Image 3).
  - Top Drag Handle supports swipe-down dismissal; both the `Travel Blog URL` input and `Extract` button are fully visible on Desktop Web and Mobile, scrolling cleanly when extracted stops exceed available height.

---

## 3. Edit Trip Budget Bottom Sheet & Smart Type Switching (Image 3–4)

- **`lib/features/plan_hub/presentation/widgets/edit_trip_budget_dialog.dart`**:
  - Redesigned from a centered `AlertDialog` into a clean **Bottom Sheet** matching Edit Activity Bottom Sheet:
    - Top Drag Handle (swipe down / tap backdrop to dismiss without saving; Cancel button removed).
    - Displays `Edit Trip Budget` title and current `Number of Travellers` (`effectiveTravellerCount`).
    - **Group Trips (2+ travellers)**: `Per Person` / `Whole Group` segmented selector with **zero-drift canonical conversion** — switching between `Per Person` and `Whole Group` automatically converts the input amount (`RM 1,500 ↔ RM 3,000` for 2 travellers) while keeping the underlying Personal Budget and Group Budget unchanged until the user manually edits the amount.
    - **Solo Trips (1 traveller)**: hides `Per Person` / `Whole Group` and shows a direct `Trip Budget` input.
    - Displays ONLY `Personal Budget` and `Group Budget` (removed Shared Spending, Remaining Budget, and Budget Usage clutter).
    - Full-width primary **`Save`** button at the bottom.
- **`lib/features/itinerary/presentation/plan_settings_screen.dart`**:
  - Added an Owner-only `Number of Travellers` stepper (`1–50`). When changing traveller count on a trip with a budget > 0, prompts the Owner with a **Confirm Budget Recalculation** dialog showing updated Personal & Group Budgets without altering existing expenses or split records.

---

## 4. Solo Trip vs. Group Trip Adaptation

- **`lib/features/plan_hub/domain/trip_models.dart`**:
  - `effectiveTravellerCount` uses planned `groupSize` when configured (never `memberIds.length`); falls back to `memberIds.length` only for legacy trips with `groupSize == null`.
  - Added `Trip.isSoloTrip` (`effectiveTravellerCount <= 1`).
- **Solo Trip UI**:
  - `EditTripBudgetDialog`: hides `Per Person` / `Whole Group`, displays `Trip Budget`.
  - `OverallSpendingScreen`: hides `Shared Spending` tab and displays `My Spending` only.
  - `ExpenseScreen`: hides `Group` filter chip.
  - `LogExpenseModal`: defaults to `Personal` (`visibility: private`), hides `Equal` and `Manual` split options.
- **Group Trip UI**:
  - Preserves `Per Person` / `Whole Group`, `My Spending` & `Shared Spending`, and `Equal`, `Manual`, and `Personal` split options.

---

## 5. My Spending, Shared Spending & Daily Budget

- **`lib/features/expense_tracker/domain/expense_models.dart`**:
  - Added `DailyBudgetMetrics` and `ExpenseMath.computeDailyBudget(...)`:
    - `Original Daily Budget = Personal Budget ÷ Total Trip Days`
    - `Remaining Budget per Day = My Remaining Budget ÷ Remaining Trip Days`
    - Upcoming uses full trip days; In Progress includes today; Completed hides Remaining Budget per Day; Flexible Dates shows Original Daily Budget only; Over Budget renders a warning state with exact overage; zero budget/days handled safely.
  - Added `fxConversionMissing` flag to `TripBudgetBreakdown` so missing FX rates surface an explicit English retry banner instead of silently returning unconverted amounts.
- **`lib/features/expense_tracker/presentation/overall_spending_screen.dart`**:
  - Renamed tab to **`Shared Spending`** with disclaimer: **`Includes shared expenses only. Personal expenses are private.`**
  - **`My Spending`**: shows `MY TOTAL SPENDING`, `MY BUDGET`, `MY REMAINING BUDGET`, `SHARED EXPENSES` (user's share), `PERSONAL EXPENSES` (private), `DAILY BUDGET` card, Spending by Category, Daily Spending, and Top Spending.
  - **`Shared Spending`**: shows `TOTAL SHARED SPENDING`, `GROUP BUDGET`, `BUDGET AFTER SHARED SPENDING`, Spending by Category, Daily Spending, Top Spending, and `GROUP SETTLEMENT` (Paid vs. Share balances + minimum transfers).
- **`lib/features/itinerary/presentation/trip_detail_screen.dart`**:
  - Overview Budget Card aligns Solo Trips to `Personal Budget` + `My Spending` and Group Trips to `Group Budget` + `Shared Spending`.

---

## 6. Verification Results

- `firebase deploy --only firestore:rules --project planora-456d0`: **Compiled & deployed cleanly**
- `flutter analyze`: **`No issues found!`**
- `flutter test`: **`76 / 76 tests passed`**
  - Unit tests in `test/expense_split_utils_test.dart`: Per Person / Whole Group × `groupSize`, multi-currency FX conversion + missing FX guard, Image 3 complete scenario, and Daily Budget table (`RM1,500 / 5 days = RM300`, `RM750 / 3 remaining days = RM250`) + Upcoming / Completed / Flexible / Over Budget / Zero edge cases.
  - Widget tests in `test/widget_test.dart`: Edit Trip Budget Bottom Sheet smart switching (`Per Person 1500 ↔ Whole Group 3000 → manual 2000`), Solo Trip UI adaptation, Expense permission-denied friendly error + Retry (zero raw Firebase strings / zero `RM 0.00`), Overall Spending `My Spending` + `Shared Spending` + `Daily Budget`, and strict personal privacy.
