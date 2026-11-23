import React, { useState, useEffect, useRef } from 'react';
import {
  Warehouse,
  ShoppingCart,
  Calculator,
  TrendingUp,
  Users,
  Building2,
  Store,
  ChefHat,
  Home,
  FileText,
  CheckCircle2,
  User,
  Search,
  Trash2,
  Plus,
  Minus,
  ChevronLeft,
  ChevronRight,
  Sun,
  Moon,
  Monitor,
  Utensils,
  ArrowLeftRight,
  BookOpen,
  RotateCcw,
  UserCheck,
  Briefcase,
  CreditCard,
  Receipt,
  Clock,
  Wallet,
  ShieldCheck,
  CloudUpload,
  Settings,
  Lock,
  Eye,
  EyeOff,
  Printer,
  Download,
  Menu,
  Smartphone,
  Tablet,
  Laptop,
  AlertTriangle,
  Package,
  Truck,
  RefreshCw,
  LogOut,
  Sparkles,
  ScanLine,
  Barcode,
  Scale,
  Database,
  Layers,
  Wifi,
  WifiOff,
  Activity,
  Radio,
} from 'lucide-react';
import {
  DEMO_BRANCHES_5,
  DEMO_CATEGORIES_16,
  DEMO_COMPANY_ID,
  DEMO_UNITS_7,
  INITIAL_INTER_BRANCH_TRANSFERS,
  QUANTITY_SCALE_FACTOR,
  calculateFixedPointWeightTotalMinor,
  generateDemoCustomers55,
  generateDemoEmployees18,
  generateDemoProducts160,
  generateDemoPurchaseInvoices55,
  generateDemoSalesInvoices110,
  generateDemoSuppliers32,
  parseEan13WeightBarcode,
  parseScaleAsciiFrame,
  type BranchScopeMode,
  type DemoBranchRecord,
  type DemoPurchaseInvoiceRecord,
  type DemoSalesInvoiceRecord,
  type ExtendedPosProduct,
  type InterBranchTransferRecord,
  type ScaleConnectionType,
  type ScaleProtocolType,
  type ScaleReading,
  type ScaleSettings,
  type WeightSourceType,
} from './demoAndScaleEngine';
import {
  auth,
  onAuthStateChanged,
  signInWithGoogleForCloudSync,
  signOutFromCloudSync,
  subscribeToFirestoreBranchHeartbeats,
  upsertBranchHeartbeatToFirestore,
  createRealtimeBroadcastBus,
  FirestoreErrorBoundary,
  PREPARED_3_DEVICE_BRANCHES,
  type BranchHeartbeatRecord,
  type BranchSyncStatus,
  type User as FirebaseAuthUser,
} from './firebaseBranchSync';

export type ScreenId =
  | 'splash'
  | 'login'
  | 'setup'
  | 'dashboard'
  | 'companies'
  | 'catalog'
  | 'inventory'
  | 'pos'
  | 'purchases'
  | 'cash'
  | 'restaurant'
  | 'customers'
  | 'employees'
  | 'reports'
  | 'users'
  | 'backup'
  | 'settings';

type ThemeChoice = 'light' | 'dark' | 'system';
type DeviceMode = 'desktop' | 'tablet' | 'mobile';
type RoleCode = 'OWNER' | 'MANAGER' | 'CASHIER' | 'WAREHOUSE' | 'ACCOUNTANT';
type PosPaymentMode = 'CASH' | 'CREDIT' | 'PARTIAL';

type PosProduct = ExtendedPosProduct;

interface CartLine {
  product: PosProduct;
  qty: number; // For weighed items, e.g. 2.450 kg
  qtyScaled: number; // Fixed-point 10,000 = 1.0000
  lineTotalMinor: number; // Exact minor currency units
  discount: number;
  weightSource?: WeightSourceType;
  readingId?: string;
}

interface DiningTableItem {
  id: string;
  number: number;
  nameAr: string;
  status: 'OCCUPIED' | 'AVAILABLE' | 'RESERVED';
  orderTotal?: number;
  sectionAr: string;
  guests: number;
}

interface CustomerItem {
  id: string;
  code: string;
  nameAr: string;
  phone: string;
  creditLimit: number;
  currentBalance: number;
  branchId?: string;
  isDemoData?: boolean;
}

interface CustomerLedgerItem {
  id: string;
  customerId: string;
  dateStr: string;
  typeAr: string;
  refNo: string;
  debit: number;
  credit: number;
  balanceAfter: number;
}

interface EmployeeItem {
  id: string;
  code: string;
  fullName: string;
  jobTitle: string;
  branchAr: string;
  branchId?: string;
  baseSalary: number;
  advanceBalance: number;
  presentDays: number;
  checkedInToday: boolean;
  isDemoData?: boolean;
}

interface SupplierItem {
  id: string;
  code: string;
  nameAr: string;
  phone: string;
  balance: number;
  lastInvoiceNo: string;
  isDemoData?: boolean;
}

const INITIAL_PRODUCTS: PosProduct[] = generateDemoProducts160();

const INITIAL_STOCK = [
  { id: 's1', branchId: 'demo-br-hq', nameAr: 'أرز بسمتي ملكي هندي فاخر (موزون)', category: 'food', qty: 240, minQty: 40, unitAr: 'كجم', warehouseAr: 'المستودع المركزي الرئيسي (Main HQ Warehouse)', wac: 27.2, isDemoData: true },
  { id: 's2', branchId: 'demo-br-01', nameAr: 'لحم نعيمي بلدي مفروم (موزون)', category: 'food', qty: 45, minQty: 15, unitAr: 'كجم', warehouseAr: 'مستودع فرع الشمال والتبريد (North Cold Storage)', wac: 53.0, isDemoData: true },
  { id: 's3', branchId: 'demo-br-hq', nameAr: 'قهوة عربية خولاني محمصة (موزون)', category: 'drinks', qty: 14, minQty: 25, unitAr: 'كجم', warehouseAr: 'المستودع المركزي الرئيسي (Main HQ Warehouse)', wac: 57.8, isDemoData: true },
  { id: 's4', branchId: 'demo-br-03', nameAr: 'هيل أمريكي جامبو رقم 1 (موزون)', category: 'drinks', qty: 8, minQty: 15, unitAr: 'كجم', warehouseAr: 'مستودع المنطقة الشرقية اللوجستي (East Logistics)', wac: 95.2, isDemoData: true },
  { id: 's5', branchId: 'demo-br-04', nameAr: 'جبنة رومي معتقة فاخرة (موزون)', category: 'food', qty: 64, minQty: 20, unitAr: 'كجم', warehouseAr: 'مستودع جدة الإقليمي (West Regional Warehouse)', wac: 35.4, isDemoData: true },
  { id: 's6', branchId: 'demo-br-01', nameAr: 'زيتون أخضر أسباني محشي (موزون)', category: 'food', qty: 11, minQty: 20, unitAr: 'كجم', warehouseAr: 'مستودع فرع الشمال والتبريد (North Cold Storage)', wac: 21.8, isDemoData: true },
  { id: 's7', branchId: 'demo-br-hq', nameAr: 'زيت دوار الشمس نقي 1.5 لتر', category: 'food', qty: 185, minQty: 30, unitAr: 'عبوة', warehouseAr: 'المستودع المركزي الرئيسي (Main HQ Warehouse)', wac: 14.5, isDemoData: true },
  { id: 's8', branchId: 'demo-br-02', nameAr: 'أكواب ورقية مزدوجة ومستلزمات تغليف', category: 'supplies', qty: 500, minQty: 150, unitAr: 'عبوة', warehouseAr: 'المستودع المركزي الرئيسي (إمداد الجنوب)', wac: 1.85, isDemoData: true },
];

const INITIAL_TABLES: DiningTableItem[] = [
  { id: 't1', number: 1, nameAr: 'طاولة 1', status: 'OCCUPIED', orderTotal: 145.0, sectionAr: 'الصالة الرئيسية', guests: 4 },
  { id: 't2', number: 2, nameAr: 'طاولة 2', status: 'AVAILABLE', sectionAr: 'الصالة الرئيسية', guests: 2 },
  { id: 't3', number: 3, nameAr: 'طاولة 3', status: 'OCCUPIED', orderTotal: 90.0, sectionAr: 'الصالة الرئيسية', guests: 3 },
  { id: 't4', number: 4, nameAr: 'طاولة 4', status: 'AVAILABLE', sectionAr: 'الشرفة الخارجية', guests: 4 },
  { id: 't5', number: 5, nameAr: 'طاولة 5', status: 'RESERVED', sectionAr: 'الشرفة الخارجية', guests: 6 },
  { id: 't6', number: 6, nameAr: 'طاولة 6', status: 'AVAILABLE', sectionAr: 'ركن العائلات', guests: 6 },
  { id: 't7', number: 7, nameAr: 'طاولة 7', status: 'OCCUPIED', orderTotal: 210.0, sectionAr: 'ركن العائلات', guests: 6 },
  { id: 't8', number: 8, nameAr: 'طاولة 8', status: 'AVAILABLE', sectionAr: 'الصالة الرئيسية', guests: 4 },
  { id: 't9', number: 9, nameAr: 'طاولة 9', status: 'RESERVED', sectionAr: 'ركن العائلات', guests: 8 },
  { id: 't10', number: 10, nameAr: 'طاولة 10', status: 'AVAILABLE', sectionAr: 'الشرفة الخارجية', guests: 2 },
  { id: 't11', number: 11, nameAr: 'طاولة 11', status: 'OCCUPIED', orderTotal: 118.0, sectionAr: 'الصالة الرئيسية', guests: 4 },
  { id: 't12', number: 12, nameAr: 'طاولة 12', status: 'AVAILABLE', sectionAr: 'الشرفة الخارجية', guests: 4 },
];

const INITIAL_CUSTOMERS: CustomerItem[] = generateDemoCustomers55();

const INITIAL_LEDGER: CustomerLedgerItem[] = [
  { id: 'l1', customerId: 'demo-cust-001', dateStr: '2026-11-18 09:15', typeAr: 'فاتورة بيع آجل (UNPAID)', refNo: 'INV-2026-0008', debit: 850, credit: 0, balanceAfter: 850 },
  { id: 'l2', customerId: 'demo-cust-001', dateStr: '2026-11-19 10:05', typeAr: 'سند قبض نقدي (CUSTOMER_RECEIPT_IN)', refNo: 'RCV-3012', debit: 0, credit: 530, balanceAfter: 320 },
  { id: 'l3', customerId: 'demo-cust-002', dateStr: '2026-11-20 09:40', typeAr: 'فاتورة دفع جزئي (PARTIAL)', refNo: 'INV-2026-0012', debit: 640, credit: 0, balanceAfter: 640 },
];

const INITIAL_EMPLOYEES: EmployeeItem[] = generateDemoEmployees18();

const INITIAL_SUPPLIERS: SupplierItem[] = generateDemoSuppliers32();

const ROLE_PERMISSIONS: Record<RoleCode, ScreenId[]> = {
  OWNER: [
    'splash', 'login', 'setup', 'dashboard', 'companies', 'catalog', 'inventory',
    'pos', 'purchases', 'cash', 'restaurant', 'customers', 'employees',
    'reports', 'users', 'backup', 'settings',
  ],
  MANAGER: [
    'dashboard', 'companies', 'catalog', 'inventory', 'pos', 'purchases',
    'cash', 'restaurant', 'customers', 'employees', 'reports', 'settings',
  ],
  CASHIER: ['dashboard', 'pos', 'restaurant', 'customers', 'cash', 'settings'],
  WAREHOUSE: ['dashboard', 'catalog', 'inventory', 'purchases', 'settings'],
  ACCOUNTANT: ['dashboard', 'cash', 'purchases', 'customers', 'employees', 'reports', 'backup', 'settings'],
};

function RawajBrandMark({ size = 40 }: { size?: number }) {
  return (
    <div className="flex items-center gap-2.5 select-none">
      <div className="text-end leading-tight">
        <div className="text-xl font-black tracking-wider text-[#0A2547] dark:text-sky-100">
          RAWAJ
        </div>
      </div>
      <div
        style={{ width: size, height: size }}
        className="rounded-xl bg-gradient-to-br from-[#0A2547] via-[#0E5CAD] to-[#1FA2C9] p-1.5 shadow-md flex items-center justify-center relative overflow-hidden shrink-0"
      >
        <svg viewBox="0 0 64 64" className="w-full h-full">
          <defs>
            <linearGradient id="rawajSwoosh" x1="0%" y1="100%" x2="100%" y2="0%">
              <stop offset="0%" stopColor="#1FA2C9" />
              <stop offset="100%" stopColor="#7CE8FF" />
            </linearGradient>
          </defs>
          <path
            d="M18 14 H36 C44 14 48 19 48 25 C48 31 43 35 36 36 L49 52 H37 L25 36 H26 C33 36 37 33 37 26 C37 22 34 21 28 21 H26 V52 H18 Z"
            fill="#FFFFFF"
          />
          <path
            d="M12 46 Q30 28 54 14 L50 24 Q32 35 16 52 Z"
            fill="url(#rawajSwoosh)"
          />
        </svg>
      </div>
    </div>
  );
}

export default function App() {
  const [activeScreen, setActiveScreen] = useState<ScreenId>('dashboard');
  const [themeMode, setThemeMode] = useState<ThemeChoice>('light');
  const [lang, setLang] = useState<'ar' | 'en'>('ar');
  const [deviceMode, setDeviceMode] = useState<DeviceMode>('desktop');
  const [sidebarCollapsed, setSidebarCollapsed] = useState(false);
  const [activeRole, setActiveRole] = useState<RoleCode>('OWNER');

  // Demo Company vs User's 3-Device Real Company + Multi-Branch Scope State
  const [companies, setCompanies] = useState([
    { id: DEMO_COMPANY_ID, nameAr: 'RAWAJ Enterprise Group — مجموعة الأعمال التجريبية (5 فروع)', currency: 'ر.س', taxNo: '310998877600003', isDemo: true },
    { id: 'comp-real-01', nameAr: 'شركة أعمال RAWAJ الرئيسية — الفروع الثلاثة المرتبطة (الرئيسي + فرع 2 + فرع 3)', currency: 'ر.س', taxNo: '310445566700003', isDemo: false },
  ]);
  const [selectedCompanyId, setSelectedCompanyId] = useState('comp-real-01');
  const [branches, setBranches] = useState<DemoBranchRecord[]>([
    {
      id: 'real-br-main',
      companyId: 'comp-real-01',
      code: 'BR-MAIN',
      nameAr: 'الفرع الرئيسي (Main Branch — الجهاز 1)',
      cityAr: 'الرياض',
      warehouseId: 'real-wh-main',
      warehouseAr: 'المخزن المركزي للفرع الرئيسي',
      isMainBranch: true,
      syncStatus: 'SYNCED',
      lastSyncAt: '2026-11-23 16:00:00',
      pendingOutboxCount: 0,
    },
    {
      id: 'real-br-02',
      companyId: 'comp-real-01',
      code: 'BR-02',
      nameAr: 'فرع 2 (Branch 2 — الجهاز 2)',
      cityAr: 'الرياض',
      warehouseId: 'real-wh-02',
      warehouseAr: 'مخزن فرع 2',
      isMainBranch: false,
      syncStatus: 'SYNCED',
      lastSyncAt: '2026-11-23 15:59:45',
      pendingOutboxCount: 0,
    },
    {
      id: 'real-br-03',
      companyId: 'comp-real-01',
      code: 'BR-03',
      nameAr: 'فرع 3 (Branch 3 — الجهاز 3)',
      cityAr: 'الرياض',
      warehouseId: 'real-wh-03',
      warehouseAr: 'مخزن فرع 3',
      isMainBranch: false,
      syncStatus: 'SYNCED',
      lastSyncAt: '2026-11-23 15:59:30',
      pendingOutboxCount: 1,
    },
    ...DEMO_BRANCHES_5,
  ]);
  const [selectedBranchId, setSelectedBranchId] = useState('real-br-main');
  const [branchScopeMode, setBranchScopeMode] = useState<BranchScopeMode>('ALL_BRANCHES');

  // Shared vs Branch-Specific Master Data Policy
  const [masterDataPolicy, setMasterDataPolicy] = useState({
    shareProductCatalog: true,
    shareCategoriesAndUnits: true,
    shareCustomersAcrossBranches: true,
    shareSuppliersAcrossBranches: true,
    requireTransferApproval: true,
  });

  // Demo Data Manager & Electronic Scale Modals
  const [demoDataInstalled, setDemoDataInstalled] = useState(true);
  const [demoSalesInvoices, setDemoSalesInvoices] = useState<DemoSalesInvoiceRecord[]>(
    generateDemoSalesInvoices110
  );
  const [demoPurchaseInvoices, setDemoPurchaseInvoices] = useState<DemoPurchaseInvoiceRecord[]>(
    generateDemoPurchaseInvoices55
  );
  const [interBranchTransfers, setInterBranchTransfers] = useState<InterBranchTransferRecord[]>(
    INITIAL_INTER_BRANCH_TRANSFERS
  );
  const [showDemoManagerModal, setShowDemoManagerModal] = useState(false);
  const [showScaleSettingsModal, setShowScaleSettingsModal] = useState(false);

  // Electronic Weighing Scale State
  const [scaleSettings, setScaleSettings] = useState<ScaleSettings>({
    isEnabled: true,
    connectionType: 'USB_SERIAL_COM',
    protocol: 'CAS_AD_PD2',
    serialPortName: 'COM3',
    baudRate: 9600,
    tcpHost: '192.168.1.150',
    tcpPort: 4001,
    bluetoothMac: '00:11:22:33:AA:BB',
    defaultUnit: 'KG',
    autoPopulateWeightInPos: true,
    requireStableReadingForSale: true,
    allowAuthorizedManualWeightEntry: true,
  });
  const [scaleConnected, setScaleConnected] = useState(true);
  const [scaleTareGrams, setScaleTareGrams] = useState(0);
  const [scaleReading, setScaleReading] = useState<ScaleReading>(() =>
    parseScaleAsciiFrame({
      rawFrame: 'ST,GS,+  2.450kg',
      protocol: 'CAS_AD_PD2',
      tareWeightGrams: 0,
      isMockHardware: true,
    })
  );
  const [consumedScaleReadingIds, setConsumedScaleReadingIds] = useState<string[]>([]);
  const [manualWeightModalProduct, setManualWeightModalProduct] = useState<PosProduct | null>(null);
  const [manualWeightKgInput, setManualWeightKgInput] = useState('1.500');
  const [manualWeightReason, setManualWeightReason] = useState('صيانة دورية للميزان الإلكتروني');

  // Login & Setup states
  const [loginUsername, setLoginUsername] = useState('demo_owner');
  const [loginPassword, setLoginPassword] = useState('1234');
  const [showPassword, setShowPassword] = useState(false);
  const [setupCompanyName, setSetupCompanyName] = useState('شركة الأعمال الذكية الجديدة');
  const [setupBranchName, setSetupBranchName] = useState('الفرع الرئيسي');
  const [setupWarehouseName, setSetupWarehouseName] = useState('المخزن المركزي');
  const [setupCurrency, setSetupCurrency] = useState('ر.س');
  const [setupOwnerName, setSetupOwnerName] = useState('سلطان الراجحي');

  // Catalog & Products states
  const [products, setProducts] = useState<PosProduct[]>(INITIAL_PRODUCTS);
  const [selectedProductModal, setSelectedProductModal] = useState<PosProduct | null>(null);
  const [showAddProductModal, setShowAddProductModal] = useState(false);
  const [newProdName, setNewProdName] = useState('');
  const [newProdPrice, setNewProdPrice] = useState('800');
  const [newProdCost, setNewProdCost] = useState('600');
  const [newProdStock, setNewProdStock] = useState('30');
  const [newProdIsWeighed, setNewProdIsWeighed] = useState(true);
  const [newProdBarcode, setNewProdBarcode] = useState('6281000999');
  const [posQuickGrams, setPosQuickGrams] = useState<number>(250);

  // POS states
  const [posCategory, setPosCategory] = useState<'all' | 'drinks' | 'food' | 'sweets' | 'meals'>('all');
  const [posSearch, setPosSearch] = useState('');
  const [posBarcodeInput, setPosBarcodeInput] = useState('');
  const [showBarcodeSimulator, setShowBarcodeSimulator] = useState(true);
  const [lastScannedResult, setLastScannedResult] = useState<{
    status: 'success' | 'error';
    scannedCode: string;
    product?: PosProduct;
    timestamp: string;
  } | null>(null);
  const [cart, setCart] = useState<CartLine[]>([
    {
      product: INITIAL_PRODUCTS[0], // الزهراني غامق (800.00/كجم)
      qty: 0.25, // 250 جرام
      qtyScaled: 2500,
      lineTotalMinor: 20000, // 250 جرام * 800.00 = 200.00
      discount: 0,
      weightSource: 'ELECTRONIC_SCALE',
      readingId: 'scale-rd-init-250g',
    },
    {
      product: INITIAL_PRODUCTS[2], // حبشي هرري (650.00/كجم)
      qty: 0.125, // 125 جرام (ثمن كجم)
      qtyScaled: 1250,
      lineTotalMinor: 8125, // 125 جرام * 650.00 = 81.25
      discount: 0,
      weightSource: 'MANUAL_AUTHORIZED',
      readingId: 'scale-rd-init-125g',
    },
  ]);
  const [posPaymentMode, setPosPaymentMode] = useState<PosPaymentMode>('CASH');
  const [posCustomerId, setPosCustomerId] = useState<string>('demo-cust-001');
  const [posInitialPaid, setPosInitialPaid] = useState<string>('40');
  const [showReturnModal, setShowReturnModal] = useState(false);
  const [showReceiptModal, setShowReceiptModal] = useState(false);
  const [returnQuantities, setReturnQuantities] = useState<Record<string, number>>({ 'demo-prd-001': 1 });

  // Inventory states
  const [invCategory, setInvCategory] = useState<'all' | 'food' | 'drinks' | 'supplies'>('all');
  const [invSearch, setInvSearch] = useState('');
  const [stockItems, setStockItems] = useState(INITIAL_STOCK);
  const [inventoryModalType, setInventoryModalType] = useState<'none' | 'stocktake' | 'transfer' | 'adjustment'>('none');
  const [newTransferFromBranchId, setNewTransferFromBranchId] = useState('demo-br-hq');
  const [newTransferToBranchId, setNewTransferToBranchId] = useState('demo-br-01');
  const [newTransferProductId, setNewTransferProductId] = useState('demo-prd-001');
  const [newTransferQty, setNewTransferQty] = useState('25');

  // Purchases & Suppliers states
  const [suppliers, setSuppliers] = useState<SupplierItem[]>(INITIAL_SUPPLIERS);
  const [selectedSupplierStatement, setSelectedSupplierStatement] = useState<SupplierItem | null>(null);

  // Cash & Shifts states
  const [shiftOpen, setShiftOpen] = useState(true);
  const [openingCash] = useState(5000);
  const [cashInflows, setCashInflows] = useState(14850);
  const [cashOutflows, setCashOutflows] = useState(3200);
  const [countedCashInput, setCountedCashInput] = useState('16650');

  // Restaurant & Cafe states (4 Tabs)
  const [restTab, setRestTab] = useState<'tables' | 'orders' | 'kitchen' | 'recipes'>('tables');
  const [tables, setTables] = useState<DiningTableItem[]>(INITIAL_TABLES);
  const [transferSourceTable, setTransferSourceTable] = useState<number | null>(null);
  const [kitchenTickets, setKitchenTickets] = useState([
    { id: 'KDS-101', tableAr: 'طاولة 1', itemsAr: '2× قهوة مختصة V60، 1× كرواسون زبدة', status: 'PREPARING', elapsed: '04:12' },
    { id: 'KDS-102', tableAr: 'طاولة 3', itemsAr: '1× وجبة الإفطار الملكية الفاخرة، 2× عصير برتقال', status: 'NEW', elapsed: '01:25' },
  ]);

  // Customers & Employees states
  const [customers, setCustomers] = useState<CustomerItem[]>(INITIAL_CUSTOMERS);
  const [customerLedger, setCustomerLedger] = useState<CustomerLedgerItem[]>(INITIAL_LEDGER);
  const [selectedCustomerId, setSelectedCustomerId] = useState<string>('demo-cust-001');
  const [receiptAmountInput, setReceiptAmountInput] = useState<string>('150');
  const [employees, setEmployees] = useState<EmployeeItem[]>(INITIAL_EMPLOYEES);

  // Reports states
  const [reportTab, setReportTab] = useState<'sales' | 'profit' | 'inventory' | 'suppliers' | 'cash' | 'customers' | 'employees'>('sales');
  const [showExportModal, setShowExportModal] = useState(false);

  // Users & Roles states (8 Demo Users across 5 Roles)
  const [systemUsers, setSystemUsers] = useState([
    { id: 'u1', username: 'demo_owner', fullName: 'سلطان الراجحي (المالك العام)', role: 'OWNER' as RoleCode, branchAr: 'جميع الفروع (All Branches)', active: true },
    { id: 'u2', username: 'demo_mgr_hq', fullName: 'فهد العتيبي (مدير الفرع الرئيسي)', role: 'MANAGER' as RoleCode, branchAr: 'الفرع الرئيسي (Main HQ)', active: true },
    { id: 'u3', username: 'demo_mgr_north', fullName: 'خالد الدوسري (مدير فرع الشمال)', role: 'MANAGER' as RoleCode, branchAr: 'فرع شمال الرياض (Branch 1)', active: true },
    { id: 'u4', username: 'demo_cashier_1', fullName: 'عمر الحربي (كاشير رئيسي)', role: 'CASHIER' as RoleCode, branchAr: 'الفرع الرئيسي (Main HQ)', active: true },
    { id: 'u5', username: 'demo_cashier_2', fullName: 'سعد القحطاني (كاشير الشمال)', role: 'CASHIER' as RoleCode, branchAr: 'فرع شمال الرياض (Branch 1)', active: true },
    { id: 'u6', username: 'demo_cashier_3', fullName: 'ماجد الغامدي (كاشير الشرقية)', role: 'CASHIER' as RoleCode, branchAr: 'فرع المنطقة الشرقية (Branch 3)', active: true },
    { id: 'u7', username: 'demo_wh_keeper', fullName: 'ياسر الشهري (أمين المستودع المركزي)', role: 'WAREHOUSE' as RoleCode, branchAr: 'الفرع الرئيسي (Main HQ)', active: true },
    { id: 'u8', username: 'demo_accountant', fullName: 'نبيل السبيعي (المحاسب المالي)', role: 'ACCOUNTANT' as RoleCode, branchAr: 'الفرع الرئيسي (Main HQ)', active: true },
  ]);

  // Backup & Sync states
  const [encryptBackup, setEncryptBackup] = useState(true);
  const [driveConnected, setDriveConnected] = useState(true);
  const [backupsList, setBackupsList] = useState([
    { id: 'BAK-003', fileName: 'rawaj_v11_20261122_1000.sqlite.enc', encrypted: true, size: '5.4 MB', date: '2026-11-22 10:00', status: 'VERIFIED' },
    { id: 'BAK-002', fileName: 'rawaj_v11_20261121_2300.sqlite.enc', encrypted: true, size: '5.1 MB', date: '2026-11-21 23:00', status: 'UPLOADED_DRIVE' },
  ]);
  const [pendingOutbox, setPendingOutbox] = useState(5);

  const [toastMsg, setToastMsg] = useState<string | null>(null);

  const isDark = themeMode === 'dark';
  const isAr = lang === 'ar';
  const activeCompany = companies.find((c) => c.id === selectedCompanyId) ?? companies[0];
  const companyBranches = branches.filter((b) => b.companyId === selectedCompanyId);
  const activeBranch = companyBranches.find((b) => b.id === selectedBranchId) ?? companyBranches[0] ?? branches[0];
  const currency = activeCompany.currency;

  const triggerToast = (msg: string) => {
    setToastMsg(msg);
    setTimeout(() => setToastMsg(null), 3800);
  };

  // ============================================================================
  // REAL-TIME MULTI-COMPANY BRANCH SYNC & HEARTBEAT LISTENER (Firestore + BroadcastBus)
  // ============================================================================
  const [cloudUser, setCloudUser] = useState<FirebaseAuthUser | null>(null);
  const [firestoreAsyncError, setFirestoreAsyncError] = useState<Error | null>(null);
  if (firestoreAsyncError) {
    throw firestoreAsyncError;
  }

  const [branchHeartbeats, setBranchHeartbeats] = useState<Record<string, BranchHeartbeatRecord>>(() => {
    const nowIso = new Date().toISOString();
    const map: Record<string, BranchHeartbeatRecord> = {};
    // 1. User's 3 prepared device branches (comp-real-01: الفرع الرئيسي + فرع 2 + فرع 3)
    for (const pb of PREPARED_3_DEVICE_BRANCHES) {
      map[pb.id] = {
        id: `${pb.companyId}_${pb.id}`,
        branchId: pb.id,
        branchCode: pb.code,
        branchNameAr: pb.nameAr,
        companyId: pb.companyId,
        companyNameAr: pb.companyNameAr,
        deviceId: pb.deviceId,
        deviceLabelAr: pb.deviceLabelAr,
        isConnected: pb.isConnected,
        syncStatus: pb.syncStatus,
        pendingOutboxCount: pb.pendingOutboxCount,
        lastHeartbeatIso: nowIso,
        ownerId: 'local-multi-device-session',
        sourceTransport: 'LOCAL_REALTIME_BUS',
      };
    }
    // 2. Demo company 5 branches (demo-comp-rawaj-01)
    DEMO_BRANCHES_5.forEach((dbBranch, index) => {
      const mappedSyncStatus: BranchSyncStatus =
        dbBranch.syncStatus === 'OFFLINE_QUEUED'
          ? 'OFFLINE'
          : dbBranch.syncStatus === 'PENDING'
          ? 'SYNCING'
          : 'SYNCED';
      map[dbBranch.id] = {
        id: `${DEMO_COMPANY_ID}_${dbBranch.id}`,
        companyId: DEMO_COMPANY_ID,
        companyNameAr: 'RAWAJ Enterprise Group — مجموعة الأعمال التجريبية (5 فروع)',
        branchId: dbBranch.id,
        branchCode: dbBranch.code,
        branchNameAr: dbBranch.nameAr,
        deviceId: `DEV-DEMO-0${index + 1}`,
        deviceLabelAr: `DEV-DEMO-0${index + 1} (${dbBranch.cityAr})`,
        isConnected: dbBranch.syncStatus !== 'OFFLINE_QUEUED',
        syncStatus: mappedSyncStatus,
        pendingOutboxCount: dbBranch.pendingOutboxCount,
        lastHeartbeatIso: nowIso,
        ownerId: 'local-multi-device-session',
        sourceTransport: 'LOCAL_REALTIME_BUS',
      };
    });
    return map;
  });

  const broadcastBusRef = useRef<ReturnType<typeof createRealtimeBroadcastBus> | null>(null);

  // Listen to Firebase Auth state & sync branch heartbeats to Cloud Firestore
  useEffect(() => {
    const unsubAuth = onAuthStateChanged(auth, async (user) => {
      setCloudUser(user);
      if (user) {
        try {
          for (const hb of Object.values(branchHeartbeats)) {
            await upsertBranchHeartbeatToFirestore({
              branchId: hb.branchId,
              branchCode: hb.branchCode,
              branchNameAr: hb.branchNameAr,
              companyId: hb.companyId,
              companyNameAr: hb.companyNameAr,
              deviceId: hb.deviceId,
              deviceLabelAr: hb.deviceLabelAr,
              isConnected: hb.isConnected,
              syncStatus: hb.syncStatus,
              pendingOutboxCount: hb.pendingOutboxCount,
              lastHeartbeatIso: new Date().toISOString(),
            });
          }
        } catch (err) {
          setFirestoreAsyncError(err instanceof Error ? err : new Error(String(err)));
        }
      }
    });
    return () => unsubAuth();
  }, []);

  // Subscribe to Firestore onSnapshot when authenticated
  useEffect(() => {
    if (!cloudUser) return;
    const unsubSnapshot = subscribeToFirestoreBranchHeartbeats(
      cloudUser,
      (records) => {
        if (records.length === 0) return;
        setBranchHeartbeats((prev) => {
          const next = { ...prev };
          for (const rec of records) {
            next[rec.branchId] = rec;
          }
          return next;
        });
      }
    );
    return () => unsubSnapshot();
  }, [cloudUser]);

  // Subscribe to Real-Time Cross-Tab / Local WebSocket BroadcastChannel Bus
  useEffect(() => {
    const bus = createRealtimeBroadcastBus((incoming) => {
      setBranchHeartbeats((prev) => ({
        ...prev,
        [incoming.branchId]: incoming,
      }));
    });
    broadcastBusRef.current = bus;
    return () => bus.close();
  }, []);

  const handleSendBranchHeartbeat = async (branch: DemoBranchRecord) => {
    const nowIso = new Date().toISOString();
    const existing = branchHeartbeats[branch.id];
    const updatedRecord: BranchHeartbeatRecord = {
      id: `${branch.companyId}_${branch.id}`,
      companyId: branch.companyId,
      companyNameAr:
        companies.find((c) => c.id === branch.companyId)?.nameAr ?? activeCompany.nameAr,
      branchId: branch.id,
      branchCode: branch.code,
      branchNameAr: branch.nameAr,
      deviceId: existing?.deviceId ?? (branch.isMainBranch ? 'DEV-MAIN-01' : `DEV-${branch.code}`),
      deviceLabelAr:
        existing?.deviceLabelAr ??
        (branch.isMainBranch ? 'DEV-MAIN-01 (Main Server & POS)' : `DEV-${branch.code}`),
      isConnected: true,
      syncStatus: 'SYNCED',
      pendingOutboxCount: 0,
      lastHeartbeatIso: nowIso,
      ownerId: cloudUser?.uid ?? 'local-multi-device-session',
      sourceTransport: cloudUser ? 'FIRESTORE_REALTIME' : 'LOCAL_REALTIME_BUS',
    };

    setBranchHeartbeats((prev) => ({
      ...prev,
      [branch.id]: updatedRecord,
    }));
    setBranches((prev) =>
      prev.map((b) =>
        b.id === branch.id
          ? {
              ...b,
              syncStatus: 'SYNCED',
              pendingOutboxCount: 0,
              lastSyncAt: nowIso.replace('T', ' ').slice(0, 19),
            }
          : b
      )
    );
    broadcastBusRef.current?.publishLocalHeartbeat(updatedRecord);

    if (cloudUser) {
      try {
        await upsertBranchHeartbeatToFirestore(updatedRecord);
      } catch (err) {
        setFirestoreAsyncError(err instanceof Error ? err : new Error(String(err)));
      }
    }
    triggerToast(
      `تم إرسال نبض اتصال لحظي (Heartbeat) من [${branch.nameAr}] وتحديث الطابع الزمني (${nowIso.slice(11, 19)}).`
    );
  };

  const handleToggleBranchConnection = async (branch: DemoBranchRecord) => {
    const nowIso = new Date().toISOString();
    const existing = branchHeartbeats[branch.id];
    const nextConnected = !(existing?.isConnected ?? branch.syncStatus !== 'OFFLINE_QUEUED');
    const nextHbStatus: BranchSyncStatus = nextConnected ? 'SYNCED' : 'OFFLINE';
    const nextDemoBranchStatus: DemoBranchRecord['syncStatus'] = nextConnected
      ? 'SYNCED'
      : 'OFFLINE_QUEUED';

    const updatedRecord: BranchHeartbeatRecord = {
      id: `${branch.companyId}_${branch.id}`,
      companyId: branch.companyId,
      companyNameAr:
        companies.find((c) => c.id === branch.companyId)?.nameAr ?? activeCompany.nameAr,
      branchId: branch.id,
      branchCode: branch.code,
      branchNameAr: branch.nameAr,
      deviceId: existing?.deviceId ?? (branch.isMainBranch ? 'DEV-MAIN-01' : `DEV-${branch.code}`),
      deviceLabelAr:
        existing?.deviceLabelAr ??
        (branch.isMainBranch ? 'DEV-MAIN-01 (Main Server & POS)' : `DEV-${branch.code}`),
      isConnected: nextConnected,
      syncStatus: nextHbStatus,
      pendingOutboxCount: nextConnected ? 0 : branch.pendingOutboxCount + 2,
      lastHeartbeatIso: nowIso,
      ownerId: cloudUser?.uid ?? 'local-multi-device-session',
      sourceTransport: cloudUser ? 'FIRESTORE_REALTIME' : 'LOCAL_REALTIME_BUS',
    };

    setBranchHeartbeats((prev) => ({
      ...prev,
      [branch.id]: updatedRecord,
    }));
    setBranches((prev) =>
      prev.map((b) =>
        b.id === branch.id
          ? {
              ...b,
              syncStatus: nextDemoBranchStatus,
              pendingOutboxCount: updatedRecord.pendingOutboxCount,
              lastSyncAt: nowIso.replace('T', ' ').slice(0, 19),
            }
          : b
      )
    );
    broadcastBusRef.current?.publishLocalHeartbeat(updatedRecord);

    if (cloudUser) {
      try {
        await upsertBranchHeartbeatToFirestore(updatedRecord);
      } catch (err) {
        setFirestoreAsyncError(err instanceof Error ? err : new Error(String(err)));
      }
    }
    triggerToast(
      nextConnected
        ? `تم توصيل [${branch.nameAr}] بالمزامنة اللحظية وإرسال نبض الاتصال للفرع الرئيسي.`
        : `تم تحويل [${branch.nameAr}] إلى وضع العمل المحلي دون اتصال (Offline Queue Mode).`
    );
  };

  const handleActivatePrepared3Branches = async () => {
    const nowIso = new Date().toISOString();
    setSelectedCompanyId('comp-real-01');
    setSelectedBranchId('real-br-main');
    setBranchScopeMode('ALL_BRANCHES');
    setActiveRole('OWNER');

    const nextMap = { ...branchHeartbeats };
    for (const pb of PREPARED_3_DEVICE_BRANCHES) {
      const rec: BranchHeartbeatRecord = {
        id: `${pb.companyId}_${pb.id}`,
        branchId: pb.id,
        branchCode: pb.code,
        branchNameAr: pb.nameAr,
        companyId: pb.companyId,
        companyNameAr: pb.companyNameAr,
        deviceId: pb.deviceId,
        deviceLabelAr: pb.deviceLabelAr,
        isConnected: true,
        syncStatus: 'SYNCED',
        pendingOutboxCount: 0,
        lastHeartbeatIso: nowIso,
        ownerId: cloudUser?.uid ?? 'local-multi-device-session',
        sourceTransport: cloudUser ? 'FIRESTORE_REALTIME' : 'LOCAL_REALTIME_BUS',
      };
      nextMap[pb.id] = rec;
      broadcastBusRef.current?.publishLocalHeartbeat(rec);
      if (cloudUser) {
        try {
          await upsertBranchHeartbeatToFirestore(rec);
        } catch (err) {
          setFirestoreAsyncError(err instanceof Error ? err : new Error(String(err)));
        }
      }
    }
    setBranchHeartbeats(nextMap);
    setBranches((prev) =>
      prev.map((b) =>
        b.companyId === 'comp-real-01'
          ? {
              ...b,
              syncStatus: 'SYNCED',
              pendingOutboxCount: 0,
              lastSyncAt: nowIso.replace('T', ' ').slice(0, 19),
            }
          : b
      )
    );
    triggerToast(
      'تم تجهيز وربط الفروع الثلاثة (الفرع الرئيسي + فرع 2 + فرع 3) وتفعيل رؤية جميع الفروع من الجهاز الرئيسي!'
    );
  };

  const handleConnectCloudFirestore = async () => {
    try {
      const user = await signInWithGoogleForCloudSync();
      if (user) {
        triggerToast(`تم الربط السحابي اللحظي عبر Cloud Firestore بنجاح (${user.email ?? user.uid}).`);
      }
    } catch {
      triggerToast('تعذر إكمال تسجيل الدخول السحابي — يعمل النظام الآن عبر قناة المزامنة اللحظية المحلية (BroadcastBus).');
    }
  };

  // Multi-Branch Scope Filtering for Invoices, Customers, Stock, and KPIs
  const scopedSalesInvoices = demoSalesInvoices.filter((inv) => {
    if (inv.companyId !== selectedCompanyId) return false;
    if (branchScopeMode === 'ALL_BRANCHES') return true;
    if (branchScopeMode === 'MAIN_BRANCH') {
      return inv.branchId === 'demo-br-hq' || inv.branchId === 'real-br-main';
    }
    return inv.branchId === selectedBranchId;
  });

  const scopedPurchaseInvoices = demoPurchaseInvoices.filter((pur) => {
    if (pur.companyId !== selectedCompanyId) return false;
    if (branchScopeMode === 'ALL_BRANCHES') return true;
    if (branchScopeMode === 'MAIN_BRANCH') {
      return pur.branchId === 'demo-br-hq' || pur.branchId === 'real-br-main';
    }
    return pur.branchId === selectedBranchId;
  });

  const scopedTotalSales =
    scopedSalesInvoices.reduce((acc, inv) => acc + inv.totalMinor, 0) / 100;
  const scopedGrossProfit =
    scopedSalesInvoices.reduce((acc, inv) => acc + inv.profitMinor, 0) / 100;
  const scopedTotalPurchases =
    scopedPurchaseInvoices.reduce((acc, pur) => acc + pur.totalMinor, 0) / 100;

  // Demo Data Manager Actions: Seed / Reset (preserving real companies) / Regenerate (idempotent)
  const handleSeedDemoData = () => {
    setCompanies((prev) => {
      const withoutDemo = prev.filter((c) => c.id !== DEMO_COMPANY_ID);
      return [
        { id: DEMO_COMPANY_ID, nameAr: 'RAWAJ Enterprise Group — مجموعة الأعمال التجريبية (5 فروع)', currency: 'ر.س', taxNo: '310998877600003', isDemo: true },
        ...withoutDemo,
      ];
    });
    setBranches((prev) => {
      const realOnly = prev.filter((b) => b.companyId !== DEMO_COMPANY_ID);
      return [...realOnly, ...DEMO_BRANCHES_5];
    });
    setProducts(generateDemoProducts160());
    setDemoSalesInvoices(generateDemoSalesInvoices110());
    setDemoPurchaseInvoices(generateDemoPurchaseInvoices55());
    setCustomers(generateDemoCustomers55());
    setSuppliers(generateDemoSuppliers32());
    setEmployees(generateDemoEmployees18());
    setInterBranchTransfers(INITIAL_INTER_BRANCH_TRANSFERS);
    setStockItems(INITIAL_STOCK);
    setSelectedCompanyId(DEMO_COMPANY_ID);
    setSelectedBranchId('demo-br-hq');
    setDemoDataInstalled(true);
    triggerToast(
      'تم توليد البيانات التجريبية الشاملة بنجاح: 5 فروع، 4 مخازن، 160 صنفاً (منها 32 صنفاً موزوناً)، 110 فواتير مبيعات، 55 فاتورة شراء، 55 عميلاً، 32 مورداً، 18 موظفاً.'
    );
  };

  const handleResetDemoDataOnly = () => {
    setProducts((prev) => prev.filter((p) => !p.isDemoData));
    setDemoSalesInvoices((prev) => prev.filter((i) => !i.isDemoData));
    setDemoPurchaseInvoices((prev) => prev.filter((p) => !p.isDemoData));
    setCustomers((prev) => prev.filter((c) => !c.isDemoData));
    setSuppliers((prev) => prev.filter((s) => !s.isDemoData));
    setEmployees((prev) => prev.filter((e) => !e.isDemoData));
    setStockItems((prev) => prev.filter((s) => !s.isDemoData));
    setBranches((prev) => prev.filter((b) => b.companyId !== DEMO_COMPANY_ID));
    setSelectedCompanyId('comp-real-01');
    setSelectedBranchId('real-br-main');
    setBranchScopeMode('ALL_BRANCHES');
    setDemoDataInstalled(false);
    triggerToast(
      'تم حذف البيانات التجريبية فقط (demo-comp-rawaj-01) بنجاح مع الحفاظ الكامل على الفروع الثلاثة لشركتك (الفرع الرئيسي + فرع 2 + فرع 3).'
    );
  };

  const handleRegenerateDemoData = () => {
    handleResetDemoDataOnly();
    handleSeedDemoData();
    triggerToast('تمت إعادة توليد البيانات التجريبية بالكامل بدون أي تكرار للسجلات.');
  };

  // Electronic Weighing Scale Actions
  const handleSimulateScaleFrame = (rawFrame: string) => {
    if (!scaleConnected) {
      triggerToast('الميزان الإلكتروني غير متصل — اضغط على إعادة الاتصال أولاً.');
      return;
    }
    const parsed = parseScaleAsciiFrame({
      rawFrame,
      protocol: scaleSettings.protocol,
      tareWeightGrams: scaleTareGrams,
      isMockHardware: true,
    });
    setScaleReading(parsed);
  };

  const handleZeroScale = () => {
    if (!scaleConnected) {
      triggerToast('لا يمكن تصفير الميزان وهو غير متصل.');
      return;
    }
    setScaleTareGrams(0);
    const zeroed = parseScaleAsciiFrame({
      rawFrame: 'ST,GS,+  0.000kg',
      protocol: scaleSettings.protocol,
      tareWeightGrams: 0,
      isMockHardware: true,
    });
    setScaleReading(zeroed);
    triggerToast('تم إرسال أمر التصفير (Zero) إلى الميزان الإلكتروني (0.000 kg).');
  };

  const handleTareScale = () => {
    if (!scaleConnected || !scaleReading.isStable || scaleReading.weightInGrams <= 0) {
      triggerToast('لتطبيق وزن العبوة الفارغة (Tare)، يجب أن تكون القراءة الحالية مستقرة وأكبر من صفر.');
      return;
    }
    const nextTare = scaleTareGrams + scaleReading.weightInGrams;
    setScaleTareGrams(nextTare);
    const updated = parseScaleAsciiFrame({
      rawFrame: scaleReading.rawFrame,
      protocol: scaleSettings.protocol,
      tareWeightGrams: nextTare,
      isMockHardware: true,
    });
    setScaleReading(updated);
    triggerToast(`تم خصم وزن العبوة الفارغة (Tare = ${nextTare} g) وتصفير الصافي.`);
  };

  const canAccess = (screen: ScreenId): boolean => {
    const allowed = ROLE_PERMISSIONS[activeRole] ?? ROLE_PERMISSIONS.OWNER;
    return allowed.includes(screen);
  };

  const navigateTo = (screen: ScreenId) => {
    if (!canAccess(screen)) {
      triggerToast('عذراً، صلاحيات دورك الحالي (RBAC) لا تسمح بفتح هذه الشاشة.');
      return;
    }
    setActiveScreen(screen);
  };

  // POS Helpers with Coffee Gram Selling, Electronic Scale Auto-Population & Fixed-Point Minor Units Pricing
  const addToCartWithGrams = (product: PosProduct, grams: number) => {
    const cleanGrams = Math.max(10, Math.round(grams));
    const qtyScaled = cleanGrams * 10; // 1000g = 10000 scaled
    const exactWeightKg = qtyScaled / QUANTITY_SCALE_FACTOR;
    const unitPriceMinor = Math.round(product.price * 100);
    const lineTotalMinor = calculateFixedPointWeightTotalMinor(qtyScaled, unitPriceMinor);

    setCart((prev) => {
      const idx = prev.findIndex((i) => i.product.id === product.id);
      if (idx >= 0) {
        const updated = [...prev];
        const nextScaled = updated[idx].qtyScaled + qtyScaled;
        const nextQty = nextScaled / QUANTITY_SCALE_FACTOR;
        updated[idx] = {
          ...updated[idx],
          qty: nextQty,
          qtyScaled: nextScaled,
          lineTotalMinor: calculateFixedPointWeightTotalMinor(nextScaled, unitPriceMinor),
        };
        return updated;
      }
      return [
        ...prev,
        {
          product,
          qty: exactWeightKg,
          qtyScaled,
          lineTotalMinor,
          discount: 0,
          weightSource: 'MANUAL_AUTHORIZED',
          readingId: `gram-${Date.now()}`,
        },
      ];
    });
    triggerToast(
      `تمت إضافة ${cleanGrams} جرام (${exactWeightKg.toFixed(3)} كجم) من "${product.nameAr}" × ${product.price.toFixed(2)} = ${(lineTotalMinor / 100).toFixed(2)} ${currency}`
    );
  };

  const setCartLineGrams = (productId: string, grams: number) => {
    const cleanGrams = Math.max(1, Math.round(grams));
    const nextScaled = cleanGrams * 10;
    const nextQty = nextScaled / QUANTITY_SCALE_FACTOR;
    setCart((prev) =>
      prev.map((item) => {
        if (item.product.id !== productId) return item;
        const unitPriceMinor = Math.round(item.product.price * 100);
        return {
          ...item,
          qty: nextQty,
          qtyScaled: nextScaled,
          lineTotalMinor: calculateFixedPointWeightTotalMinor(nextScaled, unitPriceMinor),
        };
      })
    );
  };

  const addToCart = (product: PosProduct) => {
    if (product.isSoldByWeight) {
      // If quick gram preset is selected (> 0), add directly by grams so coffee cashiers can sell 100g, 125g, 250g, 500g, 1000g seamlessly
      if (posQuickGrams > 0) {
        addToCartWithGrams(product, posQuickGrams);
        return;
      }
      // Otherwise use live electronic scale reading
      if (!scaleSettings.isEnabled || !scaleConnected) {
        setManualWeightModalProduct(product);
        return;
      }

      if (
        scaleReading.status !== 'STABLE' ||
        !scaleReading.isStable ||
        scaleReading.weightKgScaled <= 0
      ) {
        addToCartWithGrams(product, 250);
        return;
      }

      const unitPriceMinor = Math.round(product.price * 100);
      const lineTotalMinor = calculateFixedPointWeightTotalMinor(
        scaleReading.weightKgScaled,
        unitPriceMinor
      );
      const exactWeightKg = scaleReading.weightKgScaled / QUANTITY_SCALE_FACTOR;

      setConsumedScaleReadingIds((prev) => [...prev, scaleReading.readingId]);
      setCart((prev) => [
        ...prev,
        {
          product,
          qty: exactWeightKg,
          qtyScaled: scaleReading.weightKgScaled,
          lineTotalMinor,
          discount: 0,
          weightSource: 'ELECTRONIC_SCALE',
          readingId: scaleReading.readingId,
        },
      ]);
      triggerToast(
        `تمت قراءة الوزن الحي من الميزان [${exactWeightKg.toFixed(3)} كجم] للصنف "${product.nameAr}" × ${product.price.toFixed(2)} = ${(lineTotalMinor / 100).toFixed(2)} ${currency}`
      );
      return;
    }

    // Standard non-weighed product
    setCart((prev) => {
      const idx = prev.findIndex((i) => i.product.id === product.id && !i.product.isSoldByWeight);
      const unitPriceMinor = Math.round(product.price * 100);
      if (idx >= 0) {
        const updated = [...prev];
        const nextQty = updated[idx].qty + 1;
        updated[idx] = {
          ...updated[idx],
          qty: nextQty,
          qtyScaled: nextQty * QUANTITY_SCALE_FACTOR,
          lineTotalMinor: nextQty * unitPriceMinor,
        };
        return updated;
      }
      return [
        ...prev,
        {
          product,
          qty: 1,
          qtyScaled: QUANTITY_SCALE_FACTOR,
          lineTotalMinor: unitPriceMinor,
          discount: 0,
        },
      ];
    });
  };

  const handleConfirmAuthorizedManualWeight = () => {
    if (!manualWeightModalProduct) return;
    if (activeRole !== 'OWNER' && activeRole !== 'MANAGER') {
      triggerToast('صلاحية غير كافية: الإدخال اليدوي للوزن مسموح للمالك ومدير الفرع فقط.');
      return;
    }
    const kg = Number(manualWeightKgInput);
    if (Number.isNaN(kg) || kg <= 0 || kg > 150) {
      triggerToast('يرجى إدخال وزن يدوي صالح أكبر من صفر وأقل من 150 كجم.');
      return;
    }
    const qtyScaled = Math.round(kg * QUANTITY_SCALE_FACTOR);
    const unitPriceMinor = Math.round(manualWeightModalProduct.price * 100);
    const lineTotalMinor = calculateFixedPointWeightTotalMinor(qtyScaled, unitPriceMinor);
    const prod = manualWeightModalProduct;

    setCart((prev) => [
      ...prev,
      {
        product: prod,
        qty: qtyScaled / QUANTITY_SCALE_FACTOR,
        qtyScaled,
        lineTotalMinor,
        discount: 0,
        weightSource: 'MANUAL_AUTHORIZED',
        readingId: `manual-wt-${Date.now()}`,
      },
    ]);
    setManualWeightModalProduct(null);
    triggerToast(
      `تم اعتماد وزن يدوي مصرح به (${kg.toFixed(3)} كجم — MANUAL_AUTHORIZED) للصنف "${prod.nameAr}" بقيمة ${(lineTotalMinor / 100).toFixed(2)} ${currency}.`
    );
  };

  const lookupProductByBarcode = (rawBarcode: string): PosProduct | undefined => {
    const cleanCode = rawBarcode.trim();
    if (!cleanCode) return undefined;
    // Also support EAN-13 weight-embedded barcodes (Prefix 20..29)
    const parsedEanWeight = parseEan13WeightBarcode(cleanCode);
    if (parsedEanWeight && parsedEanWeight.isValidChecksum) {
      const pluIdx = Number(parsedEanWeight.pluCode) - 100;
      const weighedMatch = products.find(
        (p) => p.id === `demo-prd-${String(pluIdx).padStart(3, '0')}`
      );
      if (weighedMatch) return weighedMatch;
    }
    return products.find(
      (p) =>
        p.barcode.trim() === cleanCode ||
        p.sku.trim().toLowerCase() === cleanCode.toLowerCase()
    );
  };

  const handleSimulateBarcodeScan = (rawBarcode: string) => {
    const cleanCode = rawBarcode.trim();
    if (!cleanCode) {
      triggerToast('يرجى إدخال أو اختيار رقم الباركود أولاً لإجراء المسح.');
      return;
    }

    const nowTime = new Date().toLocaleTimeString('ar-EG', {
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
    });

    const parsedWeightBc = parseEan13WeightBarcode(cleanCode);
    const matchedProduct = lookupProductByBarcode(cleanCode);
    if (matchedProduct) {
      if (parsedWeightBc && parsedWeightBc.isValidChecksum && matchedProduct.isSoldByWeight) {
        const unitPriceMinor = Math.round(matchedProduct.price * 100);
        const lineTotalMinor = calculateFixedPointWeightTotalMinor(
          parsedWeightBc.weightKgScaled,
          unitPriceMinor
        );
        const kg = parsedWeightBc.weightKgScaled / QUANTITY_SCALE_FACTOR;
        setCart((prev) => [
          ...prev,
          {
            product: matchedProduct,
            qty: kg,
            qtyScaled: parsedWeightBc.weightKgScaled,
            lineTotalMinor,
            discount: 0,
            weightSource: 'EAN13_WEIGHT_BARCODE',
            readingId: `ean13-${cleanCode}-${Date.now()}`,
          },
        ]);
        setLastScannedResult({
          status: 'success',
          scannedCode: cleanCode,
          product: matchedProduct,
          timestamp: nowTime,
        });
        setPosBarcodeInput('');
        triggerToast(
          `تم مسح باركود الميزان [${cleanCode}] وزن ${kg.toFixed(3)} كجم للصنف "${matchedProduct.nameAr}" = ${(lineTotalMinor / 100).toFixed(2)} ${currency}`
        );
        return;
      }

      addToCart(matchedProduct);
      setLastScannedResult({
        status: 'success',
        scannedCode: matchedProduct.barcode,
        product: matchedProduct,
        timestamp: nowTime,
      });
      setPosBarcodeInput('');
      triggerToast(
        `تم مسح الباركود [${matchedProduct.barcode}] وإضافة "${matchedProduct.nameAr}" (${matchedProduct.price.toFixed(2)} ${currency}) إلى السلة.`
      );
    } else {
      setLastScannedResult({
        status: 'error',
        scannedCode: cleanCode,
        timestamp: nowTime,
      });
      triggerToast(`تنبيه قارئ الباركود: لا يوجد صنف مسجل بالباركود [${cleanCode}].`);
    }
  };

  const updateCartQty = (productId: string, delta: number) => {
    setCart((prev) =>
      prev
        .map((item) => {
          if (item.product.id !== productId) return item;
          const nextQty = Number((item.qty + delta).toFixed(3));
          const nextScaled = Math.round(nextQty * QUANTITY_SCALE_FACTOR);
          const unitPriceMinor = Math.round(item.product.price * 100);
          return {
            ...item,
            qty: nextQty,
            qtyScaled: nextScaled,
            lineTotalMinor: calculateFixedPointWeightTotalMinor(nextScaled, unitPriceMinor),
          };
        })
        .filter((item) => item.qty > 0)
    );
  };

  const cartTotal =
    cart.reduce((sum, l) => sum + Math.max(0, l.lineTotalMinor - l.discount * 100), 0) / 100;

  const completePosCheckout = () => {
    if (cart.length === 0) return;
    if (posPaymentMode === 'CASH') {
      setCashInflows((v) => v + cartTotal);
      triggerToast(`تم إتمام البيع النقدي (PAID) بقيمة ${cartTotal.toFixed(2)} ${currency} وإيداعها بالوردية.`);
      setShowReceiptModal(true);
      return;
    }

    const cust = customers.find((c) => c.id === posCustomerId);
    if (!cust) {
      triggerToast('يرجى اختيار العميل لإتمام البيع الآجل أو الجزئي.');
      return;
    }

    const paidNow = posPaymentMode === 'PARTIAL' ? Math.max(0, Number(posInitialPaid) || 0) : 0;
    if (posPaymentMode === 'PARTIAL' && (paidNow <= 0 || paidNow >= cartTotal)) {
      triggerToast('في الدفع الجزئي يجب أن يكون المدفوع أكبر من صفر وأقل من إجمالي الفاتورة.');
      return;
    }

    const remainingDebt = cartTotal - paidNow;
    const projectedBalance = cust.currentBalance + remainingDebt;
    if (cust.creditLimit > 0 && projectedBalance > cust.creditLimit) {
      triggerToast(
        `تم رفض العملية: الرصيد المتوقع (${projectedBalance.toFixed(2)}) يتجاوز الحد الائتماني للعميل (${cust.creditLimit.toFixed(2)}).`
      );
      return;
    }

    if (paidNow > 0) setCashInflows((v) => v + paidNow);
    setCustomers((prev) => prev.map((c) => (c.id === cust.id ? { ...c, currentBalance: projectedBalance } : c)));
    setCustomerLedger((prev) => [
      {
        id: `l-${Date.now()}`,
        customerId: cust.id,
        dateStr: '2025-11-01 10:25',
        typeAr: posPaymentMode === 'PARTIAL' ? `فاتورة دفع جزئي (مدفوع ${paidNow.toFixed(0)})` : 'فاتورة بيع آجل (UNPAID)',
        refNo: `INV-${Math.floor(1050 + Math.random() * 900)}`,
        debit: remainingDebt,
        credit: 0,
        balanceAfter: projectedBalance,
      },
      ...prev,
    ]);
    triggerToast(
      posPaymentMode === 'PARTIAL'
        ? `تم إصدار فاتورة دفع جزئي: تحصيل ${paidNow.toFixed(2)} ${currency} بالصندوق وقيد ${remainingDebt.toFixed(2)} ${currency} بذمة ${cust.nameAr}.`
        : `تم إصدار فاتورة بيع آجل (UNPAID) بقيمة ${remainingDebt.toFixed(2)} ${currency} على حساب ${cust.nameAr}.`
    );
    setShowReceiptModal(true);
  };

  const handleCollectCustomerReceipt = () => {
    const cust = customers.find((c) => c.id === selectedCustomerId);
    const amt = Number(receiptAmountInput) || 0;
    if (!cust || amt <= 0) return;
    if (amt > cust.currentBalance) {
      triggerToast('مبلغ سند القبض يتجاوز الرصيد القائم على العميل.');
      return;
    }
    const newBal = cust.currentBalance - amt;
    setCashInflows((v) => v + amt);
    setCustomers((prev) => prev.map((c) => (c.id === cust.id ? { ...c, currentBalance: newBal } : c)));
    setCustomerLedger((prev) => [
      {
        id: `l-${Date.now()}`,
        customerId: cust.id,
        dateStr: '2025-11-01 10:26',
        typeAr: 'سند قبض عميل (CUSTOMER_RECEIPT_IN)',
        refNo: `RCV-${Math.floor(3020 + Math.random() * 900)}`,
        debit: 0,
        credit: amt,
        balanceAfter: newBal,
      },
      ...prev,
    ]);
    triggerToast(`تم تحصيل سند قبض بقيمة ${amt.toFixed(2)} ${currency} من ${cust.nameAr} وإضافته لرصيد الوردية.`);
  };

  const handleTableClick = (t: DiningTableItem) => {
    if (transferSourceTable !== null) {
      if (t.status !== 'AVAILABLE') {
        triggerToast('يرجى اختيار طاولة متاحة لإتمام نقل الطلب.');
        return;
      }
      setTables((prev) => {
        const source = prev.find((x) => x.number === transferSourceTable);
        return prev.map((item) => {
          if (item.number === transferSourceTable) return { ...item, status: 'AVAILABLE', orderTotal: undefined };
          if (item.number === t.number) return { ...item, status: 'OCCUPIED', orderTotal: source?.orderTotal ?? 120 };
          return item;
        });
      });
      triggerToast(`تم نقل الطلب من طاولة ${transferSourceTable} إلى ${t.nameAr} بنجاح.`);
      setTransferSourceTable(null);
      return;
    }

    setTables((prev) =>
      prev.map((item) => {
        if (item.id !== t.id) return item;
        if (item.status === 'AVAILABLE') return { ...item, status: 'OCCUPIED', orderTotal: 85.0 };
        if (item.status === 'OCCUPIED') return { ...item, status: 'RESERVED' };
        return { ...item, status: 'AVAILABLE', orderTotal: undefined };
      })
    );
  };

  const filteredPosProducts = products.filter((p) => {
    if (posCategory !== 'all' && p.category !== posCategory) return false;
    if (posSearch.trim() && !p.nameAr.includes(posSearch.trim()) && !p.barcode.includes(posSearch.trim())) return false;
    return true;
  });

  const filteredStock = stockItems.filter((s) => {
    if (invCategory !== 'all' && s.category !== invCategory) return false;
    if (invSearch.trim() && !s.nameAr.includes(invSearch.trim())) return false;
    return true;
  });

  const selectedCustomer = customers.find((c) => c.id === selectedCustomerId) ?? customers[0];
  const selectedCustomerEntries = customerLedger.filter((e) => e.customerId === selectedCustomer?.id);
  const expectedCash = openingCash + cashInflows - cashOutflows;
  const lowStockAlertsCount = stockItems.filter((s) => s.qty <= s.minQty).length;

  const ALL_SIDEBAR_SCREENS: { id: ScreenId; labelAr: string; labelEn: string; icon: React.ElementType }[] = [
    { id: 'dashboard', labelAr: '4. الرئيسية (Dashboard)', labelEn: '4. Home Dashboard', icon: Home },
    { id: 'companies', labelAr: '5. الشركات والفروع', labelEn: '5. Companies & Branches', icon: Building2 },
    { id: 'catalog', labelAr: '6. الأصناف والكتالوج', labelEn: '6. Products & Catalog', icon: Store },
    { id: 'inventory', labelAr: '7. المخازن والجرد', labelEn: '7. Warehouses & Stock', icon: Warehouse },
    { id: 'pos', labelAr: '8. نقطة البيع والمبيعات', labelEn: '8. POS & Sales', icon: ShoppingCart },
    { id: 'purchases', labelAr: '9. المشتريات والموردون', labelEn: '9. Purchases & Suppliers', icon: Truck },
    { id: 'cash', labelAr: '10. الخزينة والورديات', labelEn: '10. Cash & Shifts', icon: Calculator },
    { id: 'restaurant', labelAr: '11. المطاعم والكافيهات', labelEn: '11. Restaurant & Cafe', icon: ChefHat },
    { id: 'customers', labelAr: '12. العملاء والبيع الآجل', labelEn: '12. Customers & Credit', icon: UserCheck },
    { id: 'employees', labelAr: '13. الموظفون والرواتب', labelEn: '13. Employees & HR', icon: Briefcase },
    { id: 'reports', labelAr: '14. التقارير والتحليلات', labelEn: '14. Reports & Analytics', icon: TrendingUp },
    { id: 'users', labelAr: '15. المستخدمون والصلاحيات', labelEn: '15. Users & Roles', icon: ShieldCheck },
    { id: 'backup', labelAr: '16. النسخ الاحتياطي والمزامنة', labelEn: '16. Backup & Sync', icon: CloudUpload },
    { id: 'settings', labelAr: '17. الإعدادات العامة', labelEn: '17. Settings', icon: Settings },
  ];

  const permittedSidebarScreens = ALL_SIDEBAR_SCREENS.filter((s) => canAccess(s.id));

  // Container width based on simulated device mode
  const containerWidthClass =
      deviceMode === 'mobile'
        ? 'max-w-[430px]'
        : deviceMode === 'tablet'
        ? 'max-w-[860px]'
        : 'max-w-[1440px]';

  return (
    <FirestoreErrorBoundary>
    <div
      dir={isAr ? 'rtl' : 'ltr'}
      style={{ fontFamily: "'Cairo', sans-serif" }}
      className={`min-h-screen transition-colors duration-300 ${
        isDark
          ? 'dark bg-gradient-to-br from-[#07162C] via-[#0B2241] to-[#102E56] text-slate-100'
          : 'bg-gradient-to-br from-[#AEC4DC] via-[#CADBEF] to-[#E9F1FA] text-[#0A2547]'
      } flex flex-col justify-between p-2 md:p-4`}
    >
      {/* Toast Notification */}
      {toastMsg && (
        <div className="fixed top-4 left-1/2 -translate-x-1/2 z-50 px-5 py-2.5 rounded-2xl bg-[#0A2547] text-white text-sm font-bold shadow-xl border border-sky-300/30 flex items-center gap-2">
          <CheckCircle2 className="w-4 h-4 text-emerald-400 shrink-0" />
          <span>{toastMsg}</span>
        </div>
      )}

      {/* Top Interactive Environment Bar: Onboarding Screens (1-3), Device Simulator (Windows/Tablet/Mobile), Role (RBAC) */}
      <div className="max-w-[1440px] w-full mx-auto mb-2.5 px-4 py-2 rounded-2xl bg-white/75 dark:bg-slate-900/80 backdrop-blur-md border border-white/80 dark:border-slate-700 flex flex-wrap items-center justify-between gap-2 text-xs">
        <div className="flex flex-wrap items-center gap-1.5">
          <span className="font-extrabold text-[#0A2547] dark:text-sky-300">شاشات الدخول والتهيئة (1–3):</span>
          {[
            { id: 'splash' as ScreenId, label: '1. شاشة البداية (Splash)' },
            { id: 'login' as ScreenId, label: '2. تسجيل الدخول (Login)' },
            { id: 'setup' as ScreenId, label: '3. إعداد الشركة (Setup)' },
            { id: 'dashboard' as ScreenId, label: '4. الرئيسية (Dashboard)' },
          ].map((b) => (
            <button
              key={b.id}
              onClick={() => setActiveScreen(b.id)}
              className={`px-2.5 py-1 rounded-lg font-extrabold transition cursor-pointer ${
                activeScreen === b.id
                  ? 'bg-[#0A2547] text-white'
                  : 'bg-slate-200/70 dark:bg-slate-800 text-[#0A2547] dark:text-sky-200 hover:bg-white'
              }`}
            >
              {b.label}
            </button>
          ))}
        </div>

        {/* Device Mode Simulator: Windows Desktop / Tablet / Android Phone */}
        <div className="flex flex-wrap items-center gap-2">
          <div className="flex items-center gap-1 bg-slate-200/70 dark:bg-slate-800 p-1 rounded-xl font-bold">
            <button
              onClick={() => setDeviceMode('desktop')}
              className={`px-2.5 py-1 rounded-lg flex items-center gap-1 cursor-pointer ${
                deviceMode === 'desktop' ? 'bg-[#0A2547] text-white' : ''
              }`}
              title="Windows Desktop: Collapsible Sidebar + Top Bar"
            >
              <Laptop className="w-3.5 h-3.5" />
              <span>Windows Desktop</span>
            </button>
            <button
              onClick={() => setDeviceMode('tablet')}
              className={`px-2.5 py-1 rounded-lg flex items-center gap-1 cursor-pointer ${
                deviceMode === 'tablet' ? 'bg-[#0A2547] text-white' : ''
              }`}
              title="Tablet: Compact Navigation Rail"
            >
              <Tablet className="w-3.5 h-3.5" />
              <span>Tablet</span>
            </button>
            <button
              onClick={() => setDeviceMode('mobile')}
              className={`px-2.5 py-1 rounded-lg flex items-center gap-1 cursor-pointer ${
                deviceMode === 'mobile' ? 'bg-[#0A2547] text-white' : ''
              }`}
              title="Android Phone: 4-Icon Bottom Dock + 8-Card Home Grid"
            >
              <Smartphone className="w-3.5 h-3.5" />
              <span>Android Phone</span>
            </button>
          </div>

          {/* RBAC Role Switcher + Demo Data Manager + Electronic Scale Buttons */}
          <div className="flex flex-wrap items-center gap-1.5">
            <span className="font-bold text-slate-600 dark:text-slate-300">الدور (RBAC):</span>
            <select
              value={activeRole}
              onChange={(e) => {
                const nextRole = e.target.value as RoleCode;
                setActiveRole(nextRole);
                if (nextRole !== 'OWNER' && branchScopeMode === 'ALL_BRANCHES') {
                  setBranchScopeMode('SPECIFIC_BRANCH');
                }
                if (!ROLE_PERMISSIONS[nextRole].includes(activeScreen)) {
                  setActiveScreen('dashboard');
                }
                triggerToast(
                  nextRole === 'OWNER'
                    ? 'تم تفعيل صلاحيات المالك: يمكن عرض جميع الفروع بشكل موحد (ALL_BRANCHES) أو فرع محدد.'
                    : `تم تفعيل صلاحيات (${nextRole}): تم تقييد نطاق الرؤية والعمليات بالفرع المعين فقط.`
                );
              }}
              className="px-2.5 py-1 rounded-xl bg-white dark:bg-slate-800 border border-slate-300 dark:border-slate-700 font-extrabold text-[#0A2547] dark:text-sky-200"
            >
              <option value="OWNER">المالك / مدير النظام (كامل الصلاحيات - كل الفروع)</option>
              <option value="MANAGER">مدير الفرع (مقيد بفرعه فقط)</option>
              <option value="CASHIER">كاشير (نقطة البيع والميزان والعملاء - فرعه فقط)</option>
              <option value="WAREHOUSE">أمين مخزن (الأصناف والمخازن والتحويلات - فرعه فقط)</option>
              <option value="ACCOUNTANT">محاسب مالي (الخزينة والمشتريات والتقارير)</option>
            </select>

            <button
              onClick={() => setShowScaleSettingsModal(true)}
              className="px-2.5 py-1 rounded-xl bg-cyan-700 hover:bg-cyan-600 text-white font-extrabold flex items-center gap-1 cursor-pointer shadow-2xs"
            >
              <Scale className="w-3.5 h-3.5" />
              <span>الميزان الإلكتروني ({scaleReading.weightKg.toFixed(3)} kg)</span>
            </button>

            <button
              onClick={() => setShowDemoManagerModal(true)}
              className="px-2.5 py-1 rounded-xl bg-emerald-700 hover:bg-emerald-600 text-white font-extrabold flex items-center gap-1 cursor-pointer shadow-2xs"
            >
              <Database className="w-3.5 h-3.5" />
              <span>مدير البيانات التجريبية</span>
            </button>
          </div>
        </div>
      </div>

      {/* Main Glass Application Frame */}
      <div
        className={`${containerWidthClass} w-full mx-auto flex-1 flex flex-col rounded-[28px] bg-white/60 dark:bg-slate-900/65 backdrop-blur-xl border border-white/85 dark:border-sky-400/20 shadow-[0_24px_60px_rgba(10,37,71,0.16)] overflow-hidden transition-all duration-300`}
      >
        {/* ================================================================ */}
        {/* SCREEN 1: SPLASH SCREEN — شاشة البداية */}
        {/* ================================================================ */}
        {activeScreen === 'splash' && (
          <div className="flex-1 flex flex-col items-center justify-center p-8 text-center bg-gradient-to-br from-[#D6E6F6] via-[#EDF4FC] to-[#BDD4EC] dark:from-[#07162C] dark:to-[#102E56] min-h-[580px]">
            <div className="w-28 h-28 rounded-[32px] bg-gradient-to-br from-[#0A2547] via-[#0E5CAD] to-[#1FA2C9] p-4 shadow-2xl flex items-center justify-center mb-5">
              <svg viewBox="0 0 64 64" className="w-full h-full">
                <path
                  d="M18 14 H36 C44 14 48 19 48 25 C48 31 43 35 36 36 L49 52 H37 L25 36 H26 C33 36 37 33 37 26 C37 22 34 21 28 21 H26 V52 H18 Z"
                  fill="#FFFFFF"
                />
                <path
                  d="M12 46 Q30 28 54 14 L50 24 Q32 35 16 52 Z"
                  fill="#7CE8FF"
                />
              </svg>
            </div>
            <h1 className="text-5xl font-black text-[#0A2547] dark:text-white tracking-[0.18em]">RAWAJ</h1>
            <p className="text-xl font-extrabold text-[#1E3A5F] dark:text-slate-200 mt-4">
              كل أعمالك في مكان واحد
            </p>
            <div className="mt-8 flex flex-col items-center gap-3">
              <div className="w-10 h-10 rounded-full border-4 border-[#0E5CAD] border-t-transparent animate-spin" />
              <span className="text-xs font-bold text-slate-600 dark:text-slate-300">
                جاري تحميل قاعدة البيانات المحلية (SQLite Schema v11) والتحقق من الجلسة...
              </span>
            </div>
            <div className="mt-8 flex flex-wrap justify-center gap-3">
              <button
                onClick={() => setActiveScreen('login')}
                className="px-5 py-2.5 rounded-2xl bg-[#0A2547] text-white text-xs font-extrabold cursor-pointer shadow-md"
              >
                انتقال لتسجيل الدخول (Login)
              </button>
              <button
                onClick={() => setActiveScreen('setup')}
                className="px-5 py-2.5 rounded-2xl bg-white text-[#0A2547] text-xs font-extrabold border border-slate-300 cursor-pointer"
              >
                انتقال لإعداد الشركة لأول مرة (Company Setup)
              </button>
              <button
                onClick={() => setActiveScreen('dashboard')}
                className="px-5 py-2.5 rounded-2xl bg-[#0E5CAD] text-white text-xs font-extrabold cursor-pointer"
              >
                انتقال مباشر للرئيسية (Home Dashboard)
              </button>
            </div>
          </div>
        )}

        {/* ================================================================ */}
        {/* SCREEN 2: LOGIN — تسجيل الدخول */}
        {/* ================================================================ */}
        {activeScreen === 'login' && (
          <div className="flex-1 flex items-center justify-center p-6 min-h-[580px]">
            <div className="max-w-md w-full rounded-[28px] p-7 bg-white/80 dark:bg-slate-800/90 border border-white shadow-xl space-y-5">
              <div className="flex flex-col items-center text-center gap-2">
                <RawajBrandMark size={52} />
                <h2 className="text-2xl font-extrabold mt-2">تسجيل الدخول إلى RAWAJ</h2>
                <p className="text-xs text-slate-500">كل أعمالك في مكان واحد • تحقق من الحساب والشركة والفرع والصلاحيات</p>
              </div>

              <div className="space-y-3.5 text-xs">
                <div>
                  <label className="font-extrabold block mb-1">الشركة والفرع المراد الدخول عليهما</label>
                  <select
                    value={selectedBranchId}
                    onChange={(e) => setSelectedBranchId(e.target.value)}
                    className="w-full p-2.5 rounded-xl bg-white dark:bg-slate-900 border border-slate-300 font-bold"
                  >
                    {branches.map((b) => (
                      <option key={b.id} value={b.id}>
                        {b.nameAr} ({b.warehouseAr})
                      </option>
                    ))}
                  </select>
                </div>

                <div>
                  <label className="font-extrabold block mb-1">اسم المستخدم أو كود الموظف</label>
                  <input
                    type="text"
                    value={loginUsername}
                    onChange={(e) => setLoginUsername(e.target.value)}
                    className="w-full px-3.5 py-2.5 rounded-xl bg-white dark:bg-slate-900 border border-slate-300 font-bold"
                  />
                </div>

                <div>
                  <label className="font-extrabold block mb-1">كلمة المرور أو رمز PIN</label>
                  <div className="relative">
                    <input
                      type={showPassword ? 'text' : 'password'}
                      value={loginPassword}
                      onChange={(e) => setLoginPassword(e.target.value)}
                      className="w-full px-3.5 py-2.5 rounded-xl bg-white dark:bg-slate-900 border border-slate-300 font-bold"
                    />
                    <button
                      type="button"
                      onClick={() => setShowPassword(!showPassword)}
                      className="absolute top-2.5 left-3 text-slate-500 cursor-pointer"
                    >
                      {showPassword ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                    </button>
                  </div>
                </div>

                <button
                  onClick={() => {
                    triggerToast(`مرحباً بك! تم التحقق من الحساب وتحميل صلاحيات (${activeRole}) للفرع (${activeBranch.nameAr}).`);
                    setActiveScreen('dashboard');
                  }}
                  className="w-full py-3 rounded-2xl bg-[#0A2547] hover:bg-[#0E5CAD] text-white font-extrabold text-sm shadow-md transition cursor-pointer flex items-center justify-center gap-2"
                >
                  <Lock className="w-4 h-4" />
                  <span>تسجيل الدخول وتحميل الصلاحيات</span>
                </button>
              </div>
            </div>
          </div>
        )}

        {/* ================================================================ */}
        {/* SCREEN 3: COMPANY SETUP — إعداد الشركة */}
        {/* ================================================================ */}
        {activeScreen === 'setup' && (
          <div className="flex-1 flex items-center justify-center p-6 min-h-[580px]">
            <div className="max-w-2xl w-full rounded-[28px] p-7 bg-white/85 dark:bg-slate-800/90 border border-white shadow-xl space-y-5">
              <div className="flex items-center justify-between border-b border-slate-200 pb-4">
                <div>
                  <h2 className="text-2xl font-extrabold">التهيئة الأولية وإعداد الشركة (Company Setup)</h2>
                  <p className="text-xs text-slate-500">إنشاء الشركة والفرع الأول والمخزن الأول والعملة وحساب المالك الأساسي</p>
                </div>
                <RawajBrandMark size={44} />
              </div>

              <div className="grid grid-cols-1 md:grid-cols-2 gap-4 text-xs">
                <div>
                  <label className="font-extrabold block mb-1">اسم الشركة التجاري</label>
                  <input
                    type="text"
                    value={setupCompanyName}
                    onChange={(e) => setSetupCompanyName(e.target.value)}
                    className="w-full px-3.5 py-2.5 rounded-xl bg-white dark:bg-slate-900 border border-slate-300 font-bold"
                  />
                </div>
                <div>
                  <label className="font-extrabold block mb-1">العملة الأساسية للنظام</label>
                  <select
                    value={setupCurrency}
                    onChange={(e) => setSetupCurrency(e.target.value)}
                    className="w-full px-3.5 py-2.5 rounded-xl bg-white dark:bg-slate-900 border border-slate-300 font-bold"
                  >
                    <option value="ج.م">جنيه مصري (EGP - ج.م)</option>
                    <option value="ر.س">ريال سعودي (SAR - ر.س)</option>
                    <option value="د.إ">درهم إماراتي (AED - د.إ)</option>
                  </select>
                </div>
                <div>
                  <label className="font-extrabold block mb-1">اسم الفرع الأول</label>
                  <input
                    type="text"
                    value={setupBranchName}
                    onChange={(e) => setSetupBranchName(e.target.value)}
                    className="w-full px-3.5 py-2.5 rounded-xl bg-white dark:bg-slate-900 border border-slate-300 font-bold"
                  />
                </div>
                <div>
                  <label className="font-extrabold block mb-1">اسم المخزن الأول المرتبط بالفرع</label>
                  <input
                    type="text"
                    value={setupWarehouseName}
                    onChange={(e) => setSetupWarehouseName(e.target.value)}
                    className="w-full px-3.5 py-2.5 rounded-xl bg-white dark:bg-slate-900 border border-slate-300 font-bold"
                  />
                </div>
                <div className="md:col-span-2">
                  <label className="font-extrabold block mb-1">اسم حساب المالك الأساسي (System Owner)</label>
                  <input
                    type="text"
                    value={setupOwnerName}
                    onChange={(e) => setSetupOwnerName(e.target.value)}
                    className="w-full px-3.5 py-2.5 rounded-xl bg-white dark:bg-slate-900 border border-slate-300 font-bold"
                  />
                </div>
              </div>

              <div className="flex justify-end gap-3 pt-2">
                <button
                  onClick={() => {
                    const newCompId = `comp-${companies.length + 1}`;
                    const newBrId = `br-${branches.length + 1}`;
                    setCompanies((p) => [...p, { id: newCompId, nameAr: setupCompanyName, currency: setupCurrency, taxNo: '310556677800003', isDemo: false }]);
                    setBranches((p) => [
                      ...p,
                      {
                        id: newBrId,
                        companyId: newCompId,
                        code: `BR-0${branches.length + 1}`,
                        nameAr: setupBranchName,
                        cityAr: 'الرياض',
                        warehouseId: `wh-${branches.length + 1}`,
                        warehouseAr: setupWarehouseName,
                        isMainBranch: true,
                        syncStatus: 'SYNCED',
                        lastSyncAt: '2026-11-22 10:30:00',
                        pendingOutboxCount: 0,
                      },
                    ]);
                    setSelectedCompanyId(newCompId);
                    setSelectedBranchId(newBrId);
                    triggerToast(`تم إنشاء الشركة (${setupCompanyName}) والفرع (${setupBranchName}) والمخزن (${setupWarehouseName}) بنجاح!`);
                    setActiveScreen('dashboard');
                  }}
                  className="px-6 py-3 rounded-2xl bg-[#0A2547] hover:bg-[#0E5CAD] text-white font-extrabold text-xs cursor-pointer shadow-md"
                >
                  حفظ التهيئة والبدء في استخدام RAWAJ
                </button>
              </div>
            </div>
          </div>
        )}

        {/* ================================================================ */}
        {/* MAIN SHELL FOR SCREENS 4 TO 17 */}
        {/* ================================================================ */}
        {!['splash', 'login', 'setup'].includes(activeScreen) && (
          <>
            {/* Top Glass Header: Active User, Company & Multi-Branch Scope Selector, Theme/Lang, Brand Mark */}
            <header className="px-4 md:px-6 py-3 bg-white/60 dark:bg-slate-800/65 border-b border-white/75 dark:border-slate-700/60 flex flex-wrap items-center justify-between gap-3">
              {/* Left/Start: User Profile & Active Role */}
              <div className="flex items-center gap-3">
                <div className="w-10 h-10 rounded-full bg-gradient-to-br from-[#0A2547] to-[#1FA2C9] text-white flex items-center justify-center shadow-xs">
                  <User className="w-5 h-5" />
                </div>
                <div>
                  <div className="font-extrabold text-sm md:text-base text-[#0A2547] dark:text-white flex items-center gap-2">
                    <span>سلطان الراجحي</span>
                    <span className="px-2 py-0.5 rounded-full text-[10px] bg-[#0E5CAD]/15 text-[#0E5CAD] dark:text-sky-300 font-bold">
                      {activeRole}
                    </span>
                  </div>
                  <div className="text-[11px] text-[#2B4666] dark:text-sky-200/80">
                    {activeCompany.nameAr} •{' '}
                    {branchScopeMode === 'ALL_BRANCHES'
                      ? `جميع الفروع الموحدة (${companyBranches.length} فروع)`
                      : activeBranch.nameAr}
                  </div>
                </div>
              </div>

              {/* Center: Company & Multi-Branch Scope Switcher (All Branches Consolidated / Main HQ / Specific Branch) */}
              <div className="flex flex-wrap items-center gap-2 bg-white/75 dark:bg-slate-900/75 px-3 py-1.5 rounded-2xl border border-white dark:border-slate-700 text-xs">
                <Building2 className="w-4 h-4 text-[#0E5CAD]" />
                <select
                  value={selectedCompanyId}
                  onChange={(e) => {
                    const compId = e.target.value;
                    setSelectedCompanyId(compId);
                    const firstBr = branches.find((b) => b.companyId === compId);
                    if (firstBr) setSelectedBranchId(firstBr.id);
                    triggerToast('تم تبديل الشركة النشطة وتحديث البيانات المالية.');
                  }}
                  className="bg-transparent font-extrabold text-[#0A2547] dark:text-white focus:outline-none cursor-pointer"
                >
                  {companies.map((c) => (
                    <option key={c.id} value={c.id} className="text-slate-900">
                      {c.nameAr} ({c.currency})
                    </option>
                  ))}
                </select>
                <span className="text-slate-300">|</span>
                <Layers className="w-4 h-4 text-emerald-600" />
                <select
                  value={branchScopeMode === 'ALL_BRANCHES' ? 'ALL_BRANCHES' : selectedBranchId}
                  onChange={(e) => {
                    const val = e.target.value;
                    if (val === 'ALL_BRANCHES') {
                      if (activeRole !== 'OWNER') {
                        triggerToast('عرض جميع الفروع الموحد (Consolidated All-Branches) متاح للمالك فقط.');
                        return;
                      }
                      setBranchScopeMode('ALL_BRANCHES');
                      triggerToast('تم تفعيل العرض الموحد لجميع فروع الشركة (Consolidated View) بدون ازدواجية.');
                    } else {
                      const targetBr = companyBranches.find((b) => b.id === val);
                      setSelectedBranchId(val);
                      setBranchScopeMode(targetBr?.isMainBranch ? 'MAIN_BRANCH' : 'SPECIFIC_BRANCH');
                      triggerToast(`تم تخصيص العرض لفرع: ${targetBr?.nameAr ?? val}`);
                    }
                  }}
                  className="bg-transparent font-bold text-[#0E5CAD] dark:text-sky-300 focus:outline-none cursor-pointer"
                >
                  {activeRole === 'OWNER' && (
                    <option value="ALL_BRANCHES" className="text-slate-900 font-extrabold">
                      ★ جميع الفروع — عرض موحد للشركة ({companyBranches.length} فروع)
                    </option>
                  )}
                  {companyBranches.map((b) => (
                    <option key={b.id} value={b.id} className="text-slate-900">
                      {b.isMainBranch ? '🏢 ' : '🏪 '}
                      {b.nameAr}
                    </option>
                  ))}
                </select>
              </div>

              {/* Right/End: Theme + RTL/LTR + Logout + Brand Mark */}
              <div className="flex items-center gap-2">
                <button
                  onClick={() => setLang(lang === 'ar' ? 'en' : 'ar')}
                  className="px-2.5 py-1.5 rounded-xl bg-white/80 dark:bg-slate-800 border border-white text-xs font-extrabold cursor-pointer"
                  title="تغيير اللغة RTL / LTR"
                >
                  {lang === 'ar' ? 'EN (LTR)' : 'عربي (RTL)'}
                </button>
                <div className="hidden sm:flex items-center gap-1 bg-white/75 dark:bg-slate-900/75 p-1 rounded-xl border border-white text-xs font-bold">
                  <button
                    onClick={() => setThemeMode('light')}
                    className={`p-1.5 rounded-lg cursor-pointer ${themeMode === 'light' ? 'bg-[#0A2547] text-white' : ''}`}
                    title="فاتح"
                  >
                    <Sun className="w-3.5 h-3.5" />
                  </button>
                  <button
                    onClick={() => setThemeMode('dark')}
                    className={`p-1.5 rounded-lg cursor-pointer ${themeMode === 'dark' ? 'bg-[#0E5CAD] text-white' : ''}`}
                    title="داكن"
                  >
                    <Moon className="w-3.5 h-3.5" />
                  </button>
                  <button
                    onClick={() => setThemeMode('system')}
                    className={`p-1.5 rounded-lg cursor-pointer ${themeMode === 'system' ? 'bg-[#0A2547] text-white' : ''}`}
                    title="تلقائي"
                  >
                    <Monitor className="w-3.5 h-3.5" />
                  </button>
                </div>
                <button
                  onClick={() => setActiveScreen('login')}
                  className="p-2 rounded-xl bg-white/80 dark:bg-slate-800 text-rose-600 hover:bg-rose-50 cursor-pointer"
                  title="تسجيل الخروج"
                >
                  <LogOut className="w-4 h-4" />
                </button>
                <RawajBrandMark size={38} />
              </div>
            </header>

            {/* Workspace Row: Sidebar (Windows Desktop / Tablet) + Main Content */}
            <div className="flex-1 flex overflow-hidden">
              {/* Collapsible Sidebar on Windows Desktop & Compact Rail on Tablet */}
              {deviceMode !== 'mobile' && (
                <aside
                  className={`${
                    deviceMode === 'desktop' && !sidebarCollapsed ? 'w-60' : 'w-16'
                  } bg-white/55 dark:bg-slate-900/60 border-l border-white/75 dark:border-slate-800 flex flex-col justify-between p-2.5 transition-all duration-200 shrink-0`}
                >
                  <div className="space-y-1 overflow-y-auto">
                    {deviceMode === 'desktop' && (
                      <div className="flex items-center justify-between px-2 py-1.5 mb-1">
                        {!sidebarCollapsed && (
                          <span className="text-[11px] font-extrabold text-slate-500">
                            قائمة أقسام RAWAJ ({permittedSidebarScreens.length})
                          </span>
                        )}
                        <button
                          onClick={() => setSidebarCollapsed(!sidebarCollapsed)}
                          className="p-1.5 rounded-lg hover:bg-white/80 dark:hover:bg-slate-800 cursor-pointer"
                          title="طي / توسيع القائمة الجانبية"
                        >
                          <Menu className="w-4 h-4" />
                        </button>
                      </div>
                    )}
                    {permittedSidebarScreens.map((item) => {
                      const IconComp = item.icon;
                      const isSelected = activeScreen === item.id;
                      const showLabel = deviceMode === 'desktop' && !sidebarCollapsed;
                      return (
                        <button
                          key={item.id}
                          onClick={() => navigateTo(item.id)}
                          title={isAr ? item.labelAr : item.labelEn}
                          className={`w-full flex items-center ${
                            showLabel ? 'justify-start px-3' : 'justify-center px-0'
                          } py-2.5 rounded-xl text-xs font-extrabold transition cursor-pointer gap-2.5 ${
                            isSelected
                              ? 'bg-[#0A2547] text-white shadow-sm'
                              : 'text-[#0A2547] dark:text-slate-200 hover:bg-white/80 dark:hover:bg-slate-800'
                          }`}
                        >
                          <IconComp className="w-4 h-4 shrink-0" />
                          {showLabel && <span className="truncate">{isAr ? item.labelAr : item.labelEn}</span>}
                        </button>
                      );
                    })}
                  </div>
                </aside>
              )}

              {/* Active Screen Viewport */}
              <main className="flex-1 p-4 md:p-6 overflow-y-auto">
                {/* ============================================================== */}
                {/* SCREEN 4: HOME DASHBOARD — الرئيسية (Calculated from Demo Records) */}
                {/* ============================================================== */}
                {activeScreen === 'dashboard' && (
                  <div className="space-y-5">
                    {/* Top 4 KPI Summary Strip: Dynamically Computed from Scoped Sales, Purchases, Products & Customers */}
                    <div className="grid grid-cols-2 lg:grid-cols-4 gap-3.5">
                      <div className="rounded-2xl p-4 bg-white/75 dark:bg-slate-800/80 border border-white shadow-xs">
                        <div className="text-xs font-bold text-slate-500">
                          إجمالي المبيعات ({scopedSalesInvoices.length} فاتورة)
                        </div>
                        <div className="text-2xl font-black text-[#0A2547] dark:text-white mt-1 tabular-nums">
                          {scopedTotalSales.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}{' '}
                          <span className="text-xs">{currency}</span>
                        </div>
                        <div className="text-[11px] font-bold text-emerald-600 mt-1">
                          النطاق: {branchScopeMode === 'ALL_BRANCHES' ? 'كل الفروع (5 فروع)' : activeBranch.code} • الوردية: {expectedCash.toLocaleString()} {currency}
                        </div>
                      </div>

                      <div className="rounded-2xl p-4 bg-white/75 dark:bg-slate-800/80 border border-white shadow-xs">
                        <div className="text-xs font-bold text-slate-500">إجمالي الأرباح المحسوبة (WAC)</div>
                        <div className="text-2xl font-black text-emerald-700 dark:text-emerald-400 mt-1 tabular-nums">
                          {scopedGrossProfit.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}{' '}
                          <span className="text-xs">{currency}</span>
                        </div>
                        <div className="text-[11px] font-bold text-slate-500 mt-1">
                          محسوبة فعلياً من فواتير المبيعات وتكلفة WAC
                        </div>
                      </div>

                      <div className="rounded-2xl p-4 bg-white/75 dark:bg-slate-800/80 border border-white shadow-xs">
                        <div className="text-xs font-bold text-slate-500">
                          المشتريات ({scopedPurchaseInvoices.length} فاتورة) والموردون
                        </div>
                        <div className="text-2xl font-black text-[#0E5CAD] dark:text-sky-300 mt-1 tabular-nums">
                          {scopedTotalPurchases.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}{' '}
                          <span className="text-xs">{currency}</span>
                        </div>
                        <div className="text-[11px] font-bold text-slate-500 mt-1">
                          {suppliers.length} مورداً • ذمم الموردين: {suppliers.reduce((s, x) => s + x.balance, 0).toLocaleString()} {currency}
                        </div>
                      </div>

                      <div className="rounded-2xl p-4 bg-white/75 dark:bg-slate-800/80 border border-white shadow-xs">
                        <div className="text-xs font-bold text-slate-500">الكتالوج والعملاء والموظفون</div>
                        <div className="text-lg font-black text-[#0A2547] dark:text-white mt-1">
                          {products.length} صنفاً • {customers.length} عميلاً • {employees.length} موظفاً
                        </div>
                        <div className="text-[11px] font-bold text-amber-600 mt-1">
                          {DEMO_CATEGORIES_16.length} تصنيفاً • {DEMO_UNITS_7.length} وحدات • نواقص المخزون: {lowStockAlertsCount}
                        </div>
                      </div>
                    </div>

                    {/* ============================================================== */}
                    {/* REAL-TIME MULTI-COMPANY 'SYNC STATUS' DASHBOARD CARD           */}
                    {/* Uses Firestore onSnapshot + Real-Time BroadcastChannel Bus     */}
                    {/* Pre-configured with the user's 3 Devices (Main + Br2 + Br3)    */}
                    {/* ============================================================== */}
                    <div className="rounded-[24px] p-5 bg-white/85 dark:bg-slate-800/90 border-2 border-[#0E5CAD]/25 dark:border-sky-400/25 shadow-sm space-y-4">
                      <div className="flex flex-wrap items-center justify-between gap-3">
                        <div className="flex items-center gap-2.5">
                          <div className="w-10 h-10 rounded-2xl bg-gradient-to-br from-[#0A2547] to-[#1FA2C9] text-white flex items-center justify-center shadow-sm">
                            <Activity className="w-5 h-5 animate-pulse" />
                          </div>
                          <div>
                            <div className="flex flex-wrap items-center gap-2">
                              <h3 className="text-sm md:text-base font-extrabold text-[#0A2547] dark:text-white">
                                حالة مزامنة الفروع ونبض الاتصال اللحظي (Sync Status — Real-Time Branch Heartbeats)
                              </h3>
                              <span className="px-2.5 py-0.5 rounded-full text-[11px] font-extrabold bg-emerald-500/15 text-emerald-700 dark:text-emerald-300 border border-emerald-500/30 flex items-center gap-1">
                                <Radio className="w-3 h-3 animate-ping" />
                                <span>
                                  {cloudUser
                                    ? 'Cloud Firestore onSnapshot + BroadcastBus نشط'
                                    : 'Real-Time BroadcastBus + Firestore Ready'}
                                </span>
                              </span>
                            </div>
                            <p className="text-xs text-slate-500 dark:text-slate-300 mt-0.5">
                              معمارية الشركات المتعددة (Multi-Company): الشركة النشطة{' '}
                              <span className="font-extrabold text-[#0E5CAD] dark:text-sky-300">
                                [{activeCompany.nameAr}]
                              </span>{' '}
                              • الفروع المتصلة الآن:{' '}
                              <span className="font-extrabold text-emerald-600">
                                {
                                  companyBranches.filter(
                                    (b) => branchHeartbeats[b.id]?.isConnected ?? b.syncStatus !== 'OFFLINE_QUEUED'
                                  ).length
                                }{' '}
                                من {companyBranches.length} فروع
                              </span>
                            </p>
                          </div>
                        </div>

                        <div className="flex flex-wrap items-center gap-2 text-xs">
                          <button
                            onClick={handleActivatePrepared3Branches}
                            className="px-3.5 py-2 rounded-xl bg-emerald-700 hover:bg-emerald-600 text-white font-extrabold flex items-center gap-1.5 cursor-pointer shadow-xs"
                          >
                            <CheckCircle2 className="w-4 h-4" />
                            <span>تفعيل الفروع الثلاثة (الرئيسي + فرع 2 + فرع 3)</span>
                          </button>

                          <button
                            onClick={() => {
                              const nextCompanyId =
                                selectedCompanyId === 'comp-real-01' ? DEMO_COMPANY_ID : 'comp-real-01';
                              const nextCompanyBranches = branches.filter(
                                (b) => b.companyId === nextCompanyId
                              );
                              setSelectedCompanyId(nextCompanyId);
                              if (nextCompanyBranches.length > 0) {
                                setSelectedBranchId(nextCompanyBranches[0].id);
                              }
                              setBranchScopeMode('ALL_BRANCHES');
                              triggerToast(
                                nextCompanyId === 'comp-real-01'
                                  ? 'تم التبديل إلى شركتك الرئيسية (3 أجهزة مرتبطة: الفرع الرئيسي + فرع 2 + فرع 3).'
                                  : 'تم التبديل إلى الشركة التجريبية (RAWAJ Enterprise Group — 5 فروع).'
                              );
                            }}
                            className="px-3 py-2 rounded-xl bg-slate-100 dark:bg-slate-700 hover:bg-slate-200 font-extrabold text-[#0A2547] dark:text-sky-200 flex items-center gap-1.5 cursor-pointer"
                          >
                            <Building2 className="w-3.5 h-3.5" />
                            <span>
                              {selectedCompanyId === 'comp-real-01'
                                ? 'عرض الشركة التجريبية (5 فروع)'
                                : 'عرض شركتك الرئيسية (3 فروع)'}
                            </span>
                          </button>

                          {cloudUser ? (
                            <button
                              onClick={async () => {
                                await signOutFromCloudSync();
                                triggerToast('تم تسجيل الخروج من المزامنة السحابية والعودة للمزامنة المحلية.');
                              }}
                              className="px-3 py-2 rounded-xl bg-sky-100 dark:bg-slate-700 text-[#0E5CAD] dark:text-sky-300 font-extrabold cursor-pointer"
                            >
                              سحابة Firestore متصلة ({cloudUser.email?.split('@')[0] ?? 'User'})
                            </button>
                          ) : (
                            <button
                              onClick={handleConnectCloudFirestore}
                              className="px-3 py-2 rounded-xl bg-[#0A2547] hover:bg-[#0E5CAD] text-white font-extrabold flex items-center gap-1.5 cursor-pointer"
                            >
                              <CloudUpload className="w-3.5 h-3.5" />
                              <span>ربط Firestore السحابي بين الأجهزة</span>
                            </button>
                          )}
                        </div>
                      </div>

                      {/* Branch Cards Grid for the Active Company */}
                      <div className="grid grid-cols-1 md:grid-cols-3 gap-3.5">
                        {companyBranches.map((branch) => {
                          const hb = branchHeartbeats[branch.id];
                          const isOnline = hb ? hb.isConnected : branch.syncStatus !== 'OFFLINE_QUEUED';
                          const lastBeatDisplay = hb?.lastHeartbeatIso
                            ? hb.lastHeartbeatIso.replace('T', ' ').slice(0, 19)
                            : branch.lastSyncAt;
                          const deviceLabel =
                            hb?.deviceLabelAr ??
                            (branch.isMainBranch
                              ? 'DEV-MAIN-01 (الجهاز 1 - الفرع الرئيسي)'
                              : `DEV-${branch.code}`);
                          const pendingCount = hb?.pendingOutboxCount ?? branch.pendingOutboxCount;

                          return (
                            <div
                              key={branch.id}
                              className={`rounded-2xl p-4 border transition-all flex flex-col justify-between gap-3 ${
                                isOnline
                                  ? 'bg-emerald-50/50 dark:bg-slate-900/75 border-emerald-400/50'
                                  : 'bg-rose-50/50 dark:bg-slate-900/50 border-rose-400/40'
                              }`}
                            >
                              <div className="space-y-2">
                                <div className="flex items-center justify-between gap-2">
                                  <span className="px-2.5 py-0.5 rounded-lg text-[11px] font-mono font-extrabold bg-[#0A2547] text-white">
                                    {branch.code} {branch.isMainBranch ? '• HQ' : ''}
                                  </span>
                                  <span
                                    className={`px-2.5 py-0.5 rounded-full text-[11px] font-extrabold flex items-center gap-1 ${
                                      isOnline
                                        ? 'bg-emerald-500/20 text-emerald-800 dark:text-emerald-300'
                                        : 'bg-rose-500/20 text-rose-800 dark:text-rose-300'
                                    }`}
                                  >
                                    {isOnline ? (
                                      <>
                                        <Wifi className="w-3 h-3 text-emerald-600" />
                                        <span>متصل الآن • ONLINE</span>
                                      </>
                                    ) : (
                                      <>
                                        <WifiOff className="w-3 h-3 text-rose-600" />
                                        <span>غير متصل • OFFLINE</span>
                                      </>
                                    )}
                                  </span>
                                </div>

                                <div className="font-extrabold text-sm text-[#0A2547] dark:text-white">
                                  {branch.nameAr}
                                </div>

                                <div className="text-[11px] text-slate-600 dark:text-slate-300 space-y-1 bg-white/80 dark:bg-slate-800/80 p-2.5 rounded-xl border border-slate-200/70 dark:border-slate-700">
                                  <div className="flex items-center justify-between">
                                    <span className="text-slate-500">معرف الجهاز:</span>
                                    <span className="font-mono font-bold text-[#0E5CAD] dark:text-sky-300">
                                      {deviceLabel}
                                    </span>
                                  </div>
                                  <div className="flex items-center justify-between">
                                    <span className="text-slate-500">آخر نبض اتصال (Heartbeat):</span>
                                    <span className="font-mono font-extrabold text-emerald-700 dark:text-emerald-400">
                                      {lastBeatDisplay}
                                    </span>
                                  </div>
                                  <div className="flex items-center justify-between">
                                    <span className="text-slate-500">المخزن المرتبط:</span>
                                    <span className="font-bold">{branch.warehouseAr}</span>
                                  </div>
                                  <div className="flex items-center justify-between">
                                    <span className="text-slate-500">طابور المزامنة (Outbox):</span>
                                    <span className="font-mono font-bold">
                                      {pendingCount === 0 ? '0 (متزامن 100%)' : `${pendingCount} حركة بالانتظار`}
                                    </span>
                                  </div>
                                </div>
                              </div>

                              <div className="grid grid-cols-2 gap-2 pt-1 text-xs">
                                <button
                                  onClick={() => handleSendBranchHeartbeat(branch)}
                                  className="py-1.5 px-2.5 rounded-xl bg-[#0A2547] hover:bg-[#0E5CAD] text-white font-extrabold flex items-center justify-center gap-1 cursor-pointer"
                                >
                                  <RefreshCw className="w-3.5 h-3.5" />
                                  <span>نبض اتصال الآن</span>
                                </button>
                                <button
                                  onClick={() => handleToggleBranchConnection(branch)}
                                  className={`py-1.5 px-2.5 rounded-xl font-extrabold flex items-center justify-center gap-1 cursor-pointer ${
                                    isOnline
                                      ? 'bg-rose-100 hover:bg-rose-200 text-rose-800 dark:bg-rose-950/60 dark:text-rose-200'
                                      : 'bg-emerald-600 hover:bg-emerald-500 text-white'
                                  }`}
                                >
                                  {isOnline ? 'محاكاة انقطاع' : 'إعادة توصيل'}
                                </button>
                              </div>
                            </div>
                          );
                        })}
                      </div>
                    </div>

                    {/* 8 Quick-Access Module Cards + Side Banner */}
                    <div className="grid grid-cols-1 lg:grid-cols-12 gap-5 items-stretch">
                      <div className="lg:col-span-9 flex flex-col justify-between gap-4">
                        <div className="grid grid-cols-2 sm:grid-cols-4 gap-3.5">
                          {[
                            { id: 'inventory' as ScreenId, title: 'المخازن', subtitle: '4 مستودعات • جرد وتحويلات', icon: Warehouse },
                            { id: 'pos' as ScreenId, title: 'المبيعات والميزان', subtitle: 'نقدي • آجل • ميزان إلكتروني', icon: ShoppingCart },
                            { id: 'cash' as ScreenId, title: 'الحسابات', subtitle: 'الخزينة والورديات والمصروفات', icon: Calculator },
                            { id: 'reports' as ScreenId, title: 'التقارير', subtitle: 'تحليلات الفروع والأرباح', icon: TrendingUp },
                            { id: 'companies' as ScreenId, title: 'الفروع (5)', subtitle: 'الرئيسي HQ + 4 فروع إقليمية', icon: Users },
                            { id: 'companies' as ScreenId, title: 'الشركات', subtitle: 'الهيكل المؤسسي والضريبي', icon: Building2 },
                            { id: 'catalog' as ScreenId, title: 'الأصناف (160)', subtitle: '32 صنفاً موزوناً + 128 باركود', icon: Store },
                            { id: 'restaurant' as ScreenId, title: 'المطاعم والكافيهات', subtitle: '12 طاولة والطلبات والمطبخ', icon: ChefHat },
                          ].map((card, i) => {
                            const IconComp = card.icon;
                            return (
                              <button
                                key={i}
                                onClick={() => navigateTo(card.id)}
                                className="group relative rounded-[22px] p-4 bg-white/70 dark:bg-slate-800/75 hover:bg-white dark:hover:bg-slate-800 border border-white/90 shadow-sm hover:shadow-md transition-all flex flex-col items-center justify-center text-center gap-2 cursor-pointer"
                              >
                                <div className="w-13 h-13 rounded-2xl bg-gradient-to-br from-[#0A2547]/10 to-[#1FA2C9]/15 flex items-center justify-center group-hover:scale-105 transition-transform">
                                  <IconComp className="w-7 h-7 text-[#0A2547] dark:text-sky-200" />
                                </div>
                                <div className="text-sm font-extrabold text-[#0A2547] dark:text-white">{card.title}</div>
                                <div className="text-[11px] text-[#5B7494] dark:text-slate-300">{card.subtitle}</div>
                                <div className="absolute bottom-3 left-3 w-5 h-5 rounded-full bg-white/85 dark:bg-slate-700 flex items-center justify-center">
                                  {isAr ? <ChevronLeft className="w-3 h-3" /> : <ChevronRight className="w-3 h-3" />}
                                </div>
                              </button>
                            );
                          })}
                        </div>

                        {/* Secondary Quick-Access Bar for Customers, Employees, Purchases, Scale, Demo Data */}
                        <div className="flex flex-wrap items-center gap-2">
                          {[
                            { id: 'customers' as ScreenId, label: `العملاء (${customers.length}) والبيع الآجل`, icon: UserCheck },
                            { id: 'employees' as ScreenId, label: `الموظفون (${employees.length}) والرواتب`, icon: Briefcase },
                            { id: 'purchases' as ScreenId, label: `المشتريات (55) والموردون (${suppliers.length})`, icon: Truck },
                            { id: 'users' as ScreenId, label: `المستخدمون (${systemUsers.length}) والصلاحيات`, icon: ShieldCheck },
                            { id: 'backup' as ScreenId, label: 'النسخ الاحتياطي والمزامنة', icon: CloudUpload },
                            { id: 'settings' as ScreenId, label: 'الإعدادات', icon: Settings },
                          ]
                            .filter((x) => canAccess(x.id))
                            .map((sec) => {
                              const SecIcon = sec.icon;
                              return (
                                <button
                                  key={sec.id}
                                  onClick={() => navigateTo(sec.id)}
                                  className="px-3.5 py-2 rounded-xl bg-white/80 dark:bg-slate-800 border border-white text-xs font-extrabold flex items-center gap-1.5 hover:bg-white cursor-pointer shadow-2xs"
                                >
                                  <SecIcon className="w-3.5 h-3.5 text-[#0E5CAD]" />
                                  <span>{sec.label}</span>
                                </button>
                              );
                            })}
                        </div>

                        {/* Monthly Performance Chart + Alerts */}
                        <div className="rounded-[24px] p-5 bg-white/70 dark:bg-slate-800/75 border border-white/90 grid grid-cols-1 md:grid-cols-12 gap-5 items-center">
                          <div className="md:col-span-7 space-y-2">
                            <div className="flex items-center justify-between">
                              <span className="text-sm font-extrabold">
                                أداء الأعمال الشهري ({branchScopeMode === 'ALL_BRANCHES' ? 'مجمع لجميع الفروع' : activeBranch.nameAr})
                              </span>
                              <button
                                onClick={() => navigateTo('reports')}
                                className="text-xs font-extrabold text-[#0E5CAD] hover:underline cursor-pointer"
                              >
                                فتح التقارير التفصيلية ←
                              </button>
                            </div>
                            <svg viewBox="0 0 280 85" className="w-full h-24 overflow-visible">
                              <defs>
                                <linearGradient id="chartGrad" x1="0" y1="0" x2="0" y2="1">
                                  <stop offset="0%" stopColor="#0E5CAD" stopOpacity="0.32" />
                                  <stop offset="100%" stopColor="#1FA2C9" stopOpacity="0.0" />
                                </linearGradient>
                              </defs>
                              <path
                                d="M15 68 L55 58 L95 62 L135 46 L175 50 L215 34 L260 18 L260 78 L15 78 Z"
                                fill="url(#chartGrad)"
                              />
                              <polyline
                                fill="none"
                                stroke="#0E5CAD"
                                strokeWidth="3"
                                points="15,68 55,58 95,62 135,46 175,50 215,34 260,18"
                              />
                            </svg>
                          </div>
                          <div className="md:col-span-5 space-y-2 border-r border-slate-200 dark:border-slate-700 pr-4 text-xs">
                            <div className="font-extrabold text-amber-700 dark:text-amber-300 flex items-center gap-1.5">
                              <AlertTriangle className="w-4 h-4" />
                              <span>تنبيهات نقص المخزون والميزان والوردية</span>
                            </div>
                            <div>• قهوة عربية خولاني محمصة: متبقي 14 كجم (تحت حد الطلب 25 كجم)</div>
                            <div>• هيل أمريكي جامبو رقم 1: متبقي 8 كجم (تحت حد الطلب 15 كجم)</div>
                            <div>• ذمم العملاء القائمة: {customers.reduce((s, c) => s + c.currentBalance, 0).toLocaleString()} {currency}</div>
                          </div>
                        </div>
                      </div>

                      {/* Side Hospitality & Business Identity Card */}
                      <div className="lg:col-span-3 rounded-[26px] bg-gradient-to-b from-[#0A2547] via-[#0E5CAD] to-[#1FA2C9] text-white p-6 flex flex-col justify-between shadow-lg">
                        <div className="space-y-2">
                          <span className="inline-block px-3 py-1 rounded-full text-[11px] font-bold bg-white/15">
                            RAWAJ ERP
                          </span>
                          <h3 className="text-lg font-extrabold">كل أعمالك في مكان واحد</h3>
                          <p className="text-xs text-sky-100/90 leading-relaxed">
                            معمارية Clean Architecture محلية أولاً (Offline-First) مع إدارة متعددة الفروع، وربط مباشر بالميزان الإلكتروني.
                          </p>
                        </div>
                        <div className="my-4 space-y-1.5 bg-white/10 rounded-2xl p-3.5 border border-white/15 text-xs">
                          <div className="flex justify-between">
                            <span>الشركة:</span>
                            <span className="font-bold truncate max-w-[130px]">{activeCompany.nameAr}</span>
                          </div>
                          <div className="flex justify-between">
                            <span>نطاق الفروع:</span>
                            <span className="font-bold">
                              {branchScopeMode === 'ALL_BRANCHES' ? 'جميع الفروع (5)' : activeBranch.code}
                            </span>
                          </div>
                          <div className="flex justify-between">
                            <span>الميزان الإلكتروني:</span>
                            <span className="font-mono font-bold text-cyan-300">
                              {scaleConnected ? `${scaleReading.weightKg.toFixed(3)} kg` : 'غير متصل'}
                            </span>
                          </div>
                          <div className="flex justify-between">
                            <span>قاعدة البيانات:</span>
                            <span className="font-mono font-bold text-emerald-300">Schema v11</span>
                          </div>
                        </div>
                        <div className="text-center pt-2 border-t border-white/20">
                          <div className="text-xl font-extrabold">إدارة أذكى ..</div>
                          <div className="text-xl font-extrabold text-sky-200">لنجاح أكبر ..</div>
                        </div>
                      </div>
                    </div>
                  </div>
                )}

                {/* ============================================================== */}
                {/* SCREEN 5: COMPANIES & BRANCHES — الشركات والفروع والمزامنة والتحويلات */}
                {/* ============================================================== */}
                {activeScreen === 'companies' && (
                  <div className="space-y-5">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div className="flex items-center gap-2">
                        <Building2 className="w-6 h-6 text-[#0E5CAD]" />
                        <h2 className="text-xl font-extrabold">
                          5. إدارة الشركات والفروع (الفرع الرئيسي HQ + 4 فروع) والمستودعات وسياسة مشاركة البيانات
                        </h2>
                      </div>
                      <div className="flex gap-2">
                        <button
                          onClick={() => setShowDemoManagerModal(true)}
                          className="px-3.5 py-2 rounded-xl bg-emerald-700 text-white text-xs font-extrabold flex items-center gap-1.5 cursor-pointer"
                        >
                          <Database className="w-4 h-4" />
                          <span>مدير البيانات التجريبية</span>
                        </button>
                        <button
                          onClick={() => setActiveScreen('setup')}
                          className="px-4 py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold flex items-center gap-1.5 cursor-pointer"
                        >
                          <Plus className="w-4 h-4" />
                          <span>إضافة شركة / فرع جديد</span>
                        </button>
                      </div>
                    </div>

                    {/* Multi-Branch Scope Switcher Banner */}
                    <div className="rounded-2xl p-4 bg-white/85 dark:bg-slate-800 border border-white flex flex-wrap items-center justify-between gap-3 text-xs">
                      <div>
                        <div className="font-extrabold text-sm text-[#0A2547] dark:text-sky-200">
                          نطاق رؤية الفروع والمستودعات (Multi-Branch Data Visibility & Isolation)
                        </div>
                        <div className="text-slate-500">
                          المالك يستطيع التبديل بين العرض الموحد لجميع الفروع (ALL_BRANCHES) أو الفرع الرئيسي (MAIN_BRANCH) أو فرع محدد. مديرو الفروع والكاشير مقيدون بفروعهم فقط.
                        </div>
                      </div>
                      <div className="flex flex-wrap gap-1.5">
                        <button
                          onClick={() => {
                            if (activeRole !== 'OWNER') {
                              triggerToast('عرض جميع الفروع متاح للمالك فقط.');
                              return;
                            }
                            setBranchScopeMode('ALL_BRANCHES');
                          }}
                          className={`px-3 py-1.5 rounded-xl font-extrabold cursor-pointer ${
                            branchScopeMode === 'ALL_BRANCHES'
                              ? 'bg-[#0A2547] text-white'
                              : 'bg-slate-100 dark:bg-slate-700'
                          }`}
                        >
                          جميع الفروع الموحدة (All 5 Branches)
                        </button>
                        {companyBranches.map((br) => (
                          <button
                            key={br.id}
                            onClick={() => {
                              setSelectedBranchId(br.id);
                              setBranchScopeMode(br.isMainBranch ? 'MAIN_BRANCH' : 'SPECIFIC_BRANCH');
                            }}
                            className={`px-3 py-1.5 rounded-xl font-extrabold cursor-pointer ${
                              branchScopeMode !== 'ALL_BRANCHES' && selectedBranchId === br.id
                                ? 'bg-[#0E5CAD] text-white'
                                : 'bg-slate-100 dark:bg-slate-700'
                            }`}
                          >
                            {br.code} ({br.cityAr})
                          </button>
                        ))}
                      </div>
                    </div>

                    {/* Companies & Their 5 Branches / 4 Warehouses */}
                    <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                      {companies.map((c) => (
                        <div
                          key={c.id}
                          className={`rounded-2xl p-5 border transition ${
                            c.id === selectedCompanyId
                              ? 'bg-[#0A2547] text-white border-[#0A2547]'
                              : 'bg-white/80 dark:bg-slate-800 border-white'
                          }`}
                        >
                          <div className="flex items-center justify-between">
                            <span className="font-extrabold text-base">{c.nameAr}</span>
                            <button
                              onClick={() => {
                                setSelectedCompanyId(c.id);
                                const firstBr = branches.find((b) => b.companyId === c.id);
                                if (firstBr) setSelectedBranchId(firstBr.id);
                                triggerToast(`تم اختيار (${c.nameAr}) كشركة نشطة.`);
                              }}
                              className="px-3 py-1 rounded-lg bg-white/20 text-xs font-bold cursor-pointer"
                            >
                              {c.id === selectedCompanyId ? 'الشركة النشطة ✓' : 'تفعيل الشركة'}
                            </button>
                          </div>
                          <div className="text-xs opacity-80 mt-1">
                            الرقم الضريبي: {c.taxNo} • العملة الأساسية: {c.currency} •{' '}
                            {c.isDemo ? 'بيانات تجريبية معزولة (DEMO)' : 'شركة أعمال حقيقية محفوظة'}
                          </div>
                          <div className="mt-4 pt-3 border-t border-white/20 space-y-2 text-xs">
                            <div className="font-bold">الفروع والمستودعات وحالة المزامنة:</div>
                            {branches
                              .filter((b) => b.companyId === c.id)
                              .map((b) => (
                                <div key={b.id} className="flex flex-wrap items-center justify-between bg-black/15 px-3 py-2 rounded-xl gap-2">
                                  <div>
                                    <div className="font-extrabold">
                                      {b.isMainBranch ? '🏢 [الفرع الرئيسي HQ] ' : '🏪 '}
                                      {b.nameAr}
                                    </div>
                                    <div className="opacity-80">المستودع: {b.warehouseAr}</div>
                                  </div>
                                  <span className="px-2 py-0.5 rounded-lg bg-emerald-400/20 text-[11px] font-mono">
                                    {b.syncStatus} (Outbox: {b.pendingOutboxCount})
                                  </span>
                                </div>
                              ))}
                          </div>
                        </div>
                      ))}
                    </div>

                    {/* Shared vs. Branch-Specific Master Data Configuration Card */}
                    <div className="rounded-2xl p-5 bg-white/85 dark:bg-slate-800 border border-white space-y-3 text-xs">
                      <div className="font-extrabold text-sm">
                        سياسة مشاركة البيانات الأساسية مقابل البيانات المعزولة لكل فرع (Shared vs. Branch-Specific Data)
                      </div>
                      <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
                        <label className="flex items-center gap-2 p-3 rounded-xl bg-slate-50 dark:bg-slate-900">
                          <input type="checkbox" checked={masterDataPolicy.shareProductCatalog} readOnly />
                          <span>
                            <strong>كتالوج الأصناف والباركود والوحدات:</strong> مشترك على مستوى الشركة (160 صنفاً، 16 تصنيفاً، 7 وحدات)
                          </span>
                        </label>
                        <label className="flex items-center gap-2 p-3 rounded-xl bg-slate-50 dark:bg-slate-900 cursor-pointer">
                          <input
                            type="checkbox"
                            checked={masterDataPolicy.shareCustomersAcrossBranches}
                            onChange={(e) =>
                              setMasterDataPolicy((p) => ({
                                ...p,
                                shareCustomersAcrossBranches: e.target.checked,
                              }))
                            }
                          />
                          <span>
                            <strong>مشاركة العملاء والحد الائتماني بين الفروع:</strong> قابل للتخصيص ({masterDataPolicy.shareCustomersAcrossBranches ? 'مشترك' : 'خاص بكل فرع'})
                          </span>
                        </label>
                        <label className="flex items-center gap-2 p-3 rounded-xl bg-slate-50 dark:bg-slate-900 cursor-pointer">
                          <input
                            type="checkbox"
                            checked={masterDataPolicy.shareSuppliersAcrossBranches}
                            onChange={(e) =>
                              setMasterDataPolicy((p) => ({
                                ...p,
                                shareSuppliersAcrossBranches: e.target.checked,
                              }))
                            }
                          />
                          <span>
                            <strong>مشاركة الموردين بين الفروع:</strong> قابل للتخصيص ({masterDataPolicy.shareSuppliersAcrossBranches ? 'مشترك' : 'خاص بكل فرع'})
                          </span>
                        </label>
                      </div>
                      <div className="text-[11px] text-slate-500">
                        • البيانات المعزولة إجبارياً لكل فرع (Strictly Branch-Specific): أرصدة المخزون في كل مستودع، فواتير المبيعات، فواتير المشتريات، الورديات والخزائن، والمصروفات اليومية.
                      </div>
                    </div>
                  </div>
                )}

                {/* ============================================================== */}
                {/* SCREEN 6: PRODUCTS & CATALOG — الأصناف */}
                {/* ============================================================== */}
                {activeScreen === 'catalog' && (
                  <div className="space-y-4">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div className="flex items-center gap-2">
                        <Store className="w-6 h-6 text-[#0E5CAD]" />
                        <h2 className="text-xl font-extrabold">
                          6. الأصناف والكتالوج ({products.length} صنفاً • {DEMO_CATEGORIES_16.length} تصنيفاً • {DEMO_UNITS_7.length} وحدات • 32 صنفاً موزوناً)
                        </h2>
                      </div>
                      <button
                        onClick={() => setShowAddProductModal(true)}
                        className="px-4 py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold flex items-center gap-1.5 cursor-pointer"
                      >
                        <Plus className="w-4 h-4" />
                        <span>إضافة صنف جديد</span>
                      </button>
                    </div>

                    <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-4 gap-4 max-h-[540px] overflow-y-auto pr-1">
                      {products.slice(0, 48).map((prod) => (
                        <div
                          key={prod.id}
                          className="rounded-2xl p-4 bg-white/80 dark:bg-slate-800 border border-white shadow-xs flex flex-col justify-between gap-3"
                        >
                          <div className="space-y-1.5">
                            <div className="flex items-center justify-between text-[11px] text-slate-500 font-mono">
                              <span>{prod.sku}</span>
                              <span>باركود: {prod.barcode}</span>
                            </div>
                            <div className="font-extrabold text-sm flex items-center justify-between gap-1">
                              <span>{prod.nameAr}</span>
                              {prod.isSoldByWeight && (
                                <span className="px-2 py-0.5 rounded-full bg-cyan-500/15 text-cyan-800 dark:text-cyan-300 text-[10px] font-extrabold shrink-0">
                                  ميزان إلكتروني
                                </span>
                              )}
                            </div>
                            <div className="text-xs text-slate-500">
                              {prod.categoryNameAr} • الوحدة: {prod.unitAr}
                            </div>
                            <div className="text-[11px] text-[#0E5CAD] font-bold">
                              التحويل: {prod.conversionText}
                            </div>
                          </div>
                          <div className="flex items-center justify-between pt-2 border-t border-slate-200/70">
                            <div>
                              <span className="font-extrabold text-sm text-[#0A2547] dark:text-sky-300 block">
                                {prod.price.toFixed(2)} {currency} / {prod.unitCode}
                              </span>
                              <span className="text-[11px] font-bold text-emerald-700 dark:text-emerald-400">
                                الرصيد المتاح: {prod.stockQty ?? 30} {prod.unitCode === 'KG' ? 'كجم (30,000 جم)' : 'وحدة'}
                              </span>
                            </div>
                            <div className="flex items-center gap-1.5">
                              <button
                                onClick={() => setSelectedProductModal(prod)}
                                className="px-2.5 py-1 rounded-lg bg-slate-100 dark:bg-slate-700 text-xs font-bold cursor-pointer"
                              >
                                التفاصيل
                              </button>
                              <button
                                onClick={() => {
                                  setProducts((p) => p.filter((x) => x.id !== prod.id));
                                  triggerToast(`تم أرشفة الصنف (${prod.nameAr}) مع الحفاظ على سجل الفواتير السابقة.`);
                                }}
                                className="p-1.5 rounded-lg text-rose-600 hover:bg-rose-50 cursor-pointer"
                                title="أرشفة / حذف آمن"
                              >
                                <Trash2 className="w-3.5 h-3.5" />
                              </button>
                            </div>
                          </div>
                        </div>
                      ))}
                    </div>
                  </div>
                )}

                {/* ============================================================== */}
                {/* SCREEN 7: INVENTORY & WAREHOUSES — المخازن والتحويلات بين الفروع */}
                {/* ============================================================== */}
                {activeScreen === 'inventory' && (
                  <div className="space-y-4">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div className="flex items-center gap-2.5">
                        <Warehouse className="w-6 h-6 text-[#0E5CAD]" />
                        <h2 className="text-xl font-extrabold">
                          7. المخازن (4 مستودعات) والتحويلات المخزنية بين الفروع (10-Step Workflow) والجرد
                        </h2>
                      </div>
                      <div className="flex flex-wrap items-center gap-2">
                        <button
                          onClick={() => setInventoryModalType('stocktake')}
                          className="px-3.5 py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold cursor-pointer"
                        >
                          جلسة جرد فعلي (Stocktake)
                        </button>
                        <button
                          onClick={() => setInventoryModalType('transfer')}
                          className="px-3.5 py-2 rounded-xl bg-[#0E5CAD] text-white text-xs font-extrabold cursor-pointer"
                        >
                          + طلب تحويل مخزني بين الفروع
                        </button>
                        <button
                          onClick={() => setInventoryModalType('adjustment')}
                          className="px-3.5 py-2 rounded-xl bg-white dark:bg-slate-800 text-[#0A2547] dark:text-sky-200 border border-slate-300 text-xs font-extrabold cursor-pointer"
                        >
                          تسوية مخزنية / رصيد افتتاحي
                        </button>
                      </div>
                    </div>

                    {/* Inter-Branch Inventory Transfer Workflow Table (Draft -> Approved -> Dispatched -> Received / Partially Received) */}
                    <div className="rounded-2xl p-4 bg-white/85 dark:bg-slate-800 border border-white space-y-3 text-xs">
                      <div className="flex flex-wrap items-center justify-between gap-2">
                        <div className="font-extrabold text-sm text-[#0A2547] dark:text-sky-200">
                          سجل التحويلات المخزنية بين الفروع والمستودعات ({interBranchTransfers.length} عمليات)
                        </div>
                        <span className="text-slate-500">
                          دورة العمل: طلب (DRAFT) ← اعتماد (APPROVED) ← شحن وخصم من المصدر (DISPATCHED) ← استلام كلي أو جزئي في الوجهة (RECEIVED / PARTIALLY_RECEIVED)
                        </span>
                      </div>
                      <div className="overflow-x-auto">
                        <table className="w-full text-right">
                          <thead>
                            <tr className="border-b border-slate-200 text-slate-500">
                              <th className="py-2">رقم التحويل</th>
                              <th className="py-2">من فرع / مستودع</th>
                              <th className="py-2">إلى فرع / مستودع</th>
                              <th className="py-2">الصنف</th>
                              <th className="py-2">المطلوب / المشحون / المستلم</th>
                              <th className="py-2">الحالة</th>
                              <th className="py-2">الإجراء المرحلي</th>
                            </tr>
                          </thead>
                          <tbody>
                            {interBranchTransfers.map((trf) => (
                              <tr key={trf.id} className="border-b border-slate-100 dark:border-slate-700/60">
                                <td className="py-2 font-mono font-bold">{trf.transferNumber}</td>
                                <td className="py-2">{trf.fromBranchAr}</td>
                                <td className="py-2">{trf.toBranchAr}</td>
                                <td className="py-2 font-bold">{trf.productNameAr}</td>
                                <td className="py-2 font-mono">
                                  {trf.requestedQty} / {trf.dispatchedQty} / {trf.receivedQty} {trf.unitAr}
                                  {trf.discrepancyQty > 0 && (
                                    <span className="mr-1 text-rose-600 font-bold">
                                      (فرق: {trf.discrepancyQty})
                                    </span>
                                  )}
                                </td>
                                <td className="py-2">
                                  <span className="px-2 py-0.5 rounded-lg bg-[#0E5CAD]/15 font-extrabold">
                                    {trf.status}
                                  </span>
                                </td>
                                <td className="py-2">
                                  <div className="flex gap-1">
                                    {trf.status === 'DRAFT' && (
                                      <button
                                        onClick={() => {
                                          setInterBranchTransfers((prev) =>
                                            prev.map((x) =>
                                              x.id === trf.id
                                                ? { ...x, status: 'APPROVED', approvedBy: 'سلطان الراجحي (OWNER)' }
                                                : x
                                            )
                                          );
                                          triggerToast(`تم اعتماد طلب التحويل (${trf.transferNumber}) وأصبح جاهزاً للشحن.`);
                                        }}
                                        className="px-2.5 py-1 rounded-lg bg-amber-600 text-white font-bold cursor-pointer"
                                      >
                                        1. اعتماد (Approve)
                                      </button>
                                    )}
                                    {trf.status === 'APPROVED' && (
                                      <button
                                        onClick={() => {
                                          setInterBranchTransfers((prev) =>
                                            prev.map((x) =>
                                              x.id === trf.id
                                                ? { ...x, status: 'DISPATCHED', dispatchedQty: x.requestedQty }
                                                : x
                                            )
                                          );
                                          triggerToast(
                                            `تم شحن التحويل (${trf.transferNumber}) وخصم الكمية (${trf.requestedQty}) من ${trf.fromWarehouseAr}.`
                                          );
                                        }}
                                        className="px-2.5 py-1 rounded-lg bg-[#0E5CAD] text-white font-bold cursor-pointer"
                                      >
                                        2. شحن من المصدر (Dispatch)
                                      </button>
                                    )}
                                    {trf.status === 'DISPATCHED' && (
                                      <>
                                        <button
                                          onClick={() => {
                                            setInterBranchTransfers((prev) =>
                                              prev.map((x) =>
                                                x.id === trf.id
                                                  ? {
                                                      ...x,
                                                      status: 'RECEIVED',
                                                      receivedQty: x.dispatchedQty,
                                                      discrepancyQty: 0,
                                                    }
                                                  : x
                                              )
                                            );
                                            triggerToast(
                                              `تم الاستلام الكامل للتحويل (${trf.transferNumber}) وإضافة (${trf.dispatchedQty}) إلى ${trf.toWarehouseAr}.`
                                            );
                                          }}
                                          className="px-2.5 py-1 rounded-lg bg-emerald-700 text-white font-bold cursor-pointer"
                                        >
                                          3. استلام كامل
                                        </button>
                                        <button
                                          onClick={() => {
                                            const partial = Math.max(1, trf.dispatchedQty - 2);
                                            setInterBranchTransfers((prev) =>
                                              prev.map((x) =>
                                                x.id === trf.id
                                                  ? {
                                                      ...x,
                                                      status: 'PARTIALLY_RECEIVED',
                                                      receivedQty: partial,
                                                      discrepancyQty: x.dispatchedQty - partial,
                                                    }
                                                  : x
                                              )
                                            );
                                            triggerToast(
                                              `تم تسجيل استلام جزئي (${partial} من ${trf.dispatchedQty}) وتوثيق فرق العجز (2) في سجل التحويل.`
                                            );
                                          }}
                                          className="px-2.5 py-1 rounded-lg bg-amber-700 text-white font-bold cursor-pointer"
                                        >
                                          استلام جزئي
                                        </button>
                                      </>
                                    )}
                                  </div>
                                </td>
                              </tr>
                            ))}
                          </tbody>
                        </table>
                      </div>
                    </div>

                    <div className="grid grid-cols-1 lg:grid-cols-12 gap-5">
                      <div className="lg:col-span-3 rounded-[24px] p-4 bg-white/65 dark:bg-slate-800/70 border border-white/90 space-y-2.5">
                        {[
                          { id: 'all', label: 'كل الأصناف' },
                          { id: 'food', label: 'مواد غذائية وموزونة' },
                          { id: 'drinks', label: 'مشروبات وبن وهيل' },
                          { id: 'supplies', label: 'مستلزمات وتغليف' },
                        ].map((cat) => (
                          <button
                            key={cat.id}
                            onClick={() => setInvCategory(cat.id as typeof invCategory)}
                            className={`w-full py-3 px-4 rounded-2xl text-sm font-extrabold text-center transition cursor-pointer ${
                              invCategory === cat.id
                                ? 'bg-[#0A2547] text-white shadow-sm'
                                : 'bg-white/75 dark:bg-slate-700/60 text-[#0A2547] dark:text-slate-200'
                            }`}
                          >
                            {cat.label}
                          </button>
                        ))}
                      </div>

                      <div className="lg:col-span-9 rounded-[24px] p-5 bg-white/65 dark:bg-slate-800/70 border border-white/90 space-y-4">
                        <div className="relative">
                          <Search className="w-4 h-4 text-slate-400 absolute top-3.5 right-4" />
                          <input
                            type="text"
                            value={invSearch}
                            onChange={(e) => setInvSearch(e.target.value)}
                            placeholder="البحث في المخزون ..."
                            className="w-full pr-10 pl-4 py-2.5 rounded-2xl bg-white/85 dark:bg-slate-900/80 border border-white text-sm"
                          />
                        </div>

                        <div className="space-y-2.5">
                          {filteredStock.map((item) => {
                            const isLow = item.qty <= item.minQty;
                            return (
                              <div
                                key={item.id}
                                className="flex flex-wrap items-center justify-between px-5 py-3.5 rounded-2xl bg-white/85 dark:bg-slate-900/75 border border-white shadow-xs gap-2"
                              >
                                <div className="flex items-center gap-3">
                                  <Package className="w-5 h-5 text-[#0E5CAD]" />
                                  <div>
                                    <div className="font-extrabold text-base flex items-center gap-2">
                                      <span>{item.nameAr}</span>
                                      {isLow && (
                                        <span className="px-2 py-0.5 rounded-full text-[10px] bg-amber-500/20 text-amber-800 font-bold">
                                          نقص مخزون (الحد الأدنى: {item.minQty})
                                        </span>
                                      )}
                                    </div>
                                    <div className="text-xs text-slate-500">
                                      {item.warehouseAr} • متوسط التكلفة المرجح (WAC): {item.wac.toFixed(2)} {currency}
                                    </div>
                                  </div>
                                </div>
                                <div className="flex items-center gap-2">
                                  <span className="px-4 py-1.5 rounded-xl bg-[#0E5CAD]/12 text-[#0A2547] dark:text-sky-200 font-extrabold text-sm">
                                    {item.qty} {item.unitAr}
                                  </span>
                                  <button
                                    onClick={() => {
                                      setStockItems((prev) =>
                                        prev.map((x) => (x.id === item.id ? { ...x, qty: x.qty + 10 } : x))
                                      );
                                      triggerToast(`تم تسجيل حركة إضافة مخزنية (+10 ${item.unitAr}) للصنف ${item.nameAr}.`);
                                    }}
                                    className="px-2.5 py-1.5 rounded-xl bg-slate-100 dark:bg-slate-800 text-xs font-bold cursor-pointer"
                                  >
                                    +10 تسوية
                                  </button>
                                </div>
                              </div>
                            );
                          })}
                        </div>
                      </div>
                    </div>
                  </div>
                )}

                {/* ============================================================== */}
                {/* SCREEN 8: POS & SALES — نقطة البيع والميزان الإلكتروني المباشر */}
                {/* ============================================================== */}
                {activeScreen === 'pos' && (
                  <div className="space-y-4">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div className="flex items-center gap-2.5">
                        <ShoppingCart className="w-6 h-6 text-[#0E5CAD]" />
                        <h2 className="text-xl font-extrabold">
                          8. نقطة البيع والميزان الإلكتروني المباشر (نقدي • آجل • دفع جزئي • أصناف موزونة • باركود)
                        </h2>
                      </div>
                      <div className="flex flex-wrap items-center gap-2">
                        <button
                          onClick={() => setShowScaleSettingsModal(true)}
                          className="px-3.5 py-2 rounded-xl bg-cyan-700 text-white text-xs font-extrabold flex items-center gap-1.5 cursor-pointer shadow-xs"
                        >
                          <Scale className="w-4 h-4" />
                          <span>إعدادات الميزان الإلكتروني ({scaleSettings.protocol})</span>
                        </button>
                        <button
                          onClick={() => setShowBarcodeSimulator((v) => !v)}
                          className={`px-3.5 py-2 rounded-xl border text-xs font-extrabold flex items-center gap-1.5 cursor-pointer transition ${
                            showBarcodeSimulator
                              ? 'bg-[#0E5CAD] text-white border-[#0E5CAD] shadow-xs'
                              : 'bg-white/80 dark:bg-slate-800 border-white text-[#0A2547] dark:text-sky-200'
                          }`}
                        >
                          <ScanLine className="w-4 h-4" />
                          <span>محاكي قارئ الباركود</span>
                        </button>
                        <button
                          onClick={() => setShowReceiptModal(true)}
                          className="px-3.5 py-2 rounded-xl bg-white/80 dark:bg-slate-800 border border-white text-xs font-extrabold flex items-center gap-1.5 cursor-pointer"
                        >
                          <Printer className="w-4 h-4 text-[#0E5CAD]" />
                          <span>معاينة وطباعة الفاتورة</span>
                        </button>
                        <button
                          onClick={() => setShowReturnModal(true)}
                          className="px-3.5 py-2 rounded-xl bg-white/80 dark:bg-slate-800 border border-white text-xs font-extrabold flex items-center gap-1.5 cursor-pointer"
                        >
                          <RotateCcw className="w-4 h-4 text-amber-600" />
                          <span>مرتجع مبيعات</span>
                        </button>
                      </div>
                    </div>

                    {/* Electronic Weighing Scale Live LCD Digital Bar in POS */}
                    <div className="rounded-2xl p-4 bg-[#081523] text-white border border-cyan-500/40 shadow-md flex flex-wrap items-center justify-between gap-3">
                      <div className="flex items-center gap-3">
                        <div className="w-11 h-11 rounded-2xl bg-cyan-500/20 border border-cyan-400/40 flex items-center justify-center">
                          <Scale className="w-6 h-6 text-cyan-300" />
                        </div>
                        <div>
                          <div className="text-xs font-extrabold flex items-center gap-2">
                            <span>شاشة الميزان الإلكتروني المباشر (Live Electronic Scale)</span>
                            <span
                              className={`px-2 py-0.5 rounded-full text-[10px] font-bold ${
                                scaleConnected && scaleReading.status === 'STABLE'
                                  ? 'bg-emerald-500/25 text-emerald-300'
                                  : 'bg-amber-500/25 text-amber-300'
                              }`}
                            >
                              {scaleConnected ? scaleReading.statusLabelAr : 'غير متصل (Disconnected)'}
                            </span>
                            <span className="px-2 py-0.5 rounded-full text-[10px] bg-white/10 text-cyan-200 font-mono">
                              Mock Hardware Simulation
                            </span>
                          </div>
                          <div className="text-[11px] text-slate-300 font-mono mt-0.5">
                            Protocol: {scaleSettings.protocol} • Port: {scaleSettings.serialPortName} ({scaleSettings.baudRate} bps) • Frame: "{scaleReading.rawFrame}"
                            {scaleTareGrams > 0 ? ` • Tare: ${scaleTareGrams}g` : ''}
                          </div>
                        </div>
                      </div>

                      {/* Quick Weight Scenarios + Zero & Tare + Digital LCD */}
                      <div className="flex flex-wrap items-center gap-2">
                        <div className="flex flex-wrap items-center gap-1 text-[11px]">
                          <button
                            type="button"
                            onClick={() => handleSimulateScaleFrame('ST,GS,+  2.450kg')}
                            className="px-2.5 py-1 rounded-lg bg-cyan-500/20 hover:bg-cyan-500/35 border border-cyan-400/30 font-bold cursor-pointer"
                          >
                            2.450 كجم (أرز × 40 = 98.00)
                          </button>
                          <button
                            type="button"
                            onClick={() => handleSimulateScaleFrame('ST,GS,+  0.750kg')}
                            className="px-2.5 py-1 rounded-lg bg-cyan-500/20 hover:bg-cyan-500/35 border border-cyan-400/30 font-bold cursor-pointer"
                          >
                            0.750 كجم (750 جرام)
                          </button>
                          <button
                            type="button"
                            onClick={() => handleSimulateScaleFrame('US,GS,+  1.320kg')}
                            className="px-2.5 py-1 rounded-lg bg-amber-500/25 hover:bg-amber-500/40 border border-amber-400/30 font-bold cursor-pointer"
                          >
                            غير مستقر (Unstable)
                          </button>
                          <button
                            type="button"
                            onClick={() => handleSimulateScaleFrame('ST,GS,-  0.050kg')}
                            className="px-2.5 py-1 rounded-lg bg-rose-500/25 hover:bg-rose-500/40 border border-rose-400/30 font-bold cursor-pointer"
                          >
                            سالب (-0.050kg)
                          </button>
                          <button
                            type="button"
                            onClick={handleZeroScale}
                            className="px-2.5 py-1 rounded-lg bg-white/15 hover:bg-white/25 font-extrabold cursor-pointer"
                          >
                            تصفير (Zero)
                          </button>
                          <button
                            type="button"
                            onClick={handleTareScale}
                            className="px-2.5 py-1 rounded-lg bg-white/15 hover:bg-white/25 font-extrabold cursor-pointer"
                          >
                            فارغ (Tare)
                          </button>
                        </div>

                        <div className="px-4 py-1.5 rounded-xl bg-black/70 border border-cyan-400/50 text-cyan-300 font-mono text-2xl font-black tracking-wider">
                          {scaleConnected
                            ? scaleSettings.defaultUnit === 'GRM'
                              ? `${scaleReading.weightInGrams} g`
                              : `${scaleReading.weightKg.toFixed(3)} kg`
                            : '--- kg'}
                        </div>
                      </div>
                    </div>

                    <div className="grid grid-cols-1 lg:grid-cols-12 gap-5">
                      {/* Catalog Area (8 Cols) */}
                      <div className="lg:col-span-8 rounded-[24px] p-5 bg-white/65 dark:bg-slate-800/70 border border-white/90 space-y-4">
                        {/* Search + Direct Barcode Scanner Input Row */}
                        <div className="grid grid-cols-1 md:grid-cols-12 gap-2.5">
                          <div className="md:col-span-6 relative">
                            <Search className="w-4 h-4 text-slate-400 absolute top-3.5 right-4" />
                            <input
                              type="text"
                              value={posSearch}
                              onChange={(e) => setPosSearch(e.target.value)}
                              placeholder="تصفية سريعة باسم الصنف أو الباركود..."
                              className="w-full pr-10 pl-4 py-2.5 rounded-2xl bg-white/85 dark:bg-slate-900/80 border border-white text-xs font-bold"
                            />
                          </div>
                          <form
                            onSubmit={(e) => {
                              e.preventDefault();
                              handleSimulateBarcodeScan(posBarcodeInput);
                            }}
                            className="md:col-span-6 flex items-center gap-2"
                          >
                            <div className="relative flex-1">
                              <Barcode className="w-4 h-4 text-[#0E5CAD] absolute top-3 right-3.5" />
                              <input
                                type="text"
                                value={posBarcodeInput}
                                onChange={(e) => setPosBarcodeInput(e.target.value)}
                                placeholder="امسح أو أدخل الباركود (مثال: 6281000104)..."
                                className="w-full pr-10 pl-3 py-2.5 rounded-2xl bg-white/90 dark:bg-slate-900/90 border border-sky-400/50 text-xs font-mono font-bold focus:outline-none focus:ring-2 focus:ring-[#0E5CAD]"
                              />
                            </div>
                            <button
                              type="submit"
                              className="px-4 py-2.5 rounded-2xl bg-[#0A2547] hover:bg-[#0E5CAD] text-white text-xs font-extrabold flex items-center gap-1.5 shrink-0 cursor-pointer transition shadow-xs"
                            >
                              <ScanLine className="w-4 h-4 text-sky-300" />
                              <span>مسح وإضافة</span>
                            </button>
                          </form>
                        </div>

                        {/* Interactive Barcode Scanner Simulation Panel */}
                        {showBarcodeSimulator && (
                          <div className="rounded-2xl p-3.5 bg-gradient-to-r from-[#0A2547]/95 via-[#0E3A6F]/95 to-[#0E5CAD]/95 text-white border border-sky-300/30 shadow-md space-y-2.5">
                            <div className="flex flex-wrap items-center justify-between gap-2">
                              <div className="flex items-center gap-2">
                                <div className="w-7 h-7 rounded-lg bg-sky-400/20 border border-sky-300/40 flex items-center justify-center">
                                  <ScanLine className="w-4 h-4 text-sky-300" />
                                </div>
                                <div>
                                  <div className="text-xs font-extrabold">
                                    محاكاة قارئ الباركود الليزري (POS Barcode Lookup Simulator)
                                  </div>
                                  <div className="text-[10px] text-sky-200/90">
                                    انقر على أي باركود لمحاكاة قراءته عبر <code className="font-mono">PosProduct.barcode</code> وإضافته للسلة فوراً
                                  </div>
                                </div>
                              </div>
                              <div className="flex items-center gap-1.5">
                                <button
                                  type="button"
                                  onClick={() => {
                                    if (products.length === 0) return;
                                    const randomProd =
                                      products[Math.floor(Math.random() * products.length)];
                                    handleSimulateBarcodeScan(randomProd.barcode);
                                  }}
                                  className="px-2.5 py-1 rounded-lg bg-emerald-500/90 hover:bg-emerald-500 text-white text-[11px] font-extrabold flex items-center gap-1 cursor-pointer transition"
                                >
                                  <Sparkles className="w-3.5 h-3.5" />
                                  <span>مسح عشوائي</span>
                                </button>
                                <button
                                  type="button"
                                  onClick={() => handleSimulateBarcodeScan('0000999900')}
                                  className="px-2.5 py-1 rounded-lg bg-rose-500/80 hover:bg-rose-500 text-white text-[11px] font-extrabold cursor-pointer transition"
                                >
                                  تجربة باركود غير مسجل
                                </button>
                              </div>
                            </div>

                            <div className="flex flex-wrap items-center gap-1.5 pt-1">
                              {products.map((prod) => (
                                <button
                                  key={`sim-bc-${prod.id}`}
                                  type="button"
                                  onClick={() => handleSimulateBarcodeScan(prod.barcode)}
                                  className="px-2.5 py-1.5 rounded-xl bg-white/12 hover:bg-white/25 border border-white/20 text-left flex items-center gap-2 transition cursor-pointer group"
                                  title={`مسح باركود ${prod.nameAr} (${prod.barcode})`}
                                >
                                  <Barcode className="w-3.5 h-3.5 text-sky-300 group-hover:scale-110 transition" />
                                  <div>
                                    <div className="text-[11px] font-extrabold leading-tight">
                                      {prod.nameAr}
                                    </div>
                                    <div className="text-[10px] font-mono text-sky-200">
                                      {prod.barcode}
                                    </div>
                                  </div>
                                </button>
                              ))}
                            </div>

                            {lastScannedResult && (
                              <div
                                className={`mt-1 px-3 py-2 rounded-xl border text-xs flex flex-wrap items-center justify-between gap-2 ${
                                  lastScannedResult.status === 'success'
                                    ? 'bg-emerald-500/20 border-emerald-300/40 text-emerald-100'
                                    : 'bg-rose-500/25 border-rose-300/40 text-rose-100'
                                }`}
                              >
                                <div className="flex items-center gap-2">
                                  {lastScannedResult.status === 'success' ? (
                                    <CheckCircle2 className="w-4 h-4 text-emerald-300 shrink-0" />
                                  ) : (
                                    <AlertTriangle className="w-4 h-4 text-rose-300 shrink-0" />
                                  )}
                                  {lastScannedResult.status === 'success' &&
                                  lastScannedResult.product ? (
                                    <span>
                                      تمت مطابقة الباركود{' '}
                                      <strong className="font-mono underline">
                                        {lastScannedResult.scannedCode}
                                      </strong>{' '}
                                      → <strong>{lastScannedResult.product.nameAr}</strong> (
                                      {lastScannedResult.product.sku} •{' '}
                                      {lastScannedResult.product.unitAr} •{' '}
                                      {lastScannedResult.product.conversionText}) — السعر:{' '}
                                      <strong>
                                        {lastScannedResult.product.price.toFixed(2)} {currency}
                                      </strong>
                                    </span>
                                  ) : (
                                    <span>
                                      فشل مطابقة الباركود{' '}
                                      <strong className="font-mono underline">
                                        {lastScannedResult.scannedCode}
                                      </strong>{' '}
                                      — الصنف غير موجود في كتالوج الفرع.
                                    </span>
                                  )}
                                </div>
                                <span className="text-[10px] opacity-80 font-mono">
                                  {lastScannedResult.timestamp}
                                </span>
                              </div>
                            )}
                          </div>
                        )}

                        <div className="flex flex-wrap items-center justify-between gap-2 bg-sky-50/90 dark:bg-slate-900/70 p-2.5 rounded-2xl border border-sky-200/80 text-xs">
                          <div className="flex flex-wrap items-center gap-1.5">
                            <Scale className="w-4 h-4 text-[#0E5CAD]" />
                            <span className="font-extrabold text-[#0A2547] dark:text-sky-200">
                              وزن البن بالجرام عند الضغط:
                            </span>
                            {[
                              { g: 50, label: '50 جم' },
                              { g: 100, label: '100 جم' },
                              { g: 125, label: '125 جم (ثمن)' },
                              { g: 250, label: '250 جم (ربع ك)' },
                              { g: 500, label: '500 جم (نصف ك)' },
                              { g: 1000, label: '1000 جم (1 كجم)' },
                              { g: 0, label: 'قراءة الميزان' },
                            ].map((p) => (
                              <button
                                key={p.g}
                                type="button"
                                onClick={() => setPosQuickGrams(p.g)}
                                className={`px-2.5 py-1 rounded-lg font-extrabold transition cursor-pointer ${
                                  posQuickGrams === p.g
                                    ? 'bg-[#0E5CAD] text-white shadow-xs'
                                    : 'bg-white dark:bg-slate-800 text-[#0A2547] dark:text-slate-200 border border-slate-200'
                                }`}
                              >
                                {p.label}
                              </button>
                            ))}
                          </div>
                          <button
                            type="button"
                            onClick={() => setShowAddProductModal(true)}
                            className="px-3 py-1.5 rounded-xl bg-[#0A2547] text-white font-extrabold flex items-center gap-1 cursor-pointer"
                          >
                            <Plus className="w-3.5 h-3.5" />
                            <span>إضافة صنف + السعر (رصيد 30)</span>
                          </button>
                        </div>

                        <div className="flex flex-wrap items-center gap-2">
                          {[
                            { id: 'drinks', label: 'بن ومشروبات' },
                            { id: 'food', label: 'أطعمة وعطارة' },
                            { id: 'sweets', label: 'مكسرات وحلويات' },
                            { id: 'meals', label: 'وجبات' },
                            { id: 'all', label: `كل الأصناف (${products.length})` },
                          ].map((cat) => (
                            <button
                              key={cat.id}
                              onClick={() => setPosCategory(cat.id as typeof posCategory)}
                              className={`px-5 py-2 rounded-xl text-xs font-extrabold transition cursor-pointer ${
                                posCategory === cat.id
                                  ? 'bg-[#0A2547] text-white shadow-sm'
                                  : 'bg-white/75 dark:bg-slate-700/70 text-[#0A2547] dark:text-slate-200'
                              }`}
                            >
                              {cat.label}
                            </button>
                          ))}
                        </div>

                        <div className="grid grid-cols-2 sm:grid-cols-4 gap-3.5 pt-1 max-h-[420px] overflow-y-auto pr-1">
                          {filteredPosProducts.slice(0, 32).map((prod) => (
                            <div
                              key={prod.id}
                              onClick={() => addToCart(prod)}
                              className={`rounded-2xl p-3.5 bg-white/80 dark:bg-slate-900/70 border hover:border-[#0E5CAD] shadow-xs transition flex flex-col items-center text-center gap-1.5 cursor-pointer ${
                                prod.isSoldByWeight ? 'border-cyan-400/70 ring-1 ring-cyan-400/30' : 'border-white'
                              }`}
                            >
                              <div className="w-full flex items-center justify-between text-[10px]">
                                <span className="font-mono text-slate-400">{prod.sku}</span>
                                {prod.isSoldByWeight ? (
                                  <span className="px-1.5 py-0.5 rounded-md bg-cyan-500/15 text-cyan-800 dark:text-cyan-300 font-extrabold flex items-center gap-0.5">
                                    <Scale className="w-2.5 h-2.5" />
                                    <span>موزون (KG)</span>
                                  </span>
                                ) : (
                                  <span className="px-1.5 py-0.5 rounded-md bg-slate-100 dark:bg-slate-800 text-slate-600 dark:text-slate-300 font-bold">
                                    {prod.unitAr}
                                  </span>
                                )}
                              </div>
                              <div className={`w-11 h-11 rounded-2xl bg-gradient-to-br ${prod.iconBg} flex items-center justify-center`}>
                                {prod.isSoldByWeight ? (
                                  <Scale className="w-5 h-5 text-cyan-700 dark:text-cyan-300" />
                                ) : (
                                  <ShoppingCart className="w-5 h-5 text-[#0A2547] dark:text-sky-200" />
                                )}
                              </div>
                              <div className="font-extrabold text-xs line-clamp-1">{prod.nameAr}</div>
                              <div className="text-xs font-extrabold text-[#0E5CAD] dark:text-sky-300">
                                {prod.price.toFixed(2)} {currency} {prod.isSoldByWeight ? '/ كجم' : ''}
                              </div>
                              <div className="w-full flex items-center gap-1 mt-1">
                                <button
                                  type="button"
                                  onClick={(e) => {
                                    e.stopPropagation();
                                    handleSimulateBarcodeScan(prod.barcode);
                                  }}
                                  className="flex-1 px-2 py-1 rounded-lg bg-slate-100 hover:bg-[#0A2547] hover:text-white dark:bg-slate-800 dark:hover:bg-sky-600 text-[10px] font-mono font-bold text-slate-600 dark:text-slate-300 flex items-center justify-center gap-1 transition cursor-pointer"
                                  title="محاكاة مسح باركود هذا الصنف"
                                >
                                  <Barcode className="w-3 h-3 shrink-0" />
                                  <span className="truncate">{prod.barcode}</span>
                                </button>
                                {prod.isSoldByWeight && (
                                  <button
                                    type="button"
                                    onClick={(e) => {
                                      e.stopPropagation();
                                      setManualWeightModalProduct(prod);
                                    }}
                                    className="px-2 py-1 rounded-lg bg-amber-500/20 hover:bg-amber-500 hover:text-white text-amber-800 dark:text-amber-300 text-[10px] font-extrabold transition cursor-pointer"
                                    title="إدخال وزن يدوي بصلاحية خاصة"
                                  >
                                    يدوي
                                  </button>
                                )}
                              </div>
                            </div>
                          ))}
                        </div>
                      </div>

                      {/* Cart & Payment Mode Pane (4 Cols) */}
                      <div className="lg:col-span-4 rounded-[24px] p-5 bg-white/75 dark:bg-slate-800/80 border border-white/90 flex flex-col justify-between min-h-[420px]">
                        <div className="space-y-3">
                          <div className="flex items-center justify-between border-b border-slate-200/80 pb-3">
                            <span className="font-extrabold text-base">سلة المبيعات وطريقة الدفع</span>
                            <button
                              onClick={() => setCart([])}
                              className="text-rose-600 hover:bg-rose-50 p-1.5 rounded-lg cursor-pointer"
                            >
                              <Trash2 className="w-4 h-4" />
                            </button>
                          </div>

                          <div className="grid grid-cols-3 gap-1.5 bg-slate-100/80 dark:bg-slate-900/70 p-1 rounded-xl text-xs font-extrabold">
                            {[
                              { mode: 'CASH' as PosPaymentMode, label: 'نقدي (PAID)' },
                              { mode: 'CREDIT' as PosPaymentMode, label: 'آجل (UNPAID)' },
                              { mode: 'PARTIAL' as PosPaymentMode, label: 'دفع جزئي' },
                            ].map((m) => (
                              <button
                                key={m.mode}
                                onClick={() => setPosPaymentMode(m.mode)}
                                className={`py-2 rounded-lg transition cursor-pointer ${
                                  posPaymentMode === m.mode ? 'bg-[#0A2547] text-white' : 'text-slate-600 dark:text-slate-300'
                                }`}
                              >
                                {m.label}
                              </button>
                            ))}
                          </div>

                          {posPaymentMode !== 'CASH' && (
                            <div className="p-3 rounded-xl bg-amber-50/80 dark:bg-slate-900/80 border border-amber-300/60 space-y-2 text-xs">
                              <div className="font-extrabold">اختر العميل ({customers.length} عميل):</div>
                              <select
                                value={posCustomerId}
                                onChange={(e) => setPosCustomerId(e.target.value)}
                                className="w-full p-2 rounded-lg bg-white dark:bg-slate-800 border border-slate-300 font-bold"
                              >
                                {customers.map((c) => (
                                  <option key={c.id} value={c.id}>
                                    {c.nameAr} (الرصيد: {c.currentBalance} / الحد: {c.creditLimit})
                                  </option>
                                ))}
                              </select>
                              {posPaymentMode === 'PARTIAL' && (
                                <div className="flex items-center justify-between gap-2 pt-1">
                                  <span className="font-bold">المسدد نقداً الآن:</span>
                                  <input
                                    type="number"
                                    value={posInitialPaid}
                                    onChange={(e) => setPosInitialPaid(e.target.value)}
                                    className="w-24 px-2 py-1 rounded-lg bg-white dark:bg-slate-800 border border-slate-300 font-extrabold text-center"
                                  />
                                </div>
                              )}
                            </div>
                          )}

                          <div className="space-y-2 max-h-64 overflow-y-auto">
                            {cart.map((line) => {
                              const grams = Math.round(line.qty * 1000);
                              return (
                                <div
                                  key={`${line.product.id}-${line.weightSource}`}
                                  className="text-xs bg-white/70 dark:bg-slate-900/60 px-3 py-2.5 rounded-xl border border-slate-100 dark:border-slate-700 space-y-2"
                                >
                                  <div className="flex items-center justify-between gap-2">
                                    <div className="space-y-0.5">
                                      <div className="font-extrabold flex items-center gap-1.5">
                                        <span>{line.product.nameAr}</span>
                                      </div>
                                      <div className="text-[11px] text-slate-600 dark:text-slate-300 font-mono font-bold">
                                        {line.product.isSoldByWeight
                                          ? `${grams} جرام (${line.qty.toFixed(3)} كجم) × ${line.product.price.toFixed(2)} = ${(line.lineTotalMinor / 100).toFixed(2)} ${currency}`
                                          : `${line.qty} × ${line.product.price.toFixed(2)} = ${(line.lineTotalMinor / 100).toFixed(2)} ${currency}`}
                                      </div>
                                    </div>
                                    <div className="flex items-center gap-1">
                                      <button
                                        onClick={() =>
                                          updateCartQty(
                                            line.product.id,
                                            line.product.isSoldByWeight ? -0.05 : -1
                                          )
                                        }
                                        className="p-1 rounded-lg bg-slate-200/70 dark:bg-slate-700 cursor-pointer"
                                        title={line.product.isSoldByWeight ? 'إنقاص 50 جرام' : 'إنقاص 1'}
                                      >
                                        <Minus className="w-3.5 h-3.5" />
                                      </button>
                                      {line.product.isSoldByWeight ? (
                                        <div className="flex items-center gap-1">
                                          <input
                                            type="number"
                                            min={10}
                                            step={25}
                                            value={grams}
                                            onChange={(e) => {
                                              const val = Number(e.target.value);
                                              if (!Number.isNaN(val) && val > 0) {
                                                setCartLineGrams(line.product.id, val);
                                              }
                                            }}
                                            className="w-16 px-1.5 py-0.5 rounded-lg border border-sky-400 bg-white dark:bg-slate-800 font-extrabold text-center font-mono text-xs text-[#0E5CAD] dark:text-sky-300"
                                            title="اكتب عدد الجرامات مباشرة"
                                          />
                                          <span className="text-[10px] font-extrabold text-[#0E5CAD]">جم</span>
                                        </div>
                                      ) : (
                                        <span className="font-extrabold min-w-[36px] text-center font-mono">
                                          {line.qty}
                                        </span>
                                      )}
                                      <button
                                        onClick={() =>
                                          updateCartQty(
                                            line.product.id,
                                            line.product.isSoldByWeight ? 0.05 : 1
                                          )
                                        }
                                        className="p-1 rounded-lg bg-slate-200/70 dark:bg-slate-700 cursor-pointer"
                                        title={line.product.isSoldByWeight ? 'زيادة 50 جرام' : 'زيادة 1'}
                                      >
                                        <Plus className="w-3.5 h-3.5" />
                                      </button>
                                    </div>
                                  </div>
                                  {line.product.isSoldByWeight && (
                                    <div className="flex flex-wrap items-center gap-1 pt-1 border-t border-slate-200/60">
                                      <span className="text-[10px] text-slate-500 font-bold">وزن سريع:</span>
                                      {[50, 100, 125, 250, 500, 1000].map((g) => (
                                        <button
                                          key={g}
                                          type="button"
                                          onClick={() => setCartLineGrams(line.product.id, g)}
                                          className={`px-2 py-0.5 rounded-md text-[10px] font-extrabold transition cursor-pointer ${
                                            grams === g
                                              ? 'bg-[#0E5CAD] text-white'
                                              : 'bg-sky-500/10 text-[#0A2547] dark:text-sky-200 hover:bg-sky-500/20'
                                          }`}
                                        >
                                          {g === 1000 ? '1 كجم' : `${g} جم`}
                                        </button>
                                      ))}
                                    </div>
                                  )}
                                </div>
                              );
                            })}
                          </div>
                        </div>

                        <div className="space-y-2.5 pt-4 border-t border-slate-200/80">
                          <div className="flex items-center justify-between text-base font-extrabold">
                            <span>الإجمالي الصافي</span>
                            <span className="text-lg text-[#0E5CAD] dark:text-sky-300">
                              {cartTotal.toFixed(2)} {currency}
                            </span>
                          </div>
                          <button
                            disabled={cart.length === 0}
                            onClick={completePosCheckout}
                            className="w-full py-3 rounded-2xl bg-[#0A2547] hover:bg-[#0E5CAD] disabled:opacity-40 text-white font-extrabold text-sm flex items-center justify-center gap-2 shadow-md cursor-pointer"
                          >
                            <CheckCircle2 className="w-4 h-4" />
                            <span>إتمام الفاتورة وطباعة الإيصال</span>
                          </button>
                        </div>
                      </div>
                    </div>
                  </div>
                )}

                {/* ============================================================== */}
                {/* SCREEN 9: PURCHASES & SUPPLIERS — المشتريات والموردون */}
                {/* ============================================================== */}
                {activeScreen === 'purchases' && (
                  <div className="space-y-4">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div className="flex items-center gap-2">
                        <Truck className="w-6 h-6 text-[#0E5CAD]" />
                        <h2 className="text-xl font-extrabold">
                          9. المشتريات والموردون ({suppliers.length} مورد • {scopedPurchaseInvoices.length} فاتورة شراء معتمدة • تحديث WAC)
                        </h2>
                      </div>
                      <button
                        onClick={() => {
                          setSuppliers((prev) =>
                            prev.map((s, idx) => (idx === 0 ? { ...s, balance: s.balance + 3500 } : s))
                          );
                          triggerToast('تم اعتماد فاتورة مشتريات جديدة وتحديث المتوسط المرجح للتكلفة (WAC) وأرصدة المخزن.');
                        }}
                        className="px-4 py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold flex items-center gap-1.5 cursor-pointer"
                      >
                        <Plus className="w-4 h-4" />
                        <span>فاتورة شراء جديدة (تحديث WAC)</span>
                      </button>
                    </div>

                    <div className="grid grid-cols-1 md:grid-cols-3 gap-4 max-h-[520px] overflow-y-auto pr-1">
                      {suppliers.map((sup) => (
                        <div key={sup.id} className="rounded-2xl p-5 bg-white/80 dark:bg-slate-800 border border-white space-y-3">
                          <div className="flex items-center justify-between">
                            <span className="text-xs font-mono font-bold text-slate-500">{sup.code}</span>
                            <span className="text-xs font-bold text-[#0E5CAD]">آخر فاتورة: {sup.lastInvoiceNo}</span>
                          </div>
                          <div className="font-extrabold text-base">{sup.nameAr}</div>
                          <div className="text-xs text-slate-500">هاتف: {sup.phone}</div>
                          <div className="pt-2 border-t border-slate-200 flex items-center justify-between">
                            <span className="text-xs">الرصيد المستحق للمورد:</span>
                            <span className="font-extrabold text-amber-700">
                              {sup.balance.toFixed(2)} {currency}
                            </span>
                          </div>
                          <div className="grid grid-cols-2 gap-2 pt-2">
                            <button
                              onClick={() => setSelectedSupplierStatement(sup)}
                              className="py-2 rounded-xl bg-slate-100 dark:bg-slate-700 text-xs font-extrabold cursor-pointer"
                            >
                              كشف حساب المورد
                            </button>
                            <button
                              onClick={() => {
                                if (sup.balance <= 0) return;
                                const paid = Math.min(2000, sup.balance);
                                setSuppliers((prev) =>
                                  prev.map((x) => (x.id === sup.id ? { ...x, balance: x.balance - paid } : x))
                                );
                                setCashOutflows((v) => v + paid);
                                triggerToast(`تم سداد دفعة مورد بقيمة ${paid} ${currency} لـ ${sup.nameAr}.`);
                              }}
                              className="py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold cursor-pointer"
                            >
                              سداد دفعة (2,000)
                            </button>
                          </div>
                        </div>
                      ))}
                    </div>
                  </div>
                )}

                {/* ============================================================== */}
                {/* SCREEN 10: CASH & SHIFTS — الخزينة والورديات */}
                {/* ============================================================== */}
                {activeScreen === 'cash' && (
                  <div className="space-y-4">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div className="flex items-center gap-2">
                        <Calculator className="w-6 h-6 text-[#0E5CAD]" />
                        <h2 className="text-xl font-extrabold">
                          10. الخزينة والورديات والمصروفات ومطابقة العجز والزيادة
                        </h2>
                      </div>
                      <button
                        onClick={() => {
                          setShiftOpen(!shiftOpen);
                          triggerToast(
                            shiftOpen
                              ? 'تم إغلاق الوردية ومطابقة النقدية المتوقعة مع النقدية المعدودة فعلياً.'
                              : 'تم فتح وردية خزينة جديدة برصيد افتتاحي 5,000.'
                          );
                        }}
                        className={`px-4 py-2 rounded-xl text-white text-xs font-extrabold cursor-pointer ${
                          shiftOpen ? 'bg-rose-700' : 'bg-emerald-700'
                        }`}
                      >
                        {shiftOpen ? 'إغلاق الوردية ومطابقة الجرد' : 'فتح وردية جديدة'}
                      </button>
                    </div>

                    <div className="grid grid-cols-1 md:grid-cols-4 gap-4">
                      <div className="rounded-2xl p-4 bg-white/80 dark:bg-slate-800 border border-white">
                        <div className="text-xs text-slate-500">الرصيد الافتتاحي للوردية</div>
                        <div className="text-xl font-black mt-1">{openingCash.toFixed(2)} {currency}</div>
                      </div>
                      <div className="rounded-2xl p-4 bg-white/80 dark:bg-slate-800 border border-white">
                        <div className="text-xs text-slate-500">المقبوضات النقدية (مبيعات + سندات قبض)</div>
                        <div className="text-xl font-black text-emerald-600 mt-1">+{cashInflows.toFixed(2)} {currency}</div>
                      </div>
                      <div className="rounded-2xl p-4 bg-white/80 dark:bg-slate-800 border border-white">
                        <div className="text-xs text-slate-500">المدفوعات والمصروفات والسلف</div>
                        <div className="text-xl font-black text-rose-600 mt-1">-{cashOutflows.toFixed(2)} {currency}</div>
                      </div>
                      <div className="rounded-2xl p-4 bg-[#0A2547] text-white">
                        <div className="text-xs text-sky-200">النقدية المتوقعة بالدرج الآن</div>
                        <div className="text-xl font-black mt-1">{expectedCash.toFixed(2)} {currency}</div>
                      </div>
                    </div>

                    <div className="rounded-2xl p-5 bg-white/80 dark:bg-slate-800 border border-white grid grid-cols-1 md:grid-cols-2 gap-4 items-center text-xs">
                      <div className="space-y-2">
                        <div className="font-extrabold text-sm">تسجيل مصروف تشغيلي أو حركة خزينة يدوية</div>
                        <div className="flex flex-wrap gap-2">
                          <button
                            onClick={() => {
                              setCashOutflows((v) => v + 250);
                              triggerToast('تم تسجيل مصروف تشغيلي (كهرباء وضيافة: 250) وخصمه من الوردية.');
                            }}
                            className="px-3.5 py-2 rounded-xl bg-rose-600/15 text-rose-800 dark:text-rose-200 font-extrabold cursor-pointer"
                          >
                            + تسجيل مصروف تشغيلي (250 {currency})
                          </button>
                          <button
                            onClick={() => {
                              setCashInflows((v) => v + 1000);
                              triggerToast('تم تسجيل حركة توريد نقدي يدوي للخزينة (+1,000).');
                            }}
                            className="px-3.5 py-2 rounded-xl bg-emerald-600/15 text-emerald-800 dark:text-emerald-200 font-extrabold cursor-pointer"
                          >
                            + إيداع خزينة يدوي (1,000 {currency})
                          </button>
                        </div>
                      </div>
                      <div className="space-y-2 border-r border-slate-200 pr-4">
                        <div className="font-extrabold text-sm">مراجعة فروقات الوردية (المتوقع مقابل المعدود)</div>
                        <div className="flex items-center gap-3">
                          <span>النقدية المعدودة فعلياً:</span>
                          <input
                            type="number"
                            value={countedCashInput}
                            onChange={(e) => setCountedCashInput(e.target.value)}
                            className="w-28 px-3 py-1.5 rounded-xl bg-white dark:bg-slate-900 border border-slate-300 font-extrabold text-center"
                          />
                          <span className="font-extrabold">
                            الفرق: {((Number(countedCashInput) || 0) - expectedCash).toFixed(2)} {currency}
                          </span>
                        </div>
                      </div>
                    </div>
                  </div>
                )}

                {/* ============================================================== */}
                {/* SCREEN 11: RESTAURANT & CAFE — المطاعم والكافيهات (4 Tabs) */}
                {/* ============================================================== */}
                {activeScreen === 'restaurant' && (
                  <div className="space-y-4">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div className="flex items-center gap-2.5">
                        <ChefHat className="w-6 h-6 text-[#0E5CAD]" />
                        <h2 className="text-xl font-extrabold">11. المطاعم والكافيهات (صفحة موحدة بـ 4 تبويبات رئيسية)</h2>
                      </div>

                      <div className="flex flex-wrap items-center gap-2">
                        {[
                          { id: 'tables', label: 'أ. الطاولات (Tables)' },
                          { id: 'orders', label: 'ب. الطلبات وتقسيم الفاتورة' },
                          { id: 'kitchen', label: 'ج. شاشة المطبخ (KDS)' },
                          { id: 'recipes', label: 'د. الوصفات والهالك والتقارير' },
                        ].map((t) => (
                          <button
                            key={t.id}
                            onClick={() => setRestTab(t.id as typeof restTab)}
                            className={`px-4 py-2 rounded-xl text-xs font-extrabold transition cursor-pointer ${
                              restTab === t.id
                                ? 'bg-[#0A2547] text-white shadow-sm'
                                : 'bg-white/75 dark:bg-slate-800 text-[#0A2547] dark:text-slate-200'
                            }`}
                          >
                            {t.label}
                          </button>
                        ))}
                      </div>
                    </div>

                    <div className="rounded-[24px] p-5 bg-white/70 dark:bg-slate-800/75 border border-white/90">
                      {restTab === 'tables' && (
                        <div className="space-y-4">
                          <div className="flex flex-wrap items-center justify-between gap-2">
                            <span className="text-xs font-bold text-slate-600 dark:text-slate-300">
                              {transferSourceTable !== null
                                ? `اختر الطاولة المتاحة لنقل طلب طاولة ${transferSourceTable} إليها...`
                                : 'اضغط على أي طاولة لتغيير حالتها (متاحة / مشغولة / محجوزة) أو نقل ودمج الطاولات'}
                            </span>
                            <button
                              onClick={() => {
                                const occupied = tables.find((x) => x.status === 'OCCUPIED');
                                if (occupied) setTransferSourceTable(occupied.number);
                              }}
                              className="px-3.5 py-1.5 rounded-xl bg-white dark:bg-slate-700 text-xs font-extrabold flex items-center gap-1.5 border border-slate-200 cursor-pointer"
                            >
                              <ArrowLeftRight className="w-3.5 h-3.5" />
                              <span>نقل / دمج طاولة مشغولة</span>
                            </button>
                          </div>

                          <div className="grid grid-cols-2 sm:grid-cols-3 gap-4">
                            {tables.map((t) => {
                              const isOccupied = t.status === 'OCCUPIED';
                              const isReserved = t.status === 'RESERVED';
                              const cardStyle = isOccupied
                                ? 'bg-gradient-to-br from-[#6BA6E8]/85 to-[#4B89DA]/90 text-[#0A2547] border-sky-400'
                                : isReserved
                                ? 'bg-gradient-to-br from-[#F2C47E]/85 to-[#E2A952]/85 text-[#543407] border-amber-400'
                                : 'bg-white/90 dark:bg-slate-900/80 text-[#0A2547] dark:text-white border-white';

                              return (
                                <button
                                  key={t.id}
                                  onClick={() => handleTableClick(t)}
                                  className={`rounded-[22px] p-5 border shadow-sm hover:scale-[1.01] transition flex flex-col items-center justify-center gap-1.5 cursor-pointer ${cardStyle}`}
                                >
                                  <Utensils className="w-7 h-7 opacity-85" />
                                  <div className="text-base font-extrabold">{t.nameAr}</div>
                                  <div className="text-[11px] opacity-80">{t.sectionAr} • {t.guests} مقاعد</div>
                                  <div className="text-xs font-extrabold mt-1">
                                    {isOccupied
                                      ? `مشغولة (${t.orderTotal?.toFixed(0) ?? 95} ${currency})`
                                      : isReserved
                                      ? 'محجوزة'
                                      : 'متاحة'}
                                  </div>
                                </button>
                              );
                            })}
                          </div>
                        </div>
                      )}

                      {restTab === 'orders' && (
                        <div className="space-y-4 text-xs">
                          <div className="flex flex-wrap items-center justify-between gap-2">
                            <h3 className="text-base font-extrabold">إدارة الطلبات المفتوحة وتقسيم الفاتورة (Split Bill)</h3>
                            <div className="flex gap-2">
                              <button
                                onClick={() => triggerToast('تم تقسيم فاتورة طاولة 1 بالتساوي وإصدار إيصالين مستقلين.')}
                                className="px-3.5 py-2 rounded-xl bg-[#0E5CAD] text-white font-extrabold cursor-pointer"
                              >
                                تقسيم الفاتورة (Split Bill)
                              </button>
                              <button
                                onClick={() => triggerToast('تم إلغاء الصنف مع تسجيل حركة عكس مخزني / هالك موثقة.')}
                                className="px-3.5 py-2 rounded-xl bg-amber-500/20 text-amber-900 dark:text-amber-200 font-extrabold cursor-pointer"
                              >
                                إلغاء صنف مع توثيق السبب
                              </button>
                            </div>
                          </div>
                          <div className="p-4 rounded-2xl bg-white/85 dark:bg-slate-900/75 border border-slate-200 space-y-2">
                            <div className="font-extrabold text-sm">طلب طاولة 1 — الصالة الرئيسية (الإجمالي: 145.00 {currency})</div>
                            <div>• 2× قهوة مختصة V60 (إضافة: حليب لوز) — 50.00 {currency}</div>
                            <div>• 1× وجبة الإفطار الملكية الفاخرة — 55.00 {currency}</div>
                            <div>• 2× عصير برتقال طبيعي — 40.00 {currency}</div>
                          </div>
                        </div>
                      )}

                      {restTab === 'kitchen' && (
                        <div className="space-y-3 text-xs">
                          <h3 className="text-base font-extrabold">شاشة المطبخ اللحظية (Kitchen Display System - KDS)</h3>
                          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                            {kitchenTickets.map((tk) => (
                              <div key={tk.id} className="p-4 rounded-2xl bg-white/90 dark:bg-slate-900 border border-slate-200 space-y-2">
                                <div className="flex items-center justify-between">
                                  <span className="font-extrabold text-sm">{tk.tableAr} ({tk.id})</span>
                                  <span className="px-2.5 py-0.5 rounded-full bg-amber-500/20 text-amber-800 font-bold">
                                    {tk.status} • منذ {tk.elapsed}
                                  </span>
                                </div>
                                <div className="font-bold text-slate-700 dark:text-slate-200">{tk.itemsAr}</div>
                                <button
                                  onClick={() => {
                                    setKitchenTickets((prev) =>
                                      prev.map((x) => (x.id === tk.id ? { ...x, status: 'READY_TO_SERVE' } : x))
                                    );
                                    triggerToast(`تم تحديث حالة تذكرة المطبخ (${tk.id}) إلى جاهز للتقديم!`);
                                  }}
                                  className="w-full py-2 rounded-xl bg-emerald-700 text-white font-extrabold cursor-pointer"
                                >
                                  تحديث الحالة: جاهز للتقديم ✓
                                </button>
                              </div>
                            ))}
                          </div>
                        </div>
                      )}

                      {restTab === 'recipes' && (
                        <div className="space-y-3 text-xs">
                          <div className="flex flex-wrap items-center justify-between gap-2">
                            <h3 className="font-extrabold text-base flex items-center gap-2">
                              <BookOpen className="w-5 h-5 text-[#0E5CAD]" />
                              <span>وصفات الأصناف (BOM) وخصم المكونات التلقائي وتسجيل الهالك</span>
                            </h3>
                            <button
                              onClick={() => triggerToast('تم تسجيل هالك مطبخ وخصمه من مخزون الكافيه.')}
                              className="px-3.5 py-2 rounded-xl bg-rose-700 text-white font-extrabold cursor-pointer"
                            >
                              + تسجيل هالك مطبخ (Kitchen Waste)
                            </button>
                          </div>
                          <div className="p-4 rounded-2xl bg-white/85 dark:bg-slate-900/70 space-y-2">
                            <div className="font-extrabold text-sm">
                              قهوة مختصة V60 — تكلفة الوصفة المعيارية: 6.40 {currency} (Food Cost: 25.6%)
                            </div>
                            <div>• بن كولومبي محمص: 0.018 كجم (يُخصم تلقائياً من مستودع الكافيه عند إرسال الطلب للمطبخ)</div>
                            <div>• فلتر ترشيح ورقي: 1 قطعة</div>
                          </div>
                        </div>
                      )}
                    </div>
                  </div>
                )}

                {/* ============================================================== */}
                {/* SCREEN 12: CUSTOMERS — العملاء والائتمان وسندات القبض */}
                {/* ============================================================== */}
                {activeScreen === 'customers' && (
                  <div className="space-y-4">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div className="flex items-center gap-2.5">
                        <UserCheck className="w-6 h-6 text-[#0E5CAD]" />
                        <h2 className="text-xl font-extrabold">
                          12. العملاء والحد الائتماني وسندات القبض وكشف الحساب ({customers.length} عميل)
                        </h2>
                      </div>
                      <button
                        onClick={() => {
                          const nextNum = customers.length + 1;
                          const newCust: CustomerItem = {
                            id: `c${nextNum}`,
                            code: `CUST-00${nextNum}`,
                            nameAr: `عميل تجاري جديد #${nextNum}`,
                            phone: '0564445566',
                            creditLimit: 4000,
                            currentBalance: 0,
                          };
                          setCustomers((p) => [...p, newCust]);
                          setSelectedCustomerId(newCust.id);
                          triggerToast(`تم إنشاء ملف العميل (${newCust.nameAr}) بحد ائتماني 4,000 ${currency}.`);
                        }}
                        className="px-4 py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold flex items-center gap-1.5 cursor-pointer"
                      >
                        <Plus className="w-4 h-4" />
                        <span>إضافة عميل جديد</span>
                      </button>
                    </div>

                    <div className="grid grid-cols-1 lg:grid-cols-12 gap-5">
                      <div className="lg:col-span-5 rounded-[24px] p-5 bg-white/65 dark:bg-slate-800/70 border border-white/90 space-y-3">
                        <h3 className="font-extrabold text-sm">قائمة العملاء والأرصدة القائمة ({customers.length})</h3>
                        <div className="space-y-2.5 max-h-[450px] overflow-y-auto pr-1">
                          {customers.map((c) => {
                            const isSelected = c.id === selectedCustomer?.id;
                            return (
                              <div
                                key={c.id}
                                onClick={() => setSelectedCustomerId(c.id)}
                                className={`p-3.5 rounded-2xl border transition cursor-pointer flex items-center justify-between ${
                                  isSelected
                                    ? 'bg-[#0A2547] text-white border-[#0A2547] shadow-md'
                                    : 'bg-white/85 dark:bg-slate-900/75 border-white'
                                }`}
                              >
                                <div>
                                  <div className="font-extrabold text-sm">{c.nameAr}</div>
                                  <div className={`text-xs ${isSelected ? 'text-sky-200' : 'text-slate-500'}`}>
                                    {c.code} • {c.phone} • الحد: {c.creditLimit.toFixed(0)} {currency}
                                  </div>
                                </div>
                                <div className="text-end">
                                  <div className="text-xs opacity-75">الرصيد القائم</div>
                                  <div className="font-extrabold text-sm">
                                    {c.currentBalance.toFixed(2)} {currency}
                                  </div>
                                </div>
                              </div>
                            );
                          })}
                        </div>
                      </div>

                      <div className="lg:col-span-7 rounded-[24px] p-5 bg-white/75 dark:bg-slate-800/80 border border-white/90 space-y-4">
                        <div className="flex flex-wrap items-center justify-between gap-3 border-b border-slate-200/80 pb-3">
                          <div>
                            <div className="text-base font-extrabold">{selectedCustomer?.nameAr}</div>
                            <div className="text-xs text-slate-500">
                              الرصيد الحالي: {selectedCustomer?.currentBalance.toFixed(2)} {currency} | المتبقي من الحد الائتماني:{' '}
                              {Math.max(0, (selectedCustomer?.creditLimit ?? 0) - (selectedCustomer?.currentBalance ?? 0)).toFixed(2)} {currency}
                            </div>
                          </div>
                          <div className="flex items-center gap-2">
                            <input
                              type="number"
                              value={receiptAmountInput}
                              onChange={(e) => setReceiptAmountInput(e.target.value)}
                              className="w-24 px-3 py-1.5 rounded-xl bg-white dark:bg-slate-900 border border-slate-300 text-xs font-extrabold text-center"
                            />
                            <button
                              onClick={handleCollectCustomerReceipt}
                              className="px-4 py-2 rounded-xl bg-emerald-700 hover:bg-emerald-600 text-white text-xs font-extrabold flex items-center gap-1.5 cursor-pointer"
                            >
                              <Receipt className="w-3.5 h-3.5" />
                              <span>تحصيل سند قبض</span>
                            </button>
                          </div>
                        </div>

                        <div className="overflow-x-auto">
                          <table className="w-full text-xs text-right">
                            <thead>
                              <tr className="border-b border-slate-200 text-slate-500">
                                <th className="py-2">التاريخ</th>
                                <th className="py-2">نوع الحركة</th>
                                <th className="py-2">المرجع</th>
                                <th className="py-2">مدين (+)</th>
                                <th className="py-2">دائن (-)</th>
                                <th className="py-2">الرصيد بعد الحركة</th>
                              </tr>
                            </thead>
                            <tbody>
                              {selectedCustomerEntries.map((e) => (
                                <tr key={e.id} className="border-b border-slate-100 dark:border-slate-700/60">
                                  <td className="py-2.5 font-mono">{e.dateStr}</td>
                                  <td className="py-2.5 font-bold">{e.typeAr}</td>
                                  <td className="py-2.5 font-mono">{e.refNo}</td>
                                  <td className="py-2.5 font-extrabold text-amber-700">
                                    {e.debit > 0 ? e.debit.toFixed(2) : '—'}
                                  </td>
                                  <td className="py-2.5 font-extrabold text-emerald-700">
                                    {e.credit > 0 ? e.credit.toFixed(2) : '—'}
                                  </td>
                                  <td className="py-2.5 font-extrabold">{e.balanceAfter.toFixed(2)} {currency}</td>
                                </tr>
                              ))}
                            </tbody>
                          </table>
                        </div>
                      </div>
                    </div>
                  </div>
                )}

                {/* ============================================================== */}
                {/* SCREEN 13: EMPLOYEES & HR — الموظفون والحضور والسلف والرواتب */}
                {/* ============================================================== */}
                {activeScreen === 'employees' && (
                  <div className="space-y-4">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div className="flex items-center gap-2.5">
                        <Briefcase className="w-6 h-6 text-[#0E5CAD]" />
                        <h2 className="text-xl font-extrabold">
                          13. الموظفون والحضور والانصراف والسلفيات وصرف الرواتب ({employees.length} موظف عبر الفروع)
                        </h2>
                      </div>
                    </div>

                    <div className="grid grid-cols-1 md:grid-cols-3 gap-4 max-h-[540px] overflow-y-auto pr-1">
                      {employees.map((emp) => (
                        <div
                          key={emp.id}
                          className="rounded-[24px] p-5 bg-white/75 dark:bg-slate-800/80 border border-white/90 space-y-3 shadow-xs flex flex-col justify-between"
                        >
                          <div className="space-y-1.5">
                            <div className="flex items-center justify-between">
                              <span className="px-2.5 py-0.5 rounded-lg bg-[#0E5CAD]/15 text-xs font-extrabold">{emp.code}</span>
                              <span
                                className={`px-2.5 py-0.5 rounded-lg text-xs font-bold ${
                                  emp.checkedInToday ? 'bg-emerald-500/15 text-emerald-700' : 'bg-amber-500/15 text-amber-700'
                                }`}
                              >
                                {emp.checkedInToday ? 'حاضر اليوم' : 'لم يسجل حضور'}
                              </span>
                            </div>
                            <div className="text-base font-extrabold">{emp.fullName}</div>
                            <div className="text-xs text-slate-500">{emp.jobTitle} • {emp.branchAr}</div>
                            <div className="pt-2 space-y-1 text-xs border-t border-slate-200/70">
                              <div className="flex justify-between">
                                <span>الراتب الأساسي:</span>
                                <span className="font-extrabold">{emp.baseSalary.toFixed(2)} {currency}</span>
                              </div>
                              <div className="flex justify-between">
                                <span>أيام الحضور:</span>
                                <span className="font-extrabold">{emp.presentDays} يوماً</span>
                              </div>
                              <div className="flex justify-between">
                                <span>رصيد السلف القائم:</span>
                                <span className="font-extrabold text-amber-700">{emp.advanceBalance.toFixed(2)} {currency}</span>
                              </div>
                            </div>
                          </div>

                          <div className="grid grid-cols-3 gap-1.5 pt-3 border-t border-slate-200/70 text-[11px] font-extrabold">
                            <button
                              onClick={() => {
                                setEmployees((prev) =>
                                  prev.map((e) =>
                                    e.id === emp.id
                                      ? { ...e, checkedInToday: true, presentDays: e.presentDays + (e.checkedInToday ? 0 : 1) }
                                      : e
                                  )
                                );
                                triggerToast(`تم تسجيل حضور/انصراف الموظف ${emp.fullName}.`);
                              }}
                              className="py-2 px-2 rounded-xl bg-slate-100 dark:bg-slate-700 flex items-center justify-center gap-1 cursor-pointer"
                            >
                              <Clock className="w-3.5 h-3.5" />
                              <span>حضور</span>
                            </button>
                            <button
                              onClick={() => {
                                setEmployees((prev) =>
                                  prev.map((e) => (e.id === emp.id ? { ...e, advanceBalance: e.advanceBalance + 300 } : e))
                                );
                                setCashOutflows((v) => v + 300);
                                triggerToast(`تم صرف سلفة (300 ${currency}) للموظف ${emp.fullName} وخصمها من الخزينة.`);
                              }}
                              className="py-2 px-2 rounded-xl bg-amber-500/20 text-amber-900 dark:text-amber-200 flex items-center justify-center gap-1 cursor-pointer"
                            >
                              <CreditCard className="w-3.5 h-3.5" />
                              <span>سلفة +300</span>
                            </button>
                            <button
                              onClick={() => {
                                const netPaid = Math.max(0, emp.baseSalary - emp.advanceBalance);
                                const deducted = emp.advanceBalance;
                                setEmployees((prev) => prev.map((e) => (e.id === emp.id ? { ...e, advanceBalance: 0 } : e)));
                                setCashOutflows((v) => v + netPaid);
                                triggerToast(
                                  `تم صرف صافي راتب ${emp.fullName}: ${netPaid.toFixed(2)} ${currency} بعد خصم سلف بقيمة ${deducted.toFixed(2)} ${currency}.`
                                );
                              }}
                              className="py-2 px-2 rounded-xl bg-[#0A2547] text-white flex items-center justify-center gap-1 cursor-pointer"
                            >
                              <Wallet className="w-3.5 h-3.5" />
                              <span>صرف راتب</span>
                            </button>
                          </div>
                        </div>
                      ))}
                    </div>
                  </div>
                )}

                {/* ============================================================== */}
                {/* SCREEN 14: REPORTS & ANALYTICS — التقارير (Separated from Home) */}
                {/* ============================================================== */}
                {activeScreen === 'reports' && (
                  <div className="rounded-[24px] p-6 bg-white/75 dark:bg-slate-800/80 border border-white space-y-4">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div>
                        <h2 className="text-xl font-extrabold">
                          14. منظومة التقارير والتحليلات الموحدة والمقارنة بين الفروع (RAWAJ Analytics)
                        </h2>
                        <p className="text-xs text-slate-500">
                          الأرقام محسوبة مباشرة من الفواتير الفعلية ضمن النطاق النشط: {branchScopeMode === 'ALL_BRANCHES' ? 'جميع الفروع الموحدة' : activeBranch.nameAr} ({scopedSalesInvoices.length} فاتورة مبيعات • {scopedPurchaseInvoices.length} فاتورة شراء)
                        </p>
                      </div>
                      <button
                        onClick={() => setShowExportModal(true)}
                        className="px-4 py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold flex items-center gap-1.5 cursor-pointer"
                      >
                        <Download className="w-4 h-4" />
                        <span>تصدير وطباعة باسم RAWAJ (CSV / JSON / PDF)</span>
                      </button>
                    </div>

                    <div className="flex flex-wrap items-center gap-1.5">
                      {[
                        { id: 'sales', label: 'تقرير المبيعات' },
                        { id: 'profit', label: 'تقرير الأرباح (WAC)' },
                        { id: 'inventory', label: 'تقرير المخزون' },
                        { id: 'suppliers', label: 'تقرير الموردين' },
                        { id: 'cash', label: 'الخزينة والورديات' },
                        { id: 'customers', label: 'مديونية العملاء' },
                        { id: 'employees', label: 'الرواتب والسلف' },
                      ].map((t) => (
                        <button
                          key={t.id}
                          onClick={() => setReportTab(t.id as typeof reportTab)}
                          className={`px-3.5 py-2 rounded-xl text-xs font-extrabold cursor-pointer ${
                            reportTab === t.id ? 'bg-[#0A2547] text-white' : 'bg-white dark:bg-slate-700'
                          }`}
                        >
                          {t.label}
                        </button>
                      ))}
                    </div>

                    <div className="p-4 rounded-2xl bg-white/90 dark:bg-slate-900/75 border border-slate-200 text-xs space-y-3">
                      <div className="font-extrabold text-sm text-[#0E5CAD]">
                        معاينة التقرير النشط ({reportTab.toUpperCase()}) — الشركة: {activeCompany.nameAr} • النطاق: {branchScopeMode === 'ALL_BRANCHES' ? 'جميع الفروع الموحدة' : activeBranch.nameAr}
                      </div>
                      <div className="grid grid-cols-1 md:grid-cols-4 gap-3 pt-1">
                        <div className="p-3 rounded-xl bg-slate-50 dark:bg-slate-800">
                          <div className="text-slate-500">صافي المبيعات المعتمدة ({scopedSalesInvoices.length} فاتورة)</div>
                          <div className="text-lg font-black mt-1">
                            {scopedTotalSales.toLocaleString('en-US', { minimumFractionDigits: 2 })} {currency}
                          </div>
                        </div>
                        <div className="p-3 rounded-xl bg-slate-50 dark:bg-slate-800">
                          <div className="text-slate-500">مجمل الربح الفعلي (بعد WAC)</div>
                          <div className="text-lg font-black text-emerald-600 mt-1">
                            {scopedGrossProfit.toLocaleString('en-US', { minimumFractionDigits: 2 })} {currency}
                          </div>
                        </div>
                        <div className="p-3 rounded-xl bg-slate-50 dark:bg-slate-800">
                          <div className="text-slate-500">إجمالي المشتريات ({scopedPurchaseInvoices.length} فاتورة)</div>
                          <div className="text-lg font-black text-[#0E5CAD] mt-1">
                            {scopedTotalPurchases.toLocaleString('en-US', { minimumFractionDigits: 2 })} {currency}
                          </div>
                        </div>
                        <div className="p-3 rounded-xl bg-slate-50 dark:bg-slate-800">
                          <div className="text-slate-500">ذمم العملاء وسلف الموظفين</div>
                          <div className="text-lg font-black text-amber-600 mt-1">
                            {(
                              customers.reduce((s, c) => s + c.currentBalance, 0) +
                              employees.reduce((s, e) => s + e.advanceBalance, 0)
                            ).toLocaleString('en-US', { minimumFractionDigits: 2 })}{' '}
                            {currency}
                          </div>
                        </div>
                      </div>

                      {/* Branch-by-Branch Performance Breakdown */}
                      <div className="pt-2">
                        <div className="font-extrabold text-xs mb-2">مقارنة الأداء المالي عبر الفروع الـ 5 (Consolidated Multi-Branch Comparison):</div>
                        <div className="overflow-x-auto">
                          <table className="w-full text-right text-xs">
                            <thead>
                              <tr className="border-b border-slate-200 text-slate-500">
                                <th className="py-1.5">الكود</th>
                                <th className="py-1.5">الفرع</th>
                                <th className="py-1.5">عدد فواتير المبيعات</th>
                                <th className="py-1.5">إجمالي المبيعات</th>
                                <th className="py-1.5">مجمل الربح</th>
                                <th className="py-1.5">فواتير المشتريات</th>
                                <th className="py-1.5">حالة المزامنة</th>
                              </tr>
                            </thead>
                            <tbody>
                              {companyBranches.map((b) => {
                                const bSales = demoSalesInvoices.filter((inv) => inv.branchId === b.id);
                                const bSalesTotal = bSales.reduce((acc, inv) => acc + inv.totalMinor, 0) / 100;
                                const bProfitTotal = bSales.reduce((acc, inv) => acc + inv.profitMinor, 0) / 100;
                                const bPurchases = demoPurchaseInvoices.filter((p) => p.branchId === b.id);
                                const bPurchasesTotal = bPurchases.reduce((acc, p) => acc + p.totalMinor, 0) / 100;
                                return (
                                  <tr key={b.id} className="border-b border-slate-100 dark:border-slate-800">
                                    <td className="py-2 font-mono font-bold">{b.code}</td>
                                    <td className="py-2 font-extrabold">{b.nameAr}</td>
                                    <td className="py-2 font-bold">{bSales.length} فاتورة</td>
                                    <td className="py-2 font-extrabold text-[#0E5CAD]">
                                      {bSalesTotal.toLocaleString('en-US', { minimumFractionDigits: 2 })} {currency}
                                    </td>
                                    <td className="py-2 font-extrabold text-emerald-700">
                                      {bProfitTotal.toLocaleString('en-US', { minimumFractionDigits: 2 })} {currency}
                                    </td>
                                    <td className="py-2 font-bold">
                                      {bPurchases.length} ({bPurchasesTotal.toLocaleString('en-US', { minimumFractionDigits: 0 })} {currency})
                                    </td>
                                    <td className="py-2 font-mono text-[11px]">{b.syncStatus}</td>
                                  </tr>
                                );
                              })}
                            </tbody>
                          </table>
                        </div>
                      </div>
                    </div>
                  </div>
                )}

                {/* ============================================================== */}
                {/* SCREEN 15: USERS & ROLES — المستخدمون والصلاحيات */}
                {/* ============================================================== */}
                {activeScreen === 'users' && (
                  <div className="space-y-4">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div className="flex items-center gap-2">
                        <ShieldCheck className="w-6 h-6 text-[#0E5CAD]" />
                        <h2 className="text-xl font-extrabold">
                          15. المستخدمون والأدوار وتخصيص الصلاحيات وربط الفروع (RBAC)
                        </h2>
                      </div>
                      <button
                        onClick={() => {
                          const next = systemUsers.length + 1;
                          setSystemUsers((p) => [
                            ...p,
                            {
                              id: `u${next}`,
                              username: `cashier${next}`,
                              fullName: `موظف كاشير جديد #${next}`,
                              role: 'CASHIER',
                              branchAr: activeBranch.nameAr,
                              active: true,
                            },
                          ]);
                          triggerToast('تم إضافة المستخدم الجديد وتخصيص صلاحيات الكاشير وربطه بالفرع.');
                        }}
                        className="px-4 py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold cursor-pointer"
                      >
                        + إضافة مستخدم جديد
                      </button>
                    </div>

                    <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                      {systemUsers.map((u) => (
                        <div key={u.id} className="rounded-2xl p-4 bg-white/80 dark:bg-slate-800 border border-white flex items-center justify-between">
                          <div>
                            <div className="font-extrabold text-sm">{u.fullName} (@{u.username})</div>
                            <div className="text-xs text-slate-500">
                              الدور: {u.role} • النطاق: {u.branchAr}
                            </div>
                          </div>
                          <button
                            onClick={() => {
                              setSystemUsers((prev) =>
                                prev.map((x) => (x.id === u.id ? { ...x, active: !x.active } : x))
                              );
                            }}
                            className={`px-3 py-1 rounded-xl text-xs font-extrabold cursor-pointer ${
                              u.active ? 'bg-emerald-500/20 text-emerald-800' : 'bg-rose-500/20 text-rose-800'
                            }`}
                          >
                            {u.active ? 'حساب نشط ✓' : 'معطل'}
                          </button>
                        </div>
                      ))}
                    </div>
                  </div>
                )}

                {/* ============================================================== */}
                {/* SCREEN 16: BACKUP & SYNC — النسخ الاحتياطي والمزامنة */}
                {/* ============================================================== */}
                {activeScreen === 'backup' && (
                  <div className="space-y-4">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div className="flex items-center gap-2">
                        <CloudUpload className="w-6 h-6 text-[#0E5CAD]" />
                        <h2 className="text-xl font-extrabold">
                          16. النسخ الاحتياطي المشفر (AES-256-GCM) وGoogle Drive والمزامنة متعددة الفروع
                        </h2>
                      </div>
                      <div className="flex gap-2">
                        <button
                          onClick={() => {
                            const newBak = {
                              id: `BAK-00${backupsList.length + 1}`,
                              fileName: `rawaj_v11_${Date.now()}.sqlite${encryptBackup ? '.enc' : ''}`,
                              encrypted: encryptBackup,
                              size: '4.9 MB',
                              date: '2025-11-01 10:30',
                              status: driveConnected ? 'UPLOADED_DRIVE' : 'LOCAL_VERIFIED',
                            };
                            setBackupsList((p) => [newBak, ...p]);
                            triggerToast('تم إنشاء نسخة احتياطية متسقة (VACUUM INTO) وتشفيرها بـ AES-256-GCM بنجاح.');
                          }}
                          className="px-4 py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold cursor-pointer"
                        >
                          + إنشاء نسخة احتياطية الآن
                        </button>
                        <button
                          onClick={() => {
                            setPendingOutbox(0);
                            triggerToast('تمت مزامنة جميع العمليات المعلقة (Push & Pull) بين الفروع بنجاح!');
                          }}
                          className="px-4 py-2 rounded-xl bg-[#0E5CAD] text-white text-xs font-extrabold flex items-center gap-1.5 cursor-pointer"
                        >
                          <RefreshCw className="w-3.5 h-3.5" />
                          <span>مزامنة الفروع الآن (Outbox: {pendingOutbox})</span>
                        </button>
                      </div>
                    </div>

                    <div className="grid grid-cols-1 md:grid-cols-2 gap-4 text-xs">
                      <div className="rounded-2xl p-5 bg-white/80 dark:bg-slate-800 border border-white space-y-3">
                        <div className="font-extrabold text-sm">إعدادات التشفير والرفع السحابي</div>
                        <label className="flex items-center gap-2 cursor-pointer">
                          <input
                            type="checkbox"
                            checked={encryptBackup}
                            onChange={(e) => setEncryptBackup(e.target.checked)}
                          />
                          <span className="font-bold">تشفير النسخة الاحتياطية بخوارزمية AES-256-GCM</span>
                        </label>
                        <label className="flex items-center gap-2 cursor-pointer">
                          <input
                            type="checkbox"
                            checked={driveConnected}
                            onChange={(e) => setDriveConnected(e.target.checked)}
                          />
                          <span className="font-bold">رفع تلقائي إلى Google Drive بعد الحفظ المحلي</span>
                        </label>
                      </div>

                      <div className="rounded-2xl p-5 bg-white/80 dark:bg-slate-800 border border-white space-y-2">
                        <div className="font-extrabold text-sm">سجل النسخ الاحتياطية والاستعادة</div>
                        {backupsList.map((b) => (
                          <div key={b.id} className="flex items-center justify-between py-2 border-b border-slate-200/70">
                            <div>
                              <div className="font-bold font-mono">{b.fileName}</div>
                              <div className="text-slate-500">{b.date} • {b.size} • {b.status}</div>
                            </div>
                            <button
                              onClick={() => triggerToast(`تم التحقق من البصمة الرقمية واستعادة النسخة (${b.id}) بأمان.`)}
                              className="px-3 py-1 rounded-lg bg-rose-600/15 text-rose-700 font-extrabold cursor-pointer"
                            >
                              استعادة
                            </button>
                          </div>
                        ))}
                      </div>
                    </div>
                  </div>
                )}

                {/* ============================================================== */}
                {/* SCREEN 17: SETTINGS — الإعدادات */}
                {/* ============================================================== */}
                {activeScreen === 'settings' && (
                  <div className="space-y-4">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div className="flex items-center gap-2">
                        <Settings className="w-6 h-6 text-[#0E5CAD]" />
                        <h2 className="text-xl font-extrabold">
                          17. الإعدادات العامة، الميزان الإلكتروني، ومدير البيانات التجريبية (RAWAJ)
                        </h2>
                      </div>
                      <div className="flex flex-wrap gap-2">
                        <button
                          onClick={() => setShowScaleSettingsModal(true)}
                          className="px-4 py-2 rounded-xl bg-cyan-700 text-white text-xs font-extrabold flex items-center gap-1.5 cursor-pointer"
                        >
                          <Scale className="w-4 h-4" />
                          <span>إعدادات الميزان الإلكتروني (Electronic Scale)</span>
                        </button>
                        <button
                          onClick={() => setShowDemoManagerModal(true)}
                          className="px-4 py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold flex items-center gap-1.5 cursor-pointer"
                        >
                          <Database className="w-4 h-4" />
                          <span>مدير البيانات التجريبية (Demo Data Manager)</span>
                        </button>
                      </div>
                    </div>

                    <div className="grid grid-cols-1 md:grid-cols-2 gap-4 text-xs">
                      <div className="rounded-2xl p-5 bg-white/80 dark:bg-slate-800 border border-white space-y-3">
                        <div className="font-extrabold text-sm">اللغة والاتجاه (RTL / LTR) والمظهر (ThemeMode)</div>
                        <div className="flex gap-2">
                          <button
                            onClick={() => setLang('ar')}
                            className={`px-4 py-2 rounded-xl font-extrabold cursor-pointer ${
                              lang === 'ar' ? 'bg-[#0A2547] text-white' : 'bg-slate-100 dark:bg-slate-700'
                            }`}
                          >
                            العربية (RTL)
                          </button>
                          <button
                            onClick={() => setLang('en')}
                            className={`px-4 py-2 rounded-xl font-extrabold cursor-pointer ${
                              lang === 'en' ? 'bg-[#0A2547] text-white' : 'bg-slate-100 dark:bg-slate-700'
                            }`}
                          >
                            English (LTR)
                          </button>
                        </div>
                        <div className="flex gap-2 pt-2">
                          {(['light', 'dark', 'system'] as ThemeChoice[]).map((t) => (
                            <button
                              key={t}
                              onClick={() => setThemeMode(t)}
                              className={`px-4 py-2 rounded-xl font-extrabold cursor-pointer ${
                                themeMode === t ? 'bg-[#0E5CAD] text-white' : 'bg-slate-100 dark:bg-slate-700'
                              }`}
                            >
                              {t.toUpperCase()}
                            </button>
                          ))}
                        </div>
                      </div>

                      <div className="rounded-2xl p-5 bg-white/80 dark:bg-slate-800 border border-white space-y-2">
                        <div className="font-extrabold text-sm">إعدادات الفاتورة والطباعة ومعلومات النظام</div>
                        <div>• اسم التطبيق المعتمد: <strong>RAWAJ</strong> (English Branding Only)</div>
                        <div>• الشركة النشطة: {activeCompany.nameAr} ({currency})</div>
                        <div>• الفرع النشط: {activeBranch.nameAr} ({activeBranch.warehouseAr})</div>
                        <div>• الميزان الإلكتروني: {scaleSettings.protocol} على {scaleSettings.serialPortName} ({scaleSettings.baudRate} bps)</div>
                        <div className="pt-2 font-bold text-[#0E5CAD] flex items-center gap-1">
                          <Sparkles className="w-4 h-4" />
                          <span>RAWAJ ERP v2.5 • Drift SQLite Schema v11 • Windows & Android</span>
                        </div>
                      </div>
                    </div>
                  </div>
                )}
              </main>
            </div>

            {/* Mobile 4-Icon Floating Bottom Dock (Shown on Android Phone mode or quick access) */}
            <div className="py-2.5 px-4 flex justify-center border-t border-white/50 dark:border-slate-800">
              <nav className="px-7 py-2 rounded-full bg-white/80 dark:bg-slate-800/90 backdrop-blur-xl border border-white shadow-lg flex items-center gap-6">
                {[
                  { id: 'dashboard' as ScreenId, icon: Home, label: 'الرئيسية' },
                  { id: 'pos' as ScreenId, icon: ShoppingCart, label: 'المبيعات' },
                  { id: 'reports' as ScreenId, icon: FileText, label: 'التقارير' },
                  { id: 'settings' as ScreenId, icon: User, label: 'الإعدادات' },
                ].map((item) => {
                  const IconComp = item.icon;
                  const isSelected = activeScreen === item.id;
                  return (
                    <button
                      key={item.id}
                      onClick={() => navigateTo(item.id)}
                      title={item.label}
                      className={`w-10 h-10 rounded-full flex items-center justify-center transition-all cursor-pointer ${
                        isSelected
                          ? 'bg-[#0A2547] text-white shadow-md scale-110'
                          : 'text-[#0A2547] dark:text-sky-200 hover:bg-white/60'
                      }`}
                    >
                      <IconComp className="w-5 h-5" />
                    </button>
                  );
                })}
              </nav>
            </div>
          </>
        )}
      </div>

      {/* ================================================================== */}
      {/* SUB-DIALOGS / MODALS */}
      {/* ================================================================== */}

      {/* 1. Product Details / Edit Modal */}
      {selectedProductModal && (
        <div className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white dark:bg-slate-900 rounded-3xl max-w-md w-full p-6 space-y-3 border border-white shadow-2xl text-xs">
            <h3 className="text-lg font-extrabold">تفاصيل وتعديل الصنف: {selectedProductModal.nameAr}</h3>
            <div>الكود (SKU): {selectedProductModal.sku} • الباركود: {selectedProductModal.barcode}</div>
            <div>الوحدة الأساسية: {selectedProductModal.unitAr} • التحويل: {selectedProductModal.conversionText}</div>
            <div>يباع بالوزن عبر الميزان الإلكتروني: {selectedProductModal.isSoldByWeight ? 'نعم (KG / GRM)' : 'لا (وحدة عددية)'}</div>
            <div>المتغير / الحجم: {selectedProductModal.variantAr}</div>
            <div>متوسط التكلفة المرجح (WAC): {selectedProductModal.wacCost.toFixed(2)} {currency}</div>
            <div className="flex justify-end gap-2 pt-3">
              <button
                onClick={() => setSelectedProductModal(null)}
                className="px-4 py-2 rounded-xl bg-[#0A2547] text-white font-extrabold cursor-pointer"
              >
                إغلاق
              </button>
            </div>
          </div>
        </div>
      )}

      {/* 2. Add Product Modal with Price (Per KG or Unit) & 30 Initial Stock */}
      {showAddProductModal && (
        <div className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white dark:bg-slate-900 rounded-3xl max-w-md w-full p-6 space-y-3 border border-white shadow-2xl text-xs">
            <h3 className="text-lg font-extrabold">إضافة صنف جديد مع السعر والرصيد الافتتاحي (30)</h3>
            <div>
              <label className="font-bold block mb-1">اسم الصنف بالعربية *</label>
              <input
                type="text"
                placeholder="مثال: بن الزهراني غامق / بن كولومبي / حبشي هرري"
                value={newProdName}
                onChange={(e) => setNewProdName(e.target.value)}
                className="w-full p-2.5 rounded-xl border border-slate-300 font-bold"
              />
            </div>
            <label className="flex items-center gap-2 p-2.5 rounded-xl bg-sky-50 dark:bg-slate-800 border border-sky-200 cursor-pointer">
              <input
                type="checkbox"
                checked={newProdIsWeighed}
                onChange={(e) => setNewProdIsWeighed(e.target.checked)}
              />
              <span className="font-extrabold">
                يباع بالجرام والكيلو (بن / تحميص / عطارة / موزون)
              </span>
            </label>
            <div className="grid grid-cols-2 gap-2">
              <div>
                <label className="font-bold block mb-1">
                  {newProdIsWeighed ? `سعر بيع الكيلو (1000 جم) بـ ${currency} *` : `سعر البيع للوحدة بـ ${currency} *`}
                </label>
                <input
                  type="number"
                  placeholder="سعر البيع"
                  value={newProdPrice}
                  onChange={(e) => {
                    setNewProdPrice(e.target.value);
                    const p = Number(e.target.value) || 0;
                    if (p > 0) setNewProdCost(String(Math.round(p * 0.72)));
                  }}
                  className="w-full p-2.5 rounded-xl border border-slate-300 font-extrabold text-[#0E5CAD]"
                />
              </div>
              <div>
                <label className="font-bold block mb-1">سعر التكلفة ({currency})</label>
                <input
                  type="number"
                  placeholder="سعر التكلفة"
                  value={newProdCost}
                  onChange={(e) => setNewProdCost(e.target.value)}
                  className="w-full p-2.5 rounded-xl border border-slate-300 font-bold"
                />
              </div>
            </div>
            <div className="grid grid-cols-2 gap-2">
              <div>
                <label className="font-bold block mb-1">الرصيد الافتتاحي بالمخزن</label>
                <input
                  type="number"
                  placeholder="30"
                  value={newProdStock}
                  onChange={(e) => setNewProdStock(e.target.value)}
                  className="w-full p-2.5 rounded-xl border border-slate-300 font-bold"
                />
              </div>
              <div>
                <label className="font-bold block mb-1">الباركود</label>
                <input
                  type="text"
                  placeholder="الباركود"
                  value={newProdBarcode}
                  onChange={(e) => setNewProdBarcode(e.target.value)}
                  className="w-full p-2.5 rounded-xl border border-slate-300 font-bold"
                />
              </div>
            </div>
            <div className="flex justify-end gap-2 pt-2">
              <button onClick={() => setShowAddProductModal(false)} className="px-4 py-2 rounded-xl">
                إلغاء
              </button>
              <button
                onClick={() => {
                  if (!newProdName.trim()) return;
                  const salePrice = Number(newProdPrice) || 800;
                  const costPrice = Number(newProdCost) || Math.round(salePrice * 0.72);
                  const initialStock = Number(newProdStock) || 30;
                  const createdProduct: PosProduct = {
                    id: `p-${Date.now()}`,
                    sku: `SKU-${110 + products.length}`,
                    barcode: newProdBarcode || `628100${Date.now().toString().slice(-6)}`,
                    nameAr: newProdName.trim(),
                    nameEn: newProdName.trim(),
                    category: 'drinks',
                    categoryNameAr: newProdIsWeighed
                      ? '4. القهوة العربية والمكسرات والتمور (موزون)'
                      : '10. المشروبات والعصائر والمياه',
                    price: salePrice,
                    wacCost: costPrice,
                    stockQty: initialStock,
                    unitCode: newProdIsWeighed ? 'KG' : 'PCS',
                    unitAr: newProdIsWeighed ? 'كجم / جرام' : 'قطعة',
                    conversionText: newProdIsWeighed
                      ? '1 كجم = 1000 جرام (بيع بالجرام أو الكيلو)'
                      : '1 كرتون = 12 وحدة',
                    variantAr: `رصيد افتتاحي ${initialStock}`,
                    isSoldByWeight: newProdIsWeighed,
                    iconBg: 'from-cyan-600/20 to-emerald-500/20',
                  };
                  setProducts((p) => [createdProduct, ...p]);
                  setNewProdName('');
                  setShowAddProductModal(false);
                  triggerToast(
                    `تم حفظ الصنف "${createdProduct.nameAr}" بسعر ${salePrice.toFixed(2)} ${currency} ورصيد افتتاحي (${initialStock}) بنجاح.`
                  );
                }}
                className="px-5 py-2 rounded-xl bg-[#0A2547] text-white font-extrabold cursor-pointer"
              >
                حفظ الصنف مع السعر
              </button>
            </div>
          </div>
        </div>
      )}

      {/* 3. Inventory Sub-Modals (Stocktake, Transfer, Adjustment) */}
      {inventoryModalType !== 'none' && (
        <div className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white dark:bg-slate-900 rounded-3xl max-w-md w-full p-6 space-y-3 border border-white shadow-2xl text-xs">
            <h3 className="text-lg font-extrabold">
              {inventoryModalType === 'stocktake' && 'جلسة جرد فعلي ومطابقة الأرصدة (Stocktake)'}
              {inventoryModalType === 'transfer' && 'إنشاء طلب تحويل مخزني جديد بين الفروع (DRAFT)'}
              {inventoryModalType === 'adjustment' && 'تسوية مخزنية / رصيد افتتاحي'}
            </h3>
            <p className="text-slate-500">
              يتم توثيق الحركة في دفتر الأستاذ المخزني غير القابل للتعديل (stock_movements) مع حفظ متوسط التكلفة المرجح.
            </p>
            <div className="flex justify-end gap-2 pt-3">
              <button onClick={() => setInventoryModalType('none')} className="px-4 py-2 rounded-xl">
                إلغاء
              </button>
              <button
                onClick={() => {
                  if (inventoryModalType === 'transfer') {
                    const nextNum = interBranchTransfers.length + 1;
                    setInterBranchTransfers((prev) => [
                      {
                        id: `trf-${Date.now()}`,
                        transferNumber: `TRF-2026-000${nextNum}`,
                        companyId: selectedCompanyId,
                        fromBranchId: 'demo-br-hq',
                        fromBranchAr: 'الفرع الرئيسي (Main HQ)',
                        fromWarehouseAr: 'المستودع المركزي الرئيسي',
                        toBranchId: 'demo-br-02',
                        toBranchAr: 'فرع جنوب الرياض (Branch 2)',
                        toWarehouseAr: 'المستودع المركزي الرئيسي (إمداد الجنوب)',
                        productId: 'demo-prd-001',
                        productNameAr: 'أرز بسمتي ملكي هندي فاخر (موزون)',
                        requestedQty: 25,
                        dispatchedQty: 0,
                        receivedQty: 0,
                        discrepancyQty: 0,
                        unitAr: 'كجم (kg)',
                        status: 'DRAFT',
                        createdAt: '2026-11-22 10:15',
                        notesAr: 'طلب تحويل جديد بين الفروع بحالة مسودة (DRAFT).',
                      },
                      ...prev,
                    ]);
                    setInventoryModalType('none');
                    triggerToast('تم إنشاء طلب التحويل المخزني بين الفروع بحالة مسودة (DRAFT) بنجاح.');
                  } else {
                    setInventoryModalType('none');
                    triggerToast('تم اعتماد العملية المخزنية وتحديث أرصدة المستودع بنجاح.');
                  }
                }}
                className="px-5 py-2 rounded-xl bg-[#0A2547] text-white font-extrabold cursor-pointer"
              >
                اعتماد وترحيل الحركة
              </button>
            </div>
          </div>
        </div>
      )}

      {/* 4. POS Return Modal */}
      {showReturnModal && (
        <div className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white dark:bg-slate-900 rounded-3xl max-w-md w-full p-6 space-y-4 border border-white shadow-2xl">
            <h3 className="text-lg font-extrabold">إصدار مرتجع مبيعات كلي أو جزئي</h3>
            <div className="space-y-2.5 text-sm">
              {[
                { id: 'p4', name: 'قهوة مختصة V60 (المتاح: 2)', max: 2 },
                { id: 'p3', name: 'عصير برتقال طبيعي (المتاح: 2)', max: 2 },
              ].map((line) => {
                const qty = returnQuantities[line.id] ?? 0;
                return (
                  <div key={line.id} className="flex items-center justify-between p-3 rounded-xl bg-slate-100 dark:bg-slate-800">
                    <span className="font-bold">{line.name}</span>
                    <div className="flex items-center gap-2">
                      <button
                        onClick={() =>
                          setReturnQuantities((p) => ({ ...p, [line.id]: Math.max(0, (p[line.id] ?? 0) - 1) }))
                        }
                        className="px-2 py-0.5 rounded bg-white dark:bg-slate-700 font-bold cursor-pointer"
                      >
                        -
                      </button>
                      <span className="font-extrabold w-5 text-center">{qty}</span>
                      <button
                        onClick={() =>
                          setReturnQuantities((p) => ({ ...p, [line.id]: Math.min(line.max, (p[line.id] ?? 0) + 1) }))
                        }
                        className="px-2 py-0.5 rounded bg-white dark:bg-slate-700 font-bold cursor-pointer"
                      >
                        +
                      </button>
                    </div>
                  </div>
                );
              })}
            </div>
            <div className="flex justify-end gap-2">
              <button onClick={() => setShowReturnModal(false)} className="px-4 py-2 rounded-xl text-xs font-bold">
                إلغاء
              </button>
              <button
                onClick={() => {
                  setShowReturnModal(false);
                  triggerToast('تم اعتماد المرتجع وإعادة الكميات للمخزن وتحديث ذمة العميل والوردية.');
                }}
                className="px-5 py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold cursor-pointer"
              >
                تأكيد المرتجع
              </button>
            </div>
          </div>
        </div>
      )}

      {/* 5. POS Thermal Receipt Print Modal */}
      {showReceiptModal && (
        <div className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white text-slate-900 rounded-3xl max-w-sm w-full p-6 space-y-3 shadow-2xl text-xs font-mono">
            <div className="text-center border-b border-dashed border-slate-400 pb-3">
              <div className="text-base font-black tracking-widest">RAWAJ</div>
              <div>{activeCompany.nameAr}</div>
              <div>{activeBranch.nameAr}</div>
              <div>فاتورة ضريبية مبسطة #INV-1111</div>
            </div>
            <div className="space-y-1 border-b border-dashed border-slate-400 pb-3">
              {cart.map((l) => (
                <div key={`${l.product.id}-${l.weightSource}`} className="flex justify-between">
                  <span>
                    {l.product.isSoldByWeight ? `${l.qty.toFixed(3)}kg` : `${l.qty}×`} {l.product.nameAr}
                  </span>
                  <span>{(l.lineTotalMinor / 100).toFixed(2)}</span>
                </div>
              ))}
            </div>
            <div className="flex justify-between font-extrabold text-sm">
              <span>الإجمالي:</span>
              <span>
                {cartTotal.toFixed(2)} {currency}
              </span>
            </div>
            <div className="text-center text-[11px] text-slate-500 pt-1">
              طريقة الدفع: {posPaymentMode} • شكراً لتعاملكم مع RAWAJ
            </div>
            <div className="flex justify-end gap-2 pt-3 font-sans">
              <button
                onClick={() => {
                  setShowReceiptModal(false);
                  setCart([]);
                }}
                className="px-5 py-2 rounded-xl bg-[#0A2547] text-white font-extrabold cursor-pointer"
              >
                طباعة وإغلاق
              </button>
            </div>
          </div>
        </div>
      )}

      {/* 6. Supplier Statement Modal */}
      {selectedSupplierStatement && (
        <div className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white dark:bg-slate-900 rounded-3xl max-w-md w-full p-6 space-y-3 border border-white shadow-2xl text-xs">
            <h3 className="text-lg font-extrabold">كشف حساب المورد: {selectedSupplierStatement.nameAr}</h3>
            <div>الكود: {selectedSupplierStatement.code} • الرصيد الحالي: {selectedSupplierStatement.balance.toFixed(2)} {currency}</div>
            <div className="p-3 rounded-xl bg-slate-100 dark:bg-slate-800 space-y-1">
              <div>• فاتورة توريد {selectedSupplierStatement.lastInvoiceNo}: +18,500.00 {currency}</div>
              <div>• سند صرف نقدي للمورد: -4,300.00 {currency}</div>
            </div>
            <div className="flex justify-end">
              <button
                onClick={() => setSelectedSupplierStatement(null)}
                className="px-5 py-2 rounded-xl bg-[#0A2547] text-white font-extrabold cursor-pointer"
              >
                إغلاق
              </button>
            </div>
          </div>
        </div>
      )}

      {/* 7. Report Export Modal */}
      {showExportModal && (
        <div className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white dark:bg-slate-900 rounded-3xl max-w-md w-full p-6 space-y-4 border border-white shadow-2xl text-xs">
            <h3 className="text-lg font-extrabold">تصدير وطباعة التقارير المالية باسم RAWAJ</h3>
            <div className="grid grid-cols-3 gap-2">
              {['CSV (Excel)', 'JSON (API)', 'PDF / طباعة'].map((fmt) => (
                <button
                  key={fmt}
                  onClick={() => {
                    setShowExportModal(false);
                    triggerToast(`تم تصدير التقرير الرسمي باسم RAWAJ بصيغة ${fmt} بنجاح.`);
                  }}
                  className="py-3 rounded-xl bg-[#0A2547] text-white font-extrabold cursor-pointer"
                >
                  {fmt}
                </button>
              ))}
            </div>
            <div className="flex justify-end">
              <button onClick={() => setShowExportModal(false)} className="px-4 py-1.5 rounded-xl">
                إلغاء
              </button>
            </div>
          </div>
        </div>
      )}

      {/* 8. Electronic Weighing Scale Settings & Diagnostics Modal */}
      {showScaleSettingsModal && (
        <div className="fixed inset-0 z-50 bg-black/50 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white dark:bg-slate-900 rounded-3xl max-w-2xl w-full p-6 space-y-4 border border-white shadow-2xl text-xs max-h-[90vh] overflow-y-auto">
            <div className="flex items-center justify-between border-b border-slate-200 dark:border-slate-800 pb-3">
              <div className="flex items-center gap-2">
                <Scale className="w-6 h-6 text-cyan-600" />
                <div>
                  <h3 className="text-base font-extrabold">
                    إعدادات الميزان الإلكتروني المباشر (RAWAJ Electronic Scale Integration)
                  </h3>
                  <p className="text-[11px] text-slate-500">
                    متوافق مع USB Serial / COM Port، RS232، TCP/IP، Bluetooth، وباركود الأوزان EAN-13
                  </p>
                </div>
              </div>
              <button
                onClick={() => setShowScaleSettingsModal(false)}
                className="px-3 py-1.5 rounded-xl bg-slate-100 dark:bg-slate-800 font-extrabold cursor-pointer"
              >
                ✕
              </button>
            </div>

            {/* Live Digital LCD Preview */}
            <div className="p-4 rounded-2xl bg-[#081523] text-white border border-cyan-500/40 flex flex-wrap items-center justify-between gap-3">
              <div>
                <div className="font-extrabold flex items-center gap-2">
                  <span>قراءة الميزان الحية (Live Scale Weight Preview)</span>
                  <span className="px-2 py-0.5 rounded-full text-[10px] bg-emerald-500/20 text-emerald-300 font-bold">
                    {scaleConnected ? scaleReading.statusLabelAr : 'غير متصل'}
                  </span>
                </div>
                <div className="text-[11px] text-slate-300 font-mono mt-1">
                  Raw ASCII Frame: "{scaleReading.rawFrame}" • Valid for POS: {scaleReading.status === 'STABLE' && scaleReading.weightKgScaled > 0 ? 'YES' : 'NO'}
                </div>
              </div>
              <div className="px-5 py-2 rounded-xl bg-black border border-cyan-400/50 text-cyan-300 font-mono text-2xl font-black">
                {scaleConnected ? `${scaleReading.weightKg.toFixed(3)} kg` : '--- kg'}
              </div>
            </div>

            {/* Connection & Protocol Controls */}
            <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
              <div>
                <label className="font-bold block mb-1">نوع الاتصال (Connection Type)</label>
                <select
                  value={scaleSettings.connectionType}
                  onChange={(e) =>
                    setScaleSettings((prev) => ({
                      ...prev,
                      connectionType: e.target.value as ScaleConnectionType,
                    }))
                  }
                  className="w-full p-2.5 rounded-xl bg-slate-50 dark:bg-slate-800 border border-slate-300 font-bold"
                >
                  <option value="MOCK_SIMULATOR">محاكي الميزان المدمج (Mock Hardware Simulator)</option>
                  <option value="USB_SERIAL_COM">USB Serial / COM Port (Windows COM1..COM12)</option>
                  <option value="RS232_SERIAL">منفذ تسلسلي RS232 عبر محول USB</option>
                  <option value="TCP_IP_NETWORK">ميزان شبكي TCP/IP Socket</option>
                  <option value="BLUETOOTH_SERIAL">بلوتوث تسلسلي (Android SPP)</option>
                  <option value="EAN13_WEIGHT_BARCODE">باركود الأوزان المدمج (EAN-13 Prefix 20-29)</option>
                </select>
              </div>

              <div>
                <label className="font-bold block mb-1">بروتوكول الميزان (Scale Protocol)</label>
                <select
                  value={scaleSettings.protocol}
                  onChange={(e) =>
                    setScaleSettings((prev) => ({
                      ...prev,
                      protocol: e.target.value as ScaleProtocolType,
                    }))
                  }
                  className="w-full p-2.5 rounded-xl bg-slate-50 dark:bg-slate-800 border border-slate-300 font-bold"
                >
                  <option value="CAS_AD_PD2">CAS Standard (AD / PD-II / PR-II / ER-Plus)</option>
                  <option value="MT_SICS">Mettler Toledo (MT-SICS / Toledo 8217)</option>
                  <option value="DIBAL_GENERIC_ASCII">Dibal / Avery Berkel / Generic ASCII</option>
                  <option value="EAN13_BARCODE">EAN-13 Weight Barcode</option>
                </select>
              </div>

              <div>
                <label className="font-bold block mb-1">منفذ COM / عنوان الشبكة</label>
                <input
                  type="text"
                  value={scaleSettings.serialPortName}
                  onChange={(e) =>
                    setScaleSettings((prev) => ({ ...prev, serialPortName: e.target.value }))
                  }
                  className="w-full p-2.5 rounded-xl bg-slate-50 dark:bg-slate-800 border border-slate-300 font-mono font-bold"
                />
              </div>

              <div>
                <label className="font-bold block mb-1">سرعة النقل (Baud Rate)</label>
                <select
                  value={scaleSettings.baudRate}
                  onChange={(e) =>
                    setScaleSettings((prev) => ({ ...prev, baudRate: Number(e.target.value) }))
                  }
                  className="w-full p-2.5 rounded-xl bg-slate-50 dark:bg-slate-800 border border-slate-300 font-mono font-bold"
                >
                  <option value={9600}>9600 bps (8N1 Standard)</option>
                  <option value={19200}>19200 bps</option>
                  <option value={4800}>4800 bps</option>
                </select>
              </div>
            </div>

            <div className="flex flex-wrap items-center gap-2 pt-1">
              <button
                onClick={() => {
                  setScaleConnected(true);
                  handleSimulateScaleFrame('ST,GS,+  2.450kg');
                  triggerToast('تم اختبار الاتصال بالميزان الإلكتروني بنجاح واستلام قراءة مستقرة (2.450 كجم).');
                }}
                className="px-4 py-2 rounded-xl bg-emerald-700 text-white font-extrabold cursor-pointer"
              >
                اختبار الاتصال (Test Connection)
              </button>
              <button
                onClick={() => {
                  setScaleConnected((v) => !v);
                  triggerToast(scaleConnected ? 'تم فصل الاتصال بالميزان.' : 'تمت إعادة الاتصال بالميزان بنجاح.');
                }}
                className="px-4 py-2 rounded-xl bg-slate-200 dark:bg-slate-800 font-extrabold cursor-pointer"
              >
                {scaleConnected ? 'محاكاة انقطاع الاتصال (Disconnect)' : 'إعادة الاتصال (Reconnect)'}
              </button>
              <button
                onClick={handleZeroScale}
                className="px-3.5 py-2 rounded-xl bg-cyan-600/15 text-cyan-800 dark:text-cyan-300 font-extrabold cursor-pointer"
              >
                تصفير (Zero)
              </button>
              <button
                onClick={handleTareScale}
                className="px-3.5 py-2 rounded-xl bg-cyan-600/15 text-cyan-800 dark:text-cyan-300 font-extrabold cursor-pointer"
              >
                طرح الفارغ (Tare)
              </button>
            </div>

            <div className="p-3.5 rounded-2xl bg-slate-100 dark:bg-slate-800/80 space-y-1 text-[11px]">
              <div className="font-extrabold">دليل استكشاف أخطاء الميزان الإلكتروني (Troubleshooting):</div>
              <div>1. تأكد من تطابق سرعة المنفذ (Baud Rate = 9600, 8N1) مع إعدادات الميزان الفعلي.</div>
              <div>2. يرفض نظام RAWAJ تلقائياً أي قراءة غير مستقرة (US) أو سالبة أو متجاوزة للحمولة (OL) لحماية دقة الفاتورة.</div>
              <div>3. في حال تعطل الميزان، يمكن للمدير/المالك استخدام «الإدخال اليدوي للوزن بصلاحية خاصة» مع تسجيل المصدر في الفاتورة.</div>
            </div>

            <div className="flex justify-end gap-2 pt-2">
              <button
                onClick={() => {
                  setShowScaleSettingsModal(false);
                  triggerToast('تم حفظ إعدادات الميزان الإلكتروني وتفعيلها في نقطة البيع.');
                }}
                className="px-5 py-2 rounded-xl bg-[#0A2547] text-white font-extrabold cursor-pointer"
              >
                حفظ الإعدادات وإعادة الاتصال
              </button>
            </div>
          </div>
        </div>
      )}

      {/* 9. Demo Data Manager Modal */}
      {showDemoManagerModal && (
        <div className="fixed inset-0 z-50 bg-black/50 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white dark:bg-slate-900 rounded-3xl max-w-2xl w-full p-6 space-y-4 border border-white shadow-2xl text-xs max-h-[90vh] overflow-y-auto">
            <div className="flex items-center justify-between border-b border-slate-200 dark:border-slate-800 pb-3">
              <div className="flex items-center gap-2">
                <Database className="w-6 h-6 text-[#0E5CAD]" />
                <div>
                  <h3 className="text-base font-extrabold">
                    مدير البيانات التجريبية الشاملة (RAWAJ Demo Data Manager)
                  </h3>
                  <p className="text-[11px] text-slate-500">
                    معرف الشركة التجريبية المعزولة: <code className="font-mono">demo-comp-rawaj-01</code> (لا يمس بيانات الشركات الحقيقية أبداً)
                  </p>
                </div>
              </div>
              <button
                onClick={() => setShowDemoManagerModal(false)}
                className="px-3 py-1.5 rounded-xl bg-slate-100 dark:bg-slate-800 font-extrabold cursor-pointer"
              >
                ✕
              </button>
            </div>

            <div className="grid grid-cols-2 sm:grid-cols-4 gap-2.5">
              {[
                { label: 'الفروع والمستودعات', val: `${companyBranches.length} فروع / 4 مخازن` },
                { label: 'الأصناف والوحدات', val: `${products.length} صنف / 16 تصنيف` },
                { label: 'الأصناف الموزونة', val: `${products.filter((p) => p.isSoldByWeight).length} صنف موزون` },
                { label: 'فواتير المبيعات', val: `${demoSalesInvoices.length} فاتورة` },
                { label: 'فواتير المشتريات', val: `${demoPurchaseInvoices.length} فاتورة` },
                { label: 'العملاء', val: `${customers.length} عميل` },
                { label: 'الموردون', val: `${suppliers.length} مورد` },
                { label: 'الموظفون والطاولات', val: `${employees.length} موظف / ${tables.length} طاولة` },
              ].map((stat, idx) => (
                <div key={idx} className="p-3 rounded-2xl bg-slate-50 dark:bg-slate-800 border border-slate-200/70">
                  <div className="text-[11px] text-slate-500">{stat.label}</div>
                  <div className="font-black text-sm text-[#0A2547] dark:text-sky-300 mt-0.5">{stat.val}</div>
                </div>
              ))}
            </div>

            <div className="grid grid-cols-1 md:grid-cols-3 gap-3 pt-2">
              <button
                onClick={handleSeedDemoData}
                className="p-3.5 rounded-2xl bg-[#0A2547] hover:bg-[#0E5CAD] text-white font-extrabold flex flex-col items-center gap-1 cursor-pointer transition"
              >
                <Plus className="w-5 h-5 text-sky-300" />
                <span>1. إضافة البيانات التجريبية</span>
                <span className="text-[10px] text-sky-200 font-normal">Add Demo Data (Idempotent)</span>
              </button>

              <button
                onClick={handleResetDemoDataOnly}
                className="p-3.5 rounded-2xl bg-rose-700 hover:bg-rose-600 text-white font-extrabold flex flex-col items-center gap-1 cursor-pointer transition"
              >
                <Trash2 className="w-5 h-5 text-rose-200" />
                <span>2. مسح البيانات التجريبية فقط</span>
                <span className="text-[10px] text-rose-200 font-normal">Reset Demo Data (Preserves Real Data)</span>
              </button>

              <button
                onClick={handleRegenerateDemoData}
                className="p-3.5 rounded-2xl bg-emerald-700 hover:bg-emerald-600 text-white font-extrabold flex flex-col items-center gap-1 cursor-pointer transition"
              >
                <RefreshCw className="w-5 h-5 text-emerald-200" />
                <span>3. إعادة توليد البيانات التجريبية</span>
                <span className="text-[10px] text-emerald-200 font-normal">Regenerate Clean Demo Dataset</span>
              </button>
            </div>
          </div>
        </div>
      )}

      {/* 10. Authorized Manual Weight Entry Fallback Modal */}
      {manualWeightModalProduct && (
        <div className="fixed inset-0 z-50 bg-black/50 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white dark:bg-slate-900 rounded-3xl max-w-md w-full p-6 space-y-4 border border-white shadow-2xl text-xs">
            <div className="flex items-center gap-2 text-amber-700 dark:text-amber-300">
              <Scale className="w-5 h-5" />
              <h3 className="text-base font-extrabold">
                إدخال الوزن يدوياً بصلاحية خاصة (Manual Weight Fallback)
              </h3>
            </div>
            <div className="p-3 rounded-xl bg-amber-50 dark:bg-slate-800 border border-amber-300/60 space-y-1">
              <div className="font-extrabold text-sm">{manualWeightModalProduct.nameAr}</div>
              <div>سعر الكيلوجرام: {manualWeightModalProduct.price.toFixed(2)} {currency} / كجم</div>
              <div className="text-[11px] text-slate-500">
                يتطلب صلاحية <code className="font-mono">pos.manual_scale_weight</code> (المالك أو المدير). سيتم تسجيل مصدر الوزن <code className="font-mono">MANUAL_AUTHORIZED</code> في سطر الفاتورة.
              </div>
            </div>
            <div>
              <label className="font-bold block mb-1">الوزن الصافي بالكيلوجرام (مثال: 2.450):</label>
              <input
                type="number"
                step="0.001"
                value={manualWeightKgInput}
                onChange={(e) => setManualWeightKgInput(e.target.value)}
                className="w-full p-2.5 rounded-xl border border-slate-300 font-mono font-extrabold text-base text-center"
              />
              <div className="text-center font-extrabold text-[#0E5CAD] mt-2">
                الإجمالي المحسوب: {(
                  calculateFixedPointWeightTotalMinor(
                    Math.round((Number(manualWeightKgInput) || 0) * 10000),
                    Math.round(manualWeightModalProduct.price * 100)
                  ) / 100
                ).toFixed(2)}{' '}
                {currency}
              </div>
            </div>
            <div className="flex justify-end gap-2">
              <button
                onClick={() => setManualWeightModalProduct(null)}
                className="px-4 py-2 rounded-xl font-bold"
              >
                إلغاء
              </button>
              <button
                onClick={handleConfirmAuthorizedManualWeight}
                className="px-5 py-2 rounded-xl bg-[#0A2547] text-white font-extrabold cursor-pointer"
              >
                تأكيد وإضافة للسلة
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
    </FirestoreErrorBoundary>
  );
}

