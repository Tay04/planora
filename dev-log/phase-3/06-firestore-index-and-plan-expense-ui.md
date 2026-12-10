# Phase 3.6 — Firestore `COLLECTION_CONTAINS` Index Fix, Plan & Expense Empty States, and Redesigned Expense UI

## 1. Feature Overview
Resolves the live Cloud Firestore `COLLECTION_CONTAINS` index error on `trips.memberIds`, ensures strict separation between **Loading**, **Error** (with `Retry`), and **Empty** states across Plan and Expense screens, implements the exact English Empty States for brand-new users with zero trips, and upgrades the **Expense Screen** & **Log Expense Modal** to match the uploaded UI design references (while keeping Planora's `A+B+D` Warm Architectural Utility design tokens, unified Lucide SVG icons, integer minor-unit math, `fl_chart` analytics, and real-time Firestore sync).

## 2. Root Cause Analysis — Firestore `COLLECTION_CONTAINS` Error
- **Observed Error:**
  `[cloud_firestore/failed-precondition] The query requires a COLLECTION_CONTAINS index for collection trips and field memberIds.`
- **Root Cause:** Running `npx -y firebase-tools@latest firestore:databases:get "(default)" --project planora-456d0` and `npx -y firebase-tools@latest firestore:indexes --project planora-456d0` revealed:
  - The database is **Cloud Firestore Standard Edition (`FIRESTORE_NATIVE`)** in `asia-southeast1`.
  - Standard Edition normally indexes `COLLECTION` `CONTAINS` automatically on every array field—**however**, an existing single-field index override (`fieldOverrides`) on collection `trips` / field `memberIds` only enabled `queryScope: "COLLECTION_GROUP"` (`arrayConfig: "CONTAINS"`), which **overrode and disabled** the default `queryScope: "COLLECTION"` `CONTAINS` single-field index!
  - Because `FirestoreTripRepository.watchTrips(uid)` and `watchTrashedTrips(uid)` execute `collection('trips').where('memberIds', arrayContains: uid)` (a **`COLLECTION`**-scope `array-contains` query), Firestore rejected every query with `failed-precondition`.
- **Fix Applied:** Added an explicit `fieldOverrides` entry for `trips.memberIds` in `firebase/firestore.indexes.json` restoring `COLLECTION` (`ASCENDING`, `DESCENDING`, `CONTAINS`) alongside `COLLECTION_GROUP` (`CONTAINS`), and deployed it live to `planora-456d0` via `npx -y firebase-tools@latest deploy --only firestore:indexes --project planora-456d0`.

## 3. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `firebase/firestore.indexes.json` | Modified | Added `fieldOverrides` for `trips.memberIds` explicitly enabling `COLLECTION` `CONTAINS`, `ASCENDING`, `DESCENDING`, and `COLLECTION_GROUP` `CONTAINS`. Deployed live to `planora-456d0`. |
| `lib/features/plan_hub/presentation/plan_screen.dart` | Modified | Added distinct Loading, Error (with `Retry`), and Empty states. Updated `_EmptyTripsHero` copy to `"No plans yet? Let Planora do the planning."`, `"Already have an itinerary? Let Planora help you refine it."`, and `"Enter Destination & Create Trip"` → `/plan/new`. |
| `lib/features/expense_tracker/domain/expense_models.dart` | Modified | Expanded `kExpenseCategories` to 8 categories (`Food`, `Transport`, `Stay`, `Shopping`, `Tickets`, `Activities`, `Pre-Trip`, `Other`) and added `kCurrencyNames` + `currencySymbolFor()`. |
| `lib/features/expense_tracker/presentation/expense_screen.dart` | Modified | Added distinct Loading, Error (`Retry`), and No-Trips Empty State (`"Every great journey starts with a plan."` / `"Create My First Trip"` → `/plan/new`). Implemented `"My Spending"` summary card, filter toggle, Zero-Expense Empty Card + `"Expense Tips"`, functional `"AI Log"` natural-language prefill dialog, and pinned mobile dual pill bar (`AI Log` + `Log Expense`). |
| `lib/features/expense_tracker/presentation/widgets/log_expense_modal.dart` | Modified | Redesigned into a two-view modal: (1) Main view with outlined currency/amount card, note input, 2×4 Lucide category grid, participant & date pills, and full 4×4 calculator keypad (`+`, `-`, `=`, `AC`, `DEL`); (2) Integrated `< Participants` sub-view with `Invite Members`, Split/Visibility selectors, live per-member share pills, and 1-tap `Payer` buttons. |
| `test/widget_test.dart` | Modified | Added dedicated tests verifying Plan & Expense Empty States (0 trips → `/plan/new`) and distinct Error States (`Retry` button, never conflated with Empty State). |

## 4. Code Explanation & Implementation Logic
```mermaid
flowchart TD
  A["tripsStreamProvider"] --> B{"AsyncValue state"}
  B -->|"loading"| C["Loading Spinner + Label"]
  B -->|"error"| D["Error Card + Retry (ref.invalidate)"]
  B -->|"data (empty)"| E["Empty State Card -> /plan/new"]
  B -->|"data (has trips)"| F["Active Trip Expense Hub"]
  F --> G["My Spending Summary Card + Filter Toggle"]
  F --> H{"tripExpensesProvider"}
  H -->|"0 expenses"| I["Log Your First Expense Card + Expense Tips"]
  H -->|"has expenses"| J["Expense List + fl_chart Analytics + Group Settlement"]
  F --> K["AI Log (Natural-Language Parser) -> LogExpenseModal"]
  F --> L["Log Expense -> 4x4 Keypad & Participants Sub-View"]
```

## 5. Technical Decisions
- **Why fix `trips.memberIds` via `fieldOverrides` in `firestore.indexes.json` instead of removing it manually?** Declaring the exact `COLLECTION` + `COLLECTION_GROUP` scopes in source-controlled `firestore.indexes.json` guarantees the fix is reproducible across environments and cannot regress on future `firebase deploy` runs.
- **Why make `AI Log` parse natural language locally before Phase 4 Receipt OCR?** Every visible button must have real functionality. `_parseNaturalExpense()` extracts amount, currency code/symbol, category keywords, and description immediately and opens `LogExpenseModal` prefilled for confirmation—ready to be extended with Gemini Vision Receipt OCR in Phase 4.

## 6. Dependencies
- Reuses existing packages (`flutter_riverpod`, `go_router`, `fl_chart`, `intl`, `lucide_icons_flutter`)—zero new dependencies added.

## 7. Error Handling & Security
- Query failures from Firestore always render a dedicated error state with a **`Retry`** action (`ref.invalidate(tripsStreamProvider)`) and never impersonate an empty account.
- Private expenses continue to be isolated via dual-query Firestore reads and excluded from group totals and Minimum-Cash-Flow settlement.

## 8. Verified Testing Results
| Check | Command / Scenario | Result |
| :--- | :--- | :--- |
| **Live Firestore Index Deploy** | `npx -y firebase-tools@latest deploy --only firestore:indexes --project planora-456d0` | **PASS** — Deployed cleanly to `(default)` |
| **Live Firestore Index Audit** | `npx -y firebase-tools@latest firestore:indexes --project planora-456d0` | **PASS** — Confirmed `trips.memberIds` includes `COLLECTION` `CONTAINS`, `ASCENDING`, `DESCENDING`, and `COLLECTION_GROUP` `CONTAINS` |
| **Flutter Static Analysis** | `flutter analyze` | **PASS** — `No issues found!` |
| **Flutter Unit & Widget Tests** | `flutter test` | **PASS** — **16/16** tests passed (including Plan/Expense Empty States & Error State separation) |
| **Flutter Web Release Build** | `flutter build web --release` | **PASS** — `√ Built build\web` (Wasm dry run succeeded) |

## 9. Known Limitations
- Receipt image attachment inside `LogExpenseModal` displays a Phase 4 notice until Cloudinary signed uploads and Gemini Vision OCR are implemented in Phase 4.
