# Planora Documentation Index

Single source of truth for **Planora** — an English-only, cross-platform AI travel planner built with **Flutter (Android, iOS, Flutter Web)**, **Riverpod**, **Node.js + Express (TypeScript BFF)**, and **Firebase**.

## Documents
- [Design System & Tokens](./design-system.md) — Unified `A+B+D` visual language (Structure A, Palette B, Typography D), tokens, component states, and responsive breakpoints.
- [Deployment & Capstone Defense Guide](./deployment-and-defense-guide.md) — Render BFF blueprint, Firebase Hosting deploy, Android Release APK, GitHub Actions iOS CI, and 8-minute Online/Offline defense rehearsal script.
- [Development Logs](../dev-log/README.md) — Module-by-module code explanations, architecture notes, and verified test results per phase.

## Monorepo Layout (Non-Destructive)
- `lib/`, `android/`, `ios/`, `web/`, `test/` — Single Flutter codebase (Android, iOS, Flutter Web).
- `backend/` — Thin Node.js + Express TypeScript BFF (AI orchestrator, Geoapify/Open-Meteo/FX proxy & cache, invite transactions).
- `firebase/` — Cloud Firestore Security Rules, composite indexes, and Firebase Hosting / Emulator config.
- `docs/` — Authoritative project specifications.
- `dev-log/` — Continuous Vibe Coding documentation & testing logs.
