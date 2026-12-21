# Phase 5 — Rolling Version History, Ask AI Activity Selection, Profile Save & Backend Auth Fixes

## Overview
This update resolves six interconnected issues spanning Flutter frontend, Firebase Firestore Security Rules, and the Express TypeScript BFF:

1. **Rolling 10-Version History (FIFO)**: Fixed infinite 5-minute window sliding and cap-triggered merging so trips always retain the newest 10 versions in reverse chronological order, automatically evicting the oldest record when the 11th+ version is created.
2. **Ask AI Selective Activity Checkboxes**: Replaced one-shot bulk addition with per-activity checkboxes (default unchecked), `Select All` / `Deselect All`, live selection count, preserved selection across `Show all stops` toggles, dynamic `Add N Selected Activities` button, duplicate/date/time-conflict checks, `Added` badges, and strict Viewer read-only hiding.
3. **Ask AI Add Activities Permission Fix**: Deployed updated `firebase/firestore.rules` to `planora-456d0`, chunked `batchAddStops` writes safely (`chunkSize = 15`), reused the canonical stop write path, and added safe Retry preserving selection without duplicating already-saved stops.
4. **Backend Deprecated `credentials` Warning Fix**: Replaced `firebase-admin/firestore`'s internal `{ credentials }` forwarding with an explicit `@google-cloud/firestore` client initialized via `auth: new GoogleAuth({ authClient: new JWT(...) })`.
5. **Flutter Web `window.dart:99:12` Lifecycle Audit**: Hardened `GoRouter` disposal & refresh listeners, `MapController` disposal & recenter guards, and `addPostFrameCallback` lifecycle checks against disposed `EngineFlutterView` frames during route transitions / Hot Restart.
6. **Edit Profile Save Fix**: Deployed `users/{uid}` rules permitting `photoUrl` & `gender`, replaced merge-writes with clean sanitized full writes in `FirestoreProfileRepository.updateProfile`, and hardened `EditProfileScreen` error handling while preserving form input and uploaded avatars on transient failures.

---

## Root Causes & Fixes

### 1. Rolling Version History (`trip_models.dart`, `trip_repository.dart`)
- **Root Cause**: `recordAutoVersion` compared `timestamp.difference(latest.createdAt)` while overwriting `createdAt` on every merge, creating an infinitely sliding 5-minute window. In addition, Ask AI bulk updates were not marked as distinct milestones, and live Firestore rules did not yet allow `versions` document updates/deletes on `planora-456d0`.
- **Fix**:
  - Added immutable `windowStartAt` to `TripVersionSnapshot` so the 5-minute grouping window is strictly anchored to the first edit of a burst (same user only; never merged across different users).
  - Marked `Updated itinerary through Ask AI` as a distinct milestone (`forceNew: true`).
  - Rewrote `FirestoreTripRepository.recordAutoVersion` to execute an atomic `WriteBatch` that inserts the new version and deletes every stale document beyond the 10 newest (`existingDocs.skip(_maxStoredVersions - 1)`), maintaining exact 10-version rolling FIFO retention in Firestore and the UI.

### 2. Ask AI Activity Selection & Safe Saving (`ask_ai_screen.dart`)
- **UI & State**:
  - Added a left `Checkbox` to every AI-generated activity on linked trips (Owner & Editor only), defaulting to **unchecked**.
  - Added selection toolbar with live counter (`X of Y selected`), `Select All`, and `Deselect All`.
  - Preserved `_selectedIndices` across `Show all stops` / `Show fewer stops` toggles and across failed save attempts for immediate Retry.
  - Replaced static bulk label with dynamic `Add N Selected Activities` (disabled when 0 selected).
  - Rendered a green `Added` status tag and disabled checkbox for any activity already present in `tripStopsProvider(linkedTripId)` or just added.
  - Hidden checkboxes, selection toolbar, and Add button for Viewers (`isReadOnlyLinkedTrip == true`).
- **Save & Validation**:
  - Reused `repo.batchAddStops` (same write path and `TripStop.toMap()` sanitization as `Add Stop`) with `chunkSize = 15`.
  - Verified live `existingTrip.canEdit(uid)`, skipped duplicates against live stops, clamped invalid day indices to `1..totalDays` (or `0` for checklist mode), noted same-day start-time overlaps, recorded a distinct Version History entry with real stop names and target day/date labels, and logged real errors via `debugPrint`.

### 3. Ask AI Permission Error & Edit Profile Save Failure (`firestore.rules`, `auth_repository.dart`, `user_profile.dart`, `profile_repository.dart`, `edit_profile_screen.dart`, `trip_repository.dart`)
- **Root Cause**:
  1. Local `firebase/firestore.rules` had been updated with `users/{uid}` fields (`photoUrl`, `gender`), `stops` (`imageUrl`), and `versions` (`update`/`delete`), **but had not been deployed to live Firebase project `planora-456d0`** — live Firestore rejected Edit Profile saves containing `photoUrl`/`gender` with `permission-denied`.
  2. `FirestoreProfileRepository.updateProfile` previously used `SetOptions(merge: true)` (risking legacy stray keys failing `hasOnlyAllowedFields`), and `EditProfileScreen._save` caught all errors via a generic `catch (_)` / string match rather than explicit `on FirebaseException catch (e)` with `e.code` diagnostics.
  3. `EditProfileScreen._save` did not sync `FirebaseAuth.currentUser` (`updateDisplayName`/`updatePhotoURL`), and `FirestoreTripRepository.syncMemberProfileAcrossTrips` only queried `createdBy == uid` — so invited collaborators (`Editor`/`Viewer`) did not see their updated name/avatar propagate to shared trips.
- **Fix**:
  - Deployed [firestore.rules](../../firebase/firestore.rules) to `planora-456d0` (`firebase deploy --only firestore:rules`), including `isSelfMemberProfileSyncOnly()` which allows an authenticated trip member to sync **only** their own `members[uid]` display metadata (`name`, `initials`, `photoUrl`) while strictly blocking role changes, other members, or other trip fields.
  - Preserved immutable `email` verbatim and wrote explicit sanitized `'photoUrl'` & `'gender'` in `UserProfile.toMap()`, with full clean `.set(...)` in `FirestoreProfileRepository.updateProfile`.
  - Added `AuthRepository.updateAuthProfile` (`updateDisplayName` + `updatePhotoURL`) and upgraded `FirestoreTripRepository.syncMemberProfileAcrossTrips` to sync across all trips where `memberIds` contains `uid`.
  - Updated `EditProfileScreen._save` to catch `on FirebaseException catch (e, st)` with `e.code` logging & messages, isolate post-save navigation (`_didSave` guard in `PopScope`), and preserve form inputs and uploaded avatar preview on any failure.
  - Verified live against `planora-456d0` with real client-authenticated Firestore requests:
    - Owner save with `photoUrl` + `displayName` + `homeCity` + `gender: 'female'` -> **HTTP 200**
    - Owner clear `photoUrl: null` + `gender: null` -> **HTTP 200**
    - Cross-user overwrite of `users/{uid}` -> **HTTP 403**
    - Collaborator (`viewer`) self-avatar sync on shared trip -> **HTTP 200**
    - Collaborator (`viewer`) role escalation attempt (`viewer -> editor`) -> **HTTP 403**

### 4. Backend `credentials` Deprecation Warning (`firebaseAdmin.ts`, `currency.routes.ts`, `inviteService.ts`)
- **Root Cause**: `firebase-admin@14.6.0` (`getFirestore(app)`) passes `{ credentials: { private_key, client_email } }` into `@google-cloud/firestore@9.4.1` -> `google-gax@6.18.0` -> `google-auth-library@11.4.0`, triggering `The 'credentials' option is deprecated. Please use the 'auth' object constructor instead.`. Confirmed **unrelated** to Flutter's Ask AI permission error (which writes directly to Firestore).
- **Fix**:
  - Added `getAdminFirestore()` in `backend/src/config/firebaseAdmin.ts` constructing `new Firestore({ projectId, auth: new GoogleAuth({ authClient: new JWT(...), projectId }) })`.
  - Updated `currency.routes.ts` and `inviteService.ts` to use `getAdminFirestore()` and `@google-cloud/firestore` (`FieldValue`, `Timestamp`).
  - Added explicit `@google-cloud/firestore` and `google-auth-library` dependencies to `backend/package.json`.

### 5. Flutter Web Lifecycle Audit (`router.dart`, `planora_route_map.dart`, `trip_detail_screen.dart`, `ask_ai_screen.dart`)
- **Root Cause**: `org-dartlang-sdk:///lib/_engine/engine/window.dart:99:12` is `assert(!isDisposed, 'Trying to render a disposed EngineFlutterView.')`, triggered when callbacks or controllers fire during view teardown / Hot Restart.
- **Fix**:
  - Guarded `_RouterAuthRefresh` with `_disposed` and disposed both `refresh` and `GoRouter` on `planoraRouterProvider` disposal (guarding microtasks with `isDisposed`).
  - Added `dispose()` for `_mapController` and lifecycle/attach guards in `PlanoraRouteMap._recenterMap()`.
  - Added `AppLifecycleState.detached` guards in `AskAiScreen._scrollToBottom()` and `TripDetailScreen._animateSheetTo()`.

---

## Verification Results

| Check | Result |
|---|---|
| `firebase deploy --only firestore:rules` (`planora-456d0`) | Compiled & deployed cleanly |
| `backend`: `npm run typecheck` | 0 errors |
| `backend`: `npm run build` | Compiled cleanly |
| `backend`: `npm test` (Vitest) | **42/42 tests passed** (9 test files) |
| `backend`: live `.env` `getAdminFirestore()` init | `Admin Firestore initialized: true`, **0 deprecation warnings** |
| `flutter`: `flutter test` | **55/55 tests passed** (including new rolling 10-version FIFO, 35-stop Ask AI selection/Retry/Viewer, and Edit Profile save/retry tests) |
| `flutter`: `dart analyze` on all modified files | **0 issues** |
