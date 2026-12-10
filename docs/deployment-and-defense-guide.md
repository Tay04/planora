# Planora Production Deployment & Capstone Defense Rehearsal Guide

## 1. Architecture Summary
- **Single Flutter Codebase** (`Android`, `iOS`, `Flutter Web`) using Unified **A+B+D** Design System, Riverpod 3, GoRouter, and `PathUrlStrategy`.
- **Firebase (`planora-456d0`)**: Email/Password & Google Auth, Cloud Firestore (with live `COLLECTION_CONTAINS` index & per-user expense privacy rules), and Firebase Hosting (`https://planora-456d0.web.app`).
- **Express TypeScript BFF (`backend/`)**: Gemini Vision/Text primary + Groq Llama 3.3 70B fallback, Geoapify geocoding/routing (24h LRU cache), Open-Meteo weather (3h cache), multi-provider FX rates (24h cache), SHA-256 24-hour invite links, and Cloudinary SHA-1 signed uploads.

---

## 2. Production Deployment Steps

### A. Deploy Express BFF to Render (Free Tier)
1. Push repository to GitHub (ensure `.env` stays ignored by `.gitignore`).
2. In Render Dashboard -> **New + -> Blueprint** -> select the repository (auto-reads `render.yaml`).
3. Fill in the secret environment variables marked `sync: false`:
   - `FIREBASE_CLIENT_EMAIL`, `FIREBASE_PRIVATE_KEY`
   - `GEMINI_API_KEY`, `GROQ_API_KEY`, `GEOAPIFY_API_KEY`, `EXCHANGERATE_API_KEY`
   - `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_API_KEY`, `CLOUDINARY_API_SECRET`
4. Verify liveness: `GET https://<your-render-service>.onrender.com/api/v1/health`.

### B. Deploy Flutter Web & Deep-Link Manifests to Firebase Hosting
```powershell
cd C:\Users\xinxi\planora
# For local BFF testing, omit --dart-define=API_BASE_URL; for Render BFF, pass its URL:
flutter build web --release --dart-define=API_BASE_URL=https://<your-render-service>.onrender.com
npx firebase-tools deploy --only hosting --project planora-456d0
```
Verify `.well-known` manifests return `HTTP 200` (`application/json`):
- `https://planora-456d0.web.app/.well-known/assetlinks.json`
- `https://planora-456d0.web.app/.well-known/apple-app-site-association`

### C. Build Android APK & Verify iOS Compatibility
```powershell
cd C:\Users\xinxi\planora
flutter build apk --release
# Output: build\app\outputs\flutter-apk\app-release.apk
```
- **iOS Verification**: Trigger `.github/workflows/ci.yml` on GitHub Actions (`flutter-ios-verify` runs `flutter build ios --release --no-codesign` on `macos-latest`).

---

## 3. Capstone Defense Rehearsal Script (8-Minute Walkthrough)

### Mode A — Online Live Demo (Recommended Primary Flow)
1. Start backend locally (`cd C:\Users\xinxi\planora\backend && npm run dev`) or verify Render `/api/v1/health` is warm (visit health URL 2 minutes before defense to avoid cold start!).
2. **Auth & Empty States**: Sign in with a fresh test account -> show clean Plan, Expense, and Ask AI empty states (zero hardcoded Singapore defaults).
3. **6-Step Travel Taste Wizard**: Open `Profile -> Travel Taste` -> set preferences (e.g., Local Food, Halal-Friendly, Avoid Early 6 AM Starts) -> save.
4. **Intelligent Ask AI Planning**: Tap **Plan My Trip** -> show conversational slot collection (Specific Dates vs. Flexible Duration 1–30 days, Smart Currency Detection, real-time NDJSON progress states, Gemini -> Groq resilience) -> **Build Itinerary**.
5. **Plan Detail, Route Map, Navigation & Itinerary Judge**:
   - Switch between **Overview** (`Created with Planora AI` -> `Trip Budget` edit dialog -> `Travel Expense`) and **Day 1** timeline.
   - Tap **Judge Route** (`0–100` score & pacing audit) and **Parse Link** (import Geoapify-grounded stops).
   - Tap a stop's **Navigation** icon to launch verified coordinates in Google Maps.
6. **Multi-Currency Expense, Receipt OCR & Privacy**:
   - Open **Expense** -> switch trips rapidly (zero crash) -> tap **AI Log -> Scan Receipt Photo (OCR)** -> review prefilled `LogExpenseModal` (2-decimal keypad + Equal/Exact/Personal split).
   - Tap **My Spending** -> show **Overall Spending** Donut & Bar charts + Group Settlement.
   - Tap top-right **Settings** -> show **Record Book Settings** (Personal Spending Privacy toggle + **Invite Friends** 24-hour link).
7. **Real-Time Collaboration**: Open the `https://planora-456d0.web.app/invite/<token>` link in an Incognito browser / second phone -> join trip -> tap top-left **Back** -> confirm joined trip appears on Main Plan Screen.

### Mode B — Offline Demo Mode (Zero-Network Failsafe)
- If campus Wi-Fi fails or API quotas are exhausted during defense:
  1. Tap **"Continue in Offline Demo Mode"** on `AuthScreen`.
  2. All 3 multi-currency trips (`Singapore SGD`, `Klang MYR`, `Kyoto JPY`) have full stops, coordinates, expenses, charts, Travel Taste wizard, Sample Receipt OCR, Sample Menu Translate, Parse Link, and Itinerary Judge working **100% offline**.
