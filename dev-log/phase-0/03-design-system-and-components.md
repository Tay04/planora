# Phase 0.3 — Unified Design System (`A + B + D`) & Reusable UI Components

## 1. Feature Overview
Translates the confirmed **Warm Architectural Utility** visual direction (**Structure A + Palette B + Typography D**) from our HTML prototype into reusable Flutter Design Tokens, a Material 3 `ThemeData`, and a modular UI component kit covering all 6 required interactive states (**Default, Pressed, Selected, Disabled, Loading, Error**) — using 100% English copy and unified Lucide vector icons (zero emojis).

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `lib/core/theme/planora_colors.dart` | Created | Immutable Palette B color constants calibrated for WCAG AA contrast. |
| `lib/core/theme/planora_tokens.dart` | Created | 4dp spacing scale, Structure A radii (`6/10/12/16/22/999`), hairline strokes, subtle warm shadows, and snappy motion durations. |
| `lib/core/theme/planora_typography.dart` | Created | Typography D scale pairing `Space Grotesk`, `Inter`, and `JetBrains Mono` with tabular numerals (`FontFeature.tabularFigures()`). |
| `lib/core/theme/planora_theme.dart` | Created | Global Material 3 `ThemeData` binding colors, typography, card borders, and input decoration states. |
| `lib/core/widgets/planora_card.dart` | Created | Reusable warm paper container with `1px` hairline border, subtle shadow, tap ripple, and selected terracotta outline. |
| `lib/core/widgets/planora_status_tag.dart` | Created | Compact `6dp` monospace uppercase badge (`coral`, `sage`, `neutral`, `ochre`, `danger`). |
| `lib/core/widgets/planora_segmented_bar.dart` | Created | Structure A 12-segment progress indicator (`sage` completed + `accent` active + parchment remaining). |
| `lib/core/widgets/planora_button.dart` | Created | Unified button supporting 5 variants (`primary`, `accent`, `softAccent`, `secondary`, `ghost`) and all 6 states. |
| `lib/core/widgets/planora_text_field.dart` | Created | Uppercase mono-labeled text field with focus stroke and accessible inline error state. |
| `lib/core/widgets/planora_section_header.dart` | Created | Uppercase `JetBrains Mono` section kicker with optional right-aligned action link. |
| `lib/core/widgets/planora_module_shell_card.dart` | Created | Honest Phase 0 placeholder card displaying upcoming feature modules without faking unbuilt data. |
| `lib/features/design_system/design_system_showcase_screen.dart` | Created | Interactive in-app showcase allowing live inspection of swatches, typography, button states, and input error toggling. |

## 3. Code Explanation
- **`PlanoraColors`**: Separates decorative fill colors (`accent = #DF6A50`, `sage = #4A7C5D`) from accessible text colors (`accentInk = #C45139`, `sageInk = #386549`) so small text labels on warm paper or tinted backgrounds pass WCAG AA (`>= 4.5:1`).
- **`PlanoraTypography`**: Applies `FontFeature.tabularFigures()` to `displayHero`, `monoKicker`, `monoTag`, and `monoData` so times (`09:30`), distances (`6.2 KM`), and expense amounts (`$348.50`) align cleanly in columns.
- **`PlanoraButton`**: Uses `Flexible` around its text label with `TextOverflow.ellipsis` so narrow mobile viewports or large system accessibility font scales never cause horizontal `RenderFlex` overflows. When `isLoading` is `true`, taps are disabled and a `15px` spinner renders inline without collapsing button height (`minHeight: 44dp` for touch accessibility).

## 4. Implementation Logic
1. Defined pure token classes (`planora_colors.dart`, `planora_tokens.dart`, `planora_typography.dart`) with zero widget coupling.
2. Wired tokens into `PlanoraTheme.light()` so standard Material widgets (`AppBar`, `Divider`, `TextField`, `Scaffold`) inherit our warm linen palette automatically.
3. Built focused, composable primitives under `lib/core/widgets/` that all feature modules (Phases 1–5) will reuse directly.
4. Built `DesignSystemShowcaseScreen` (`/design-system`) so every token and interactive state can be verified visually on Android and Chrome Web.

## 5. Data Flow
`PlanoraColors / PlanoraTokens / PlanoraTypography` → `PlanoraTheme.light()` → `MaterialApp.router` → Shared `Planora*` Widgets → Feature Screens (Android, iOS, Web).

## 6. Technical Decisions
- **Why `lucide_icons_flutter` instead of Material default icons or emojis?** Lucide provides crisp, uniform-stroke (`~1.85px`) vector icons matching our HTML preview across iOS, Android, and Web while strictly honoring the "no emojis as functional icons" rule.
- **Why wrap row labels in `Expanded` / `Flexible`?** During our first automated widget test pass, Flutter's wide Ahem test font exposed 8 tight `Row` layouts. Adding `Expanded`/`Flexible` and `Wrap` fixed all overflows permanently and makes the UI resilient to iOS/Android Dynamic Type scaling.

## 7. Dependencies
- `google_fonts ^8.2.1`
- `lucide_icons_flutter ^4.0.5`

## 8. Error Handling & Security
- `PlanoraTextField` renders `dangerSoft` fill (`#FDECEB`), `1.5dp` crimson stroke (`#C64336`), and explicit English helper copy whenever `errorText` is supplied.
- `PlanoraButton` prevents double-submission while `isLoading == true` by disabling `InkWell.onTap`.

## 9. Testing
- Verified visually and via automated widget tests in `test/widget_test.dart`:
  - Tested toggling `Selected`, `Loading`, and `Simulate Input Error` on `/design-system`.
  - Confirmed `Please enter at least 2 characters to search.` appears on error trigger with zero layout exceptions.

## 10. Known Limitations
- `google_fonts` downloads font files at runtime on first load when online. For Phase 5 offline polish, we can optionally bundle `.ttf` font files directly in `assets/fonts/` so Offline Demo Mode renders `Space Grotesk / Inter / JetBrains Mono` even on a brand-new offline device.
