# Phase 0: Payload-First Security TDD Specification (`security_spec.md`)

## 1. Data Invariants
1. **Identity & Ownership Invariant:** Every `/branch_heartbeats/{branchHeartbeatId}` document MUST belong to an authenticated, email-verified user (`incoming().ownerId == request.auth.uid` and `request.auth.token.email_verified == true`).
2. **Multi-Company & Branch Integrity Invariant:** Every heartbeat record MUST specify valid `companyId`, `branchId`, and `deviceId` matching `^[a-zA-Z0-9_\-]+$` with bounded lengths (`<= 64` chars), and `companyId`, `branchId`, `ownerId`, and `createdAt` are strictly immutable after document creation.
3. **Temporal Integrity Invariant:** `createdAt` and `updatedAt` MUST match `request.time` (server timestamp). Client-spoofed timestamps are rejected.
4. **Anti-Shadow-Field Invariant:** Only the 14 explicitly declared keys in `firebase-blueprint.json` are permitted on `create`, and only heartbeat state fields (`isConnected`, `syncStatus`, `pendingOutboxCount`, `lastHeartbeatIso`, `deviceLabelAr`, `updatedAt`) can be modified on `update`.
5. **Secure List Query Invariant:** `allow list` on `/branch_heartbeats` is strictly scoped to `resource.data.ownerId == request.auth.uid || isAdmin()`. Blanket `isSignedIn()` reads are forbidden.

## 2. The "Dirty Dozen" Payloads (All Must Return `PERMISSION_DENIED`)
1. **Unauthenticated Write:** `auth = null`, valid payload -> `PERMISSION_DENIED`.
2. **Unverified Email Write:** `auth.uid = 'user_1'`, `email_verified = false` -> `PERMISSION_DENIED`.
3. **Identity Spoofing on Create:** `auth.uid = 'user_1'`, `payload.ownerId = 'user_2'` -> `PERMISSION_DENIED`.
4. **Shadow Field Injection on Create:** Valid payload + `"isAdmin": true` -> `PERMISSION_DENIED`.
5. **Path ID Poisoning:** `branchHeartbeatId` containing invalid characters (`"br$%/../hack"`) or > 128 chars -> `PERMISSION_DENIED`.
6. **Oversized String Resource Poisoning:** `branchNameAr` with 500 characters (`> 120`) -> `PERMISSION_DENIED`.
7. **Invalid Enum Value:** `syncStatus = "HACKED_STATE"` (not in `['SYNCED', 'SYNCING', 'OFFLINE']`) -> `PERMISSION_DENIED`.
8. **Negative or Overflow Integer:** `pendingOutboxCount = -5` -> `PERMISSION_DENIED`.
9. **Client Timestamp Spoofing:** `createdAt` or `updatedAt` != `request.time` -> `PERMISSION_DENIED`.
10. **Immutable Field Mutation on Update:** Attempting to change `ownerId`, `companyId`, `branchId`, or `createdAt` during an `update` -> `PERMISSION_DENIED`.
11. **Shadow Field Injection on Update:** Updating `isConnected` along with an unapproved field `branchCode` -> `PERMISSION_DENIED`.
12. **Cross-Tenant List/Get Scraping:** User `'user_2'` attempting `get` or `list` on documents where `resource.data.ownerId == 'user_1'` -> `PERMISSION_DENIED`.
