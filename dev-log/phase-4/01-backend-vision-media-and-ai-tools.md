# Phase 4.1 — Express BFF Vision Tools, Cloudinary Signed Uploads, Parse Link & Itinerary Judge

## 1. Feature Overview

Implements the server-side Phase 4 Advanced AI & Media APIs in `backend/` while keeping every API secret (`GEMINI_API_KEY`, `GROQ_API_KEY`, `GEOAPIFY_API_KEY`, `CLOUDINARY_API_SECRET`) strictly off the client:

- `POST /api/v1/media/sign-upload` — Issues short-lived Cloudinary SHA-1 signed upload parameters scoped to `planora/{folder}/{uid}`.
- `POST /api/v1/ai/scan-receipt` — Multimodal **Gemini Vision** receipt OCR (`AI Log`) returning `{ merchant, amountMinor, currency, category, dateYmd, items, confidence, notes, receiptUrl }`.
- `POST /api/v1/ai/translate-photo` — Multimodal **Gemini Vision** menu/sign English translator returning structured `{ sourceLanguage, summary, items, culturalTip }`.
- `POST /api/v1/ai/parse-link` — Extracts structured places from a public travel blog URL (with SSRF protection & HTML stripping) or pasted itinerary notes, grounded with proximity-biased **Geoapify** coordinates.
- `POST /api/v1/ai/judge-route` — Combines deterministic Haversine distance & pacing metrics + live Open-Meteo rain checks (within 7 days) + Gemini/Groq analysis into a 0–100 route scorecard.

---

## 2. Files Created / Modified

| File | Purpose |
|---|---|
| `backend/src/services/ai/gemini.ts` | Added `GeminiProvider.generateJsonFromImage()` using `@google/genai` multimodal `inlineData` parts with active model fallback, strict JSON mode, timeout, and `AbortSignal` support. |
| `backend/src/services/media/cloudinaryService.ts` | Created `CloudinaryMediaService` computing server-side SHA-1 upload signatures scoped per authenticated UID without ever exposing `CLOUDINARY_API_SECRET`. |
| `backend/src/routes/media.routes.ts` | Exposed protected `POST /api/v1/media/sign-upload`. |
| `backend/src/services/ai/phase4Tools.ts` | Created `Phase4AiToolsService`, Zod schemas, SSRF guard (`isSafePublicHttpUrl`), HTML stripper, expense category normalizer, deterministic route metrics, and `AI_MOCK_MODE` fixtures for all 4 Phase 4 AI endpoints. |
| `backend/src/routes/ai.routes.ts` | Added `POST /api/v1/ai/scan-receipt`, `/translate-photo`, `/parse-link`, and `/judge-route`. |
| `backend/src/app.ts` | Raised JSON payload limit to `8mb` for compressed base64 images, mounted `/api/v1/media` behind the Firebase JWT guard, and wired `Phase4AiToolsService` + `CloudinaryMediaService`. |
| `backend/src/tests/phase4.test.ts` | Added 5 Vitest + Supertest integration tests covering Cloudinary SHA-1 signature verification, receipt OCR normalization, photo translation, SSRF rejection + Geoapify-grounded link parsing, and itinerary judging. |

---

## 3. Data Flow & Security Controls

```mermaid
flowchart LR
  C["Flutter Client (Android / iOS / Web)"] -->|"JWT + folder"| M["POST /api/v1/media/sign-upload"]
  M -->|"SHA-1 signature (no secret)"| C
  C -->|"Direct signed upload"| CL["Cloudinary CDN"]
  C -->|"JWT + base64 image / URL / stops"| A["POST /api/v1/ai/{scan-receipt|translate-photo|parse-link|judge-route}"]
  A --> G["Gemini Vision / Gemini -> Groq Text Fallback"]
  A --> GEO["Geoapify Proximity Grounding + Open-Meteo Weather"]
  A -->|"Strict Zod-validated JSON"| C
```

- **SSRF Protection (`isSafePublicHttpUrl`)**: Rejects non-HTTP(S) schemes, `localhost`, loopback (`127.*`, `::1`), RFC1918 private ranges (`10.*`, `172.16-31.*`, `192.168.*`), link-local metadata IPs (`169.254.*`), and `.local`/`.internal` hostnames with `HTTP 400`.
- **Upload Isolation**: Cloudinary folder paths are deterministically scoped to `planora/{receipts|menus|avatars}/{sanitizedUid}` so users cannot overwrite another user's assets.

---

## 4. Testing Results

| Check | Command | Actual Result |
|---|---|---|
| TypeScript Compilation | `cd backend && npm run build` | Passed (`0` errors) |
| Full Backend Test Suite | `cd backend && npm test` | **9 test files, 37/37 tests passed** (including 5 new Phase 4 tests in `phase4.test.ts`) |

---

## 5. Known Limitations

- Some travel websites block automated HTTP fetches with anti-bot challenges; `/api/v1/ai/parse-link` explicitly returns a clear, retryable English message guiding users to paste the article text directly into the raw-text tab.
- Multimodal Vision OCR & Translation rely on Gemini Vision; Groq fallback is text-only, so vision endpoints return a clean retryable `503` prompting manual entry if Gemini Vision is temporarily unreachable.
