# Planora — Unified Design System (`A + B + D`)

**Visual Identity:** *Warm Architectural Utility*
- **Structure (Design A):** Disciplined telemetry hierarchy, left-aligned monospace timestamp rails, 12-segment progress strips, crisp `16px / 12px / 6px` radii, hairline borders, and a docked 4-tab bottom utility bar on compact mobile.
- **Color Palette (Design B):** Warm linen canvas, pure paper cards, deep espresso ink, terracotta coral primary accent, botanical sage positive accent, and warm stone hairlines.
- **Typography (Design D):** `Space Grotesk` (display & key figures) + `Inter` (body & UI copy) + `JetBrains Mono` (kickers, timestamps, tabular metadata).
- **Mandatory Rules:** English Only · Unified Vector SVG/Lucide Icons (Zero Emojis) · WCAG AA Contrast.

---

## 1. Color Palette Tokens (`PlanoraColors`)

| Token | Hex | Role & Contrast Notes |
| :--- | :--- | :--- |
| `canvas` | `#FAF6F0` | Primary app background (warm linen) |
| `surface` | `#FFFFFF` | Primary cards, sheets, dialogs, desktop sidebar |
| `surfaceSecondary` | `#F3ECE2` | Recessed inputs, segmented tracks, inactive chips |
| `surfaceTertiary` | `#E8DED0` | Pressed fills, progress track backgrounds |
| `border` | `#E7DDD0` | Default `1px` card & divider hairline |
| `borderStrong` | `#D5C6B4` | Focused outlines, dashed transit connectors |
| `inkPrimary` | `#1F1916` | Primary headings & body ink (~16:1 on white) |
| `inkSecondary` | `#5E534A` | Descriptions & secondary labels (~7.2:1 on white) |
| `inkMuted` | `#7D7065` | Captions, hints, inactive nav (~4.7:1 AA on white) |
| `accent` | `#DF6A50` | Primary brand terracotta (fills, active icons, orbs) |
| `accentInk` | `#C45139` | Accessible terracotta for text & links (~4.8:1 AA) |
| `accentSoft` | `#FCECE7` | Active pills, weather alert surface, active nav fill |
| `accentBorder` | `#F0CABD` | Hairline border for tinted terracotta containers |
| `sage` | `#4A7C5D` | Positive budget bar, completed progress segments |
| `sageInk` | `#386549` | Accessible green text on soft sage (~5.6:1 AA) |
| `sageSoft` | `#EAF3ED` | `BOOKED` / `UPCOMING` / `ACTIVE` status pill fill |
| `lavender` | `#7660A0` | Lodging & editorial secondary accent |
| `lavenderSoft` | `#F2EEF8` | Soft lavender icon tile tint |
| `ochre` | `#C97A1E` | Weather rain icon & caution highlight |
| `ochreSoft` | `#FCF2E0` | Warning badge fill |
| `danger` | `#C64336` | Error validation, destructive confirmation |
| `dangerSoft` | `#FDECEB` | Error container fill |
| `ctaDark` | `#221D1A` | High-contrast primary espresso CTA button |
| `ctaDarkInk` | `#FAF6F0` | Warm cream text on dark espresso surfaces |

---

## 2. Typography Scale (`PlanoraTypography`)

| Style | Font Family | Size / Line Height | Weight | Letter Spacing | Usage |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `displayHero` | `Space Grotesk` | `36px / 1.05` | `700` | `-0.035em` | Day counter (`01`), large expense totals |
| `headlineLarge` | `Space Grotesk` | `22px / 1.2` | `700` | `-0.03em` | Page titles (`Profile`, `Multicultural Citywalk`) |
| `headlineMedium` | `Space Grotesk` | `18px / 1.25` | `700` | `-0.025em` | Brand title, modal titles, sheet headers |
| `titleMedium` | `Space Grotesk` | `16px / 1.3` | `700` | `-0.02em` | Trip card titles, stop names |
| `titleSmall` | `Space Grotesk` | `14px / 1.3` | `700` | `-0.015em` | Transaction titles, bento card headers |
| `bodyMedium` | `Inter` | `14px / 1.5` | `400` | `0` | Standard body paragraphs & chat replies |
| `bodySmall` | `Inter` | `12.5px / 1.48` | `400` | `0` | Stop descriptions, secondary helper text |
| `labelLarge` | `Space Grotesk` | `13.5px / 1.2` | `700` | `-0.01em` | Primary & secondary buttons |
| `monoKicker` | `JetBrains Mono` | `10.5px / 1.2` | `700` | `+0.08em` | Uppercase section headers (`MY TRIPS`, `DAY 01`) |
| `monoTag` | `JetBrains Mono` | `10px / 1.1` | `700` | `+0.06em` | Compact status badges (`BOOKED`, `NOW`, `DEMO`) |
| `monoData` | `JetBrains Mono` | `12px / 1.3` | `600` | `0` | Timestamps (`09:30`), tabular amounts, distances |

---

## 3. Spacing, Radii, Strokes & Elevation

- **Spacing Scale (`PlanoraSpacing`, 4dp grid):** `xxs=4`, `xs=8`, `sm=12`, `md=16`, `lg=20`, `xl=24`, `xxl=32`.
- **Page Horizontal Margin:** `16dp` (Mobile), `24dp` (Tablet), `28dp` (Desktop Web).
- **Border Radii (`PlanoraRadii`):** `tag=6`, `sm=10`, `md=12`, `card=16`, `sheet=22`, `pill=999`.
- **Strokes:** Default hairline `1.0dp` (`border`), emphasized interactive outline `1.5dp` (`borderStrong` or `accent`).
- **Elevation:** Flat-first with subtle warm ambient shadow (`Color(0x0B1F1916)`, blur `10`, offset `(0, 2)`) on cards; stronger warm lift (`Color(0x241F1916)`, blur `24`, offset `(0, 10)`) reserved for floating action bars and modal sheets.

---

## 4. Component States

All interactive Planora components support 6 explicit visual states:
1. **Default:** Clean fill + `1px` hairline border.
2. **Pressed:** Subtle scale/ink feedback (`InkWell` splash tinted with `accentSoft` or `surfaceTertiary`).
3. **Selected:** Soft terracotta wash (`accentSoft`), `accentBorder` outline, and `accentInk` foreground.
4. **Disabled:** `45%` opacity, non-interactive cursor/semantics, muted ink.
5. **Loading:** Inline `16px` stroke `CircularProgressIndicator` matching foreground color, preserving button width.
6. **Error:** `dangerSoft` tint, `1.5px` `danger` stroke, clear English corrective helper message.

---

## 5. Cross-Platform Responsive Breakpoints

| Breakpoint | Width | Navigation | Workspace Pattern |
| :--- | :--- | :--- | :--- |
| **Compact** | `< 600 dp` | Docked 4-tab bottom bar (`PLAN`, `EXPENSE`, `ASK AI`, `PROFILE`) | Single-column scroll + SafeArea |
| **Medium** | `600 – 1023 dp` | Left `NavigationRail` (`84dp`) | 2-column adaptive grids |
| **Expanded (Web/Desktop)** | `>= 1024 dp` | Fixed left sidebar (`248dp`) on warm paper `#FFFFFF` | Multi-pane master-detail & bento grids |
