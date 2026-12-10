# Phase 3.3 — Expense Dashboard, fl_chart Analytics, 2-Decimal Keypad & Collaborative Invites

## 1. Feature Overview
Replaces the Phase 0 Expense shell with Planora's full **Expense** screen (`/expense`), featuring side-by-side Desktop/Tablet analytics (`fl_chart` Category Donut Chart, Daily Spend Bar Chart, Minimum-Cash-Flow Group Settlement), category & visibility filters, a custom **2-decimal calculator keypad** modal (`LogExpenseModal`) with live multi-currency FX preview, and **24-hour collaborative Invite Links** (`InviteCompanionsDialog` + `/invite/:token` deep-link handler).

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `pubspec.yaml` | Modified | Installed `fl_chart ^1.3.2`. |
| `lib/features/expense_tracker/presentation/widgets/log_expense_modal.dart` | Created | Adaptive modal (`460px` dialog on Web/Tablet, bottom sheet on Mobile) with custom 2-decimal keypad, 12 currencies with live FX rate preview, Equal/Exact/Personal split modes, and Group/Private visibility. |
| `lib/features/expense_tracker/presentation/expense_screen.dart` | Created | Full responsive Expense screen with Trip switcher, Spending Overview Hero, `PieChart` category donut, `BarChart` daily spend, Minimum-Cash-Flow Settlement card, and filterable transaction rows. |
| `lib/features/itinerary/presentation/widgets/invite_companions_dialog.dart` | Created | Displays current trip members (`N/10`) and issues/copies 24-hour shareable invite links. |
| `lib/features/itinerary/presentation/invite_accept_screen.dart` | Created | Handles `/invite/:token` deep links, calls `acceptInvite(token)`, and routes directly into the joined trip. |
| `lib/features/itinerary/presentation/trip_detail_screen.dart` & `lib/app/router.dart` | Modified | Wired `/expense` → `ExpenseScreen`, `/invite/:token` → `InviteAcceptScreen`, and added the Invite button to `TripDetailScreen`'s AppBar. |

## 3. Code Explanation
- **2-Decimal Calculator Keypad (`_TwoDecimalKeypad`)**: Builds a string buffer capped at 2 fractional digits (`decimals.length >= 2` ignored) and converts directly to integer minor units `(parsed * 100).round()`, eliminating mobile keyboard decimal quirks and floating-point drift.
- **English Copy Standardization**: All titles, labels, and navigation strings strictly use **`Expense`** (zero occurrences of `"Ledger"` or `"Expense Ledger"`).
- **Adaptive Modal**: Uses `showDialog` (`maxWidth: 460`) on Desktop Web / Tablet and `showModalBottomSheet` on Compact Mobile (`< 600dp`).

## 4. Testing
- Automated widget test in `test/widget_test.dart` verifies 2-pane Expense Dashboard (`SPENDING OVERVIEW`, `CATEGORY BREAKDOWN`, `DAILY SPEND`, `GROUP SETTLEMENT` `"Leo Kim pays Maya Lin"`), logging a `25.50` expense via the 2-decimal keypad, and generating a 24-hour invite link.

## 5. Known Limitations
- AI Receipt OCR (`AI Log` scanning receipt images via Gemini Vision + Cloudinary) is scheduled for Phase 4.
