# Phase 3.2 — Flutter Expense Models, Integer Minor-Unit Math & Dual-Query Firestore Sync

## 1. Feature Overview
Implements Planora's cross-platform Expense domain models (`ExpenseItem`, `ExpenseSplitMode`, `ExpenseVisibility`), pure integer minor-unit financial utilities (`ExpenseMath`), real-time Cloud Firestore synchronization with strict private-expense isolation (`FirestoreExpenseRepository`), and deterministic Offline Demo Mode fixtures (`OfflineDemoExpenseRepository`).

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `lib/features/expense_tracker/domain/expense_models.dart` | Created | `ExpenseItem` mapped 1-to-1 to `trips/{tripId}/expenses/{expenseId}`, plus `ExpenseMath` (equal cent distribution, exact share validation, FX minor conversion, category/daily aggregates, and Minimum-Cash-Flow settlement). |
| `lib/features/expense_tracker/data/expense_repository.dart` | Created | `FirestoreExpenseRepository` (rules-safe dual-query merge + atomic `trip.totalSpentMinor` increment/decrement) and `OfflineDemoExpenseRepository`. |
| `lib/features/expense_tracker/data/fx_invite_repository.dart` | Created | `LiveFxRatesRepository` (BFF `/currency/rates` + direct Frankfurter fallback + 12h memory cache), `OfflineDemoFxRatesRepository`, and `InviteRepository`. |
| `lib/app/app_providers.dart` | Modified | Added `expenseRepositoryProvider`, `tripExpensesProvider`, `fxRatesRepositoryProvider`, `fxRatesProvider`, and `inviteRepositoryProvider`. |
| `test/expense_split_utils_test.dart` | Created | 4 Dart unit tests verifying indivisible cent splits (`1000 / 3 = 334, 333, 333`), exact split validation, foreign FX conversion, and Minimum-Cash-Flow excluding private expenses. |

## 3. Code Explanation & Why Dual-Query Merge Matters
- Firestore Security Rules require every returned document in a query to satisfy `(resource.data.visibility == 'group' || resource.data.createdBy == request.auth.uid)`.
- Instead of running an unfiltered `.collection('expenses').snapshots()` (which Firestore rejects with `PERMISSION_DENIED` whenever another companion logs a private expense), `FirestoreExpenseRepository.watchExpenses()` subscribes to two narrow queries:
  1. `.where('visibility', isEqualTo: 'group')`
  2. `.where('visibility', isEqualTo: 'private').where('createdBy', isEqualTo: uid)`
  and merges them into a single sorted real-time stream.
- All writes (`addExpense`, `updateExpense`, `deleteExpense`) run inside an atomic `WriteBatch` that also updates `trips/{tripId}.totalSpentMinor` for group expenses only (private expenses never distort the shared trip budget total).

## 4. Data Flow
`Firestore trips/{tripId}/expenses (Group + My Private Streams)` → `tripExpensesProvider(tripId)` → `ExpenseScreen` (Transactions + `fl_chart` Analytics + Group Settlement).

## 5. Testing
- `test/expense_split_utils_test.dart` — **4/4 unit tests passed** verifying zero floating-point drift and private expense isolation.

## 6. Known Limitations
- Receipt photo attachment (`receiptUrl` via Cloudinary signed upload) is reserved for Phase 4.
