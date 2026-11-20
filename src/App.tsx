import React, { useState } from 'react';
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
} from 'lucide-react';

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

interface PosProduct {
  id: string;
  sku: string;
  barcode: string;
  nameAr: string;
  nameEn: string;
  category: 'drinks' | 'food' | 'sweets' | 'meals';
  price: number;
  wacCost: number;
  unitAr: string;
  conversionText: string;
  variantAr: string;
  iconBg: string;
}

interface CartLine {
  product: PosProduct;
  qty: number;
  discount: number;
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
  baseSalary: number;
  advanceBalance: number;
  presentDays: number;
  checkedInToday: boolean;
}

interface SupplierItem {
  id: string;
  code: string;
  nameAr: string;
  phone: string;
  balance: number;
  lastInvoiceNo: string;
}

const INITIAL_PRODUCTS: PosProduct[] = [
  {
    id: 'p1',
    sku: 'SKU-101',
    barcode: '6281000101',
    nameAr: 'شاي كرك فاخر',
    nameEn: 'Premium Karak Tea',
    category: 'drinks',
    price: 15.0,
    wacCost: 4.5,
    unitAr: 'كوب',
    conversionText: '1 كرتون = 24 كوب',
    variantAr: 'حجم وسط',
    iconBg: 'from-amber-700/20 to-orange-500/20',
  },
  {
    id: 'p2',
    sku: 'SKU-102',
    barcode: '6281000102',
    nameAr: 'مياه معدنية',
    nameEn: 'Mineral Water',
    category: 'drinks',
    price: 10.0,
    wacCost: 3.0,
    unitAr: 'زجاجة',
    conversionText: '1 شرنك = 20 زجاجة',
    variantAr: '500 مل',
    iconBg: 'from-sky-500/20 to-cyan-400/20',
  },
  {
    id: 'p3',
    sku: 'SKU-103',
    barcode: '6281000103',
    nameAr: 'عصير برتقال طبيعي',
    nameEn: 'Fresh Orange Juice',
    category: 'drinks',
    price: 20.0,
    wacCost: 7.2,
    unitAr: 'كوب',
    conversionText: '1 جالون = 12 كوب',
    variantAr: 'طازج بدون سكر',
    iconBg: 'from-orange-500/25 to-yellow-400/25',
  },
  {
    id: 'p4',
    sku: 'SKU-104',
    barcode: '6281000104',
    nameAr: 'قهوة مختصة V60',
    nameEn: 'Specialty Coffee V60',
    category: 'drinks',
    price: 25.0,
    wacCost: 8.4,
    unitAr: 'كوب',
    conversionText: '1 كيس بن = 45 كوب',
    variantAr: 'بن كولومبي',
    iconBg: 'from-stone-700/25 to-amber-900/25',
  },
  {
    id: 'p5',
    sku: 'SKU-105',
    barcode: '6281000105',
    nameAr: 'كرواسون زبدة فرنسي',
    nameEn: 'Butter Croissant',
    category: 'food',
    price: 22.0,
    wacCost: 8.0,
    unitAr: 'قطعة',
    conversionText: '1 صينية = 12 قطعة',
    variantAr: 'مخبوز طازج',
    iconBg: 'from-amber-500/20 to-yellow-500/20',
  },
  {
    id: 'p6',
    sku: 'SKU-106',
    barcode: '6281000106',
    nameAr: 'ساندوتش دجاج مشوي',
    nameEn: 'Grilled Chicken Sandwich',
    category: 'meals',
    price: 35.0,
    wacCost: 14.5,
    unitAr: 'وجبة',
    conversionText: 'وحدة قياسية',
    variantAr: 'خبز بريوش',
    iconBg: 'from-emerald-600/20 to-teal-500/20',
  },
  {
    id: 'p7',
    sku: 'SKU-107',
    barcode: '6281000107',
    nameAr: 'تشيز كيك التوت',
    nameEn: 'Berry Cheesecake',
    category: 'sweets',
    price: 30.0,
    wacCost: 11.0,
    unitAr: 'قطعة',
    conversionText: '1 قالب = 10 قطع',
    variantAr: 'توت أزرق',
    iconBg: 'from-rose-500/20 to-pink-400/20',
  },
  {
    id: 'p8',
    sku: 'SKU-108',
    barcode: '6281000108',
    nameAr: 'وجبة إفطار رواج الملكية',
    nameEn: 'Rawaj Royal Breakfast',
    category: 'meals',
    price: 55.0,
    wacCost: 21.0,
    unitAr: 'وجبة',
    conversionText: 'شامل مشروب ساخن',
    variantAr: 'لشخصين',
    iconBg: 'from-blue-600/20 to-indigo-500/20',
  },
];

const INITIAL_STOCK = [
  { id: 's1', nameAr: 'أرز مصري فاخر', category: 'food', qty: 120, minQty: 30, unitAr: 'كجم', warehouseAr: 'المستودع الرئيسي', wac: 28.5 },
  { id: 's2', nameAr: 'سكر أبيض نقي', category: 'food', qty: 85, minQty: 25, unitAr: 'كجم', warehouseAr: 'المستودع الرئيسي', wac: 24.0 },
  { id: 's3', nameAr: 'زيت طعام نباتي', category: 'food', qty: 60, minQty: 20, unitAr: 'لتر', warehouseAr: 'مستودع الفرع الأول', wac: 52.0 },
  { id: 's4', nameAr: 'دقيق فاخر متعدد الاستخدام', category: 'food', qty: 90, minQty: 35, unitAr: 'كجم', warehouseAr: 'المستودع الرئيسي', wac: 21.0 },
  { id: 's5', nameAr: 'بن كولومبي محمص', category: 'drinks', qty: 14, minQty: 20, unitAr: 'كجم', warehouseAr: 'مستودع الكافيه', wac: 310.0 },
  { id: 's6', nameAr: 'أكواب ورقية مزدوجة', category: 'supplies', qty: 500, minQty: 150, unitAr: 'عبوة', warehouseAr: 'مستودع الكافيه', wac: 1.85 },
];

const INITIAL_TABLES: DiningTableItem[] = [
  { id: 't1', number: 1, nameAr: 'طاولة 1', status: 'OCCUPIED', orderTotal: 145.0, sectionAr: 'الصالة الرئيسية', guests: 4 },
  { id: 't2', number: 2, nameAr: 'طاولة 2', status: 'AVAILABLE', sectionAr: 'الصالة الرئيسية', guests: 2 },
  { id: 't3', number: 3, nameAr: 'طاولة 3', status: 'OCCUPIED', orderTotal: 90.0, sectionAr: 'الصالة الرئيسية', guests: 3 },
  { id: 't4', number: 4, nameAr: 'طاولة 4', status: 'AVAILABLE', sectionAr: 'الشرفة الخارجية', guests: 4 },
  { id: 't5', number: 5, nameAr: 'طاولة 5', status: 'RESERVED', sectionAr: 'الشرفة الخارجية', guests: 6 },
  { id: 't6', number: 6, nameAr: 'طاولة 6', status: 'AVAILABLE', sectionAr: 'ركن العائلات', guests: 6 },
];

const INITIAL_CUSTOMERS: CustomerItem[] = [
  { id: 'c1', code: 'CUST-001', nameAr: 'شركة الأفق للتجارة والتوريدات', phone: '0501234567', creditLimit: 5000, currentBalance: 1450 },
  { id: 'c2', code: 'CUST-002', nameAr: 'مؤسسة النور للضيافة', phone: '0559876543', creditLimit: 3000, currentBalance: 620 },
  { id: 'c3', code: 'CUST-003', nameAr: 'أحمد محمود (عميل آجل)', phone: '0541112233', creditLimit: 1500, currentBalance: 0 },
];

const INITIAL_LEDGER: CustomerLedgerItem[] = [
  { id: 'l1', customerId: 'c1', dateStr: '2025-11-01 09:15', typeAr: 'فاتورة بيع آجل', refNo: 'INV-1041', debit: 2000, credit: 0, balanceAfter: 2000 },
  { id: 'l2', customerId: 'c1', dateStr: '2025-11-01 10:05', typeAr: 'سند قبض نقدي', refNo: 'RCV-3012', debit: 0, credit: 550, balanceAfter: 1450 },
  { id: 'l3', customerId: 'c2', dateStr: '2025-11-01 09:40', typeAr: 'فاتورة دفع جزئي', refNo: 'INV-1042', debit: 620, credit: 0, balanceAfter: 620 },
];

const INITIAL_EMPLOYEES: EmployeeItem[] = [
  { id: 'e1', code: 'EMP-101', fullName: 'خالد عبد الرحمن', jobTitle: 'كاشير أول', branchAr: 'الفرع الرئيسي', baseSalary: 6500, advanceBalance: 800, presentDays: 24, checkedInToday: true },
  { id: 'e2', code: 'EMP-102', fullName: 'سارة المنصور', jobTitle: 'محاسب فرع', branchAr: 'الفرع الرئيسي', baseSalary: 8200, advanceBalance: 0, presentDays: 25, checkedInToday: true },
  { id: 'e3', code: 'EMP-103', fullName: 'عمر الدوسري', jobTitle: 'مشرف مستودع ومشتريات', branchAr: 'فرع المعادي', baseSalary: 7400, advanceBalance: 500, presentDays: 23, checkedInToday: false },
];

const INITIAL_SUPPLIERS: SupplierItem[] = [
  { id: 'sup1', code: 'SUP-01', nameAr: 'شركة النيل للمواد الغذائية', phone: '01099887766', balance: 14200, lastInvoiceNo: 'PUR-881' },
  { id: 'sup2', code: 'SUP-02', nameAr: 'محامص البن العربي الدولية', phone: '01122334455', balance: 6850, lastInvoiceNo: 'PUR-884' },
  { id: 'sup3', code: 'SUP-03', nameAr: 'مصنع الشرق للتغليف والأكواب', phone: '01233445566', balance: 0, lastInvoiceNo: 'PUR-879' },
];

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

  // Active Company & Branch selector in Top Bar
  const [companies, setCompanies] = useState([
    { id: 'comp-1', nameAr: 'مجموعة رَواج للتجارة والضيافة', currency: 'ج.م', taxNo: '310445566700003' },
    { id: 'comp-2', nameAr: 'شركة رَواج للأغذية والمطاعم', currency: 'ر.س', taxNo: '310998877600003' },
  ]);
  const [selectedCompanyId, setSelectedCompanyId] = useState('comp-1');
  const [branches, setBranches] = useState([
    { id: 'br-1', companyId: 'comp-1', nameAr: 'الفرع الرئيسي - مدينة نصر', warehouseAr: 'المستودع الرئيسي' },
    { id: 'br-2', companyId: 'comp-1', nameAr: 'فرع المعادي والكافيه', warehouseAr: 'مستودع الكافيه' },
    { id: 'br-3', companyId: 'comp-2', nameAr: 'فرع الرياض - العليا', warehouseAr: 'مستودع العليا المركزي' },
  ]);
  const [selectedBranchId, setSelectedBranchId] = useState('br-1');

  // Login & Setup states
  const [loginUsername, setLoginUsername] = useState('admin');
  const [loginPassword, setLoginPassword] = useState('123456');
  const [showPassword, setShowPassword] = useState(false);
  const [setupCompanyName, setSetupCompanyName] = useState('شركة رَواج الذكية الجديدة');
  const [setupBranchName, setSetupBranchName] = useState('الفرع الرئيسي');
  const [setupWarehouseName, setSetupWarehouseName] = useState('المخزن المركزي');
  const [setupCurrency, setSetupCurrency] = useState('ج.م');
  const [setupOwnerName, setSetupOwnerName] = useState('د. أحمد محمد');

  // Catalog & Products states
  const [products, setProducts] = useState<PosProduct[]>(INITIAL_PRODUCTS);
  const [selectedProductModal, setSelectedProductModal] = useState<PosProduct | null>(null);
  const [showAddProductModal, setShowAddProductModal] = useState(false);
  const [newProdName, setNewProdName] = useState('');
  const [newProdPrice, setNewProdPrice] = useState('30');
  const [newProdBarcode, setNewProdBarcode] = useState('6281000999');

  // POS states
  const [posCategory, setPosCategory] = useState<'all' | 'drinks' | 'food' | 'sweets' | 'meals'>('drinks');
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
    { product: INITIAL_PRODUCTS[3], qty: 1, discount: 0 },
    { product: INITIAL_PRODUCTS[2], qty: 1, discount: 0 },
  ]);
  const [posPaymentMode, setPosPaymentMode] = useState<PosPaymentMode>('CASH');
  const [posCustomerId, setPosCustomerId] = useState<string>('c1');
  const [posInitialPaid, setPosInitialPaid] = useState<string>('20');
  const [showReturnModal, setShowReturnModal] = useState(false);
  const [showReceiptModal, setShowReceiptModal] = useState(false);
  const [returnQuantities, setReturnQuantities] = useState<Record<string, number>>({ p4: 1, p3: 1 });

  // Inventory states
  const [invCategory, setInvCategory] = useState<'all' | 'food' | 'drinks' | 'supplies'>('all');
  const [invSearch, setInvSearch] = useState('');
  const [stockItems, setStockItems] = useState(INITIAL_STOCK);
  const [inventoryModalType, setInventoryModalType] = useState<'none' | 'stocktake' | 'transfer' | 'adjustment'>('none');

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
    { id: 'KDS-102', tableAr: 'طاولة 3', itemsAr: '1× وجبة إفطار رواج الملكية، 2× عصير برتقال', status: 'NEW', elapsed: '01:25' },
  ]);

  // Customers & Employees states
  const [customers, setCustomers] = useState<CustomerItem[]>(INITIAL_CUSTOMERS);
  const [customerLedger, setCustomerLedger] = useState<CustomerLedgerItem[]>(INITIAL_LEDGER);
  const [selectedCustomerId, setSelectedCustomerId] = useState<string>('c1');
  const [receiptAmountInput, setReceiptAmountInput] = useState<string>('250');
  const [employees, setEmployees] = useState<EmployeeItem[]>(INITIAL_EMPLOYEES);

  // Reports states
  const [reportTab, setReportTab] = useState<'sales' | 'profit' | 'inventory' | 'suppliers' | 'cash' | 'customers' | 'employees'>('sales');
  const [showExportModal, setShowExportModal] = useState(false);

  // Users & Roles states
  const [systemUsers, setSystemUsers] = useState([
    { id: 'u1', username: 'admin', fullName: 'د. أحمد محمد', role: 'OWNER' as RoleCode, branchAr: 'كل الفروع', active: true },
    { id: 'u2', username: 'manager1', fullName: 'م. طارق الشناوي', role: 'MANAGER' as RoleCode, branchAr: 'الفرع الرئيسي', active: true },
    { id: 'u3', username: 'cashier1', fullName: 'خالد عبد الرحمن', role: 'CASHIER' as RoleCode, branchAr: 'الفرع الرئيسي', active: true },
    { id: 'u4', username: 'store1', fullName: 'عمر الدوسري', role: 'WAREHOUSE' as RoleCode, branchAr: 'فرع المعادي', active: true },
  ]);

  // Backup & Sync states
  const [encryptBackup, setEncryptBackup] = useState(true);
  const [driveConnected, setDriveConnected] = useState(true);
  const [backupsList, setBackupsList] = useState([
    { id: 'BAK-003', fileName: 'rawaj_v11_20251101_1000.sqlite.enc', encrypted: true, size: '4.8 MB', date: '2025-11-01 10:00', status: 'VERIFIED' },
    { id: 'BAK-002', fileName: 'rawaj_v11_20251031_2300.sqlite.enc', encrypted: true, size: '4.6 MB', date: '2025-10-31 23:00', status: 'UPLOADED_DRIVE' },
  ]);
  const [pendingOutbox, setPendingOutbox] = useState(3);

  const [toastMsg, setToastMsg] = useState<string | null>(null);

  const isDark = themeMode === 'dark';
  const isAr = lang === 'ar';
  const activeCompany = companies.find((c) => c.id === selectedCompanyId) ?? companies[0];
  const activeBranch = branches.find((b) => b.id === selectedBranchId) ?? branches[0];
  const currency = activeCompany.currency;

  const triggerToast = (msg: string) => {
    setToastMsg(msg);
    setTimeout(() => setToastMsg(null), 3500);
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

  // POS Helpers
  const addToCart = (product: PosProduct) => {
    setCart((prev) => {
      const idx = prev.findIndex((i) => i.product.id === product.id);
      if (idx >= 0) {
        const updated = [...prev];
        updated[idx] = { ...updated[idx], qty: updated[idx].qty + 1 };
        return updated;
      }
      return [...prev, { product, qty: 1, discount: 0 }];
    });
  };

  const lookupProductByBarcode = (rawBarcode: string): PosProduct | undefined => {
    const cleanCode = rawBarcode.trim();
    if (!cleanCode) return undefined;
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

    const matchedProduct = lookupProductByBarcode(cleanCode);
    if (matchedProduct) {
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
        .map((item) => (item.product.id === productId ? { ...item, qty: item.qty + delta } : item))
        .filter((item) => item.qty > 0)
    );
  };

  const cartTotal = cart.reduce((sum, l) => sum + Math.max(0, l.product.price * l.qty - l.discount), 0);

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

          {/* RBAC Role Switcher */}
          <div className="flex items-center gap-1">
            <span className="font-bold text-slate-600 dark:text-slate-300">الدور (RBAC):</span>
            <select
              value={activeRole}
              onChange={(e) => {
                const nextRole = e.target.value as RoleCode;
                setActiveRole(nextRole);
                if (!ROLE_PERMISSIONS[nextRole].includes(activeScreen)) {
                  setActiveScreen('dashboard');
                }
                triggerToast(`تم تفعيل صلاحيات الدور: ${nextRole} وتحديث القوائم تلقائياً.`);
              }}
              className="px-2.5 py-1 rounded-xl bg-white dark:bg-slate-800 border border-slate-300 dark:border-slate-700 font-extrabold text-[#0A2547] dark:text-sky-200"
            >
              <option value="OWNER">المالك / مدير النظام (كامل الصلاحيات - 17 شاشة)</option>
              <option value="MANAGER">مدير الفرع (بدون إدارة المستخدمين والنسخ)</option>
              <option value="CASHIER">كاشير (الرئيسية، المبيعات، المطاعم، العملاء، الخزينة)</option>
              <option value="WAREHOUSE">أمين مخزن (الرئيسية، الأصناف، المخازن، المشتريات)</option>
              <option value="ACCOUNTANT">محاسب مالي (الخزينة، المشتريات، العملاء، الرواتب، التقارير)</option>
            </select>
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
                    setCompanies((p) => [...p, { id: newCompId, nameAr: setupCompanyName, currency: setupCurrency, taxNo: '310556677800003' }]);
                    setBranches((p) => [...p, { id: newBrId, companyId: newCompId, nameAr: setupBranchName, warehouseAr: setupWarehouseName }]);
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
            {/* Top Glass Header: Active User, Company & Branch Selector, Theme/Lang, Brand Mark */}
            <header className="px-4 md:px-6 py-3 bg-white/60 dark:bg-slate-800/65 border-b border-white/75 dark:border-slate-700/60 flex flex-wrap items-center justify-between gap-3">
              {/* Left/Start: User Profile & Active Role */}
              <div className="flex items-center gap-3">
                <div className="w-10 h-10 rounded-full bg-gradient-to-br from-[#0A2547] to-[#1FA2C9] text-white flex items-center justify-center shadow-xs">
                  <User className="w-5 h-5" />
                </div>
                <div>
                  <div className="font-extrabold text-sm md:text-base text-[#0A2547] dark:text-white flex items-center gap-2">
                    <span>د. أحمد محمد</span>
                    <span className="px-2 py-0.5 rounded-full text-[10px] bg-[#0E5CAD]/15 text-[#0E5CAD] dark:text-sky-300 font-bold">
                      {activeRole}
                    </span>
                  </div>
                  <div className="text-[11px] text-[#2B4666] dark:text-sky-200/80">
                    {activeCompany.nameAr} • {activeBranch.nameAr}
                  </div>
                </div>
              </div>

              {/* Center: Company & Branch Selector in Top Bar */}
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
                <Store className="w-4 h-4 text-[#1FA2C9]" />
                <select
                  value={selectedBranchId}
                  onChange={(e) => {
                    setSelectedBranchId(e.target.value);
                    triggerToast('تم تغيير الفرع النشط في الشريط العلوي.');
                  }}
                  className="bg-transparent font-bold text-[#0E5CAD] dark:text-sky-300 focus:outline-none cursor-pointer"
                >
                  {branches
                    .filter((b) => b.companyId === selectedCompanyId)
                    .map((b) => (
                      <option key={b.id} value={b.id} className="text-slate-900">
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
                {/* SCREEN 4: HOME DASHBOARD — الرئيسية (Separated from Reports) */}
                {/* ============================================================== */}
                {activeScreen === 'dashboard' && (
                  <div className="space-y-5">
                    {/* Top 4 KPI Summary Strip: Sales, Profits, Purchases, Products & Customers, Shift & Low Stock */}
                    <div className="grid grid-cols-2 lg:grid-cols-4 gap-3.5">
                      <div className="rounded-2xl p-4 bg-white/75 dark:bg-slate-800/80 border border-white shadow-xs">
                        <div className="text-xs font-bold text-slate-500">إجمالي المبيعات</div>
                        <div className="text-2xl font-black text-[#0A2547] dark:text-white mt-1 tabular-nums">
                          125,750 <span className="text-xs">{currency}</span>
                        </div>
                        <div className="text-[11px] font-bold text-emerald-600 mt-1">
                          ↑ 12% • نقدية الوردية: {expectedCash.toLocaleString()} {currency}
                        </div>
                      </div>

                      <div className="rounded-2xl p-4 bg-white/75 dark:bg-slate-800/80 border border-white shadow-xs">
                        <div className="text-xs font-bold text-slate-500">إجمالي الأرباح الصافية</div>
                        <div className="text-2xl font-black text-emerald-700 dark:text-emerald-400 mt-1 tabular-nums">
                          68,420 <span className="text-xs">{currency}</span>
                        </div>
                        <div className="text-[11px] font-bold text-slate-500 mt-1">
                          بعد تكلفة WAC والمصروفات التشغيلية
                        </div>
                      </div>

                      <div className="rounded-2xl p-4 bg-white/75 dark:bg-slate-800/80 border border-white shadow-xs">
                        <div className="text-xs font-bold text-slate-500">ملخص المشتريات والموردين</div>
                        <div className="text-2xl font-black text-[#0E5CAD] dark:text-sky-300 mt-1 tabular-nums">
                          44,200 <span className="text-xs">{currency}</span>
                        </div>
                        <div className="text-[11px] font-bold text-slate-500 mt-1">
                          {suppliers.length} موردين • ذمم موردين: 21,050 {currency}
                        </div>
                      </div>

                      <div className="rounded-2xl p-4 bg-white/75 dark:bg-slate-800/80 border border-white shadow-xs">
                        <div className="text-xs font-bold text-slate-500">المنتجات والعملاء والوردية</div>
                        <div className="text-lg font-black text-[#0A2547] dark:text-white mt-1">
                          {products.length} صنف • {customers.length} عملاء
                        </div>
                        <div className="text-[11px] font-bold text-amber-600 mt-1">
                          الوردية: {shiftOpen ? 'مفتوحة' : 'مغلقة'} • نواقص المخزون: {lowStockAlertsCount}
                        </div>
                      </div>
                    </div>

                    {/* 8 Quick-Access Module Cards + Side Banner */}
                    <div className="grid grid-cols-1 lg:grid-cols-12 gap-5 items-stretch">
                      <div className="lg:col-span-9 flex flex-col justify-between gap-4">
                        <div className="grid grid-cols-2 sm:grid-cols-4 gap-3.5">
                          {[
                            { id: 'inventory' as ScreenId, title: 'المخازن', subtitle: 'الأرصدة والجرد والتحويلات', icon: Warehouse },
                            { id: 'pos' as ScreenId, title: 'المبيعات', subtitle: 'نقدي • آجل • دفع جزئي', icon: ShoppingCart },
                            { id: 'cash' as ScreenId, title: 'الحسابات', subtitle: 'الخزينة والورديات والمصروفات', icon: Calculator },
                            { id: 'reports' as ScreenId, title: 'التقارير', subtitle: 'تحليلات المبيعات والأرباح', icon: TrendingUp },
                            { id: 'companies' as ScreenId, title: 'الفروع', subtitle: 'إدارة الفروع والمستودعات', icon: Users },
                            { id: 'companies' as ScreenId, title: 'الشركات', subtitle: 'الهيكل المؤسسي والضريبي', icon: Building2 },
                            { id: 'catalog' as ScreenId, title: 'المحلات', subtitle: 'الأصناف والباركود والوحدات', icon: Store },
                            { id: 'restaurant' as ScreenId, title: 'المطاعم والكافيهات', subtitle: 'الطاولات والطلبات والمطبخ', icon: ChefHat },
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

                        {/* Secondary Quick-Access Bar for Customers, Employees, Purchases, Users, Backup, Settings */}
                        <div className="flex flex-wrap items-center gap-2">
                          {[
                            { id: 'customers' as ScreenId, label: 'العملاء والبيع الآجل', icon: UserCheck },
                            { id: 'employees' as ScreenId, label: 'الموظفون والرواتب', icon: Briefcase },
                            { id: 'purchases' as ScreenId, label: 'المشتريات والموردون', icon: Truck },
                            { id: 'users' as ScreenId, label: 'المستخدمون والصلاحيات', icon: ShieldCheck },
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
                              <span className="text-sm font-extrabold">أداء الأعمال الشهري (مبيعات وأرباح)</span>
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
                              <span>تنبيهات نقص المخزون والوردية</span>
                            </div>
                            <div>• بن كولومبي محمص: متبقي 14 كجم (تحت حد الطلب 20 كجم)</div>
                            <div>• حالة الخزينة: الوردية الصباحية مفتوحة ({expectedCash.toLocaleString()} {currency})</div>
                            <div>• ذمم العملاء القائمة: {customers.reduce((s, c) => s + c.currentBalance, 0).toFixed(0)} {currency}</div>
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
                            معمارية Clean Architecture محلية أولاً (Offline-First) مع عزل كامل للشركات والفروع وصلاحيات RBAC دقيقة.
                          </p>
                        </div>
                        <div className="my-4 space-y-1.5 bg-white/10 rounded-2xl p-3.5 border border-white/15 text-xs">
                          <div className="flex justify-between">
                            <span>الشركة:</span>
                            <span className="font-bold truncate max-w-[130px]">{activeCompany.nameAr}</span>
                          </div>
                          <div className="flex justify-between">
                            <span>الفرع:</span>
                            <span className="font-bold">{activeBranch.nameAr}</span>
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
                {/* SCREEN 5: COMPANIES & BRANCHES — الشركات والفروع */}
                {/* ============================================================== */}
                {activeScreen === 'companies' && (
                  <div className="space-y-5">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div className="flex items-center gap-2">
                        <Building2 className="w-6 h-6 text-[#0E5CAD]" />
                        <h2 className="text-xl font-extrabold">5. إدارة الشركات والفروع وربط المستودعات</h2>
                      </div>
                      <button
                        onClick={() => setActiveScreen('setup')}
                        className="px-4 py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold flex items-center gap-1.5 cursor-pointer"
                      >
                        <Plus className="w-4 h-4" />
                        <span>إضافة شركة / فرع جديد</span>
                      </button>
                    </div>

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
                                triggerToast(`تم اختيار (${c.nameAr}) كشركة نشطة.`);
                              }}
                              className="px-3 py-1 rounded-lg bg-white/20 text-xs font-bold cursor-pointer"
                            >
                              {c.id === selectedCompanyId ? 'الشركة النشطة ✓' : 'تفعيل الشركة'}
                            </button>
                          </div>
                          <div className="text-xs opacity-80 mt-1">
                            الرقم الضريبي: {c.taxNo} • العملة الأساسية: {c.currency}
                          </div>
                          <div className="mt-4 pt-3 border-t border-white/20 space-y-2 text-xs">
                            <div className="font-bold">الفروع والمخازن المرتبطة:</div>
                            {branches
                              .filter((b) => b.companyId === c.id)
                              .map((b) => (
                                <div key={b.id} className="flex items-center justify-between bg-black/10 px-3 py-2 rounded-xl">
                                  <span>{b.nameAr}</span>
                                  <span className="font-bold">المخزن: {b.warehouseAr}</span>
                                </div>
                              ))}
                          </div>
                        </div>
                      ))}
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
                          6. الأصناف والكتالوج (التصنيفات، الوحدات والتحويلات، المتغيرات، الباركود)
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

                    <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-4 gap-4">
                      {products.map((prod) => (
                        <div
                          key={prod.id}
                          className="rounded-2xl p-4 bg-white/80 dark:bg-slate-800 border border-white shadow-xs flex flex-col justify-between gap-3"
                        >
                          <div className="space-y-1.5">
                            <div className="flex items-center justify-between text-[11px] text-slate-500 font-mono">
                              <span>{prod.sku}</span>
                              <span>باركود: {prod.barcode}</span>
                            </div>
                            <div className="font-extrabold text-base">{prod.nameAr}</div>
                            <div className="text-xs text-slate-500">
                              المتغير/الحجم: {prod.variantAr} • الوحدة: {prod.unitAr}
                            </div>
                            <div className="text-[11px] text-[#0E5CAD] font-bold">
                              التحويل: {prod.conversionText}
                            </div>
                          </div>
                          <div className="flex items-center justify-between pt-2 border-t border-slate-200/70">
                            <span className="font-extrabold text-sm text-[#0A2547] dark:text-sky-300">
                              {prod.price.toFixed(2)} {currency}
                            </span>
                            <div className="flex items-center gap-1.5">
                              <button
                                onClick={() => setSelectedProductModal(prod)}
                                className="px-2.5 py-1 rounded-lg bg-slate-100 dark:bg-slate-700 text-xs font-bold cursor-pointer"
                              >
                                التفاصيل / تعديل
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
                {/* SCREEN 7: INVENTORY & WAREHOUSES — المخازن */}
                {/* ============================================================== */}
                {activeScreen === 'inventory' && (
                  <div className="space-y-4">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div className="flex items-center gap-2.5">
                        <Warehouse className="w-6 h-6 text-[#0E5CAD]" />
                        <h2 className="text-xl font-extrabold">7. المخازن والأرصدة والجرد والتحويلات والتسويات</h2>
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
                          تحويل بين المخازن/الفروع
                        </button>
                        <button
                          onClick={() => setInventoryModalType('adjustment')}
                          className="px-3.5 py-2 rounded-xl bg-white dark:bg-slate-800 text-[#0A2547] dark:text-sky-200 border border-slate-300 text-xs font-extrabold cursor-pointer"
                        >
                          تسوية مخزنية / رصيد افتتاحي
                        </button>
                      </div>
                    </div>

                    <div className="grid grid-cols-1 lg:grid-cols-12 gap-5">
                      <div className="lg:col-span-3 rounded-[24px] p-4 bg-white/65 dark:bg-slate-800/70 border border-white/90 space-y-2.5">
                        {[
                          { id: 'all', label: 'كل الأصناف' },
                          { id: 'food', label: 'مواد غذائية' },
                          { id: 'drinks', label: 'مشروبات' },
                          { id: 'supplies', label: 'مستلزمات' },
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
                {/* SCREEN 8: POS & SALES — نقطة البيع والمبيعات */}
                {/* ============================================================== */}
                {activeScreen === 'pos' && (
                  <div className="space-y-4">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div className="flex items-center gap-2.5">
                        <ShoppingCart className="w-6 h-6 text-[#0E5CAD]" />
                        <h2 className="text-xl font-extrabold">
                          8. نقطة البيع والمبيعات (نقدي • آجل • دفع جزئي • مرتجعات • طباعة)
                        </h2>
                      </div>
                      <div className="flex flex-wrap items-center gap-2">
                        <button
                          onClick={() => setShowBarcodeSimulator((v) => !v)}
                          className={`px-3.5 py-2 rounded-xl border text-xs font-extrabold flex items-center gap-1.5 cursor-pointer transition ${
                            showBarcodeSimulator
                              ? 'bg-[#0E5CAD] text-white border-[#0E5CAD] shadow-xs'
                              : 'bg-white/80 dark:bg-slate-800 border-white text-[#0A2547] dark:text-sky-200'
                          }`}
                        >
                          <ScanLine className="w-4 h-4" />
                          <span>محاكي قارئ الباركود (Barcode Simulator)</span>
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
                          <span>مرتجع مبيعات كلي / جزئي</span>
                        </button>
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

                        <div className="flex flex-wrap items-center gap-2">
                          {[
                            { id: 'drinks', label: 'مشروبات' },
                            { id: 'food', label: 'أطعمة' },
                            { id: 'sweets', label: 'حلويات' },
                            { id: 'meals', label: 'وجبات' },
                            { id: 'all', label: 'كل الأصناف' },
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

                        <div className="grid grid-cols-2 sm:grid-cols-4 gap-3.5 pt-1">
                          {filteredPosProducts.map((prod) => (
                            <div
                              key={prod.id}
                              onClick={() => addToCart(prod)}
                              className="rounded-2xl p-3.5 bg-white/80 dark:bg-slate-900/70 border border-white hover:border-[#0E5CAD] shadow-xs transition flex flex-col items-center text-center gap-1.5 cursor-pointer"
                            >
                              <div className={`w-12 h-12 rounded-2xl bg-gradient-to-br ${prod.iconBg} flex items-center justify-center`}>
                                <ShoppingCart className="w-5 h-5 text-[#0A2547] dark:text-sky-200" />
                              </div>
                              <div className="font-extrabold text-sm">{prod.nameAr}</div>
                              <div className="text-xs font-extrabold text-[#0E5CAD] dark:text-sky-300">
                                {prod.price.toFixed(2)} {currency}
                              </div>
                              <button
                                type="button"
                                onClick={(e) => {
                                  e.stopPropagation();
                                  handleSimulateBarcodeScan(prod.barcode);
                                }}
                                className="mt-1 w-full px-2 py-1 rounded-lg bg-slate-100 hover:bg-[#0A2547] hover:text-white dark:bg-slate-800 dark:hover:bg-sky-600 text-[10px] font-mono font-bold text-slate-600 dark:text-slate-300 flex items-center justify-center gap-1 transition cursor-pointer"
                                title="محاكاة مسح باركود هذا الصنف"
                              >
                                <Barcode className="w-3 h-3 shrink-0" />
                                <span>{prod.barcode}</span>
                              </button>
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
                              <div className="font-extrabold">اختر العميل:</div>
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

                          <div className="space-y-2 max-h-48 overflow-y-auto">
                            {cart.map((line) => (
                              <div
                                key={line.product.id}
                                className="flex items-center justify-between text-sm bg-white/70 dark:bg-slate-900/60 px-3 py-2 rounded-xl"
                              >
                                <div>
                                  <div className="font-bold">{line.product.nameAr}</div>
                                  <div className="text-xs text-slate-500">
                                    {line.qty} × {line.product.price.toFixed(2)}
                                  </div>
                                </div>
                                <div className="flex items-center gap-1.5">
                                  <button
                                    onClick={() => updateCartQty(line.product.id, -1)}
                                    className="p-1 rounded-lg bg-slate-200/70 dark:bg-slate-700 cursor-pointer"
                                  >
                                    <Minus className="w-3.5 h-3.5" />
                                  </button>
                                  <span className="font-extrabold w-5 text-center">{line.qty}</span>
                                  <button
                                    onClick={() => updateCartQty(line.product.id, 1)}
                                    className="p-1 rounded-lg bg-slate-200/70 dark:bg-slate-700 cursor-pointer"
                                  >
                                    <Plus className="w-3.5 h-3.5" />
                                  </button>
                                </div>
                              </div>
                            ))}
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
                          9. المشتريات والموردون (فواتير الشراء، المرتجعات، تحديث WAC، كشف حساب المورد)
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

                    <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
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
                            <div>• 1× وجبة إفطار رواج الملكية — 55.00 {currency}</div>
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
                          12. العملاء والحد الائتماني وسندات القبض وكشف الحساب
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
                        <h3 className="font-extrabold text-sm">قائمة العملاء والأرصدة القائمة</h3>
                        <div className="space-y-2.5">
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
                          13. الموظفون والحضور والانصراف والسلفيات وصرف الرواتب (مع خصم السلف)
                        </h2>
                      </div>
                    </div>

                    <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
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
                          14. منظومة التقارير والتحليلات الشاملة (مفصولة بالكامل عن الرئيسية)
                        </h2>
                        <p className="text-xs text-slate-500">
                          تقارير المبيعات، الأرباح، المخزون، الموردين، الخزينة والمصروفات، الورديات، ذمم العملاء، والرواتب
                        </p>
                      </div>
                      <button
                        onClick={() => setShowExportModal(true)}
                        className="px-4 py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold flex items-center gap-1.5 cursor-pointer"
                      >
                        <Download className="w-4 h-4" />
                        <span>تصدير وطباعة (CSV / JSON / PDF)</span>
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

                    <div className="p-4 rounded-2xl bg-white/90 dark:bg-slate-900/75 border border-slate-200 text-xs space-y-2">
                      <div className="font-extrabold text-sm text-[#0E5CAD]">
                        معاينة التقرير النشط ({reportTab.toUpperCase()}) — الشركة: {activeCompany.nameAr} ({activeBranch.nameAr})
                      </div>
                      <div className="grid grid-cols-1 md:grid-cols-3 gap-3 pt-2">
                        <div className="p-3 rounded-xl bg-slate-50 dark:bg-slate-800">
                          <div className="text-slate-500">صافي المبيعات المعتمدة</div>
                          <div className="text-lg font-black mt-1">125,750.00 {currency}</div>
                        </div>
                        <div className="p-3 rounded-xl bg-slate-50 dark:bg-slate-800">
                          <div className="text-slate-500">صافي الربح التشغيلي بعد المصروفات</div>
                          <div className="text-lg font-black text-emerald-600 mt-1">68,420.00 {currency}</div>
                        </div>
                        <div className="p-3 rounded-xl bg-slate-50 dark:bg-slate-800">
                          <div className="text-slate-500">إجمالي ذمم العملاء وسلف الموظفين</div>
                          <div className="text-lg font-black text-amber-600 mt-1">
                            {(
                              customers.reduce((s, c) => s + c.currentBalance, 0) +
                              employees.reduce((s, e) => s + e.advanceBalance, 0)
                            ).toFixed(2)}{' '}
                            {currency}
                          </div>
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
                    <div className="flex items-center gap-2">
                      <Settings className="w-6 h-6 text-[#0E5CAD]" />
                      <h2 className="text-xl font-extrabold">
                        17. الإعدادات العامة (الشركة، الفرع، العملة، اللغة RTL/LTR، الثيم، الطباعة، معلومات التطبيق)
                      </h2>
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
                        <div>• الشركة النشطة: {activeCompany.nameAr} ({currency})</div>
                        <div>• الفرع النشط: {activeBranch.nameAr} ({activeBranch.warehouseAr})</div>
                        <div>• الطابعة الحرارية: 80mm قياسي • طباعة تلقائية بعد البيع</div>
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
      {/* SUB-DIALOGS / MODALS (Product Details/Add, Inventory, POS Return/Receipt, Supplier Statement, Report Export) */}
      {/* ================================================================== */}

      {/* 1. Product Details / Edit Modal */}
      {selectedProductModal && (
        <div className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white dark:bg-slate-900 rounded-3xl max-w-md w-full p-6 space-y-3 border border-white shadow-2xl text-xs">
            <h3 className="text-lg font-extrabold">تفاصيل وتعديل الصنف: {selectedProductModal.nameAr}</h3>
            <div>الكود (SKU): {selectedProductModal.sku} • الباركود: {selectedProductModal.barcode}</div>
            <div>الوحدة الأساسية: {selectedProductModal.unitAr} • التحويل: {selectedProductModal.conversionText}</div>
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

      {/* 2. Add Product Modal */}
      {showAddProductModal && (
        <div className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white dark:bg-slate-900 rounded-3xl max-w-md w-full p-6 space-y-3 border border-white shadow-2xl text-xs">
            <h3 className="text-lg font-extrabold">إضافة صنف جديد للكتالوج</h3>
            <input
              type="text"
              placeholder="اسم الصنف بالعربية"
              value={newProdName}
              onChange={(e) => setNewProdName(e.target.value)}
              className="w-full p-2.5 rounded-xl border border-slate-300 font-bold"
            />
            <input
              type="number"
              placeholder="سعر البيع"
              value={newProdPrice}
              onChange={(e) => setNewProdPrice(e.target.value)}
              className="w-full p-2.5 rounded-xl border border-slate-300 font-bold"
            />
            <input
              type="text"
              placeholder="الباركود"
              value={newProdBarcode}
              onChange={(e) => setNewProdBarcode(e.target.value)}
              className="w-full p-2.5 rounded-xl border border-slate-300 font-bold"
            />
            <div className="flex justify-end gap-2 pt-2">
              <button onClick={() => setShowAddProductModal(false)} className="px-4 py-2 rounded-xl">
                إلغاء
              </button>
              <button
                onClick={() => {
                  if (!newProdName.trim()) return;
                  setProducts((p) => [
                    ...p,
                    {
                      id: `p-${Date.now()}`,
                      sku: `SKU-${110 + p.length}`,
                      barcode: newProdBarcode,
                      nameAr: newProdName,
                      nameEn: newProdName,
                      category: 'drinks',
                      price: Number(newProdPrice) || 25,
                      wacCost: 10,
                      unitAr: 'وحدة',
                      conversionText: '1 كرتون = 12 وحدة',
                      variantAr: 'قياسي',
                      iconBg: 'from-sky-500/20 to-cyan-400/20',
                    },
                  ]);
                  setNewProdName('');
                  setShowAddProductModal(false);
                  triggerToast('تم إضافة الصنف الجديد مع وحداته وباركوده بنجاح.');
                }}
                className="px-5 py-2 rounded-xl bg-[#0A2547] text-white font-extrabold cursor-pointer"
              >
                حفظ الصنف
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
              {inventoryModalType === 'transfer' && 'تحويل مخزني بين المستودعات والفروع'}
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
                  setInventoryModalType('none');
                  triggerToast('تم اعتماد العملية المخزنية وتحديث أرصدة المستودع بنجاح.');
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
              <div className="text-base font-black">RAWAJ</div>
              <div>{activeCompany.nameAr}</div>
              <div>{activeBranch.nameAr}</div>
              <div>فاتورة ضريبية مبسطة #INV-1089</div>
            </div>
            <div className="space-y-1 border-b border-dashed border-slate-400 pb-3">
              {cart.map((l) => (
                <div key={l.product.id} className="flex justify-between">
                  <span>
                    {l.qty}× {l.product.nameAr}
                  </span>
                  <span>{(l.qty * l.product.price).toFixed(2)}</span>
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
            <h3 className="text-lg font-extrabold">تصدير وطباعة التقارير المالية</h3>
            <div className="grid grid-cols-3 gap-2">
              {['CSV (Excel)', 'JSON (API)', 'PDF / طباعة'].map((fmt) => (
                <button
                  key={fmt}
                  onClick={() => {
                    setShowExportModal(false);
                    triggerToast(`تم تصدير التقرير بصيغة ${fmt} بنجاح.`);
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
    </div>
  );
}
