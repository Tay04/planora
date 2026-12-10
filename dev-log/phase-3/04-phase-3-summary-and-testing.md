# Phase 3.4 — Phase 3 Summary, Verification Results & Run Guide

## 1. Feature Overview
Completes **Phase 3 — Expense Tracker, Multi-Currency FX & Real-Time Collaboration** across Flutter (Android, iOS-compatible, Flutter Web) and the Express TypeScript BFF, preserving the Unified **`A+B+D` Design System**, English-only UI (`"Expense"` standardized everywhere, zero `"Ledger"` copy), unified Lucide SVG icons, integer minor-unit precision, and strict private vs. group expense isolation.

## 2. Completed Tasks
- **Express BFF Phase 3 APIs (`backend/`):**
  - Built `minCashFlow.ts` (`computeMinimumCashFlow` & deterministic `computeEqualSplitShares`).
  - Exposed `GET /api/v1/currency/rates?base=SGD` (24h cached ExchangeRate-API ↔ Frankfurter failover), `POST /api/v1/settlement/calculate`, and `GET /api/v1/trips/:tripId/settlement`.
  - Built `InviteService` (`invites/{tokenHash}` SHA-256 hashing + atomic Firestore Admin SDK transaction enforcing 24-hour expiry, `usedCount < maxUses`, and 10-member cap) and exposed `POST /api/v1/invites` & `POST /api/v1/invites/:token/accept`.
- **Flutter Expense Tracker & Analytics (`lib/features/expense_tracker/`):**
  - Installed `fl_chart ^1.3.2`.
  - Built `ExpenseItem`, `ExpenseMath`, `FirestoreExpenseRepository` (rules-safe dual-query merge + atomic `trip.totalSpentMinor` updates), `OfflineDemoExpenseRepository`, `LiveFxRatesRepository`, and `InviteRepository`.
  - Built responsive `ExpenseScreen` (`/expense`) with side-by-side Desktop/Tablet dashboard (`SPENDING OVERVIEW`, `fl_chart` Category Donut Chart, `fl_chart` Daily Spend Bar Chart, Minimum-Cash-Flow Group Settlement), category & Group/Private filters, and centered/bottom-sheet `LogExpenseModal` with a custom 2-decimal calculator keypad and pinned `Save Expense` bar.
- **24-Hour Collaborative Invite Deep Links:**
  - Built `InviteCompanionsDialog` (accessible from both `ExpenseScreen` and `TripDetailScreen`) and `/invite/:token` (`InviteAcceptScreen`) in `GoRouter`.

## 3. Issues & Bug Fixes Caught During Phase 3 Testing
1. **Dialog `Save Expense` button pushed below viewport in tall forms:** Refactored `LogExpenseModal` to scroll the form body inside `Flexible(SingleChildScrollView)` with a permanently pinned bottom `Save Expense` bar — eliminating missed taps on smaller heights and improving ergonomics across Mobile and Web.
2. **Transient Windows/Chrome `1.4×1.4` `AppBar` RenderFlex overflow & narrow-viewport row overflow (`TripDetailScreen`):**
   - **Root Cause:** When resizing or minimizing Chrome (or toggling DevTools) on Windows, Flutter Web can transiently deliver a degenerate `Size(1.4, 1.4)` viewport frame. Flutter's `AppBar` passes those constraints to its trailing `actions` `Row`, causing `A RenderFlex overflowed by 43 pixels on the right` (and a secondary narrow-row overflow).
   - **Fix:** Added a root `LayoutBuilder` guard in `lib/main.dart` (`MaterialApp.router.builder`) that safely renders the warm canvas background during transient viewports smaller than `160×100`; made `TripDetailScreen`'s `AppBar` actions compact (collapsing cleanly into a `PopupMenuButton` below `340px`); and wrapped text inside `TripDetailScreen` overview `Row`s with `Expanded`/`Flexible` + `TextOverflow.ellipsis`.
3. **`[flutter_map]` OpenStreetMap public tile server policy warning:**
   - **Root Cause:** When `--dart-define=GEOAPIFY_TILE_KEY` was omitted during `flutter run -d chrome`, `PlanoraRouteMap` fell back to `https://tile.openstreetmap.org/{z}/{x}/{y}.png`, which triggers `flutter_map`'s OSM Tile Usage Policy console warning.
   - **Fix:** Replaced the fallback tile URL in `lib/features/itinerary/presentation/widgets/planora_route_map.dart` with CORS-enabled CARTO Voyager raster tiles (`https://basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png`) and dynamic attribution (`© OpenStreetMap contributors · © CARTO` vs `Powered by Geoapify & © OpenStreetMap` when `GEOAPIFY_TILE_KEY` is provided).

## 4. Verified Testing Results
| Check | Command / Verification | Result |
| :--- | :--- | :--- |
| **Backend TS & API Tests** | `cd backend && npm run typecheck && npm test` | **PASS** — `0` TS errors, **32/32** Vitest + Supertest tests passed across 8 test files (`settlement.test.ts` 4, `invite.test.ts` 2, `fx.test.ts` 3, `planningEngine.test.ts` 8, `ai.test.ts` 7, `geo.test.ts` 3, `auth.test.ts` 3, `health.test.ts` 2) |
| **Flutter Static Analysis** | `flutter analyze` | **PASS** — `No issues found!` |
| **Flutter Unit & Widget Tests** | `flutter test` | **PASS** — **13/13** passed (`expense_split_utils_test.dart` 4 + `order_rank_utils_test.dart` 4 + `widget_test.dart` 5, including degenerate `1.4×1.4` & narrow `300px` `TripDetailScreen` overflow regression test) |
| **Flutter Web Release Build** | `flutter build web --release` | **PASS** — `√ Built build\web` (Wasm dry run succeeded) |
| **Live Chrome Web Walkthrough** | `http://127.0.0.1:8787/#/expense` (`1440×900`) | **PASS** — **0** console errors; verified 2-pane Expense Dashboard (`SPENDING OVERVIEW · SGD`, `CATEGORY BREAKDOWN` donut, `DAILY SPEND` bar chart, `GROUP SETTLEMENT`, `Log Expense` 2-decimal keypad modal, zero `"Ledger"` copy) |
| **Android APK Compilation** | `flutter build apk --debug` | **PASS** — `√ Built build\app\outputs\flutter-apk\app-debug.apk` |

## 5. How to Preview & Test Phase 3
- **Instant Web Preview:** Open **http://localhost:8787** in Chrome → sign in with your `planora-456d0` account (or try Offline Demo Mode) → open **Expense** to test the 2-pane `fl_chart` dashboard, `+ Log Expense` 2-decimal keypad + multi-currency FX conversion, Group/Private visibility, and **Invite** 24-hour links.
- **Real-Time Multi-Device Collaboration Test:**
  1. Start the backend (`cd C:\Users\xinxi\planora\backend && npm run dev`).
  2. Sign into Account A on Chrome Web → open a trip → click **Invite** → copy the 24-hour link.
  3. Sign into Account B on Android Emulator (or an Incognito browser window) → open the `/#/invite/<token>` link → Account B joins atomically, and any expense or stop logged by either user syncs live in `<500ms` (while `Private` expenses stay strictly hidden from the other user!).

## 6. Known Limitations & Next Steps (Phase 4 — After `"OK"`)
- **Known Limitations:** Receipt photo uploads (Cloudinary signed uploads), multimodal Receipt OCR (`AI Log`), Photo Menu Translator, Parse Link, Itinerary Judge, and the 6-step `Travel Taste` onboarding wizard are intentionally slated for **Phase 4**.
- **Next Phase (Phase 4 — Advanced AI, Vision Tools & Personalization):**
  - 6-step `Travel Taste` onboarding wizard wired into Profile & Ask AI prompts.
  - Cloudinary signed upload endpoint (`/api/v1/media/sign-upload`) + Gemini Vision `AI Log` receipt OCR (`/api/v1/ai/scan-receipt`) and `Photo Translate` (`/api/v1/ai/translate-photo`).
  - `Parse Link` (`/api/v1/ai/parse-link`) and `Itinerary Judge` (`/api/v1/ai/judge-route`).
