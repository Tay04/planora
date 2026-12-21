# Phase 5 — Plan Screen Redesign & Interactive Itinerary Management

## 1. Feature Overview
Redesigned the Plan Screen (`TripDetailScreen`, `/plan/:tripId`) into a full-screen map workspace paired with a 3-state draggable itinerary bottom sheet, dedicated Plan Settings screen, dedicated Itinerary Edit Mode, live place search bottom sheet, swipe-left activity actions, and an inline Activity Edit bottom sheet — while preserving Planora's Design System (`#F6FAFD`, `#FFFFFF`, `#1B2B3A`, `#286EA8`, Lucide icons), English-only copy, real Firestore persistence, and zero mock data.

## 2. Files Created / Modified
- **Created**
  - `lib/features/itinerary/presentation/plan_settings_screen.dart` — Full Plan Settings page (`/plan/:tripId/settings`): Cover Photo upload/removal (via Cloudinary), Plan Title editing, Trip Dates editing (overflow stops safely moved to Unscheduled), real Firestore Version History (save snapshot & restore), Manage Members (Invite, owner role toggle, member removal), 2-step Delete Trip confirmation, and pinned Save Changes bar.
  - `lib/features/itinerary/presentation/itinerary_edit_screen.dart` — Dedicated Itinerary Edit Mode grouped by day showing only title, category, and photo (hiding time & notes), with left Checkboxes, right `ReorderableDragStartListener` handles, live `N selected` counter, bottom batch bar (`Move to` & `Delete`, no `Copy`), top-right `Save`, and unsaved-changes discard prompt.
  - `lib/features/itinerary/presentation/widgets/itinerary_sheets.dart` — Reusable bottom sheets & row wrapper:
    - `showMoveStopDaySheet` (`CupertinoPicker` wheel date picker)
    - `showPlaceSearchSheet` (auto-focused live Geoapify search with switchable day pill, single-tap instant add, duplicate-tap lock)
    - `showEditActivitySheet` (title editing preserving address/lat/lng, multi-line notes with `Add notes...`, Start/End Time wheel picker with `end >= start` validation, keyboard-safe Save)
    - `SwipeableActivityRow` (horizontal left-swipe revealing `Move to` and `Delete` only)
- **Modified**
  - `lib/features/plan_hub/domain/trip_models.dart` — Added `coverPhotoUrl` to `Trip` and new `TripVersionSnapshot` model.
  - `lib/features/plan_hub/data/trip_repository.dart` — Added `watchVersions`, `batchCommitItineraryEdits`, `saveVersionSnapshot`, `restoreVersionSnapshot`, `updateTripMemberRole`, `removeTripMember`; preserved `imageUrl` in `addStop`.
  - `lib/app/app_providers.dart` — Added `tripVersionsProvider`.
  - `lib/app/router.dart` — Registered `/plan/:tripId/settings` route.
  - `lib/features/itinerary/presentation/widgets/planora_route_map.dart` — Added `fullScreen: true` mode with numbered circular pins, route polylines, auto-recenter on day change, and floating `Walk` / `Transit` / `Drive` / `Open in Maps` / Recenter controls.
  - `lib/features/itinerary/presentation/trip_detail_screen.dart` — Rebuilt layout with full-screen map background, floating top nav (`Back | Plan Title | Invite | Settings`), 3-state `DraggableScrollableSheet` (`0.20 / 0.52 / 0.86`), horizontal day tabs, vertical itinerary list, fixed bottom action bar (`Add Stop | Edit | Ask AI`, auto-hiding when collapsed), swipe-left activity cards (removed card Delete icon), and floating confirmation toasts positioned above the bottom action bar.
  - `firebase/firestore.rules` — Permitted `coverPhotoUrl` on `trips`, `imageUrl` on `stops`, and `read, create` on `trips/{tripId}/versions/{versionId}` for trip members.
  - `test/helpers/test_fakes.dart` & `test/widget_test.dart` — Implemented new repository methods on `FakeTripRepository`, updated legacy assertions, and added end-to-end widget tests covering the redesigned Plan Screen.

## 3. Technical Decisions & Data Flow
- **Gesture Isolation**: The `DraggableScrollableSheet` receives `scrollController` on its internal `ListView` while its drag handle uses `DraggableScrollableController.animateTo` to cycle/snap across `0.20`, `0.52`, and `0.86`, preventing map pan/zoom conflicts with vertical itinerary scrolling.
- **Non-Destructive Trip Date Changes**: Shortening a trip's date range in `PlanSettingsScreen` moves stops beyond the new duration to `dayIndex: 0` (`Unscheduled`) in a single atomic `batchCommitItineraryEdits` write rather than deleting user stops.
- **Real Firestore Version History**: Snapshots are stored under `trips/{tripId}/versions/{versionId}` containing the full stops array and metadata; restoring a snapshot atomically replaces stops via `restoreVersionSnapshot` without mock data.
- **Keyboard & Toast Safety**: `showEditActivitySheet` and `showPlaceSearchSheet` wrap content with `MediaQuery.viewInsetsOf(context).bottom` padding so inputs, time pickers, and Save buttons stay visible above soft keyboards; `TripDetailScreen._showToast` clears stale snackbars and floats with `bottom: 84` margin so it never obscures the fixed bottom action bar.

## 4. Verification & Test Results
- `flutter analyze`: **No issues found!** (0 errors, 0 warnings, 0 infos)
- `flutter test`: **41 / 41 tests passed** (including `Redesigned Plan Screen: Top Bar order, Plan Settings & Version History, Edit Mode, Activity Edit Sheet & Swipe Actions`, degenerate `1.4x1.4` and `300px` overflow tests, Expense, Ask AI, Navigation, and Invite Link regression suites).

## 5. Deployment Reminder
Deploy the updated Firestore security rules before testing cover photos and version history against live Firebase:
```powershell
firebase deploy --only firestore:rules
```
