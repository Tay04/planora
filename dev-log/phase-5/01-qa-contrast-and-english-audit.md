# Phase 5.1 — QA Audit: WCAG 2.1 AA Contrast, English-Only UI, Emoji Check & Offline Demo Polish

## 1. Audit Overview

Performed a comprehensive automated and visual quality audit across `C:\Users\xinxi\planora\lib` prior to Capstone defense:

- **English-Only UI Verification**: Confirmed `0` untranslated CJK labels in any UI widget (`3` intentional Japanese original dish strings exist solely inside the Offline Demo Photo Menu Translator sample, paired directly with English translations).
- **Zero-Emoji Icon Audit**: Confirmed `0` emoji characters used anywhere in `lib/`; 100% of icons use unified Lucide vector icons (`lucide_icons_flutter`).
- **Terminology Consistency**: Confirmed `0` occurrences of `"Ledger"` or `"Expense Ledger"` in user-facing UI strings (`"Expense"` standardized throughout).
- **WCAG 2.1 AA Contrast Audit**: Audited all 15 foreground/background pairs in `PlanoraColors` programmatically. Caught 3 subtle text-ink pairs marginally below `4.50:1` (`inkMuted` on canvas `4.46:1`, `accentInk` on `accentSoft` `3.99:1`, `danger` on `dangerSoft` `4.32:1`) and calibrated them so **15/15 pairs now pass strict WCAG 2.1 AA (>= 4.90:1)**.

---

## 2. Files Modified

| File | Purpose |
|---|---|
| `lib/core/theme/planora_colors.dart` | Calibrated `inkMuted` (`#72655B`), `accentInk` (`#B3422B`), and `danger` (`#B8372B`) so every text-on-surface pair exceeds WCAG 2.1 AA (`4.5:1`) without altering brand fills (`#DF6A50`, `#FAF6F0`, `#FFFFFF`, `#F3ECE2`). |
| `lib/features/plan_hub/data/demo_fixtures.dart` | Enriched Offline Demo Mode with verified WGS-84 stops for `trip-klg-2026` (Klang, MYR) and `trip-kyoto-2026` (Kyoto, JPY) in addition to `trip-sg-2026` (Singapore, SGD). |
| `lib/features/expense_tracker/data/expense_repository.dart` | Added 2 matching MYR expenses totaling `RM 142.00` to `trip-klg-2026` in `OfflineDemoExpenseRepository` so all 3 demo trips have consistent budget, spending, and multi-currency data in Airplane Mode. |

---

## 3. Verified WCAG 2.1 AA Contrast Ratios

| Token Pair | Hex Values | Verified Contrast | Status |
|---|---|---|---|
| `inkPrimary` on `canvas` | `#1F1916` on `#FAF6F0` | `16.13:1` | **AA PASS** |
| `inkPrimary` on `surface` | `#1F1916` on `#FFFFFF` | `17.37:1` | **AA PASS** |
| `inkSecondary` on `canvas` | `#5E534A` on `#FAF6F0` | `6.94:1` | **AA PASS** |
| `inkSecondary` on `surface` | `#5E534A` on `#FFFFFF` | `7.47:1` | **AA PASS** |
| `inkMuted` on `canvas` | `#72655B` on `#FAF6F0` | `5.23:1` | **AA PASS** |
| `inkMuted` on `surface` | `#72655B` on `#FFFFFF` | `5.63:1` | **AA PASS** |
| `accentInk` on `surface` | `#B3422B` on `#FFFFFF` | `5.63:1` | **AA PASS** |
| `accentInk` on `accentSoft` | `#B3422B` on `#FCECE7` | `4.90:1` | **AA PASS** |
| `sageInk` on `surface` | `#386549` on `#FFFFFF` | `6.72:1` | **AA PASS** |
| `sageInk` on `sageSoft` | `#386549` on `#EAF3ED` | `5.93:1` | **AA PASS** |
| `ochreInk` on `surface` | `#9A5A0F` on `#FFFFFF` | `5.46:1` | **AA PASS** |
| `ochreInk` on `ochreSoft` | `#9A5A0F` on `#FCF2E0` | `4.92:1` | **AA PASS** |
| `danger` on `surface` | `#B8372B` on `#FFFFFF` | `5.80:1` | **AA PASS** |
| `danger` on `dangerSoft` | `#B8372B` on `#FDECEB` | `5.08:1` | **AA PASS** |
| `ctaDarkInk` on `ctaDark` | `#FAF6F0` on `#221D1A` | `15.50:1` | **AA PASS** |
