# Phase 5 — Version History Details & Actor Identity, Viewer AI Card, Edit Profile & Plan Trash Full-Screen Redesign, Ask AI Save Fix, Travel Stories Year Filter, Auth Layout & Manual Split Currency

## Summary of Fixes & Enhancements

1. **Version History — Detailed Stop Summaries & True Actor Identity**
   - Added `resolveVersionActor(ref, trip)` in `lib/app/app_providers.dart` to always resolve the actual signed-in user's Firebase Auth UID, Display Name, Initials, and Profile Photo from `users/{uid}` (never defaulting to Trip Owner `trip.createdBy`).
   - Added `savedByPhotoUrl` on `TripVersionSnapshot` and `photoUrl` on `TripMember` (`lib/features/plan_hub/domain/trip_models.dart`), and updated `VersionHistoryScreen` to render the actor's Profile Photo with graceful initials fallback.
   - Strictly prevented different members' edits from merging into the same version (`latest.savedByUid.trim() == savedByUid.trim()`).
   - Upgraded Version History change summaries across `TripDetailScreen`, `ItineraryEditScreen`, `PlanSettingsScreen`, and `AskAiScreen` to include actual stop names, trip dates (`Trip.shortDayLabel`), old→new times, notes edits, moves, and per-day reorders (e.g., `Added 1 stop: Bank Negara to Dec 20.`, `Deleted 1 stop: Haji Lane from Sep 22.`, `Updated Petaling Street's time from 18:00–20:00 to 19:00–21:00.`).

2. **Viewer Permission on Plan Overview**
   - Updated `TripDetailScreen._buildOverviewBody` to hide the `Created with Planora AI` card and its trailing vertical spacing when the user has `Viewer` permission (`if (canEdit)`), keeping the layout intact for Owners and Editors.

3. **Full-Screen Edit Profile Redesign (`/profile/edit`)**
   - Created `lib/features/profile/presentation/edit_profile_screen.dart` and registered `/profile/edit` in `lib/app/router.dart`.
   - Replaced the old AlertDialog with a dedicated full-screen page featuring:
     - Sticky AppBar: Back (with unsaved changes confirmation) | `Edit Profile` | `Save` (removed Cancel button).
     - Centered circular Profile Photo upload via `PlanoraImagePicker` + Cloudinary (`avatars` folder) with instant local preview and cross-screen avatar propagation (`syncMemberProfileAcrossTrips`).
     - Display Name field with non-blank validation.
     - Home City tappable field opening a live Geoapify city search Bottom Sheet (`_HomeCitySearchSheet`) displaying `"City, Country"`.
     - Optional Gender toggle pills (`Male` / `Female` / unset).
     - Removed Handle input and Bio/Signature fields.
   - Added optional `photoUrl` and `gender` to `UserProfile` and `firebase/firestore.rules` (`isValidUser`).

4. **Full-Screen Plan Trash Redesign (`/profile/trash`)**
   - Created `lib/features/profile/presentation/plan_trash_screen.dart` and registered `/profile/trash` in `lib/app/router.dart`.
   - Displays Owner-owned trashed trips as cards with left circular multi-select Checkbox, trip title, travel dates, days/nights, stop count, and cover photo thumbnail (removed per-card Restore/Delete buttons).
   - Pinned responsive bottom bar with `Select All`, `Delete Permanently` (with irreversible confirmation dialog), and `Restore` — disabled when no trips are selected.

5. **Ask AI `Save to Plans` `[cloud_firestore/permission-denied]` Fix**
   - Root causes fixed:
     - Added strict field sanitization & length clamping in `Trip.toMap()`, `TripStop.toMap()`, and `FirestoreTripRepository.createTrip()` (normalizing `budgetType` to `PER_PERSON`/`TOTAL_GROUP`/`null`, ISO currency codes, `imageUrl` validation, and omitting null `coverPhotoUrl`).
     - Added atomic `TripRepository.batchAddStops` (single WriteBatch instead of 30 sequential calls) and made initial `recordAutoVersion` inside `createTrip` non-fatal.
     - Updated `firebase/firestore.rules` `isValidTrip` / `isValidStop` length limits (e.g., `imageUrl <= 2000`, `coverPhotoUrl <= 1500`) while keeping strict Owner/Member auth rules intact.
     - Added duplicate-click protection (`_savedTripIdByCardKey`) and friendly English error SnackBar with `Retry` action (preserving the generated itinerary card and never exposing raw Firebase errors).

6. **Travel Stories Dynamic Year Filter**
   - Replaced hardcoded `2026 RECAP` in `ProfileScreen` with dynamic year extraction (`Trip.travelYears`) strictly from active non-trashed trips' travel start/end dates (never creation dates).
   - Renders a year selector Dropdown (`2027 RECAP`, `2026 RECAP`, etc.) whenever multiple years exist, updating Countries, Cities, and Stories dynamically and counting cross-year trips once per spanned year.

7. **Sign In & Create Account Layout Optimization**
   - Removed vertical `Center` alignment in `AuthScreen`, pinning the Back button + Planora Logo right below `SafeArea` with an `Expanded` top-aligned `SingleChildScrollView` so both Sign In and Create Account share identical header positioning with zero excess top whitespace or keyboard overflow.

8. **Manual Split in Recording Currency (`LogExpenseModal`)**
   - Updated Manual Split inputs, displayed currency symbol, live validation, and error copy (`Manual shares must sum to SGD 50.00.`) to use the expense's active Recording Currency (`_currency`) rather than Settlement Currency.
   - Disables `Confirm` whenever shares are negative or do not sum to `_amountMinor`, reacts live to currency switching, and converts validated Recording Currency shares to Settlement Currency once with remainder-cent reconciliation so `sum(settledShares) == baseAmountMinor`.

## Verification Results

- `flutter analyze`: **0 issues found**.
- `flutter test`: **52/52 tests passed** (including 4 new end-to-end widget tests covering Version History details/actor identity & Viewer AI card hiding, Edit Profile/Plan Trash/Travel Stories dynamic year filter, Manual Split Recording Currency validation & FX reconciliation, and top-aligned Auth layout).

## Deployment Note

Deploy the updated Firestore Security Rules so the updated user profile fields (`photoUrl`, `gender`), stop `imageUrl` length cap, and Owner-only budget rules take effect live:

```bash
firebase deploy --only firestore:rules
```
