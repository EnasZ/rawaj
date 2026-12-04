import React from 'react';
import { initializeApp } from 'firebase/app';
import {
  getAuth,
  GoogleAuthProvider,
  signInWithPopup,
  signOut,
  onAuthStateChanged,
  User,
} from 'firebase/auth';
import {
  getFirestore,
  initializeFirestore,
  doc,
  getDoc,
  getDocFromServer,
  setDoc,
  updateDoc,
  collection,
  query,
  where,
  onSnapshot,
  serverTimestamp,
  Unsubscribe,
} from 'firebase/firestore';
import firebaseConfig from '../firebase-applet-config.json';

// Initialize Firebase App, Firestore (with explicit firestoreDatabaseId), and Auth
const app = initializeApp(firebaseConfig);

function createFirestoreDb() {
  if (typeof window === 'undefined') {
    return getFirestore(app, firebaseConfig.firestoreDatabaseId);
  }
  try {
    // Force long-polling so buffering proxies, firewalls, or sandboxed iframes
    // do not stall WebChannel streaming and trigger the 10-second offline timeout.
    return initializeFirestore(
      app,
      {
        experimentalForceLongPolling: true,
        experimentalLongPollingOptions: { timeoutSeconds: 25 },
      },
      firebaseConfig.firestoreDatabaseId
    );
  } catch {
    return getFirestore(app, firebaseConfig.firestoreDatabaseId);
  }
}

export const db = createFirestoreDb();
export const auth = getAuth(app);

// ============================================================================
// 1. Validate Connection to Firestore on Boot
// ============================================================================
export async function testFirestoreConnection(): Promise<boolean> {
  try {
    await getDocFromServer(doc(db, 'test', 'connection'));
    return true;
  } catch (error) {
    if (error instanceof Error && error.message.includes('the client is offline')) {
      console.error('Please check your Firebase configuration.');
      return false;
    }
    // Even if 'test/connection' returns permission-denied from default-deny rules,
    // reaching the server proves online connectivity.
    return true;
  }
}

void testFirestoreConnection();

// ============================================================================
// 2. Structured Firestore Error Handling (Mandatory per Skill Specification)
// ============================================================================
export enum OperationType {
  CREATE = 'create',
  UPDATE = 'update',
  DELETE = 'delete',
  LIST = 'list',
  GET = 'get',
  WRITE = 'write',
}

export interface FirestoreErrorInfo {
  error: string;
  operationType: OperationType;
  path: string | null;
  authInfo: {
    userId?: string | null;
    email?: string | null;
    emailVerified?: boolean | null;
    isAnonymous?: boolean | null;
    tenantId?: string | null;
    providerInfo?: {
      providerId?: string | null;
      email?: string | null;
    }[];
  };
}

export function handleFirestoreError(
  error: unknown,
  operationType: OperationType,
  path: string | null
): never {
  const errInfo: FirestoreErrorInfo = {
    error: error instanceof Error ? error.message : String(error),
    authInfo: {
      userId: auth.currentUser?.uid,
      email: auth.currentUser?.email,
      emailVerified: auth.currentUser?.emailVerified,
      isAnonymous: auth.currentUser?.isAnonymous,
      tenantId: auth.currentUser?.tenantId,
      providerInfo:
        auth.currentUser?.providerData?.map((provider) => ({
          providerId: provider.providerId,
          email: provider.email,
        })) || [],
    },
    operationType,
    path,
  };
  console.error('Firestore Error: ', JSON.stringify(errInfo));
  throw new Error(JSON.stringify(errInfo));
}

// ============================================================================
// 3. Blueprint-Compliant Branch Heartbeat Model & Payload Sanitizer
// ============================================================================
export type BranchSyncStatus = 'SYNCED' | 'SYNCING' | 'OFFLINE';

export interface BranchHeartbeatRecord {
  id: string; // e.g., `${companyId}_${branchId}`
  branchId: string;
  branchCode: string;
  branchNameAr: string;
  companyId: string;
  companyNameAr: string;
  deviceId: string;
  deviceLabelAr: string;
  isConnected: boolean;
  syncStatus: BranchSyncStatus;
  pendingOutboxCount: number;
  lastHeartbeatIso: string;
  ownerId: string;
  sourceTransport: 'FIRESTORE_REALTIME' | 'LOCAL_REALTIME_BUS';
}

const ID_REGEX = /^[a-zA-Z0-9_\-]+$/;

function sanitizeId(raw: string, maxLen = 64): string {
  const cleaned = raw.replace(/[^a-zA-Z0-9_\-]/g, '-').slice(0, maxLen);
  return cleaned.length > 0 && ID_REGEX.test(cleaned) ? cleaned : 'default-id';
}

function sanitizeText(raw: string, maxLen = 120): string {
  const trimmed = (raw || '').trim().slice(0, maxLen);
  return trimmed.length > 0 ? trimmed : '—';
}

function sanitizeOutboxCount(val: number): number {
  if (!Number.isFinite(val) || val < 0) return 0;
  return Math.min(100000, Math.round(val));
}

// ============================================================================
// 4. Prepared Multi-Company 3-Device Branch Definitions ("و جهز الفروع")
// ============================================================================
export interface PreparedBranchConfig {
  id: string;
  companyId: string;
  companyNameAr: string;
  code: string;
  nameAr: string;
  warehouseAr: string;
  cityAr: string;
  isMainBranch: boolean;
  deviceId: string;
  deviceLabelAr: string;
  syncStatus: BranchSyncStatus;
  lastSyncAt: string;
  pendingOutboxCount: number;
  isConnected: boolean;
}

export const PREPARED_3_DEVICE_BRANCHES: PreparedBranchConfig[] = [
  {
    id: 'real-br-main',
    companyId: 'comp-real-01',
    companyNameAr: 'شركة أعمال RAWAJ الرئيسية — الفروع الثلاثة المرتبطة',
    code: 'BR-MAIN',
    nameAr: 'الفرع الرئيسي — الإدارة والمخزن المركزي (الجهاز 1)',
    warehouseAr: 'المخزن الرئيسي المركزي',
    cityAr: 'المركز الرئيسي',
    isMainBranch: true,
    deviceId: 'DEV-MAIN-01',
    deviceLabelAr: 'جهاز 1 — كاشير وسيرفر الفرع الرئيسي (Master Node)',
    syncStatus: 'SYNCED',
    lastSyncAt: new Date().toISOString().replace('T', ' ').slice(0, 19),
    pendingOutboxCount: 0,
    isConnected: true,
  },
  {
    id: 'real-br-02',
    companyId: 'comp-real-01',
    companyNameAr: 'شركة أعمال RAWAJ الرئيسية — الفروع الثلاثة المرتبطة',
    code: 'BR-02',
    nameAr: 'فرع 2 — منفذ المبيعات الثاني (الجهاز 2)',
    warehouseAr: 'مخزن فرع 2',
    cityAr: 'المنطقة التجارية - فرع 2',
    isMainBranch: false,
    deviceId: 'DEV-BR2-02',
    deviceLabelAr: 'جهاز 2 — نقطة بيع وميزان فرع 2 (Branch 2 Terminal)',
    syncStatus: 'SYNCED',
    lastSyncAt: new Date().toISOString().replace('T', ' ').slice(0, 19),
    pendingOutboxCount: 0,
    isConnected: true,
  },
  {
    id: 'real-br-03',
    companyId: 'comp-real-01',
    companyNameAr: 'شركة أعمال RAWAJ الرئيسية — الفروع الثلاثة المرتبطة',
    code: 'BR-03',
    nameAr: 'فرع 3 — منفذ المبيعات الثالث (الجهاز 3)',
    warehouseAr: 'مخزن فرع 3',
    cityAr: 'المنطقة الجديدة - فرع 3',
    isMainBranch: false,
    deviceId: 'DEV-BR3-03',
    deviceLabelAr: 'جهاز 3 — نقطة بيع ومخزن فرع 3 (Branch 3 Terminal)',
    syncStatus: 'SYNCED',
    lastSyncAt: new Date().toISOString().replace('T', ' ').slice(0, 19),
    pendingOutboxCount: 0,
    isConnected: true,
  },
];

// ============================================================================
// 5. Real-Time Firestore & Cross-Device Broadcast Service
// ============================================================================
const REALTIME_CHANNEL_NAME = 'rawaj_multi_branch_realtime_bus';

export function createRealtimeBroadcastBus(
  onRemoteHeartbeat: (record: BranchHeartbeatRecord) => void
): {
  publishLocalHeartbeat: (record: BranchHeartbeatRecord) => void;
  close: () => void;
} {
  let channel: BroadcastChannel | null = null;
  if (typeof window !== 'undefined' && 'BroadcastChannel' in window) {
    channel = new BroadcastChannel(REALTIME_CHANNEL_NAME);
    channel.onmessage = (event) => {
      if (event?.data && event.data.type === 'BRANCH_HEARTBEAT_EVENT') {
        onRemoteHeartbeat(event.data.payload as BranchHeartbeatRecord);
      }
    };
  }
  return {
    publishLocalHeartbeat: (record: BranchHeartbeatRecord) => {
      if (channel) {
        channel.postMessage({
          type: 'BRANCH_HEARTBEAT_EVENT',
          payload: record,
        });
      }
    },
    close: () => {
      if (channel) {
        channel.close();
      }
    },
  };
}

export async function signInWithGoogleForCloudSync(): Promise<User | null> {
  const provider = new GoogleAuthProvider();
  const cred = await signInWithPopup(auth, provider);
  return cred.user;
}

export async function signOutFromCloudSync(): Promise<void> {
  await signOut(auth);
}

export { onAuthStateChanged };
export type { User };

/**
 * Upserts a branch heartbeat document into Firestore `/branch_heartbeats/{docId}`
 * while strictly validating all constraints in `firebase-blueprint.json` and `firestore.rules`.
 */
export async function upsertBranchHeartbeatToFirestore(params: {
  branchId: string;
  branchCode: string;
  branchNameAr: string;
  companyId: string;
  companyNameAr: string;
  deviceId: string;
  deviceLabelAr: string;
  isConnected: boolean;
  syncStatus: BranchSyncStatus;
  pendingOutboxCount: number;
  lastHeartbeatIso?: string;
}): Promise<void> {
  const currentUser = auth.currentUser;
  if (!currentUser) return;

  const cleanCompanyId = sanitizeId(params.companyId, 64);
  const cleanBranchId = sanitizeId(params.branchId, 64);
  const cleanOwnerId = sanitizeId(currentUser.uid, 128);
  const docId = sanitizeId(`${cleanOwnerId}_${cleanCompanyId}_${cleanBranchId}`, 128);
  const docPath = `branch_heartbeats/${docId}`;
  const docRef = doc(db, 'branch_heartbeats', docId);
  const nowIso = (params.lastHeartbeatIso || new Date().toISOString()).slice(0, 40);

  let exists = false;
  try {
    const snap = await getDoc(docRef);
    exists = snap.exists();
  } catch (error) {
    handleFirestoreError(error, OperationType.GET, docPath);
  }

  if (!exists) {
    try {
      await setDoc(docRef, {
        branchId: cleanBranchId,
        branchCode: sanitizeText(params.branchCode, 32),
        branchNameAr: sanitizeText(params.branchNameAr, 120),
        companyId: cleanCompanyId,
        companyNameAr: sanitizeText(params.companyNameAr, 120),
        deviceId: sanitizeId(params.deviceId, 64),
        deviceLabelAr: sanitizeText(params.deviceLabelAr, 120),
        isConnected: Boolean(params.isConnected),
        syncStatus: params.syncStatus,
        pendingOutboxCount: sanitizeOutboxCount(params.pendingOutboxCount),
        lastHeartbeatIso: nowIso,
        ownerId: cleanOwnerId,
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    } catch (error) {
      handleFirestoreError(error, OperationType.CREATE, docPath);
    }
  } else {
    try {
      await updateDoc(docRef, {
        isConnected: Boolean(params.isConnected),
        syncStatus: params.syncStatus,
        pendingOutboxCount: sanitizeOutboxCount(params.pendingOutboxCount),
        lastHeartbeatIso: nowIso,
        deviceId: sanitizeId(params.deviceId, 64),
        deviceLabelAr: sanitizeText(params.deviceLabelAr, 120),
        branchNameAr: sanitizeText(params.branchNameAr, 120),
        companyNameAr: sanitizeText(params.companyNameAr, 120),
        updatedAt: serverTimestamp(),
      });
    } catch (error) {
      handleFirestoreError(error, OperationType.UPDATE, docPath);
    }
  }
}

/**
 * Attaches a real-time Firestore `onSnapshot` listener to `/branch_heartbeats`
 * scoped to the authenticated user (`where('ownerId', '==', user.uid)`).
 */
export function subscribeToFirestoreBranchHeartbeats(
  user: User,
  onUpdate: (records: BranchHeartbeatRecord[]) => void
): Unsubscribe {
  const path = 'branch_heartbeats';
  const q = query(
    collection(db, path),
    where('ownerId', '==', sanitizeId(user.uid, 128))
  );

  return onSnapshot(
    q,
    (snapshot) => {
      const records: BranchHeartbeatRecord[] = snapshot.docs.map((d) => {
        const data = d.data();
        return {
          id: d.id,
          branchId: String(data.branchId || ''),
          branchCode: String(data.branchCode || ''),
          branchNameAr: String(data.branchNameAr || ''),
          companyId: String(data.companyId || ''),
          companyNameAr: String(data.companyNameAr || ''),
          deviceId: String(data.deviceId || ''),
          deviceLabelAr: String(data.deviceLabelAr || ''),
          isConnected: Boolean(data.isConnected),
          syncStatus: (data.syncStatus as BranchSyncStatus) || 'SYNCED',
          pendingOutboxCount: Number(data.pendingOutboxCount || 0),
          lastHeartbeatIso: String(data.lastHeartbeatIso || new Date().toISOString()),
          ownerId: String(data.ownerId || ''),
          sourceTransport: 'FIRESTORE_REALTIME',
        };
      });
      onUpdate(records);
    },
    (error) => {
      handleFirestoreError(error, OperationType.LIST, path);
    }
  );
}

// ============================================================================
// 6. ErrorBoundary Component for Structured Firestore Errors
// ============================================================================
interface ErrorBoundaryProps {
  children: React.ReactNode;
}

interface ErrorBoundaryState {
  hasError: boolean;
  errorMessage: string | null;
}

export class FirestoreErrorBoundary extends React.Component<
  ErrorBoundaryProps,
  ErrorBoundaryState
> {
  constructor(props: ErrorBoundaryProps) {
    super(props);
    this.state = { hasError: false, errorMessage: null };
  }

  static getDerivedStateFromError(error: unknown): ErrorBoundaryState {
    return {
      hasError: true,
      errorMessage: error instanceof Error ? error.message : String(error),
    };
  }

  render() {
    if (this.state.hasError) {
      return React.createElement(
        'div',
        {
          className:
            'p-4 m-4 rounded-2xl bg-rose-50 border border-rose-300 text-rose-900 text-xs space-y-2',
          dir: 'rtl',
        },
        React.createElement(
          'div',
          { className: 'font-extrabold text-sm' },
          'تنبيه في اتصال قاعدة البيانات اللحظية (Firestore Permission / Network Boundary)'
        ),
        React.createElement(
          'pre',
          { className: 'p-2 rounded-lg bg-white/80 font-mono text-[11px] overflow-x-auto' },
          this.state.errorMessage
        ),
        React.createElement(
          'button',
          {
            onClick: () => this.setState({ hasError: false, errorMessage: null }),
            className:
              'px-3 py-1.5 rounded-xl bg-rose-700 text-white font-extrabold cursor-pointer',
          },
          'إعادة المحاولة'
        )
      );
    }
    return this.props.children;
  }
}
