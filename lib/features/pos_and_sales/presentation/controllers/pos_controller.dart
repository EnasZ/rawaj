import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/database/database_provider.dart';
import 'package:rawaj/core/security/permission_guard.dart';
import 'package:rawaj/core/utils/id_generator.dart';
import 'package:rawaj/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:rawaj/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:rawaj/features/catalog_and_products/presentation/controllers/catalog_controller.dart';
import 'package:rawaj/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:rawaj/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:rawaj/features/customers/domain/entities/customer_entities.dart';
import 'package:rawaj/features/customers/presentation/controllers/customers_controller.dart';
import 'package:rawaj/features/inventory/domain/entities/inventory_entities.dart'
    show WarehouseStockBalanceEntity;
import 'package:rawaj/features/inventory/presentation/controllers/inventory_controller.dart';
import 'package:rawaj/features/pos_and_sales/data/repositories/pos_repository_impl.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/pos_entities.dart';
import 'package:rawaj/features/pos_and_sales/domain/repositories/i_pos_repository.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/i_receipt_printer_service.dart';
import 'package:rawaj/features/pos_and_sales/domain/usecases/manage_pos_usecases.dart';
import 'package:rawaj/features/pos_and_sales/presentation/controllers/printer_controller.dart';

final posRepositoryProvider = Provider<IPosRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final inventoryRepo = ref.watch(inventoryRepositoryProvider);
  return PosRepositoryImpl(db, inventoryRepo);
});

final managePosUseCasesProvider = Provider<ManagePosUseCases>((ref) {
  return ManagePosUseCases(
    ref.watch(posRepositoryProvider),
    ref.watch(receiptPrinterServiceProvider),
  );
});

/// Picks the warehouse the POS opens on: the cashier's previous choice while it
/// is still valid, otherwise the default POS warehouse of their own branch, then
/// the branch's first warehouse, then the company's default POS warehouse.
///
/// This used to be `warehouses.first`, which is whatever the company created
/// first, so a cashier in a second branch could open the POS standing in the main
/// branch's warehouse with that branch's products.
String? resolvePosWarehouseId({
  required List<WarehouseEntity> warehouses,
  String? previousWarehouseId,
  String? preferredBranchId,
}) {
  if (warehouses.isEmpty) return null;
  if (previousWarehouseId != null &&
      warehouses.any((w) => w.id == previousWarehouseId)) {
    return previousWarehouseId;
  }
  if (preferredBranchId != null && preferredBranchId.isNotEmpty) {
    final branchWarehouses =
        warehouses.where((w) => w.branchId == preferredBranchId).toList();
    final branchDefault =
        branchWarehouses.where((w) => w.isDefaultPosWarehouse).firstOrNull;
    if (branchDefault != null) return branchDefault.id;
    if (branchWarehouses.isNotEmpty) return branchWarehouses.first.id;
  }
  final anyDefault =
      warehouses.where((w) => w.isDefaultPosWarehouse).firstOrNull;
  return anyDefault?.id ?? warehouses.first.id;
}

class PosState {
  final String companyId;
  final String companyNameAr;
  final String? companyTaxNumber;
  final String currencyCode;
  final String cashierName;
  final String? selectedBranchId;
  final String? selectedWarehouseId;
  final List<BranchEntity> branches;
  final List<WarehouseEntity> warehouses;
  final List<CategoryEntity> categories;
  final List<ProductAggregate> products;
  final Map<String, int> warehouseStockByProductId;
  final List<UnitOfMeasureEntity> units;
  final List<CustomerEntity> customers;
  final String? selectedCustomerId;
  final PosPaymentMode paymentMode;
  final int? selectedDueDate;
  final BranchCreditSettingsEntity? branchCreditSettings;
  final bool canSellCredit;
  final List<PosCartItem> cartItems;
  final int invoiceDiscountMinor;
  final String activeCartCheckoutKey;
  final List<SalesInvoiceEntity> salesHistory;
  final List<CashMovementEntity> cashMovements;
  final ReceiptDocument? lastPrintedReceipt;
  final bool showUnstockedProducts;
  final bool isCheckingOut;
  final String? errorMessage;
  final String? successMessage;

  const PosState({
    required this.companyId,
    required this.companyNameAr,
    this.companyTaxNumber,
    this.currencyCode = 'SAR',
    required this.cashierName,
    this.selectedBranchId,
    this.selectedWarehouseId,
    this.branches = const [],
    this.warehouses = const [],
    this.categories = const [],
    this.products = const [],
    this.warehouseStockByProductId = const {},
    this.units = const [],
    this.customers = const [],
    this.selectedCustomerId,
    this.paymentMode = PosPaymentMode.cash,
    this.selectedDueDate,
    this.branchCreditSettings,
    this.canSellCredit = true,
    this.cartItems = const [],
    this.invoiceDiscountMinor = 0,
    required this.activeCartCheckoutKey,
    this.salesHistory = const [],
    this.cashMovements = const [],
    this.lastPrintedReceipt,
    this.showUnstockedProducts = false,
    this.isCheckingOut = false,
    this.errorMessage,
    this.successMessage,
  });

  PosCartTotals get totals => PosCartTotals.calculate(
        items: cartItems,
        invoiceDiscountMinor: invoiceDiscountMinor,
      );

  bool get isBranchCreditEnabled => branchCreditSettings?.creditEnabled ?? true;

  PosState copyWith({
    String? selectedBranchId,
    String? selectedWarehouseId,
    List<BranchEntity>? branches,
    List<WarehouseEntity>? warehouses,
    List<CategoryEntity>? categories,
    List<ProductAggregate>? products,
    Map<String, int>? warehouseStockByProductId,
    List<UnitOfMeasureEntity>? units,
    List<CustomerEntity>? customers,
    String? selectedCustomerId,
    bool clearSelectedCustomer = false,
    PosPaymentMode? paymentMode,
    int? selectedDueDate,
    bool clearDueDate = false,
    BranchCreditSettingsEntity? branchCreditSettings,
    bool? canSellCredit,
    List<PosCartItem>? cartItems,
    int? invoiceDiscountMinor,
    String? activeCartCheckoutKey,
    List<SalesInvoiceEntity>? salesHistory,
    List<CashMovementEntity>? cashMovements,
    ReceiptDocument? lastPrintedReceipt,
    bool? showUnstockedProducts,
    bool? isCheckingOut,
    String? errorMessage,
    String? successMessage,
    bool clearMessages = false,
  }) {
    return PosState(
      companyId: companyId,
      companyNameAr: companyNameAr,
      companyTaxNumber: companyTaxNumber,
      currencyCode: currencyCode,
      cashierName: cashierName,
      selectedBranchId: selectedBranchId ?? this.selectedBranchId,
      selectedWarehouseId: selectedWarehouseId ?? this.selectedWarehouseId,
      branches: branches ?? this.branches,
      warehouses: warehouses ?? this.warehouses,
      categories: categories ?? this.categories,
      products: products ?? this.products,
      warehouseStockByProductId:
          warehouseStockByProductId ?? this.warehouseStockByProductId,
      units: units ?? this.units,
      customers: customers ?? this.customers,
      selectedCustomerId: clearSelectedCustomer
          ? null
          : (selectedCustomerId ?? this.selectedCustomerId),
      paymentMode: paymentMode ?? this.paymentMode,
      selectedDueDate:
          clearDueDate ? null : (selectedDueDate ?? this.selectedDueDate),
      branchCreditSettings: branchCreditSettings ?? this.branchCreditSettings,
      canSellCredit: canSellCredit ?? this.canSellCredit,
      cartItems: cartItems ?? this.cartItems,
      invoiceDiscountMinor: invoiceDiscountMinor ?? this.invoiceDiscountMinor,
      activeCartCheckoutKey:
          activeCartCheckoutKey ?? this.activeCartCheckoutKey,
      salesHistory: salesHistory ?? this.salesHistory,
      cashMovements: cashMovements ?? this.cashMovements,
      lastPrintedReceipt: lastPrintedReceipt ?? this.lastPrintedReceipt,
      showUnstockedProducts:
          showUnstockedProducts ?? this.showUnstockedProducts,
      isCheckingOut: isCheckingOut ?? this.isCheckingOut,
      errorMessage:
          clearMessages ? null : (errorMessage ?? this.errorMessage),
      successMessage:
          clearMessages ? null : (successMessage ?? this.successMessage),
    );
  }
}

final posControllerProvider = AsyncNotifierProvider<PosController, PosState>(
  PosController.new,
);

class PosController extends AsyncNotifier<PosState> {
  String? _selectedBranchId;
  String? _selectedWarehouseId;
  bool _showUnstockedProducts = false;
  String? _selectedCustomerId;
  PosPaymentMode _paymentMode = PosPaymentMode.cash;
  int? _selectedDueDate;
  List<PosCartItem> _cartItems = const [];
  int _invoiceDiscountMinor = 0;
  String _activeCartCheckoutKey = IdGenerator.newUuidV7();
  ReceiptDocument? _lastPrintedReceipt;
  String? _lastErrorMessage;
  String? _lastSuccessMessage;

  AccessContext _resolveAccessContext() {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user != null) {
      return user.toAccessContext();
    }
    return const AccessContext.unauthenticated();
  }

  @override
  Future<PosState> build() async {
    final user = ref.watch(authControllerProvider).valueOrNull;
    final ctx = user?.toAccessContext() ?? _resolveAccessContext();
    return _loadWorkspace(
      ctx,
      cashierName: user?.fullName ?? 'كاشير النظام',
      // The branch the employee chose at login. Without it the POS fell back to
      // whichever warehouse the company created first, so a cashier standing in
      // a second branch opened the main branch's warehouse and products.
      preferredBranchId: user?.defaultBranchId,
    );
  }

  Future<PosState> _loadWorkspace(
    AccessContext ctx, {
    required String cashierName,
    String? preferredBranchId,
  }) async {
    final companyId = ctx.actorCompanyId;
    final companyRepo = ref.read(companyRepositoryProvider);
    final catalogRepo = ref.read(catalogRepositoryProvider);
    final inventoryRepo = ref.read(inventoryRepositoryProvider);
    final posRepo = ref.read(posRepositoryProvider);
    final customersRepo = ref.read(customersRepositoryProvider);

    await _ensureWeightUnitsAllowDecimals(companyId);

    // Run independent SQLite queries concurrently for instant POS opening
    final companiesFuture = companyRepo.getAllCompanies();
    final branchesFuture = companyRepo.getBranchesByCompany(
      companyId,
      accessContext: ctx,
    );
    final warehousesFuture = companyRepo.getWarehousesByCompany(
      companyId,
      accessContext: ctx,
    );
    final categoriesFuture = catalogRepo.getCategories(
      accessContext: ctx,
      companyId: companyId,
    );
    final unitsFuture = catalogRepo.getUnits(
      accessContext: ctx,
      companyId: companyId,
    );
    final customersFuture = customersRepo.listCustomers(
      accessContext: ctx,
      companyId: companyId,
    );

    final companiesRes = await companiesFuture;
    final branchesRes = await branchesFuture;
    final warehousesRes = await warehousesFuture;
    final categoriesRes = await categoriesFuture;
    final unitsRes = await unitsFuture;
    final customersRes = await customersFuture;

    final companies = companiesRes.fold((_) => <CompanyEntity>[], (r) => r);
    final company = companies.where((c) => c.id == companyId).firstOrNull;
    final branches =
        branchesRes.fold((_) => <BranchEntity>[], (r) => r).where((b) => b.isActive).toList();
    final warehouses =
        warehousesRes.fold((_) => <WarehouseEntity>[], (r) => r).where((w) => w.isActive).toList();
    final allCategories = categoriesRes
        .fold((_) => <CategoryEntity>[], (r) => r)
        .where((c) => c.isActive)
        .toList();
    final units = unitsRes.fold((_) => <UnitOfMeasureEntity>[], (r) => r);
    final customers = customersRes.fold((_) => <CustomerEntity>[], (r) => r);

    final hasValidSelectedWh = _selectedWarehouseId != null &&
        warehouses.any((w) => w.id == _selectedWarehouseId);
    final resolvedWhId = resolvePosWarehouseId(
      warehouses: warehouses,
      previousWarehouseId: hasValidSelectedWh ? _selectedWarehouseId : null,
      preferredBranchId: preferredBranchId ?? _selectedBranchId,
    );
    final selectedWh =
        warehouses.where((w) => w.id == resolvedWhId).firstOrNull;
    final resolvedBranchId =
        selectedWh?.branchId ?? _selectedBranchId ?? (branches.isNotEmpty ? branches.first.id : null);

    _selectedWarehouseId = resolvedWhId;
    _selectedBranchId = resolvedBranchId;

    final productsRes = await catalogRepo.searchProducts(
      accessContext: ctx,
      companyId: companyId,
      filter: ProductFilterQuery(
        activeOnly: true,
        warehouseId: _showUnstockedProducts ? null : resolvedWhId,
      ),
    );
    final scopedProducts =
        productsRes.fold((_) => <ProductAggregate>[], (r) => r);

    final stockByProduct = <String, int>{};
    if (resolvedWhId != null) {
      final balancesRes = await inventoryRepo.getStockBalances(
        accessContext: ctx,
        companyId: companyId,
        warehouseId: resolvedWhId,
        onlyRegisteredInWarehouse: true,
      );
      final balances = balancesRes.fold(
        (_) => const <WarehouseStockBalanceEntity>[],
        (r) => r,
      );
      for (final b in balances) {
        stockByProduct[b.productId] =
            (stockByProduct[b.productId] ?? 0) + b.quantityOnHandScaled;
      }
    }

    final usedCategoryIds = scopedProducts
        .map((p) => p.product.categoryId)
        .whereType<String>()
        .toSet();
    final scopedCategories = resolvedWhId == null
        ? allCategories
        : allCategories.where((c) => usedCategoryIds.contains(c.id)).toList();

    final salesFuture = posRepo.getSalesHistory(
      accessContext: ctx,
      companyId: companyId,
      branchId: resolvedBranchId,
      warehouseId: resolvedWhId,
    );
    final cashFuture = posRepo.getCashMovements(
      accessContext: ctx,
      companyId: companyId,
      branchId: resolvedBranchId,
    );
    final creditSettingsFuture = resolvedBranchId != null
        ? companyRepo.getBranchCreditSettings(
            accessContext: ctx,
            companyId: companyId,
            branchId: resolvedBranchId,
          )
        : Future.value(null);

    final salesRes = await salesFuture;
    final cashRes = await cashFuture;
    final creditSettingsRes = await creditSettingsFuture;
    final branchCreditSettings = creditSettingsRes?.fold(
      (_) => null,
      (s) => s,
    );
    final canSellCredit = ctx.hasPermission(PermissionKeys.posCreditSale) &&
        (branchCreditSettings?.creditEnabled ?? true);

    if (!canSellCredit && _paymentMode != PosPaymentMode.cash) {
      _paymentMode = PosPaymentMode.cash;
      _selectedDueDate = null;
    }

    return PosState(
      companyId: companyId,
      companyNameAr: company?.nameAr ?? 'RAWAJ',
      companyTaxNumber: company?.taxNumber,
      currencyCode: company?.currencyCode ?? 'SAR',
      cashierName: cashierName,
      selectedBranchId: resolvedBranchId,
      selectedWarehouseId: resolvedWhId,
      branches: branches,
      warehouses: warehouses,
      categories: scopedCategories,
      products: scopedProducts,
      warehouseStockByProductId: stockByProduct,
      units: units,
      customers: customers,
      selectedCustomerId: _selectedCustomerId,
      paymentMode: _paymentMode,
      selectedDueDate: _selectedDueDate,
      branchCreditSettings: branchCreditSettings,
      canSellCredit: canSellCredit,
      cartItems: _cartItems,
      invoiceDiscountMinor: _invoiceDiscountMinor,
      activeCartCheckoutKey: _activeCartCheckoutKey,
      salesHistory: salesRes.fold((_) => const [], (r) => r),
      cashMovements: cashRes.fold((_) => const [], (r) => r),
      lastPrintedReceipt: _lastPrintedReceipt,
      showUnstockedProducts: _showUnstockedProducts,
      errorMessage: _lastErrorMessage,
      successMessage: _lastSuccessMessage,
    );
  }

  Future<void> _ensureWeightUnitsAllowDecimals(String companyId) async {
    if (companyId.trim().isEmpty) return;
    try {
      final db = ref.read(appDatabaseProvider);
      await db.customStatement(
        "UPDATE units_of_measure SET allow_decimal_qty = 1 WHERE company_id = ? AND code IN ('KG', 'GRM', 'LTR', 'ML');",
        [companyId],
      );
    } catch (_) {
      // Safe fallback
    }
  }

  void selectCustomer(String? customerId) {
    final current = state.valueOrNull;
    if (current == null) return;
    _selectedCustomerId = customerId;
    if (_paymentMode != PosPaymentMode.cash && customerId != null) {
      final customer =
          current.customers.where((c) => c.id == customerId).firstOrNull;
      final days = (customer != null && customer.paymentTermsDays > 0)
          ? customer.paymentTermsDays
          : (current.branchCreditSettings?.defaultDueDays ?? 30);
      _selectedDueDate ??=
          DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch;
    }
    state = AsyncData(
      current.copyWith(
        selectedCustomerId: customerId,
        clearSelectedCustomer: customerId == null,
        selectedDueDate: _selectedDueDate,
        clearMessages: true,
      ),
    );
  }

  void setPaymentMode(PosPaymentMode mode) {
    final current = state.valueOrNull;
    if (current == null) return;
    _paymentMode = mode;
    if (mode == PosPaymentMode.cash) {
      _selectedDueDate = null;
    } else if (_selectedDueDate == null) {
      final customer = _selectedCustomerId == null
          ? null
          : current.customers
              .where((c) => c.id == _selectedCustomerId)
              .firstOrNull;
      final days = (customer != null && customer.paymentTermsDays > 0)
          ? customer.paymentTermsDays
          : (current.branchCreditSettings?.defaultDueDays ?? 30);
      _selectedDueDate =
          DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch;
    }
    state = AsyncData(
      current.copyWith(
        paymentMode: mode,
        selectedDueDate: _selectedDueDate,
        clearDueDate: _selectedDueDate == null,
        clearMessages: true,
      ),
    );
  }

  void setDueDate(int? dueDateMs) {
    final current = state.valueOrNull;
    if (current == null) return;
    _selectedDueDate = dueDateMs;
    state = AsyncData(
      current.copyWith(
        selectedDueDate: dueDateMs,
        clearDueDate: dueDateMs == null,
        clearMessages: true,
      ),
    );
  }

  /// Reloads products, stock, customers, credit settings, and sales history
  /// WITHOUT clearing the active cart, discount, customer, payment mode, or due date.
  Future<void> refreshWorkspacePreservingCart() async {
    final current = state.valueOrNull;
    final user = ref.read(authControllerProvider).valueOrNull;
    final ctx = user?.toAccessContext() ?? _resolveAccessContext();
    _lastErrorMessage = null;
    _lastSuccessMessage = null;
    final refreshed = await _loadWorkspace(
      ctx,
      cashierName: current?.cashierName ?? user?.fullName ?? 'كاشير النظام',
    );
    state = AsyncData(refreshed);
  }

  /// Shows every product in the company instead of only the products stocked in
  /// the selected warehouse, so an item that was never stocked here is reachable
  /// instead of silently vanishing from the grid.
  Future<void> setShowUnstockedProducts(bool show) async {
    if (_showUnstockedProducts == show) return;
    _showUnstockedProducts = show;
    _lastErrorMessage = null;
    _lastSuccessMessage = null;
    ref.invalidateSelf();
  }

  Future<void> selectWarehouse(String warehouseId) async {
    final current = state.valueOrNull;
    if (current == null) return;
    final wh = current.warehouses.where((w) => w.id == warehouseId).firstOrNull;
    if (wh == null) return;

    if (_selectedWarehouseId != wh.id) {
      _cartItems = const [];
      _invoiceDiscountMinor = 0;
      _activeCartCheckoutKey = IdGenerator.newUuidV7();
    }
    _selectedWarehouseId = wh.id;
    _selectedBranchId = wh.branchId;
    _lastErrorMessage = null;
    _lastSuccessMessage = null;
    ref.invalidateSelf();
  }

  void addProductAggregateToCart(
    ProductAggregate aggregate, {
    ProductVariantEntity? variant,
    int? customQuantityScaled,
  }) {
    final current = state.valueOrNull;
    if (current == null || aggregate.variants.isEmpty) return;

    final chosenVariant = variant ?? aggregate.variants.first;
    final baseUnit = current.units
            .where((u) => u.id == aggregate.product.baseUnitId)
            .firstOrNull ??
        (current.units.isNotEmpty
            ? current.units.first
            : UnitOfMeasureEntity(
                id: aggregate.product.baseUnitId,
                companyId: current.companyId,
                code: 'KG',
                nameAr: 'كيلوجرام',
                allowDecimalQty: true,
              ));

    final primaryBarcode = aggregate.barcodes
        .where((b) =>
            b.variantId == chosenVariant.id &&
            b.unitId == baseUnit.id &&
            b.isActive)
        .firstOrNull;

    final effectiveUnitPriceMinor = chosenVariant.salePriceMinor > 0
        ? chosenVariant.salePriceMinor
        : (primaryBarcode?.unitSalePriceMinor ?? 0);

    final addedQtyScaled =
        customQuantityScaled ?? AppConstants.quantityScaleFactor;

    final lineKey = '${chosenVariant.id}_${baseUnit.id}';
    final updated = List<PosCartItem>.from(_cartItems);
    final existingIdx = updated.indexWhere((i) => i.cartLineKey == lineKey);

    if (existingIdx >= 0) {
      final item = updated[existingIdx];
      updated[existingIdx] = item.copyWith(
        quantityScaled: customQuantityScaled ??
            (item.quantityScaled + AppConstants.quantityScaleFactor),
      );
    } else {
      updated.add(
        PosCartItem(
          cartLineKey: lineKey,
          product: aggregate.product,
          variant: chosenVariant,
          unit: baseUnit,
          barcode: primaryBarcode?.barcode,
          conversionFactorScaled: AppConstants.quantityScaleFactor,
          quantityScaled: addedQtyScaled,
          unitPriceMinor: effectiveUnitPriceMinor,
        ),
      );
    }

    _cartItems = updated;
    _lastErrorMessage = null;
    _lastSuccessMessage = null;
    state = AsyncData(
      current.copyWith(cartItems: _cartItems, clearMessages: true),
    );
  }

  /// Sets the exact weight in grams on a cart line when the product price is per Kilogram (1000g = 10,000 scaled).
  /// Example: 250 grams -> quantityScaled = 2500 (0.250 kg).
  void setLineWeightInGrams(String cartLineKey, double grams) {
    if (grams <= 0) {
      removeLine(cartLineKey);
      return;
    }
    final scaled = (grams * 10).round().clamp(1, 999999999);
    updateLineQuantityScaled(cartLineKey, scaled);
  }

  /// Sets the cart line quantity/grams to match a target money amount (e.g., "بن بـ 100 جنيه").
  void setLineByTargetMoneyMinor(String cartLineKey, int targetMoneyMinor) {
    final current = state.valueOrNull;
    if (current == null || targetMoneyMinor <= 0) return;
    final item =
        _cartItems.where((i) => i.cartLineKey == cartLineKey).firstOrNull;
    if (item == null || item.unitPriceMinor <= 0) return;

    final scaled = ((targetMoneyMinor * AppConstants.quantityScaleFactor) /
            item.unitPriceMinor)
        .round()
        .clamp(10, 999999999);
    updateLineQuantityScaled(cartLineKey, scaled);
  }

  /// Updates the unit/kilo sale price on a cart line directly from POS.
  void updateLineUnitPriceMinor(String cartLineKey, int newUnitPriceMinor) {
    final current = state.valueOrNull;
    if (current == null || newUnitPriceMinor < 0) return;
    _cartItems = _cartItems
        .map(
          (i) => i.cartLineKey == cartLineKey
              ? i.copyWith(unitPriceMinor: newUnitPriceMinor)
              : i,
        )
        .toList();
    state = AsyncData(
      current.copyWith(cartItems: _cartItems, clearMessages: true),
    );
  }

  /// Quickly creates a product with its Sale Price and optional opening stock
  /// scoped strictly to the selected POS warehouse, and adds it to the cart.
  Future<void> quickCreateProductInPos({
    required String nameAr,
    required int salePriceMinor,
    int? purchasePriceMinor,
    String? categoryId,
    String? imagePath,
    bool isWeighedByGrams = true,
    bool? isSoldByWeightOrGrams,
    int initialStock = 0,
    int? initialStockCount,
    bool addToCartImmediately = true,
    int initialCartGrams = 250,
  }) async {
    final current = state.valueOrNull;
    if (current == null) return;

    final effectiveWeighed = isSoldByWeightOrGrams ?? isWeighedByGrams;
    final effectiveStock = initialStockCount ?? initialStock;
    final effectiveCostMinor =
        (purchasePriceMinor != null && purchasePriceMinor > 0)
            ? purchasePriceMinor
            : (salePriceMinor * 70) ~/ 100;

    final targetUnit = effectiveWeighed
        ? (current.units.where((u) => u.code == 'KG').firstOrNull ??
            current.units.where((u) => u.code == 'GRM').firstOrNull ??
            current.units.first)
        : (current.units.where((u) => u.code == 'PCS').firstOrNull ??
            current.units.first);

    final sku =
        'RWJ-${(DateTime.now().millisecondsSinceEpoch % 1000000).toString().padLeft(6, '0')}';

    await ref.read(catalogControllerProvider.notifier).createProduct(
          categoryId: categoryId,
          baseUnitId: targetUnit.id,
          baseUnitAllowsDecimals: true,
          sku: sku,
          nameAr: nameAr.trim(),
          imagePath: imagePath,
          purchasePriceMinor: effectiveCostMinor,
          salePriceMinor: salePriceMinor,
          minSalePriceMinor: 0,
          reorderLevelScaled: 50000,
          trackInventory: true,
          hasVariants: false,
          targetWarehouseId: _selectedWarehouseId,
          initialStockScaled: effectiveStock * 10000,
        );

    final ctx = _resolveAccessContext();
    final refreshed = await _loadWorkspace(
      ctx,
      cashierName: current.cashierName,
    );
    state = AsyncData(refreshed);

    if (addToCartImmediately) {
      final createdAgg = refreshed.products
          .where((p) => p.product.sku == sku || p.product.nameAr == nameAr.trim())
          .firstOrNull;
      if (createdAgg != null) {
        addProductAggregateToCart(
          createdAgg,
          customQuantityScaled: effectiveWeighed
              ? (initialCartGrams * 10).clamp(10, 1000000)
              : AppConstants.quantityScaleFactor,
        );
      }
    }
  }

  /// Updates a product's compressed local image path from POS and refreshes grid immediately.
  Future<void> updateProductImageInPos({
    required ProductEntity product,
    String? imagePath,
    bool clearImage = false,
  }) async {
    final current = state.valueOrNull;
    if (current == null) return;

    await ref.read(catalogControllerProvider.notifier).updateProductMetadata(
          product.copyWith(
            imagePath: imagePath,
            clearImagePath: clearImage,
          ),
        );

    final ctx = _resolveAccessContext();
    final refreshed = await _loadWorkspace(
      ctx,
      cashierName: current.cashierName,
    );
    _lastSuccessMessage = clearImage
        ? 'تمت إزالة صورة الصنف (${product.nameAr}).'
        : 'تم حفظ صورة الصنف (${product.nameAr}) من الجهاز بنجاح.';
    state = AsyncData(
      refreshed.copyWith(successMessage: _lastSuccessMessage),
    );
  }

  Future<void> scanBarcodeToCart(String rawBarcode) async {
    final current = state.valueOrNull;
    if (current == null || rawBarcode.trim().isEmpty) return;

    final ctx = _resolveAccessContext();
    final catalogRepo = ref.read(catalogRepositoryProvider);
    final res = await catalogRepo.resolveBarcode(
      accessContext: ctx,
      companyId: current.companyId,
      scannedBarcode: rawBarcode.trim(),
    );

    res.fold(
      (failure) {
        _lastErrorMessage = failure.messageAr;
        _lastSuccessMessage = null;
        state = AsyncData(
          current.copyWith(
            errorMessage: failure.messageAr,
            successMessage: null,
          ),
        );
      },
      (resolved) {
        if (resolved == null) {
          final msg =
              'الباركود غير مسجل في دليل الأصناف (${rawBarcode.trim()}).';
          _lastErrorMessage = msg;
          _lastSuccessMessage = null;
          state = AsyncData(
            current.copyWith(errorMessage: msg, successMessage: null),
          );
          return;
        }
        if (current.selectedWarehouseId != null &&
            !current.products.any((p) => p.product.id == resolved.product.id)) {
          final msg =
              'الصنف (${resolved.product.nameAr}) غير متوفر في المستودع المحدد.';
          _lastErrorMessage = msg;
          _lastSuccessMessage = null;
          state = AsyncData(
            current.copyWith(errorMessage: msg, successMessage: null),
          );
          return;
        }
        final lineKey = '${resolved.variant.id}_${resolved.unit.id}';
        final updated = List<PosCartItem>.from(_cartItems);
        final idx = updated.indexWhere((i) => i.cartLineKey == lineKey);

        if (idx >= 0) {
          final existing = updated[idx];
          updated[idx] = existing.copyWith(
            quantityScaled:
                existing.quantityScaled + AppConstants.quantityScaleFactor,
          );
        } else {
          updated.add(
            PosCartItem(
              cartLineKey: lineKey,
              product: resolved.product,
              variant: resolved.variant,
              unit: resolved.unit,
              barcode: resolved.barcodeEntry.barcode,
              conversionFactorScaled:
                  resolved.barcodeEntry.conversionFactorScaled,
              quantityScaled: AppConstants.quantityScaleFactor,
              unitPriceMinor: resolved.barcodeEntry.unitSalePriceMinor > 0
                  ? resolved.barcodeEntry.unitSalePriceMinor
                  : resolved.variant.salePriceMinor,
            ),
          );
        }

        _cartItems = updated;
        _lastErrorMessage = null;
        _lastSuccessMessage =
            'تمت إضافة (${resolved.product.nameAr} - ${resolved.unit.nameAr}) بالباركود';
        state = AsyncData(
          current.copyWith(
            cartItems: _cartItems,
            errorMessage: null,
            successMessage: _lastSuccessMessage,
          ),
        );
      },
    );
  }

  void updateLineQuantityScaled(String cartLineKey, int newQuantityScaled) {
    final current = state.valueOrNull;
    if (current == null) return;

    if (newQuantityScaled <= 0) {
      removeLine(cartLineKey);
      return;
    }

    _cartItems = _cartItems
        .map(
          (i) => i.cartLineKey == cartLineKey
              ? i.copyWith(quantityScaled: newQuantityScaled)
              : i,
        )
        .toList();
    state = AsyncData(
      current.copyWith(cartItems: _cartItems, clearMessages: true),
    );
  }

  void updateLineDiscountMinor(String cartLineKey, int discountMinor) {
    final current = state.valueOrNull;
    if (current == null) return;

    _cartItems = _cartItems
        .map(
          (i) => i.cartLineKey == cartLineKey
              ? i.copyWith(
                  lineDiscountMinor: discountMinor < 0 ? 0 : discountMinor,
                )
              : i,
        )
        .toList();
    state = AsyncData(
      current.copyWith(cartItems: _cartItems, clearMessages: true),
    );
  }

  void removeLine(String cartLineKey) {
    final current = state.valueOrNull;
    if (current == null) return;

    _cartItems =
        _cartItems.where((i) => i.cartLineKey != cartLineKey).toList();
    state = AsyncData(
      current.copyWith(cartItems: _cartItems, clearMessages: true),
    );
  }

  void setInvoiceDiscountMinor(int invoiceDiscountMinor) {
    final current = state.valueOrNull;
    if (current == null) return;

    _invoiceDiscountMinor = invoiceDiscountMinor < 0 ? 0 : invoiceDiscountMinor;
    state = AsyncData(
      current.copyWith(
        invoiceDiscountMinor: _invoiceDiscountMinor,
        clearMessages: true,
      ),
    );
  }

  void clearCart() {
    final current = state.valueOrNull;
    if (current == null) return;

    _cartItems = const [];
    _invoiceDiscountMinor = 0;
    _selectedDueDate = null;
    _activeCartCheckoutKey = IdGenerator.newUuidV7();
    _lastErrorMessage = null;
    _lastSuccessMessage = null;
    state = AsyncData(
      current.copyWith(
        cartItems: _cartItems,
        invoiceDiscountMinor: 0,
        clearDueDate: true,
        activeCartCheckoutKey: _activeCartCheckoutKey,
        clearMessages: true,
      ),
    );
  }

  Future<void> completeCashCheckout({
    required int paidCashMinor,
    String? notes,
  }) async {
    final current = state.valueOrNull;
    if (current == null || current.isCheckingOut) return;

    final branchId = current.selectedBranchId;
    final warehouseId = current.selectedWarehouseId;
    if (branchId == null || warehouseId == null) {
      state = AsyncData(
        current.copyWith(
          errorMessage: 'يجب اختيار الفرع والمستودع قبل إتمام البيع.',
        ),
      );
      return;
    }

    state = AsyncData(
      current.copyWith(isCheckingOut: true, clearMessages: true),
    );

    final ctx = _resolveAccessContext();
    final useCases = ref.read(managePosUseCasesProvider);
    final res = await useCases.checkoutCashSale(
      accessContext: ctx,
      companyId: current.companyId,
      companyNameAr: current.companyNameAr,
      companyTaxNumber: current.companyTaxNumber,
      branchId: branchId,
      warehouseId: warehouseId,
      cashierNameSnapshot: current.cashierName,
      currencyCode: current.currencyCode,
      cartItems: _cartItems,
      invoiceDiscountMinor: _invoiceDiscountMinor,
      paidCashMinor: paidCashMinor,
      idempotencyKey: _activeCartCheckoutKey,
      customerId: _selectedCustomerId,
      paymentMode: _paymentMode,
      dueDate: _paymentMode == PosPaymentMode.cash ? null : _selectedDueDate,
      notes: notes,
    );

    await res.fold(
      (failure) async {
        _lastErrorMessage = failure.messageAr;
        _lastSuccessMessage = null;
        state = AsyncData(
          current.copyWith(
            isCheckingOut: false,
            errorMessage: failure.messageAr,
          ),
        );
      },
      (outcome) async {
        _cartItems = const [];
        _invoiceDiscountMinor = 0;
        _paymentMode = PosPaymentMode.cash;
        _selectedDueDate = null;
        _activeCartCheckoutKey = IdGenerator.newUuidV7();
        _lastPrintedReceipt = outcome.receipt ?? _lastPrintedReceipt;
        _lastErrorMessage = null;
        _lastSuccessMessage = outcome.printWarningAr != null
            ? 'تم حفظ الفاتورة ${outcome.invoice.invoiceNumber} بنجاح (${outcome.printWarningAr})'
            : 'تم إتمام البيع وحفظ الفاتورة ${outcome.invoice.invoiceNumber} (${outcome.invoice.paymentStatus}).';
        ref.invalidate(inventoryControllerProvider);
        ref.invalidate(customersControllerProvider);
        ref.invalidateSelf();
      },
    );
  }

  Future<void> createReturn({
    required String originalInvoiceId,
    required List<ReturnLineInput> returnLines,
    required String reason,
  }) async {
    final current = state.valueOrNull;
    if (current == null) return;

    final ctx = _resolveAccessContext();
    final useCases = ref.read(managePosUseCasesProvider);
    final res = await useCases.processSalesReturn(
      accessContext: ctx,
      companyId: current.companyId,
      companyNameAr: current.companyNameAr,
      companyTaxNumber: current.companyTaxNumber,
      originalInvoiceId: originalInvoiceId,
      cashierNameSnapshot: current.cashierName,
      returnLines: returnLines,
      idempotencyKey: IdGenerator.newUuidV7(),
      notes: reason,
    );

    await res.fold(
      (failure) async {
        _lastErrorMessage = failure.messageAr;
        _lastSuccessMessage = null;
        state = AsyncData(current.copyWith(errorMessage: failure.messageAr));
      },
      (outcome) async {
        _lastPrintedReceipt = outcome.receipt ?? _lastPrintedReceipt;
        _lastErrorMessage = null;
        _lastSuccessMessage =
            'تم إصدار إشعار المرتجع ${outcome.invoice.invoiceNumber} وإرجاع المخزون والنقدية.';
        ref.invalidate(inventoryControllerProvider);
        ref.invalidateSelf();
      },
    );
  }

  Future<void> voidInvoice({
    required String invoiceId,
    required String reason,
  }) async {
    final current = state.valueOrNull;
    if (current == null) return;

    final ctx = _resolveAccessContext();
    final useCases = ref.read(managePosUseCasesProvider);
    final res = await useCases.voidSalesInvoice(
      accessContext: ctx,
      companyId: current.companyId,
      invoiceId: invoiceId,
      voidReason: reason,
      idempotencyKey: IdGenerator.newUuidV7(),
    );

    await res.fold(
      (failure) async {
        _lastErrorMessage = failure.messageAr;
        _lastSuccessMessage = null;
        state = AsyncData(current.copyWith(errorMessage: failure.messageAr));
      },
      (voided) async {
        _lastErrorMessage = null;
        _lastSuccessMessage =
            'تم إلغاء الفاتورة ${voided.invoiceNumber} وعكس حركات المخزون والصندوق.';
        ref.invalidate(inventoryControllerProvider);
        ref.invalidateSelf();
      },
    );
  }

  Future<void> reprintReceipt(SalesInvoiceEntity invoice) async {
    final current = state.valueOrNull;
    if (current == null) return;

    final useCases = ref.read(managePosUseCasesProvider);
    final res = await useCases.reprintReceipt(
      invoice: invoice,
      companyNameAr: current.companyNameAr,
      companyTaxNumber: current.companyTaxNumber,
    );

    res.fold(
      (failure) {
        state = AsyncData(current.copyWith(errorMessage: failure.messageAr));
      },
      (receipt) {
        _lastPrintedReceipt = receipt;
        state = AsyncData(
          current.copyWith(
            lastPrintedReceipt: receipt,
            successMessage:
                'تمت إعادة طباعة إيصال الفاتورة ${invoice.invoiceNumber}',
          ),
        );
      },
    );
  }
}
