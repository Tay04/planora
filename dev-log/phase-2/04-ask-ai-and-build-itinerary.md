# Phase 2.4 — Responsive Ask AI Screen & One-Tap Build Itinerary Flow

## 1. Feature Overview
Replaces the Phase 0 Ask AI placeholder with Planora's complete **Ask AI** workspace (`/ask-ai`), supporting desktop split-sidebar conversation threads, inline **Structured Route Cards** with grounded coordinates and estimated budgets, honest provider/mock badges, and a 1-tap **`Build Itinerary`** action that creates a real Trip + Stops in Cloud Firestore (or Offline Demo Mode) and navigates straight into `TripDetailScreen`.

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `lib/features/ask_ai/data/ask_ai_repository.dart` | Created | Domain models (`AiStopDraft`, `AiRouteCard`, `AiChatMessage`, `AiThread`), `LiveAskAiRepository` (`POST /api/v1/ai/chat`), and isolated `OfflineDemoAskAiRepository`. |
| `lib/features/ask_ai/presentation/ask_ai_screen.dart` | Created | Responsive Ask AI UI (Desktop `280px` Conversations History Sidebar + centered `760px` chat workspace; Mobile bottom-sheet threads + starter prompt chips + Structured Route Card + `Build Itinerary`). |
| `lib/features/plan_hub/data/trip_repository.dart` | Modified | Extended `createTrip()` with optional `createdWithAI`, `destinationCountry`, `destinationLat`, `destinationLng`, `baseCurrency`, and `budgetMinor` so AI-generated plans save complete grounded trip metadata. |
| `lib/app/app_providers.dart` | Modified | Added `planoraApiClientProvider`, `geoWeatherRepositoryProvider`, `askAiRepositoryProvider`, `pendingAiPromptProvider`, and `dayWeatherProvider`. |
| `lib/app/router.dart` | Modified | Connected `/ask-ai` branch directly to `AskAiScreen`. |

## 3. Code Explanation
- **Adaptive Layout (`AskAiScreen`)**: On Desktop Web (`>= 1024dp`), renders a persistent `280px` left Conversations sidebar beside a centered `max-width: 760px` chat stream with `Enter`-to-send composer. On Mobile/Tablet, moves Conversations into an on-demand modal bottom sheet so the chat stream stays full-width.
- **Provider Transparency**: Every assistant message renders a clear monospace status tag (`PLANORA AI`, `GROQ FALLBACK`, `MOCK AI`, `CACHED`, or `OFFLINE DEMO`) — never disguising mock or demo fixtures as live Gemini responses.
- **`_buildItineraryFromCard(AiRouteCard)`**: Reads the signed-in user & profile, creates a `Trip` with `createdWithAI: true` and the card's grounded destination coordinates/currency/budget, appends every `AiStopDraft` using `1000.0`-spaced fractional `orderRank` values, and pushes `/plan/${createdTrip.id}`.

## 4. Implementation Logic
1. User types a prompt, taps a starter chip, or arrives via Plan Daily's **"Ask AI for Rain-Safe Swap"** button (`pendingAiPromptProvider`).
2. `AskAiScreen` sends the prompt + `TravelTaste` + recent history to `askAiRepositoryProvider`.
3. Assistant reply renders with an inline `_StructuredRouteCard` listing day-ordered stops and estimated budget.
4. Tapping **`Build Itinerary`** persists the trip and stops into `tripRepositoryProvider` and immediately opens the live `TripDetailScreen` with all AI stops plotted on `PlanoraRouteMap`.

## 5. Data Flow
`AskAiScreen` → `askAiRepositoryProvider` (`POST /api/v1/ai/chat` or `OfflineDemoAskAiRepository`) → `AiChatMessage` (`AiRouteCard`) → User taps `Build Itinerary` → `tripRepositoryProvider.createTrip()` + `addStop()` → `TripDetailScreen` (`/plan/:tripId`).

## 6. Technical Decisions
- **Why keep `pendingAiPromptProvider` as a one-shot Riverpod notifier?** Allows decoupled cross-tab handoff from Plan Daily's Weather Alert into `/ask-ai` without coupling `TripDetailScreen` directly to `AskAiScreen` internals.

## 7. Dependencies
- `flutter_riverpod ^3.5.0`, `go_router ^18.2.0`, `lucide_icons_flutter ^4.0.5`, `dio ^5.11.1`.

## 8. Error Handling & Security
- If the Express BFF is offline or both Gemini and Groq return `503`, `AskAiScreen` shows an honest crimson error banner explaining the issue and offering a 1-tap switch to Offline Demo Mode rather than crashing or hanging.

## 9. Testing
- Automated widget test in `test/widget_test.dart` verifies the full end-to-end flow: Weather Alert → Ask AI Rain-Safe Route Card → `Build Itinerary (3 Stops)` → opens `TripDetailScreen` displaying `"Singapore Rain-Safe Indoor Loop"` and `"Created with Planora AI"`.

## 10. Known Limitations
- Multi-device Firestore persistence of `ai_threads/{threadId}/messages` and Phase 4 multimodal Vision tools (`Receipt OCR`, `Photo Translate`) are slated for Phase 4.
