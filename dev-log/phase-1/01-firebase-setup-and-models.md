# Phase 1.1 — Firebase Provisioning, Bootstrap, Domain Models & Fractional Ordering

## 1. Feature Overview
Provisions and connects Planora's live Firebase project (**`planora-456d0`**, display name **Planora**) with **Firebase Authentication (Email/Password + Google Sign-In)** and **Cloud Firestore (`(default)` Standard Edition)**, wires all three Flutter platforms (**Android**, **iOS**, and **Web**), configures cross-platform `FirebaseBootstrap` + `DefaultFirebaseOptions`, defines immutable Dart domain models matching our Cloud Firestore schema (`users`, `trips`, `stops`, `saved_folders`), and implements **fractional `orderRank` math** so drag-to-reorder updates only one document in O(1) time.

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `.firebaserc` | Created | Binds the workspace CLI default project to `planora-456d0`. |
| `firebase.json` | Modified | Declarative Auth (`emailPassword` + `googleSignIn`), Cloud Firestore (`(default)`, rules & indexes), Hosting, and Emulator config. |
| `firebase/firestore.rules` | Modified | Prototype Firestore Security Rules with strict ownership/membership checks, schema validators on both `create` & `update`, immutable field locks, and default deny. |
| `android/app/google-services.json` | Created (CLI) | Native Android Firebase SDK & OAuth config downloaded via `firebase apps:sdkconfig ANDROID` for `planora-456d0` (includes `com.example.cp2planora` with registered debug SHA-1 Android OAuth client). |
| `ios/Runner/GoogleService-Info.plist` | Created (CLI) | Native iOS Firebase SDK & OAuth config downloaded via `firebase apps:sdkconfig IOS` for `planora-456d0` (`com.example.planora`). |
| `ios/Runner/Info.plist` | Modified | Added `GIDClientID` and `CFBundleURLTypes` (`REVERSED_CLIENT_ID`) for iOS Google Sign-In callbacks. |
| `android/settings.gradle.kts` & `android/app/build.gradle.kts` | Modified | Applied `com.google.gms.google-services` Gradle plugin (`4.4.2`) and matched `applicationId` to `com.example.cp2planora` for native Android Google Sign-In SHA-1 OAuth matching. |
| `lib/firebase_options.dart` | Created | Cross-platform `DefaultFirebaseOptions.currentPlatform` (Android, iOS, Web) + mobile `googleServerClientId` for `planora-456d0`. |
| `lib/core/firebase/firebase_bootstrap.dart` | Modified | Initializes `Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform)` with optional `--dart-define` override and Emulator Suite routing. |
| `lib/core/utils/order_rank_utils.dart` | Created | Pure fractional ordering helpers (`computeAppendRank`, `computeReorderedRank`) aligned with Flutter 3.41+ `ReorderableListView.onReorderItem`. |
| `lib/features/profile/domain/user_profile.dart` | Created | `UserProfile`, `TravelTaste`, and `TravelStats` models mapped 1-to-1 to Firestore `users/{uid}`. |
| `lib/features/plan_hub/domain/trip_models.dart` | Created | `Trip`, `TripStatus`, `TripDestination`, `TripMember`, `TripLedgerConfig`, `TripStop`, `TransitInfo`, and `SavedFolder` models with `fromMap`/`toMap` and minor-unit monetary fields. |
| `lib/features/plan_hub/data/demo_fixtures.dart` | Created | Realistic English Offline Demo Mode dataset (Singapore, Klang, Kyoto trips, 9 detailed stops, Saved Folders, Maya Lin profile). |
| `backend/.env.example` | Modified | Updated default `FIREBASE_PROJECT_ID` placeholder to `planora-456d0` (with empty secret fields). |
| `test/order_rank_utils_test.dart` | Created | Unit tests verifying append, upward midpoint, top-of-list, and downward adjusted-index ordering. |

## 3. Code Explanation
- **`DefaultFirebaseOptions` (`lib/firebase_options.dart`)**: Generated from the official Firebase CLI `apps:sdkconfig` outputs for Android, iOS, and Web. Automatically selects the right `FirebaseOptions` at runtime based on `kIsWeb` and `defaultTargetPlatform`, and exposes `googleServerClientId` (the Web OAuth client ID) so Android Credential Manager returns a Firebase-verifiable `idToken`.
- **`FirebaseBootstrap.initialize()`**: Runs at app startup in `main.dart`. Supports optional `--dart-define=FIREBASE_API_KEY=...` overrides for CI, defaults to `DefaultFirebaseOptions.currentPlatform`, enables Firestore offline persistence (`persistenceEnabled: true`, unlimited cache size), and routes `--dart-define=USE_FIREBASE_EMULATOR=true` to `10.0.2.2` (Android Emulator) or `127.0.0.1` (Web).
- **Firestore Security Rules (`firebase/firestore.rules`)**: Validates every document write against explicit allow-listed field schemas (`isValidUser`, `isValidSavedFolder`, `isValidTrip`, `isValidStop`, `isValidExpense`) on both `create` and `update`, prevents non-owner editors from tampering with `memberIds`/`members`, separates private vs. group expenses, and explicitly denies all unmatched paths.
- **`OrderRankUtils.computeReorderedRank()`**: Takes the sorted ranks, removes the dragged index, and returns `(prev + next) / 2.0` (or `first - 1000` / `last + 1000` at the boundaries) using Flutter 3.41+ `onReorderItem`'s already-adjusted `targetIndex`.

## 4. Implementation Logic
1. Bound `.firebaserc` and `firebase.json` to `planora-456d0` and deployed Firebase Auth (`emailPassword` + `googleSignIn`), Cloud Firestore Security Rules (`firebase/firestore.rules`), and composite indexes (`firebase/firestore.indexes.json`) via Firebase CLI (`npx -y firebase-tools@latest`).
2. Downloaded `android/app/google-services.json` and `ios/Runner/GoogleService-Info.plist` **after** Auth deployment so OAuth clients (`client_type: 1`, `client_type: 2`, `client_type: 3`) are embedded automatically.
3. Matched `android/app/build.gradle.kts` `applicationId` to `com.example.cp2planora` (reusing the Android app in `planora-456d0` that already carries the local debug SHA-1 OAuth client), registered `com.example.planora` for iOS, and wired the exact Web app config (`planora-456d0`) into `lib/firebase_options.dart`.

## 5. Data Flow
`main()` → `FirebaseBootstrap.initialize()` → `DefaultFirebaseOptions.currentPlatform` → Live Firebase Auth & Cloud Firestore (`planora-456d0`) → `FirestoreProfileRepository` / `FirestoreTripRepository` → Riverpod `StreamProvider` → Flutter UI (`PlanScreen`, `TripDetailScreen`, `ProfileScreen`).

## 6. Technical Decisions
- **Why link `android/app/build.gradle.kts` `applicationId` to `com.example.cp2planora`?** That Android app inside `planora-456d0` already holds the local debug keystore SHA-1 and Android OAuth 2.0 `client_type: 1` credential, allowing Android Emulator Google Sign-In to work immediately without modifying any Kotlin namespace (`com.example.planora`).
- **Why Standard Edition Cloud Firestore?** Full compatibility with the free Spark plan, real-time client snapshots, and client-enforced Firestore Security Rules.
- **Why keep Offline Demo fixtures strictly inside `OfflineDemo*Repository`?** So live Firebase mode reads/writes exclusively to Cloud Firestore while Offline Demo Mode stays available as a 1-tap failsafe during defense demos.

## 7. Dependencies
- `firebase_core ^5.2.0`, `firebase_auth ^7.1.0`, `cloud_firestore ^7.2.0`, `google_sign_in ^7.2.0`, `intl ^0.20.2`.
- Android Gradle plugin: `com.google.gms.google-services` `4.4.2`.

## 8. Error Handling & Security
- No secret keys, service account private keys, or credentials are stored in Markdown docs or `.env.example`.
- Client-side Firebase web/mobile config identifiers are restricted by Cloud Firestore Security Rules (`request.auth != null`, owner/member verification, schema validation, and immutable fields).
- Prototype Security Rules should be reviewed and audited again before any public production launch.

## 9. Testing
- **Firestore Rules & Auth Deploy:** `firebase deploy --only auth,firestore:rules,firestore:indexes --project planora-456d0` compiled and deployed cleanly (`STANDARD` / `FIRESTORE_NATIVE`).
- **Unit Suite:** `test/order_rank_utils_test.dart` — **4/4 unit tests passed**.

## 10. Known Limitations
- Production Android release builds will require adding the release keystore SHA-1/SHA-256 fingerprint in Firebase Console before Google Play signing.
- Very long sequences of repeated midpoint drags (over ~50 consecutive drags into the exact same slot) can approach floating-point precision limits; a periodic re-indexing utility can be added later if needed.
