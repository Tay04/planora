# SCAI SPARK Poster Content — Theme D (`S. NO. 201`)

**Project Title:** Planora: AI-Powered Personalized Travel Planning  
**Student:** Tay Zhao Xin | **Student ID:** 25026394 | **Programme:** BCS  
**Supervisor:** Dr Nor Hafizah Mohamed Halip  
**Template:** Official Theme D (`S. NO. 201`) — English Only

---

## 1. Template Compliance & Fixed Elements (Do NOT Modify)

Per the **SCAI SPARK Poster Presentation FAQs (Q3 & Q6)**, keep every locked Theme D template element untouched:
- **Top Header:** Sunway University logo, `S. NO. 201`, project title (`Planora: AI-Powered Personalized Travel Planning`), and 3D glass graphic.
- **Student Strip:** `Tay Zhao Xin | 25026394 | BCS`.
- **Bottom Footer:** 3D glass bar-chart graphic and both QR code blocks (`Project Evaluation — For examiner` and `Vote for the Best SPARK Project`).
- **Editable Zone 1 (Main Canvas):** The white area under `System Design & Architecture` (heading may be kept or adapted; diagrams, infographics, icons, screenshots, results, and sub-sections are encouraged).
- **Editable Zone 2 (`Project Description` Box):** **Plain text only**, **one single paragraph**, **maximum 200 words**.

---

## 2. Recommended Canva Layout Blueprint (Inside Editable Zone 1)

Mirror the clean, balanced academic visual hierarchy of the Poster Example (left visual focus + right concise text blocks, generous whitespace, navy `#1B365D` headings, yellow `#F2C94C` accents):

```text
+-----------------------------------------------------------------------+
|  [A] TOP 3-COLUMN SUMMARY STRIP (~22% of middle zone height)          |
|  [ Introduction / Background ] [ Problem / Motivation ] [ Objectives ]|
+-----------------------------------------------------------------------+
|  [B] CENTER 2-COLUMN SHOWCASE (~52% height — matches Poster Example)  |
|  +---------------------------------+ +------------------------------+ |
|  | System Design & Architecture    | | Key Features                 | |
|  | (3-Tier Architecture Diagram)   | | • Conversational Ask AI      | |
|  |                                 | | • Maps, Weather & Navigation | |
|  | Flutter <-> Express BFF <->     | | • Multimodal Vision Tools    | |
|  | Firebase & External APIs        | | • Expense & Collaboration    | |
|  +---------------------------------+ +------------------------------+ |
+-----------------------------------------------------------------------+
|  [C] BOTTOM PROGRESS & UI SHOWCASE (~26% height)                      |
|  [ Current Implementation & Verification ] | [ 3–4 Live UI Screens ]  |
+-----------------------------------------------------------------------+
```

---

## 3. Section-by-Section Ready-to-Paste Poster Content

### Section A1: Introduction / Background
Modern travellers increasingly plan independent trips rather than fixed tour packages, yet planning remains fragmented across search engines, social media, map apps, weather forecasts, and separate budgeting tools. Although generative AI can draft travel ideas quickly, generic prompts frequently produce unverified locations, ignore real-time constraints, and lack integrated budget or group collaboration workflows. **Planora** addresses this gap by combining conversational AI itinerary planning, grounded mapping and weather data, real-time companion collaboration, and multi-currency expense tracking inside a single cross-platform application.

### Section A2: Problem / Motivation
Preliminary survey findings from young-adult travellers (*N* = 11, ages 18–24) revealed clear workflow friction:
- **High Time Effort:** **90.9%** spend **≥ 5 hours** planning a single trip, and **36.4%** spend **over 20 hours**.
- **Tool Fragmentation:** **63.6%** rely on manual search/blogs and **63.6%** on social media; only **9.1%** use dedicated travel apps.
- **Key Pain Points:** Comparing prices and options (**36.4%**), verifying reliable information (**27.3%**), and managing scattered bookings (**18.2%**).
- **AI Demand vs. Trust Gap:** **72.8%** expressed strong interest in AI travel planning (4–5/5), yet cited inaccurate places, generic itineraries, and privacy concerns—requiring **grounded, editable, human-in-the-loop** AI planning.

### Section A3: Objectives
1. **Personalized AI Itinerary Generation:** Generate structured, tailored itineraries from destination, specific dates or flexible duration, group size, interests, travel preferences, and budget.
2. **Unified Planning & Budget Workspace:** Integrate interactive maps, route visualization, weather alerts, estimated costs, multi-currency expense tracking, and remaining-budget monitoring in one platform.
3. **Flexible Management & Collaboration:** Enable full human-in-the-loop itinerary editing, cross-platform trip sharing with companions, privacy-controlled personal spending, and shared group expense settlement.

---

### Section B1 (Left Column): System Design & Architecture

> **Visual Recommendation:** Place a clean 3-tier vector diagram here (matching the left column of the Poster Example). You can render the Mermaid diagram below or recreate its clean boxes and arrows directly in Canva using Theme D's navy (`#1B365D`), slate blue (`#3B6EA5`), soft ice-blue (`#EEF4FB`), and yellow (`#F2C94C`) accents.

```mermaid
flowchart TB
    subgraph Client["1. Cross-Platform Client (Flutter — Android · iOS · Web)"]
        UI["Unified Design System (Riverpod · GoRouter · Deep Links)"]
        Views["Plan & Map (flutter_map) | Ask AI Stream | Expense (fl_chart) | Vision Tools"]
    end

    subgraph BFF["2. Backend-for-Frontend (Node.js 22 · Express 5 · TypeScript)"]
        Sec["Firebase Admin JWT Auth · Rate Limiting · Helmet/CORS · SSRF Guard"]
        Core["AI Orchestrator (22-Field State · Zod Validation · NDJSON Stream)"]
        Services["TTL LRU Cache (24h Geo/FX · 3h Weather) · Settlement · Invite Tokens"]
    end

    subgraph Cloud["3. Cloud Data & External APIs"]
        FB["Firebase (Auth · Cloud Firestore · Security Rules · Hosting)"]
        AI["Google Gemini (Text + Vision OCR) -> Auto Groq Llama 3.3 70B Failover"]
        Ext["Geoapify (Places & Routes) · Open-Meteo (Weather) · FX APIs · Cloudinary"]
    end

    Client <-->|"HTTPS JSON / NDJSON Stream"| BFF
    Client <-->|"Real-Time Sync & Auth"| FB
    BFF <-->|"Admin SDK & Signed URLs"| FB
    BFF <-->|"Structured Prompts & Vision"| AI
    BFF <-->|"Grounded Places, Weather & FX"| Ext
```

**Architecture Caption (Place below diagram):**  
*Three-tier cross-platform architecture isolating API secrets and AI/data orchestration in a TypeScript BFF while synchronizing collaborative trips and expenses in real time via Cloud Firestore.*

---

### Section B2 (Right Column): Key Features

*(Formatted identically to the "How the system works" right-column style of the Poster Example)*

**Conversational Ask AI & Personalization**  
A 6-step Travel Taste profile and 22-field slot-filling state collect destination, specific dates or flexible duration (1–30 days), group size, interests, and budget with real-time NDJSON progress feedback. Powered by Gemini with automatic Groq failover and Zod schema validation.

**Interactive Maps, Weather & Navigation**  
AI stops are grounded with Geoapify coordinates and rendered on interactive `flutter_map` routes with Open-Meteo hourly rain alerts, drag-and-drop reordering, editable trip budgets, and verified-coordinate native map navigation.

**Multimodal Vision & AI Utilities**  
Supports Gemini Vision Receipt OCR (`AI Log`) with signed Cloudinary uploads, instant menu/sign photo translation, SSRF-safe travel link/note parsing, and an Itinerary Judge (`0–100` pacing, distance, and weather scorecard).

**Multi-Currency Expense & Collaboration**  
Integer minor-unit ledger with live exchange-rate conversion, category/daily analytics (`fl_chart`), per-user personal spending privacy controls, Minimum-Cash-Flow group settlement, and 24-hour cross-platform invite deep links (up to 10 members).

---

### Section C: Current Implementation & Verification Progress

**Verified Engineering Milestones (Phases 0–5 Completed):**
- **Automated Testing:** **37/37** Backend integration & unit tests passed (9 Vitest/Supertest suites); **33/33** Flutter unit & widget tests passed; **0** `tsc` and **0** `flutter analyze` errors.
- **Accessibility & UI Quality:** **15/15** UI color-contrast pairs verified **WCAG 2.1 AA (`≥ 4.90:1`)**; 100% unified SVG icons; English-only UI; live Gemini-to-Groq failover with user-friendly retry feedback.
- **Cross-Platform Builds & Deployment:** Live Flutter Web & deep-link manifests deployed on Firebase Hosting (`planora-456d0.web.app`); Android Release APK compiled (`62.3 MB`); GitHub Actions CI configured including macOS iOS build verification.

**Recommended Live UI Screenshots to Insert (3–4 compact phone/web frames):**
1. **Ask AI Workspace:** Conversational preference collection & structured itinerary card with streaming status.
2. **Plan Daily & Route Map:** Interactive `flutter_map` route pins, weather alert, and drag-and-drop stop timeline.
3. **Expense & Overall Spending:** Trip budget summary, `fl_chart` category/daily analytics, and settlement view.
4. **Vision & Personalization (Optional 4th frame):** Receipt OCR (`AI Log`) or Itinerary Judge (`0–100`) modal.

---

## 4. Editable Zone 2: `Project Description` (Ready to Paste)

> **Strict Check:** Plain text only · **1 single paragraph** · **174 words** (strictly within the 200-word limit).

Planning a trip often requires switching across search engines, social media, map tools, weather sites, and separate expense apps, making coordination fragmented and time-consuming. Planora is an AI-powered personalized travel planning application that unifies conversational itinerary generation, interactive mapping, real-time collaboration, and multi-currency expense management in one workspace. Built with a unified Flutter codebase for Android, iOS, and Web, backed by a TypeScript Express server and Firebase, Planora captures destination, specific dates or flexible duration, group size, interests, and budget through a structured dialogue powered by Google Gemini with automatic Groq failover. Generated itineraries are schema-validated and grounded with Geoapify coordinates, Open-Meteo weather forecasts, and live exchange rates, while remaining fully editable through drag-and-drop daily schedules. Users can also scan receipts with Gemini Vision OCR, translate menus, parse travel links, evaluate itinerary pacing, invite companions through cross-platform deep links, and split group expenses with privacy controls and minimum-cash-flow settlement. All core modules have been implemented and verified through automated backend and Flutter tests, accessibility contrast checks, an Android release build, and live web deployment.

---

## 5. SCAI SPARK Pre-Submission Checklist (Per FAQs Q8)

- [ ] Supervisor (**Dr Nor Hafizah Mohamed Halip**) has reviewed and approved the final poster design.
- [ ] Locked Theme D elements (logos, `S. NO. 201`, title, student bar, 3D accents, QR codes) are completely unchanged.
- [ ] `Project Description` fits cleanly inside the designated grey box as **one plain-text paragraph ≤ 200 words** (174 words).
- [ ] Canva file contains **only 1 single final poster page** (no draft or duplicate pages).
- [ ] All text, title (`Planora: AI-Powered Personalized Travel Planning`), and personal details (`Tay Zhao Xin | 25026394 | BCS`) are proofread.
- [ ] Compulsory **Poster Completion Form** submitted before the deadline.
