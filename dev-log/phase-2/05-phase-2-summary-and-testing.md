# Phase 2.5 — Phase 2 Summary, Verification Results & Run Guide

## 1. Feature Overview
Completes **Phase 2 — Geoapify Maps, Open-Meteo Weather & Core Ask AI** across Flutter (Android, iOS-ready & Flutter Web) and the Express TypeScript BFF, preserving the confirmed **Unified `A+B+D` Design System**, English-only copy (with `"Expense"` standardized everywhere), unified Lucide SVG icons, and strict isolation between live APIs, `AI_MOCK_MODE`, and Offline Demo Mode.

## 2. Completed Tasks
- **Geoapify & Open-Meteo Express BFF (`backend/`):**
  - Built zero-dependency `TtlLruCache<T>` (`24h` Geoapify Places/Routes, `3h` Open-Meteo Weather, `12h` AI).
  - Implemented `GeoapifyService` (`RoutingProvider` interface, Autocomplete Place Search, Multi-Stop GeoJSON Polyline Routing, and Haversine failover on `429`/5xx/unconfigured).
  - Implemented `OpenMeteoService` (free hourly temperature & precipitation probability with structured `rainAlert` triggers when `>= 45%`, zero API key required).
  - Exposed Zod-validated endpoints: `GET /api/v1/places/search`, `POST /api/v1/routes/directions`, `GET /api/v1/weather/forecast`.
- **AI Orchestrator with Gemini 2.5 Flash & Groq Fallback (`backend/`):**
  - Installed `@google/genai ^3.8.0` and `groq-sdk ^1.6.0`.
  - Implemented `AiOrchestrator` (`POST /api/v1/ai/chat`, `POST /api/v1/ai/generate-plan`): PII stripping (`stripPii`) → 12h LRU cache → Primary **Gemini 2.5 Flash** (+ 1x Zod self-repair) → automatic **Groq Llama 3.3 70B** fallback on `429`/5xx/timeout → Hallucination Guard (Geoapify coordinate grounding, walking transit legs, and deterministic integer-cent budget sum) → HTTP `503` retryable error if all providers fail.
  - Preserved strict `AI_MOCK_MODE` separation (`meta.isMock: true`).
- **Interactive `flutter_map`, Weather Alert & Place Search (`lib/`):**
  - Installed `flutter_map ^8.4.0`, `latlong2 ^0.10.1`, `dio ^5.11.1`, `url_launcher ^6.3.3`.
  - Built `PlanoraApiClient` (auto Firebase Bearer JWT), `MapLauncher` (native Google/Apple Maps deep-link), `GeoWeatherRepository` (Live BFF + direct Open-Meteo public fallback + Offline Demo Mode), and `PlanoraRouteMap` (numbered terracotta pins, route polylines, `Walk`/`Transit`/`Drive` pills, recenter bounds, and required Geoapify/OSM attribution).
  - Upgraded `TripDetailScreen` with persistent 50/50 split `PlanoraRouteMap` on Desktop Web, collapsible map toggle on Mobile, Open-Meteo `_WeatherAlertBanner` with 1-tap `Ask AI for Rain-Safe Swap`, debounced Place Search Autocomplete in `_StopEditorDialog`, and per-stop Navigate deep-links.
- **Full Responsive Ask AI & Build Itinerary (`lib/features/ask_ai/`):**
  - Built `AskAiScreen` with Desktop `280px` Conversations History Sidebar + centered `760px` chat workspace, Mobile thread bottom sheet, honest provider/mock tags, inline **Structured Route Cards**, and 1-tap **`Build Itinerary`** saving real grounded Trips + Stops straight into Cloud Firestore (or Offline Demo Mode) and opening `TripDetailScreen`.

## 3. Created & Modified Files
- **Backend:** `backend/package.json`, `backend/src/utils/ttlCache.ts`, `backend/src/services/geo/geoapify.ts`, `backend/src/services/geo/openMeteo.ts`, `backend/src/routes/geo.routes.ts`, `backend/src/services/ai/schemas.ts`, `backend/src/services/ai/gemini.ts`, `backend/src/services/ai/groq.ts`, `backend/src/services/ai/mockFixtures.ts`, `backend/src/services/ai/orchestrator.ts`, `backend/src/routes/ai.routes.ts`, `backend/src/app.ts`, `backend/src/routes/health.routes.ts`, `backend/src/tests/geo.test.ts`, `backend/src/tests/ai.test.ts`
- **Flutter:** `pubspec.yaml`, `lib/core/network/planora_api_client.dart`, `lib/core/utils/map_launcher.dart`, `lib/features/itinerary/data/geo_weather_repository.dart`, `lib/features/itinerary/presentation/widgets/planora_route_map.dart`, `lib/features/itinerary/presentation/trip_detail_screen.dart`, `lib/features/ask_ai/data/ask_ai_repository.dart`, `lib/features/ask_ai/presentation/ask_ai_screen.dart`, `lib/features/plan_hub/domain/trip_models.dart`, `lib/features/plan_hub/data/trip_repository.dart`, `lib/app/app_providers.dart`, `lib/app/router.dart`
- **Tests & Docs:** `test/widget_test.dart`, `dev-log/README.md`, `dev-log/phase-2/01..05*.md`

## 4. Installed Dependencies
- **Backend (`backend/package.json`):** `@google/genai ^3.8.0`, `groq-sdk ^1.6.0`
- **Flutter (`pubspec.yaml`):** `flutter_map ^8.4.0`, `latlong2 ^0.10.1`, `dio ^5.11.1`, `url_launcher ^6.3.3`

## 5. Issues & Bug Fixes Caught During Phase 2 Testing
1. **Dart 3.12 lint `use_null_aware_elements`:** Replaced `if (days != null) 'days': days` with `'days': ?days` in `LiveAskAiRepository.sendMessage()` for zero analyzer issues.
2. **Headless widget test map tiles:** Guarded `TileLayer` in `PlanoraRouteMap` when running under `TestWidgetsFlutterBinding` so `flutter test` stays 100% deterministic while Android, iOS, and Chrome Web render live map tiles (`HTTP 200`).

## 6. Verified Testing Results
| Check | Command / Verification | Result |
| :--- | :--- | :--- |
| **Backend TS & API Tests** | `cd backend && npm run typecheck && npm test` | **PASS** — `0` TS errors, **13/13** Vitest + Supertest tests passed (`health`, `auth`, `geo`, `ai` incl. Gemini `429` → Groq failover & grounding) |
| **Flutter Static Analysis** | `flutter analyze` | **PASS** — `No issues found!` |
| **Flutter Unit & Widget Tests** | `flutter test` | **PASS** — **7/7** passed (4 fractional rank tests + Mobile flow + Desktop split-pane + Phase 2 Weather Alert → Ask AI → Build Itinerary) |
| **Flutter Web Release Build** | `flutter build web --release` | **PASS** — `√ Built build\web` (Wasm dry run succeeded) |
| **Live Chrome Web Walkthrough** | Chrome preview at `http://127.0.0.1:8787` (`1440×900`) | **PASS** — **0** console errors; live OSM tiles (`HTTP 200`), numbered pins & terracotta polyline, `WEATHER ALERT · OPEN-METEO`, `CONVERSATIONS` sidebar, and `Singapore Rain-Safe Indoor Loop` Route Card verified visually |
| **Android APK Compilation** | `flutter build apk --debug` | **PASS** — `√ Built build\app\outputs\flutter-apk\app-debug.apk` |

## 7. How to Run & Connect Live Phase 2 Keys
- **Instant Preview (already served):** Open **http://localhost:8787** in Chrome (use `Continue in Offline Demo Mode` to test live Map tiles, Weather Alert, and Ask AI → Build Itinerary with zero keys, or sign in with your `planora-456d0` account!).
- **Run the Express BFF Locally (with Free-Tier Keys or `AI_MOCK_MODE=true`):**
  1. Copy `backend/.env.example` → `backend/.env`
  2. Add free keys (no credit card required):
     - `GEMINI_API_KEY` (Google AI Studio)
     - `GROQ_API_KEY` (Groq Console — fallback)
     - `GEOAPIFY_API_KEY` (Geoapify — Place Search & Routing)
     - Or set `AI_MOCK_MODE=true` for zero-quota local testing
  3. Start the server:
     ```powershell
     cd C:\Users\xinxi\planora\backend
     npm run dev
     ```
- **Run Flutter (Chrome Web or Android Emulator):**
  ```powershell
  cd C:\Users\xinxi\planora
  flutter run -d chrome
  # Or Android Emulator:
  flutter emulators --launch Pixel_10
  flutter run -d android
  ```

## 8. Known Limitations & Next Steps (Phase 3 — After `"OK"`)
- **Known Limitations:** In-memory BFF LRU caches reset on server restart; multi-device Firestore AI thread sync and multimodal Vision tools (`Receipt OCR`, `Photo Translate`) are slated for Phase 4.
- **Next Phase (Phase 3 — Expense Tracker & Real-Time Collaboration):**
  - Build full **Expense** screen (`/expense`) with custom 2-decimal calculator keypad, category filters, integer-cent split calculator (`Equal` / `Exact` / `Personal`), private vs. group visibility isolation, and `fl_chart` Spending Overview Dashboard (Donut Chart, Daily Spend Bars, Group Settlement).
  - Build Express `/api/v1/currency/rates` (24h cached Frankfurter ↔ ExchangeRate-API failover), `/api/v1/trips/:tripId/settlement` (minimum-cash-flow algorithm), and 24-hour `/api/v1/invites` atomic join links.
