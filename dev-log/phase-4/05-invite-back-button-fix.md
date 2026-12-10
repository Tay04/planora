# Phase 4.5 — Trip Collaboration Back Button Fix (Empty Navigation Stack)

## 1. Feature & Bug Overview

When a collaborator joined a trip by pasting or tapping a 24-hour Invite Link (`/invite/:token`) and tapping **"Open Trip"**, clicking the top-left Back Button on `TripDetailScreen` did nothing.

This fix ensures that tapping the top-left Back Button (as well as Android/iOS system back gestures) always returns smoothly to the **Main Plan Screen (`/plan`)** showing the newly joined collaborative trip, even when `TripDetailScreen` was opened directly via a deep link or `context.go()` with no previous route in the navigation stack.

---

## 2. Root Cause Analysis

1. In `InviteAcceptScreen` (`lib/features/itinerary/presentation/invite_accept_screen.dart`), tapping **"Open Trip"** navigated via `context.go('/plan/$_joinedTripId')`.
2. Because `/plan/:tripId` is a top-level `GoRoute` attached to `rootNavigatorKey`, `context.go('/plan/:tripId')` replaced the root navigation stack with `TripDetailScreen` as its sole page (`context.canPop() == false`).
3. In `TripDetailScreen` (`lib/features/itinerary/presentation/trip_detail_screen.dart`), three navigation handlers called `context.pop()` unconditionally without checking `context.canPop()`:
   - Top-left AppBar Back Button (`leading: IconButton(onPressed: () => context.pop())`)
   - Post-trash navigation (`context.pop()`)
   - Trip-not-found `"Back to Plan"` button (`onPressed: () => context.pop()`)
4. Calling `context.pop()` on a single-entry `GoRouter` stack threw `GoError: There is nothing to pop`, making the Back Button appear completely unresponsive. (Additionally, `DesignSystemShowcaseScreen` had an unguarded `context.pop()`.)

---

## 3. Files Created / Modified

| File | Purpose |
|---|---|
| `lib/features/itinerary/presentation/trip_detail_screen.dart` | Added `_navigateBackToPlan()` (`if (context.canPop()) context.pop(); else context.go('/plan');`), wired it into the AppBar Back Button (`trip-detail-back-btn`), post-trash navigation, and `"Back to Plan"` button, and wrapped `Scaffold` in `PopScope` so Android/iOS system back gestures also fall back to `/plan` instead of closing the app. |
| `lib/features/itinerary/presentation/invite_accept_screen.dart` | Added `ref.invalidate(tripsStreamProvider)` immediately after `acceptInvite()` succeeds so `PlanScreen` always displays the newly joined collaborative trip right away. |
| `lib/features/design_system/design_system_showcase_screen.dart` | Guarded its Back button with `if (context.canPop()) context.pop(); else context.go('/plan');`. |
| `test/widget_test.dart` | Extended the invite deep-link end-to-end test to tap **"Open Trip"** -> verify `TripDetailScreen` loads directly -> tap `trip-detail-back-btn` -> verify return to `PlanScreen` (`New Trip`) showing the joined collaborative trip with zero exceptions. |

---

## 4. Implementation Logic

```mermaid
flowchart TD
  A["Collaborator opens /invite/:token"] --> B["InviteAcceptScreen calls acceptInvite() & invalidates tripsStreamProvider"]
  B --> C["User taps Open Trip -> context.go('/plan/:tripId')"]
  C --> D["TripDetailScreen mounted (canPop == false)"]
  D --> E["User taps top-left Back Button or system Back gesture"]
  E --> F{"context.canPop()?"}
  F -- Yes (normal push from Plan) --> G["context.pop()"]
  F -- No (direct invite / deep link) --> H["context.go('/plan') -> Main Plan Screen showing joined trip"]
```

---

## 5. Testing Results

| Check | Command | Actual Result |
|---|---|---|
| Static Analysis | `flutter analyze` | `No issues found!` |
| Full Automated Test Suite | `flutter test` | **33/33 tests passed** (including `Invite deep link preserves token across AuthScreen and auto-joins trip after sign-in` verifying `Open Trip` -> `trip-detail-back-btn` -> `PlanScreen` showing `Singapore Culinary & Heritage Walk` with zero exceptions) |
| Production Web Build | `flutter build web --release` | `√ Built build\web` |

---

## 6. Known Limitations

- If a user visits `https://planora-456d0.web.app`, remember to redeploy Hosting (`npx firebase-tools deploy --only hosting --project planora-456d0`) so the live hosted web build reflects this fix (local `http://localhost:8787` is already updated).
