# Ask AI — Smart Currency Detection & Budget Conversion

## 1. Problem Identification
The earlier implementation defaulted every budget currency to `'SGD'` regardless of destination, had no real exchange rate service, and relied on raw LLM estimates without converting consistently between the user's budget currency, USD, and destination local currency.

## 2. Root Cause Analysis
`aiChatRequestSchema` hardcoded `currency.default('SGD')` and `orchestrator.ts` did not integrate an Exchange Rate API or destination-to-currency resolver.

## 3. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `backend/src/services/currency/fxService.ts` | Created | `CurrencyExchangeService` with 24h LRU cache, ExchangeRate-API ↔ Frankfurter automatic failover, `SUPPORTED_CURRENCIES` ISO 4217 table, `KNOWN_CITIES` & `detectCurrencyFromCountry()`, and consistent `ExchangeRateSnapshot` math. |
| `backend/src/services/ai/planningEngine.ts` | Created | Distinguishes `USER_EXPLICIT` (e.g. `"RM3,000"` → MYR), `DESTINATION_INFERRED` (bare `"100,000"` in Tokyo → JPY), and `AMBIGUOUS_PENDING` (bare `"$"` asks user to confirm currency); re-infers on destination change only if not explicitly specified. |
| `backend/src/services/ai/orchestrator.ts` | Modified | Converts user budget → USD for AI planning, enforces budget realism guard (`>= US$10/person/day`), and converts every stop's `estimatedCostUsd` → destination currency + original user budget currency using one locked `ExchangeRateSnapshot`. |
| `backend/src/tests/fx.test.ts` | Created | Unit tests verifying 24h caching, MYR → USD → JPY snapshot math, Frankfurter failover, and HTTP `503 FX_UNAVAILABLE` pause when all FX sources fail. |

## 4. Currency Conversion Workflow
```mermaid
flowchart LR
    B["User Budget (e.g. RM 3,000 / person)"] --> FX["CurrencyExchangeService (24h Cache: ExchangeRate-API <-> Frankfurter)"]
    FX --> Snap["Single Locked ExchangeRateSnapshot"]
    Snap --> USD["Normalize to USD Budget -> Pass to Gemini / Groq"]
    USD --> Stops["AI Returns Realistic Stop Costs in USD"]
    Stops --> Dest["Convert Each Stop -> Destination Currency (JPY)"]
    Stops --> Sum["Compute Total & Remaining in User Currency (MYR) + Save Rate Timestamp"]
```

## 5. Error Handling & Realism Rules
- The LLM is **never** allowed to invent exchange rates.
- If ExchangeRate-API fails, `CurrencyExchangeService` automatically falls over to Frankfurter (free, unlimited, no key), then to a previously verified in-memory cache if available.
- If no reliable exchange rate is available at all, itinerary generation pauses cleanly with `HTTP 503 (FX_UNAVAILABLE)` and notifies the user.
- If the normalized USD budget is unrealistically low (`< US$10/person/day`), generation pauses and asks the user to adjust their budget instead of fabricating fake $1 costs.

## 6. Testing Results
- `backend/src/tests/fx.test.ts`: **3/3 passed**.
- `backend/src/tests/ai.test.ts`: Verified MYR → USD → JPY deterministic conversion (`$40 USD` → `JPY 6,000` & `MYR 180`), `isEstimate: true`, and `HTTP 503 FX_UNAVAILABLE` pause on FX outage.

## 7. Known Limitations
- Multi-currency historical settlement rates for logged expenses will be extended in Phase 3 (`Expense Tracker`).
