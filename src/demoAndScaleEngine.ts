export type ScaleConnectionType =
  | 'USB_SERIAL_COM'
  | 'RS232_SERIAL'
  | 'TCP_IP_SOCKET'
  | 'BLUETOOTH_SPP'
  | 'EAN13_WEIGHT_BARCODE'
  | 'MOCK_SIMULATION';

export type ScaleProtocolType =
  | 'MT_SICS'
  | 'CAS_AD_PD2'
  | 'DIBAL_GENERIC_ASCII'
  | 'EAN13_BARCODE';

export type ScaleUnit = 'KG' | 'GRM';

export type ScaleReadingStatus =
  | 'STABLE'
  | 'UNSTABLE'
  | 'ZERO'
  | 'NEGATIVE'
  | 'OVERLOAD'
  | 'DISCONNECTED'
  | 'MALFORMED'
  | 'STALE';

export type WeightSourceType =
  | 'ELECTRONIC_SCALE'
  | 'EAN13_WEIGHT_BARCODE'
  | 'MANUAL_AUTHORIZED';

export type BranchScopeMode = 'ALL_BRANCHES' | 'MAIN_BRANCH' | 'SPECIFIC_BRANCH';

export type TransferLifecycleStatus =
  | 'DRAFT'
  | 'APPROVED'
  | 'DISPATCHED'
  | 'RECEIVED'
  | 'PARTIALLY_RECEIVED'
  | 'CANCELLED';

export interface ScaleSettings {
  isEnabled: boolean;
  connectionType: ScaleConnectionType;
  protocol: ScaleProtocolType;
  serialPortName: string;
  baudRate: number;
  tcpHost: string;
  tcpPort: number;
  bluetoothMac: string;
  defaultUnit: ScaleUnit;
  autoPopulateWeightInPos: boolean;
  requireStableReadingForSale: boolean;
  allowAuthorizedManualWeightEntry: boolean;
}

export interface ScaleReading {
  readingId: string;
  rawFrame: string;
  weightInGrams: number;
  weightKgScaled: number; // 10,000 = 1.0000 kg
  weightKg: number;
  displayUnit: ScaleUnit;
  status: ScaleReadingStatus;
  statusLabelAr: string;
  isStable: boolean;
  isMockHardware: boolean;
  capturedAtEpochMs: number;
  tareWeightGrams: number;
  protocolUsed: ScaleProtocolType;
  errorMessageAr?: string;
}

export interface DemoBranchRecord {
  id: string;
  companyId: string;
  code: string;
  nameAr: string;
  cityAr: string;
  warehouseId: string;
  warehouseAr: string;
  isMainBranch: boolean;
  syncStatus: 'SYNCED' | 'PENDING' | 'OFFLINE_QUEUED';
  lastSyncAt: string;
  pendingOutboxCount: number;
}

export interface DemoSalesInvoiceRecord {
  id: string;
  invoiceNumber: string;
  companyId: string;
  branchId: string;
  branchNameAr: string;
  customerId: string;
  customerNameAr: string;
  dateStr: string;
  paymentType: 'CASH' | 'CREDIT' | 'MIXED';
  paymentStatus: 'PAID' | 'UNPAID' | 'PARTIAL';
  subtotalMinor: number;
  taxMinor: number;
  totalMinor: number;
  paidMinor: number;
  remainingMinor: number;
  costMinor: number;
  profitMinor: number;
  hasWeighedItem: boolean;
  weightSource?: WeightSourceType;
  isDemoData: boolean;
}

export interface DemoPurchaseInvoiceRecord {
  id: string;
  invoiceNumber: string;
  companyId: string;
  branchId: string;
  supplierId: string;
  supplierNameAr: string;
  dateStr: string;
  totalMinor: number;
  paidMinor: number;
  remainingMinor: number;
  isDemoData: boolean;
}

export interface InterBranchTransferRecord {
  id: string;
  transferNumber: string;
  companyId: string;
  fromBranchId: string;
  fromBranchAr: string;
  fromWarehouseAr: string;
  toBranchId: string;
  toBranchAr: string;
  toWarehouseAr: string;
  productId: string;
  productNameAr: string;
  requestedQty: number;
  dispatchedQty: number;
  receivedQty: number;
  discrepancyQty: number;
  unitAr: string;
  status: TransferLifecycleStatus;
  createdAt: string;
  approvedBy?: string;
  notesAr: string;
}

export const QUANTITY_SCALE_FACTOR = 10000;

/**
 * Exact fixed-point integer calculation for weight-based POS lines.
 * Example:
 * - Price per kg = 40.00 (4000 minor units)
 * - Scale weight = 2.450 kg (24500 scaled units)
 * - Line total = Math.floor((24500 * 4000 + 5000) / 10000) = 9800 minor units (98.00)
 */
export function calculateFixedPointWeightTotalMinor(
  weightKgScaled: number,
  unitPricePerKgMinor: number
): number {
  if (weightKgScaled <= 0 || unitPricePerKgMinor < 0) return 0;
  const rawProduct = weightKgScaled * unitPricePerKgMinor;
  const halfScale = Math.floor(QUANTITY_SCALE_FACTOR / 2);
  return Math.floor((rawProduct + halfScale) / QUANTITY_SCALE_FACTOR);
}

export function computeEan13CheckDigit(first12Digits: string): number {
  let sum = 0;
  for (let i = 0; i < 12; i++) {
    const d = Number(first12Digits[i]);
    sum += i % 2 === 0 ? d : d * 3;
  }
  return (10 - (sum % 10)) % 10;
}

/**
 * Parses an EAN-13 weight-embedded barcode (Prefix 20..29, 5-digit PLU, 5-digit weight in grams, 1 check digit).
 */
export function parseEan13WeightBarcode(barcode: string): {
  prefix: string;
  pluCode: string;
  weightInGrams: number;
  weightKgScaled: number;
  isValidChecksum: boolean;
} | null {
  const clean = barcode.trim();
  if (!/^\d{13}$/.test(clean)) return null;
  const prefixNum = Number(clean.slice(0, 2));
  if (prefixNum < 20 || prefixNum > 29) return null;
  const pluCode = clean.slice(2, 7);
  const weightInGrams = Number(clean.slice(7, 12));
  const expectedCheck = computeEan13CheckDigit(clean.slice(0, 12));
  const actualCheck = Number(clean[12]);
  return {
    prefix: clean.slice(0, 2),
    pluCode,
    weightInGrams,
    weightKgScaled: weightInGrams * 10,
    isValidChecksum: expectedCheck === actualCheck,
  };
}

/**
 * Parses a raw ASCII frame from Mettler Toledo MT-SICS, CAS AD/PD-II, Dibal Generic ASCII, or EAN-13 Barcode.
 */
export function parseScaleAsciiFrame(params: {
  rawFrame: string;
  protocol: ScaleProtocolType;
  tareWeightGrams?: number;
  isMockHardware?: boolean;
  timestampMs?: number;
}): ScaleReading {
  const {
    rawFrame,
    protocol,
    tareWeightGrams = 0,
    isMockHardware = true,
    timestampMs = Date.now(),
  } = params;

  const cleaned = rawFrame.replace(/[\r\n\x02\x03]/g, '').trim();
  const readingId = `scale-rd-${timestampMs}-${Math.abs(
    cleaned.split('').reduce((a, c) => (a * 31 + c.charCodeAt(0)) | 0, 7)
  )}`;

  if (!cleaned) {
    return {
      readingId,
      rawFrame,
      weightInGrams: 0,
      weightKgScaled: 0,
      weightKg: 0,
      displayUnit: 'KG',
      status: 'MALFORMED',
      statusLabelAr: 'إطار بيانات فارغ من الميزان',
      isStable: false,
      isMockHardware,
      capturedAtEpochMs: timestampMs,
      tareWeightGrams,
      protocolUsed: protocol,
      errorMessageAr: 'إطار بيانات فارغ أو غير صالح من الميزان.',
    };
  }

  const upper = cleaned.toUpperCase();
  if (
    upper.startsWith('OL') ||
    upper.startsWith('S +') ||
    upper.includes('OVERLOAD') ||
    upper.includes('OVER')
  ) {
    return {
      readingId,
      rawFrame,
      weightInGrams: 0,
      weightKgScaled: 0,
      weightKg: 0,
      displayUnit: 'KG',
      status: 'OVERLOAD',
      statusLabelAr: 'تجاوز الحد الأقصى للميزان (Overload)',
      isStable: false,
      isMockHardware,
      capturedAtEpochMs: timestampMs,
      tareWeightGrams,
      protocolUsed: protocol,
      errorMessageAr: 'وزن زائد يتجاوز السعة القصوى للميزان (Overload).',
    };
  }

  if (protocol === 'EAN13_BARCODE') {
    const parsedBc = parseEan13WeightBarcode(cleaned);
    if (!parsedBc || !parsedBc.isValidChecksum || parsedBc.weightInGrams <= 0) {
      return {
        readingId,
        rawFrame,
        weightInGrams: 0,
        weightKgScaled: 0,
        weightKg: 0,
        displayUnit: 'KG',
        status: 'MALFORMED',
        statusLabelAr: 'باركود ميزان EAN-13 غير صالح',
        isStable: false,
        isMockHardware,
        capturedAtEpochMs: timestampMs,
        tareWeightGrams,
        protocolUsed: protocol,
        errorMessageAr: 'باركود الميزان المضمن بالوزن غير صالح أو رقم التحقق خاطئ.',
      };
    }
    const netGrams = parsedBc.weightInGrams - tareWeightGrams;
    const netKgScaled = netGrams * 10;
    return {
      readingId,
      rawFrame,
      weightInGrams: netGrams,
      weightKgScaled: netKgScaled,
      weightKg: netKgScaled / QUANTITY_SCALE_FACTOR,
      displayUnit: 'KG',
      status: 'STABLE',
      statusLabelAr: 'قراءة باركود ميزان مستقرة وصالحة للبيع',
      isStable: true,
      isMockHardware,
      capturedAtEpochMs: timestampMs,
      tareWeightGrams,
      protocolUsed: protocol,
    };
  }

  let isStableFlag = true;
  let numericStr = '';
  let unitCode: ScaleUnit = 'KG';

  // 1. CAS AD / PD-II: ST,GS,+  2.450kg or US,GS,+  1.320kg
  const casMatch = cleaned.match(
    /^(ST|US)\s*,\s*(?:GS|NT|TR)\s*,\s*([+-]?)\s*(\d+(?:\.\d+)?)\s*(KG|G|GM|GRM)?$/i
  );
  // 2. Mettler Toledo MT-SICS: S S     2.450 kg or S D     1.120 kg
  const mtMatch = cleaned.match(
    /^S\s+([SD])\s+([+-]?\d+(?:\.\d+)?)\s*(KG|G|GM|GRM)?$/i
  );
  // 3. Generic / Dibal ASCII: 02.450 KG S or 750 G S or 1.250 KG U
  const genMatch = cleaned.match(
    /([+-]?\s*\d+(?:\.\d+)?)\s*(KG|G|GM|GRM)?(?:\s+([SU]))?$/i
  );

  if (casMatch) {
    isStableFlag = casMatch[1].toUpperCase() === 'ST';
    numericStr = `${casMatch[2] || '+'}${casMatch[3]}`;
    const u = (casMatch[4] || 'KG').toUpperCase();
    unitCode = u.startsWith('G') ? 'GRM' : 'KG';
  } else if (mtMatch) {
    isStableFlag = mtMatch[1].toUpperCase() === 'S';
    numericStr = mtMatch[2];
    const u = (mtMatch[3] || 'KG').toUpperCase();
    unitCode = u.startsWith('G') ? 'GRM' : 'KG';
  } else if (genMatch) {
    const trailing = genMatch[3]?.toUpperCase();
    isStableFlag =
      !upper.includes('US') &&
      !upper.includes('MOTION') &&
      (!trailing || trailing === 'S');
    numericStr = genMatch[1].replace(/\s+/g, '');
    const u = (genMatch[2] || 'KG').toUpperCase();
    unitCode = u.startsWith('G') ? 'GRM' : 'KG';
  } else {
    return {
      readingId,
      rawFrame,
      weightInGrams: 0,
      weightKgScaled: 0,
      weightKg: 0,
      displayUnit: 'KG',
      status: 'MALFORMED',
      statusLabelAr: 'بيانات غير مفهومة من الميزان',
      isStable: false,
      isMockHardware,
      capturedAtEpochMs: timestampMs,
      tareWeightGrams,
      protocolUsed: protocol,
      errorMessageAr: `تعذر تفسير إطار الميزان الخام: ${cleaned}`,
    };
  }

  const parsedVal = Number(numericStr);
  if (Number.isNaN(parsedVal)) {
    return {
      readingId,
      rawFrame,
      weightInGrams: 0,
      weightKgScaled: 0,
      weightKg: 0,
      displayUnit: unitCode,
      status: 'MALFORMED',
      statusLabelAr: 'قيمة رقمية تالفة',
      isStable: false,
      isMockHardware,
      capturedAtEpochMs: timestampMs,
      tareWeightGrams,
      protocolUsed: protocol,
      errorMessageAr: 'قيمة الوزن المستلمة من الميزان ليست رقماً صالحاً.',
    };
  }

  const grossGrams =
    unitCode === 'GRM' ? Math.round(parsedVal) : Math.round(parsedVal * 1000);
  const netGrams = grossGrams - tareWeightGrams;
  const netKgScaled = netGrams * 10;
  const netKg = netKgScaled / QUANTITY_SCALE_FACTOR;

  if (netGrams < 0) {
    return {
      readingId,
      rawFrame,
      weightInGrams: netGrams,
      weightKgScaled: netKgScaled,
      weightKg: netKg,
      displayUnit: unitCode,
      status: 'NEGATIVE',
      statusLabelAr: 'وزن سالب (تحت الصفر — يلزم التصفير Zero)',
      isStable: false,
      isMockHardware,
      capturedAtEpochMs: timestampMs,
      tareWeightGrams,
      protocolUsed: protocol,
      errorMessageAr: `قراءة وزن سالبة (${netKg.toFixed(3)} kg) — يرجى الضغط على زر تصفير الميزان (Zero).`,
    };
  }

  if (netGrams === 0) {
    return {
      readingId,
      rawFrame,
      weightInGrams: 0,
      weightKgScaled: 0,
      weightKg: 0,
      displayUnit: unitCode,
      status: 'ZERO',
      statusLabelAr: 'الوزن صفر — ضع الصنف على كفة الميزان',
      isStable: isStableFlag,
      isMockHardware,
      capturedAtEpochMs: timestampMs,
      tareWeightGrams,
      protocolUsed: protocol,
      errorMessageAr: 'الوزن الحالي على الميزان يساوي صفراً.',
    };
  }

  if (!isStableFlag) {
    return {
      readingId,
      rawFrame,
      weightInGrams: netGrams,
      weightKgScaled: netKgScaled,
      weightKg: netKg,
      displayUnit: unitCode,
      status: 'UNSTABLE',
      statusLabelAr: 'القراءة غير مستقرة (المؤشر يتحرك)',
      isStable: false,
      isMockHardware,
      capturedAtEpochMs: timestampMs,
      tareWeightGrams,
      protocolUsed: protocol,
      errorMessageAr: 'قراءة الميزان غير مستقرة بعد — انتظر ثبات الوزن قبل الإضافة للسلة.',
    };
  }

  return {
    readingId,
    rawFrame,
    weightInGrams: netGrams,
    weightKgScaled: netKgScaled,
    weightKg: netKg,
    displayUnit: unitCode,
    status: 'STABLE',
    statusLabelAr: 'قراءة مستقرة وصالحة للبيع ✓',
    isStable: true,
    isMockHardware,
    capturedAtEpochMs: timestampMs,
    tareWeightGrams,
    protocolUsed: protocol,
  };
}

export const DEMO_COMPANY_ID = 'demo-comp-rawaj-01';

export const DEMO_CATEGORIES_16 = [
  { id: 'cat-01', code: 'CAT-01', nameAr: '1. الحبوب والأرز والبقوليات (موزون)' },
  { id: 'cat-02', code: 'CAT-02', nameAr: '2. اللحوم والدواجن الطازجة (موزون)' },
  { id: 'cat-03', code: 'CAT-03', nameAr: '3. الأجبان والألبان والزيتون (موزون)' },
  { id: 'cat-04', code: 'CAT-04', nameAr: '4. القهوة العربية والمكسرات والتمور (موزون)' },
  { id: 'cat-05', code: 'CAT-05', nameAr: '5. البهارات والتوابل والعطارة (موزون)' },
  { id: 'cat-06', code: 'CAT-06', nameAr: '6. الخضروات والفواكه الطازجة (موزون)' },
  { id: 'cat-07', code: 'CAT-07', nameAr: '7. المأكولات البحرية والأسماك (موزون)' },
  { id: 'cat-08', code: 'CAT-08', nameAr: '8. الحلويات الشرقية والمخبوزات (موزون)' },
  { id: 'cat-09', code: 'CAT-09', nameAr: '9. الزيوت والسمن والمواد الغذائية' },
  { id: 'cat-10', code: 'CAT-10', nameAr: '10. المشروبات والعصائر والمياه' },
  { id: 'cat-11', code: 'CAT-11', nameAr: '11. المعلبات والصلصات والأغذية المحفوظة' },
  { id: 'cat-12', code: 'CAT-12', nameAr: '12. الشاي والقهوة المختصة ومستلزمات الكافيه' },
  { id: 'cat-13', code: 'CAT-13', nameAr: '13. وجبات المطعم والمشويات الساخنة' },
  { id: 'cat-14', code: 'CAT-14', nameAr: '14. المنظفات والعناية المنزلية' },
  { id: 'cat-15', code: 'CAT-15', nameAr: '15. الورقيات ومستلزمات التغليف' },
  { id: 'cat-16', code: 'CAT-16', nameAr: '16. العناية الشخصية ومستلزمات الأسرة' },
];

export const DEMO_UNITS_7 = [
  { id: 'uom-pcs', code: 'PCS', nameAr: 'قطعة (Piece)', isDecimal: false },
  { id: 'uom-box', code: 'BOX', nameAr: 'علبة / عبوة (Box)', isDecimal: false },
  { id: 'uom-ctn', code: 'CTN', nameAr: 'كرتون جملة (Carton)', isDecimal: false },
  { id: 'uom-kg', code: 'KG', nameAr: 'كيلوجرام ميزان (Kilogram)', isDecimal: true },
  { id: 'uom-grm', code: 'GRM', nameAr: 'جرام ميزان (Gram)', isDecimal: true },
  { id: 'uom-ltr', code: 'LTR', nameAr: 'لتر سائل (Liter)', isDecimal: true },
  { id: 'uom-ml', code: 'ML', nameAr: 'ملليلتر (Milliliter)', isDecimal: false },
];

export const DEMO_BRANCHES_5: DemoBranchRecord[] = [
  {
    id: 'demo-br-hq',
    companyId: DEMO_COMPANY_ID,
    code: 'BR-HQ',
    nameAr: 'الفرع الرئيسي — الإدارة العامة والمركز التجاري (Main HQ)',
    cityAr: 'الرياض',
    warehouseId: 'demo-wh-central',
    warehouseAr: 'المستودع المركزي الرئيسي (Main HQ Warehouse)',
    isMainBranch: true,
    syncStatus: 'SYNCED',
    lastSyncAt: '2026-11-22 10:15:00',
    pendingOutboxCount: 0,
  },
  {
    id: 'demo-br-01',
    companyId: DEMO_COMPANY_ID,
    code: 'BR-NORTH',
    nameAr: 'فرع شمال الرياض — حي الملقا (Branch 1)',
    cityAr: 'الرياض',
    warehouseId: 'demo-wh-north',
    warehouseAr: 'مستودع فرع الشمال والتبريد (North Cold Storage)',
    isMainBranch: false,
    syncStatus: 'SYNCED',
    lastSyncAt: '2026-11-22 10:14:20',
    pendingOutboxCount: 0,
  },
  {
    id: 'demo-br-02',
    companyId: DEMO_COMPANY_ID,
    code: 'BR-SOUTH',
    nameAr: 'فرع جنوب الرياض — حي العزيزية (Branch 2)',
    cityAr: 'الرياض',
    warehouseId: 'demo-wh-central',
    warehouseAr: 'المستودع المركزي الرئيسي (إمداد الجنوب)',
    isMainBranch: false,
    syncStatus: 'PENDING',
    lastSyncAt: '2026-11-22 09:55:10',
    pendingOutboxCount: 2,
  },
  {
    id: 'demo-br-03',
    companyId: DEMO_COMPANY_ID,
    code: 'BR-EAST',
    nameAr: 'فرع المنطقة الشرقية — الدمام (Branch 3)',
    cityAr: 'الدمام',
    warehouseId: 'demo-wh-east',
    warehouseAr: 'مستودع المنطقة الشرقية اللوجستي (East Logistics)',
    isMainBranch: false,
    syncStatus: 'SYNCED',
    lastSyncAt: '2026-11-22 10:12:45',
    pendingOutboxCount: 0,
  },
  {
    id: 'demo-br-04',
    companyId: DEMO_COMPANY_ID,
    code: 'BR-WEST',
    nameAr: 'فرع المنطقة الغربية — جدة (Branch 4)',
    cityAr: 'جدة',
    warehouseId: 'demo-wh-west',
    warehouseAr: 'مستودع جدة الإقليمي (West Regional Warehouse)',
    isMainBranch: false,
    syncStatus: 'OFFLINE_QUEUED',
    lastSyncAt: '2026-11-22 09:30:00',
    pendingOutboxCount: 3,
  },
];

const WEIGHED_PRODUCT_NAMES_32 = [
  { nameAr: 'الزهراني غامق (بن محمص بالجرام/الكيلو)', nameEn: 'Al-Zahrani Dark Roast Coffee', price: 800.0, cat: 'drinks' as const },
  { nameAr: 'كولومبي (بن مختص بالجرام/الكيلو)', nameEn: 'Colombian Specialty Coffee', price: 1000.0, cat: 'drinks' as const },
  { nameAr: 'حبشي هرري (بن فاخر بالجرام/الكيلو)', nameEn: 'Ethiopian Harari Coffee', price: 650.0, cat: 'drinks' as const },
  { nameAr: 'بن الزهراني فاتح سادة', nameEn: 'Al-Zahrani Light Roast Coffee', price: 780.0, cat: 'drinks' as const },
  { nameAr: 'بن الزهراني وسط محوج فاخر', nameEn: 'Al-Zahrani Medium Spiced Coffee', price: 860.0, cat: 'drinks' as const },
  { nameAr: 'بن يمني خولاني ملكي', nameEn: 'Royal Yemeni Khawlani Coffee', price: 1200.0, cat: 'drinks' as const },
  { nameAr: 'بن برازيلي سانتوس وسط', nameEn: 'Brazilian Santos Medium Roast', price: 720.0, cat: 'drinks' as const },
  { nameAr: 'بن تركي محوج بالحبهان والمستكة', nameEn: 'Turkish Spiced Cardamom Coffee', price: 880.0, cat: 'drinks' as const },
  { nameAr: 'بن إسبريسو إيطالي دارك روست', nameEn: 'Italian Dark Roast Espresso', price: 920.0, cat: 'drinks' as const },
  { nameAr: 'بن فرنسي بالبندق والكريمة', nameEn: 'French Hazelnut Cream Coffee', price: 780.0, cat: 'drinks' as const },
  { nameAr: 'حبهان (هيل) أمريكي جامبو رقم 1', nameEn: 'Jumbo American Cardamom No.1', price: 1600.0, cat: 'drinks' as const },
  { nameAr: 'أرز بسمتي ملكي هندي فاخر (موزون)', nameEn: 'Royal Basmati Rice (Weighed)', price: 40.0, cat: 'food' as const },
  { nameAr: 'أرز مزة بنجابي درجة أولى (موزون)', nameEn: 'Punjabi Sella Rice (Weighed)', price: 36.0, cat: 'food' as const },
  { nameAr: 'لحم حاشي بلدي طازج (موزون)', nameEn: 'Fresh Local Camel Meat (Weighed)', price: 68.0, cat: 'meals' as const },
  { nameAr: 'لحم نعيمي بلدي مفروم (موزون)', nameEn: 'Minced Naimi Lamb (Weighed)', price: 78.0, cat: 'meals' as const },
  { nameAr: 'صدور دجاج مبردة طازجة (موزون)', nameEn: 'Fresh Chicken Breast (Weighed)', price: 34.0, cat: 'meals' as const },
  { nameAr: 'جبنة رومي معتقة فاخرة (موزون)', nameEn: 'Aged Roumy Cheese (Weighed)', price: 52.0, cat: 'food' as const },
  { nameAr: 'جبنة فيتا دنماركي كاملة الدسم (موزون)', nameEn: 'Danish Feta Cheese (Weighed)', price: 28.0, cat: 'food' as const },
  { nameAr: 'جبنة قشقوان طبيعي (موزون)', nameEn: 'Natural Kashkaval Cheese (Weighed)', price: 58.0, cat: 'food' as const },
  { nameAr: 'زيتون أخضر أسباني محشي (موزون)', nameEn: 'Stuffed Spanish Green Olives', price: 32.0, cat: 'food' as const },
  { nameAr: 'زيتون أسود كلاماتا يوناني (موزون)', nameEn: 'Greek Kalamata Olives', price: 38.0, cat: 'food' as const },
  { nameAr: 'فستق حلبي جامبو محمص (موزون)', nameEn: 'Roasted Jumbo Pistachio', price: 680.0, cat: 'sweets' as const },
  { nameAr: 'كاجو فيتنامي مشوي فاخر (موزون)', nameEn: 'Roasted Vietnamese Cashew', price: 590.0, cat: 'sweets' as const },
  { nameAr: 'لوز أمريكي نيء مقشر (موزون)', nameEn: 'Raw Peeled Almonds', price: 520.0, cat: 'sweets' as const },
  { nameAr: 'تمر سكري القصيم ملكي مفتل (موزون)', nameEn: 'Royal Sukkari Dates (Weighed)', price: 45.0, cat: 'sweets' as const },
  { nameAr: 'تمر خلاص الأحساء فاخر (موزون)', nameEn: 'Al-Ahsa Khalas Dates (Weighed)', price: 35.0, cat: 'sweets' as const },
  { nameAr: 'فلفل أسود حب مطحون طازج (موزون)', nameEn: 'Fresh Ground Black Pepper', price: 380.0, cat: 'food' as const },
  { nameAr: 'كمون بلدي مطحون نقي (موزون)', nameEn: 'Pure Ground Cumin', price: 340.0, cat: 'food' as const },
  { nameAr: 'بهارات مشكلة كبسة سعودية (موزون)', nameEn: 'Kabsa Mixed Spices', price: 260.0, cat: 'food' as const },
  { nameAr: 'قرفة سيلاني أعواد فاخرة (موزون)', nameEn: 'Ceylon Cinnamon Sticks', price: 420.0, cat: 'food' as const },
  { nameAr: 'كنافة نابلسية بالجبن الساخن (موزون)', nameEn: 'Nabulsi Cheese Kunafa (Weighed)', price: 56.0, cat: 'sweets' as const },
  { nameAr: 'بقلاوة مشكلة بالفستق الحلبي (موزون)', nameEn: 'Mixed Pistachio Baklava (Weighed)', price: 82.0, cat: 'sweets' as const },
];

export interface ExtendedPosProduct {
  id: string;
  sku: string;
  barcode: string;
  nameAr: string;
  nameEn: string;
  category: 'drinks' | 'food' | 'sweets' | 'meals';
  categoryNameAr: string;
  price: number;
  wacCost: number;
  stockQty: number;
  unitAr: string;
  unitCode: ScaleUnit | 'PCS' | 'BOX' | 'CTN';
  isSoldByWeight: boolean;
  conversionText: string;
  variantAr: string;
  iconBg: string;
  isDemoData?: boolean;
}

export function generateDemoProducts160(): ExtendedPosProduct[] {
  const list: ExtendedPosProduct[] = [];

  // First 32: Weighed & Coffee Roastery products (sold by Grams / KG with 30 initial stock each)
  for (let i = 0; i < 32; i++) {
    const spec = WEIGHED_PRODUCT_NAMES_32[i];
    const idx = i + 1;
    const plu = String(100 + idx).padStart(5, '0');
    const prefix12 = `21${plu}00250`;
    const check = computeEan13CheckDigit(prefix12);
    const catMeta = DEMO_CATEGORIES_16[i % 8];
    list.push({
      id: `demo-prd-${String(idx).padStart(3, '0')}`,
      sku: `RWJ-WGT-${String(idx).padStart(3, '0')}`,
      barcode: `${prefix12}${check}`,
      nameAr: spec.nameAr,
      nameEn: spec.nameEn,
      category: spec.cat,
      categoryNameAr: catMeta.nameAr,
      price: spec.price,
      wacCost: Number((spec.price * 0.68).toFixed(2)),
      stockQty: 30,
      unitAr: 'كجم / جرام',
      unitCode: 'KG',
      isSoldByWeight: true,
      conversionText: '1 كجم = 1000 جرام (بيع بالجرام أو الكيلو)',
      variantAr: 'صنف موزون بالجرام / الكيلو (رصيد 30)',
      iconBg: 'from-cyan-600/20 to-emerald-500/20',
      isDemoData: true,
    });
  }

  // Remaining 128: Standard Barcode & Multi-Unit Products (Total = 160 products, 30 stock each)
  const cats: ('drinks' | 'food' | 'sweets' | 'meals')[] = ['drinks', 'food', 'sweets', 'meals'];
  const baseUnitTitles = [
    'زيت دوار الشمس نقي 1.5 لتر',
    'حليب طويل الأجل كامل الدسم 1 لتر',
    'عصير برتقال طبيعي طازج 330 مل',
    'قهوة مختصة V60 إثيوبي محمص',
    'شاي سيلاني فاخر عبوة 100 خيط',
    'مياه معدنية نقية عبوة 500 مل',
    'كرواسون زبدة فرنسي مخبوز',
    'ساندوتش دجاج مشوي بالبريوش',
    'تشيز كيك التوت الأزرق',
    'وجبة مشويات مشكلة فاخرة',
    'تونة زعنفة صفراء بزيت الزيتون',
    'معجون طماطم مركز عبوة 400 جرام',
    'مكرونة إيطالية قمح صلب 500 جرام',
    'عسل سدر جبلي طبيعي 500 جرام',
    'طحينة سمسم بلدي فاخرة 500 جرام',
    'مناديل وجه ناعمة عبوة مزدوجة',
  ];

  for (let i = 33; i <= 160; i++) {
    const titleBase = baseUnitTitles[(i - 33) % baseUnitTitles.length];
    const catMeta = DEMO_CATEGORIES_16[8 + ((i - 33) % 8)];
    const catKey = cats[(i - 33) % cats.length];
    const price = 10 + ((i * 3) % 65);
    list.push({
      id: `demo-prd-${String(i).padStart(3, '0')}`,
      sku: `RWJ-SKU-${String(i).padStart(4, '0')}`,
      barcode: `6281000${String(i).padStart(6, '0')}`,
      nameAr: `${titleBase} — إصدار #${i}`,
      nameEn: `RAWAJ Commercial Item #${i}`,
      category: catKey,
      categoryNameAr: catMeta.nameAr,
      price,
      wacCost: Number((price * 0.65).toFixed(2)),
      stockQty: 30,
      unitAr: i % 3 === 0 ? 'علبة' : 'قطعة',
      unitCode: i % 3 === 0 ? 'BOX' : 'PCS',
      isSoldByWeight: false,
      conversionText: '1 كرتون جملة = 12 وحدة أساسية',
      variantAr: i % 2 === 0 ? 'حجم عائلي (رصيد 30)' : 'حجم قياسي (رصيد 30)',
      iconBg: 'from-sky-600/20 to-indigo-500/20',
      isDemoData: true,
    });
  }

  return list;
}

export function generateDemoSalesInvoices110(): DemoSalesInvoiceRecord[] {
  const invoices: DemoSalesInvoiceRecord[] = [];
  for (let i = 1; i <= 110; i++) {
    const br = DEMO_BRANCHES_5[(i - 1) % DEMO_BRANCHES_5.length];
    const custIdx = ((i - 1) % 55) + 1;
    const isWeighed = i <= 32;
    // Invoice #1 is the exact 2.450 kg * 40.00 = 98.00 SAR example
    const subtotalMinor = i === 1 ? 9800 : 6500 + ((i * 730) % 42000);
    const taxMinor = Math.floor((subtotalMinor * 15) / 100);
    const totalMinor = subtotalMinor + taxMinor;
    const costMinor = Math.floor((subtotalMinor * 67) / 100);
    const profitMinor = subtotalMinor - costMinor;

    const paymentStatus: 'PAID' | 'UNPAID' | 'PARTIAL' =
      i % 8 === 0 ? 'UNPAID' : i % 6 === 0 ? 'PARTIAL' : 'PAID';
    const paymentType: 'CASH' | 'CREDIT' | 'MIXED' =
      paymentStatus === 'PAID'
        ? 'CASH'
        : paymentStatus === 'PARTIAL'
        ? 'MIXED'
        : 'CREDIT';
    const paidMinor =
      paymentStatus === 'PAID'
        ? totalMinor
        : paymentStatus === 'PARTIAL'
        ? Math.floor(totalMinor / 2)
        : 0;
    const remainingMinor = totalMinor - paidMinor;

    const day = String(((i - 1) % 28) + 1).padStart(2, '0');
    invoices.push({
      id: `demo-sinv-${String(i).padStart(3, '0')}`,
      invoiceNumber: `INV-2026-${String(i).padStart(4, '0')}`,
      companyId: DEMO_COMPANY_ID,
      branchId: br.id,
      branchNameAr: br.nameAr,
      customerId: `demo-cust-${String(custIdx).padStart(3, '0')}`,
      customerNameAr: `عميل تجاري رقم ${custIdx} (${br.cityAr})`,
      dateStr: `2026-11-${day} 11:${String(i % 60).padStart(2, '0')}`,
      paymentType,
      paymentStatus,
      subtotalMinor,
      taxMinor,
      totalMinor,
      paidMinor,
      remainingMinor,
      costMinor,
      profitMinor,
      hasWeighedItem: isWeighed,
      weightSource: isWeighed ? 'ELECTRONIC_SCALE' : undefined,
      isDemoData: true,
    });
  }
  return invoices;
}

export function generateDemoPurchaseInvoices55(): DemoPurchaseInvoiceRecord[] {
  const list: DemoPurchaseInvoiceRecord[] = [];
  for (let p = 1; p <= 55; p++) {
    const br = DEMO_BRANCHES_5[(p - 1) % DEMO_BRANCHES_5.length];
    const supIdx = ((p - 1) % 32) + 1;
    const totalMinor = 115000 + ((p * 18500) % 240000);
    const isCredit = p % 4 === 0;
    const paidMinor = isCredit ? Math.floor(totalMinor / 3) : totalMinor;
    const day = String(((p - 1) % 28) + 1).padStart(2, '0');
    list.push({
      id: `demo-pur-${String(p).padStart(3, '0')}`,
      invoiceNumber: `PUR-2026-${String(p).padStart(4, '0')}`,
      companyId: DEMO_COMPANY_ID,
      branchId: br.id,
      supplierId: `demo-sup-${String(supIdx).padStart(3, '0')}`,
      supplierNameAr: `شركة التوريد الغذائي المتحد رقم ${supIdx}`,
      dateStr: `2026-11-${day}`,
      totalMinor,
      paidMinor,
      remainingMinor: totalMinor - paidMinor,
      isDemoData: true,
    });
  }
  return list;
}

export function generateDemoCustomers55() {
  const list = [];
  for (let c = 1; c <= 55; c++) {
    const br = DEMO_BRANCHES_5[(c - 1) % DEMO_BRANCHES_5.length];
    list.push({
      id: `demo-cust-${String(c).padStart(3, '0')}`,
      code: `CUST-${String(c).padStart(3, '0')}`,
      nameAr: `عميل تجاري رقم ${c} — مؤسسة الأفق (${br.cityAr})`,
      phone: `050${String(1000000 + c * 7919).slice(0, 7)}`,
      creditLimit: 15000,
      currentBalance: c <= 24 ? c * 320 : 0,
      branchId: br.id,
      isDemoData: true,
    });
  }
  return list;
}

export function generateDemoSuppliers32() {
  const list = [];
  for (let s = 1; s <= 32; s++) {
    list.push({
      id: `demo-sup-${String(s).padStart(3, '0')}`,
      code: `SUP-${String(s).padStart(3, '0')}`,
      nameAr: `شركة التوريد الغذائي المتحد رقم ${s}`,
      phone: `055${String(2000000 + s * 6113).slice(0, 7)}`,
      balance: s <= 15 ? s * 1450 : 0,
      lastInvoiceNo: `PUR-2026-${String(s).padStart(4, '0')}`,
      isDemoData: true,
    });
  }
  return list;
}

export function generateDemoEmployees18() {
  const titles = [
    'مدير فرع',
    'كاشير أول',
    'محاسب مالي',
    'أمين مستودع',
    'مسؤول ميزان وأصناف طازجة',
    'شيف مطبخ رئيسي',
    'باريستا مختص',
    'مشرف مبيعات',
    'مندوب مشتريات',
  ];
  const list = [];
  for (let e = 1; e <= 18; e++) {
    const br = DEMO_BRANCHES_5[(e - 1) % DEMO_BRANCHES_5.length];
    list.push({
      id: `demo-emp-${String(e).padStart(3, '0')}`,
      code: `EMP-${String(e).padStart(3, '0')}`,
      fullName: `موظف رقم ${e} — ${titles[(e - 1) % titles.length]}`,
      jobTitle: titles[(e - 1) % titles.length],
      branchAr: br.nameAr,
      branchId: br.id,
      baseSalary: 5200 + (e % 6) * 650,
      advanceBalance: e % 4 === 0 ? 450 : 0,
      presentDays: 23 + (e % 4),
      checkedInToday: e % 5 !== 0,
      isDemoData: true,
    });
  }
  return list;
}

export const INITIAL_INTER_BRANCH_TRANSFERS: InterBranchTransferRecord[] = [
  {
    id: 'trf-101',
    transferNumber: 'TRF-2026-0001',
    companyId: DEMO_COMPANY_ID,
    fromBranchId: 'demo-br-hq',
    fromBranchAr: 'الفرع الرئيسي (Main HQ)',
    fromWarehouseAr: 'المستودع المركزي الرئيسي',
    toBranchId: 'demo-br-01',
    toBranchAr: 'فرع شمال الرياض (Branch 1)',
    toWarehouseAr: 'مستودع فرع الشمال والتبريد',
    productId: 'demo-prd-001',
    productNameAr: 'أرز بسمتي ملكي هندي فاخر (موزون)',
    requestedQty: 50,
    dispatchedQty: 50,
    receivedQty: 50,
    discrepancyQty: 0,
    unitAr: 'كجم (kg)',
    status: 'RECEIVED',
    createdAt: '2026-11-18 09:30',
    approvedBy: 'سلطان الراجحي (OWNER)',
    notesAr: 'تم الاستلام الكامل ومطابقة الوزن بالميزان الإلكتروني.',
  },
  {
    id: 'trf-102',
    transferNumber: 'TRF-2026-0002',
    companyId: DEMO_COMPANY_ID,
    fromBranchId: 'demo-br-hq',
    fromBranchAr: 'الفرع الرئيسي (Main HQ)',
    fromWarehouseAr: 'المستودع المركزي الرئيسي',
    toBranchId: 'demo-br-03',
    toBranchAr: 'فرع المنطقة الشرقية — الدمام (Branch 3)',
    toWarehouseAr: 'مستودع المنطقة الشرقية اللوجستي',
    productId: 'demo-prd-011',
    productNameAr: 'قهوة عربية خولاني محمصة (موزون)',
    requestedQty: 30,
    dispatchedQty: 30,
    receivedQty: 28,
    discrepancyQty: 2,
    unitAr: 'كجم (kg)',
    status: 'PARTIALLY_RECEIVED',
    createdAt: '2026-11-19 14:15',
    approvedBy: 'سلطان الراجحي (OWNER)',
    notesAr: 'استلام جزئي (28 كجم من أصل 30 كجم) — فرق 2 كجم قيد المراجعة.',
  },
  {
    id: 'trf-103',
    transferNumber: 'TRF-2026-0003',
    companyId: DEMO_COMPANY_ID,
    fromBranchId: 'demo-br-01',
    fromBranchAr: 'فرع شمال الرياض (Branch 1)',
    fromWarehouseAr: 'مستودع فرع الشمال والتبريد',
    toBranchId: 'demo-br-04',
    toBranchAr: 'فرع المنطقة الغربية — جدة (Branch 4)',
    toWarehouseAr: 'مستودع جدة الإقليمي',
    productId: 'demo-prd-013',
    productNameAr: 'هيل أمريكي جامبو رقم 1 (موزون)',
    requestedQty: 20,
    dispatchedQty: 20,
    receivedQty: 0,
    discrepancyQty: 0,
    unitAr: 'كجم (kg)',
    status: 'DISPATCHED',
    createdAt: '2026-11-21 11:00',
    approvedBy: 'سلطان الراجحي (OWNER)',
    notesAr: 'تم الشحن من فرع الشمال وفي الطريق إلى مستودع جدة.',
  },
  {
    id: 'trf-104',
    transferNumber: 'TRF-2026-0004',
    companyId: DEMO_COMPANY_ID,
    fromBranchId: 'demo-br-hq',
    fromBranchAr: 'الفرع الرئيسي (Main HQ)',
    fromWarehouseAr: 'المستودع المركزي الرئيسي',
    toBranchId: 'demo-br-02',
    toBranchAr: 'فرع جنوب الرياض (Branch 2)',
    toWarehouseAr: 'المستودع المركزي الرئيسي (إمداد الجنوب)',
    productId: 'demo-prd-006',
    productNameAr: 'جبنة رومي معتقة فاخرة (موزون)',
    requestedQty: 25,
    dispatchedQty: 0,
    receivedQty: 0,
    discrepancyQty: 0,
    unitAr: 'كجم (kg)',
    status: 'DRAFT',
    createdAt: '2026-11-22 08:45',
    notesAr: 'طلب تحويل جديد بانتظار اعتماد المالك أو مدير المستودع.',
  },
];
