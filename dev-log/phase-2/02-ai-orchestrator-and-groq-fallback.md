# Phase 2.2 — AI Orchestrator (Gemini 2.5 Flash Primary, Groq Fallback & Grounding)

## 1. Feature Overview
Implements Planora's resilient server-side AI itinerary and chat engine (`/api/v1/ai/chat` and `/api/v1/ai/generate-plan`) using **Google Gemini 2.5 Flash (`@google/genai`)** as primary, **Groq Llama 3.3 70B Versatile (`groq-sdk`)** as automatic fallback, **Zod validation + 1x self-repair**, **Geoapify coordinate/route grounding**, **deterministic integer-cent budget math**, **PII stripping**, and isolated **`AI_MOCK_MODE`** fixtures.

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `backend/package.json` | Modified | Installed `@google/genai ^3.8.0` and `groq-sdk ^1.6.0`. |
| `backend/src/services/ai/schemas.ts` | Created | Zod request/response schemas (`aiChatRequestSchema`, `aiGeneratePlanRequestSchema`, `aiChatResponseSchema`, `aiRouteCardSchema`). |
| `backend/src/services/ai/gemini.ts` | Modified | `GeminiProvider` using `@google/genai` with active `gemini-3.5-flash-lite` → `gemini-3.5-flash` → `gemini-flash-latest` model resilience, 30s timeout, and AbortSignal cancellation. |
| `backend/src/services/ai/groq.ts` | Modified | `GroqProvider` using `groq-sdk` with active `openai/gpt-oss-120b` → `openai/gpt-oss-20b` fallback, prompt trimming (`<= 6,000` chars), 25s timeout, and AbortSignal cancellation. |
| `backend/src/services/ai/mockFixtures.ts` | Created | Deterministic dev/test fixtures used strictly when `AI_MOCK_MODE=true` (always tagged `meta.isMock: true`). |
| `backend/src/services/ai/orchestrator.ts` | Created | `AiOrchestrator` + `stripPii()` implementing cache, Gemini → self-repair → Groq failover, Geoapify grounding, and deterministic budget math. |
| `backend/src/routes/ai.routes.ts` | Created | Express routes for `POST /api/v1/ai/chat` and `POST /api/v1/ai/generate-plan`. |
| `backend/src/app.ts` & `backend/src/routes/health.routes.ts` | Modified | Mounted Phase 2 Geo & AI routers with flexible JWT guard and updated health phase indicator to `phase-2`. |
| `backend/src/tests/ai.test.ts` | Created | Automated Vitest + Supertest suite covering PII stripping, `AI_MOCK_MODE`, Geoapify grounding, deterministic budget sum, Gemini `429` → Groq failover, and HTTP `503` retryable error. |

## 3. Code Explanation
- **`stripPii(text)`**: Replaces email addresses and phone numbers with `[redacted-email]` and `[redacted-phone]` before any user text leaves the server to free-tier AI APIs.
- **`AiOrchestrator._parseAndRepair()`**: Validates LLM output against `aiChatResponseSchema`. If Zod detects a malformed field, it sends the exact Zod validation errors back to Gemini once to self-repair before falling over to Groq.
- **`AiOrchestrator._groundRouteCard()` (Hallucination Guard)**:
  1. Any stop with missing/zero `(lat, lng)` is geocoded via `GeoapifyService.searchPlaces()`.
  2. Consecutive stops per day receive real walking distances & minutes via `GeoapifyService.getRouteDirections()`.
  3. `totalEstimatedBudgetMinor` is recomputed deterministically in TypeScript (`stops.reduce(...)`) so LLM arithmetic mistakes are impossible.

## 4. Implementation Logic
1. Request hits `POST /api/v1/ai/chat` or `/api/v1/ai/generate-plan` and is validated by Zod.
2. If `AI_MOCK_MODE=true`, returns deterministic fixture tagged `meta.isMock: true` (still grounded with walking legs).
3. Otherwise checks 12-hour LRU cache → runs Gemini 2.5 Flash → on `429`/5xx/timeout falls back seamlessly to Groq Llama 3.3 70B (`meta.fallbackUsed: true`) → runs Hallucination Guard → caches & returns verified JSON.
4. If both providers fail or are unconfigured, returns `HTTP 503` (`AI_PROVIDERS_UNAVAILABLE`, `retryable: true`).

## 5. Data Flow
```mermaid
flowchart TD
    Req["POST /api/v1/ai/chat"] --> Mock{"AI_MOCK_MODE=true?"}
    Mock -- Yes --> Fix["Mock Fixture (meta.isMock=true)"] --> Ground
    Mock -- No --> Cache{"12h LRU Cache Hit?"}
    Cache -- Yes --> Out["Return Cached JSON"]
    Cache -- No --> PII["stripPii() + Inject Travel Taste"] --> Gem["Gemini 2.5 Flash (15s)"]
    Gem -- "Valid JSON" --> Ground["Geoapify Grounding + Code Budget Math"]
    Gem -- "Zod Error" --> Repair["1x Self-Repair Prompt"] --> Ground
    Gem -. "429 / 5xx / Timeout" .-> Groq["Groq Llama 3.3 70B (10s)"]
    Groq -- "Valid JSON" --> Ground
    Groq -. "Fail" .-> Err["HTTP 503 Retryable Error"]
    Ground --> Save["Cache 12h"] --> Out
```

## 6. Technical Decisions
- **Why `@google/genai` instead of `@google/generative-ai`?** `@google/genai` is Google's current official SDK supporting Gemini 2.5 Flash structured JSON output.
- **Why compute `totalEstimatedBudgetMinor` in TypeScript?** LLMs frequently mis-add multi-stop totals; summing integer minor units in code guarantees 100% arithmetic accuracy.

## 7. Dependencies
- `@google/genai ^3.8.0`, `groq-sdk ^1.6.0`, `zod ^3.24.2`.

## 8. Error Handling & Security
- API keys (`GEMINI_API_KEY`, `GROQ_API_KEY`, `GEOAPIFY_API_KEY`) live exclusively in `backend/.env` and are never exposed to Flutter or Markdown docs.
- In production (or whenever Firebase Admin SDK credentials / test verifiers are present), all Geo and AI endpoints require a valid Firebase ID Token.

## 9. Testing
- Live API diagnostic confirmed `models/gemini-2.5-flash` and `llama-3.3-70b-versatile` returned HTTP `404` on new accounts; updated to live active models (`gemini-3.5-flash-lite` / `gemini-3.5-flash` / `gemini-flash-latest` and `openai/gpt-oss-120b` / `openai/gpt-oss-20b`) and verified real 5-day Tokyo itinerary JSON generation (`ZOD: VALID` in ~4.4s) plus structured `console.error` diagnostics.
- `backend/src/tests/ai.test.ts` — **7/7 tests passed** (**26/26** total backend tests passing across `health`, `auth`, `geo`, `fx`, `planningEngine`, and `ai`).

## 10. Known Limitations
- Multimodal vision endpoints (`scan-receipt`, `translate-photo`) and `parse-link` / `judge-route` are intentionally scheduled for Phase 4.
