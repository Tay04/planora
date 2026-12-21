# Phase 5 — Mobile UI Fixes, Per-Member Budget Management & Ask AI NLU Upgrade

## Overview

This update resolves mobile truncation issues across Overall Spending, Expense Records, and the Plan Upcoming Hero Card, upgrades Budget Management to support independent per-member budgets with dynamic Group Budget summation and Owner proportional redistribution (enforced in UI, Repository, and Firestore Security Rules), improves Edit Budget entry-mode auto-selection, upgrades Ask AI natural-language budget parsing, and eliminates duplicate Ask AI action buttons.

---

## 1. Mobile Responsive Display Fixes

### 1.1 Daily Budget (`OverallSpendingScreen`)
- **File**: `lib/features/expense_tracker/presentation/overall_spending_screen.dart`
- **Root Cause**: `_BudgetMetricTile` previously enforced `maxLines: 1, overflow: TextOverflow.ellipsis` inside a fixed two-column row, truncating `RM 500.00 / day` to `RM 500.00 / d...` on compact mobile viewports.
- **Fix**:
  - Updated `_BudgetMetricTile` with `allowWrap: true` and responsive typography (`15px` below `165px` width, `16px` above) so currency amounts and `/ day` never truncate with ellipses in either **My Spending** or **Shared Spending**.
  - Wrapped `_DailyBudgetCard` metrics in `LayoutBuilder`: stacks **Original Daily Budget** and **Remaining Budget / Day** vertically below `360px` card width (mobile) and preserves side-by-side layout on Web/Desktop.

### 1.2 Expense Record Tile (`ExpenseScreen`)
- **File**: `lib/features/expense_tracker/presentation/expense_screen.dart`
- **Root Cause**: `_ExpenseListTile` combined payer, split mode, participant count, and date/time into one single-line string (`Paid by TZX · Equal (2) · Dec ...`).
- **Fix**: Added responsive `LayoutBuilder` (`< 460px` mobile vs `>= 460px` Web):
  - **Mobile**: Multi-line left column with Title + Category pill in `Wrap`, Line 2 `Paid by TZX · Equal (2)`, Line 3 `Dec 22 · 03:00`, and right-aligned Settlement + Original amounts with **no category label below the amount**.
  - **Web**: Preserves the existing horizontal layout.

### 1.3 Plan Upcoming Hero Card (`PlanScreen`)
- **File**: `lib/features/plan_hub/presentation/plan_screen.dart`
- **Root Cause**: `_ActiveTripHeroCard` rendered places, date range, and duration on one line, clipping `3 Days, 2 Nights` on narrow mobile screens.
- **Fix**: Added `LayoutBuilder` (`< 360px` inner width):
  - **Mobile**: Renders Line 1 (`15 places · Dec 22 - Dec 24, 2026`) and Line 2 (`3 Days, 2 Nights`) cleanly without ellipsis.
  - **Web**: Preserves the single-line layout.

---

## 2. Per-Member Budget Management & Dynamic Group Budget

### 2.1 Domain & Math
- **Files**:
  - `lib/features/expense_tracker/domain/expense_models.dart`
  - `lib/features/plan_hub/domain/trip_models.dart`
- **Changes**:
  - Added `memberBudgetsMinor: Map<String, int>` and `unjoinedSlotBudgetMinor: int?` to `TripLedgerConfig`.
  - Updated `Trip.resolveBudgetBreakdown({ fxRateToSettlement, currentUid })` so `Group Budget = Sum(joined members' individual budgets) + (unjoined planned travellers × reserved slot budget)`.
  - Added `ExpenseMath.redistributeGroupBudget(...)` using proportional scaling with largest-remainder minor-unit reconciliation (or equal split when previous group budget is `0`), guaranteeing exact cent totals.

### 2.2 Permissions & Firestore Security Rules
- **Files**:
  - `lib/features/plan_hub/data/trip_repository.dart`
  - `firebase/firestore.rules`
  - `lib/features/expense_tracker/presentation/record_book_settings_screen.dart`
- **Changes**:
  - Added `updateMyMemberBudget(...)` using targeted Firestore dotted field updates (`ledgerConfig.memberBudgetsMinor.<uid>`) so concurrent member edits never overwrite each other.
  - Added Owner-only `updateWholeGroupBudget(...)` persisting redistributed `memberBudgetsMinor`, `unjoinedSlotBudgetMinor`, and `budgetMinor`.
  - Updated `firebase/firestore.rules` with `isSelfMemberBudgetUpdateOnly()` so **Owner, Editor, and Viewer** can edit only their own `ledgerConfig.memberBudgetsMinor[request.auth.uid]` while **only Owner** can edit Whole Group Budget. Deployed to Firebase project `planora-456d0`.
  - Updated `RecordBookSettingsScreen` to convert `memberBudgetsMinor` and `unjoinedSlotBudgetMinor` via live FX rates whenever Owner changes Settlement Currency.

### 2.3 Edit Budget Entry-Mode Auto-Selection & Proportional Preview
- **Files**:
  - `lib/features/plan_hub/presentation/widgets/edit_trip_budget_dialog.dart`
  - `lib/features/expense_tracker/presentation/overall_spending_screen.dart`
  - `lib/features/itinerary/presentation/trip_detail_screen.dart`
- **Changes**:
  - Added `EditBudgetEntryMode { myBudget, groupBudget, tripOverview }`:
    - `My Spending → MY BUDGET` opens in **Per Person** (`My Budget`) mode with the current user's budget (accessible to Owner, Editor, and Viewer; non-Owners are locked to personal budget with no Whole Group toggle).
    - `Shared Spending → GROUP BUDGET` and `Trip Overview → Trip Budget` open in **Whole Group** mode (Owner only; pencil icon hidden and tap disabled for Editor/Viewer).
  - Switching between `Per Person` and `Whole Group` (Owner) never corrupts saved budgets.
  - When Owner edits Whole Group Budget, a live **Proportional member budget adjustment** preview displays each member's `before → after` budget prior to confirmation.

---

## 3. Ask AI Budget NLU & Action Button Deduplication

### 3.1 Natural-Language Budget Parser
- **File**: `backend/src/services/ai/planningEngine.ts`
- **Root Cause**: `_extractBudgetAndCurrency` anchored bare numbers to `^...$` with only `per person|total|each`, causing inputs like `3k for group`, `3k for a group`, and `3000 for group` to fail extraction.
- **Fix**:
  - Expanded case-insensitive scope recognition for `TOTAL_GROUP` (`for group`, `for a group`, `whole group`, `for everyone`, `for all`, `total`, `combined`, etc.) and `PER_PERSON` (`per person`, `per pax`, `each`, `pp`, `/person`, etc.).
  - Supported compact abbreviations (`1k`, `1.5k`, `2.5k`, `3k`, `RM3k`, `SGD 2.5k`, `Around RM5k total`) anywhere in a turn without colliding with day/traveller counts.
  - Updated currency follow-up copy to warm, context-aware prompts (`"Got it! Your total group budget is 3,000. Which currency would you like to use?"`).

### 3.2 Deduplicated Action Buttons
- **Files**:
  - `backend/src/services/ai/planningEngine.ts`
  - `lib/features/ask_ai/presentation/ask_ai_screen.dart`
- **Root Cause**: Backend emitted both `uiAction: 'BUDGET_TYPE_SELECTOR'` and `suggestions: ['Per Person', 'Total Group']`, causing two button sets to render simultaneously.
- **Fix**:
  - Backend now returns `suggestions: []` for `budgetType`.
  - Renamed secondary button label to **`Whole Group`** (`Per Person` | `Whole Group`).
  - Added `_semanticActionKey` and `_deduplicateAiSuggestions` on the frontend to suppress any suggestion semantically covered by `uiAction` or duplicated within `suggestions`.

---

## 4. Verification Results

- **Firestore Security Rules Deployment**: `firebase deploy --only firestore:rules --project planora-456d0` — compiled and deployed cleanly.
- **Backend Tests (`npm test` in `backend/`)**: **46 / 46 passed** (9 test files, including all 7 Image 15 budget NLU inputs and zero duplicate `budgetType` suggestions).
- **Flutter Static Analysis (`flutter analyze`)**: **0 issues found**.
- **Flutter Test Suite (`flutter test`)**: **82 / 82 passed** (unit + widget tests covering dynamic per-member Group Budget summation, Owner proportional redistribution, mobile 390px Daily Budget / Expense Tile / Hero Card layouts, Owner/Editor budget permissions, entry-mode auto-selection, and Ask AI deduplicated `Per Person` / `Whole Group` buttons).
