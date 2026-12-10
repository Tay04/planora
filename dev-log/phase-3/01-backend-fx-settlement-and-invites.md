# Phase 3.1 — Backend Multi-Currency FX, Minimum-Cash-Flow Settlement & 24h Invite APIs

## 1. Feature Overview
Implements Planora's Phase 3 server-side financial and collaboration endpoints inside `backend/`:
- **24-Hour Cached FX Rates** (`GET /api/v1/currency/rates?base=SGD`) with automatic ExchangeRate-API ↔ Frankfurter failover.
- **Minimum-Cash-Flow Group Settlement** (`POST /api/v1/settlement/calculate` and `GET /api/v1/trips/:tripId/settlement`) using strict integer minor-unit math that excludes private expenses.
- **24-Hour Expiring Collaborative Invite Links** (`POST /api/v1/invites` and `POST /api/v1/invites/:token/accept`) storing only SHA-256 token hashes and running atomic Cloud Firestore transactions capped at 10 trip members.

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `backend/src/services/settlement/minCashFlow.ts` | Created | Pure integer minor-unit `computeMinimumCashFlow()` and deterministic `computeEqualSplitShares()` (guarantees `sum(shares) === amountMinor`). |
| `backend/src/routes/currency.routes.ts` | Created | Rebased 24h FX rates route + live/stateless group settlement calculation routes. |
| `backend/src/services/invites/inviteService.ts` | Created | Cryptographic 24h token generation (`crypto.randomBytes(24)`), SHA-256 hashing (`invites/{tokenHash}`), and atomic Firestore Admin transaction joining `trips/{tripId}`. |
| `backend/src/routes/invite.routes.ts` | Created | Express routes for issuing (`201`) and accepting (`200`) collaborative invite links. |
| `backend/src/app.ts` & `backend/src/routes/health.routes.ts` | Modified | Mounted Phase 3 routers behind Firebase JWT verification and updated health phase to `phase-3`. |
| `backend/src/tests/settlement.test.ts` & `invite.test.ts` | Created | Automated Vitest + Supertest suites verifying indivisible cent splits, private expense exclusion, FX rebasing, SHA-256 hashing, 24h expiry (`410`), and max-uses enforcement (`409`). |

## 3. Code Explanation
- **`computeMinimumCashFlow()`**: Filters strictly to `visibility === 'group'`, sums paid vs. owed integer minor units per member, partitions into debtors (`net < 0`) and creditors (`net > 0`), and repeatedly matches the largest debtor with the largest creditor to produce at most `N - 1` transfers.
- **`FirestoreAdminInviteStore.acceptInvite()`**: Runs inside `db.runTransaction(...)` checking invite existence (`404`), 24-hour expiry (`410`), usage cap (`409`), idempotent already-member return, and the 10-member trip cap (`409`) before updating `memberIds`, `members`, and `usedCount` atomically.

## 4. Data Flow
```mermaid
sequenceDiagram
    participant O as Trip Owner
    participant C as Invited Companion
    participant B as Express BFF (/api/v1/invites)
    participant FS as Firestore (Admin SDK)

    O->>B: POST /api/v1/invites { tripId }
    B->>FS: Verify owner is member & store SHA-256(token) with 24h expiresAt
    B-->>O: 201 { token, invitePath: "/invite/<token>" }
    O-->>C: Share 24h link
    C->>B: POST /api/v1/invites/:token/accept (Bearer JWT)
    B->>FS: Atomic Transaction (check expiry, maxUses < 10, memberIds < 10 -> add member)
    B-->>C: 200 { joined: true, tripId }
```

## 5. Error Handling & Security
- Raw invite tokens are never stored in Firestore (only SHA-256 hashes), and client SDK reads/writes to `/invites/{tokenHash}` remain denied in `firebase/firestore.rules`.
- Every Phase 3 endpoint is protected by Firebase JWT verification and Zod input validation.

## 6. Testing
- `backend/src/tests/settlement.test.ts` (4/4 passed) & `invite.test.ts` (2/2 passed) — **32/32** total backend tests passing with `0` TypeScript errors.

## 7. Known Limitations
- Multi-currency historical settlement archiving (marking transfers as "Paid") can be added cleanly as an optional Phase 4 enhancement.
