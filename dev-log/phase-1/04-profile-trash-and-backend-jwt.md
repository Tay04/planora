# Phase 1.4 — Profile, Plan Trash Recovery & Backend Firebase JWT Middleware

## 1. Feature Overview
Completes the user account experience on the Flutter client (**Profile**, **Edit Profile**, **Travel Taste Summary**, **Travel Stories Metrics**, **Plan Trash Restore/Delete**, and **Sign Out**) while securing the Node.js Express BFF with **Firebase Admin SDK JWT verification middleware** (`Authorization: Bearer <Firebase_ID_Token>`).

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `lib/features/profile/data/profile_repository.dart` | Created | `ProfileRepository` interface, `FirestoreProfileRepository` (`users/{uid}`), and `OfflineDemoProfileRepository`. |
| `lib/features/profile/presentation/profile_screen.dart` | Created | Full responsive Profile & Settings UI (`/profile`) with `_EditProfileDialog` and live **Plan Trash** recovery modal. |
| `backend/package.json` | Modified | Installed `firebase-admin`. |
| `backend/src/config/firebaseAdmin.ts` | Created | Lazy Firebase Admin SDK initializer + `defaultFirebaseTokenVerifier`. |
| `backend/src/middleware/verifyFirebaseToken.ts` | Created | Injectable `createVerifyFirebaseToken` Express middleware enforcing Bearer JWT auth. |
| `backend/src/routes/auth.routes.ts` | Created | Protected `GET /api/v1/auth/me` identity endpoint. |
| `backend/src/app.ts` | Modified | Mounted `authRouter` with optional `tokenVerifier` dependency injection for testing. |
| `backend/src/tests/auth.test.ts` | Created | Vitest + Supertest suite covering missing token (`401`), invalid token (`401`), and valid JWT (`200`). |

## 3. Code Explanation
- **Plan Trash Live Stream (`profile_screen.dart`)**: `_openPlanTrashDialog` wraps its `AlertDialog` in a Riverpod `Consumer` watching `trashedTripsStreamProvider`. Tapping **Restore** or **Delete Permanently** updates the dialog immediately without reopening it.
- **Injectable Backend Token Verifier (`verifyFirebaseToken.ts`)**: `createVerifyFirebaseToken(verifier)` defaults to `firebase-admin`'s `getAuth(app).verifyIdToken(idToken)` in production, while accepting a lightweight mock verifier in `Supertest` suites so CI tests run fast with zero real credentials.
- **Graceful Unconfigured Admin SDK (`503`)**: If a developer hits a protected backend endpoint before adding `FIREBASE_PRIVATE_KEY` to `backend/.env`, the server returns a clean `503 AUTH_SERVICE_UNCONFIGURED` JSON error instead of crashing.

## 4. Implementation Logic
1. Profile edits write directly to `users/{uid}` (or Demo repository) and immediately update the header avatar initials, display name, handle, and home city.
2. Backend protected routes extract the Bearer token, verify signature & expiry via Firebase Admin SDK, attach `{ uid, email, name }` to `req.user`, and pass control to route handlers.

## 5. Data Flow
```mermaid
sequenceDiagram
    participant F as Flutter Client
    participant E as Express BFF (/api/v1/auth/me)
    participant A as Firebase Admin Auth

    F->>E: GET /api/v1/auth/me (Authorization: Bearer <ID_TOKEN>)
    E->>A: verifyIdToken(token)
    alt Valid Token
        A-->>E: Decoded { uid, email, name }
        E-->>F: 200 { ok: true, data: { uid, email, name } }
    else Missing or Invalid
        E-->>F: 401 { ok: false, error: { code: "AUTH_INVALID_TOKEN" } }
    end
```

## 6. Technical Decisions
- **Why validate Firebase JWTs on Express in Phase 1 before Phase 2 AI endpoints?** Establishing auth middleware now ensures every upcoming Phase 2/3 endpoint (`/ai/*`, `/places/*`, `/routes/*`, `/invites/*`) is protected by default from line one.

## 7. Dependencies
- Backend: `firebase-admin` (added to `backend/package.json`).

## 8. Error Handling & Security
- Private key newline escapes (`\\n` in `.env`) are normalized safely inside `firebaseAdmin.ts`.
- Rejects missing, empty, malformed, and expired tokens with structured `401` JSON envelopes (`AUTH_MISSING_TOKEN`, `AUTH_EMPTY_TOKEN`, `AUTH_INVALID_TOKEN`).

## 9. Testing
- **Backend Suite:** `npm run typecheck` (`0` errors) + `npm test` (`5/5` tests passed: `2/2` in `health.test.ts` + `3/3` in `auth.test.ts`).

## 10. Known Limitations
- The interactive 6-step `Travel Taste` onboarding wizard is scheduled for **Phase 4**; Phase 1 displays the user's Travel Taste summary tags cleanly.
