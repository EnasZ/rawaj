import 'package:flutter/material.dart';

/// Synchronous bilingual dictionary supporting Arabic RTL (default)
/// and English LTR across all رَواج | RAWAJ ERP modules.
class BizStrings {
  final Locale locale;

  const BizStrings(this.locale);

  bool get isAr => locale.languageCode == 'ar';

  static BizStrings of(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context) ?? const Locale('ar');
    return BizStrings(locale);
  }

  String get appTitle => isAr ? 'رَواج | RAWAJ' : 'RAWAJ ERP';
  String get appTagline =>
      isAr ? 'كل أعمالك في مكان واحد' : 'All Your Business in One Place';

  String get navDashboard => isAr ? 'الرئيسية' : 'Home Dashboard';
  String get navPos => isAr ? 'المبيعات' : 'Sales & POS';
  String get navRestaurant =>
      isAr ? 'المطاعم والكافيهات' : 'Restaurants & Cafes';
  String get navPurchases =>
      isAr ? 'المشتريات والموردون' : 'Purchases & Suppliers';
  String get navCashShifts => isAr ? 'الحسابات' : 'Accounting & Cash';
  String get navCatalog => isAr ? 'المحلات والأصناف' : 'Shops & Catalog';
  String get navInventory => isAr ? 'المخازن' : 'Warehouses & Stock';
  String get navBranches => isAr ? 'الشركات والفروع' : 'Companies & Branches';
  String get navReports => isAr ? 'التقارير' : 'Reports & Analytics';
  String get navUsersAndRoles =>
      isAr ? 'المستخدمون والصلاحيات' : 'Users & Permissions';
  String get navSettings => isAr ? 'الإعدادات' : 'Settings';
  String get logout => isAr ? 'تسجيل الخروج' : 'Sign Out';

  // Cash Management, Shifts & Expenses
  String get cashShiftsTitle => isAr
      ? 'إدارة الحسابات والصندوق والورديات والمصروفات'
      : 'Accounting, Cashboxes, Shifts & Expenses';

  // Purchases & Suppliers
  String get purchasesTitle => isAr
      ? 'إدارة المشتريات والموردين واستلام البضاعة'
      : 'Purchases, Suppliers & Stock Receiving';

  // Point of Sale, Sales, Returns & Receipts
  String get posTitle => isAr
      ? 'نقطة البيع والمبيعات والمرتجعات (POS)'
      : 'Point of Sale, Sales & Returns';

  // Inventory, Stock Movements, Stocktaking & Transfers
  String get inventoryTitle => isAr
      ? 'المخازن، أرصدة الأصناف، الجرد الفعلي والتحويلات'
      : 'Warehouses, Stock Balances, Stocktaking & Transfers';

  // Company Setup Screen
  String get setupTitle => isAr
      ? 'تأسيس الشركة والفرع الرئيسي في رَواج'
      : 'Initialize Company & Main Branch in RAWAJ';
  String get setupSubtitle => isAr
      ? 'تعمل جميع البيانات محلياً بدون إنترنت داخل قاعدة بيانات SQLite معزولة ومؤمنة.'
      : 'All records persist locally offline inside an isolated SQLite database.';
  String get companyCodeLabel => isAr ? 'رمز الشركة (Code)' : 'Company Code';
  String get companyNameArLabel =>
      isAr ? 'اسم الشركة (بالعربية)' : 'Company Name (Arabic)';
  String get companyNameEnLabel => isAr
      ? 'اسم الشركة (بالإنجليزية - اختياري)'
      : 'Company Name (English - Optional)';
  String get taxNumberLabel => isAr
      ? 'الرقم الضريبي (اختياري)'
      : 'Tax Identification Number (Optional)';
  String get currencyLabel => isAr ? 'العملة الأساسية' : 'Base Currency';
  String get mainBranchNameLabel =>
      isAr ? 'اسم الفرع الرئيسي' : 'Main Branch Name';
  String get invoicePrefixLabel =>
      isAr ? 'بادئة ترقيم الفواتير' : 'Branch Invoice Prefix';
  String get mainWarehouseNameLabel =>
      isAr ? 'اسم المستودع الافتراضي' : 'Default Warehouse Name';
  String get adminUsernameLabel =>
      isAr ? 'اسم مستخدم مدير النظام' : 'Administrator Username';
  String get adminFullNameLabel =>
      isAr ? 'الاسم الكامل للمدير' : 'Administrator Full Name';
  String get adminPasswordLabel =>
      isAr ? 'كلمة المرور (8 أحرف على الأقل)' : 'Password (Min 8 characters)';
  String get completeSetupButton =>
      isAr ? 'إنشاء الشركة وبدء رَواج' : 'Create Company & Launch RAWAJ';

  // Login Screen
  String get loginTitle =>
      isAr ? 'تسجيل الدخول إلى رَواج' : 'Sign In to RAWAJ';
  String get usernameLabel => isAr ? 'اسم المستخدم' : 'Username';
  String get passwordLabel => isAr ? 'كلمة المرور' : 'Password';
  String get signInButton => isAr ? 'تسجيل الدخول' : 'Sign In';

  // Business Structure (Companies, Branches, Warehouses)
  String get companyDetailsTitle =>
      isAr ? 'بيانات الشركة النشطة' : 'Active Company Details';
  String get addCompanyButton =>
      isAr ? 'إضافة شركة جديدة' : 'Create New Company';
  String get editCompanyButton =>
      isAr ? 'تعديل بيانات الشركة' : 'Edit Company';
  String get addBranchButton => isAr ? 'إضافة فرع جديد' : 'Add Branch';
  String get editBranchButton => isAr ? 'تعديل الفرع' : 'Edit Branch';
  String get branchCodeLabel =>
      isAr ? 'رمز الفرع (مثل BR02)' : 'Branch Code (e.g. BR02)';
  String get branchNameArLabel =>
      isAr ? 'اسم الفرع (بالعربية)' : 'Branch Name (Arabic)';
  String get branchPhoneLabel =>
      isAr ? 'هاتف الفرع (اختياري)' : 'Phone (Optional)';
  String get branchAddressLabel =>
      isAr ? 'العنوان (اختياري)' : 'Address (Optional)';
  String get addWarehouseButton => isAr ? 'إضافة مخزن' : 'Add Warehouse';
  String get warehouseCodeLabel =>
      isAr ? 'رمز المخزن (مثل WH02)' : 'Warehouse Code (e.g. WH02)';
  String get warehouseNameArLabel =>
      isAr ? 'اسم المخزن (بالعربية)' : 'Warehouse Name (Arabic)';
  String get selectBranchLabel => isAr ? 'الفرع التابع له' : 'Parent Branch';
  String get activeStatusLabel => isAr ? 'نشط' : 'Active';
  String get disabledStatusLabel => isAr ? 'معطل' : 'Disabled';

  // Users, Roles, Permissions & Audit Log
  String get usersSectionTitle =>
      isAr ? 'إدارة المستخدمين والفروع المسموحة' : 'Users & Permitted Branches';
  String get addUserButton => isAr ? 'إضافة مستخدم جديد' : 'Add User';
  String get roleLabel => isAr ? 'الدور الوظيفي' : 'Assigned Role';
  String get permittedBranchesLabel =>
      isAr ? 'الفروع المسموح بالعمل عليها' : 'Permitted Branches';
  String get rolesSectionTitle =>
      isAr ? 'الأدوار والصلاحيات التفصيلية' : 'Roles & Granular Permissions';
  String get auditLogSectionTitle =>
      isAr ? 'سجل التدقيق الأمني للعمليات الحساسة' : 'Administrative Audit Log';

  // Product Catalog & Barcode Management
  String get catalogTitle =>
      isAr ? 'المحلات ودليل الأصناف والباركود' : 'Shops, Product Catalog & Barcodes';
  String get productsCountSuffix => isAr ? 'صنف' : 'Products';
  String get categoriesCountSuffix => isAr ? 'تصنيف' : 'Categories';
  String get addProductButton => isAr ? 'إضافة صنف جديد' : 'Add Product';
  String get editProductButton => isAr ? 'تعديل بيانات الصنف' : 'Edit Product';
  String get manageCategoriesButton =>
      isAr ? 'إدارة التصنيفات' : 'Manage Categories';
  String get exportCatalogButton =>
      isAr ? 'تصدير الكتالوج (JSON)' : 'Export Catalog (JSON)';
  String get searchProductsHint => isAr
      ? 'البحث عن منتج بالاسم، الكود، أو الباركود...'
      : 'Search by Name, SKU, or Barcode...';
  String get categoryFilterLabel => isAr ? 'التصنيف' : 'Category';
  String get allCategoriesLabel => isAr ? 'كل الأصناف' : 'All Categories';
  String get uncategorizedLabel => isAr ? 'بدون تصنيف' : 'Uncategorized';
  String get onlyActiveFilterLabel =>
      isAr ? 'الأصناف النشطة فقط' : 'Active Only';
  String get barcodeTestLookupHint =>
      isAr ? 'فحص قارئ الباركود السريع...' : 'Quick Barcode Scan Lookup...';
  String get barcodeLookupAction => isAr ? 'فحص الباركود' : 'Verify Barcode';
  String get noProductsFound =>
      isAr ? 'لا توجد أصناف مطابقة للبحث' : 'No Matching Products Found';
  String get noProductsFoundHint => isAr
      ? 'ابدأ بإضافة أصناف جديدة وتحديد الوحدات والباركودات الخاصة بها.'
      : 'Start by creating products, units of measure, and barcodes.';
  String get productSkuLabel =>
      isAr ? 'الكود الداخلي للصنف (SKU)' : 'Internal Product Code (SKU)';
  String get productNameArLabel =>
      isAr ? 'اسم الصنف (بالعربية)' : 'Product Name (Arabic)';
  String get productNameEnLabel => isAr
      ? 'اسم الصنف (بالإنجليزية - اختياري)'
      : 'Product Name (English - Optional)';
  String get baseUnitLabel =>
      isAr ? 'الوحدة الأساسية للمخزون' : 'Base Inventory Unit';
  String get purchasePriceLabel => isAr ? 'سعر الشراء' : 'Purchase Price';
  String get salePriceLabel => isAr ? 'سعر البيع' : 'Selling Price';
  String get minSalePriceLabel =>
      isAr ? 'الحد الأدنى لسعر البيع' : 'Min Selling Price';
  String get reorderThresholdLabel =>
      isAr ? 'حد إعادة الطلب' : 'Reorder Threshold';
  String get barcodesSectionTitle =>
      isAr ? 'الباركودات ومعاملات التحويل' : 'Barcodes & Unit Conversions';
  String get addBarcodeButton =>
      isAr ? 'إضافة باركود / عبوة' : 'Add Barcode / Pack';
  String get variantsSectionTitle =>
      isAr ? 'المتغيرات والعبوات' : 'Product Variants & Packs';
  String get addVariantButton => isAr ? 'إضافة متغير' : 'Add Variant';

  // Settings Screen
  String get languageSectionTitle =>
      isAr ? 'لغة الواجهة واتجاه العرض' : 'Interface Language & Direction';
  String get themeSectionTitle => isAr ? 'مظهر التطبيق' : 'Appearance Mode';
  String get arabicRtlLabel =>
      isAr ? 'العربية (RTL - افتراضي)' : 'Arabic (RTL - Default)';
  String get englishLtrLabel => isAr ? 'الإنجليزية (LTR)' : 'English (LTR)';
  String get lightModeLabel => isAr ? 'الوضع الفاتح (رَواج الزجاجي)' : 'Light Mode (RAWAJ Glass)';
  String get darkModeLabel => isAr ? 'الوضع الداكن (كحلي رَواج)' : 'Dark Mode (RAWAJ Navy)';
  String get systemModeLabel =>
      isAr ? 'تلقائي حسب إعدادات النظام (System)' : 'System Default';
}
