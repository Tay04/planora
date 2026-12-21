# Phase 5 — Manage Members Role Sync, Viewer Enforcement & Version History Fix

## 1. Root Cause Analysis

### 1.1 Manage Members Role Desync (Owner `Viewer` vs. Invited Member `Editor`)
- `PlanSettingsScreen` previously fired `updateTripMemberRole` directly inside `DropdownButton.onChanged` without `await`, without error handling, and without staging the change through the `Save` button; subsequent `Save` writes or rejected dot-path updates could drop or overwrite the change silently.
- Neither `TripDetailScreen`, `PlanSettingsScreen`, `AskAiScreen`, `ItineraryEditScreen`, nor `firebase/firestore.rules` enforced the `viewer` role — Viewers could still see edit buttons and write to Firestore.
- `VersionPreviewScreen` and `TripRepository.restoreVersionSnapshot` previously allowed Editors to restore versions instead of restricting Version Restore strictly to the Owner.

### 1.2 Version History Missing Itinerary Edits & Overwriting Pre-Merge Snapshots
- When an edit occurred within 5 minutes of the previous version (`08:01` → `08:04`), `recordAutoVersion` attempted to update the existing version document in Firestore. Before updated rules were deployed (`allow update: if false`), Firestore rejected the update with `PERMISSION_DENIED`, and `_recordAutoVersionSilently` caught and swallowed the error.
- Merging edits within 5 minutes previously overwrote the version's snapshot with the *new* state instead of preserving the **pre-merge original snapshot** (e.g. `18:00 - 20:00`, 4 stops) needed for accurate historical preview & rollback.
- Applying stops from `AskAiScreen` and `Parse Link` did not yet trigger automatic version recording.

## 2. Implemented Fixes
- **Canonical Role Helpers (`lib/features/plan_hub/domain/trip_models.dart`)**: Added `Trip.roleFor(uid)`, `isOwner(uid)`, `canEdit(uid)`, and `isViewer(uid)`, plus `TripVersionSnapshot.latestAppliedFingerprint` and smart `mergeSummaries` that accumulates stop counts (`Added 1 stop` + `Added 1 stop` → `Added 2 stops`) and preserves every actual change without nesting.
- **Transactional Role Persistence (`lib/features/plan_hub/data/trip_repository.dart`, `plan_settings_screen.dart`)**:
  - `PlanSettingsScreen` stages role edits in `_draftMemberRoles`, enables the AppBar `Save` button, and commits the full updated `members` map atomically so invited members receive the new role immediately via Firestore's real-time stream (no reload/re-login).
  - `updateTripMemberRole` uses a Firestore transaction writing the complete validated `members` map.
- **End-to-End Owner / Editor / Viewer Enforcement**:
  - **Firestore Rules (`firebase/firestore.rules`)**: Added `isTripEditorOrOwnerData(tripData)` blocking Viewers from updating `trips`, creating/updating/deleting `stops`, or writing `versions`, while still allowing `read` on `trips`, `stops`, and `versions`.
  - **Backend (`backend/src/services/invites/inviteService.ts`)**: Blocks Viewers (`403 VIEWER_FORBIDDEN`) from viewing or generating invite links.
  - **Flutter UI**:
    - `TripDetailScreen`: Displays `VIEWER` badge; hides `Add Stop`, `Edit`, `Invite`, `Parse Link`, budget edit pencil, stop edit pencils, and disables `SwipeableActivityRow`; keeps map, routes, day tabs, draggable sheet, and `Ask AI` (Q&A only).
    - `PlanSettingsScreen`: Read-only for Viewers (hides `Save`, cover `+`, `Invite`, `Delete Trip`; disables title & date editing; keeps `Version History` accessible); hides Manage Members controls & `Delete Trip` for Editors.
    - `AskAiScreen`: Viewers can ask travel questions freely, while the "Add Activities to Trip" button is replaced with a read-only notice and guarded at the handler level.
    - `VersionPreviewScreen` & `TripRepository.restoreVersionSnapshot`: Strictly **Owner-only** (`Restore This Version` hidden for Editors & Viewers; enforced in repository).
- **Unified Automatic Version History (`trip_repository.dart`, `trip_detail_screen.dart`, `itinerary_edit_screen.dart`, `plan_settings_screen.dart`, `ask_ai_screen.dart`)**:
  - All edit entry points pass both `beforeTrip`/`beforeStops` and updated `trip`/`stops` to `recordAutoVersion`.
  - Merging edits within 5 minutes preserves the **pre-merge original snapshot** while accumulating all actual changes and updating `latestAppliedFingerprint`.
  - Falls back to creating a new version doc if remote Firestore rules temporarily block `update`, preventing silent data loss.
  - Caps stored versions at **10** and skips zero-diff writes.

## 3. Verification Results
- **Backend**: `npx tsc --noEmit` (`0 errors`), `npm test` (**42 / 42 tests passed**).
- **Flutter**: `flutter analyze` (`No issues found!`), `flutter test` (**45 / 45 tests passed**, including live two-account `Editor → Viewer → Editor` sync, strict Viewer read-only checks, Owner-only Version Restore, and 5-minute merge preserving original `18:00 - 20:00` snapshot).
