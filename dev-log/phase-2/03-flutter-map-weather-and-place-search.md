# Phase 2.3 — Interactive Flutter Map, Open-Meteo Weather Alerts & Place Search

## 1. Feature Overview
Replaces the Phase 1 desktop map placeholder with a live, cross-platform **`flutter_map`** workspace (`PlanoraRouteMap`) displaying Geoapify/OpenStreetMap tiles, numbered terracotta stop pins, route polylines, travel mode switching (`Walk`, `Transit`, `Drive`), and native Google/Apple Maps deep-linking. Adds an **Open-Meteo Hourly Weather Alert** card to Plan Daily and **350ms debounced Place Search Autocomplete** to the Add/Edit Stop dialog.

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `pubspec.yaml` | Modified | Added `flutter_map ^8.4.0`, `latlong2 ^0.10.1`, `dio ^5.11.1`, and `url_launcher ^6.3.3`. |
| `lib/core/network/planora_api_client.dart` | Created | Shared Dio client with automatic `Authorization: Bearer <Firebase_ID_Token>` interceptor and Android Emulator (`10.0.2.2`) / Web (`localhost`) base URL resolution. |
| `lib/core/utils/map_launcher.dart` | Created | Zero-quota turn-by-turn deep-link helper opening Apple Maps on iOS and Google Maps on Android/Web via `url_launcher`. |
| `lib/features/itinerary/data/geo_weather_repository.dart` | Created | `GeoWeatherRepository`, `LiveGeoWeatherRepository` (BFF + direct Open-Meteo public fallback + Haversine route fallback), and `OfflineDemoGeoWeatherRepository`. |
| `lib/features/itinerary/presentation/widgets/planora_route_map.dart` | Created | Interactive `flutter_map` widget with numbered markers, terracotta polylines, recenter bounds control, mode selector, and required Geoapify/OSM attribution. |
| `lib/features/itinerary/presentation/trip_detail_screen.dart` | Modified | Integrated 50/50 split-pane `PlanoraRouteMap` on Desktop Web, collapsible map toggle on Mobile/Tablet, Open-Meteo `_WeatherAlertBanner`, debounced Place Search inside `_StopEditorDialog`, and per-stop Navigate deep-links. |
| `lib/features/plan_hub/domain/trip_models.dart` | Modified | Added optional `lat` and `lng` parameters to `TripStop.copyWith()`. |

## 3. Code Explanation
- **`PlanoraRouteMap`**: Computes map center from stops with non-zero coordinates, fetches polylines via `geoWeatherRepositoryProvider.getDirections()`, and renders interactive circular markers (`#DF6A50` active terracotta / `#221D1A` focused espresso). Skips live `TileLayer` HTTP requests only inside headless `TestWidgetsFlutterBinding` tests so automated widget tests stay deterministic and zero-flake while Android/iOS/Web render real map tiles.
- **`_WeatherAlertBanner`**: Watches `dayWeatherProvider((lat, lng, dateYmd))` inside Plan Daily. When `rainAlert.hasRainRisk` is true, renders a high-contrast warm ochre card (`PlanoraColors.ochreSoft`) with temperature range, rain probability window, and a 1-tap **"Ask AI for Rain-Safe Swap"** button that stores the context in `pendingAiPromptProvider` and routes to `/ask-ai`.
- **Debounced Place Search (`_StopEditorDialog`)**: Uses a 350ms `Timer` on `_titleCtrl` changes to avoid unnecessary Geoapify credits; tapping a suggestion locks `(lat, lng)` and auto-fills title, address, and category.

## 4. Implementation Logic
1. User opens `/plan/:tripId` → Desktop Web immediately displays the persistent `PlanoraRouteMap` beside the itinerary; Mobile offers a 1-tap `Show Route Map` toggle.
2. Switching to any Day tab triggers `dayWeatherProvider` and updates map pins + polyline to that day's stops.
3. Tapping **Open in Maps** or the stop card's navigation icon launches native Google/Apple Maps turn-by-turn directions with zero API consumption.

## 5. Data Flow
`TripDetailScreen` → `geoWeatherRepositoryProvider` (`LiveGeoWeatherRepository` via `PlanoraApiClient` / `OfflineDemoGeoWeatherRepository`) → `PlanoraRouteMap` (`PolylineLayer` + `MarkerLayer`) & `_WeatherAlertBanner` → `pendingAiPromptProvider` → `/ask-ai`.

## 6. Technical Decisions
- **Why include a direct Open-Meteo fallback in `LiveGeoWeatherRepository`?** Open-Meteo requires no API key and allows browser CORS, so live Firebase users still receive real hourly weather forecasts even if they haven't started the local Express BFF server yet.

## 7. Dependencies
- `flutter_map ^8.4.0`, `latlong2 ^0.10.1`, `dio ^5.11.1`, `url_launcher ^6.3.3`.

## 8. Error Handling & Security
- Map tile attribution (`Powered by Geoapify & © OpenStreetMap` when `GEOAPIFY_TILE_KEY` is passed, or `© OpenStreetMap contributors · © CARTO` in default CARTO Voyager fallback mode) is permanently visible on the map viewport to satisfy tile provider licensing and avoid public `tile.openstreetmap.org` usage policy warnings.
- If routing or weather APIs are unreachable, polylines degrade gracefully to Haversine estimates and the weather card hides silently rather than crashing the itinerary view.

## 9. Testing
- Verified in `test/widget_test.dart` (Desktop 50/50 split-pane `PlanoraRouteMap`, Open-Meteo Weather Alert banner, and Weather Alert → Ask AI navigation) and visually verified in Chrome Flutter Web.

## 10. Known Limitations
- Geoapify raster map tiles default to CORS-enabled CARTO Voyager raster tiles (`https://basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png`) unless `--dart-define=GEOAPIFY_TILE_KEY=...` is passed at build time.
