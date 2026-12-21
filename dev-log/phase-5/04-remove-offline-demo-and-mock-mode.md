# Remove Offline Demo Mode & `AI_MOCK_MODE` (Live APIs Only)

## Feature Overview
Completely removed client-side **Offline Demo Mode** and server-side **`AI_MOCK_MODE`** from Planora so that both the Flutter app (Android, iOS, Flutter Web) and the Node.js Express TypeScript BFF exclusively call real Firebase services, live AI providers (**Google Gemini** primary with automatic **Groq** failover), and real external travel APIs (**Geoapify**, **Open-Meteo**, **ExchangeRate-API / Frankfurter**, and **Cloudinary**). All legitimate caching (`TtlLruCache` on the backend, Firestore offline persistence, and 12h FX client caching) remains intact.

## Files Deleted
- `backend/src/services/ai/mockFixtures.ts` — Removed synthetic backend itinerary fixtures.
- `lib/features/plan_hub/data/demo_fixtures.dart` — Removed client-side sample trips, stops, profile, and folders.
- `lib/features/plan_hub/plan_shell_screen.dart` — Removed unused Phase 0 shell screen referencing `offlineDemoModeProvider`.
- `lib/features/profile/profile_shell_screen.dart` — Removed unused Phase 0 profile demo toggle shell.

## Files Created
- `test/helpers/test_fakes.dart` — Test-only in-memory repository fakes (isolated strictly under `test/`, never bundled into production `lib/`) for deterministic `flutter test` execution.

## Files Modified
### Backend (`backend/` & Deployment Config)
- `backend/src/config/env.ts` — Removed `AI_MOCK_MODE` from Zod validation, startup warnings, and diagnostics.
- `backend/src/index.ts` — Removed `aiMode` mock ternary from server startup log.
- `backend/src/routes/health.routes.ts` — Reported `aiMode: 'live'` unconditionally.
- `backend/src/services/ai/orchestrator.ts` — Removed `isMockMode`, `isMock` metadata, and `buildMockItineraryFromState` branch; always runs real 12h `TtlLruCache` + Gemini primary -> Groq fallback.
- `backend/src/services/ai/phase4Tools.ts` — Removed `isMockMode`, `isMock`, and mock responses from `scanReceipt`, `translatePhoto`, `parseLink`, and `judgeRoute`.
- `backend/src/tests/ai.test.ts` & `backend/src/tests/phase4.test.ts` — Removed `isMockMode` test options and verified streaming/error paths via injected test `AiTextProvider` stubs.
- `backend/.env`, `backend/.env.example`, `render.yaml` — Removed `AI_MOCK_MODE`.

### Flutter Frontend (`lib/`)
- `lib/app/app_providers.dart` — Removed `OfflineDemoModeNotifier`, `offlineDemoModeProvider`, and all `_demo*RepoProvider` swaps so every provider directly uses live Firebase / live Express BFF repositories.
- `lib/app/router.dart` — Removed `offlineDemoModeProvider` auth bypass and listener; GoRouter strictly enforces Firebase Authentication.
- `lib/core/responsive/planora_adaptive_scaffold.dart` — Removed `_OfflineDemoBanner` and Desktop sidebar `OFFLINE DEMO` toggle card.
- `lib/core/firebase/firebase_bootstrap.dart` & `lib/core/network/planora_api_client.dart` — Updated network/initialization error messages to friendly English retry guidance without mentioning Demo Mode.
- `lib/core/utils/planora_image_picker.dart` — Removed `sampleDemoImage(...)`.
- `lib/features/auth/data/auth_repository.dart` & `lib/features/auth/presentation/auth_screen.dart` — Removed `OfflineDemoAuthRepository`, `AppUser.isDemo`, and the `"Continue in Offline Demo Mode"` card.
- `lib/features/profile/data/profile_repository.dart` & `lib/features/profile/presentation/profile_screen.dart` — Removed `OfflineDemoProfileRepository` and the `"Offline Demo Mode"` settings row.
- `lib/features/plan_hub/data/trip_repository.dart`, `lib/features/expense_tracker/data/expense_repository.dart`, `lib/features/expense_tracker/data/fx_invite_repository.dart`, `lib/features/itinerary/data/geo_weather_repository.dart`, `lib/features/ask_ai/data/ask_ai_repository.dart`, `lib/features/ask_ai/data/phase4_tools_repository.dart` — Removed all `OfflineDemo*` repository implementations and `isMock` flags.
- `lib/features/itinerary/presentation/trip_detail_screen.dart` — Removed `offlineDemoModeProvider` bypass on the 7-day Open-Meteo weather forecast window.
- `lib/features/ask_ai/presentation/ask_ai_screen.dart` — Removed `OFFLINE DEMO` / `MOCK AI` badges and added a working **Retry** button (`_lastFailedPrompt` / `isRetry: true`) to the Ask AI error banner without duplicating user messages.
- `lib/features/ask_ai/presentation/widgets/phase4_ai_modals.dart` — Removed `"Try Sample Receipt"` and `"Try Sample Menu"` demo buttons and added **Retry** buttons to the Receipt Scanner, Photo Translator, and Parse Link error cards.

### Documentation & Tests
- `README.md`, `docs/deployment-and-defense-guide.md`, `docs/scai-spark-poster-content.md` — Removed Offline Demo Mode and `AI_MOCK_MODE` references.
- `test/widget_test.dart` — Migrated all widget tests to `createPlanoraTestOverrides(...)`, added explicit assertions verifying zero Offline Demo Mode UI entry points exist, and added an Ask AI failure + **Retry** widget test.

## Data Flow & Error Handling
```mermaid
flowchart LR
  UI["Flutter App (Android / iOS / Web)"] -->|"Firebase ID Token (HTTPS)"| BFF["Express TypeScript BFF"]
  BFF -->|"1. Check 12h/24h/3h Cache"| CACHE["TtlLruCache (Real Cache)"]
  CACHE -->|"Cache Miss"| GEMINI["Google Gemini (Primary)"]
  GEMINI -->|"429 / 5xx / Timeout"| GROQ["Groq (Fallback Provider)"]
  GROQ -->|"Also Unavailable"| ERR["HTTP 503 AppError (retryable: true)"]
  ERR -->|"Friendly English Error Banner + Retry"| UI
```

## Preserved Caching Mechanisms
- **Backend `TtlLruCache`:** AI itineraries (12h), Geoapify places & routing (24h), ExchangeRate/Frankfurter FX rates (24h), Open-Meteo weather (3h).
- **Client Cache:** Cloud Firestore offline persistence (`persistenceEnabled: true`) and `LiveFxRatesRepository` 12h in-memory FX cache.

## Verification & Testing Results
- **Production Residual Audit:** `0` references to `AI_MOCK_MODE`, `OfflineDemo*`, `demo_fixtures`, `mockFixtures`, or sample-demo UI buttons across `lib/`, `backend/src/`, `backend/.env`, `backend/.env.example`, `render.yaml`, `README.md`, and `docs/`.
- **Backend Build (`npm run build`):** `tsc` passed with **0 errors**.
- **Backend Automated Tests (`npm test`):** **9/9** test suites, **37/37** tests passed (including Gemini -> Groq automatic failover and HTTP `503 AI_PROVIDERS_UNAVAILABLE` when both fail).
- **Flutter Static Analysis (`flutter analyze`):** **0 issues found**.
- **Flutter Automated Tests (`flutter test`):** **36/36** unit & widget tests passed (including zero Offline Demo Mode UI verification and Ask AI API failure + Retry recovery).

## Known Limitations
- Because Offline Demo Mode is removed, running the app requires a live internet connection to Firebase and the Express BFF (plus valid API keys configured in `backend/.env` or Render environment variables).
- When deploying these updates to production, remember to push to GitHub (triggers Render BFF redeploy) and re-run `flutter build web --release --dart-define=API_BASE_URL=https://planora-bff.onrender.com` + `firebase deploy --only hosting`.
