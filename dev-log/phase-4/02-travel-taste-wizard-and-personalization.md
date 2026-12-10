# Phase 4.2 — 6-Step Travel Taste Onboarding Wizard & Profile Personalization

## 1. Feature Overview

Implements the 6-step **Travel Taste** onboarding & personalization wizard (`/profile/travel-taste`) and wires live **Travel Stories** metrics into `ProfileScreen`, replacing the Phase 1 `"WIZARD IN PHASE 4"` placeholder. Every saved preference updates Firestore `users/{uid}.travelTaste` and is automatically injected into Ask AI prompts (`AskAiScreen` -> Express BFF -> Gemini / Groq).

---

## 2. Files Created / Modified

| File | Purpose |
|---|---|
| `lib/features/profile/presentation/travel_taste_wizard_screen.dart` | Created responsive 6-step `TravelTasteWizardScreen` (`Companions`, `Core Interests`, `Delightful Surprises`, `Things to Avoid`, `Special Needs & Dietary`, and `Review & AI Personalization Preview`) with `PlanoraSegmentedBar`, Lucide icons, and atomic Firestore save. |
| `lib/features/profile/presentation/profile_screen.dart` | Made the `Travel Taste` card tappable (`profile-travel-taste-card`) opening `/profile/travel-taste`, replaced `"WIZARD IN PHASE 4"` with `"6-STEP WIZARD"`, surfaced all 5 preference categories, and derived live `COUNTRIES` / `CITIES` / `STORIES` metrics from the user's real trips. |
| `lib/app/router.dart` | Registered `/profile/travel-taste` (`TravelTasteWizardScreen`) on the root Navigator. |

---

## 3. Code Explanation & Data Flow

1. `TravelTasteWizardScreen` hydrates initial selections once from `userProfileProvider.value?.travelTaste`.
2. Users step through Steps 1–5 toggling structured preference cards (multi-select) and jump back to edit any category directly from Step 6's review cards.
3. Pressing **Save Travel Taste** calls `profileRepositoryProvider.updateProfile(profile.copyWith(travelTaste: updatedTaste))`, writing `users/{uid}.travelTaste` in Firestore (or updating `OfflineDemoProfileRepository` in Demo Mode).
4. `AskAiScreen` watches `userProfileProvider` and sends `travelTaste.toMap()` on every `/api/v1/ai/chat` and `/api/v1/ai/chat/stream` call, personalizing destination dining, pacing, and daily stop selection automatically.

---

## 4. Testing Results

- Verified via `flutter analyze` (`No issues found!`) and end-to-end widget test `Phase 4 flow: 6-step Travel Taste wizard...` in `test/widget_test.dart` (toggling `Partner / Couple` on Step 1 and `Halal-Friendly` on Step 5, verifying Step 6 `AI PERSONALIZATION ACTIVE`, saving, and confirming `PARTNER / COUPLE` persists on `ProfileScreen`).

---

## 5. Known Limitations

- Custom free-text travel taste tags beyond the curated options are currently captured as `additionalPreferences` inside Ask AI conversations rather than custom chips in the wizard.
