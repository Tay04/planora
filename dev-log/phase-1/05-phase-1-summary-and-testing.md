# Phase 1.5 — Phase 1 Summary, Live Firebase (`planora-456d0`) Verification & Run Guide

## 1. Feature Overview
Completes **Phase 1 — Auth, Profile & Trip CRUD (Core MVP)** wired to live Firebase project **`planora-456d0`** (**Firebase Authentication: Email/Password + Google Sign-In** and **Cloud Firestore `(default)` Standard Edition**) across Android, iOS-ready Flutter config, Flutter Web, and the Express TypeScript BFF — strictly preserving the confirmed **Unified `A+B+D` Design System**, English-only copy (with `"Expense"` standardized everywhere), and unified Lucide SVG icons.

## 2. Completed Tasks
- **Live Firebase Project Wiring (`planora-456d0`):**
  - Bound `.firebaserc` and `firebase.json` to `planora-456d0`.
  - Deployed **Firebase Authentication** (`Email/Password` + `Google Sign-In`) via Firebase CLI.
  - Deployed hardened prototype **Cloud Firestore Security Rules** (`firebase/firestore.rules`) and **composite indexes** (`firebase/firestore.indexes.json`) to `(default)` (`STANDARD`, `FIRESTORE_NATIVE`).
  - Downloaded native `android/app/google-services.json` and `ios/Runner/GoogleService-Info.plist` via `firebase apps:sdkconfig`, generated `lib/firebase_options.dart` (`Android`, `iOS`, `Web`), applied `com.google.gms.google-services` (`4.4.2`) in Android Gradle, and added iOS `GIDClientID` / `REVERSED_CLIENT_ID` URL scheme to `ios/Runner/Info.plist`.
- **Authentication & Route Guards:** Implemented `AuthRepository` (`FirebaseAuthRepository` using `google_sign_in` 7.2+ mobile flow and `signInWithPopup` on Web + `OfflineDemoAuthRepository`), Auth screen (`/auth`), and reactive `GoRouter` auth redirects.
- **Plan Hub & Trip CRUD:** Built `PlanScreen` (`/plan`) with Active Trip Telemetry Hero, Budget Preview Strip, Saved Folder Spotlight, status filters, and interactive **Create New Plan** dialog backed by Cloud Firestore `trips/{tripId}`.
- **Plan Overall & Plan Daily + Drag Reorder:** Built `TripDetailScreen` (`/plan/:tripId`) uniting Overview (12-segment progress strip, expandable route chain, AI attribution, Travel Expense summary) and Daily views (left `JetBrains Mono` timestamp rail, status tags, transit chips, Add/Edit/Delete Stop, Flutter 3.41+ `onReorderItem` fractional drag-to-reorder, and Desktop Web 50/50 split Route Map workspace).
- **Profile, Plan Trash & Backend JWT Auth:** Built `ProfileScreen` (`/profile`) with Edit Profile dialog, Travel Taste summary, Travel Stories metrics, and live **Plan Trash** Restore/Delete modal; configured Express `verifyFirebaseToken` middleware and `GET /api/v1/auth/me` with automated Vitest + Supertest coverage.

## 3. Created & Modified Files
- **Firebase & Platform Config:** `.firebaserc`, `firebase.json`, `firebase/firestore.rules`, `lib/firebase_options.dart`, `android/app/google-services.json`, `android/settings.gradle.kts`, `android/app/build.gradle.kts`, `ios/Runner/GoogleService-Info.plist`, `ios/Runner/Info.plist`, `backend/.env.example`
- **Core & App:** `lib/core/firebase/firebase_bootstrap.dart`, `lib/core/utils/order_rank_utils.dart`, `lib/app/app_providers.dart`, `lib/app/router.dart`, `lib/main.dart`, `lib/core/responsive/planora_adaptive_scaffold.dart`
- **Auth:** `lib/features/auth/data/auth_repository.dart`, `lib/features/auth/presentation/auth_screen.dart`
- **Plan Hub & Itinerary:** `lib/features/plan_hub/domain/trip_models.dart`, `lib/features/plan_hub/data/demo_fixtures.dart`, `lib/features/plan_hub/data/trip_repository.dart`, `lib/features/plan_hub/presentation/plan_screen.dart`, `lib/features/itinerary/presentation/trip_detail_screen.dart`
- **Profile:** `lib/features/profile/domain/user_profile.dart`, `lib/features/profile/data/profile_repository.dart`, `lib/features/profile/presentation/profile_screen.dart`
- **Backend:** `backend/src/config/firebaseAdmin.ts`, `backend/src/middleware/verifyFirebaseToken.ts`, `backend/src/routes/auth.routes.ts`, `backend/src/app.ts`, `backend/src/tests/auth.test.ts`
- **Tests & Docs:** `test/order_rank_utils_test.dart`, `test/widget_test.dart`, `dev-log/README.md`, `dev-log/phase-1/01..05*.md`

## 4. Installed Dependencies
- **Flutter (`pubspec.yaml`):** `firebase_core ^5.2.0`, `firebase_auth ^7.1.0`, `cloud_firestore ^7.2.0`, `google_sign_in ^7.2.0`, `intl ^0.20.2`
- **Android Gradle:** `com.google.gms.google-services` `4.4.2`
- **Backend (`backend/package.json`):** `firebase-admin`

## 5. Issues & Bug Fixes Caught During Phase 1 & Firebase Setup
1. **Deprecated `ReorderableListView.onReorder` warning on Flutter 3.44:** Replaced with Flutter 3.41+ `onReorderItem` and aligned `OrderRankUtils.computeReorderedRank()` to accept the already-adjusted `targetIndex`.
2. **Dialog `TextEditingController` disposed during exit fade:** Extracted `_CreateTripDialog`, `_StopEditorDialog`, and `_EditProfileDialog` into dedicated `ConsumerStatefulWidget` dialogs so controllers dispose strictly in `State.dispose()`.
3. **`google_sign_in` 7.2.0 Web hang/logout crash prevention:** Guarded `GoogleSignIn.instance.initialize()` and `signOut()` with `if (!kIsWeb)` and delegated Flutter Web Google Sign-In directly to `FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider())`.
4. **Android SHA-1 OAuth matching in `planora-456d0`:** Matched `android/app/build.gradle.kts` `applicationId` to `com.example.cp2planora` (reusing the existing Android app in `planora-456d0` that already carries the local debug keystore SHA-1 and Android OAuth client) while keeping Kotlin `namespace = "com.example.planora"`.
5. **Template secret hygiene:** Removed an accidentally pasted public Web API key from `FIREBASE_PRIVATE_KEY` in `backend/.env.example` (that variable is strictly for a Firebase Admin SDK Service Account private key in local untracked `backend/.env`).

## 6. Verified Testing Results
| Check | Command / Verification | Result |
| :--- | :--- | :--- |
| **Firebase Auth & Firestore Deploy** | `npx -y firebase-tools@latest deploy --only auth,firestore:rules,firestore:indexes --project planora-456d0` | **PASS** — Email/Password + Google Sign-In enabled; Firestore rules & indexes deployed to `(default)` (`STANDARD`) |
| **Flutter Static Analysis** | `flutter analyze` | **PASS** — `No issues found!` |
| **Flutter Unit & Widget Tests** | `flutter test` (`order_rank_utils_test.dart` + `widget_test.dart`) | **PASS** — `6/6` passed (`4` fractional ordering unit tests + `2` full Mobile & Desktop Web flows) |
| **Backend TS & Auth API Tests** | `cd backend && npm run typecheck && npm test` | **PASS** — `0` TS errors, `5/5` Vitest + Supertest tests passed (`health.test.ts` + `auth.test.ts`) |
| **Flutter Web Release Build** | `flutter build web --release` | **PASS** — `√ Built build\web` (Wasm dry run succeeded) |
| **Flutter Web Live Browser Check** | Chrome preview at `http://127.0.0.1:8787/#/auth` (`1440×900`) | **PASS** — `0` console errors; live `planora-456d0` initialized cleanly (unconfigured warning banner gone) |
| **Android APK Compilation** | `flutter build apk --debug` (with `google-services` plugin + `google-services.json`) | **PASS** — `√ Built build\app\outputs\flutter-apk\app-debug.apk` |

## 7. How to Run & Test Live Firebase Now
- **Flutter Web (use `localhost` so Google Sign-In popup matches Firebase Authorized Domains):**
  - Open **http://localhost:8787** in Chrome (served from `build/web`), or run hot-reload dev mode:
    ```powershell
    cd C:\Users\xinxi\planora
    flutter run -d chrome
    ```
  - Test **Create Account** (Email/Password), **Sign In**, **Continue with Google**, or **Continue in Offline Demo Mode** — signed-in accounts automatically create `users/{uid}` and sync trips & stops live in `planora-456d0`'s Cloud Firestore.
- **Android Emulator:**
  ```powershell
  cd C:\Users\xinxi\planora
  flutter emulators --launch Pixel_10
  flutter run -d android
  ```
- **Express BFF Live Token Verification (Optional for Phase 2+):**
  - Copy `backend/.env.example` → `backend/.env` and add a Firebase Admin SDK Service Account (`FIREBASE_CLIENT_EMAIL` + `FIREBASE_PRIVATE_KEY`) from Firebase Console → Project Settings → Service Accounts.

## 8. Known Limitations & Next Steps (Phase 2 — After `"OK"`)
- **Known Limitations:** Prototype Firestore Security Rules should be reviewed and re-audited before any public launch; production Android Play Store builds will need the release keystore SHA-1 added in Firebase Console; map tiles, place search, weather alerts, and AI itinerary generation are intentionally slated for **Phase 2**.
- **Next Phase (Phase 2 — Geoapify Maps, Weather & Core Ask AI):**
  - Integrate `flutter_map` + Geoapify tiles, debounced place autocomplete, POI search, and walking/driving route polylines (plus native map deep-link via `url_launcher`).
  - Integrate Open-Meteo hourly rain alerts into Plan Daily's Weather Alert card.
  - Implement Express `/api/v1/ai/chat` and `/api/v1/ai/generate-plan` using **Google Gemini 2.5 Flash (`@google/genai`)** + **Zod validation** + **Geoapify grounding** + **Groq fallback** + `AI_MOCK_MODE`.
