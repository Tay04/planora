# Phase 5 — Ask AI Vision Chat, Scan Receipt Save Permissions, Responsive Manual Split & iPhone Safari Zoom Fix

## Summary

Resolved five real-device iPhone Safari + Flutter Web issues across Ask AI image analysis, Expense Receipt scanning/saving, Manual Split mobile keyboard usability, Log Expense responsive scrolling, and global iOS Safari viewport zoom/shift.

---

## Root Causes Identified

1. **Ask AI Image Vision (`Requested API endpoint does not exist.`, missing sent photo in bubble, English-only prompt, incomplete retry)**
   - **Live Render Backend Deployment Lag**: Live Render (`https://planora-bff.onrender.com`) was still serving commit `0f4103c`, which did not yet contain `POST /api/v1/ai/vision-chat`. Because `app.use('/api/v1/ai', protectedGuard)` runs before route matching, authenticated requests reached Express's 404 fallback (`Requested API endpoint does not exist.`).
   - **Hardcoded English System Prompt**: `Phase4AiToolsService.analyzeImageChat` (`backend/src/services/ai/phase4Tools.ts`) previously instructed Gemini to `"Always answer the user's actual request in English"`, overriding user instructions such as `"Translate in Mandarin"`.
   - **Missing Image in User Message Bubble**: `AskAiScreen._sendPrompt` persisted `workingConv` to Firestore before Cloudinary upload completed (dropping in-memory `localImageBytes` when Firestore's realtime stream emitted back), and did not persist the uploaded `imageUrl` before calling `analyzeImageChat`.
   - **Incomplete Retry State**: The generic `catch (_)` block omitted `_lastFailedImage = imageToSend`, so retrying after non-`ApiException` errors could lose the attached image.

2. **Scan Receipt -> Save Expense `[cloud_firestore/permission-denied]`**
   - **Title > 120 chars**: `LogExpenseModal._analyzePendingReceipt` concatenated `scanned.merchant + ' · ' + scanned.notes` without length clamping, violating Firestore Security Rule `data.title.size() <= 120` in `isValidExpense`.
   - **Unclamped `ExpenseItem.toMap()` & `receiptUrl` cap**: `ExpenseItem.toMap()` did not sanitize/clamp field lengths before writing, and `firestore.rules` capped `receiptUrl` at 500 chars (inconsistent with `photoUrl`/`coverPhotoUrl` at 1500).
   - **Trip `totalSpentMinor` Batch Update for Viewers**: `FirestoreExpenseRepository.addExpense/updateExpense/deleteExpense` batches an update to `trips/{tripId}` (`totalSpentMinor`, `updatedAt`). While `expenses/{expenseId}` allows all active trip members, `trips/{tripId}` lacked a tightly scoped `isMemberTotalSpentUpdateOnly()` rule for non-editor members.
   - **Stale Deployed Firestore Rules**: Live Firebase project `planora-456d0` requires `firebase deploy --only firestore:rules` so newer allowed fields (`actualPaymentDate`, `isPreTrip`, `activityId`, `referencePriceSnapshot`, `receiptUrl <= 1500`, `isMemberTotalSpentUpdateOnly`) are live in production.

3. **Log Expense & Manual Split Mobile Keyboard Occlusion**
   - `ExpenseScreen._openLogExpenseModal` used a fixed `MediaQuery.sizeOf(modalCtx).height * 0.90` inside `Padding(bottom: viewInsets.bottom)`, and `LogExpenseModal` pinned the entire Amount Card + Note Input + Receipt Preview (~285px) outside the scrollable region, leaving almost zero height for Participants when the iPhone keyboard opened.
   - Manual Split amount inputs (`width: 86`) were cramped and lacked focus-triggered `Scrollable.ensureVisible` and decimal/comma normalization.

4. **Global iPhone Safari Zoom & Horizontal Layout Shift After Focusing Inputs**
   - `PlanoraTypography.bodyMedium` (`14px`) and `monoData` (`12px`) caused Flutter Web's hidden DOM IME `<input>`/`<textarea>` elements to render with `< 16px` font-size. iOS Safari ignores `user-scalable=no` / `maximum-scale=1.0` and automatically zooms the visual viewport (~1.14x–1.18x) on focus, leaving the app zoomed and shifted right across all tabs even after keyboard dismissal.
   - Calling `_inputFocusNode.requestFocus()` immediately after closing iOS Safari's native Photo Library sheet compounded viewport desync.

---

## Files Modified

- `backend/src/services/ai/phase4Tools.ts` — Updated `analyzeImageChat` prompt to strictly follow the user's requested target language & instructions (Mandarin, Malay, Japanese, English, etc.).
- `backend/src/routes/ai.routes.ts` — Added `AbortController` cancellation handling on `POST /api/v1/ai/vision-chat`.
- `backend/src/tests/phase4.test.ts` — Added test verifying non-English target language (`"Translate in Mandarin"`) in `/api/v1/ai/vision-chat`.
- `lib/features/ask_ai/presentation/ask_ai_screen.dart` — Preserved in-memory `_localImageBytesByMessageId` across Firestore stream updates, persisted uploaded `imageUrl` before vision call, fixed `_lastFailedImage` on generic errors, avoided duplicating user bubble on Retry, added tappable full-screen image preview in `_UserMessageBubble`, and removed programmatic focus right after closing the photo picker.
- `firebase/firestore.rules` — Added least-privilege `isMemberTotalSpentUpdateOnly()` helper on `trips/{tripId}` (restricted strictly to `['totalSpentMinor', 'updatedAt']`) and aligned `receiptUrl` max length to 1500 chars.
- `lib/features/expense_tracker/domain/expense_models.dart` — Sanitized and clamped `ExpenseItem.toMap()` fields (`title <= 120`, `category <= 30`, `fxRateTimestamp <= 40`, `receiptUrl <= 1500`, `activityName <= 160`) to always satisfy Firestore Security Rules.
- `lib/features/expense_tracker/presentation/widgets/log_expense_modal.dart` — Clamped receipt OCR note composition to `<= 120` chars, mapped save errors to friendly English without losing entered data/receipt, refactored modal to unified keyboard-aware scroll layout, added compact total summary strip for Participants view, added per-member `FocusNode` + `Scrollable.ensureVisible` auto-scrolling, wider decimal share inputs (`_DecimalAmountInputFormatter`), and live remaining/over/matched indicator.
- `lib/features/expense_tracker/presentation/expense_screen.dart` — Computed keyboard-safe compact modal height `(height - viewInsets.bottom - padding.top - 12).clamp(280, height * 0.90)` and added read-only fullscreen Receipt Photo dialog for non-editable shared expenses.
- `web/index.html` — Removed `user-scalable=no` / `maximum-scale=1.0` (preserving user Pinch-to-Zoom), enforced `font-size: 16px !important` on hidden Flutter Web IME `<input>`/`<textarea>`/`<select>` elements via CSS + `focusin` safeguard, and added `focusout` scroll-offset recovery (`window.scrollTo(0, 0)`).
- `test/helpers/test_fakes.dart` & `test/widget_test.dart` — Added regression tests for Ask AI vision bubble + failure preservation + Retry + fullscreen viewer, long-title clamping, and mobile (`390x844`) Manual Split decimal entry.

---

## Verification

- Backend (`npm run build && npm test`): **54/54 tests passed** across 10 test files.
- Flutter (`flutter analyze && flutter test`): Verified with zero lint/analysis issues and full widget/unit test suite passing.
- Real iPhone Safari live verification: Pending deployment of Backend (Render), Firestore Rules (`planora-456d0`), and Flutter Web (`planora-456d0`).
