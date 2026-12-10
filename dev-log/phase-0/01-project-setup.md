# Phase 0.1 — Environment Check & Non-Destructive Monorepo Setup

## 1. Feature Overview
Before writing any UI or backend code, we verified the local Windows development environment and organized `C:\Users\xinxi\planora` into a **Non-Destructive Monorepo**. Because `C:\Users\xinxi\planora` already held a fresh Flutter project (`pubspec.yaml`, `android/`, `ios/`, `web/`, `.idea/`), we preserved the existing Flutter root intact and added clean companion folders (`backend/`, `firebase/`, `docs/`, `dev-log/`).

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `.gitignore` | Modified (appended) | Prevents committing `.env` secrets, `backend/node_modules/`, build outputs, and Firebase service account JSON files. |
| `docs/README.md` | Created | Central index explaining the monorepo layout and linking to authoritative documentation. |
| `docs/design-system.md` | Created | Written specification of the confirmed Unified `A+B+D` Design System (colors, typography, spacing, radii, 6 component states, responsive breakpoints). |
| `firebase/firebase.json` | Created | Configures Firebase Hosting for Flutter Web (`../build/web`), Firestore rules/indexes, and local Firebase Emulators. |
| `firebase/firestore.rules` | Created | Baseline deny-by-default Firestore Security Rules with RBAC trip membership (`memberIds`) and private vs. group expense isolation. |
| `firebase/firestore.indexes.json` | Created | Composite index definitions for trips, stops (`dayIndex` + `orderRank`), and expenses (`visibility` + `spentAt`). |
| `dev-log/README.md` | Created | Master index and documentation standards for all development logs. |

## 3. Code Explanation
- **`.gitignore`**: Keeps all standard Flutter/Dart ignores untouched and appends strict rules for `.env`, `backend/.env`, `backend/node_modules/`, and `*serviceAccount*.json` while explicitly allowing `!.env.example` templates to be committed safely.
- **`firebase/firestore.rules`**: Defines two helper functions:
  - `isSignedIn()` checks that `request.auth != null`.
  - `isTripMember(tripData)` checks `request.auth.uid in tripData.memberIds`.
  - Expenses enforce privacy directly at the database layer: `resource.data.visibility == 'group' || resource.data.createdBy == request.auth.uid`.
  - Invites are locked (`allow read, write: if false;`) so only the trusted Express backend (via Firebase Admin SDK) can generate or redeem 24-hour invite links.

## 4. Implementation Logic
1. Verified installed SDKs and target devices on the Windows workstation:
   - **Flutter:** `3.44.0` (stable channel)
   - **Dart:** `3.12.0`
   - **Node.js:** `v24.20.0`, **npm:** `11.19.0`
   - **Detected Web Targets:** Google Chrome (`158.0.8127.108`), Microsoft Edge
   - **Detected Android Emulators:** `Pixel_10`, `Pixel_3a_Edited_API_30`
2. Preserved all existing Flutter root files and left `c:\university\SEM 8\Capstone Project 2\` untouched.
3. Added governance docs and Firebase rules/emulator configuration up front so Phase 1 can test Auth and Firestore locally with zero live quota usage.

## 5. Data Flow
```mermaid
flowchart LR
    Repo["C:/Users/xinxi/planora"] --> FlutterRoot["Flutter Root (lib/, android/, ios/, web/)"]
    Repo --> Backend["backend/ (Node.js + Express TS BFF)"]
    Repo --> FirebaseDir["firebase/ (Rules, Indexes, Emulators, Hosting)"]
    Repo --> DocsDir["docs/ & dev-log/ (Specs & Explanations)"]
```

## 6. Technical Decisions
- **Why keep Flutter at the root instead of moving it to `apps/mobile_flutter/`?** Moving `android/`, `ios/`, `web/`, and `.idea/` into a subfolder can break existing IDE project indexing and violates our non-destructive rule. Keeping Flutter at root with sibling `backend/` and `firebase/` folders is simpler, zero-risk, and standard for Flutter + Node full-stack repositories.
- **Why write `firestore.rules` in Phase 0?** Having deny-by-default rules and composite indexes checked into version control early prevents accidental insecure "test mode" deployments in Phase 1.

## 7. Dependencies
None installed in this step (SDK environment verification and configuration files only).

## 8. Error Handling & Security
- `invites/{tokenHash}` denies all direct client reads/writes so users cannot brute-force or tamper with invite limits.
- Secret files (`.env`, Firebase Admin SDK JSON keys) are explicitly ignored in `.gitignore` before any credentials are created.

## 9. Testing
- **Method:** Ran `flutter --version`, `node -v`, `npm -v`, `flutter devices`, and `flutter emulators`.
- **Expected Result:** Flutter 3.x, Node 22+, Chrome Web, and at least one Android Emulator available.
- **Actual Result:** Passed — Flutter `3.44.0` / Dart `3.12.0`, Node `v24.20.0`, Chrome Web ready, and 2 Android emulators (`Pixel_10`, `Pixel_3a_Edited_API_30`) detected.

## 10. Known Limitations
- Git is not yet initialized inside `C:\Users\xinxi\planora` (`NO_GIT_REPO`); you can run `git init` whenever you are ready to track commits or connect GitHub.
- Firebase project credentials (`firebase_options.dart`) are intentionally deferred to Phase 1 so Phase 0 builds cleanly offline without external cloud setup.
