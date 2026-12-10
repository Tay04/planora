# Ask AI — Conversation History Fix & User Data Isolation

## 1. Problem Identification
When a newly registered user logged into Planora and opened the **Ask AI** tab, the Conversations sidebar already displayed a pre-created `"New Travel Consultation"` conversation with `"Singapore"` hardcoded as its destination. Furthermore, conversations lived only in local widget state (`_threads`), meaning switching accounts could expose another user's conversations and refreshing the app lost unfinished planning sessions.

## 2. Root Cause Analysis
1. `AskAiScreen.initState()` unconditionally seeded `_threads` with a default `AiThread(id: 'thread-default', city: 'Singapore', ...)` before the user ever sent a message.
2. `_createNewThread()` also hardcoded `city: 'Singapore'` and immediately appended an empty thread to `_threads`.
3. `firebase/firestore.rules` had no user-scoped `users/{uid}/ai_conversations/{conversationId}` collection rule, and no Firestore conversation repository existed yet.

## 3. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `firebase/firestore.rules` | Modified | Added `match /users/{uid}/ai_conversations/{conversationId}` with strict `isOwner(uid)` read/create/update/delete rules and `isValidAiConversation` validator. |
| `lib/features/ask_ai/data/ask_ai_repository.dart` | Modified | Replaced local-only `AiThread` with UID-bound `AiConversation`, `AiConversationRepository`, `FirestoreAiConversationRepository` (`users/{uid}/ai_conversations`), and isolated `OfflineDemoAiConversationRepository` (both starting empty `[]`). |
| `lib/app/app_providers.dart` | Modified | Added `aiConversationRepositoryProvider` and `aiConversationsStreamProvider` reacting to `authStateProvider`. |
| `lib/features/ask_ai/presentation/ask_ai_screen.dart` | Modified | Removed default `"Singapore"` thread seeding; tracks `_boundUid` to clear local state, input text, and active `CancelToken` whenever the signed-in Firebase UID changes or signs out; creates a conversation only when the user sends their first message. |

## 4. Before & After Code Changes
- **Before:** `_threads = [AiThread(id: 'thread-default', title: 'New Travel Consultation', city: 'Singapore', ...)]` created in `initState()`.
- **After:** `aiConversationsStreamProvider` watches `users/{uid}/ai_conversations`; `_activeConversationId` starts `null`; new conversations are persisted only inside `_sendPrompt()` after the user submits a non-empty message.

## 5. Code Explanation & Implementation Logic
1. `authStateProvider` emits `AppUser?`. When `user == null`, `aiConversationsStreamProvider` emits `[]`.
2. In `AskAiScreen.build()`, `_boundUid` is compared against `authStateProvider.value?.uid`. If they differ (logout or account switch), `_resetLocalStateForUser(newUid)` immediately cancels in-flight requests and clears local state while keeping the previous user's cloud history safely in Firestore.
3. Users can delete any of their own conversations via `deleteConversation(uid, conversationId)`.

## 6. Data Flow
```mermaid
sequenceDiagram
    participant U as Firebase Auth User (UID)
    participant UI as AskAiScreen
    participant P as aiConversationsStreamProvider
    participant FS as Firestore users/{uid}/ai_conversations

    U->>UI: Open Ask AI (First Login)
    UI->>P: Watch conversations for UID
    P->>FS: Query users/{uid}/ai_conversations
    FS-->>UI: [] (Empty — shows Empty State)
    U->>UI: Send first message
    UI->>FS: saveConversation(uid, convId, planningState, messages)
    FS-->>UI: Stream emits [convId]
```

## 7. Error Handling & Security
- Firestore rules strictly enforce `request.auth.uid == uid`, `data.userId == uid`, and immutable `userId` on updates so one user can never read or write another user's conversations.
- Offline Demo Mode uses a completely separate `OfflineDemoAiConversationRepository` and never touches live Firestore users.

## 8. Testing Results
- Deployed & compiled updated `firebase/firestore.rules` to `planora-456d0`.
- Automated widget test confirms new sessions display `"No conversations yet"`, zero occurrences of `"Singapore"`, and create a conversation only after sending the first message.
- **2026-12-10 Mobile Conversations Bottom-Sheet Overflow Fix**:
  - **Issue**: Opening the mobile Conversations bottom sheet with 4+ conversations caused `BOTTOM OVERFLOWED BY 186 PIXELS` because `_openMobileConversationsSheet` spread all conversation cards directly inside a non-scrollable `Column` without `isScrollControlled: true` or height bounds. Additionally, on `393px` mobile viewports in Offline Demo Mode, the header `Row` (`Ask AI` + `OFFLINE DEMO` badge) overflowed horizontally by 53px.
  - **Fix**: Updated `_openMobileConversationsSheet` in `lib/features/ask_ai/presentation/ask_ai_screen.dart` to use `isScrollControlled: true`, `ConstrainedBox(maxHeight: MediaQuery.sizeOf(ctx).height * 0.72)`, a top drag handle, `Expanded` on the header count text, and `Flexible(child: ListView.separated(shrinkWrap: true, ...))` so the header stays fixed while the conversation list scrolls smoothly. Changed the Ask AI header title + status tag `Row` to a `Wrap`.
  - **Verification**: Added widget regression test `'Mobile Ask AI Conversations sheet scrolls cleanly with 8 conversations (zero bottom overflow)'` in `test/widget_test.dart`. `flutter analyze` passed (`No issues found!`) and **34/34** Flutter tests passed.

## 9. Known Limitations
- Conversations store up to 100 messages per document under `users/{uid}/ai_conversations/{conversationId}`; very long threads can later paginate into a subcollection if needed.
