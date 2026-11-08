export interface ArchDecision {
  id: string;
  titleAr: string;
  titleEn: string;
  proposalAr: string;
  proposalEn: string;
  rationaleAr: string;
  rationaleEn: string;
  questionAr: string;
  questionEn: string;
  status: 'approved' | 'pending' | 'needs_revision';
}

export interface DbTableSpec {
  name: string;
  domainGroup: 'Tenancy' | 'Security' | 'Catalog' | 'Inventory' | 'POS & Sales' | 'Sync & Audit';
  scope: 'Company-Wide' | 'Branch-Scoped' | 'Warehouse-Scoped';
  purposeAr: string;
  purposeEn: string;
  keyColumns: { name: string; type: string; constraint: string; note: string }[];
}

export interface DartPackageSpec {
  name: string;
  version: string;
  layer: 'Presentation' | 'Domain' | 'Data' | 'Core / Security' | 'Dev / Tooling';
  whyAr: string;
  whyEn: string;
}

export interface SprintPlanSpec {
  sprintNumber: number;
  titleAr: string;
  titleEn: string;
  duration: string;
  deliverablesAr: string[];
  deliverablesEn: string[];
  acceptanceCriteriaAr: string[];
  acceptanceCriteriaEn: string[];
}

export const INITIAL_DECISIONS: ArchDecision[] = [
  {
    id: 'ADR-01',
    titleAr: 'عزل بيانات الشركات عبر ملفات SQLite مستقلة لكل شركة',
    titleEn: 'Physical SQLite Database File Isolation Per Company',
    proposalAr: 'تخزين كل شركة في ملف قاعدة بيانات مستقل (company_<uuid>.sqlite) مع الإبقاء على عمود company_id في جميع الجداول.',
    proposalEn: 'Store each Company in its own isolated SQLite file (company_<uuid>.sqlite) while retaining company_id on all tables.',
    rationaleAr: 'يمنع تسرب البيانات بين الشركات نهائياً، ويجعل النسخ الاحتياطي والاستعادة لكل شركة على Google Drive مستقلاً وسريعاً.',
    rationaleEn: 'Eliminates cross-company query leakage and makes per-company encrypted Google Drive backup/restore atomic and self-contained.',
    questionAr: 'هل توافق على اعتماد ملف SQLite مستقل لكل شركة كآلية عزل أساسية؟',
    questionEn: 'Do you approve physical file-per-company isolation as the primary multi-company boundary?',
    status: 'approved',
  },
  {
    id: 'ADR-02',
    titleAr: 'تمثيل القيم المالية والكميات بأعداد صحيحة مُعايرة (بدون فواصل عائمة)',
    titleEn: 'Integer Minor Units & Scaled-10000 Fixed-Point Precision',
    proposalAr: 'تخزين المبالغ المالية كأعداد صحيحة بالهللة/السنت (minor units) وتخزين تكلفة الوحدة والكميات مضروبة في 10,000 (4 خانات عشرية).',
    proposalEn: 'Store currency totals in integer minor units (cents/halalas) and quantities/unit costs scaled by 10,000 (4 decimal places).',
    rationaleAr: 'يقضي تماماً على أخطاء التقريب العشري (IEEE-754 float drift) في الضرائب والخصومات ومتوسط التكلفة المرجح.',
    rationaleEn: 'Prevents IEEE-754 floating-point rounding drift across VAT calculations, discounts, and Weighted Average Costing.',
    questionAr: 'هل دقة 4 خانات عشرية (0.0001) كافية لجميع الكميات الموزونة وتكاليف الوحدات في الإصدار الأول؟',
    questionEn: 'Is 4-decimal precision (0.0001) sufficient for fractional weights and unit costs in MVP v1.0?',
    status: 'approved',
  },
  {
    id: 'ADR-03',
    titleAr: 'سياسة البيع بالسالب في نقاط البيع (POS Negative Stock Policy)',
    titleEn: 'Configurable Negative Stock Policy at POS Checkout',
    proposalAr: 'جعل السماح بالبيع عند نقص الرصيد الدفتري إعداداً قابلاً للتخصيص لكل شركة/فرع (الافتراضي: تنبيه الكاشير والسماح بالبيع لعدم تعطيل الطابور، مع خيار المنع الصارم).',
    proposalEn: 'Provide a per-branch setting (Default: Warn Cashier & Allow Checkout so physical queues never stall if a purchase bill was delayed, with an option for Strict Block).',
    rationaleAr: 'في المتاجر والسوبرماركت قد تصل البضاعة للرف قبل إدخال فاتورة المشتريات في النظام.',
    rationaleEn: 'Retailers often place received goods on shelves before back-office staff finish entering the supplier invoice.',
    questionAr: 'هل توافق على سياسة (التنبيه مع السماح افتراضياً + خيار المنع الصارم في الإعدادات)؟',
    questionEn: 'Do you approve Warn & Allow by default with a configurable Strict Block toggle?',
    status: 'pending',
  },
  {
    id: 'ADR-04',
    titleAr: 'اعتماد طريقة المتوسط المرجح للتكلفة (Weighted Average Cost) في MVP v1.0',
    titleEn: 'Perpetual Weighted Average Costing (WAC) for MVP v1.0',
    proposalAr: 'حساب تكلفة البضاعة المباعة وتقييم المخزون باستخدام المتوسط المرجح المتحرك لكل مستودع، وتأجيل طبقات FIFO إلى إصدار لاحق.',
    proposalEn: 'Standardize MVP v1.0 inventory valuation on perpetual Weighted Average Cost per warehouse, deferring FIFO cost layers to v1.1.',
    rationaleAr: 'المتوسط المرجح يعمل بكفاءة عالية مع العمل دون اتصال (Offline-First) ولا يتطلب إعادة بناء تسلسل الطبقات عند تزامن الفروع.',
    rationaleEn: 'WAC is deterministic in offline environments and avoids retroactive layer-consumption cascades during multi-branch sync.',
    questionAr: 'هل توافق على اعتماد المتوسط المرجح للتكلفة كطريقة وحيدة في الإصدار الأول MVP v1.0؟',
    questionEn: 'Do you approve Weighted Average Cost as the sole costing method for MVP v1.0?',
    status: 'approved',
  },
  {
    id: 'ADR-05',
    titleAr: 'آلية التحويل المخزني من خطوتين بين الفروع والمستودعات',
    titleEn: 'Two-Step Inter-Warehouse Stock Transfer State Machine',
    proposalAr: 'إلزام التحويل المخزني بمرور خطوتين: (1) إرسال وخصم من المستودع المرسل إلى حالة IN_TRANSIT، ثم (2) استلام وإضافة في المستودع المستلم RECEIVED.',
    proposalEn: 'Enforce a Two-Step Transfer (DISPATCHED / IN_TRANSIT deducts source stock immediately; RECEIVED increments destination stock upon explicit confirmation).',
    rationaleAr: 'يحمي أرصدة الفروع غير المتصلة بالإنترنت من التعديل المباشر دون علم أمين المستودع المستلم.',
    rationaleEn: 'Prevents a remote branch from mutating another disconnected branch’s live stock without physical receipt verification.',
    questionAr: 'هل توافق على آلية التحويل المخزني من خطوتين (إرسال ثم استلام)؟',
    questionEn: 'Do you approve the two-step stock transfer workflow?',
    status: 'approved',
  },
  {
    id: 'ADR-06',
    titleAr: 'تشفير النسخ الاحتياطية بمعيار AES-256-GCM قبل الحفظ أو الرفع إلى Google Drive',
    titleEn: 'Zero-Knowledge AES-256-GCM Backup Encryption with Argon2id Key Derivation',
    proposalAr: 'إنشاء لقطة متسقة عبر VACUUM INTO ثم تشفيرها بمفتاح مشتق من كلمة مرور المالك (Argon2id + AES-256-GCM) بصيغة .bfbak.',
    proposalEn: 'Generate a transactionally consistent SQLite snapshot via VACUUM INTO and encrypt with AES-256-GCM (key derived via Argon2id/PBKDF2) before writing locally or uploading to Google Drive.',
    rationaleAr: 'يضمن سرية البيانات المالية حتى في حال اختراق حساب Google Drive الخاص بالمستخدم، مع التحقق من سلامة الملف عبر SHA-256 و GCM Tag.',
    rationaleEn: 'Protects financial data on Google Drive and detects any byte corruption prior to restore.',
    questionAr: 'هل توافق على التشفير الإلزامي بكلمة مرور للنسخ السحابية؟',
    questionEn: 'Do you approve mandatory passphrase-derived AES-256-GCM encryption for cloud backups?',
    status: 'approved',
  },
  {
    id: 'ADR-07',
    titleAr: 'توحيد إدارة الحالة وحقن الاعتماديات عبر Riverpod 2.x مع GoRouter و Drift',
    titleEn: 'Standardize on Riverpod 2.x, GoRouter, and Drift across Clean Architecture Layers',
    proposalAr: 'التزام صارم بـ flutter_riverpod (AsyncNotifier) + GoRouter + Drift SQLite كما هو محدد في المتطلبات التقنية الأساسية للمشروع.',
    proposalEn: 'Strictly use flutter_riverpod (AsyncNotifier), GoRouter, and Drift (SQLite3) across all feature modules per the project requirements.',
    rationaleAr: 'يوفر أماناً كاملاً أثناء الترجمة (Compile-time safety) وسهولة تبديل مزود قاعدة البيانات عند تغيير الشركة أو الفرع النشط.',
    rationaleEn: 'Provides compile-safe dependency injection and clean database provider scoping when switching active companies or branches.',
    questionAr: 'هل توافق على بدء Sprint 1 بهذه البنية المعمارية؟',
    questionEn: 'Do you approve proceeding to Sprint 1 with this exact Clean Architecture & Riverpod blueprint?',
    status: 'pending',
  },
];

export const DART_PACKAGES: DartPackageSpec[] = [
  {
    name: 'flutter_riverpod & riverpod_annotation',
    version: '^2.6.1',
    layer: 'Presentation',
    whyAr: 'إدارة الحالة التفاعلية وحقن الاعتماديات (DI) مع عزل كامل لمزود الشركة والفرع النشط.',
    whyEn: 'Compile-safe reactive state management and dependency injection with scoped Company/Branch providers.',
  },
  {
    name: 'go_router',
    version: '^14.6.2',
    layer: 'Presentation',
    whyAr: 'توجيه الصفحات مع حراس التوجيه (Guards) للتحقق من الجلسة، صلاحيات الدور، وفتح وردية الكاشير.',
    whyEn: 'Declarative routing with redirect guards for active company, user RBAC, and open POS shift enforcement.',
  },
  {
    name: 'drift & sqlite3_flutter_libs',
    version: '^2.22.1',
    layer: 'Data',
    whyAr: 'محرك قواعد بيانات SQLite محلي يدعم وضع WAL والمعاملات الذرية ACID وترحيل المخططات (Migrations) بأداء أصلي على Windows و Android.',
    whyEn: 'Type-safe SQLite persistence with WAL mode, ACID transactions, schema migrations, and native C SQLite3 bindings.',
  },
  {
    name: 'dio',
    version: '^5.7.0',
    layer: 'Data',
    whyAr: 'عميل HTTP للمزامنة الاختيارية بين الفروع مع Interceptors لمفاتيح عدم التكرار (Idempotency) وإعادة المحاولة التلقائية.',
    whyEn: 'HTTP client for optional branch sync with interceptors for JWT auth, idempotency keys, and exponential backoff.',
  },
  {
    name: 'fpdart',
    version: '^1.1.1',
    layer: 'Domain',
    whyAr: 'تمثيل النتائج عبر Either<Failure, Success> لمنع الاستثناءات غير المتوقعة بين طبقتي البيانات والنطاق.',
    whyEn: 'Functional Either<Failure, T> error handling across Repository and UseCase boundaries.',
  },
  {
    name: 'freezed_annotation & json_annotation',
    version: '^2.4.4',
    layer: 'Domain',
    whyAr: 'توليد كيانات غير قابلة للتعديل (Immutable Entities) ونماذج DTO قابلة للتحويل إلى JSON لحزم المزامنة.',
    whyEn: 'Immutable domain entities, value equality, sealed states, and deterministic JSON serialization.',
  },
  {
    name: 'decimal',
    version: '^3.0.2',
    layer: 'Domain',
    whyAr: 'عمليات حسابية عشرية دقيقة للضرائب والخصومات ومتوسط التكلفة المرجح دون أخطاء الفاصلة العائمة.',
    whyEn: 'Arbitrary-precision decimal math eliminating floating-point inaccuracies in VAT and WAC calculations.',
  },
  {
    name: 'uuid',
    version: '^4.5.1',
    layer: 'Core / Security',
    whyAr: 'توليد معرفات UUIDv7 مرتبة زمنياً محلياً لمنع تصادم المفاتيح الأساسية بين الفروع غير المتصلة.',
    whyEn: 'Generates time-ordered UUIDv7 primary keys offline with zero cross-branch collision risk.',
  },
  {
    name: 'cryptography & flutter_secure_storage',
    version: '^2.7.0',
    layer: 'Core / Security',
    whyAr: 'تجزئة كلمات المرور بمعيار Argon2id/PBKDF2 وتشفير النسخ الاحتياطية بـ AES-256-GCM وحفظ المفاتيح في Windows DPAPI و Android Keystore.',
    whyEn: 'Argon2id/PBKDF2 password hashing, AES-256-GCM backup encryption, and OS keystore credential storage.',
  },
  {
    name: 'googleapis & googleapis_auth',
    version: '^13.2.0',
    layer: 'Data',
    whyAr: 'رفع واستعادة ملفات النسخ الاحتياطي المشفرة (.bfbak) اختيارياً عبر Google Drive v3 API.',
    whyEn: 'Optional upload/restore of encrypted .bfbak snapshot archives to Google Drive v3 (drive.file scope).',
  },
  {
    name: 'pdf & printing',
    version: '^3.11.1',
    layer: 'Presentation',
    whyAr: 'توليد إيصالات الكاشير الحرارية (80mm/58mm) وتقارير A4 مع دعم كامل لتشكيل الحروف العربية (RTL).',
    whyEn: 'Renders Arabic RTL thermal POS receipts (80mm/58mm) and A4 financial statements.',
  },
];

export const DB_TABLES: DbTableSpec[] = [
  {
    name: 'companies',
    domainGroup: 'Tenancy',
    scope: 'Company-Wide',
    purposeAr: 'بيانات الشركة الأساسية، الرقم الضريبي، العملة الافتراضية، وسياسة البيع بالسالب.',
    purposeEn: 'Root legal entity record, tax ID, base currency, costing method, and negative stock policy.',
    keyColumns: [
      { name: 'id', type: 'TEXT (UUIDv7)', constraint: 'PK NOT NULL', note: 'Time-ordered UUIDv7' },
      { name: 'code', type: 'TEXT', constraint: 'UNIQUE NOT NULL', note: 'Short company code' },
      { name: 'name_ar', type: 'TEXT', constraint: 'NOT NULL', note: 'Arabic legal name' },
      { name: 'base_currency', type: 'TEXT', constraint: "DEFAULT 'SAR'", note: 'ISO 4217 currency' },
      { name: 'allow_negative_stock', type: 'INTEGER', constraint: 'DEFAULT 1', note: '1=Warn&Allow, 0=Block' },
    ],
  },
  {
    name: 'branches',
    domainGroup: 'Tenancy',
    scope: 'Company-Wide',
    purposeAr: 'فروع الشركة مع بادئة ترقيم الفواتير المستقلة لكل فرع (invoice_prefix) لمنع التصادم.',
    purposeEn: 'Company branches with unique invoice_prefix (e.g. BR01-) for offline sequential numbering.',
    keyColumns: [
      { name: 'id', type: 'TEXT (UUIDv7)', constraint: 'PK NOT NULL', note: 'Branch UUIDv7' },
      { name: 'company_id', type: 'TEXT', constraint: 'FK -> companies.id', note: 'Tenant isolation' },
      { name: 'invoice_prefix', type: 'TEXT', constraint: 'UNIQUE(company_id, invoice_prefix)', note: 'Prevents offline collision' },
      { name: 'is_main_branch', type: 'INTEGER', constraint: 'DEFAULT 0', note: 'HQ indicator' },
    ],
  },
  {
    name: 'warehouses',
    domainGroup: 'Tenancy',
    scope: 'Branch-Scoped',
    purposeAr: 'المستودعات وصالات العرض المرتبطة بكل فرع والتي تُحفظ الأرصدة المخزنية على مستواها.',
    purposeEn: 'Physical storage locations per branch; stock balances are tracked per warehouse.',
    keyColumns: [
      { name: 'id', type: 'TEXT (UUIDv7)', constraint: 'PK NOT NULL', note: 'Warehouse UUIDv7' },
      { name: 'branch_id', type: 'TEXT', constraint: 'FK -> branches.id', note: 'Owning branch' },
      { name: 'is_default_pos_warehouse', type: 'INTEGER', constraint: 'DEFAULT 0', note: 'Default POS deduction source' },
    ],
  },
  {
    name: 'users & roles & role_permissions',
    domainGroup: 'Security',
    scope: 'Company-Wide',
    purposeAr: 'المستخدمون، الأدوار الوظيفية، تجزئة كلمات المرور (Argon2id)، ورمز المشرف السريع (PIN).',
    purposeEn: 'Users, RBAC roles, Argon2id/PBKDF2 password hashes, and supervisor override PIN hashes.',
    keyColumns: [
      { name: 'id', type: 'TEXT (UUIDv7)', constraint: 'PK NOT NULL', note: 'User UUIDv7' },
      { name: 'password_hash', type: 'TEXT', constraint: 'NOT NULL', note: 'Salted Argon2id/PBKDF2 hash' },
      { name: 'supervisor_pin_hash', type: 'TEXT', constraint: 'NULLABLE', note: 'Hashed 6-digit manager override PIN' },
      { name: 'max_discount_bps', type: 'INTEGER', constraint: 'DEFAULT 500', note: 'Max discount (500 = 5.00%) without PIN' },
    ],
  },
  {
    name: 'products & product_variants & product_barcodes',
    domainGroup: 'Catalog',
    scope: 'Company-Wide',
    purposeAr: 'كتالوج الأصناف، المتغيرات (مقاس/لون)، والباركودات المتعددة لكل وحدة قياس مع معامل التحويل.',
    purposeEn: 'Master product catalog, size/color variants, and multi-unit barcodes with conversion_factor_scaled.',
    keyColumns: [
      { name: 'id', type: 'TEXT (UUIDv7)', constraint: 'PK NOT NULL', note: 'Product/Variant/Barcode ID' },
      { name: 'barcode', type: 'TEXT', constraint: 'UNIQUE(company_id, barcode)', note: 'Indexed for <50ms POS scan' },
      { name: 'conversion_factor_scaled', type: 'INTEGER', constraint: 'DEFAULT 10000', note: '120000 = Carton of 12 base units' },
      { name: 'tax_rate_bps', type: 'INTEGER', constraint: 'DEFAULT 1500', note: '1500 = 15.00% VAT' },
    ],
  },
  {
    name: 'stock_balances',
    domainGroup: 'Inventory',
    scope: 'Warehouse-Scoped',
    purposeAr: 'الرصيد الفعلي المحسوب ومتوسط التكلفة المرجح لكل صنف داخل كل مستودع (يُحدث حصرياً داخل معاملة ACID).',
    purposeEn: 'Materialized stock on hand and Weighted Average Cost per (warehouse_id, variant_id).',
    keyColumns: [
      { name: 'warehouse_id', type: 'TEXT', constraint: 'FK -> warehouses.id', note: 'Physical warehouse' },
      { name: 'variant_id', type: 'TEXT', constraint: 'FK -> product_variants.id', note: 'SKU variant' },
      { name: 'quantity_on_hand_scaled', type: 'INTEGER', constraint: 'NOT NULL DEFAULT 0', note: 'Quantity * 10000' },
      { name: 'weighted_avg_cost_scaled', type: 'INTEGER', constraint: 'NOT NULL DEFAULT 0', note: 'Unit WAC * 10000' },
    ],
  },
  {
    name: 'inventory_movements',
    domainGroup: 'Inventory',
    scope: 'Warehouse-Scoped',
    purposeAr: 'دفتر الأستاذ المخزني غير القابل للتعديل (Append-Only Ledger) لكل حركة بيع أو شراء أو تسوية أو تحويل.',
    purposeEn: 'Immutable append-only ledger recording every stock delta, cost snapshot, and source document.',
    keyColumns: [
      { name: 'id', type: 'TEXT (UUIDv7)', constraint: 'PK NOT NULL', note: 'Movement UUIDv7' },
      { name: 'movement_type', type: 'TEXT', constraint: 'NOT NULL', note: 'SALE, PURCHASE, ADJUSTMENT, TRANSFER_OUT/IN' },
      { name: 'quantity_delta_scaled', type: 'INTEGER', constraint: 'NOT NULL', note: '+IN or -OUT (* 10000)' },
      { name: 'idempotency_key', type: 'TEXT', constraint: 'UNIQUE NOT NULL', note: 'Prevents duplicate replay on sync' },
    ],
  },
  {
    name: 'pos_shifts & sales_invoices & sales_invoice_lines',
    domainGroup: 'POS & Sales',
    scope: 'Branch-Scoped',
    purposeAr: 'ورديات الكاشير، فواتير المبيعات والمرتجعات، وتثبيت تكلفة البضاعة المباعة لحظة البيع (unit_cost_snapshot_scaled).',
    purposeEn: 'POS shifts, sales/return headers, and line items freezing historical COGS at checkout.',
    keyColumns: [
      { name: 'invoice_number', type: 'TEXT', constraint: 'UNIQUE(company_id, invoice_number)', note: 'e.g. BR01-2026-000142' },
      { name: 'pos_shift_id', type: 'TEXT', constraint: 'FK -> pos_shifts.id', note: 'Links sale to open cashier shift' },
      { name: 'unit_cost_snapshot_scaled', type: 'INTEGER', constraint: 'NOT NULL', note: 'Preserves exact historical profit margin' },
      { name: 'idempotency_key', type: 'TEXT', constraint: 'UNIQUE NOT NULL', note: 'Safe retry key' },
    ],
  },
  {
    name: 'sync_outbox & audit_logs',
    domainGroup: 'Sync & Audit',
    scope: 'Branch-Scoped',
    purposeAr: 'طابور المزامنة الصادر (Transactional Outbox) وسجل التدقيق الأمني للعمليات الحساسة.',
    purposeEn: 'Transactional outbox queue for idempotent branch sync and tamper-evident local security audit log.',
    keyColumns: [
      { name: 'event_id', type: 'TEXT (UUIDv7)', constraint: 'PK NOT NULL', note: 'Chronological UUIDv7' },
      { name: 'idempotency_key', type: 'TEXT', constraint: 'UNIQUE NOT NULL', note: 'Deduplication key' },
      { name: 'status', type: 'TEXT', constraint: "DEFAULT 'PENDING'", note: 'PENDING, SYNCED, FAILED_CONFLICT' },
    ],
  },
];

export const SPRINT_ROADMAP: SprintPlanSpec[] = [
  {
    sprintNumber: 0,
    titleAr: 'Sprint 0: التصميم المعماري، مخطط قاعدة البيانات، وهيكلة مشروع Flutter',
    titleEn: 'Sprint 0: Architecture Blueprint, Relational DB Schema & Project Skeleton',
    duration: 'Current — Ready for Review',
    deliverablesAr: [
      'وثيقة متطلبات المنتج (PRD) للإصدار MVP v1.0 وتحديد النطاق.',
      'هيكلية Clean Architecture لمشروع Flutter (Windows + Android) مع Riverpod و GoRouter و Drift.',
      'تصميم مخطط SQLite العلائقي (22 جدولاً) واستراتيجية عزل الشركات والفروع.',
      'بروتوكول العمل دون اتصال (Offline-First)، المزامنة الاختيارية، والنسخ الاحتياطي المشفر عبر Google Drive.',
    ],
    deliverablesEn: [
      'Complete MVP v1.0 Product Requirements Document & strict scope boundary.',
      'Clean Architecture directory structure for Flutter (Windows + Android) with Riverpod, GoRouter, and Drift.',
      '22-table normalized SQLite relational schema & multi-company/multi-branch isolation strategy.',
      'Offline-First transactional outbox, idempotent sync protocol, and AES-256-GCM Google Drive backup design.',
    ],
    acceptanceCriteriaAr: [
      'مراجعة واعتماد القرارات المعمارية السبعة (ADR-01 إلى ADR-07) قبل كتابة كود Sprint 1.',
    ],
    acceptanceCriteriaEn: [
      'Stakeholder sign-off on all 7 Architectural Decision Records (ADR-01 through ADR-07) prior to Sprint 1.',
    ],
  },
  {
    sprintNumber: 1,
    titleAr: 'Sprint 1: النواة الأساسية، قاعدة بيانات Drift، إعداد الشركات والفروع، والصلاحيات',
    titleEn: 'Sprint 1: Core Kernel, Drift SQLite Engine, Multi-Company Onboarding & Auth/RBAC',
    duration: '2 Weeks',
    deliverablesAr: [
      'إعداد مشروع Flutter لنظامي Windows و Android مع التعريب الكامل (العربية RTL افتراضياً والإنجليزية LTR).',
      'بناء طبقة Drift SQLite مع تفعيل WAL Mode و Foreign Keys وتبديل ملف قاعدة البيانات لكل شركة.',
      'معالج التشغيل الأول (إنشاء شركة -> الفرع الرئيسي -> المستودع الرئيسي -> حساب المالك بتجزئة Argon2id).',
      'شاشة تسجيل الدخول، إدارة المستخدمين والأدوار، ونافذة التحقق من رمز المشرف (PIN).',
    ],
    deliverablesEn: [
      'Bootstrap Flutter Windows & Android app with Arabic RTL default and English LTR switching.',
      'Implement Drift SQLite engine with WAL mode, foreign keys, and physical per-company DB file switching.',
      'First-run Onboarding Wizard (Create Company -> Main Branch -> Default Warehouse -> Owner Account).',
      'Login flow, RBAC PermissionGuard, User Management, and Supervisor PIN verification dialog.',
    ],
    acceptanceCriteriaAr: [
      'إنشاء شركتين منفصلتين والتبديل بينهما دون أي تداخل في البيانات.',
      'تخزين كلمات المرور ورموز المشرفين مجزأة ومملحة (Salted Hash) وعدم وجود أي نص صريح في SQLite.',
      'اجتياز جميع اختبارات الوحدة لـ PasswordHasher و PermissionGuard وعزل الشركات.',
    ],
    acceptanceCriteriaEn: [
      'Create two distinct companies and switch between them with zero data leakage.',
      'Verify passwords and PINs are salted & hashed in SQLite (zero plaintext secrets).',
      '100% pass rate on unit tests for PasswordHasher, PermissionGuard, and company DB isolation.',
    ],
  },
  {
    sprintNumber: 2,
    titleAr: 'Sprint 2: كتالوج الأصناف، تعدد الوحدات والباركود، والأرصدة الافتتاحية والتسويات',
    titleEn: 'Sprint 2: Master Catalog, Multi-Unit Barcodes & Transactional Inventory Ledger',
    duration: '2 Weeks',
    deliverablesAr: [
      'إدارة التصنيفات، وحدات القياس، الأصناف، المتغيرات (مقاس/لون)، والباركودات المتعددة بمعامل تحويل.',
      'بناء InventoryLedgerDao الذري لتسجيل الأرصدة الافتتاحية والتسويات الجردية وتحديث stock_balances.',
    ],
    deliverablesEn: [
      'Categories, Units of Measure, Products, Variants (Size/Color), and Multi-Unit Barcodes.',
      'Transactional InventoryLedgerDao for opening stock, manual adjustments, and real-time stock_balances.',
    ],
    acceptanceCriteriaAr: [
      'مسح باركود الكرتون يتعرف تلقائياً على الصنف الأساسي بمعامل التحويل (مثلاً 12 قطعة).',
      'أي حركة مخزنية تحدث داخل معاملة SQLite واحدة تحدث جدول الحركات وجدول الأرصدة معاً.',
    ],
    acceptanceCriteriaEn: [
      'Scanning a carton barcode resolves the base item with conversion_factor = 12.',
      'Simulated mid-transaction failure rolls back both inventory_movements and stock_balances cleanly.',
    ],
  },
  {
    sprintNumber: 3,
    titleAr: 'Sprint 3: المشتريات، الموردون، المتوسط المرجح للتكلفة، والتحويلات المخزنية',
    titleEn: 'Sprint 3: Purchasing, Suppliers, Weighted Average Costing & Stock Transfers',
    duration: '2 Weeks',
    deliverablesAr: [
      'سجل الموردين، فواتير المشتريات ومرتجعاتها، وإعادة حساب المتوسط المرجح للتكلفة تلقائياً.',
      'نظام التحويل المخزني من خطوتين (إرسال IN_TRANSIT ثم استلام RECEIVED) بين المستودعات والفروع.',
    ],
    deliverablesEn: [
      'Supplier directory, Purchase Invoices/Returns, and automatic Weighted Average Cost recalculation.',
      'Two-step Inter-Warehouse Stock Transfers (DISPATCHED/IN_TRANSIT -> RECEIVED).',
    ],
    acceptanceCriteriaAr: [
      'شراء 10 قطع بسعر 10 ثم 10 قطع بسعر 20 يحدث المتوسط المرجح للتكلفة إلى 15.0000 بدقة تامة.',
      'إرسال تحويل يخصم الكمية من المستودع المرسل فوراً ولا يضيفها للمستلم إلا بعد تأكيد الاستلام.',
    ],
    acceptanceCriteriaEn: [
      'Purchasing 10 units @ 10.00 and 10 units @ 20.00 updates weighted_avg_cost_scaled to 15.0000.',
      'Transfer dispatch deducts source warehouse immediately and increments destination only on receipt.',
    ],
  },
  {
    sprintNumber: 4,
    titleAr: 'Sprint 4: نقاط البيع (POS) دون اتصال، الورديات، العملاء، والخزينة',
    titleEn: 'Sprint 4: Offline-First Point of Sale (POS), Cashier Shifts, Customers & Treasury',
    duration: '3 Weeks',
    deliverablesAr: [
      'إدارة ورديات الكاشير (فتح الوردية بعهدة نقدية -> إغلاق الوردية مع الجرد الأعمى وتقرير Z-Report).',
      'شاشة بيع POS سريعة (اختصارات لوحة مفاتيح لـ Windows + واجهة لمس وباركود لـ Android).',
      'تعليق الفواتير، الدفع المتعدد (نقدي/شبكة/آجل)، مرتجعات المبيعات، وطباعة الإيصال الحراري.',
      'سندات القبض والصرف، المصروفات، ومتابعة الحد الائتماني للعملاء.',
    ],
    deliverablesEn: [
      'Cashier Shift lifecycle (Open float -> Blind cash count close & Z-Report variance).',
      'High-speed POS Checkout UI (Windows F-key shortcuts + Android touch/scanner workflow).',
      'Park/Recall carts, split tender (Cash/Card/Credit), Sales Returns, and 80mm Arabic thermal receipt.',
      'Customers AR credit limit checks, Cashboxes, and receipt/payment vouchers.',
    ],
    acceptanceCriteriaAr: [
      'زمن البحث عن الباركود وإضافته للسلة أقل من 50 مللي ثانية مع وجود 50,000 صنف.',
      'فصل الإنترنت تماماً أثناء البيع لا يؤثر على سرعة إصدار الفاتورة أو الطباعة.',
    ],
    acceptanceCriteriaEn: [
      'Barcode scan to cart addition completes in < 50ms with 50,000 local products.',
      'Zero network dependency during checkout, shift close, or thermal receipt printing.',
    ],
  },
  {
    sprintNumber: 5,
    titleAr: 'Sprint 5: التقارير، النسخ الاحتياطي المشفر (محلي + Google Drive)، ومحرك المزامنة',
    titleEn: 'Sprint 5: Operational Reports, Encrypted Backups (Local + Google Drive) & Sync Engine',
    duration: '2 Weeks',
    deliverablesAr: [
      'تقارير المبيعات اليومية، تقييم المخزون، الأصناف الراكدة/الناقصة، وكشوف حسابات العملاء والموردين.',
      'تصدير واستعادة النسخ الاحتياطية المشفرة (.bfbak عبر VACUUM INTO + AES-256-GCM) محلياً وعلى Google Drive.',
      'خدمة المزامنة الاختيارية (OutboxWorker) لدفع الحركات وسحب التحديثات مع معالجة التكرار (Idempotency).',
    ],
    deliverablesEn: [
      'Daily Sales, Shift Z-Report, Inventory Valuation, Low-Stock Alert, and AR/AP Statements.',
      'Encrypted Backup & Restore (.bfbak via VACUUM INTO + AES-256-GCM) to local disk & Google Drive.',
      'Optional multi-branch OutboxWorker push/pull sync client with idempotency guarantees.',
    ],
    acceptanceCriteriaAr: [
      'تعديل بايت واحد في ملف النسخة الاحتياطية المشفر يتم كشفه ورفض استعادته قبل المساس بقاعدة البيانات.',
      'إعادة إرسال نفس دفعة المزامنة 3 مرات لا ينتج عنها أي تكرار في الفواتير أو خصم مزدوج للمخزون.',
    ],
    acceptanceCriteriaEn: [
      'Tampering with 1 byte of a .bfbak file triggers AES-GCM authentication failure before touching live DB.',
      'Replaying identical sync_outbox batches produces zero duplicate invoices or stock movements.',
    ],
  },
];

export const REPO_FILES_PREVIEW: Record<string, { path: string; lang: string; descriptionAr: string; descriptionEn: string; content: string }> = {
  pubspec: {
    path: 'pubspec.yaml',
    lang: 'yaml',
    descriptionAr: 'ملف تعريف حزم مشروع Flutter الفعلي في الجذر (Riverpod, GoRouter, Drift, Cryptography, Google Drive).',
    descriptionEn: 'Root Flutter project manifest declaring Riverpod, GoRouter, Drift, Cryptography, and Google Drive packages.',
    content: `name: bizflow
description: Offline-first multi-company, multi-branch business management and POS system for Windows Desktop and Android.
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: '>=3.5.0 <4.0.0'
  flutter: '>=3.24.0'

dependencies:
  flutter:
    sdk: flutter
  flutter_localizations:
    sdk: flutter
  flutter_riverpod: ^2.6.1
  riverpod_annotation: ^2.6.1
  go_router: ^14.6.2
  drift: ^2.22.1
  sqlite3_flutter_libs: ^0.5.28
  sqlite3: ^2.4.7
  path_provider: ^2.1.5
  path: ^1.9.0
  dio: ^5.7.0
  fpdart: ^1.1.1
  freezed_annotation: ^2.4.4
  json_annotation: ^4.9.0
  decimal: ^3.0.2
  uuid: ^4.5.1
  intl: ^0.19.0
  cryptography: ^2.7.0
  flutter_secure_storage: ^9.2.2
  googleapis: ^13.2.0
  googleapis_auth: ^1.6.0
  pdf: ^3.11.1
  printing: ^5.13.4`,
  },
  driftDb: {
    path: 'lib/core/database/app_database.dart',
    lang: 'dart',
    descriptionAr: 'تعريف الجداول الأساسية في Drift مع Mixin العزل والمزامنة (TenantSyncColumns).',
    descriptionEn: 'Core Drift table definitions with TenantSyncColumns mixin enforcing company_id and sync metadata.',
    content: `import 'package:drift/drift.dart';

mixin TenantSyncColumns on Table {
  TextColumn get id => text().withLength(min: 36, max: 36)();
  TextColumn get companyId => text().named('company_id')();
  IntColumn get createdAt => integer().named('created_at')();
  IntColumn get updatedAt => integer().named('updated_at')();
  IntColumn get deletedAt => integer().named('deleted_at').nullable()();
  IntColumn get syncVersion =>
      integer().named('sync_version').withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().named('sync_status').withDefault(const Constant('LOCAL_ONLY'))();

  @override
  Set<Column> get primaryKey => {id};
}

class Companies extends Table with TenantSyncColumns {
  TextColumn get code => text().unique()();
  TextColumn get nameAr => text().named('name_ar')();
  TextColumn get nameEn => text().named('name_en').nullable()();
  TextColumn get taxNumber => text().named('tax_number').nullable()();
  TextColumn get baseCurrency =>
      text().named('base_currency').withDefault(const Constant('SAR'))();
  BoolColumn get allowNegativeStock =>
      boolean().named('allow_negative_stock').withDefault(const Constant(true))();
}`,
  },
  failures: {
    path: 'lib/core/error/failures.dart',
    lang: 'dart',
    descriptionAr: 'هرمية أخطاء النطاق (Sealed Failures) المتوافقة مع Either<Failure, T> باللغتين العربية والإنجليزية.',
    descriptionEn: 'Sealed Domain Failure hierarchy used with fpdart Either<Failure, T> supporting bilingual messages.',
    content: `sealed class Failure {
  final String code;
  final String messageAr;
  final String messageEn;

  const Failure({
    required this.code,
    required this.messageAr,
    required this.messageEn,
  });
}

final class InsufficientStockFailure extends Failure {
  final String productId;
  final int requestedScaled;
  final int availableScaled;

  const InsufficientStockFailure({
    required this.productId,
    required this.requestedScaled,
    required this.availableScaled,
  }) : super(
          code: 'ERR_INSUFFICIENT_STOCK',
          messageAr: 'الكمية المتوفرة في المستودع غير كافية لإتمام العملية.',
          messageEn: 'Available warehouse stock is insufficient for this operation.',
        );
}`,
  },
  sqlSchema: {
    path: 'docs/DATABASE_SCHEMA_DRAFT.sql',
    lang: 'sql',
    descriptionAr: 'مخطط SQLite الكامل مع القيود المرجعية والفهارس المركبة لسرعة نقاط البيع.',
    descriptionEn: 'Complete SQLite DDL with WAL pragma, foreign keys, and composite POS indexes.',
    content: `PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS stock_balances (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
    warehouse_id TEXT NOT NULL REFERENCES warehouses(id) ON DELETE RESTRICT,
    product_id TEXT NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
    variant_id TEXT NOT NULL REFERENCES product_variants(id) ON DELETE RESTRICT,
    quantity_on_hand_scaled INTEGER NOT NULL DEFAULT 0,
    reserved_quantity_scaled INTEGER NOT NULL DEFAULT 0,
    weighted_avg_cost_scaled INTEGER NOT NULL DEFAULT 0,
    last_movement_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
    UNIQUE(company_id, warehouse_id, variant_id)
);

CREATE INDEX IF NOT EXISTS idx_barcodes_lookup ON product_barcodes(company_id, barcode);
CREATE INDEX IF NOT EXISTS idx_stock_balances_wh ON stock_balances(company_id, warehouse_id, variant_id);`,
  },
};
