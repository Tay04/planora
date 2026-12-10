# Phase 1.3 — Plan Hub, Plan Overall & Plan Daily CRUD + Drag Reorder

## 1. Feature Overview
Replaces the Phase 0 Plan shell with full end-to-end **Trip & Itinerary CRUD** matching our Unified `A+B+D` Design System across Android, iOS, and Flutter Web:
- **Plan Hub (`/plan`)**: Active Trip Telemetry Hero, Budget Preview Strip, Saved Folder Spotlight, status filter chips, Trip List cards, and interactive **Create New Plan** dialog.
- **Trip Detail (`/plan/:tripId`)**: Unified **Plan Overall** (Overview tab with 12-segment bar, expandable multi-day route chain, AI attribution, and Expense preview) + **Plan Daily** (Day tabs + Unscheduled backlog, left-aligned `JetBrains Mono` timestamp rail, inline edit/delete stop, **Add Stop** dialog, and **Drag-to-Reorder** using fractional `orderRank`) + **Desktop Web 50/50 Split Workspace**.

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `lib/features/plan_hub/data/trip_repository.dart` | Created | `TripRepository` interface, `FirestoreTripRepository` (atomic batches + real-time `snapshots()`), and `OfflineDemoTripRepository`. |
| `lib/features/plan_hub/presentation/plan_screen.dart` | Created | Complete Plan Hub UI + `_CreateTripDialog` (`ConsumerStatefulWidget`) with proper controller disposal. |
| `lib/features/itinerary/presentation/trip_detail_screen.dart` | Created | Complete Plan Overall + Plan Daily screen + `_StopEditorDialog` + `ReorderableListView.onReorderItem` + Desktop Route Map Split Panel. |

## 3. Code Explanation
- **Atomic Firestore Writes (`FirestoreTripRepository.addStop` / `deleteStop`)**: Uses `WriteBatch` to write/delete the stop document in `trips/{tripId}/stops` AND increment/decrement `trips/{tripId}.stopCount` in one atomic operation so trip counters stay accurate.
- **Dedicated Stateful Dialog Widgets (`_CreateTripDialog`, `_StopEditorDialog`)**: Each dialog owns and disposes its `TextEditingController`s inside `State.dispose()`, preventing Flutter's `TextEditingController was used after being disposed` error during dialog exit animations.
- **Flutter 3.41+ `onReorderItem`**: Uses the non-deprecated `ReorderableListView.builder(onReorderItem: ...)` callback paired with `OrderRankUtils.computeReorderedRank()` so reordering a stop updates only a single stop's `orderRank` field.
- **Adaptive Desktop Split-Pane (`context.isExpanded`)**: At `>= 1024dp` on Flutter Web, `TripDetailScreen` renders the scrollable itinerary on the left (`flex: 6`) beside a persistent Route Map Workspace (`flex: 5`) showing the active stop sequence — ready to mount `flutter_map` + Geoapify tiles in Phase 2 without layout refactoring.

## 4. Implementation Logic
1. `PlanScreen` watches `tripsStreamProvider` and `savedFoldersStreamProvider`.
2. Creating a trip calls `tripRepository.createTrip(...)`, inserts the trip, and pushes `/plan/:tripId` automatically.
3. On `TripDetailScreen`, switching Day tabs filters `tripStopsProvider(tripId)` by `dayIndex` (`-1` = Overview, `1..N` = Days, `0` = Unscheduled).
4. Moving a trip to trash sets `status = 'trashed'` (soft delete) so it remains recoverable in **Profile → Plan Trash**.

## 5. Data Flow
`UI Action (Create Trip / Add Stop / Reorder / Trash)` → `TripRepository` → `Cloud Firestore` (or `OfflineDemoTripRepository` in Demo Mode) → Real-time `StreamProvider` → Immediate rebuild on `PlanScreen` & `TripDetailScreen`.

## 6. Technical Decisions
- **Soft-delete to Plan Trash**: Moving a trip to trash instead of immediate hard deletion protects users from accidental data loss and directly matches the original app's `Plan Trash` feature.
- **Wrap layout for Day Header actions**: Using `Wrap` for the Day headline + `Reorder` / `Add Stop` buttons prevents narrow mobile screen overflows across accessibility font scales.

## 7. Dependencies
- `cloud_firestore ^7.2.0`, `flutter_riverpod ^3.5.0`, `go_router ^18.2.0`, `lucide_icons_flutter ^4.0.5`, `intl ^0.20.2`.

## 8. Error Handling & Security
- Form dialogs validate minimum title length (`>= 2` chars) with inline crimson error messages before submitting.
- Stream errors render clean English error cards instead of crashing the widget tree.

## 9. Testing
- Tested in `test/widget_test.dart` on both **Mobile (`393×852`)** (Create Trip → Day 1 → Add Stop → Verify rendered on timestamp rail) and **Desktop Web (`1440×900`)** (Open Singapore trip → Verify 50/50 Split Workspace → Day 1 timeline → Reorder mode).

## 10. Known Limitations
- Interactive map tiles (`flutter_map` + Geoapify), live walking ETA calculation, and Open-Meteo rain alerts are intentionally scheduled for **Phase 2**.
