# Phase 5.18 — Expense Module Upgrade with Place-Based Pricing Integration

## Overview
Upgraded Planora's **Expense Module** and **Trip Planning** linkage around the existing DeepSeek Official Search & Fetch **Place-Based Pricing** pipeline so users seamlessly connect real AI-researched reference prices, itinerary activities, actual logged expenses, personal/group budgets, spending analytics, and minimum-cash-flow settlement.

---

## Key Changes

### 1. Expense Home UI (`expense_screen.dart`)
- **Upgraded My Spending Card**: Retains Planora's soft blue card and budget mascot while surfacing:
  - `My Spending` (current user's incurred total in Settlement Currency)
  - `My Budget` & `Remaining Budget` (or `Over Budget`)
  - `Budget Usage Progress Bar` + `% used`
  - `View overall spending` chevron linking to Overall Spending Screen
- **Two Segmented Tabs Below My Spending Card**:
  - **Transactions** (default): Preserves `All` / `Group` / `Private` and Category filters, actual expense list (enhanced with `PRE-TRIP` and linked-place context), Empty State, and Error State.
  - **Planned Costs**: Hides transaction-only filters and reads saved `PlacePricing` directly from `tripStopsProvider(tripId)` (zero DeepSeek API calls). Groups stops into **Expandable Day Sections (Accordion UI)** — all collapsed by default, showing Day Number pill (`Day 1`, `Day 2`, ...), full date (`9 January 2027`), day activity count (`5 activities`), and a smoothly rotating Chevron Down/Up icon (`AnimatedRotation` + `AnimatedSize`, `260ms`, `Curves.easeInOutCubic`). Multiple days can be expanded independently, switching trips resets expanded states cleanly, and expanded cards preserve Place Image, Place Name, Category, Reference Price (`FREE`, `FIXED`, `FROM`, `RANGE`, `OPTIONAL`, `UNKNOWN`), Pricing Status, Source Link, `Expense logged` / `View expenses (N)` status, and `Log Expense` button.

### 2. Smart Log Expense (`log_expense_modal.dart`)
- **Entry Points**: `Expense → Planned Costs → Log Expense`, `Trip Planning → Activity Card → Log Expense`, and ordinary `+ Log Expense`.
- **Auto-Prefill from Linked Place**: Prefills Expense Name, mapped Category, local Currency, scheduled Activity Date, linked `activityId`/`activityName`/`activityCategory`, and immutable `ReferencePriceSnapshot`.
- **Strict Reference vs. Actual Separation**: Displays a dedicated **Reference Price Banner** while keeping Actual Amount at `0` for explicit user input (never auto-filling reference price as actual paid).
- **Optional Link to Place**: Ordinary `+ Log Expense` includes an optional **Link to Place** picker backed by `tripStopsProvider` (also allows unlinking or retaining historical context if a stop was removed from the itinerary).
- **Pre-Trip Expense & Independent Payment Date**: Added a **Pre-Trip** payment toggle (auto-enabled for `Pre-Trip` category or payment dates prior to `trip.startDate`) allowing payment dates up to 1 year before `trip.startDate` without overwriting the scheduled `activityDate`.

### 3. Trip Planning Live Sync (`trip_detail_screen.dart`, `planora_pricing_row.dart`, `linked_place_expenses_sheet.dart`)
- Activity cards watch `tripExpensesProvider(tripId)` and automatically display green `Expense logged · View` / `View expenses (N)` badges alongside `Log Expense` whenever one or more expenses are linked to a stop.
- Tapping `View expenses` opens `showLinkedPlaceExpensesSheet`, displaying all expenses the current user is permitted to view for that place (strictly respecting personal privacy), with edit, delete, and **Log Another Expense** actions.
- Supports multiple expenses per stop (e.g. Tickets + Food + Shopping) and preserves historical expenses intact if a stop is deleted or replaced in Trip Planning.

### 4. Overall Spending — Reference vs. Actual (`overall_spending_screen.dart`, `expense_models.dart`)
- Added a concise **Reference vs. Actual** card (`ExpenseMath.computeReferenceVsActual`) comparing only linked expenses with matching category, unit, currency (explicit FX conversion required), and verifiable reference pricing:
  - **Green**: Within range or at/below fixed reference price.
  - **Orange**: Above applicable fixed/range reference price.
  - **Blue (Neutral)**: `Date-dependent` and `From price` entries (never falsely flagged as overspent).
  - Unlinked expenses and mismatched categories (e.g. souvenirs at a ticketed museum) stay in Actual Spending but are excluded from Reference vs. Actual.

### 5. Firestore Data Model & Security Rules (`expense_models.dart`, `expense_repository.dart`, `firestore.rules`)
- Extended `ExpenseItem` with backward-compatible optional fields:
  - `activityId`, `activityName`, `activityCategory`, `activityDate` (`YYYY-MM-DD`), `actualPaymentDate` (`Timestamp`), `isPreTrip` (`bool`), `referencePriceSnapshot` (`Map`)
- Preserved all fields in `FirestoreExpenseRepository.addExpense` and `FakeExpenseRepository.addExpense`.
- Updated and deployed `firebase/firestore.rules` validating all new optional fields on `isValidExpense` while preserving Owner/Editor/Viewer RBAC and strict personal expense privacy.

---

## Verification & Test Results

| Check | Command | Result |
| --- | --- | --- |
| Firestore Rules Deploy | `firebase deploy --only firestore:rules --project planora-456d0` | **Deployed cleanly** |
| Flutter Static Analysis | `flutter analyze` | **0 issues found** |
| Flutter Unit & Widget Tests | `flutter test` | **85 / 85 passed** (incl. `ExpenseMath.computeReferenceVsActual` unit suite & end-to-end `Expense Module Upgrade` widget test confirming zero DeepSeek API calls during Expense flows) |
