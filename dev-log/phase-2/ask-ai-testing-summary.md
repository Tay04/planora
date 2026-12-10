# Ask AI — Bug Fixes & Intelligent Trip Planning Testing Summary

## 1. Automated & Build Verification Results
| Suite / Check | Command | Observed Result |
| :--- | :--- | :--- |
| **Backend TypeScript Typecheck** | `cd backend && npm run typecheck` | **PASS** — `0` errors |
| **Backend Vitest + Supertest Suite** | `cd backend && npm test` | **PASS** — **6/6** test files, **26/26** tests passed (`fx.test.ts` 3, `planningEngine.test.ts` 8, `ai.test.ts` 7, `geo.test.ts` 3, `auth.test.ts` 3, `health.test.ts` 2) |
| **Firestore Security Rules Deploy** | `npx -y firebase-tools@latest deploy --only firestore:rules --dry-run` & live deploy to `planora-456d0` | **PASS** — Rules compiled cleanly & released (`users/{uid}/ai_conversations` + conditional Flexible/Specific `trips`) |
| **Flutter Static Analysis** | `flutter analyze` | **PASS** — `No issues found!` |
| **Flutter Unit & Widget Tests** | `flutter test` | **PASS** — **7/7** tests passed (`order_rank_utils_test.dart` 4 + `widget_test.dart` 3) |
| **Flutter Web Release Build** | `flutter build web --release` | **PASS** — `√ Built build\web` (Wasm dry run succeeded) |
| **Live Chrome Web Walkthrough** | `http://127.0.0.1:8787` (`1440×900`, hard reload) | **PASS** — **0** console errors; Empty State (`0` conversations, zero Singapore) → `"Plan My Trip"` prefill → `"Tokyo"` → Date Mode buttons → `FLEXIBLE DURATION` 1–30 days Slider/Stepper verified visually |
| **Android APK Debug Build** | `flutter build apk --debug` | **PASS** — `√ Built build\app\outputs\flutter-apk\app-debug.apk` |

## 2. Test Scenario Coverage Matrix
| Test Scenario | Verified By | Status |
| :--- | :--- | :--- |
| New user opens Ask AI → Conversations empty (`0`), no default Singapore | `widget_test.dart` + Live Chrome Web | **PASS** |
| UID-bound Firestore isolation (`users/{uid}/ai_conversations`) + local reset on UID change | `firestore.rules` deploy + `AskAiScreen` `_boundUid` guard | **PASS** |
| Tap `"Plan My Trip"` → prefills `"Help me plan a trip. I want to visit "`, cursor at end, no auto-send, 0 conversations | `widget_test.dart` + Live Chrome Web | **PASS** |
| Missing destination → asks destination (never defaults to Singapore) | `planningEngine.test.ts` | **PASS** |
| Country-only (`"Japan"`) → asks `"Which city in Japan would you like to visit?"` | `planningEngine.test.ts` | **PASS** |
| Missing dates/duration → offers `[Specific Dates]` & `[Flexible Duration]` | `planningEngine.test.ts` + `ai.test.ts` + `widget_test.dart` + Live Web | **PASS** |
| `"5 days"`, `"Two weeks"` (14), `"1 day"`, `"30 days"` → valid `FLEXIBLE_DURATION` (`startDate: null, endDate: null`) | `planningEngine.test.ts` | **PASS** |
| `"One month"` → asks explicit confirmation for 30 days | `planningEngine.test.ts` | **PASS** |
| `"0 days"`, `"-5 days"`, `"31 days"`, `"2.5 days"` → rejected & re-asked | `planningEngine.test.ts` | **PASS** |
| Specific Dates: same-day=1, past date rejected, reversed rejected, >30 days rejected | `planningEngine.test.ts` | **PASS** |
| Group Size: `"Solo"` (1), `"with my boyfriend"` (2), `"Me and 3 friends"` (4) | `planningEngine.test.ts` | **PASS** |
| Irrelevant reply (`"Tomorrow"` when asked groupSize) → rejected without corrupting state | `planningEngine.test.ts` | **PASS** |
| Negative budget (`"-500"`) → rejected & re-asked | `planningEngine.test.ts` | **PASS** |
| Bare budget → destination currency inferred; explicit `"RM3,000"` preserved; destination change re-infers only inferred currency | `planningEngine.test.ts` + `fx.test.ts` | **PASS** |
| Single-turn complete input → extracts all fields and generates itinerary immediately | `planningEngine.test.ts` + `ai.test.ts` | **PASS** |
| Flexible Duration itinerary → zero fake dates, zero fake weather, saves cleanly to Plans | `ai.test.ts` + `widget_test.dart` | **PASS** |
| Gemini `429` failure → automatic Groq Llama 3.3 70B fallback preserving state | `ai.test.ts` | **PASS** |
| FX API failure → Frankfurter fallback, or HTTP `503 FX_UNAVAILABLE` pause when all fail | `fx.test.ts` + `ai.test.ts` | **PASS** |
| Real NDJSON progress streaming (`VALIDATING_INPUT` → `CONVERTING_CURRENCY` → `GENERATING_ITINERARY` → `COMPLETED`) | `ai.test.ts` (`POST /api/v1/ai/chat/stream`) | **PASS** |

## 3. Manual Testing Steps for Your Review
1. **Start the Express BFF (with your configured `backend/.env` keys):**
   ```powershell
   cd C:\Users\xinxi\planora\backend
   npm run dev
   ```
2. **Open Planora on Chrome Web (`http://localhost:8787`) or `flutter run -d chrome` / Android Emulator (`flutter run -d android`):**
   - Register a **brand-new email account** (or sign in with Google) on `planora-456d0`.
   - Open **Ask AI** → confirm **Conversations (0)** is completely empty and shows `"Where would you like to go?"` + **`Plan My Trip`** (zero Singapore).
   - Tap **`Plan My Trip`** → confirm `"Help me plan a trip. I want to visit "` appears with cursor at the end, keyboard/focus active, and still `0` conversations.
   - Type `Japan` and send → AI asks which city → reply `Tokyo` → AI offers `[Specific Dates]` and `[Flexible Duration]`.
   - Tap **`Flexible Duration`** → adjust slider to `5 days` → tap `Confirm 5 days` → test invalid inputs (e.g. type `Tomorrow` when asked group size or `-500` for budget) → provide valid answers → tap interest chips (`Food`, `Culture`) → watch real backend status updates (`Converting your currency...`, `Generating your personalized itinerary...`) → tap **`Save to Plans`** → open the saved trip in **Plans** and test **`Set Dates`** to convert Flexible Duration into Specific Dates!
   - Sign out and sign into a **second account** → confirm Account 1's conversations are NOT visible; sign back into Account 1 → confirm Account 1's cloud Firestore conversations are restored!
