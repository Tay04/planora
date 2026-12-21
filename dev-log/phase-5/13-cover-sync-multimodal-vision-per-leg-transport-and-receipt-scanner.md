# Phase 5.13 — Trip Cover Photo Sync, Multimodal Vision AI, Per-Leg Transport Selector & Camera Receipt Scanner

## Summary of Changes

### 1. Trip Cover Photo Synchronization (Images 1–3)
- Created [planora_trip_cover_thumb.dart](file:///C:/Users/xinxi/planora/lib/core/widgets/planora_trip_cover_thumb.dart) (`PlanoraTripCoverThumb`) to display `trip.coverPhotoUrl` from the live Firestore `Trip` stream, falling back to `PlanoraAssets.tripThumbnailAsset` only when no cover is set or image loading fails.
- Wired `PlanoraTripCoverThumb` into both the Expense trip selector card and `_TripPickerList` (`Select Trip Plan` sheet/dialog) in [expense_screen.dart](file:///C:/Users/xinxi/planora/lib/features/expense_tracker/presentation/expense_screen.dart).

### 2. Parse Travel Link / Notes Draggable Bottom Sheet (Images 4 & 6)
- Converted `showParseLinkDialog` in [phase4_ai_modals.dart](file:///C:/Users/xinxi/planora/lib/features/ask_ai/presentation/widgets/phase4_ai_modals.dart) from an `AlertDialog` into a keyboard-safe `DraggableScrollableSheet` Bottom Sheet with a top Drag Handle, rounded top corners, scrollable body, and pinned `Add N Stops` CTA while preserving all URL/notes parsing and Geoapify grounding logic.

### 3. Native Camera Capture & Photo Review (`Retake` / `Use Photo`)
- Extended the `planora/media_picker` MethodChannel with `captureImage`:
  - **Android**: Added `CAMERA` permission, `FileProvider` (`android/app/src/main/res/xml/file_paths.xml`, `AndroidManifest.xml`), and runtime permission + `MediaStore.ACTION_IMAGE_CAPTURE` handling in [MainActivity.kt](file:///C:/Users/xinxi/planora/android/app/src/main/kotlin/com/example/planora/MainActivity.kt).
  - **iOS**: Added `NSCameraUsageDescription` & `NSPhotoLibraryUsageDescription` in `Info.plist`, plus `AVCaptureDevice` permission checks and `UIImagePickerController(.camera)` in [AppDelegate.swift](file:///C:/Users/xinxi/planora/ios/Runner/AppDelegate.swift).
  - **Flutter Web**: Throws `PlanoraCameraException(cameraUnavailable)` so camera flows cleanly fall back to file upload (`<input type="file" accept="image/*">`).
- Created [planora_camera_review_sheet.dart](file:///C:/Users/xinxi/planora/lib/core/widgets/planora_camera_review_sheet.dart) (`captureOrUploadPhotoWithReview`) providing camera capture on mobile, permission-denied English guidance with Photo Gallery fallback, Web upload fallback, and an interactive preview modal with **Retake** and **Use Photo**.

### 4. Ask AI Photo Translate & `+` Gallery Multimodal Chat (Images 5 & 7)
- **Backend**: Added `POST /api/v1/ai/vision-chat` (`visionChatRequestSchema` & `Phase4AiToolsService.analyzeImageChat`) in [phase4Tools.ts](file:///C:/Users/xinxi/planora/backend/src/services/ai/phase4Tools.ts) and [ai.routes.ts](file:///C:/Users/xinxi/planora/backend/src/routes/ai.routes.ts) using Gemini Vision (`inlineData`). Handles both translation prompts (language detection, layout/price preservation, honest blurry-text reporting) and general travel image inquiries (never forcing every image into translation).
- **Frontend**:
  - Updated [ask_ai_repository.dart](file:///C:/Users/xinxi/planora/lib/features/ask_ai/data/ask_ai_repository.dart) (`AiChatMessage.imageUrl` / `localImageBytes`) and [phase4_tools_repository.dart](file:///C:/Users/xinxi/planora/lib/features/ask_ai/data/phase4_tools_repository.dart) (`analyzeImageChat`).
  - Updated [ask_ai_screen.dart](file:///C:/Users/xinxi/planora/lib/features/ask_ai/presentation/ask_ai_screen.dart):
    - **Photo Translate** opens camera/upload -> `Retake` / `Use Photo` -> attaches image thumbnail to composer and pre-fills `"Translate all visible text in this image into English."` without auto-sending.
    - **`+` Attachment Button** on the left of Message Input opens **Photo Gallery**, attaches a preview thumbnail with an `X` remove button, and supports image-only, text-only, or image+text multimodal chat with live progress and retry support.

### 5. Per-Leg Transport Mode Selector (`Walk` / `Drive`) (Image 8)
- Made the stop-to-stop transit pill in [trip_detail_screen.dart](file:///C:/Users/xinxi/planora/lib/features/itinerary/presentation/trip_detail_screen.dart) interactive for Owners and Editors (strictly read-only for Viewers).
- Tapping a leg opens `_LegTransportModeSheet`, fetching live Walk and Drive routes between the two stops via the Geoapify Routing API (`geoWeatherRepositoryProvider.getDirections`), updating ONLY that leg's `transitToNext` in Firestore (`trips/{tripId}/stops/{stopId}`), recording a Version History entry, and refreshing [planora_route_map.dart](file:///C:/Users/xinxi/planora/lib/features/itinerary/presentation/widgets/planora_route_map.dart) with mixed per-leg route polylines.

### 6. Remove `AI Log` Button & Unify `Manual (N)` Copy (Images 9 & 11)
- Removed `AI Log` from both the mobile pinned bottom bar and desktop header in [expense_screen.dart](file:///C:/Users/xinxi/planora/lib/features/expense_tracker/presentation/expense_screen.dart), making `+ Log Expense` the full-width primary CTA on mobile.
- Updated `_participantsSummaryLabel()` in [log_expense_modal.dart](file:///C:/Users/xinxi/planora/lib/features/expense_tracker/presentation/widgets/log_expense_modal.dart) from `'Exact ($count)'` to `'Manual ($count)'` (preserving internal `ExpenseSplitMode.exact` / Firestore schema).

### 7. Log Expense Camera Receipt Scanner & Draggable Details Bottom Sheet (Image 10)
- Enhanced backend `scanReceipt` in [phase4Tools.ts](file:///C:/Users/xinxi/planora/backend/src/services/ai/phase4Tools.ts) to extract `merchant`, `dateYmd`, `currency`, `items`, `subtotalMinor`, `taxMinor`, `amountMinor`, `category`, and `notes` while keeping unrecognized fields empty/null instead of fabricating values.
- Rebuilt `showReceiptScannerDialog` in [phase4_ai_modals.dart](file:///C:/Users/xinxi/planora/lib/features/ask_ai/presentation/widgets/phase4_ai_modals.dart) to launch camera/upload -> `Retake` / `Use Photo` -> show `Analyzing receipt...` -> open a draggable **Receipt Details Bottom Sheet** with editable fields, trip-date-range warning (never auto-altering out-of-range dates), and an `Add to Expense` button that populates [log_expense_modal.dart](file:///C:/Users/xinxi/planora/lib/features/expense_tracker/presentation/widgets/log_expense_modal.dart) while preserving Payer/Split settings and requiring explicit `Save Expense`.

## Verification Results
- **Backend Typecheck & Tests**: `npm run typecheck && npm test` -> **0 errors, 9/9 files, 44/44 Vitest tests passed**.
- **Flutter Static Analysis**: `dart analyze` across all 15 modified/new Dart files -> **No issues found**.
- **Flutter Test Suite**: `flutter test` -> **67/67 tests passed**.
