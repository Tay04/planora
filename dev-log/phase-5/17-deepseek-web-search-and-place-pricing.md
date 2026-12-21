# Phase 5.17 — Real-Time AI Web Search & Place-Based Pricing (DeepSeek Official Search & Fetch API)

## Overview
Implemented end-to-end real-time **AI Web Search** and **Place-Based Pricing** across the Planora Node.js Express TypeScript backend, Firebase Firestore cache, and Flutter frontend (Ask AI, Trip Planning, and Expense Module) strictly using **DeepSeek Official Search & Fetch APIs**.

### Architectural Compliance
- **Web Search Provider**: DeepSeek Official Search API (`POST https://api.deepseek.com/v1/tools/search`)
- **Web Content Extraction**: DeepSeek Official Fetch API (`POST https://api.deepseek.com/v1/tools/fetch`)
- **Balance Monitoring**: DeepSeek Official Balance API (`GET https://api.deepseek.com/user/balance`)
- **AI Primary / Fallback**: Gemini (primary) → Groq (fallback) preserved for itinerary generation and structured price extraction
- **Zero Forbidden Services**: No Tavily, Serper, Gemini Grounding, Oxylabs, third-party MCP servers, hardcoded prices, fake links, or Offline Demo Mode.

---

## Backend Changes

### 1. Environment & Quota Protection
- `backend/src/config/env.ts` & `backend/.env.example`
  - Added Zod validation and safe startup diagnostics (never logging API keys) for:
    - `DEEPSEEK_API_KEY`, `DEEPSEEK_BASE_URL`, `DEEPSEEK_SEARCH_ENABLED`
    - `PRICE_CACHE_ENABLED`, `PRICE_CACHE_TTL_HOURS` (default `24`), `PRICE_FREE_CACHE_TTL_HOURS` (default `168` / 7 days)
    - `SEARCH_MAX_RESULTS` (default `5`), `SEARCH_MAX_CONCURRENCY` (default `3`), `SEARCH_TIMEOUT_MS` (default `15000`)
    - `SEARCH_DAILY_LIMIT` (default `500`), `FETCH_DAILY_LIMIT` (default `250`), `SEARCH_MAX_COST_USD` (default `10`)

### 2. DeepSeek Official Search, Fetch & Balance Client
- `backend/src/services/search/deepseek-search.ts`
  - Native `fetch` integration with Bearer auth (`DEEPSEEK_API_KEY`) for `/v1/tools/search`, `/v1/tools/fetch`, and `/user/balance`.
  - Strict public URL validator (`validateSafePublicHttpUrl`) rejecting non-HTTP(S), embedded credentials, `localhost`, loopback, RFC1918 private IPs, link-local, and cloud metadata IPs.
  - Explicit error classification (`DeepSeekApiError`) covering HTTP 400, 401, 402 (immediately triggers `balanceExhausted` circuit breaker), 403, 404, 429, 500, 504/TIMEOUT, CANCELLED, DAILY_LIMIT_EXCEEDED, and SPENDING_LIMIT_EXCEEDED.
  - Bounded transient retries (429/5xx/timeout only), async semaphore (`SEARCH_MAX_CONCURRENCY`), `AbortSignal` support, and daily/cost quota enforcement.

### 3. Unified Place Pricing Schema, Two-Tier Cache & Verified Extraction
- `backend/src/services/pricing/pricing-schema.ts`
  - Standardized `PlacePricing` object with `type` (`FREE` | `EXACT` | `STARTING_FROM` | `RANGE` | `UNKNOWN`), `minAmount`, `maxAmount`, `currency`, `unit`, `description`, `childPriceText`, `sourceName`, `sourceUrl`, `sourceType`, `checkedAt`, `applicableDate`, `dateDependent`, `verificationStatus` (`VERIFIED` | `DATE_DEPENDENT_ESTIMATE` | `UNAVAILABLE` | `TEMPORARILY_UNAVAILABLE`), and `evidenceText`.
- `backend/src/services/pricing/price-cache.ts`
  - Two-tier Memory + Firestore (`place_pricing_cache`) cache with normalized cache keys (`city`, `placeName`, optional `applicableDate` & `ticketType`).
  - TTL: 24 hours for paid/dynamic places, 7 days (168h) for verified `FREE` venues.
  - Concurrent in-flight request deduplication (`getInFlight` / `trackInFlight`) preventing duplicate upstream API calls under concurrent load.
  - Never caches `UNKNOWN`, `TEMPORARILY_UNAVAILABLE`, or API error results; stores zero private user data.
- `backend/src/services/pricing/price-extractor.ts`
  - Category-aware query builder (`buildPlacePriceQuery`) supporting theme parks, museums, hawker food, cafes, malls, and cultural sites.
  - Relevance & source trust ranking (`rankSearchResults`) — never relies solely on `authority` or `rerank_score`.
  - Conditional single-URL Fetch selector (`selectUrlToFetch`) — only fetches when search `content` lacks sufficient verifiable price evidence.
  - Prompt-injection-resistant batch extraction (`<untrusted_web_data>` delimiters) using Gemini → Groq fallback.
  - Deterministic post-validation (`validateExtractedPricing`) verifying verbatim `sourceUrl`, `evidenceText`, numeric amounts, free-entry wording, and dynamic-ticket `DATE_DEPENDENT_ESTIMATE` rules (excluding Food/Shopping from `"Prices vary by date"`).
- `backend/src/services/pricing/price-research.ts`
  - End-to-end `PriceResearchService` orchestrating cache lookups, synchronous in-flight deduplication, DeepSeek Search, conditional Fetch, batched AI extraction, and clear distinction between `TEMPORARILY_UNAVAILABLE` (service/quota failure) vs `UNAVAILABLE` (no verified price found).

### 4. Orchestrator & BFF Route Integration
- `backend/src/services/ai/schemas.ts`, `backend/src/services/ai/orchestrator.ts`, `backend/src/routes/ai.routes.ts`, `backend/src/app.ts`
  - Grounded itinerary generation enriches stops with real-time verified `pricing` via `PriceResearchService`.
  - Budget-aware itinerary rebalancing: if verified paid costs exceed the user's trip budget by >15%, swaps expensive paid stops for free/lower-cost alternatives without altering real ticket prices.
  - Exposed Firebase-protected `POST /api/v1/pricing/research` endpoint for targeted stop price refreshes (Add Stop, Rename Stop, Trip Date changes).

### 5. Firestore Security Rules
- `firebase/firestore.rules`
  - Extended `isValidStop` to validate optional `pricing` map fields.
  - Added explicit client-deny rule on `place_pricing_cache/{cacheKey}` (server Admin SDK only).
  - Deployed via `firebase deploy --only firestore:rules --project planora-456d0`.

---

## Flutter Frontend Changes
- `lib/features/plan_hub/domain/trip_models.dart` & `lib/features/plan_hub/data/trip_repository.dart`
  - Added `PlacePricing` model and backward-compatible `TripStop.pricing` serialization; preserved `pricing` in `addStop` and `batchAddStops`.
- `lib/features/ask_ai/data/ask_ai_repository.dart`
  - Added `AiStopDraft.pricing` and `researchPlacePricing(...)` calling `POST /api/v1/pricing/research`.
- `lib/core/widgets/planora_pricing_row.dart`
  - Shared `PlanoraPricingRow` displaying concise place pricing (`FREE`, `From SGD 76 / adult · Prices vary by date`, `SGD 5–10 / person`, `Price unavailable`, `Price temporarily unavailable`), optional child pricing, verified source link (`View tickets` / `Source`), and optional `Log Expense` trigger.
- `lib/features/ask_ai/presentation/ask_ai_screen.dart`
  - Removed whole-trip `EST.` header tag and `BUDGET ESTIMATE` summary card from `_StructuredRouteCard`.
  - Displays per-stop `PlanoraPricingRow` and persists `pricing` when saving stops to Plans.
- `lib/features/itinerary/presentation/trip_detail_screen.dart` & `lib/features/itinerary/presentation/plan_settings_screen.dart`
  - Renders `PlanoraPricingRow` + `Log Expense` under each stop.
  - Tapping `Log Expense` opens `LogExpenseModal` prefilled with place title, mapped category, local currency, and stop date while leaving amount at `0` for user entry (never auto-deducts).
  - Silently refreshes pricing on Add Stop, Stop Rename, and Trip Date changes (for date-dependent tickets); never triggers searches on drag-and-drop reorder.
- `lib/features/expense_tracker/presentation/widgets/log_expense_modal.dart` & `lib/features/expense_tracker/presentation/expense_screen.dart`
  - Added `initialSpentAt` support to `LogExpenseModal`.
  - Added collapsible **Planned Costs** card (`expense-planned-costs-card`) synced live from `tripStopsProvider` with 1-tap `Log Expense`, strictly separated from Actual Spending and Group Settlement.

---

## Verification & Test Results

| Check | Command | Result |
| --- | --- | --- |
| Backend TypeScript Build | `npm run build` (in `backend/`) | **Passed (0 errors)** |
| Backend Automated & Load Suite | `npm test` (in `backend/`) | **54 / 54 passed** across 10 files (incl. `pricing.test.ts` with 100-itinerary concurrent load test: 500 lookups, peak concurrency ≤ 3, 15 actual calls in ~80ms) |
| Controlled Live DeepSeek API Test | Live `/user/balance` + `/v1/tools/search` + Gemini extraction | **Passed**: Balance `CNY 7.16` → `CNY 7.16`; Run 1 verified Universal Studios Singapore (`FROM SGD 76 / adult · Prices vary by date`, `Child: SGD 69`), Buddha Tooth Relic Temple (`FREE`, `Visit Singapore`), Tian Tian Hainanese Chicken Rice (`FROM SGD 5`); Run 2 returned `cacheHits: 3, searchCalls: 0, fetchCalls: 0` in `1ms` |
| Firestore Rules Deploy | `firebase deploy --only firestore:rules --project planora-456d0` | **Deployed cleanly** |
| Flutter Static Analysis | `flutter analyze` | **Passed (0 issues)** |
| Flutter Unit & Widget Tests | `flutter test` | **83 / 83 passed** (including end-to-end `Place-Based Pricing flow` widget test) |
