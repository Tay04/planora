# Phase 3 — Expense Trip Switching Crash Fix & Plan Screen Cleanup

## 1. Feature & Bug Overview

This update resolves two issues:

1. **Expense Screen Trip Switching Bug (`element._lifecycleState == _ElementLifecycle.inactive is not true`)**:
   - Previously, selecting a different Trip Plan inside the Expense Screen's Trip Selector caused a **white screen**, did not update to the selected trip's expense data, and threw Flutter's framework assertion error at `framework.dart:4735` (`Element._activateRecursively`).
   - Switching trips now cleanly closes the Trip Selector, resets filters, displays an explicit loading indicator while the new trip's expense stream initializes, never leaks stale expense records from the previous trip, and supports rapid consecutive switching across Android, iOS, and Flutter Web.
2. **Plan Screen Cleanup — Remove Duplicate `"Create"` Button**:
   - Removed the redundant `+ Create` action button from the `My Trips` section header in `PlanScreen` while keeping the sticky top `"New Trip"` button and the Empty State `"Enter Destination & Create Trip"` CTA fully functional.

---

## 2. Root Cause Analysis

### Why `element._lifecycleState == _ElementLifecycle.inactive is not true` & White Screen Happened

1. `ExpenseScreen` is mounted inside `GoRouter`'s `StatefulShellRoute.indexedStack` -> `StatefulShellBranch` (`/expense`), which maintains its **own inner `Navigator`** for that shell tab.
2. On Tablet and Desktop Flutter Web (`!context.isCompact`), `_openTripSelector()` calls `showDialog<String>(context: context, ...)`, which defaults to `useRootNavigator: true` — pushing the Trip Picker `DialogRoute` onto the **root `Navigator`** (`rootNavigatorKey`).
3. Inside `_openTripSelector()`, `_TripPickerList` was previously instantiated **outside** the `builder` callback using the **outer `ExpenseScreen` `context`**:
   ```dart
   // BEFORE (BUGGY)
   final Widget listContent = _TripPickerList(
     trips: orderedTrips,
     selectedTripId: activeTrip.id,
     onSelected: (tripId) {
       Navigator.of(context).pop(tripId); // <-- Captured outer ExpenseScreen context!
     },
   );
   ```
4. When a user tapped a trip row, `Navigator.of(context).pop(tripId)` resolved to the **inner `/expense` branch `Navigator`** (`rootNavigator: false`) instead of the **root `Navigator`** hosting the dialog:
   - It popped `ExpenseScreen` itself (the sole route on the `/expense` branch stack), producing a **white screen**.
   - The root `DialogRoute` never resolved `chosenId`, so `setState(() => _selectedTripId = chosenId)` never ran.
   - During subsequent GoRouter / Navigator page reconciliation, Flutter attempted to reactivate an element whose lifecycle state was no longer `_ElementLifecycle.inactive`, triggering:
     ```text
     Assertion failed: file:///C:/src/flutter/packages/flutter/lib/src/widgets/framework.dart:4735:12
     element._lifecycleState == _ElementLifecycle.inactive
     is not true
     ```

### Secondary Lifecycle & Stream Issues Hardened

- **Double-pop & re-entrancy**: Rapidly double-tapping a trip option during dismiss animation or tapping the selector twice could stack modals or pop twice.
- **Partial initial Firestore emission**: `FirestoreExpenseRepository.watchExpenses()` merged a `group` query and a `private` query; emitting as soon as the first query responded could briefly flash `"Log your first expense"` or `0.00` before the second query arrived.
- **Cancellation safety during rapid switching**: Rapidly switching trips cancels previous `tripExpensesProvider(tripId)` listeners; late snapshot callbacks needed a synchronous `cancelled` flag and clean controller closure.
- **Per-trip element isolation**: Unkeyed expense panes and rows risked reusing stateful child elements (such as `ChoiceChip` / ink states) across trips.

---

## 3. Files Created / Modified

| File | Purpose |
|---|---|
| `lib/features/expense_tracker/presentation/expense_screen.dart` | Fixed `_openTripSelector()` to build `_TripPickerList` inside `builder: (modalCtx/dialogCtx)` with `useRootNavigator: true`, double-pop guard, re-entrancy guard, per-trip `KeyedSubtree` + row keys, filter reset on switch, and explicit loading UI while the new trip's stream loads. |
| `lib/features/expense_tracker/data/expense_repository.dart` | Hardened `FirestoreExpenseRepository.watchExpenses()` to wait for both initial `group` and own-`private` snapshots before first emit and guard against late events on rapid cancellation; updated `OfflineDemoExpenseRepository.watchExpenses()` from `async*` to a `StreamController` with synchronous cancellation cleanup. |
| `lib/features/expense_tracker/presentation/overall_spending_screen.dart` | Updated `_openLogExpenseModal()` to use `modalCtx` for `MediaQuery` and explicit `useRootNavigator: true`. |
| `lib/features/plan_hub/presentation/plan_screen.dart` | Removed the duplicate `"Create"` action button from `PlanoraSectionHeader` (`My Trips`), preserving the sticky `"New Trip"` button and empty-state creation CTA. |
| `test/widget_test.dart` | Added Desktop Web (`1440×900`) and Mobile (`393×852`) regression tests covering rapid consecutive trip switching in `ExpenseScreen` and verifying `"Create"` removal on `PlanScreen`. |

---

## 4. Code Explanation & Implementation Logic

### 4.1 Safe Trip Selector Modal/Dialog Lifecycle (`expense_screen.dart`)

```mermaid
flowchart TD
  A["Tap Trip Selector Card"] --> B{"_isTripSelectorOpen?"}
  B -- Yes --> C["Ignore duplicate tap"]
  B -- No --> D["Set _isTripSelectorOpen = true"]
  D --> E["Open showDialog / showModalBottomSheet with useRootNavigator: true"]
  E --> F["Build _TripPickerList inside builder(modalCtx / dialogCtx)"]
  F --> G["User taps Trip B"]
  G --> H{"hasPopped?"}
  H -- Yes --> I["Ignore duplicate tap during pop"]
  H -- No --> J["hasPopped = true; Navigator.of(dialogCtx).pop(tripB.id)"]
  J --> K["finally: _isTripSelectorOpen = false"]
  K --> L["setState: _selectedTripId = tripB.id + reset filters"]
  L --> M["Riverpod subscribes to tripExpensesProvider(tripB.id)"]
  M --> N["Show Loading Indicator until Trip B snapshot arrives"]
  N --> O["Render keyed Trip B My Spending & Expense List"]
```

- **Builder-scoped `Navigator.of(dialogCtx)` / `Navigator.of(modalCtx)`**: Guarantees the pop action always dismisses the Trip Selector route itself, never the `/expense` branch route.
- **Filter reset & keyed subtree**: Switching trips resets `_categoryFilter`, `_visibilityFilter`, and `_showFilters`, and wraps the transactions pane in `KeyedSubtree(key: ValueKey('expense-trip-pane-${activeTrip.id}'))` so no previous-trip widget state carries over.
- **Explicit loading state**: When `expensesAsync.isLoading && !expensesAsync.hasValue`, `"My Spending"` renders a compact spinner + `"Loading..."` and the transaction area displays `"Loading expenses for ${activeTrip.title}..."` instead of flashing `$0.00` or stale records.

### 4.2 Safe Dual-Query Stream Cancellation (`expense_repository.dart`)

- `FirestoreExpenseRepository.watchExpenses()` tracks `groupLoaded` and `selfPrivateLoaded` so the stream stays in `AsyncLoading` until both initial snapshots return.
- A synchronous `cancelled` boolean is set inside `controller.onCancel` before cancelling Firestore subscriptions and closing the `StreamController`, preventing late callbacks from emitting into disposed listeners during rapid switching.
- `OfflineDemoExpenseRepository.watchExpenses()` uses a `StreamController` with immediate `onListen` emission and deterministic `onCancel` subscription cleanup.

### 4.3 Plan Screen `"Create"` Button Removal (`plan_screen.dart`)

- Updated `PlanoraSectionHeader(title: 'My Trips (${filteredTrips.length})')` by removing `actionLabel: 'Create'`, `actionIcon: LucideIcons.plus`, and `onAction: _openCreateTripDialog`.
- The sticky header `"New Trip"` button continues to navigate to `/plan/new`, and the empty-state `"Enter Destination & Create Trip"` button remains intact.

---

## 5. Data Flow

1. User selects a new trip in `_TripPickerList` -> `Navigator.of(dialogCtx / modalCtx).pop(tripId)` cleanly closes the modal on the root Navigator.
2. `_ExpenseScreenState` updates `_selectedTripId` and resets local filters.
3. `ref.watch(tripExpensesProvider(activeTrip.id))` binds to the distinct Riverpod family provider for `activeTrip.id`, automatically detaching the previous trip's Firestore listener if no longer watched.
4. `FirestoreExpenseRepository.watchExpenses()` fetches `visibility == 'group'` and `visibility == 'private' && createdBy == uid` (plus opted-in companions) and emits the merged list once initial snapshots settle.
5. `ExpenseScreen` recalculates `mySpendingMinor` in `activeTrip.ledgerConfig.baseCurrency` and renders the keyed list.

---

## 6. Technical Decisions & Dependencies

- **No new dependencies added**: Solved strictly with Flutter's `Navigator`, `KeyedSubtree`, `ValueKey`, Riverpod `StreamProvider.family`, and Dart `StreamController`.
- **Why `useRootNavigator: true` on both Mobile and Web**: Ensures bottom sheets and dialogs consistently overlay the `PlanoraAdaptiveScaffold` navigation bar/rail and always pair cleanly with their builder context (`modalCtx` / `dialogCtx`).

---

## 7. Error Handling

- Rapid double-taps inside `_TripPickerList` are ignored via `hasPopped`.
- Re-opening the selector while already open is blocked via `_isTripSelectorOpen` with a `try / finally` reset.
- Firestore listener errors after cancellation are suppressed (`if (!cancelled && !controller.isClosed)`), while live errors surface in the red error banner without showing an empty state.

---

## 8. Testing Results

| Check / Test | Command | Actual Result |
|---|---|---|
| Static Analysis | `flutter analyze` | `No issues found!` |
| Full Automated Test Suite | `flutter test` | **20/20 tests passed** |
| Regression Test — Desktop Web (`1440×900`) Rapid Trip Switching & PlanScreen `"Create"` Removal | `ExpenseScreen rapid trip switching on Desktop Web (Dialog) & PlanScreen Create removal regression` | Passed (`Singapore -> Kyoto -> Klang -> Singapore -> Kyoto -> Singapore`, zero stale SG expenses on Kyoto/Klang, zero `AssertionError` / exceptions, `find.text('Create')` finds nothing while `'New Trip'` remains) |
| Regression Test — Mobile (`393×852`) Rapid Trip Switching (Bottom Sheet) | `ExpenseScreen rapid trip switching on Mobile (Bottom Sheet) without lifecycle assertions` | Passed (`Singapore -> Kyoto -> Klang -> Singapore`, zero exceptions) |
| Production Web Build | `flutter build web --release` | `√ Built build\web` |

---

## 9. Known Limitations

- In live Firestore mode, if a user has no network connection and has not cached a trip's expenses locally yet, the loading spinner remains visible until Firestore resolves from cache or network.
- Switching trips resets category/visibility filters to `'All'` by design so a filter from one trip cannot unexpectedly hide all expenses in another trip.
