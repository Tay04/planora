# Phase 5 — Auth Error Mapping, Email Verification, Empty Travel Preferences, Accurate Reorder Diff, Clean Plan Titles & Flutter Web Lifecycle Audit

## Summary of Changes

1. **Sign In Error Messages (`auth_repository.dart`)**
   - Added `mapFirebaseAuthErrorCode(String code)` mapping Firebase Auth errors to clear, user-facing English messages while preserving Firebase Email Enumeration Protection (`invalid-credential` stays generic):
     - `user-not-found` -> `Account not found. Please create an account first.`
     - `wrong-password` -> `Incorrect password. Please try again.`
     - `invalid-credential` -> `Incorrect email or password. Please check and try again.`
     - `invalid-email` -> `Please enter a valid email address.`
     - `email-not-verified` -> `Please verify your email before signing in.`
     - `network-request-failed` -> `Network error. Please check your connection and try again.`
     - `expired-action-code` / `invalid-action-code` -> clear expiration / invalid link guidance.

2. **New User Registration & Official Firebase Email Verification (`auth_repository.dart`, `auth_screen.dart`, `firebaseAdmin.ts`, `verifyFirebaseToken.ts`, `firestore.rules`)**
   - **Registration**: `registerWithEmail` creates the account, sets display name, invokes Firebase's official `sendEmailVerification()`, and immediately calls `signOut()`. `AuthScreen` returns to the **Sign In** tab, clears the password field, and displays:
     `A verification email has been sent to your email address. Please verify your email before signing in.`
   - **Sign In & Google Sign-In**: Calls `user.reload()` and checks `emailVerified == true`. Unverified accounts are immediately signed out and blocked with `Please verify your email before signing in.`.
   - **Resend Verification Email**: Added a `Resend Verification Email` button on Sign In with a 60-second cooldown timer (properly cancelled in `dispose()`). Removed plaintext password caching completely — users must re-enter their password to authenticate before Firebase resends. Both initial registration and resend pass explicit `ActionCodeSettings(url: 'https://planora-456d0.web.app/auth', handleCodeInApp: false)`, sign out in a `finally` block, and only show success / start cooldown after Firebase confirms `sendEmailVerification()` succeeded.
   - **Live Identity Toolkit Diagnostics (`planora-456d0`)**:
     - `authorizedDomains`: `['localhost', 'planora-456d0.firebaseapp.com', 'planora-456d0.web.app']`
     - `sendEmail.method`: `"DEFAULT"` (sender `noreply@planora-456d0.firebaseapp.com`, `customDomainState: "NOT_STARTED"`).
     - Live `accounts:sendOobCode` (`VERIFY_EMAIL` with `continueUrl: https://planora-456d0.web.app/auth`) returned HTTP `200 OK`; immediate repeat returned HTTP `400 TOO_MANY_ATTEMPTS_TRY_LATER`.
     - Apple iCloud Mail (`@icloud.com`) aggressively Junk-filters or drops Firebase's default shared `.firebaseapp.com` relay; configuring Custom SMTP in Firebase Console → Authentication → Templates → SMTP Settings resolves `@icloud.com` deliverability permanently.
   - **Route, Backend & Database Enforcement**:
     - `FirebaseAuthRepository._mapUser` returns `null` when `!user.emailVerified`, preventing unverified accounts from entering any protected route.
     - `defaultFirebaseTokenVerifier` extracts `emailVerified: decoded.email_verified === true`; `createVerifyFirebaseToken` rejects `emailVerified === false` with HTTP `403 EMAIL_NOT_VERIFIED`.
     - Deployed `firebase/firestore.rules` to `planora-456d0` requiring `request.auth != null && request.auth.token.email_verified == true` inside `isAuthenticated()`.

3. **Empty Travel Preferences for New Users (`user_profile.dart`, `profile_screen.dart`)**
   - Removed hardcoded default preferences (`Friends`, `Local Food`, `Heritage`, `Hidden Gems`, `Early 6 AM Starts`) from `TravelTaste.empty()`.
   - Added `TravelTaste.isEmpty` / `TravelTaste.hasAny`; `ProfileScreen` now renders `No travel preferences set yet.` until the user saves preferences in the 6-step wizard.
   - Ask AI reads strictly the user's saved preferences with zero hardcoded defaults; existing users' Firestore documents remain untouched.

4. **Static Language Row in Profile Settings (`profile_screen.dart`)**
   - Removed the trailing chevron icon and unnecessary tap handler from the `Language` row (`showChevron: false`, `onTap: null`), showing only `Language` and `English` with identical alignment and spacing to other Settings rows.

5. **Accurate Version History Activity Reorder Diff (`itinerary_edit_screen.dart`)**
   - Added `describeDayReorderChange(beforeDayStops, afterDayStops, dayLabel)` comparing 1-based positions of surviving stops per day.
   - Only stops whose actual position changed are counted/logged:
     - Adjacent/direct 2-stop swap -> `Swapped Bank Negara and Petaling Street on Dec 21.`
     - Single dragged item across multiple positions -> `Moved Bank Negara from position 5 to 2 on Dec 21.`
     - Multi-stop independent reorders -> `Reordered N stops on Dec 21: Stop A (5 → 4), Stop B (4 → 5).`
     - No net position change -> returns `null` and skips creating a duplicate Version History entry.

6. **Simplified Default Plan Titles (`orchestrator.ts`, `new_trip_screen.dart`, `ask_ai_screen.dart`)**
   - Default Plan Titles now use strictly the destination city name (or country name when whole country is chosen), e.g., `George Town`, `Bangkok`, `Hangzhou`, `Japan`, `Kuala Lumpur` — with no theme phrases, day counts, `Trip`, `Journey`, or `Exploration`.
   - Applies to both Ask AI and New Trip creation; existing custom titles edited via Plan Settings are never overwritten.

7. **Flutter Web `window.dart:99:12` Lifecycle Audit & Fixes (`itinerary_sheets.dart`, `expense_screen.dart`, `router.dart`, `planora_route_map.dart`, `ask_ai_screen.dart`, `trip_detail_screen.dart`)**
   - **Root Cause**: `lib/_engine/engine/window.dart:99:12` is `assert(!isDisposed, 'Trying to render a disposed EngineFlutterView.')` on Flutter 3.44.0 Web, triggered when undisposed scroll/map controllers, router listeners, or post-frame callbacks fire during route teardown or Hot Restart.
   - **Fixes**:
     - Replaced 4 leaked inline `FixedExtentScrollController` instances created inside `_EditActivityBottomSheetState.build()` (`itinerary_sheets.dart`) with properly stored and disposed fields (`_startHourCtrl`, `_startMinCtrl`, `_endHourCtrl`, `_endMinCtrl`).
     - Wrapped `_openAiQuickLogDialog`'s `TextEditingController` disposal in `try/finally` (`expense_screen.dart`).
     - Added `_disposed` guards and `router.dispose()`/`refresh.dispose()` in `router.dart`, `_mapController.dispose()` + detached guards in `planora_route_map.dart`, and `AppLifecycleState.detached` guards in `ask_ai_screen.dart` and `trip_detail_screen.dart`.

---

## Verification Results

| Check | Result |
|---|---|
| `firebase deploy --only firestore:rules` (`planora-456d0`) | Compiled & deployed cleanly |
| Backend `npm run typecheck` (`tsc --noEmit`) | 0 errors |
| Backend `npm test` (Vitest) | **43/43 tests passed** (9 test files, including new `403 EMAIL_NOT_VERIFIED` test) |
| Flutter `flutter test` | **59/59 tests passed** (including Sign In error mapping, Email Verification + Resend cooldown, Empty Travel Preferences + static Language row, and accurate Reorder Diff tests) |
| Flutter `dart analyze` on modified files | **No issues found** |
| Live Flutter Web Chrome launch check | Verified cleanly with zero `window.dart:99:12` assertions |
