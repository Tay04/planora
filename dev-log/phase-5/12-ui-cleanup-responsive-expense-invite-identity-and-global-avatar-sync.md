# Phase 5.12 — UI Cleanup, Responsive Expense Selector, Invite Link Identity Handling & Global User Avatar Sync

## Summary of Changes

### 1. Map Controls Cleanup (Image 1)
- **File**: `lib/features/itinerary/presentation/widgets/planora_route_map.dart`
- Removed the `Transit` travel mode pill and the `Open in Maps` action button from both full-screen floating map controls and card-mode controls (while preserving per-stop navigation buttons in `TripDetailScreen`).
- Retained `Walk`, `Drive`, the circular recenter/locate button, live route polyline, stop markers, and route telemetry summary (`distance · duration`), aligned cleanly with `MainAxisAlignment.spaceBetween`.

### 2. Itinerary Overview & Weather Alert Cleanup (Images 2–4)
- **File**: `lib/features/itinerary/presentation/trip_detail_screen.dart`
- Removed `PlanoraSegmentedBar` (the colored segmented dashed progress bar) from the Plan Overview header.
- Removed the `Parse Link` and `Judge Route` buttons from the `ITINERARY OVERVIEW` card while keeping daily itinerary summaries and `Expand all N days` intact (Ask AI's `Parse Link` flow remains untouched).
- Removed the `Ask AI for Rain-Safe Swap` button from the Open-Meteo Weather Alert card while preserving the weather icon, temperature range tag, rain probability summary, suggestion text, and Open-Meteo API logic.

### 3. Responsive Expense Trip Selector Card (Images 5–6)
- **File**: `lib/features/expense_tracker/presentation/expense_screen.dart`
- Refactored the trip selector card using `LayoutBuilder`:
  - **Wide / Web (`maxWidth >= 520`)**: preserves the single-row horizontal layout (`Title`, `Jan 02 - Jan 05, 2027 · 4 Days, 3 Nights · SGD → MYR`, `N TRIPS` badge, and dropdown chevron).
  - **Mobile / Narrow (`maxWidth < 520`)**: keeps thumbnail, `Trip Title`, `N TRIPS`, and chevron on the top row, and wraps the full `Trip Dates`, `Days & Nights`, and `Recording → Settlement Currency` badge cleanly below with zero ellipsis truncation and zero `RenderFlex` overflow.
- Updated `_TripPickerList` rows so dates, days/nights, and currency pairs wrap cleanly on narrow mobile viewports.

### 4. Invite Link Identity Handling (Images 7 & 15)
- **Files**:
  - `backend/src/services/invites/inviteService.ts`
  - `lib/features/expense_tracker/data/fx_invite_repository.dart`
  - `lib/features/itinerary/presentation/invite_accept_screen.dart`
- Updated `FirestoreAdminInviteStore.acceptInvite` to check trip membership **before** checking 24-hour expiration or incrementing `usedCount`:
  - **Signed-in Trip Owner**: returns `{ joined: false, alreadyMember: true, isOwner: true, role: 'owner' }` without re-joining or altering role; `InviteAcceptScreen` shows `"You already own this trip."` and opens `/plan/:tripId` directly (never showing the `Successfully Joined` celebration card).
  - **Already-joined Editor / Viewer**: returns `{ joined: false, alreadyMember: true, isOwner: false, role }` without duplicate joining; `InviteAcceptScreen` shows `"You are already a member of this trip."` and opens `/plan/:tripId` directly.
  - **First-time Guest**: enforces 24-hour validity and usage/member limits, hydrates the joining member's current `photoUrl` & `displayName` from `users/{uid}`, and shows `Successfully Joined` with role-specific subtitle (`Editor` vs `Viewer`).
  - **Expired Link for non-members**: still returns HTTP 410 with `"This invitation link has expired. Please request a new link from the trip owner."`.
- Added `didUpdateWidget` in `InviteAcceptScreen` so switching directly between invite tokens re-runs acceptance cleanly.
- Verified `router.dart` continues preserving `pendingInviteTokenProvider` before sign-in and resuming `/invite/:token` automatically after login.

### 5. Global User Avatar Synchronization (Images 8–14)
- **Root Cause**: Member avatar bubbles across My Trips, Plan Overview, Plan Settings, Log Expense (`Paid By` & `Participants`), and Record Book Settings rendered static initials containers instead of resolving the member's live profile photo by UID.
- **Zero-PII Firestore Architecture**:
  - `firebase/firestore.rules`: Kept `users/{uid}` strictly owner-only (`allow read: if isOwner(uid)`) and added a minimal non-PII `user_avatars/{uid}` collection (`displayName`, `initials`, `photoUrl`, `updatedAt` ONLY — zero email, home city, gender, or preferences), readable by verified authenticated users (`isAuthenticated()`) and writable strictly by `isOwner(uid)`. Deployed live to `planora-456d0`.
  - `lib/features/profile/data/profile_repository.dart`: Added `UserAvatarData`, `watchUserAvatar(uid)`, and automatic `_syncPublicAvatar(profile)` on `updateProfile`, `ensureProfile`, and `watchProfile` (automatically backfilling already-uploaded profile photos).
  - `lib/app/app_providers.dart`: Added `userAvatarProvider = StreamProvider.family<UserAvatarData?, String>`.
- **Unified Widget**: Created `lib/core/widgets/planora_user_avatar.dart` (`PlanoraUserAvatar`), which resolves by UID (`userProfileProvider` for current user -> `userAvatarProvider(uid)` for collaborators -> `fallbackPhotoUrl` -> circular initials fallback on missing/failed image) and wired it into:
  - `lib/features/profile/presentation/profile_screen.dart`
  - `lib/features/plan_hub/presentation/plan_screen.dart` (My Trips cards)
  - `lib/features/itinerary/presentation/trip_detail_screen.dart` (Plan Overview)
  - `lib/features/itinerary/presentation/plan_settings_screen.dart` (Manage Members)
  - `lib/features/expense_tracker/presentation/widgets/log_expense_modal.dart` (Paid By & Participants)
  - `lib/features/expense_tracker/presentation/record_book_settings_screen.dart` (Record Book Members)
  - `lib/features/itinerary/presentation/version_history_screen.dart` (Version History actor avatar)

### 6. Participants Header Cleanup (Image 13)
- **File**: `lib/features/expense_tracker/presentation/widgets/log_expense_modal.dart`
- Removed the `Invite Members` button from the `Participants` sub-view header while keeping `Equal`, `Manual`, `Personal`, participant selection, `Payer` toggle, and `Confirm` intact (Plan Settings and Record Book Settings invite flows remain unaffected).

## Verification Results

- **Firestore Security Rules Deployment**: `firebase deploy --only firestore:rules --project planora-456d0` -> **Success** (`user_avatars/{uid}` live, `users/{uid}` strictly owner-only).
- **Backend Typecheck & Unit Tests**: `npm run typecheck && npm test` -> **0 TypeScript errors, 9/9 test files, 43/43 Vitest tests passed** (including Owner clicking valid & expired invite links, existing member re-clicks, and non-member expiry rejection).
- **Flutter Static Analysis**: `dart analyze` across all 15 modified/new Dart files -> **No issues found**.
- **Flutter Unit & Widget Tests**: `flutter test` -> **63/63 tests passed** (including 4 new widget tests verifying map/overview/weather cleanup, mobile 375px responsive Expense trip selector + Participants header, Owner/Member/Editor/Viewer invite link flows, and real-time `PlanoraUserAvatar` UID sync across all 6 screens).
