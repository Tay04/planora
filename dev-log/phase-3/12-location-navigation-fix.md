# Phase 3 — Location Navigation Bug Fix (Android, iOS & Flutter Web)

## 1. Feature & Bug Overview

Previously, tapping the **Navigation** button on stops inside `TripDetailScreen` (Daily timeline) or `"Open in Maps"` on `PlanoraRouteMap` could fail silently, open a generic/default search screen, or navigate to the wrong city when two places shared a name.

This fix upgrades the entire Location Navigation pipeline end-to-end across **Android**, **iOS**, **Flutter Web**, and the **Express Geoapify/AI Backend**:
- Always prioritizes **verified WGS-84 latitude/longitude** over ambiguous place names.
- Validates coordinates against WGS-84 bounds and checks geographic consistency with the trip's destination city.
- Resolves missing stop coordinates via proximity-biased **Geoapify** search (on save, during AI itinerary generation, and on-demand at navigation time) and persists resolved coordinates back to Firestore.
- Configures required Android 11+ `<queries>` and iOS `LSApplicationQueriesSchemes` so native map apps and browsers open reliably.
- Displays clear English SnackBar error feedback (with a 1-tap `"Open Maps"` retry action when applicable) whenever location data is missing or launching fails.

---

## 2. Root Cause Analysis

1. **Missing Android 11+ `<queries>` & iOS `LSApplicationQueriesSchemes`**:
   - `android/app/src/main/AndroidManifest.xml` only declared `PROCESS_TEXT`, omitting `ACTION_VIEW` intents for `https`, `http`, `geo`, and `google.navigation`. On Android 11+ (API 30+), package visibility blocks `url_launcher` from resolving external browsers/Google Maps.
   - `ios/Runner/Info.plist` lacked `LSApplicationQueriesSchemes` (`comgooglemaps`, `maps`, `https`, `http`).
2. **Silent Failure & Incomplete Fallback in `MapLauncher`**:
   - `MapLauncher.openDirections()` returned `Future<bool>` with no error details, and both call sites (`trip_detail_screen.dart` and `planora_route_map.dart`) ignored the return value completely.
   - Launching with only `LaunchMode.externalApplication` had no fallback for Flutter Web (`webOnlyWindowName: '_blank'` + `LaunchMode.platformDefault`), Android `geo:` URI, or in-app browser tabs.
   - Missing coordinates fell back to `/maps/search/` with an unqualified `title` (e.g., `"Central Market"` without city/country) instead of a destination-qualified `/maps/dir/` navigation link, and `PlanoraRouteMap` mapped `transit` mode to `'walking'`.
3. **Unverified / Missing Stop Coordinates (`0, 0` or LLM Hallucinations)**:
   - In `backend/src/services/ai/orchestrator.ts`, Geoapify grounding only ran when `lat === 0 && lng === 0`, did not pass destination proximity bias (`lat`/`lng`), and accepted raw LLM coordinates even when out-of-region.
   - In `_StopEditorDialog`, typing a place name manually without selecting a Geoapify dropdown item saved `lat: 0, lng: 0`, and editing an existing stop's title retained stale coordinates from the previous place.

---

## 3. Files Created / Modified

| File | Purpose |
|---|---|
| `android/app/src/main/AndroidManifest.xml` | Added Android 11+ `<queries>` for `ACTION_VIEW` (`https`, `http`, `geo`, `google.navigation`). |
| `ios/Runner/Info.plist` | Added `LSApplicationQueriesSchemes` (`comgooglemaps`, `maps`, `https`, `http`). |
| `lib/core/utils/map_launcher.dart` | Rebuilt `MapLauncher` with `MapNavigationResult`, `hasValidCoordinates()`, `distanceKm()`, `areCoordinatesConsistentWithDestination()`, `buildQualifiedQuery()`, `buildNavigationUri()`, platform-specific launch fallbacks (Web `_blank`, iOS Google Maps/Apple Maps, Android Google Maps/`geo:`/browser), and `@visibleForTesting` hooks. |
| `lib/features/plan_hub/domain/trip_models.dart` | Hardened `TripStop.fromMap()` to read `location.lat`/`location.lng`/`location.lon` with graceful fallback to top-level keys. |
| `lib/features/itinerary/presentation/trip_detail_screen.dart` | Added `_navigateToStop()` with coordinate verification, on-demand proximity-biased Geoapify resolution + Firestore persistence, clear English SnackBar errors + `"Open Maps"` action, tooltip & key on stop navigation button, stale-coordinate reset on title edit, and auto-geocoding on manual stop save. |
| `lib/features/itinerary/presentation/widgets/planora_route_map.dart` | Wired `"Open in Maps"` (`route-map-open-maps-btn`) to pass verified coordinates, full city/country/address context, accurate `walking`/`driving`/`transit` mode, and clear English error feedback. |
| `backend/src/services/ai/orchestrator.ts` | Upgraded `_buildVerifiedRouteCard()` to match `nearbyPlaces` first, run proximity-biased Geoapify verification within a 120 km radius of the destination city, and discard out-of-region LLM coordinates. |
| `test/map_launcher_test.dart` | Created 7 unit tests verifying coordinate bounds, region sanity checks, deduplicated queries, Google/Apple Maps URIs, missing-location error messages, and launch failure handling. |
| `test/widget_test.dart` | Added end-to-end widget test verifying Day 1 stop navigation coordinates, Route Map `Transit` mode navigation, and clear English SnackBar error feedback on launch failure. |

---

## 4. Implementation Logic & Data Flow

```mermaid
flowchart TD
  A["Tap Stop Navigation or Open in Maps"] --> B{"Valid & in-region lat/lng?"}
  B -- Yes --> C["Build Google Maps / Apple Maps Directions URI with exact lat,lng"]
  B -- No --> D["Build deduplicated query: title + address + city + country"]
  D --> E{"Query empty?"}
  E -- Yes --> F["Show clear English error SnackBar (no default map launched)"]
  E -- No --> G["Query Geoapify searchPlaces with trip destination proximity bias"]
  G --> H{"Match within 150 km?"}
  H -- Yes --> I["Persist verified lat/lng to Firestore & launch Directions URI with coords"]
  H -- No --> J["Launch Google Maps Directions URI with qualified query"]
  C --> K["Platform Launch: Web (_blank) / iOS (Google->Apple->Browser) / Android (Google->geo->Browser)"]
  I --> K
  J --> K
  K --> L{"Launch succeeded?"}
  L -- Yes --> M["External map app / tab opens exact destination"]
  L -- No --> N["Show English error SnackBar + Open Maps retry action"]
```

---

## 5. Testing Results

| Check / Test | Command | Actual Result |
|---|---|---|
| Backend Unit & Integration Tests | `npm test` (Vitest) | **8 test files, 32/32 tests passed** |
| Backend TypeScript Build | `npm run build` (`tsc`) | Passed (`0` errors) |
| Flutter Static Analysis | `flutter analyze` | `No issues found!` |
| Flutter Automated Test Suite | `flutter test` | **29/29 tests passed** (`test/map_launcher_test.dart`: 7/7 passed; `test/widget_test.dart`: `Location Navigation` widget test + all existing tests passed) |
| Flutter Web Production Build | `flutter build web --release` | `√ Built build\web` |

---

## 6. Known Limitations

- On Flutter Web browsers with strict pop-up blockers enabled, if a legacy stop with `0, 0` coordinates triggers an async Geoapify lookup before opening the new tab, the browser may block the deferred pop-up; Planora detects this and presents a SnackBar with a direct **"Open Maps"** action button so a single fresh click opens the resolved coordinates immediately.
- Offline devices without cached coordinates cannot reach Geoapify for on-demand lookup and will fall back to a destination-qualified Google Maps query.
