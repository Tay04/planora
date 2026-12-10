# Ask AI — Empty State & "Plan My Trip" Quick Action

## 1. Problem Identification
New users (or users clicking **New Conversation**) previously saw a pre-populated assistant bubble with hardcoded Singapore quick chips instead of a clean, welcoming empty state that lets them choose any destination in the world.

## 2. Root Cause Analysis
`AskAiScreen` rendered a seeded welcome message inside a forced default thread rather than rendering a dedicated empty-state view when `_activeConversationId == null`.

## 3. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `lib/features/ask_ai/presentation/ask_ai_screen.dart` | Modified | Added `_AskAiEmptyState` widget with exact heading, description, and `"Plan My Trip"` button; added `_inputFocusNode` and `_handlePlanMyTripTap()`. |

## 4. Before & After Code Changes
- **Before:** Clicking New Chat created a dummy thread with hardcoded Singapore suggestions.
- **After:** When `_activeConversationId == null`, `_AskAiEmptyState` renders:
  - Heading: **`"Where would you like to go?"`**
  - Description: **`"I can help you discover travel inspiration, nearby attractions, exciting activities, and personalized itineraries."`**
  - Button: **`"Plan My Trip"`**

## 5. Code Explanation & Implementation Logic
```dart
void _handlePlanMyTripTap() {
  _inputCtrl.value = const TextEditingValue(
    text: 'Help me plan a trip. I want to visit ',
    selection: TextSelection.collapsed(offset: _planMyTripPrefill.length),
  );
  _inputFocusNode.requestFocus();
}
```
1. Sets the exact English prefix `"Help me plan a trip. I want to visit "`.
2. Places the cursor at the end (`TextSelection.collapsed(offset: length)`).
3. Calls `_inputFocusNode.requestFocus()` so the text field focuses immediately and opens the keyboard on Android/iOS.
4. Does **not** auto-send the message and does **not** create any conversation until the user finishes typing and taps **Send** (or presses Enter).

## 6. Data Flow
`Tap "Plan My Trip"` → `_handlePlanMyTripTap()` → Updates `_inputCtrl.value` + requests `_inputFocusNode` focus → User types destination & taps `Send` → Triggers Intelligent Travel Information Collection.

## 7. Error Handling & Accessibility
- The prefilled text is fully editable or deletable by the user.
- Uses unified Lucide icons (`LucideIcons.compass`, `LucideIcons.sparkles`) and WCAG AA-compliant `PlanoraColors` tokens.

## 8. Testing Results
- Automated widget test in `test/widget_test.dart` asserts exact empty-state text, verifies tapping `"Plan My Trip"` sets controller text to `"Help me plan a trip. I want to visit "` with cursor at index 38, and confirms zero conversations exist until the user clicks `Send`.

## 9. Known Limitations
- None for MVP; additional quick-start templates can be added cleanly later without modifying conversation creation semantics.
