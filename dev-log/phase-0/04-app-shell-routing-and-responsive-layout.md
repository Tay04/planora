# Phase 0.4 — App Shell, Riverpod State, GoRouter & Responsive Adaptive Layout

## 1. Feature Overview
Implements the cross-platform application shell that powers **Android, iOS, and Flutter Web** from a single codebase. Uses **Riverpod 3** for state management (including the independent **Offline Demo Mode** failsafe toggle), **GoRouter** (`StatefulShellRoute.indexedStack`) for URL-aware tab routing, and a 3-tier **Responsive Adaptive Scaffold** that transforms navigation and workspace grids automatically across Mobile, Tablet, and Desktop Web screens.

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `lib/core/responsive/planora_breakpoints.dart` | Created | Defines `PlanoraLayoutSize` (`compact < 600dp`, `medium 600–1023dp`, `expanded >= 1024dp`) and context helpers. |
| `lib/app/app_providers.dart` | Created | Riverpod 3 `OfflineDemoModeNotifier` (`offlineDemoModeProvider`) controlling the defense Offline Demo Mode flag. |
| `lib/core/responsive/planora_adaptive_scaffold.dart` | Created | Adaptive chrome: Docked 4-Tab Bottom Bar (Mobile), Left `NavigationRail` (Tablet), and Fixed `248dp` Sidebar (Web) + live Offline Demo banner. |
| `lib/app/router.dart` | Created | `GoRouter` provider with `/plan`, `/expense`, `/ask-ai`, `/profile`, and `/design-system` routes. |
| `lib/features/plan_hub/plan_shell_screen.dart` | Created | Adaptive Phase 0 Plan workspace (single-column mobile; bento telemetry split on desktop Web). |
| `lib/features/expense_tracker/ledger_shell_screen.dart` | Created | Adaptive Phase 0 Expense workspace (stacked mobile; 2-pane Transactions + Analytics split on Web). |
| `lib/features/ask_ai/ask_ai_shell_screen.dart` | Created | Adaptive Phase 0 Ask AI workspace (stacked mobile; History sidebar + Chat workspace on Web). |
| `lib/features/profile/profile_shell_screen.dart` | Created | Adaptive Phase 0 Profile screen with live **Offline Demo Mode** switch and Design System shortcut. |
| `lib/main.dart` | Modified | Replaced default Flutter counter app with `ProviderScope` + `PlanoraApp` (`MaterialApp.router`). |
| `web/index.html` | Modified | Updated page title, Apple Web App title, and English meta description to **Planora**. |

## 3. Code Explanation
- **Riverpod 3 `NotifierProvider` (`app_providers.dart`)**: Uses modern `Notifier<bool>` (`OfflineDemoModeNotifier`) instead of legacy `StateProvider`. Any widget watching `offlineDemoModeProvider` rebuilds immediately when toggled from either the Profile screen (Mobile) or Desktop Sidebar (Web).
- **`StatefulShellRoute.indexedStack` (`router.dart`)**: Preserves each primary tab's scroll position and nested navigation state when users switch between `Plan`, `Expense`, `Ask AI`, and `Profile`, while keeping browser URLs synced on Flutter Web (`/plan`, `/expense`, `/ask-ai`, `/profile`).
- **`PlanoraAdaptiveScaffold`**:
  - **Compact (`< 600dp`)**: Renders `_DockedBottomBar` wrapped in `SafeArea(top: false)` for Android gesture bars & iOS Home Indicators, matching Structure A's 4-tab bar.
  - **Medium (`600–1023dp`)**: Renders `_TabletNavRail` (`84dp`) beside a `1dp` vertical divider.
  - **Expanded (`>= 1024dp`)**: Renders `_DesktopSidebar` (`248dp`) with workspace navigation, a direct `Design System` link, and an inline `Offline Demo Mode` card so large desktop/projector screens utilize horizontal space properly.

## 4. Implementation Logic
1. `main()` wraps `PlanoraApp` in `ProviderScope`.
2. `PlanoraApp` watches `planoraRouterProvider` and applies `PlanoraTheme.light()`.
3. `PlanoraAdaptiveScaffold` reads `MediaQuery.sizeOf(context).width` via `context.layoutSize` and renders the matching navigation chrome + optional `_OfflineDemoBanner`.
4. Each shell screen checks `context.isExpanded` / `context.layoutSize` to switch cleanly between single-column mobile stacks and multi-column desktop panes (constrained to `maxWidth: 1120dp` for comfortable reading).

## 5. Data Flow
```mermaid
flowchart TD
    Provider["Riverpod ProviderScope"] --> Router["planoraRouterProvider (GoRouter)"]
    Provider --> Demo["offlineDemoModeProvider (bool)"]
    Router --> Shell["PlanoraAdaptiveScaffold"]
    Demo --> Shell
    Shell -->|"< 600dp"| Mobile["Docked 4-Tab Bottom Bar"]
    Shell -->|"600-1023dp"| Tablet["Left NavigationRail (84dp)"]
    Shell -->|">= 1024dp"| Web["Fixed Left Sidebar (248dp)"]
    Shell --> Screens["Plan / Expense / Ask AI / Profile Shells"]
```

## 6. Technical Decisions
- **Why no fake trips/expenses in Phase 0 screens?** Following the rule against faking unimplemented features, Phase 0 screens honestly present their responsive workspace shells and roadmap badges (`PHASE 1`, `PHASE 2`, `PHASE 3`). Real live data begins in Phase 1, and dedicated Offline Demo fixtures will hydrate cleanly through the `offlineDemoModeProvider` repository switch.

## 7. Dependencies
- `flutter_riverpod ^3.5.0`
- `go_router ^18.2.0`
- `lucide_icons_flutter ^4.0.5`

## 8. Error Handling & Security
- Offline Demo Mode displays an unmistakable top warning banner (`OFFLINE DEMO MODE ACTIVE — Local fixtures only`) with a one-tap `EXIT` button so demo state can never be confused with live user data.

## 9. Testing
- Tested in `test/widget_test.dart` across three explicit viewports:
  - **Mobile (`393×852`)**: Verified 4-tab bottom bar, tab switching (`PLAN` → `EXPENSE` → `ASK AI` → `PROFILE`), toggling Offline Demo Mode, and navigating to `/design-system`.
  - **Tablet (`768×1024`)**: Verified `MEDIUM · 768DP` rail layout renders with zero exceptions.
  - **Desktop Web (`1440×900`)**: Verified `EXPANDED · 1440DP` sidebar and expanded workspace render with zero overflow.

## 10. Known Limitations
- Deep links such as `/invite/:token` and nested trip detail routes (`/plan/:tripId`) will be added in Phases 1 and 3 alongside Firestore data models.
