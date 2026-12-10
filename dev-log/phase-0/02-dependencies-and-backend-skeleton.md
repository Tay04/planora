# Phase 0.2 — Verified Dependencies & Express TypeScript BFF Skeleton

## 1. Feature Overview
This module installs the minimal, verified Phase 0 dependencies for both the **Flutter client** and the **Node.js + Express TypeScript Backend-for-Frontend (BFF)**, creates the secure `.env.example` template, and implements the public `/api/v1/health` liveness endpoint with standardized JSON error handling and automated Vitest + Supertest tests.

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `pubspec.yaml` / `pubspec.lock` | Modified | Added verified Phase 0 Flutter packages (`flutter_riverpod`, `go_router`, `google_fonts`, `lucide_icons_flutter`, `flutter_svg`). |
| `backend/package.json` | Created | Declares Node.js 22+ ESM TypeScript scripts (`dev`, `build`, `start`, `typecheck`, `test`) and dependencies. |
| `backend/tsconfig.json` | Created | Strict TypeScript compiler configuration (`NodeNext` module resolution, `strict: true`). |
| `backend/.env.example` | Created | Safe environment variable template documenting all Phase 0–4 keys without any real secrets. |
| `backend/src/config/env.ts` | Created | Validates runtime environment variables using `Zod` and parses comma-separated `CORS_ORIGIN` entries. |
| `backend/src/middleware/errorHandler.ts` | Created | Defines `AppError` and global Express error middleware returning a consistent `{ ok: false, error: { code, message, retryable } }` envelope. |
| `backend/src/routes/health.routes.ts` | Created | Implements `GET /api/v1/health`, returning service status, active AI mode (`mock` or `live`), and boolean provider flags (never raw keys). |
| `backend/src/app.ts` | Created | Express app factory registering `helmet`, `cors`, `express.json`, `/api` rate limiting (120 req/min), v1 routes, 404 handler, and error middleware. |
| `backend/src/index.ts` | Created | Boots the HTTP server on `env.PORT` (default `4000`). |
| `backend/src/tests/health.test.ts` | Created | Automated Vitest + Supertest suite verifying `/api/v1/health` and standardized 404 responses. |

## 3. Code Explanation
- **`createApp()` in `backend/src/app.ts`**: Separating app creation from `app.listen()` in `index.ts` lets `supertest` test Express routes directly in memory without opening network ports or causing port-conflict errors during CI.
- **Zod Environment Validation (`backend/src/config/env.ts`)**: Parses `process.env` at startup. `PORT` is coerced into an integer (`1..65535`), `AI_MOCK_MODE` converts string `"true"` into boolean `true`, and cloud API keys stay optional in Phase 0 so the server starts cleanly before Phase 1–2 keys are configured.
- **Standardized Error Envelope (`errorHandler.ts`)**: Every expected error (`AppError`) and unexpected crash (`500`) produces the exact same JSON shape (`ok`, `error.code`, `error.message`, `error.retryable`), making Flutter error UI predictable.

## 4. Implementation Logic
1. Installed Flutter Phase 0 dependencies via `flutter pub add` so Dart `3.12.0` resolved official compatible versions automatically.
2. Created the isolated `backend/` TypeScript project and ran `npm install`.
3. Configured baseline security (`helmet`, CORS allowlist, 2 MB JSON payload limit, 120 req/min rate limit).
4. Verified TypeScript compilation (`npm run typecheck`) and automated API tests (`npm test`).

## 5. Data Flow
```mermaid
sequenceDiagram
    participant Client as Flutter / Test Client
    participant MW as Helmet + CORS + Rate Limiter
    participant Route as GET /api/v1/health
    participant Err as Global errorHandler

    Client->>MW: HTTP Request
    MW->>Route: Valid request
    Route-->>Client: 200 OK { ok: true, data: { status: "healthy", providers: {...} } }
    MW->>Err: Unknown path -> AppError(404, "NOT_FOUND")
    Err-->>Client: 404 { ok: false, error: { code: "NOT_FOUND", ... } }
```

## 6. Technical Decisions
- **Why defer Firebase & Map Flutter plugins until Phases 1–2?** Adding `firebase_core` or native Android/iOS plugins before `google-services.json` and `GoogleService-Info.plist` exist causes unnecessary native build failures. Keeping Phase 0 lean lets us ship and test the Design System and Adaptive Shell immediately.
- **Why Express 5 + Zod?** Express 5 handles async route errors natively, and Zod validates both environment config and future AI JSON responses with a single lightweight library.

## 7. Dependencies
- **Flutter (Dart `^3.12.0`)**:
  - `flutter_riverpod ^3.5.0` — Reactive state management (`NotifierProvider`).
  - `go_router ^18.2.0` — Declarative cross-platform routing & deep links.
  - `google_fonts ^8.2.1` — Loads `Space Grotesk`, `Inter`, and `JetBrains Mono`.
  - `lucide_icons_flutter ^4.0.5` — Uniform vector icon set (replaces emojis).
  - `flutter_svg ^2.5.1` — Custom brand & map SVG rendering.
- **Backend (Node `v24.20.0`)**:
  - `express ^5.1.0`, `cors ^2.8.5`, `helmet ^8.1.0`, `express-rate-limit ^7.5.0`, `zod ^3.24.2`, `dotenv ^16.4.7`
  - Dev: `typescript ^5.8.2`, `tsx ^4.19.3`, `vitest ^3.0.9`, `supertest ^7.0.0`

## 8. Error Handling & Security
- Never exposes API keys in `/api/v1/health` (returns boolean `geminiConfigured`, `geoapifyConfigured`, etc.).
- Rejects disallowed origins in `production` mode with `403 CORS_BLOCKED`.
- Caps JSON request body size at `2mb` and rate-limits `/api` to protect free-tier quotas.

## 9. Testing
- **Method:** Ran `npm run typecheck` (`tsc --noEmit`) and `npm test` (`vitest run`) inside `backend/`.
- **Expected Result:** Zero TypeScript errors; both health & 404 tests pass.
- **Actual Result:** **Passed** — `tsc --noEmit` exited with code `0`; `vitest run` passed `2/2` tests in `58ms`.

## 10. Known Limitations
- Running `flutter pub add` on Windows displayed a notice that Windows desktop plugin builds require enabling Windows Developer Mode symlinks (`start ms-settings:developers`). This only affects Windows desktop builds; our confirmed targets (**Android, iOS, and Flutter Web**) are unaffected.
- `npm audit` reported 4 transitive dev-dependency warnings (not shipped to production runtime); can be reviewed during Phase 1 dependency maintenance.
