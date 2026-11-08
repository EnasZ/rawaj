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
  Calendar,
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
} from 'lucide-react';

type ActiveModule =
  | 'dashboard'
  | 'pos'
  | 'inventory'
  | 'restaurant'
  | 'customers'
  | 'employees'
  | 'reports'
  | 'accounting'
  | 'companies'
  | 'branches';

type ThemeChoice = 'light' | 'dark' | 'system';
type PosPaymentMode = 'CASH' | 'CREDIT' | 'PARTIAL';

interface PosProduct {
  id: string;
  nameAr: string;
  category: 'drinks' | 'food' | 'sweets' | 'meals';
  price: number;
  unitAr: string;
  iconBg: string;
}

interface CartLine {
  product: PosProduct;
  qty: number;
}

interface DiningTableItem {
  id: string;
  number: number;
  nameAr: string;
  status: 'OCCUPIED' | 'AVAILABLE' | 'RESERVED';
  orderTotal?: number;
  sectionAr: string;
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
  baseSalary: number;
  advanceBalance: number;
  presentDays: number;
  checkedInToday: boolean;
}

const POS_PRODUCTS: PosProduct[] = [
  { id: 'p1', nameAr: 'شاي', category: 'drinks', price: 15.0, unitAr: 'كوب', iconBg: 'from-amber-700/20 to-orange-500/20' },
  { id: 'p2', nameAr: 'مياه معدنية', category: 'drinks', price: 10.0, unitAr: 'زجاجة', iconBg: 'from-sky-500/20 to-cyan-400/20' },
  { id: 'p3', nameAr: 'عصير برتقال', category: 'drinks', price: 20.0, unitAr: 'كوب', iconBg: 'from-orange-500/25 to-yellow-400/25' },
  { id: 'p4', nameAr: 'قهوة مختصة', category: 'drinks', price: 25.0, unitAr: 'كوب', iconBg: 'from-stone-700/25 to-amber-900/25' },
  { id: 'p5', nameAr: 'كرواسون زبدة', category: 'food', price: 22.0, unitAr: 'قطعة', iconBg: 'from-amber-500/20 to-yellow-500/20' },
  { id: 'p6', nameAr: 'ساندوتش دجاج', category: 'meals', price: 35.0, unitAr: 'وجبة', iconBg: 'from-emerald-600/20 to-teal-500/20' },
  { id: 'p7', nameAr: 'تشيز كيك', category: 'sweets', price: 30.0, unitAr: 'قطعة', iconBg: 'from-rose-500/20 to-pink-400/20' },
  { id: 'p8', nameAr: 'وجبة إفطار رواج', category: 'meals', price: 55.0, unitAr: 'وجبة', iconBg: 'from-blue-600/20 to-indigo-500/20' },
];

const INITIAL_STOCK = [
  { id: 's1', nameAr: 'أرز مصري فاخر', category: 'food', qty: 120, unitAr: 'كجم', warehouseAr: 'المستودع الرئيسي' },
  { id: 's2', nameAr: 'سكر أبيض نقي', category: 'food', qty: 85, unitAr: 'كجم', warehouseAr: 'المستودع الرئيسي' },
  { id: 's3', nameAr: 'زيت طعام نباتي', category: 'food', qty: 60, unitAr: 'لتر', warehouseAr: 'مستودع الفرع الأول' },
  { id: 's4', nameAr: 'دقيق فاخر متعدد الاستخدام', category: 'food', qty: 90, unitAr: 'كجم', warehouseAr: 'المستودع الرئيسي' },
  { id: 's5', nameAr: 'بن كولومبي محمص', category: 'drinks', qty: 42, unitAr: 'كجم', warehouseAr: 'مستودع الكافيه' },
  { id: 's6', nameAr: 'أكواب ورقية مزدوجة', category: 'supplies', qty: 500, unitAr: 'عبوة', warehouseAr: 'مستودع الكافيه' },
];

const INITIAL_TABLES: DiningTableItem[] = [
  { id: 't1', number: 1, nameAr: 'طاولة 1', status: 'OCCUPIED', orderTotal: 145.0, sectionAr: 'الصالة الرئيسية' },
  { id: 't2', number: 2, nameAr: 'طاولة 2', status: 'AVAILABLE', sectionAr: 'الصالة الرئيسية' },
  { id: 't3', number: 3, nameAr: 'طاولة 3', status: 'OCCUPIED', orderTotal: 90.0, sectionAr: 'الصالة الرئيسية' },
  { id: 't4', number: 4, nameAr: 'طاولة 4', status: 'AVAILABLE', sectionAr: 'الشرفة الخارجية' },
  { id: 't5', number: 5, nameAr: 'طاولة 5', status: 'RESERVED', sectionAr: 'الشرفة الخارجية' },
  { id: 't6', number: 6, nameAr: 'طاولة 6', status: 'AVAILABLE', sectionAr: 'ركن العائلات' },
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
  { id: 'e1', code: 'EMP-101', fullName: 'خالد عبد الرحمن', jobTitle: 'كاشير أول', baseSalary: 6500, advanceBalance: 800, presentDays: 24, checkedInToday: true },
  { id: 'e2', code: 'EMP-102', fullName: 'سارة المنصور', jobTitle: 'محاسب فرع', baseSalary: 8200, advanceBalance: 0, presentDays: 25, checkedInToday: true },
  { id: 'e3', code: 'EMP-103', fullName: 'عمر الدوسري', jobTitle: 'مشرف مستودع ومشتريات', baseSalary: 7400, advanceBalance: 500, presentDays: 23, checkedInToday: false },
];

function RawajBrandMark({ size = 40 }: { size?: number }) {
  return (
    <div className="flex items-center gap-2.5 select-none">
      <div className="text-end leading-tight">
        <div className="text-xl font-extrabold tracking-tight text-[#0A2547] dark:text-sky-100">
          رَواج
        </div>
        <div className="text-[10px] font-bold tracking-[0.22em] text-[#0D4A8A] dark:text-sky-300">
          RAWAJ
        </div>
      </div>
      <div
        style={{ width: size, height: size }}
        className="rounded-xl bg-gradient-to-br from-[#0A2547] via-[#0E5CAD] to-[#1FA2C9] p-1.5 shadow-md flex items-center justify-center relative overflow-hidden"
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
  const [activeModule, setActiveModule] = useState<ActiveModule>('dashboard');
  const [themeMode, setThemeMode] = useState<ThemeChoice>('light');
  const [posCategory, setPosCategory] = useState<'all' | 'drinks' | 'food' | 'sweets' | 'meals'>('drinks');
  const [posSearch, setPosSearch] = useState('');
  const [cart, setCart] = useState<CartLine[]>([
    { product: POS_PRODUCTS[3], qty: 1 },
    { product: POS_PRODUCTS[2], qty: 1 },
  ]);
  const [posPaymentMode, setPosPaymentMode] = useState<PosPaymentMode>('CASH');
  const [posCustomerId, setPosCustomerId] = useState<string>('c1');
  const [posInitialPaid, setPosInitialPaid] = useState<string>('20');
  const [showReturnModal, setShowReturnModal] = useState(false);
  const [returnQuantities, setReturnQuantities] = useState<Record<string, number>>({
    p4: 1,
    p3: 1,
  });

  const [invCategory, setInvCategory] = useState<'all' | 'food' | 'drinks' | 'supplies'>('all');
  const [invSearch, setInvSearch] = useState('');
  const [stockItems] = useState(INITIAL_STOCK);

  const [restTab, setRestTab] = useState<'tables' | 'orders' | 'kitchen' | 'recipes'>('tables');
  const [tables, setTables] = useState<DiningTableItem[]>(INITIAL_TABLES);
  const [transferSourceTable, setTransferSourceTable] = useState<number | null>(null);

  const [customers, setCustomers] = useState<CustomerItem[]>(INITIAL_CUSTOMERS);
  const [customerLedger, setCustomerLedger] = useState<CustomerLedgerItem[]>(INITIAL_LEDGER);
  const [selectedCustomerId, setSelectedCustomerId] = useState<string>('c1');
  const [receiptAmountInput, setReceiptAmountInput] = useState<string>('250');

  const [employees, setEmployees] = useState<EmployeeItem[]>(INITIAL_EMPLOYEES);
  const [reportTab, setReportTab] = useState<'profit' | 'customers' | 'employees'>('profit');

  const [toastMsg, setToastMsg] = useState<string | null>(null);

  const isDark = themeMode === 'dark';

  const triggerToast = (msg: string) => {
    setToastMsg(msg);
    setTimeout(() => setToastMsg(null), 3400);
  };

  const addToCart = (product: PosProduct) => {
    setCart((prev) => {
      const idx = prev.findIndex((i) => i.product.id === product.id);
      if (idx >= 0) {
        const updated = [...prev];
        updated[idx] = { ...updated[idx], qty: updated[idx].qty + 1 };
        return updated;
      }
      return [...prev, { product, qty: 1 }];
    });
  };

  const updateCartQty = (productId: string, delta: number) => {
    setCart((prev) =>
      prev
        .map((item) =>
          item.product.id === productId
            ? { ...item, qty: item.qty + delta }
            : item
        )
        .filter((item) => item.qty > 0)
    );
  };

  const cartTotal = cart.reduce((sum, l) => sum + l.product.price * l.qty, 0);

  const completePosCheckout = () => {
    if (cart.length === 0) return;
    if (posPaymentMode === 'CASH') {
      triggerToast(`تم إتمام البيع النقدي (PAID) بقيمة ${cartTotal.toFixed(2)} ج.م وإيداعها بالوردية.`);
      setCart([]);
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
      triggerToast(`تم رفض العملية: الرصيد المتوقع (${projectedBalance.toFixed(2)}) يتجاوز الحد الائتماني للعميل (${cust.creditLimit.toFixed(2)}).`);
      return;
    }

    setCustomers((prev) =>
      prev.map((c) =>
        c.id === cust.id ? { ...c, currentBalance: projectedBalance } : c
      )
    );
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
        ? `تم إصدار فاتورة دفع جزئي: تحصيل ${paidNow.toFixed(2)} ج.م بالصندوق وقيد ${remainingDebt.toFixed(2)} ج.م بذمة ${cust.nameAr}.`
        : `تم إصدار فاتورة بيع آجل (UNPAID) بقيمة ${remainingDebt.toFixed(2)} ج.م على حساب ${cust.nameAr}.`
    );
    setCart([]);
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
    setCustomers((prev) =>
      prev.map((c) => (c.id === cust.id ? { ...c, currentBalance: newBal } : c))
    );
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
    triggerToast(`تم تحصيل سند قبض بقيمة ${amt.toFixed(2)} ج.م من ${cust.nameAr} وإضافته لرصيد الوردية.`);
  };

  const filteredPosProducts = POS_PRODUCTS.filter((p) => {
    if (posCategory !== 'all' && p.category !== posCategory) return false;
    if (posSearch.trim() && !p.nameAr.includes(posSearch.trim())) return false;
    return true;
  });

  const filteredStock = stockItems.filter((s) => {
    if (invCategory !== 'all' && s.category !== invCategory) return false;
    if (invSearch.trim() && !s.nameAr.includes(invSearch.trim())) return false;
    return true;
  });

  const handleTableClick = (t: DiningTableItem) => {
    if (transferSourceTable !== null) {
      if (t.status !== 'AVAILABLE') {
        triggerToast('يرجى اختيار طاولة متاحة لإتمام نقل الطلب.');
        return;
      }
      setTables((prev) => {
        const source = prev.find((x) => x.number === transferSourceTable);
        return prev.map((item) => {
          if (item.number === transferSourceTable) {
            return { ...item, status: 'AVAILABLE', orderTotal: undefined };
          }
          if (item.number === t.number) {
            return {
              ...item,
              status: 'OCCUPIED',
              orderTotal: source?.orderTotal ?? 120,
            };
          }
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
        if (item.status === 'AVAILABLE') {
          return { ...item, status: 'OCCUPIED', orderTotal: 85.0 };
        }
        if (item.status === 'OCCUPIED') {
          return { ...item, status: 'RESERVED' };
        }
        return { ...item, status: 'AVAILABLE', orderTotal: undefined };
      })
    );
  };

  const selectedCustomer = customers.find((c) => c.id === selectedCustomerId) ?? customers[0];
  const selectedCustomerEntries = customerLedger.filter((e) => e.customerId === selectedCustomer?.id);

  return (
    <div
      dir="rtl"
      style={{ fontFamily: "'Cairo', sans-serif" }}
      className={`min-h-screen transition-colors duration-300 ${
        isDark
          ? 'dark bg-gradient-to-br from-[#07162C] via-[#0B2241] to-[#102E56] text-slate-100'
          : 'bg-gradient-to-br from-[#AEC4DC] via-[#CADBEF] to-[#E9F1FA] text-[#0A2547]'
      } flex flex-col justify-between p-3 md:p-6`}
    >
      {/* Toast Notification */}
      {toastMsg && (
        <div className="fixed top-5 left-1/2 -translate-x-1/2 z-50 px-5 py-2.5 rounded-2xl bg-[#0A2547] text-white text-sm font-bold shadow-xl border border-sky-300/30 flex items-center gap-2">
          <CheckCircle2 className="w-4 h-4 text-emerald-400 shrink-0" />
          <span>{toastMsg}</span>
        </div>
      )}

      {/* Main Glass Container */}
      <div className="max-w-7xl w-full mx-auto flex-1 flex flex-col rounded-[30px] bg-white/60 dark:bg-slate-900/65 backdrop-blur-xl border border-white/80 dark:border-sky-400/20 shadow-[0_24px_60px_rgba(10,37,71,0.16)] overflow-hidden">
        {/* Top Glass Header */}
        <header className="px-5 py-3.5 bg-white/55 dark:bg-slate-800/60 border-b border-white/70 dark:border-slate-700/60 flex flex-wrap items-center justify-between gap-4">
          {/* User Profile & Role */}
          <div className="flex items-center gap-3">
            <div className="w-11 h-11 rounded-full bg-gradient-to-br from-[#0A2547] to-[#1FA2C9] text-white flex items-center justify-center shadow-sm">
              <User className="w-6 h-6" />
            </div>
            <div>
              <div className="font-extrabold text-sm md:text-base text-[#0A2547] dark:text-white">
                د. أحمد محمد
              </div>
              <div className="text-xs text-[#2B4666] dark:text-sky-200/80 flex items-center gap-1">
                <span>مدير النظام • الفرع الرئيسي • Schema v11</span>
              </div>
            </div>
          </div>

          {/* Quick Module Switcher Pills */}
          <div className="flex flex-wrap items-center gap-1.5">
            {[
              { id: 'dashboard' as ActiveModule, label: 'الرئيسية' },
              { id: 'pos' as ActiveModule, label: 'نقطة البيع (نقدي/آجل)' },
              { id: 'customers' as ActiveModule, label: 'العملاء وسندات القبض' },
              { id: 'employees' as ActiveModule, label: 'الموظفون والرواتب' },
              { id: 'inventory' as ActiveModule, label: 'المخازن' },
              { id: 'restaurant' as ActiveModule, label: 'المطاعم' },
              { id: 'reports' as ActiveModule, label: 'التقارير (14)' },
            ].map((nav) => (
              <button
                key={nav.id}
                onClick={() => setActiveModule(nav.id)}
                className={`px-3 py-1.5 rounded-xl text-xs font-extrabold transition cursor-pointer ${
                  activeModule === nav.id
                    ? 'bg-[#0A2547] text-white shadow-xs'
                    : 'bg-white/70 dark:bg-slate-800/80 text-[#0A2547] dark:text-sky-200 hover:bg-white'
                }`}
              >
                {nav.label}
              </button>
            ))}
          </div>

          {/* Theme Controls + Brand Mark */}
          <div className="flex items-center gap-3">
            <div className="hidden xl:flex items-center gap-1 bg-white/70 dark:bg-slate-900/70 p-1 rounded-xl border border-white/80 dark:border-slate-700 text-xs font-bold">
              <button
                onClick={() => setThemeMode('light')}
                className={`px-2 py-1 rounded-lg flex items-center gap-1 cursor-pointer ${
                  themeMode === 'light' ? 'bg-[#0A2547] text-white' : 'text-[#2B4666] dark:text-slate-300'
                }`}
              >
                <Sun className="w-3.5 h-3.5" />
                <span>فاتح</span>
              </button>
              <button
                onClick={() => setThemeMode('dark')}
                className={`px-2 py-1 rounded-lg flex items-center gap-1 cursor-pointer ${
                  themeMode === 'dark' ? 'bg-[#0E5CAD] text-white' : 'text-[#2B4666] dark:text-slate-300'
                }`}
              >
                <Moon className="w-3.5 h-3.5" />
                <span>داكن</span>
              </button>
              <button
                onClick={() => setThemeMode('system')}
                className={`px-2 py-1 rounded-lg flex items-center gap-1 cursor-pointer ${
                  themeMode === 'system' ? 'bg-[#0A2547] text-white' : 'text-[#2B4666] dark:text-slate-300'
                }`}
              >
                <Monitor className="w-3.5 h-3.5" />
                <span>تلقائي</span>
              </button>
            </div>
            <RawajBrandMark size={42} />
          </div>
        </header>

        {/* Body Content */}
        <div className="flex-1 p-5 md:p-7 overflow-y-auto">
          {/* ============================================================== */}
          {/* 1. RAWAJ HOME DASHBOARD */}
          {/* ============================================================== */}
          {activeModule === 'dashboard' && (
            <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-stretch">
              {/* Main 9 Columns: Module Launcher Cards + Bottom Analytics */}
              <div className="lg:col-span-9 flex flex-col justify-between gap-5">
                <div className="grid grid-cols-2 sm:grid-cols-4 gap-3.5">
                  {[
                    {
                      id: 'inventory' as ActiveModule,
                      title: 'المخازن',
                      subtitle: 'الأرصدة والجرد والتحويلات',
                      icon: Warehouse,
                    },
                    {
                      id: 'pos' as ActiveModule,
                      title: 'المبيعات',
                      subtitle: 'نقدي • آجل • دفع جزئي',
                      icon: ShoppingCart,
                    },
                    {
                      id: 'accounting' as ActiveModule,
                      title: 'الحسابات',
                      subtitle: 'الخزينة والورديات والموردون',
                      icon: Calculator,
                    },
                    {
                      id: 'reports' as ActiveModule,
                      title: 'التقارير',
                      subtitle: '14 تقريراً مالياً وتشغيلياً',
                      icon: TrendingUp,
                    },
                    {
                      id: 'customers' as ActiveModule,
                      title: 'العملاء والآجل',
                      subtitle: 'الائتمان وسندات القبض والكشوف',
                      icon: UserCheck,
                    },
                    {
                      id: 'employees' as ActiveModule,
                      title: 'الموظفون والرواتب',
                      subtitle: 'الحضور والسلفيات ومسيرات الرواتب',
                      icon: Briefcase,
                    },
                    {
                      id: 'companies' as ActiveModule,
                      title: 'الشركات والفروع',
                      subtitle: 'العزل المالي وتعدد الفروع',
                      icon: Building2,
                    },
                    {
                      id: 'restaurant' as ActiveModule,
                      title: 'المطاعم والكافيهات',
                      subtitle: 'الطاولات والمطبخ والوصفات',
                      icon: ChefHat,
                    },
                  ].map((card, i) => {
                    const IconComp = card.icon;
                    return (
                      <button
                        key={i}
                        onClick={() => setActiveModule(card.id)}
                        className="group relative rounded-[22px] p-5 bg-white/65 dark:bg-slate-800/70 hover:bg-white/90 dark:hover:bg-slate-800 border border-white/90 dark:border-sky-400/20 shadow-[0_10px_28px_rgba(10,37,71,0.08)] hover:shadow-[0_14px_34px_rgba(14,92,173,0.18)] transition-all duration-200 flex flex-col items-center justify-center text-center gap-2.5 cursor-pointer"
                      >
                        <div className="w-14 h-14 rounded-2xl bg-gradient-to-br from-[#0A2547]/10 to-[#1FA2C9]/15 dark:from-sky-400/15 dark:to-cyan-400/10 flex items-center justify-center group-hover:scale-110 transition-transform">
                          <IconComp className="w-8 h-8 text-[#0A2547] dark:text-sky-200 stroke-[1.8]" />
                        </div>
                        <div className="text-base font-extrabold text-[#0A2547] dark:text-white">
                          {card.title}
                        </div>
                        <div className="text-[11px] text-[#5B7494] dark:text-slate-300">
                          {card.subtitle}
                        </div>
                        <div className="absolute bottom-3.5 left-3.5 w-6 h-6 rounded-full bg-white/85 dark:bg-slate-700 flex items-center justify-center shadow-xs">
                          <ChevronLeft className="w-3.5 h-3.5 text-[#0A2547] dark:text-sky-200" />
                        </div>
                      </button>
                    );
                  })}
                </div>

                {/* Bottom Analytics Strip: Monthly Performance + Total Sales + Total Profits */}
                <div className="rounded-[24px] p-5 bg-white/65 dark:bg-slate-800/70 border border-white/90 dark:border-sky-400/20 shadow-[0_10px_28px_rgba(10,37,71,0.08)] grid grid-cols-1 md:grid-cols-12 gap-6 items-center">
                  <div className="md:col-span-5 space-y-2">
                    <div className="flex items-center justify-between">
                      <span className="text-sm font-extrabold text-[#0A2547] dark:text-white">
                        أداء الأعمال هذا الشهر
                      </span>
                      <span className="text-xs font-bold text-[#0E5CAD] dark:text-sky-300">
                        نوفمبر 2025
                      </span>
                    </div>
                    <svg viewBox="0 0 280 90" className="w-full h-24 overflow-visible">
                      <defs>
                        <linearGradient id="chartArea" x1="0" y1="0" x2="0" y2="1">
                          <stop offset="0%" stopColor="#0E5CAD" stopOpacity="0.32" />
                          <stop offset="100%" stopColor="#1FA2C9" stopOpacity="0.0" />
                        </linearGradient>
                      </defs>
                      <line x1="10" y1="75" x2="270" y2="75" stroke="#CBD5E1" strokeDasharray="3 3" />
                      <line x1="10" y1="45" x2="270" y2="45" stroke="#CBD5E1" strokeDasharray="3 3" />
                      <path
                        d="M15 68 L55 58 L95 62 L135 46 L175 50 L215 34 L260 18 L260 78 L15 78 Z"
                        fill="url(#chartArea)"
                      />
                      <polyline
                        fill="none"
                        stroke="#0E5CAD"
                        strokeWidth="3"
                        points="15,68 55,58 95,62 135,46 175,50 215,34 260,18"
                      />
                      {[
                        [15, 68],
                        [55, 58],
                        [95, 62],
                        [135, 46],
                        [175, 50],
                        [215, 34],
                        [260, 18],
                      ].map(([cx, cy], idx) => (
                        <circle
                          key={idx}
                          cx={cx}
                          cy={cy}
                          r="4"
                          fill="#FFFFFF"
                          stroke="#0E5CAD"
                          strokeWidth="2.5"
                        />
                      ))}
                    </svg>
                  </div>

                  <div className="md:col-span-3 md:border-r md:border-slate-300/70 dark:md:border-slate-700 md:pr-6 text-center md:text-start">
                    <div className="text-sm font-bold text-[#2B4666] dark:text-slate-300">
                      إجمالي المبيعات
                    </div>
                    <div className="text-2xl md:text-3xl font-extrabold text-[#0A2547] dark:text-white mt-1 tabular-nums">
                      125,750 <span className="text-sm font-bold">ج.م</span>
                    </div>
                    <div className="inline-flex items-center gap-1 text-xs font-extrabold text-emerald-600 dark:text-emerald-400 mt-1">
                      <span>↑ 12%</span>
                      <span className="font-normal text-slate-500">ذمم العملاء: {customers.reduce((s, c) => s + c.currentBalance, 0).toFixed(0)} ج.م</span>
                    </div>
                  </div>

                  <div className="md:col-span-4 md:border-r md:border-slate-300/70 dark:md:border-slate-700 md:pr-6 text-center md:text-start">
                    <div className="text-sm font-bold text-[#2B4666] dark:text-slate-300">
                      إجمالي الأرباح
                    </div>
                    <div className="text-2xl md:text-3xl font-extrabold text-[#0A2547] dark:text-white mt-1 tabular-nums">
                      68,420 <span className="text-sm font-bold">ج.م</span>
                    </div>
                    <div className="inline-flex items-center gap-1 text-xs font-extrabold text-emerald-600 dark:text-emerald-400 mt-1">
                      <span>↑ 15%</span>
                      <span className="font-normal text-slate-500">صافي الربح التشغيلي</span>
                    </div>
                  </div>
                </div>
              </div>

              {/* Left 3 Columns: Decorative Hospitality & Business Panel */}
              <div className="lg:col-span-3 rounded-[26px] relative overflow-hidden bg-gradient-to-b from-[#0A2547] via-[#0E5CAD] to-[#1FA2C9] text-white p-6 flex flex-col justify-between shadow-lg min-h-[280px]">
                <div className="space-y-2 z-10">
                  <span className="inline-block px-3 py-1 rounded-full text-[11px] font-bold bg-white/15 backdrop-blur-md">
                    رَواج ERP • الإصدار المتكامل v11
                  </span>
                  <h3 className="text-lg font-extrabold leading-snug">
                    كل أعمالك في مكان واحد
                  </h3>
                  <p className="text-xs text-sky-100/90 leading-relaxed">
                    مبيعات نقدية وآجلة وجزئية، إدارة ذمم العملاء وسندات القبض، الموظفون والرواتب والسلف، المطاعم والمخازن.
                  </p>
                </div>

                <div className="my-4 z-10 space-y-2 bg-white/10 backdrop-blur-md rounded-2xl p-3.5 border border-white/15 text-xs">
                  <div className="flex justify-between">
                    <span className="text-sky-100">قاعدة البيانات:</span>
                    <span className="font-mono font-bold">SQLite Schema v11</span>
                  </div>
                  <div className="flex justify-between">
                    <span className="text-sky-100">الجداول النشطة:</span>
                    <span className="font-bold text-emerald-300">42 جدولاً + 26 Trigger</span>
                  </div>
                  <div className="flex justify-between">
                    <span className="text-sky-100">المزامنة المركزية:</span>
                    <span className="font-bold text-emerald-300">عملاء + موظفون + مبيعات</span>
                  </div>
                </div>

                <div className="z-10 text-center pt-2 border-t border-white/20">
                  <div className="text-xl font-extrabold tracking-wide">
                    إدارة أذكى ..
                  </div>
                  <div className="text-xl font-extrabold text-sky-200">
                    لنجاح أكبر ..
                  </div>
                </div>
              </div>
            </div>
          )}

          {/* ============================================================== */}
          {/* 2. RAWAJ POS & CREDIT/PARTIAL SALES SCREEN (المبيعات) */}
          {/* ============================================================== */}
          {activeModule === 'pos' && (
            <div className="space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div className="flex items-center gap-2.5">
                  <ShoppingCart className="w-6 h-6 text-[#0E5CAD] dark:text-sky-300" />
                  <h2 className="text-xl font-extrabold">المبيعات ونقطة البيع (نقدي • آجل • دفع جزئي)</h2>
                </div>
                <button
                  onClick={() => setShowReturnModal(true)}
                  className="px-4 py-2 rounded-xl bg-white/80 dark:bg-slate-800 border border-white text-xs font-extrabold text-[#0A2547] dark:text-sky-200 flex items-center gap-1.5 hover:bg-white cursor-pointer shadow-xs"
                >
                  <RotateCcw className="w-4 h-4 text-amber-600" />
                  <span>مرتجع فاتورة (يعكس النقدية وذمة العميل)</span>
                </button>
              </div>

              <div className="grid grid-cols-1 lg:grid-cols-12 gap-5">
                {/* Catalog Area (8 Cols) */}
                <div className="lg:col-span-8 rounded-[24px] p-5 bg-white/65 dark:bg-slate-800/70 border border-white/90 dark:border-sky-400/20 space-y-4">
                  <div className="relative">
                    <Search className="w-4 h-4 text-slate-400 absolute top-3.5 right-4" />
                    <input
                      type="text"
                      value={posSearch}
                      onChange={(e) => setPosSearch(e.target.value)}
                      placeholder="البحث عن منتج ..."
                      className="w-full pr-10 pl-4 py-2.5 rounded-2xl bg-white/85 dark:bg-slate-900/80 border border-white text-sm focus:outline-none focus:ring-2 focus:ring-[#0E5CAD]"
                    />
                  </div>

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
                            : 'bg-white/75 dark:bg-slate-700/70 text-[#0A2547] dark:text-slate-200 hover:bg-white'
                        }`}
                      >
                        {cat.label}
                      </button>
                    ))}
                  </div>

                  <div className="grid grid-cols-2 sm:grid-cols-4 gap-3.5 pt-1">
                    {filteredPosProducts.map((prod) => (
                      <button
                        key={prod.id}
                        onClick={() => addToCart(prod)}
                        className="rounded-2xl p-4 bg-white/80 dark:bg-slate-900/70 border border-white hover:border-[#0E5CAD] shadow-xs hover:shadow-md transition flex flex-col items-center text-center gap-2 cursor-pointer"
                      >
                        <div
                          className={`w-16 h-16 rounded-2xl bg-gradient-to-br ${prod.iconBg} flex items-center justify-center`}
                        >
                          <ShoppingCart className="w-7 h-7 text-[#0A2547] dark:text-sky-200" />
                        </div>
                        <div className="font-extrabold text-sm text-[#0A2547] dark:text-white">
                          {prod.nameAr}
                        </div>
                        <div className="text-xs font-extrabold text-[#0E5CAD] dark:text-sky-300">
                          {prod.price.toFixed(2)} ج.م
                        </div>
                      </button>
                    ))}
                  </div>
                </div>

                {/* Current Order + Payment Mode Pane (4 Cols) */}
                <div className="lg:col-span-4 rounded-[24px] p-5 bg-white/75 dark:bg-slate-800/80 border border-white/90 dark:border-sky-400/20 flex flex-col justify-between min-h-[420px]">
                  <div className="space-y-3">
                    <div className="flex items-center justify-between border-b border-slate-200/80 dark:border-slate-700 pb-3">
                      <span className="font-extrabold text-base">الطلب الحالي وطريقة السداد</span>
                      <button
                        onClick={() => setCart([])}
                        className="text-rose-600 hover:bg-rose-50 p-1.5 rounded-lg cursor-pointer"
                        title="إفراغ الطلب"
                      >
                        <Trash2 className="w-4 h-4" />
                      </button>
                    </div>

                    {/* Payment Mode Selector */}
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
                            posPaymentMode === m.mode
                              ? 'bg-[#0A2547] text-white shadow-xs'
                              : 'text-slate-600 dark:text-slate-300'
                          }`}
                        >
                          {m.label}
                        </button>
                      ))}
                    </div>

                    {posPaymentMode !== 'CASH' && (
                      <div className="p-3 rounded-xl bg-amber-50/80 dark:bg-slate-900/80 border border-amber-300/60 space-y-2 text-xs">
                        <div className="font-extrabold text-[#0A2547] dark:text-amber-300">
                          العميل المرتبط بالفاتورة الآجلة / الجزئية:
                        </div>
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

                    {cart.length === 0 ? (
                      <div className="py-10 text-center text-xs text-slate-500">
                        السلة فارغة. اختر صنفاً لإضافته للطلب.
                      </div>
                    ) : (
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
                              <span className="font-extrabold w-5 text-center">
                                {line.qty}
                              </span>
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
                    )}
                  </div>

                  <div className="space-y-2.5 pt-4 border-t border-slate-200/80 dark:border-slate-700">
                    <div className="flex items-center justify-between text-base font-extrabold">
                      <span>المجموع الصافي</span>
                      <span className="text-lg text-[#0E5CAD] dark:text-sky-300">
                        {cartTotal.toFixed(2)} ج.م
                      </span>
                    </div>
                    {posPaymentMode !== 'CASH' && (
                      <div className="flex items-center justify-between text-xs font-bold text-amber-700 dark:text-amber-300">
                        <span>المتبقي بذمة العميل:</span>
                        <span>
                          {Math.max(
                            0,
                            cartTotal - (posPaymentMode === 'PARTIAL' ? Number(posInitialPaid) || 0 : 0)
                          ).toFixed(2)}{' '}
                          ج.م
                        </span>
                      </div>
                    )}
                    <button
                      disabled={cart.length === 0}
                      onClick={completePosCheckout}
                      className="w-full py-3 rounded-2xl bg-[#0A2547] hover:bg-[#0E5CAD] disabled:opacity-40 text-white font-extrabold text-sm flex items-center justify-center gap-2 shadow-md transition cursor-pointer"
                    >
                      <CheckCircle2 className="w-4 h-4" />
                      <span>
                        {posPaymentMode === 'CASH'
                          ? 'إتمام البيع النقدي'
                          : posPaymentMode === 'CREDIT'
                          ? 'اعتماد فاتورة البيع الآجل'
                          : 'اعتماد الدفع الجزئي وقيد الباقي'}
                      </span>
                    </button>
                  </div>
                </div>
              </div>
            </div>
          )}

          {/* ============================================================== */}
          {/* 3. CUSTOMERS, CREDIT LIMITS & RECEIPT VOUCHERS (العملاء والآجل) */}
          {/* ============================================================== */}
          {activeModule === 'customers' && (
            <div className="space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div className="flex items-center gap-2.5">
                  <UserCheck className="w-6 h-6 text-[#0E5CAD] dark:text-sky-300" />
                  <h2 className="text-xl font-extrabold">
                    إدارة العملاء والائتمان وسندات القبض وكشف الحساب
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
                    triggerToast(`تم إنشاء ملف العميل (${newCust.nameAr}) بحد ائتماني 4,000 ج.م.`);
                  }}
                  className="px-4 py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold flex items-center gap-1.5 cursor-pointer"
                >
                  <Plus className="w-4 h-4" />
                  <span>إضافة عميل جديد</span>
                </button>
              </div>

              <div className="grid grid-cols-1 lg:grid-cols-12 gap-5">
                {/* Customers Directory (5 Cols) */}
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
                              : 'bg-white/85 dark:bg-slate-900/75 border-white hover:border-[#0E5CAD]'
                          }`}
                        >
                          <div>
                            <div className="font-extrabold text-sm">{c.nameAr}</div>
                            <div className={`text-xs ${isSelected ? 'text-sky-200' : 'text-slate-500'}`}>
                              {c.code} • {c.phone} • الحد: {c.creditLimit.toFixed(0)} ج.م
                            </div>
                          </div>
                          <div className="text-end">
                            <div className="text-xs opacity-75">الرصيد القائم</div>
                            <div className="font-extrabold text-sm">
                              {c.currentBalance.toFixed(2)} ج.م
                            </div>
                          </div>
                        </div>
                      );
                    })}
                  </div>
                </div>

                {/* Selected Customer Statement & Receipt Collection (7 Cols) */}
                <div className="lg:col-span-7 rounded-[24px] p-5 bg-white/75 dark:bg-slate-800/80 border border-white/90 space-y-4">
                  <div className="flex flex-wrap items-center justify-between gap-3 border-b border-slate-200/80 pb-3">
                    <div>
                      <div className="text-base font-extrabold">{selectedCustomer?.nameAr}</div>
                      <div className="text-xs text-slate-500">
                        الرصيد الحالي: {selectedCustomer?.currentBalance.toFixed(2)} ج.م | المتبقي من الحد الائتماني:{' '}
                        {Math.max(0, (selectedCustomer?.creditLimit ?? 0) - (selectedCustomer?.currentBalance ?? 0)).toFixed(2)} ج.م
                      </div>
                    </div>

                    {/* Collect Receipt Voucher Box */}
                    <div className="flex items-center gap-2">
                      <input
                        type="number"
                        value={receiptAmountInput}
                        onChange={(e) => setReceiptAmountInput(e.target.value)}
                        placeholder="المبلغ"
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

                  <div className="space-y-2">
                    <div className="text-xs font-extrabold text-slate-600 dark:text-slate-300">
                      كشف حساب العميل التفصيلي (Customer Ledger — غير قابل للحذف أو التعديل)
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
                                {e.debit > 0 ? `${e.debit.toFixed(2)}` : '—'}
                              </td>
                              <td className="py-2.5 font-extrabold text-emerald-700">
                                {e.credit > 0 ? `${e.credit.toFixed(2)}` : '—'}
                              </td>
                              <td className="py-2.5 font-extrabold">{e.balanceAfter.toFixed(2)} ج.م</td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </div>
                  </div>
                </div>
              </div>
            </div>
          )}

          {/* ============================================================== */}
          {/* 4. EMPLOYEES, ATTENDANCE, ADVANCES & PAYROLL (الموظفون والرواتب) */}
          {/* ============================================================== */}
          {activeModule === 'employees' && (
            <div className="space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div className="flex items-center gap-2.5">
                  <Briefcase className="w-6 h-6 text-[#0E5CAD] dark:text-sky-300" />
                  <h2 className="text-xl font-extrabold">
                    إدارة الموظفين والحضور والانصراف والسلفيات ومسيرات الرواتب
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
                        <span className="px-2.5 py-0.5 rounded-lg bg-[#0E5CAD]/15 text-[#0A2547] dark:text-sky-200 text-xs font-extrabold">
                          {emp.code}
                        </span>
                        <span
                          className={`px-2.5 py-0.5 rounded-lg text-xs font-bold ${
                            emp.checkedInToday
                              ? 'bg-emerald-500/15 text-emerald-700 dark:text-emerald-300'
                              : 'bg-amber-500/15 text-amber-700'
                          }`}
                        >
                          {emp.checkedInToday ? 'حاضر اليوم' : 'لم يسجل حضور'}
                        </span>
                      </div>
                      <div className="text-base font-extrabold">{emp.fullName}</div>
                      <div className="text-xs text-slate-500">{emp.jobTitle}</div>
                      <div className="pt-2 space-y-1 text-xs border-t border-slate-200/70">
                        <div className="flex justify-between">
                          <span>الراتب الأساسي:</span>
                          <span className="font-extrabold">{emp.baseSalary.toFixed(2)} ج.م</span>
                        </div>
                        <div className="flex justify-between">
                          <span>أيام الحضور بالشهر:</span>
                          <span className="font-extrabold">{emp.presentDays} يوماً</span>
                        </div>
                        <div className="flex justify-between">
                          <span>رصيد السلف القائم:</span>
                          <span className="font-extrabold text-amber-700 dark:text-amber-300">
                            {emp.advanceBalance.toFixed(2)} ج.م
                          </span>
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
                          triggerToast(`تم تسجيل حضور/انصراف الموظف ${emp.fullName} بنجاح.`);
                        }}
                        className="py-2 px-2 rounded-xl bg-slate-100 dark:bg-slate-700 hover:bg-slate-200 flex items-center justify-center gap-1 cursor-pointer"
                      >
                        <Clock className="w-3.5 h-3.5" />
                        <span>حضور</span>
                      </button>
                      <button
                        onClick={() => {
                          setEmployees((prev) =>
                            prev.map((e) =>
                              e.id === emp.id ? { ...e, advanceBalance: e.advanceBalance + 300 } : e
                            )
                          );
                          triggerToast(
                            `تم صرف سلفة نقدية (300 ج.م) للموظف ${emp.fullName} وخصمها من نقدية الوردية (EMPLOYEE_ADVANCE_OUT).`
                          );
                        }}
                        className="py-2 px-2 rounded-xl bg-amber-500/20 text-amber-900 dark:text-amber-200 hover:bg-amber-500/30 flex items-center justify-center gap-1 cursor-pointer"
                      >
                        <CreditCard className="w-3.5 h-3.5" />
                        <span>سلفة +300</span>
                      </button>
                      <button
                        onClick={() => {
                          const netPaid = Math.max(0, emp.baseSalary - emp.advanceBalance);
                          const deducted = emp.advanceBalance;
                          setEmployees((prev) =>
                            prev.map((e) => (e.id === emp.id ? { ...e, advanceBalance: 0 } : e))
                          );
                          triggerToast(
                            `تم صرف صافي راتب ${emp.fullName}: ${netPaid.toFixed(2)} ج.م بعد استقطاع سلف بقيمة ${deducted.toFixed(2)} ج.م.`
                          );
                        }}
                        className="py-2 px-2 rounded-xl bg-[#0A2547] text-white hover:bg-[#0E5CAD] flex items-center justify-center gap-1 cursor-pointer"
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
          {/* 5. RAWAJ WAREHOUSES & INVENTORY SCREEN (المخازن) */}
          {/* ============================================================== */}
          {activeModule === 'inventory' && (
            <div className="space-y-4">
              <div className="flex items-center justify-between">
                <div className="flex items-center gap-2.5">
                  <Warehouse className="w-6 h-6 text-[#0E5CAD] dark:text-sky-300" />
                  <h2 className="text-xl font-extrabold">المخازن وإدارة الأرصدة</h2>
                </div>
              </div>

              <div className="grid grid-cols-1 lg:grid-cols-12 gap-5">
                <div className="lg:col-span-3 rounded-[24px] p-4 bg-white/65 dark:bg-slate-800/70 border border-white/90 dark:border-sky-400/20 space-y-2.5">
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
                          : 'bg-white/75 dark:bg-slate-700/60 text-[#0A2547] dark:text-slate-200 hover:bg-white'
                      }`}
                    >
                      {cat.label}
                    </button>
                  ))}
                </div>

                <div className="lg:col-span-9 rounded-[24px] p-5 bg-white/65 dark:bg-slate-800/70 border border-white/90 dark:border-sky-400/20 space-y-4">
                  <div className="relative">
                    <Search className="w-4 h-4 text-slate-400 absolute top-3.5 right-4" />
                    <input
                      type="text"
                      value={invSearch}
                      onChange={(e) => setInvSearch(e.target.value)}
                      placeholder="البحث في المخزون ..."
                      className="w-full pr-10 pl-4 py-2.5 rounded-2xl bg-white/85 dark:bg-slate-900/80 border border-white text-sm focus:outline-none"
                    />
                  </div>

                  <div className="space-y-2.5">
                    {filteredStock.map((item) => (
                      <div
                        key={item.id}
                        className="flex items-center justify-between px-5 py-3.5 rounded-2xl bg-white/85 dark:bg-slate-900/75 border border-white shadow-xs"
                      >
                        <div className="flex items-center gap-3">
                          <ChevronLeft className="w-5 h-5 text-[#0E5CAD]" />
                          <div>
                            <div className="font-extrabold text-base text-[#0A2547] dark:text-white">
                              {item.nameAr}
                            </div>
                            <div className="text-xs text-slate-500">
                              {item.warehouseAr}
                            </div>
                          </div>
                        </div>
                        <span className="px-4 py-1.5 rounded-xl bg-[#0E5CAD]/12 dark:bg-sky-400/20 text-[#0A2547] dark:text-sky-200 font-extrabold text-sm">
                          {item.qty} {item.unitAr}
                        </span>
                      </div>
                    ))}
                  </div>
                </div>
              </div>
            </div>
          )}

          {/* ============================================================== */}
          {/* 6. RAWAJ RESTAURANT & CAFE SCREEN (المطاعم والكافيهات) */}
          {/* ============================================================== */}
          {activeModule === 'restaurant' && (
            <div className="space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div className="flex items-center gap-2.5">
                  <ChefHat className="w-6 h-6 text-[#0E5CAD] dark:text-sky-300" />
                  <h2 className="text-xl font-extrabold">المطاعم والكافيهات</h2>
                </div>

                <div className="flex items-center gap-2">
                  {[
                    { id: 'tables', label: 'الطاولات' },
                    { id: 'orders', label: 'الطلبات' },
                    { id: 'kitchen', label: 'المطبخ' },
                    { id: 'recipes', label: 'الوصفات (BOM)' },
                  ].map((t) => (
                    <button
                      key={t.id}
                      onClick={() => setRestTab(t.id as typeof restTab)}
                      className={`px-5 py-2 rounded-xl text-xs font-extrabold transition cursor-pointer ${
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

              <div className="grid grid-cols-1 lg:grid-cols-12 gap-5 items-stretch">
                <div className="lg:col-span-9 rounded-[24px] p-5 bg-white/65 dark:bg-slate-800/70 border border-white/90 dark:border-sky-400/20">
                  {restTab === 'tables' && (
                    <div className="space-y-4">
                      <div className="flex flex-wrap items-center justify-between gap-2">
                        <span className="text-xs font-bold text-slate-600 dark:text-slate-300">
                          {transferSourceTable !== null
                            ? `اختر الطاولة المتاحة لنقل طلب طاولة ${transferSourceTable} إليها...`
                            : 'اضغط على أي طاولة لتغيير حالتها أو فتح طلب جديد'}
                        </span>
                        <button
                          onClick={() => {
                            const occupied = tables.find((x) => x.status === 'OCCUPIED');
                            if (occupied) {
                              setTransferSourceTable(occupied.number);
                            }
                          }}
                          className="px-3.5 py-1.5 rounded-xl bg-white dark:bg-slate-700 text-xs font-extrabold text-[#0A2547] dark:text-sky-200 flex items-center gap-1.5 border border-slate-200 cursor-pointer"
                        >
                          <ArrowLeftRight className="w-3.5 h-3.5" />
                          <span>نقل طاولة مشغولة</span>
                        </button>
                      </div>

                      <div className="grid grid-cols-2 sm:grid-cols-3 gap-4">
                        {tables.map((t) => {
                          const isOccupied = t.status === 'OCCUPIED';
                          const isReserved = t.status === 'RESERVED';
                          const cardStyle = isOccupied
                            ? 'bg-gradient-to-br from-[#6BA6E8]/80 to-[#4B89DA]/85 text-[#0A2547] border-sky-400'
                            : isReserved
                            ? 'bg-gradient-to-br from-[#F2C47E]/85 to-[#E2A952]/85 text-[#543407] border-amber-400'
                            : 'bg-white/90 dark:bg-slate-900/80 text-[#0A2547] dark:text-white border-white';

                          return (
                            <button
                              key={t.id}
                              onClick={() => handleTableClick(t)}
                              className={`rounded-[22px] p-5 border shadow-sm hover:scale-[1.02] transition flex flex-col items-center justify-center gap-2 cursor-pointer ${cardStyle}`}
                            >
                              <Utensils className="w-7 h-7 opacity-85" />
                              <div className="text-base font-extrabold">{t.nameAr}</div>
                              <div className="text-xs font-bold">
                                {isOccupied
                                  ? `مشغولة (${t.orderTotal?.toFixed(0) ?? 95} ج.م)`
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

                  {restTab === 'recipes' && (
                    <div className="space-y-3">
                      <div className="flex items-center justify-between">
                        <h3 className="font-extrabold text-base flex items-center gap-2">
                          <BookOpen className="w-5 h-5 text-[#0E5CAD]" />
                          <span>محرر وصفات الأصناف (BOM) وتكلفة الأغذية</span>
                        </h3>
                        <button
                          onClick={() =>
                            triggerToast('تم حفظ الوصفة المعيارية وربط خصم المكونات تلقائياً عند الإرسال للمطبخ.')
                          }
                          className="px-4 py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold cursor-pointer"
                        >
                          + إضافة / تحديث وصفة (BOM)
                        </button>
                      </div>
                      <div className="p-4 rounded-2xl bg-white/80 dark:bg-slate-900/70 space-y-2 text-xs">
                        <div className="font-extrabold text-sm">
                          قهوة مختصة لاتيه — تكلفة الوصفة: 6.40 ج.م (25.6% Food Cost)
                        </div>
                        <div>• بن كولومبي محمص: 0.018 كجم (نسبة هدر معياري 5%)</div>
                        <div>• حليب طازج كامل الدسم: 0.220 لتر</div>
                      </div>
                    </div>
                  )}

                  {(restTab === 'orders' || restTab === 'kitchen') && (
                    <div className="py-8 text-center space-y-2">
                      <div className="font-extrabold text-base">
                        {restTab === 'kitchen'
                          ? 'شاشة تحضير المطبخ اللحظية (KDS)'
                          : 'إدارة الطلبات المفتوحة وتقسيم الفاتورة (Split Bill)'}
                      </div>
                      <p className="text-xs text-slate-600 dark:text-slate-300">
                        يتم خصم مكونات الوصفة مرة واحدة فقط بمعرف عدم تكرار (Idempotency Key) عند إرسال الطلب للمطبخ.
                      </p>
                    </div>
                  )}
                </div>

                <div className="lg:col-span-3 rounded-[24px] bg-gradient-to-b from-[#3A6EA5]/90 to-[#0A2547] text-white p-6 flex flex-col items-center justify-center text-center gap-3 shadow-md">
                  <div className="w-16 h-16 rounded-full bg-white/15 flex items-center justify-center">
                    <Utensils className="w-8 h-8 text-white" />
                  </div>
                  <div className="text-lg font-extrabold leading-relaxed">
                    إدارة مطعمك
                    <br />
                    بسهولة واحترافية
                  </div>
                </div>
              </div>
            </div>
          )}

          {/* ============================================================== */}
          {/* 7. EXPANDED REPORTS SUITE (14 Reports incl. Customers & HR) */}
          {/* ============================================================== */}
          {activeModule === 'reports' && (
            <div className="rounded-[24px] p-6 bg-white/75 dark:bg-slate-800/80 border border-white space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <h2 className="text-xl font-extrabold">
                  منظومة التقارير المالية والتشغيلية الشاملة (14 تقريراً — Schema v11)
                </h2>
                <div className="flex items-center gap-2">
                  {[
                    { id: 'profit', label: 'مجمل الربح والمبيعات (1-12)' },
                    { id: 'customers', label: 'العملاء والذمم الآجلة (13)' },
                    { id: 'employees', label: 'الموظفون والرواتب والسلف (14)' },
                  ].map((t) => (
                    <button
                      key={t.id}
                      onClick={() => setReportTab(t.id as typeof reportTab)}
                      className={`px-4 py-2 rounded-xl text-xs font-extrabold cursor-pointer ${
                        reportTab === t.id
                          ? 'bg-[#0A2547] text-white'
                          : 'bg-white dark:bg-slate-700 text-[#0A2547] dark:text-slate-200'
                      }`}
                    >
                      {t.label}
                    </button>
                  ))}
                </div>
              </div>

              {reportTab === 'profit' && (
                <div className="grid grid-cols-1 md:grid-cols-3 gap-4 text-xs">
                  <div className="p-4 rounded-2xl bg-white/90 dark:bg-slate-900/70 border border-slate-200/70 space-y-1">
                    <div className="text-slate-500">صافي المبيعات (شامل النقدي والآجل)</div>
                    <div className="text-xl font-extrabold text-[#0A2547] dark:text-white">125,750.00 ج.م</div>
                    <div className="text-emerald-600 font-bold">مطابق 100% مع دفاتر اليومية</div>
                  </div>
                  <div className="p-4 rounded-2xl bg-white/90 dark:bg-slate-900/70 border border-slate-200/70 space-y-1">
                    <div className="text-slate-500">إجمالي ذمم العملاء القائمة حالياً</div>
                    <div className="text-xl font-extrabold text-amber-600">
                      {customers.reduce((s, c) => s + c.currentBalance, 0).toFixed(2)} ج.م
                    </div>
                    <div>عدد العملاء المديونين: {customers.filter((c) => c.currentBalance > 0).length}</div>
                  </div>
                  <div className="p-4 rounded-2xl bg-white/90 dark:bg-slate-900/70 border border-slate-200/70 space-y-1">
                    <div className="text-slate-500">إجمالي أرصدة سلف الموظفين القائمة</div>
                    <div className="text-xl font-extrabold text-[#0E5CAD]">
                      {employees.reduce((s, e) => s + e.advanceBalance, 0).toFixed(2)} ج.م
                    </div>
                    <div>عدد الموظفين النشطين: {employees.length}</div>
                  </div>
                </div>
              )}

              {reportTab === 'customers' && (
                <div className="space-y-2 text-xs">
                  <div className="font-extrabold text-sm">
                    تقرير رقم 13: كشف أرصدة العملاء والبيع الآجل وسندات القبض المحصلة
                  </div>
                  <table className="w-full text-right">
                    <thead>
                      <tr className="border-b border-slate-200 text-slate-500">
                        <th className="py-2">الكود</th>
                        <th className="py-2">اسم العميل</th>
                        <th className="py-2">الحد الائتماني</th>
                        <th className="py-2">الرصيد القائم</th>
                        <th className="py-2">الحالة</th>
                      </tr>
                    </thead>
                    <tbody>
                      {customers.map((c) => (
                        <tr key={c.id} className="border-b border-slate-100">
                          <td className="py-2 font-mono">{c.code}</td>
                          <td className="py-2 font-bold">{c.nameAr}</td>
                          <td className="py-2">{c.creditLimit.toFixed(2)} ج.م</td>
                          <td className="py-2 font-extrabold">{c.currentBalance.toFixed(2)} ج.م</td>
                          <td className="py-2 text-emerald-700 font-bold">ضمن الحد المسموح</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}

              {reportTab === 'employees' && (
                <div className="space-y-2 text-xs">
                  <div className="font-extrabold text-sm">
                    تقرير رقم 14: مسير الرواتب والحضور والسلفيات القائمة
                  </div>
                  <table className="w-full text-right">
                    <thead>
                      <tr className="border-b border-slate-200 text-slate-500">
                        <th className="py-2">الكود</th>
                        <th className="py-2">الموظف</th>
                        <th className="py-2">المسمى الوظيفي</th>
                        <th className="py-2">الراتب الأساسي</th>
                        <th className="py-2">أيام الحضور</th>
                        <th className="py-2">رصيد السلفة القائم</th>
                      </tr>
                    </thead>
                    <tbody>
                      {employees.map((e) => (
                        <tr key={e.id} className="border-b border-slate-100">
                          <td className="py-2 font-mono">{e.code}</td>
                          <td className="py-2 font-bold">{e.fullName}</td>
                          <td className="py-2">{e.jobTitle}</td>
                          <td className="py-2 font-bold">{e.baseSalary.toFixed(2)} ج.م</td>
                          <td className="py-2">{e.presentDays} يوم</td>
                          <td className="py-2 font-extrabold text-amber-700">{e.advanceBalance.toFixed(2)} ج.م</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </div>
          )}

          {/* Other Modules Summary View */}
          {['accounting', 'companies', 'branches'].includes(activeModule) && (
            <div className="rounded-[24px] p-6 bg-white/75 dark:bg-slate-800/80 border border-white space-y-4">
              <div className="flex items-center justify-between">
                <h2 className="text-xl font-extrabold">
                  {activeModule === 'accounting' && 'الحسابات والخزينة والورديات والموردون'}
                  {activeModule === 'companies' && 'إدارة الشركات والعزل المالي الكامل'}
                  {activeModule === 'branches' && 'إدارة الفروع والمستودعات'}
                </h2>
                <button
                  onClick={() => setActiveModule('dashboard')}
                  className="px-4 py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold cursor-pointer"
                >
                  العودة للوحة رَواج الرئيسية
                </button>
              </div>
              <p className="text-sm text-slate-600 dark:text-slate-300 leading-relaxed">
                تم ربط هذه الوحدة بالكامل مع قاعدة بيانات Drift / SQLite (Unified Schema v11) ومستودعات Clean Architecture وحراس الصلاحيات (RBAC) مع دعم حركات الخزينة لسندات قبض العملاء وسلف ورواتب الموظفين.
              </p>
            </div>
          )}
        </div>

        {/* Bottom Floating Glass Dock */}
        <div className="py-3 px-4 flex justify-center">
          <nav className="px-8 py-2.5 rounded-full bg-white/75 dark:bg-slate-800/85 backdrop-blur-xl border border-white dark:border-sky-400/25 shadow-[0_10px_30px_rgba(10,37,71,0.16)] flex items-center gap-6">
            {[
              { id: 'dashboard' as ActiveModule, icon: Home, label: 'الرئيسية' },
              { id: 'pos' as ActiveModule, icon: ShoppingCart, label: 'المبيعات' },
              { id: 'customers' as ActiveModule, icon: UserCheck, label: 'العملاء والآجل' },
              { id: 'employees' as ActiveModule, icon: Briefcase, label: 'الموظفون والرواتب' },
              { id: 'reports' as ActiveModule, icon: FileText, label: 'التقارير' },
            ].map((item) => {
              const IconComp = item.icon;
              const isSelected = activeModule === item.id;
              return (
                <button
                  key={item.id}
                  onClick={() => setActiveModule(item.id)}
                  title={item.label}
                  className={`w-11 h-11 rounded-full flex items-center justify-center transition-all cursor-pointer ${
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
      </div>

      {/* Item-Level Partial Return Modal */}
      {showReturnModal && (
        <div className="fixed inset-0 z-50 bg-black/40 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white dark:bg-slate-900 rounded-3xl max-w-md w-full p-6 space-y-4 border border-white shadow-2xl">
            <h3 className="text-lg font-extrabold text-[#0A2547] dark:text-white">
              إصدار مرتجع مبيعات (نقدي / آجل / دفع جزئي)
            </h3>
            <p className="text-xs text-slate-500">
              يُعيد المرتجع الكميات للمخزون، ويُخفض ذمة العميل الآجلة أولاً ثم يرد الفائض نقداً من الوردية:
            </p>
            <div className="space-y-2.5">
              {[
                { id: 'p4', name: 'قهوة مختصة (المتاح: 2)', max: 2 },
                { id: 'p3', name: 'عصير برتقال (المتاح: 2)', max: 2 },
              ].map((line) => {
                const qty = returnQuantities[line.id] ?? 0;
                return (
                  <div
                    key={line.id}
                    className="flex items-center justify-between p-3 rounded-xl bg-slate-100 dark:bg-slate-800 text-sm"
                  >
                    <span className="font-bold">{line.name}</span>
                    <div className="flex items-center gap-2">
                      <button
                        onClick={() =>
                          setReturnQuantities((p) => ({
                            ...p,
                            [line.id]: Math.max(0, (p[line.id] ?? 0) - 1),
                          }))
                        }
                        className="px-2 py-0.5 rounded bg-white dark:bg-slate-700 font-bold cursor-pointer"
                      >
                        -
                      </button>
                      <span className="font-extrabold w-5 text-center">{qty}</span>
                      <button
                        onClick={() =>
                          setReturnQuantities((p) => ({
                            ...p,
                            [line.id]: Math.min(line.max, (p[line.id] ?? 0) + 1),
                          }))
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
            <div className="flex justify-end gap-2 pt-2">
              <button
                onClick={() => setShowReturnModal(false)}
                className="px-4 py-2 rounded-xl text-xs font-bold text-slate-600 cursor-pointer"
              >
                إلغاء
              </button>
              <button
                onClick={() => {
                  setShowReturnModal(false);
                  triggerToast('تم اعتماد المرتجع وتحديث المخزون وكشف حساب العميل والوردية بنجاح.');
                }}
                className="px-5 py-2 rounded-xl bg-[#0A2547] text-white text-xs font-extrabold cursor-pointer"
              >
                تأكيد المرتجع
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
