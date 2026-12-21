# Planora Development Log & Code Documentation

This directory records every module built across **Phase 0 – Phase 5** using clear, plain-English explanations suitable for maintenance, Capstone report writing, and project defense.

## Documentation Structure
- **Phase 0 — Governance, Design System & App Shell**
  - [01-project-setup.md](./phase-0/01-project-setup.md) — Environment check, Non-Destructive Monorepo layout, `.gitignore`, Firebase starter rules, and `docs/design-system.md`.
  - [02-dependencies-and-backend-skeleton.md](./phase-0/02-dependencies-and-backend-skeleton.md) — Verified Flutter & Node.js packages, `.env.example`, Express 5 TypeScript BFF health endpoint & Vitest tests.
  - [03-design-system-and-components.md](./phase-0/03-design-system-and-components.md) — Unified `A+B+D` Design Tokens (`PlanoraTheme`) and reusable UI components with all 6 states.
  - [04-app-shell-routing-and-responsive-layout.md](./phase-0/04-app-shell-routing-and-responsive-layout.md) — Riverpod state setup, `Offline Demo Mode` toggle, `go_router` routes, and Mobile/Tablet/Web adaptive navigation.
  - [05-phase-0-summary-and-testing.md](./phase-0/05-phase-0-summary-and-testing.md) — Complete Phase 0 test results (Flutter analyze/test, Backend Vitest, Chrome Web, Android) & run instructions.
- **Phase 1 — Auth, Profile & Trip CRUD (Core MVP)**
  - [01-firebase-setup-and-models.md](./phase-1/01-firebase-setup-and-models.md) — Firebase bootstrap, Firestore domain models, fractional `orderRank`, and Offline Demo fixtures.
  - [02-authentication-and-route-guards.md](./phase-1/02-authentication-and-route-guards.md) — Email/Google Auth repositories, Auth screen, and GoRouter guards.
  - [03-trip-and-itinerary-crud.md](./phase-1/03-trip-and-itinerary-crud.md) — Plan Hub, Plan Overall, Plan Daily left-rail timeline, Add/Edit Stop, and Drag-to-Reorder.
  - [04-profile-trash-and-backend-jwt.md](./phase-1/04-profile-trash-and-backend-jwt.md) — Profile, Edit Profile, Plan Trash recovery, and Express Firebase Admin JWT middleware.
  - [05-phase-1-summary-and-testing.md](./phase-1/05-phase-1-summary-and-testing.md) — Complete Phase 1 test results, bug fixes, and preview/run instructions.
- **Phase 2 — Geoapify Maps, Open-Meteo Weather & Core Ask AI**
  - [01-geoapify-and-open-meteo-bff.md](./phase-2/01-geoapify-and-open-meteo-bff.md) — LRU TTL cache, Geoapify autocomplete/routing with Haversine failover, and Open-Meteo hourly rain alerts.
  - [02-ai-orchestrator-and-groq-fallback.md](./phase-2/02-ai-orchestrator-and-groq-fallback.md) — Gemini 2.5 Flash primary, Groq Llama 3.3 70B automatic fallback, Zod self-repair, Geoapify grounding, and `AI_MOCK_MODE`.
  - [03-flutter-map-weather-and-place-search.md](./phase-2/03-flutter-map-weather-and-place-search.md) — Interactive `flutter_map` (`PlanoraRouteMap`), Open-Meteo Weather Alert card, debounced Place Search, and native map deep-links.
  - [04-ask-ai-and-build-itinerary.md](./phase-2/04-ask-ai-and-build-itinerary.md) — Responsive Ask AI workspace, Conversations History Sidebar, Structured Route Card, and 1-tap `Build Itinerary`.
  - [05-phase-2-summary-and-testing.md](./phase-2/05-phase-2-summary-and-testing.md) — Complete Phase 2 test results, API key setup guide, and preview/run instructions.
  - [ask-ai-conversation-history-fix.md](./phase-2/ask-ai-conversation-history-fix.md) — Root cause analysis & UID-isolated Firestore conversation history fix (zero default Singapore).
  - [ask-ai-empty-state-and-quick-actions.md](./phase-2/ask-ai-empty-state-and-quick-actions.md) — Clean empty state (`"Where would you like to go?"`) and `"Plan My Trip"` non-sending input prefill.
  - [travel-planning-state.md](./phase-2/travel-planning-state.md) — Structured 22-field `TravelPlanningState` and 12-state conversation lifecycle.
  - [specific-dates-and-flexible-duration.md](./phase-2/specific-dates-and-flexible-duration.md) — Conditional Discriminated Union schemas, nullable `Trip` dates, and non-destructive `Set Dates` conversion.
  - [missing-information-validation.md](./phase-2/missing-information-validation.md) — Natural-language extraction, strict backend input validation, and inline UI selectors.
  - [smart-currency-conversion.md](./phase-2/smart-currency-conversion.md) — Destination currency detection, ExchangeRate-API ↔ Frankfurter 24h cache, and consistent FX snapshots.
  - [ai-conversation-motion.md](./phase-2/ai-conversation-motion.md) — Real NDJSON backend status streaming, animated indicators, Reduce Motion, and Cancel Generation.
  - [itinerary-generation-workflow.md](./phase-2/itinerary-generation-workflow.md) — Unified 20-step workflow shared across Gemini 2.5 Flash & Groq Llama 3.3 70B.
  - [ask-ai-testing-summary.md](./phase-2/ask-ai-testing-summary.md) — Verified test matrix across all 30+ Ask AI & Flexible Duration scenarios.
- **Phase 3 — Expense Tracker, Multi-Currency FX & Real-Time Collaboration**
  - [01-backend-fx-settlement-and-invites.md](./phase-3/01-backend-fx-settlement-and-invites.md) — 24h cached FX rates API, Minimum-Cash-Flow group settlement, and SHA-256 24-hour atomic invite links.
  - [02-flutter-expense-models-and-sync.md](./phase-3/02-flutter-expense-models-and-sync.md) — Integer minor-unit `ExpenseMath`, dual-query Firestore private/group sync, and Offline Demo fixtures.
  - [03-expense-ui-charts-and-invites.md](./phase-3/03-expense-ui-charts-and-invites.md) — Responsive Expense dashboard, `fl_chart` Donut & Bar charts, 2-decimal calculator keypad, and `/invite/:token` flow.
  - [04-phase-3-summary-and-testing.md](./phase-3/04-phase-3-summary-and-testing.md) — Complete Phase 3 test results, live browser verification, and run guide.
  - [05-new-trip-screen.md](./phase-3/05-new-trip-screen.md) — Standalone New Trip Screen (`/plan/new`) with progressive destination search, Specific Dates calendar, Flexible Days 1–30 wheel, and Plan with AI handoff.
  - [06-firestore-index-and-plan-expense-ui.md](./phase-3/06-firestore-index-and-plan-expense-ui.md) — Live Firestore `COLLECTION_CONTAINS` index fix, Plan/Expense Empty & Error states, and redesigned Expense Screen + Log Expense keypad/participants modal.
  - [07-sticky-headers-budget-currency-and-trip-edit.md](./phase-3/07-sticky-headers-budget-currency-and-trip-edit.md) — Sticky screen headers, Expense newest-first vertical Trip Selector, accurate per-trip currency symbols, Overview card order, and Edit Trip Title sync.
  - [08-record-book-settings-and-overall-spending.md](./phase-3/08-record-book-settings-and-overall-spending.md) — Standalone Record Book Settings (per-user Privacy Toggle & Firestore Rules + Invite Friends) and Overall Spending analytics screen.
  - [09-unified-expense-and-existing-trip-ai.md](./phase-3/09-unified-expense-and-existing-trip-ai.md) — Unified Mobile/Web Expense workflow, Group Recorded empty state, Plan Screen cleanup, and AI assistance for existing Trip Plans with 2-part confirmation options.
  - [10-expense-trip-switch-fix-and-plan-cleanup.md](./phase-3/10-expense-trip-switch-fix-and-plan-cleanup.md) — Root-cause fix for Expense Screen trip-switching lifecycle assertion (`_ElementLifecycle.inactive`) & white screen, stream listener hardening, and Plan Screen `"Create"` button removal.
  - [11-trip-budget-zero-default-and-editing.md](./phase-3/11-trip-budget-zero-default-and-editing.md) — Zero default budget for blank manual trips, reusable Edit Trip Budget dialog with validation & atomic Firestore sync across Plan and Expense screens.
  - [12-location-navigation-fix.md](./phase-3/12-location-navigation-fix.md) — Cross-platform Location Navigation fix (Android `<queries>`, iOS schemes, verified coordinate priority, proximity-biased Geoapify grounding, and English error feedback).
  - [13-cross-platform-invite-deep-links.md](./phase-3/13-cross-platform-invite-deep-links.md) — Unified single-URL invite deep linking (`planora-456d0.web.app/invite/:token`) for Android App Links, iOS Universal Links, custom `planora://` scheme, Flutter Web `PathUrlStrategy`, and pending-invite auth preservation.
- **Phase 4 — Advanced AI, Vision Tools & Personalization**
  - [01-backend-vision-media-and-ai-tools.md](./phase-4/01-backend-vision-media-and-ai-tools.md) — Express BFF Cloudinary SHA-1 signed uploads, Gemini Vision Receipt OCR & Photo Translate, SSRF-safe Parse Link with Geoapify grounding, and Itinerary Judge.
  - [02-travel-taste-wizard-and-personalization.md](./phase-4/02-travel-taste-wizard-and-personalization.md) — 6-step Travel Taste onboarding wizard (`/profile/travel-taste`), Firestore persistence, Ask AI prompt hydration, and live Travel Stories metrics.
  - [03-vision-tools-parse-link-and-judge.md](./phase-4/03-vision-tools-parse-link-and-judge.md) — Cross-platform `PlanoraImagePicker` (Web + Android), Receipt OCR (`AI Log`), Photo Translate, Parse Link, and Itinerary Judge UI modals.
  - [04-phase-4-summary-and-testing.md](./phase-4/04-phase-4-summary-and-testing.md) — Complete Phase 4 verification results (37 backend tests + 33 Flutter tests + Web release build) and preview guide.
  - [05-invite-back-button-fix.md](./phase-4/05-invite-back-button-fix.md) — Root-cause fix for unresponsive Back button after joining a collaborative trip via Invite Link (safe `canPop()` fallback to `/plan`, `PopScope` system-back support, and immediate `tripsStreamProvider` refresh).
- **Phase 5 — QA, Deployment & Defense Rehearsal**
  - [01-qa-contrast-and-english-audit.md](./phase-5/01-qa-contrast-and-english-audit.md) — Automated English-only, zero-emoji, zero-Ledger, and WCAG 2.1 AA contrast audit (`15/15` pairs >= `4.90:1`) plus Offline Demo Mode multi-currency fixture polish.
  - [02-deployment-ci-and-android-apk.md](./phase-5/02-deployment-ci-and-android-apk.md) — Render BFF blueprint (`render.yaml`), GitHub Actions multi-OS CI (including macOS iOS `--no-codesign`), Android Release APK (`62.3 MB`), and live Firebase Hosting deploy.
  - [03-phase-5-summary-and-defense-rehearsal.md](./phase-5/03-phase-5-summary-and-defense-rehearsal.md) — Final Phase 0–5 verification matrix and Capstone defense rehearsal checklist.
  - [04-remove-offline-demo-and-mock-mode.md](./phase-5/04-remove-offline-demo-and-mock-mode.md) — Complete removal of Offline Demo Mode & `AI_MOCK_MODE`, live-only Gemini -> Groq error/retry UX, and test verification.

## Documentation Rules
1. Written immediately after each module is built and verified.
2. Plain, clear English explaining **What**, **Why**, and **How**.
3. Zero real API keys, passwords, or secrets ever committed.
4. Only real, observed test outputs are recorded.
