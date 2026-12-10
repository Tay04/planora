# Phase 3 — Cross-Platform Invite Deep Links (Android, iOS & Flutter Web)

## 1. Feature Overview

Implemented unified, single-URL collaborative invite deep links (`https://planora-456d0.web.app/invite/<token>`) across **Android**, **iOS**, and **Flutter Web** using **Firebase Hosting** (`planora-456d0`), Flutter's built-in deep-linking engine (`FlutterDeepLinkingEnabled`), `GoRouter`, and `PathUrlStrategy`:

- **Flutter Web**: Clean path URLs (`/invite/<token>`) without `#` fragments open directly in the browser via Firebase Hosting SPA rewrites.
- **Android**: Verified Android App Links (`autoVerify="true"`) + `planora://invite/<token>` custom scheme open the installed Android app directly to `InviteAcceptScreen`.
- **iOS**: Universal Links (`Runner.entitlements` Associated Domains + `apple-app-site-association`) + `planora://invite/<token>` custom scheme open the installed iOS app directly.
- **Signed-Out Auth Preservation**: Opening an invite link while logged out preserves the token across `/auth`, displays a clear English invite banner on `AuthScreen`, and automatically resumes `/invite/<token>` to join the trip immediately after sign-in or registration.

---

## 2. Files Created / Modified

| File | Purpose |
|---|---|
| `pubspec.yaml` | Added built-in `flutter_web_plugins` SDK dependency for `usePathUrlStrategy()` (zero third-party deep-link SDK overhead and zero Windows symlink issues). |
| `lib/main.dart` | Enabled `usePathUrlStrategy()` before `runApp()` so Flutter Web serves clean `/invite/:token` URLs matching Android App Links and iOS Universal Links. |
| `lib/core/utils/deep_link_utils.dart` | Created `DeepLinkUtils` with `extractInviteToken()` (supporting clean path URLs, legacy `/#/invite/:token` hash URLs, and `planora://invite/:token` custom schemes) and `buildShareableInviteUrl()`. |
| `lib/app/app_providers.dart` | Added `pendingInviteTokenProvider` (`NotifierProvider<PendingInviteTokenNotifier, String?>`) to preserve invite tokens while a user completes sign-in/registration. |
| `lib/app/router.dart` | Updated `GoRouter.redirect` to capture incoming invite tokens when unauthenticated, normalize custom-scheme/hash invite URIs into `/invite/:token`, and auto-resume `/invite/$pendingToken` right after authentication. |
| `lib/features/auth/presentation/auth_screen.dart` | Added a clear English pending-invite banner (`auth-pending-invite-banner`) whenever a user arrives at `/auth` via an invite deep link. |
| `lib/features/itinerary/presentation/invite_accept_screen.dart` | Cleared `pendingInviteTokenProvider` once `InviteAcceptScreen` starts accepting the invite. |
| `lib/features/itinerary/presentation/widgets/invite_companions_dialog.dart` | Replaced legacy `/#/invite/...` URL builder with `DeepLinkUtils.buildShareableInviteUrl(inv.invitePath)`. |
| `android/app/src/main/AndroidManifest.xml` | Enabled `flutter_deeplinking_enabled = true`, added `android:autoVerify="true"` App Links intent filters for `planora-456d0.web.app` and `planora-456d0.firebaseapp.com` (`/invite/`), and added `planora://invite` custom scheme fallback. |
| `ios/Runner/Info.plist` | Enabled `FlutterDeepLinkingEnabled = true` and registered the `planora` custom URL scheme in `CFBundleURLTypes`. |
| `ios/Runner/Runner.entitlements` | Added `com.apple.developer.associated-domains` for `applinks:planora-456d0.web.app` and `applinks:planora-456d0.firebaseapp.com`. |
| `web/.well-known/assetlinks.json` | Added Android Digital Asset Links manifest for `com.example.cp2planora` with the local debug keystore SHA-256 certificate fingerprint. |
| `web/.well-known/apple-app-site-association` | Added Apple AASA manifest matching `/invite/*` (ready for Apple Team ID insertion during macOS/Xcode signing). |
| `firebase.json` | Updated `hosting.ignore` with `"!.well-known/**"` so `.well-known` files are never excluded on deploy, and added explicit `Content-Type: application/json` headers for both `assetlinks.json` and `apple-app-site-association`. |
| `test/deep_link_utils_test.dart` | Added unit tests covering clean path, legacy hash, custom scheme, and relative invite URL parsing & clean shareable URL generation. |
| `test/widget_test.dart` | Added widget test verifying signed-out invite deep link -> AuthScreen invite banner -> sign-in -> automatic trip join on `InviteAcceptScreen`. |

---

## 3. Data Flow

```mermaid
flowchart TD
  A["Friend taps https://planora-456d0.web.app/invite/<token>"] --> B{"App installed?"}
  B -- Android / iOS App --> C["OS verifies /.well-known/assetlinks.json or AASA & opens Planora"]
  B -- Browser / Not installed --> D["Firebase Hosting serves Flutter Web SPA (/index.html)"]
  C --> E["GoRouter receives /invite/<token> via FlutterDeepLinkingEnabled"]
  D --> E
  E --> F{"User signed in?"}
  F -- No --> G["Save token in pendingInviteTokenProvider -> redirect to /auth + show invite banner"]
  G --> H["User signs in / registers"]
  H --> I["GoRouter redirects to /invite/<token> & clears pending token"]
  F -- Yes --> I
  I --> J["InviteAcceptScreen calls POST /api/v1/invites/:token/accept"]
  J --> K["Atomic Firestore transaction adds user to trip & opens TripDetailScreen"]
```

---

## 4. Technical Decisions & Dependencies

- **Why Flutter native deep linking (`FlutterDeepLinkingEnabled` + `GoRouter` + Firebase Hosting) over a third-party deep-link SDK?**
  - Uses one single domain (`planora-456d0.web.app`) across Android, iOS, and Flutter Web with zero extra third-party accounts or fees (`$0` Spark plan).
  - Avoids Windows C++ plugin symlink issues caused by third-party desktop plugins on machines without Windows Developer Mode.
  - Non-installed users seamlessly land on the full Flutter Web app to join the trip immediately.

---

## 5. Testing Results

| Check / Test | Command | Actual Result |
|---|---|---|
| Static Analysis | `flutter analyze` | `No issues found!` |
| Automated Test Suite | `flutter test` | **32/32 tests passed** (`test/deep_link_utils_test.dart`: 2/2 passed; `test/widget_test.dart`: `Invite deep link preserves token across AuthScreen and auto-joins trip after sign-in` + all 31 prior tests passed) |
| Production Web Build | `flutter build web --release` | `√ Built build\web` |
| `.well-known` Output Verification | `Get-ChildItem build\web\.well-known` | Confirmed `assetlinks.json` (330 B) and `apple-app-site-association` (161 B) packaged in `build/web/.well-known/` |
| Live Firebase Hosting Deploy | `npx firebase-tools deploy --only hosting --project planora-456d0` | `Deploy complete!` — 50 files released to `https://planora-456d0.web.app` |
| Live `.well-known` HTTP Verification | `Invoke-WebRequest` on both `.well-known` URLs | Both returned `HTTP 200` with `Content-Type: application/json` and exact `assetlinks.json` / `apple-app-site-association` payloads |

---

## 6. Deployment & Verification Commands

1. **Deploy Hosting (with `.well-known` verification files)**:
   ```powershell
   cd C:\Users\xinxi\planora
   npx firebase-tools deploy --only hosting --project planora-456d0
   ```
2. **Verify `.well-known` files are live with `application/json`**:
   ```powershell
   curl.exe -i https://planora-456d0.web.app/.well-known/assetlinks.json
   curl.exe -i https://planora-456d0.web.app/.well-known/apple-app-site-association
   ```
3. **Verify Android App Links after fresh install on Android Emulator / Phone**:
   ```powershell
   adb shell pm get-app-links com.example.cp2planora
   adb shell am start -a android.intent.action.VIEW -c android.intent.category.BROWSABLE -d "https://planora-456d0.web.app/invite/test-token-123"
   ```

---

## 7. Known Limitations

- **iOS Universal Links**: Replace `TEAM_ID` in `web/.well-known/apple-app-site-association` with your Apple Developer Team ID and attach `Runner.entitlements` in Xcode when building on macOS.
- **Release Android APK**: If you later sign a release APK with a different keystore than your debug keystore, add its SHA-256 fingerprint to the `sha256_cert_fingerprints` array in `web/.well-known/assetlinks.json` and redeploy Hosting.
