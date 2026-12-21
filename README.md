# Planora — AI-Powered Personalized Travel Planning

Planora is a cross-platform travel planning, mapping, real-time collaboration, and multi-currency expense tracking application built with a single Flutter codebase (**Android**, **iOS**, and **Flutter Web**) backed by **Firebase** and a **Node.js + Express + TypeScript** Backend-for-Frontend (BFF).

## Architecture & Live Services

- **Frontend:** Flutter + Dart (`flutter_riverpod`, `go_router`, `flutter_map`, `fl_chart`, `dio`, `lucide_icons_flutter`)
- **Authentication & Database:** Firebase Authentication (Email/Password + Google Sign-In) and Cloud Firestore (`asia-southeast1`) with per-user personal expense privacy rules and Firestore offline persistence cache
- **Backend BFF (`backend/`):** Node.js 22 + Express 5 + TypeScript, Firebase Admin JWT verification, Zod request/response validation, SSRF protection, and server-side TTL LRU caching (`TtlLruCache`)
- **AI Orchestration (Live APIs Only):**
  - **Primary AI:** Google Gemini (`@google/genai`) for conversational trip planning, itinerary generation, receipt OCR, photo menu/sign translation, travel link parsing, and itinerary pacing evaluation
  - **Fallback AI:** Groq (`groq-sdk`) automatic failover when Gemini is rate-limited or unavailable
  - When all providers or network connections are unavailable, Planora displays a clear English error message with a **Retry** action (no mock or synthetic fallback data)
- **External Travel APIs (Cached Server-Side):**
  - **Geoapify** — Place search, coordinate grounding, and multi-stop routing (24h cache)
  - **Open-Meteo** — Hourly weather forecasts and 7-day rain alerts (3h cache)
  - **ExchangeRate-API** with **Frankfurter** fallback — Multi-currency conversion (24h cache)
  - **Cloudinary** — SHA-1 signed direct receipt uploads

## Environment Setup

1. Copy `backend/.env.example` to `backend/.env` and configure your real API keys and Firebase Admin credentials:
   - `FIREBASE_PROJECT_ID`, `FIREBASE_CLIENT_EMAIL`, `FIREBASE_PRIVATE_KEY`
   - `GEMINI_API_KEY`, `GROQ_API_KEY`
   - `GEOAPIFY_API_KEY`, `EXCHANGERATE_API_KEY`
   - `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_API_KEY`, `CLOUDINARY_API_SECRET`
2. Never commit `backend/.env` or service-account private keys to Git.

## Running Locally

### Backend BFF
```bash
cd backend
npm ci
npm run dev
```

### Flutter App
```bash
flutter pub get
# Flutter Web (Chrome)
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:4000
# Android Emulator (uses http://10.0.2.2:4000 by default)
flutter run
```

## Testing & Verification

```bash
# Backend typecheck & automated tests
cd backend
npm run build
npm test

# Flutter static analysis & automated unit/widget tests
cd ..
flutter analyze
flutter test
```

## Live Deployment

- **Web App (Firebase Hosting):** `https://planora-456d0.web.app`
- **Backend API (Render):** `https://planora-bff.onrender.com/api/v1/health`
