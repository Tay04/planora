# Phase 4.3 — Receipt OCR (AI Log), Photo Translate, Parse Link & Itinerary Judge UI

## 1. Feature Overview

Connects all 4 Phase 4 Advanced AI & Vision tools to Flutter UI across Android, iOS, and Flutter Web with zero Windows C++ symlink plugin issues and full Offline Demo Mode parity:

1. **Receipt OCR Scanner (`AI Log` + Cloudinary Signed Upload)**: Accessible from both `ExpenseScreen`'s **AI Log** dialog and `LogExpenseModal`'s receipt photo button (`log-expense-scan-receipt-btn`). Uploads receipts via signed Cloudinary parameters when live, extracts `{ merchant, amountMinor, currency, category, items, confidence }` via Gemini Vision, and prefills `LogExpenseModal` for review before saving.
2. **Photo Translate (Menus & Signs)**: Accessible from `AskAiScreen`'s top bar (`ask-ai-photo-translate-btn`). Translates foreign menus and street signs into clear English cards with dietary/allergy notes and a local cultural tip.
3. **Parse Travel Link / Notes**: Accessible from both `AskAiScreen` (`ask-ai-parse-link-btn`) and `TripDetailScreen` Overview (`trip-parse-link-btn`). Extracts places from a public URL or pasted itinerary text, verifies coordinates via proximity-biased Geoapify, and imports checked stops directly into the selected trip.
4. **Itinerary Judge Scorecard**: Accessible from `TripDetailScreen` Overview (`trip-judge-route-btn`). Computes objective route metrics (`STOPS`, `AVG / DAY`, `ROUTE KM`), live 7-day rain alerts, `0–100` score, strengths, day-level improvement cards, and a 1-tap **"Optimize with AI"** handoff into Ask AI linked to the current trip.

---

## 2. Files Created / Modified

| File | Purpose |
|---|---|
| `pubspec.yaml` | Added direct `web: ^1.1.0` dependency for typed Flutter Web file input interop. |
| `lib/core/utils/planora_image_picker.dart`, `planora_image_picker_web.dart`, `planora_image_picker_io.dart` | Cross-platform image picker using `package:web` (`<input type="file" accept="image/*">`) on Flutter Web and lightweight `MethodChannel('planora/media_picker')` on Android/iOS (plus deterministic sample images for Offline Demo Mode). |
| `android/app/src/main/kotlin/com/example/planora/MainActivity.kt` | Implemented native Android `Intent.ACTION_GET_CONTENT` photo picker returning image bytes & MIME type (<= 5 MB) over `planora/media_picker`. |
| `lib/features/ask_ai/data/phase4_tools_repository.dart` | Created `Phase4ToolsRepository`, `LivePhase4ToolsRepository` (Cloudinary signed multipart upload + 4 BFF endpoints), and `OfflineDemoPhase4ToolsRepository`. |
| `lib/app/app_providers.dart` | Registered `phase4ToolsRepositoryProvider` switching cleanly between Live BFF and Offline Demo Mode. |
| `lib/features/ask_ai/presentation/widgets/phase4_ai_modals.dart` | Built `showReceiptScannerDialog`, `showPhotoTranslateDialog`, `showParseLinkDialog`, and `showItineraryJudgeDialog` in Planora's A+B+D Design System. |
| `lib/features/expense_tracker/presentation/widgets/log_expense_modal.dart` | Wired `log-expense-scan-receipt-btn` to `showReceiptScannerDialog`, replacing the Phase 4 placeholder SnackBar and attaching `receiptUrl` to saved `ExpenseItem`s. |
| `lib/features/expense_tracker/presentation/expense_screen.dart` | Added `"Scan Receipt Photo (OCR)"` inside `_openAiQuickLogDialog` and passed `initialReceiptUrl` into `LogExpenseModal`. |
| `lib/features/ask_ai/presentation/ask_ai_screen.dart` | Added compact **Translate** and **Parse Link** buttons in the Ask AI header. |
| `lib/features/itinerary/presentation/trip_detail_screen.dart` | Added responsive `Wrap` **Parse Link** and **Judge Route** buttons to `ITINERARY OVERVIEW` with `"Optimize with AI"` handoff. |

---

## 3. Issues Caught & Fixed During Testing

1. **Narrow `300px` `TripDetailScreen` RenderFlex overflow**: Replaced the Overview header `Row` with a nested responsive `Wrap` so `ITINERARY OVERVIEW`, `Parse Link`, and `Judge Route` wrap cleanly on narrow viewports.
2. **`ParseLinkDialog` long trip title overflow (`110px`)**: Added `isExpanded: true` to `DropdownButtonFormField<String>` and responsive `Wrap`/`Flexible` wrappers in the Photo Translate and Judge dialogs.

---

## 4. Testing Results

- Verified in `test/widget_test.dart` (`Phase 4 flow: 6-step Travel Taste wizard, Receipt OCR AI Log, Photo Translate, Parse Link & Itinerary Judge`) alongside all 32 prior tests (**33/33 passed**, zero RenderFlex overflows, zero analyzer issues).

---

## 5. Known Limitations

- iOS native photo picking over `planora/media_picker` requires adding a ~25-line `PHPickerViewController` handler in `ios/Runner/AppDelegate.swift` when verifying on macOS/Xcode; Flutter Web and Android native photo pickers work immediately.
