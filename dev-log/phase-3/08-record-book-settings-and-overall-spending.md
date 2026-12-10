# Phase 3.8 — Record Book Settings (Privacy Control & Invite Friends) & Overall Spending Analytics

## 1. Feature Overview
Adds two dedicated screens reachable directly from the **Expense Screen**, aligned with the uploaded design references and Planora's **`A+B+D` Warm Architectural Utility** design system (English-only UI, unified Lucide SVG icons, responsive across Android, iOS, and Flutter Web):
1. **Record Book Settings (`/expense/:tripId/settings`):** Opened via the new **top-left Settings Icon** on the sticky Expense header. Provides **Recording Currency** & **Settlement Currency** configuration, **Privacy Settings** (`"Share Personal Spending with Members"` toggle persisted per-UID to Firestore and enforced by Cloud Firestore Security Rules without affecting Group/Split expenses), and **Record Book Members** with the **`Invite Friends`** 24-hour invite link action.
2. **Overall Spending (`/expense/:tripId/overview`):** Opened by tapping the **`My Spending`** card on the Expense screen. Provides a **`My Spending` / `Group Recorded`** scope switcher and live charts/metrics calculated strictly from real trip expenses: **Total Spending**, **Budget vs. Actual Spending**, **Remaining Budget**, **Spending by Category** (`fl_chart` Donut + percentage list), **Daily Spending** (`fl_chart` interactive Bar chart), and **Top Spending** ranked list.

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `lib/features/plan_hub/domain/trip_models.dart` | Modified | Extended `TripLedgerConfig` with `personalVisibilityByUid` (`Map<String, bool>`), `isPersonalSharedFor(uid)`, `sharedPersonalUids`, and `copyWith()`. |
| `firebase/firestore.rules` | Modified | Added `personalVisibilityByUid` validation inside `isValidTrip()` and `canReadExpense()` helper enforcing per-user personal spending privacy on `trips/{tripId}/expenses/{expenseId}` while keeping `visibility == 'group'` readable by all members. Deployed live to `planora-456d0`. |
| `lib/features/expense_tracker/data/expense_repository.dart` | Modified | Updated `ExpenseRepository.watchExpenses()`, `FirestoreExpenseRepository`, and `OfflineDemoExpenseRepository` to accept `sharedPersonalUids` and subscribe only to private expenses owned by `uid` or members who explicitly opted in. |
| `lib/app/app_providers.dart` | Modified | Wired `tripExpensesProvider` to watch `tripDetailProvider(tripId)`'s `sharedPersonalUids` and pass them into `watchExpenses()`. |
| `lib/features/expense_tracker/presentation/record_book_settings_screen.dart` | Created | Standalone `RecordBookSettingsScreen` with Recording/Settlement currency selectors, Privacy Settings toggle, Members list, and `Invite Friends` action. |
| `lib/features/expense_tracker/presentation/overall_spending_screen.dart` | Created | Standalone `OverallSpendingScreen` with `My Spending` / `Group Recorded` switcher, Total Spending, Budget vs. Actual, Remaining Budget, `fl_chart` Donut & Bar charts, and Top Spending ranking. |
| `lib/features/expense_tracker/presentation/expense_screen.dart` | Modified | Added top-left Settings icon (`expense-settings-btn`), made `My Spending` card navigate to `/expense/:tripId/overview`, and hardened narrow mobile rows against overflow. |
| `lib/core/widgets/planora_status_tag.dart` | Modified | Wrapped tag label in `Flexible` with `TextOverflow.ellipsis` so long tags never overflow on `393px` mobile dialogs. |
| `lib/features/itinerary/presentation/widgets/invite_companions_dialog.dart` | Modified | Added accessible `tooltip: 'Close'` to the dialog close icon. |
| `lib/app/router.dart` | Modified | Registered `/expense/:tripId/settings` and `/expense/:tripId/overview` on `rootNavigatorKey`. |
| `test/widget_test.dart` | Modified | Added full mobile (`393×852`) widget test covering Record Book Settings (Privacy toggle + Invite Friends) and Overall Spending (`My Spending` vs `Group Recorded`, charts, budget vs. actual, and zero layout overflows). |

## 3. Code Explanation & Implementation Logic
```mermaid
flowchart TD
  A["ExpenseScreen"] -->|"Top-left Settings Icon"| B["RecordBookSettingsScreen (/expense/:tripId/settings)"]
  A -->|"Tap My Spending Card"| C["OverallSpendingScreen (/expense/:tripId/overview)"]
  B -->|"Toggle Privacy Switch"| D["TripRepository.updateTrip(personalVisibilityByUid[uid])"]
  D --> E["Firestore trips/{tripId}"]
  E -->|"Security Rules canReadExpense()"| F["Private expenses strictly hidden when false"]
  E -->|"Always allowed"| G["Group & Split expenses unaffected"]
  B -->|"Tap Invite Friends"| H["InviteCompanionsDialog (24h SHA-256 link)"]
  C -->|"Switch Scope"| I["My Spending vs Group Recorded (Live tripExpensesProvider)"]
```

- **Per-User Privacy Enforcement:** Each member's personal spending visibility is stored at `trips/{tripId}.ledgerConfig.personalVisibilityByUid[uid]`. When `false` (default) or absent, `canReadExpense()` in `firebase/firestore.rules` restricts `visibility == 'private'` reads strictly to `resource.data.createdBy == request.auth.uid`. When `true`, fellow trip members can also view that member's personal expenses—while `visibility == 'group'` expenses and Minimum-Cash-Flow split settlements remain completely unaffected either way.
- **Dynamic Overall Spending Computation:** `_scopedAmountMinor(item, currentUid)` calculates the user's exact share (their own personal expenses + their `shares[uid]` portion of shared expenses) on **`My Spending`**, and the full group expense total (`!item.isPrivate`) on **`Group Recorded`**, updating Total Spending, Budget vs. Actual, Remaining Budget, Category Donut, Daily Bars, and Top Spending instantaneously.

## 4. Technical Decisions
- **Why store `personalVisibilityByUid` as a per-UID map instead of a single trip boolean?** On a shared trip, Member A may want to share their personal spending while Member B wants theirs kept strictly private. A per-UID map inside `ledgerConfig` gives every member independent privacy control enforced directly by Firestore Security Rules.
- **Why make `PlanoraStatusTag` truncate with `Flexible`?** Prevents unexpected horizontal overflows whenever status tags appear inside narrow mobile dialogs or dense list rows.

## 5. Dependencies
- Reuses existing packages (`flutter_riverpod`, `go_router`, `fl_chart`, `intl`, `lucide_icons_flutter`) — zero new dependencies added.

## 6. Error Handling & Security
- Firestore Security Rules validate `ledgerConfig.personalVisibilityByUid` (`map`, `<= 10` entries) on both create and update, and enforce read isolation on `trips/{tripId}/expenses/{expenseId}`.
- Failed setting updates display a clean `SnackBar` without corrupting local state.

## 7. Verified Testing Results
| Check | Command / Scenario | Result |
| :--- | :--- | :--- |
| **Live Firestore Rules Deploy** | `npx -y firebase-tools@latest deploy --only firestore:rules --project planora-456d0` | **PASS** — Compiled and released to `planora-456d0` |
| **Flutter Static Analysis** | `flutter analyze` | **PASS** — `No issues found!` |
| **Flutter Unit & Widget Tests** | `flutter test` | **PASS** — **18/18** passed (including mobile `393×852` test of Record Book Settings privacy toggle, Invite Friends, Overall Spending charts/budget/scope switch, and zero layout overflows) |
| **Flutter Web Release Build** | `flutter build web --release` | **PASS** — `√ Built build\web` (Wasm dry run succeeded) |

## 8. Known Limitations
- Changing `Recording Currency` updates the trip's display/base currency for subsequent expense logging and summaries; historical expense rows preserve their original `amountMinor` and `fxRateUsed` snapshot for audit accuracy.
