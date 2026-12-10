# Ask AI — Missing Information Detection & Intelligent Input Validation

## 1. Problem Identification
Previously, sending an incomplete prompt like `"I want to visit Tokyo"` or an invalid duration like `"35 days"` bypassed validation and triggered an immediate LLM call, producing hallucinated durations, budgets, or group sizes.

## 2. Root Cause Analysis
`AiOrchestrator` lacked a deterministic backend gate to extract natural-language inputs, validate ranges/types, detect missing required fields, and reject irrelevant replies before invoking Gemini or Groq.

## 3. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `backend/src/services/ai/planningEngine.ts` | Created | Full natural-language extraction, validation rules, priority missing-field queue, and irrelevant-answer protection. |
| `backend/src/tests/planningEngine.test.ts` | Created | Unit tests covering all positive & negative validation scenarios. |
| `lib/features/ask_ai/presentation/ask_ai_screen.dart` | Modified | Added interactive inline UI controls (`DATE_MODE_SELECTOR`, `_InlineDateRangePickerCard`, `_InlineFlexibleDurationCard`, `_InlineInterestChipsCard`, `BUDGET_TYPE_SELECTOR`, `CURRENCY_CONFIRM_SELECTOR`) while keeping free-text typing always available. |

## 4. Validation Rules Enforced in Code (Not Just Prompt)
| Field | Validation Rule |
| :--- | :--- |
| **Destination** | Recognized city & country (country-only like `"Japan"` asks `"Which city in Japan?"`); verified via Geoapify when configured. |
| **Date Mode** | `SPECIFIC_DATES` or `FLEXIBLE_DURATION`. |
| **Specific Dates** | `startDate >= today`, `endDate >= startDate`, `1 <= inclusiveDays <= 30`; same-day = 1 day; Start+Duration & End+Duration auto-computed. |
| **Flexible Duration** | Whole integer `1..30` (`"two weeks"` → 14; `"one month"` asks confirmation for 30 days; `0`, `-5`, `31`, `2.5` rejected). |
| **Group Size** | Whole integer `>= 1` (`"Solo"` → 1, `"Me and my boyfriend"` → 2, `"Me and 3 friends"` → 4, `"My family of 5"` → 5). |
| **Budget & Type** | Positive number `> 0` (`"10k"` → 10,000, `"1.5k"` → 1,500, `"RM3,000"` → MYR 3,000); negatives rejected; confirms `PER_PERSON` vs `TOTAL_GROUP` when `groupSize > 1`. |
| **Travel Interests** | At least 1 of the exact 5 fixed categories (`Culture`, `Food`, `Adventure`, `Nightlife`, `Relaxation`); extra preferences like `"Shopping"` saved to `additionalPreferences`. |

## 5. Irrelevant Answer Protection
When `currentQuestion` is awaiting a specific field (e.g., `groupSize`) and the user sends an unrelated word like `"Tomorrow"`, `planningEngine.ts` sets `generationStatus = 'INVALID_INPUT'`, refuses to mutate `planningState`, and re-asks the active question with clear examples.

## 6. Testing Results
- `backend/src/tests/planningEngine.test.ts` — **8/8 passed** verifying every single date, duration, group size, negative budget, single-turn extraction, irrelevant reply, and currency-change scenario.

## 7. Known Limitations
- Complex non-English city spellings rely on Geoapify's autocomplete API; English destination names work both online and offline.
