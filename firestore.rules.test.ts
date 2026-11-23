/**
 * Phase 0 Test Specification for Firestore Security Rules (`firestore.rules`).
 * Verifies that all Dirty Dozen adversarial payloads against `/branch_heartbeats/{branchHeartbeatId}`
 * are rejected with PERMISSION_DENIED.
 */

export interface DirtyDozenRuleTestCase {
  id: number;
  name: string;
  operation: 'create' | 'update' | 'get' | 'list' | 'delete';
  path: string;
  auth: { uid: string; email: string; email_verified: boolean } | null;
  payload?: Record<string, unknown>;
  expectedOutcome: 'PERMISSION_DENIED';
}

export const DIRTY_DOZEN_TEST_CASES: DirtyDozenRuleTestCase[] = [
  {
    id: 1,
    name: 'Unauthenticated create attempt',
    operation: 'create',
    path: '/branch_heartbeats/comp-real-01_real-br-main',
    auth: null,
    payload: { branchId: 'real-br-main' },
    expectedOutcome: 'PERMISSION_DENIED',
  },
  {
    id: 2,
    name: 'Unverified email create attempt',
    operation: 'create',
    path: '/branch_heartbeats/comp-real-01_real-br-main',
    auth: { uid: 'user_1', email: 'attacker@example.com', email_verified: false },
    payload: { ownerId: 'user_1' },
    expectedOutcome: 'PERMISSION_DENIED',
  },
  {
    id: 3,
    name: 'Identity spoofing ownerId mismatch on create',
    operation: 'create',
    path: '/branch_heartbeats/comp-real-01_real-br-main',
    auth: { uid: 'user_1', email: 'user1@example.com', email_verified: true },
    payload: { ownerId: 'user_2' },
    expectedOutcome: 'PERMISSION_DENIED',
  },
  {
    id: 4,
    name: 'Shadow field injection on create',
    operation: 'create',
    path: '/branch_heartbeats/comp-real-01_real-br-main',
    auth: { uid: 'user_1', email: 'user1@example.com', email_verified: true },
    payload: { ownerId: 'user_1', ghostAdminField: true },
    expectedOutcome: 'PERMISSION_DENIED',
  },
  {
    id: 5,
    name: 'Path variable ID poisoning',
    operation: 'create',
    path: '/branch_heartbeats/invalid$id$with$special$chars',
    auth: { uid: 'user_1', email: 'user1@example.com', email_verified: true },
    payload: { ownerId: 'user_1' },
    expectedOutcome: 'PERMISSION_DENIED',
  },
  {
    id: 6,
    name: 'Oversized branchNameAr (> 120 chars)',
    operation: 'create',
    path: '/branch_heartbeats/comp-real-01_real-br-main',
    auth: { uid: 'user_1', email: 'user1@example.com', email_verified: true },
    payload: { ownerId: 'user_1', branchNameAr: 'A'.repeat(200) },
    expectedOutcome: 'PERMISSION_DENIED',
  },
  {
    id: 7,
    name: 'Invalid syncStatus enum value',
    operation: 'create',
    path: '/branch_heartbeats/comp-real-01_real-br-main',
    auth: { uid: 'user_1', email: 'user1@example.com', email_verified: true },
    payload: { ownerId: 'user_1', syncStatus: 'INVALID_STATUS' },
    expectedOutcome: 'PERMISSION_DENIED',
  },
  {
    id: 8,
    name: 'Negative pendingOutboxCount',
    operation: 'create',
    path: '/branch_heartbeats/comp-real-01_real-br-main',
    auth: { uid: 'user_1', email: 'user1@example.com', email_verified: true },
    payload: { ownerId: 'user_1', pendingOutboxCount: -10 },
    expectedOutcome: 'PERMISSION_DENIED',
  },
  {
    id: 9,
    name: 'Spoofed client timestamp not matching request.time',
    operation: 'create',
    path: '/branch_heartbeats/comp-real-01_real-br-main',
    auth: { uid: 'user_1', email: 'user1@example.com', email_verified: true },
    payload: { ownerId: 'user_1', createdAt: '1999-01-01T00:00:00Z' },
    expectedOutcome: 'PERMISSION_DENIED',
  },
  {
    id: 10,
    name: 'Immutable companyId or ownerId mutation on update',
    operation: 'update',
    path: '/branch_heartbeats/comp-real-01_real-br-main',
    auth: { uid: 'user_1', email: 'user1@example.com', email_verified: true },
    payload: { companyId: 'hijacked-company-id' },
    expectedOutcome: 'PERMISSION_DENIED',
  },
  {
    id: 11,
    name: 'Unauthorized affectedKeys on update',
    operation: 'update',
    path: '/branch_heartbeats/comp-real-01_real-br-main',
    auth: { uid: 'user_1', email: 'user1@example.com', email_verified: true },
    payload: { branchCode: 'MODIFIED_CODE' },
    expectedOutcome: 'PERMISSION_DENIED',
  },
  {
    id: 12,
    name: 'Cross-tenant get/list access by non-owner',
    operation: 'get',
    path: '/branch_heartbeats/comp-real-01_real-br-main',
    auth: { uid: 'user_2', email: 'user2@example.com', email_verified: true },
    expectedOutcome: 'PERMISSION_DENIED',
  },
];
