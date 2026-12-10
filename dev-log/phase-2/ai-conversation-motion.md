# Ask AI — Real-Time Interaction Motion, Progress Streaming & Cancellation

## 1. Problem Identification
Previously, `AskAiScreen` showed a single static spinner with no visibility into actual backend stages (validation, FX conversion, place search, itinerary generation), had no way to cancel a slow generation, and did not check Reduce Motion accessibility preferences.

## 2. Root Cause Analysis
`POST /api/v1/ai/chat` returned only a single blocking JSON response, and `PlanoraApiClient` had no streaming reader or `CancelToken` plumbing.

## 3. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `backend/src/routes/ai.routes.ts` | Modified | Added `POST /api/v1/ai/chat/stream` emitting newline-delimited JSON (`application/x-ndjson`) `status` events directly from `AiOrchestrator` plus `AbortController` hook on `req.on('close')`. |
| `backend/src/services/ai/gemini.ts` & `groq.ts` | Modified | Wired `AbortSignal` into both providers so cancelling immediately stops in-flight LLM generation (`RequestCancelledError`). |
| `lib/core/network/planora_api_client.dart` | Modified | Added `postNdjsonStream()` (`ResponseType.stream` + `utf8.decoder` + `LineSplitter`) and `CancelToken` cancellation handling. |
| `lib/features/ask_ai/presentation/ask_ai_screen.dart` | Modified | Added `_AiLiveProgressCard` (animated dots, live stage message via `AnimatedSwitcher`, thin progress bar, and `Cancel` button), smooth auto-scroll, and full `MediaQuery.of(context).disableAnimations` Reduce Motion support. |

## 4. Real Backend Status Events (Zero Fake Timers)
Every status shown in `_AiLiveProgressCard` comes directly from actual backend execution milestones:
1. `"Understanding your request..."` (`VALIDATING_INPUT`)
2. `"Checking your travel preferences..."` (`VALIDATING_INPUT`)
3. `"Calculating your travel budget..."` / `"Converting your currency..."` (`CONVERTING_CURRENCY`)
4. `"Searching for places and activities..."` / `"Finding restaurants within your budget..."` (`SEARCHING_PLACES`)
5. `"Generating your personalized itinerary..."` (`GENERATING_ITINERARY`)
6. `"Optimizing your travel plan..."` (`VALIDATING_ITINERARY`)
7. `"Your itinerary is ready!"` (`COMPLETED`)

## 5. Waiting & Cancellation Rules
- As soon as the backend responds with `WAITING_FOR_USER` or `INVALID_INPUT`, `_isSending` resets to `false`, the loading animation stops immediately, and the user can type or tap an inline selector.
- Tapping **Cancel** triggers `CancelToken.cancel()`, closes the HTTP stream (aborting Gemini/Groq on the server via `AbortController`), stops loading immediately, and saves **zero** incomplete itineraries.
- When **Reduce Motion** is enabled (`MediaQuery.disableAnimations == true`), pulsing dot animations, switcher fades, and smooth scroll durations collapse to zero/static equivalents.

## 6. Testing Results
- `backend/src/tests/ai.test.ts` verified `POST /api/v1/ai/chat/stream` emits real `VALIDATING_INPUT`, `CONVERTING_CURRENCY`, `GENERATING_ITINERARY`, `COMPLETED`, and final `result` NDJSON frames in exact order.

## 7. Known Limitations
- Some reverse proxies buffer very small response chunks unless streaming flush is enabled; `res.flushHeaders?.()` and `Cache-Control: no-cache, no-transform` are set on the Express stream route, and `LiveAskAiRepository` cleanly falls back to `POST /api/v1/ai/chat` if stream transport fails.
