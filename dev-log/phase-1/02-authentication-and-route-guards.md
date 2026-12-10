# Phase 1.2 — Authentication, Auth Screen & GoRouter Guards

## 1. Feature Overview
Implements cross-platform Firebase Authentication on project **`planora-456d0`** supporting **Email/Password Sign-In & Registration**, **Password Reset**, **Google Sign-In (Android, iOS & Flutter Web)**, and a clearly separated **Offline Demo Mode** entry point, paired with reactive `GoRouter` route guards that protect `/plan`, `/expense`, `/ask-ai`, and `/profile`.

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `lib/features/auth/data/auth_repository.dart` | Modified | Defines `AppUser`, `AuthFailure`, `AuthRepository`, `FirebaseAuthRepository` (using `google_sign_in` 7.2+ mobile flow and `signInWithPopup` on Web), `UnconfiguredAuthRepository`, and `OfflineDemoAuthRepository`. |
| `lib/features/auth/presentation/auth_screen.dart` | Modified | Responsive Auth UI (`/auth`) with Sign In / Create Account toggle, inline validation errors, Google button, `mounted`-guarded async handlers, and Offline Demo Mode CTA. |
| `lib/app/app_providers.dart` | Modified | Added `authRepositoryProvider`, `authStateProvider`, `profileRepositoryProvider`, `tripRepositoryProvider`, and live/demo repository switching. |
| `lib/app/router.dart` | Modified | Added `/auth` route, `_RouterAuthRefresh` bridge to Riverpod, and automatic unauthenticated/authenticated redirects. |

## 3. Code Explanation
- **Repository Swapping (`app_providers.dart`)**: `authRepositoryProvider` watches `offlineDemoModeProvider`. When Demo Mode is ON, it provides `OfflineDemoAuthRepository` (signing in demo user `Maya Lin`); when OFF and `FirebaseBootstrap.isReady` is `true`, it provides live `FirebaseAuthRepository`.
- **Cross-Platform Google Sign-In (`google_sign_in` 7.2.0 rules)**:
  - **Flutter Web (`kIsWeb == true`)**: Uses `FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider())` directly and **never** calls `GoogleSignIn.instance.initialize()` or `GoogleSignIn.instance.signOut()`, preventing DWDS blank-screen hangs and Web logout crashes.
  - **Android & iOS (`!kIsWeb`)**: Lazily calls `GoogleSignIn.instance.initialize(serverClientId: DefaultFirebaseOptions.googleServerClientId)` once, authenticates via `GoogleSignIn.instance.authenticate()`, builds `GoogleAuthProvider.credential(idToken: idToken)`, signs into Firebase with `signInWithCredential()`, and calls `GoogleSignIn.instance.signOut()` during sign-out.
- **Scoped `rootNavigatorKey` (`router.dart`)**: Created inside `planoraRouterProvider` so every `ProviderScope` in widget tests or app restarts owns an isolated `NavigatorState` key.

## 4. Implementation Logic
1. User opens app → `GoRouter.redirect` checks `offlineDemoModeProvider || authStateProvider.value != null`.
2. If unauthenticated, user is redirected cleanly to `/auth`.
3. Signing in via Email/Password or Google authenticates against `planora-456d0` and calls `profileRepository.ensureProfile(user)` to create/verify the user's `users/{uid}` Firestore profile document.
4. Clicking **Continue in Offline Demo Mode** sets `offlineDemoModeProvider = true`, triggering `_RouterAuthRefresh` → automatic navigation to `/plan` with the top ochre demo banner visible.

## 5. Data Flow
```mermaid
sequenceDiagram
    participant U as User
    participant A as AuthScreen
    participant R as FirebaseAuthRepository
    participant F as Firebase Auth (planora-456d0)
    participant P as FirestoreProfileRepository
    participant G as GoRouter Guard

    U->>A: Submit Email/Password or Tap Google Sign-In
    A->>R: signInWithEmail() / signInWithGoogle()
    R->>F: signInWithEmailAndPassword / signInWithPopup / signInWithCredential
    F-->>R: Firebase UserCredential
    R-->>A: AppUser (uid, email, displayName)
    A->>P: ensureProfile(user) -> users/{uid}
    R-->>G: authStateChanges() emits AppUser
    G-->>U: Redirect /auth -> /plan
```

## 6. Technical Decisions
- **Why separate Web popup vs. Mobile `google_sign_in` 7.2+?** `google_sign_in` 7.x removed `signIn()`, separates `idToken` from `accessToken`, and requires explicit Web client ID configuration if initialized on Web; delegating Web directly to `FirebaseAuth.signInWithPopup` keeps Web zero-hang while Android/iOS use native Google Credential Manager.
- **Why friendly error mapping in `FirebaseAuthRepository._friendlyError()`?** Translating Firebase error codes (e.g., `invalid-credential`, `email-already-in-use`, `popup-closed-by-user`) into plain English improves UX and prevents leaking account existence.

## 7. Dependencies
- `firebase_auth ^7.1.0`, `google_sign_in ^7.2.0`, `flutter_riverpod ^3.5.0`, `go_router ^18.2.0`.

## 8. Error Handling & Security
- Client-side validation catches empty names, malformed emails, and short passwords (`< 6` chars) before making any network call.
- `GoogleSignInException` cancellations are caught cleanly and displayed without crashing.
- `mounted` checks protect all `setState()` calls after async Auth/Firestore awaits in case `GoRouter` redirects immediately upon auth state change.

## 9. Testing
- Auth providers (`email/password` + `Google sign-in`) deployed and verified on `planora-456d0`.
- Automated widget tests verify unauthenticated redirect to `/auth`, tapping `Continue in Offline Demo Mode` redirecting to `/plan`, and Desktop/Mobile auth flows.

## 10. Known Limitations
- For local Flutter Web Google Sign-In testing, access the app via `http://localhost:<port>` (or add any custom hosting domain to Firebase Console → Authentication → Settings → Authorized domains without protocol/port). Note that `127.0.0.1` is a separate origin from `localhost`, so use `localhost` when testing Google Sign-In popup locally.
- Apple Sign-In UI button is intentionally deferred until an Apple Developer account / macOS Xcode environment is connected.
