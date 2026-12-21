# Phase 5 — Plan Screen & Plan Settings Optimization

## 1. Feature Overview
Completed five targeted upgrades across the Plan Hub (`PlanScreen`), Plan Settings (`PlanSettingsScreen`), Version History (`VersionHistoryScreen` & `VersionPreviewScreen`), and Express BFF media/invite routes:
1. **My Trips Owner-Only Swipe-Left Delete & Plan Trash**
2. **Real-Time Top Trip Card Priority (`In Progress` → earliest `Upcoming` → Empty State)**
3. **Automatic Version History (Max 10, 5-Min Merge) & Read-Only Version Preview**
4. **Plan Cover Photo Two-Tile Redesign & Root-Cause Fix for Upload Failure**
5. **Plan Settings Sticky AppBar `Back | Plan Settings | Save` & Unsaved Changes Guard**

## 2. Root Cause Analysis & Fixes

### Cover Photo Upload Failure (`Unable to upload cover photo right now. Please try again later.`)
- **Root Cause**:
  1. `PlanSettingsScreen` requested `POST /api/v1/media/sign-upload` with `folder: 'covers'`, while `backend/src/routes/media.routes.ts` and `cloudinaryService.ts` only whitelisted `['receipts', 'menus', 'avatars']`, causing an immediate HTTP `400 INVALID_MEDIA_REQUEST`.
  2. `LivePhase4ToolsRepository.uploadImageToCloudinary` caught all exceptions and returned `null`, masking the error behind a generic message.
  3. `MultipartFile.fromBytes` omitted explicit `contentType` (`DioMediaType.parse(mimeType)`), and iOS `AppDelegate.swift` had not yet registered the `planora/media_picker` MethodChannel.
- **Fix**:
  - Added `'covers'` to `MediaUploadFolder` and `signUploadRequestSchema` in the Express BFF.
  - Added `uploadImageStrict(...)` with file size validation (<= 8 MB), MIME normalization, explicit `DioMediaType`, real upload progress (`onSendProgress`), clear error reporting + **Retry**, and a backwards-compatible fallback (`covers` → `avatars`) so uploads work even before remote Render BFF redeploys.
  - Implemented native iOS `PHPickerViewController` support on `planora/media_picker` in `ios/Runner/AppDelegate.swift` and raised Android's `MAX_IMAGE_BYTES` in `MainActivity.kt` to 8 MB for cross-platform parity.

### Top Trip Card Showing Stale / Last-Edited Trip
- **Root Cause**: `PlanScreen` picked `trips.firstWhere((t) => t.status == TripStatus.active, orElse: () => trips.first)` on a list sorted by `updatedAt DESC`, and `Trip.status` remained a static string saved at creation time.
- **Fix**: Added `Trip.effectiveStatus()`, `currentDayNumber()`, `daysUntilStart()`, `progressFraction()`, and `Trip.selectFeaturedHeroTrip(trips)` so:
  - In Progress trips take priority (`Day X of Y`, live progress bar).
  - Otherwise earliest Upcoming trip by `startDate ASC` (`Starts in N days`, `0%` progress bar).
  - Completed and Trashed trips are excluded; when none qualify, a friendly empty hero card with `New Trip` is rendered.

### Owner-Only Soft Delete, Member Revocation & Invite Invalidation
- Enforced at **4 layers**:
  1. **UI (`PlanScreen` & `PlanSettingsScreen`)**: Only Owner can swipe left on a trip card or see Delete Trip. Single-open-card coordination ensures at most one card is expanded; swiping alone never deletes.
  2. **Repository (`TripRepository.moveTripToTrash`)**: Verifies `trip.createdBy == ownerUid`, sets `status: 'trashed'`, strips all invited members (`memberIds: [ownerUid]`, `members: { ownerUid: ownerMember }`), and preserves stops, budget, expenses, and versions. Restoring from Plan Trash does not restore removed members.
  3. **Backend (`DELETE /api/v1/invites/trip/:tripId` & `acceptInvite`)**: Verifies `trip.createdBy === requesterUid`, deletes `trip_invites/{tripId}` and all matching `invites/*` docs, and rejects accepting invites for trashed trips.
  4. **Firestore Security Rules (`firebase/firestore.rules`)**: Restricts trashing (`status == 'trashed'`) and modifying trashed trips strictly to `isTripOwnerData(resource.data)`.

### Automatic Version History & Read-Only Version Preview
- Replaced manual snapshots and nested `"Before restoring ..."` labels with `TripRepository.recordAutoVersion`:
  - Computes a deterministic `changeFingerprint` to skip zero-diff writes.
  - Merges non-milestone edits by the same user within **5 minutes**.
  - Caps stored versions at **10** per trip (pruning older docs atomically).
  - Records `"Created the trip"`, `"Updated the cover photo"`, `"Changed the trip title"`, `"Added 1 stop"`, `"Deleted N stops"`, `"Reordered itinerary activities"`, `"Updated activity notes and time"`, and `"Restored a previous version"`.
- Built dedicated `VersionHistoryScreen` (`/plan/:tripId/versions`) showing Who, When (relative + exact), What, and chevron navigation.
- Built read-only `VersionPreviewScreen` reusing `PlanoraRouteMap` + draggable sheet without editing/AI/invite actions, with pinned `Restore This Version` button and confirmation dialog that never overwrites expenses, members, or invite links.

## 3. Files Created / Modified
- **Created**:
  - `lib/features/itinerary/presentation/version_history_screen.dart`
  - `lib/features/itinerary/presentation/version_preview_screen.dart`
- **Modified**:
  - `backend/src/routes/media.routes.ts`
  - `backend/src/services/media/cloudinaryService.ts`
  - `backend/src/routes/invite.routes.ts`
  - `backend/src/services/invites/inviteService.ts`
  - `backend/src/tests/invite.test.ts`
  - `backend/src/tests/phase4.test.ts`
  - `firebase/firestore.rules`
  - `android/app/src/main/kotlin/com/example/planora/MainActivity.kt`
  - `ios/Runner/AppDelegate.swift`
  - `lib/core/network/planora_api_client.dart`
  - `lib/core/utils/planora_image_picker_io.dart`
  - `lib/core/utils/planora_image_picker_web.dart`
  - `lib/features/ask_ai/data/phase4_tools_repository.dart`
  - `lib/features/expense_tracker/data/fx_invite_repository.dart`
  - `lib/features/plan_hub/domain/trip_models.dart`
  - `lib/features/plan_hub/data/trip_repository.dart`
  - `lib/features/plan_hub/presentation/plan_screen.dart`
  - `lib/features/itinerary/presentation/plan_settings_screen.dart`
  - `lib/features/itinerary/presentation/trip_detail_screen.dart`
  - `lib/features/itinerary/presentation/itinerary_edit_screen.dart`
  - `lib/features/profile/presentation/profile_screen.dart`
  - `lib/app/router.dart`
  - `test/helpers/test_fakes.dart`
  - `test/widget_test.dart`

## 4. Verification Results
- **Backend**: `npx tsc --noEmit` → `0 errors`; `npm test` → **42 / 42 tests passed** (9 test files).
- **Flutter**: `flutter analyze` → `No issues found!`; `flutter test` → **43 / 43 tests passed**.
