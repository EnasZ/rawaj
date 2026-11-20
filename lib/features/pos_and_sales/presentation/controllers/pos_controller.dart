import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/catalog_and_products/presentation/controllers/catalog_controller.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:bizflow/features/customers/domain/entities/customer_entities.dart';
import 'package:bizflow/features/customers/presentation/controllers/customers_controller.dart';
import 'package:bizflow/features/inventory/presentation/controllers/inventory_controller.dart';
import 'package:bizflow/features/pos_and_sales/data/repositories/pos_repository_impl.dart';
import 'package:bizflow/features/pos_and_sales/domain/entities/pos_entities.dart';
import 'package:bizflow/features/pos_and_sales/domain/repositories/i_pos_repository.dart';
import 'package:bizflow/features/pos_and_sales/domain/services/i_receipt_printer_service.dart';
import 'package:bizflow/features/pos_and_sales/domain/usecases/manage_pos_usecases.dart';

final receiptPrinterServiceProvider =
    Provider<LocalThermalReceiptPrinterService>((ref) {
  return LocalThermalReceiptPrinterService();
});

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
  final List<UnitOfMeasureEntity> units;
  final List<CustomerEntity> customers;
  final String? selectedCustomerId;
  final PosPaymentMode paymentMode;
  final List<PosCartItem> cartItems;
  final int invoiceDiscountMinor;
  final String activeCartCheckoutKey;
  final List<SalesInvoiceEntity> salesHistory;
  final List<CashMovementEntity> cashMovements;
  final ReceiptDocument? lastPrintedReceipt;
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
    this.units = const [],
    this.customers = const [],
    this.selectedCustomerId,
    this.paymentMode = PosPaymentMode.cash,
    this.cartItems = const [],
    this.invoiceDiscountMinor = 0,
    required this.activeCartCheckoutKey,
    this.salesHistory = const [],
    this.cashMovements = const [],
    this.lastPrintedReceipt,
    this.isCheckingOut = false,
    this.errorMessage,
    this.successMessage,
  });

  PosCartTotals get totals => PosCartTotals.calculate(
        items: cartItems,
        invoiceDiscountMinor: invoiceDiscountMinor,
      );

  PosState copyWith({
    String? selectedBranchId,
    String? selectedWarehouseId,
    List<BranchEntity>? branches,
    List<WarehouseEntity>? warehouses,
    List<CategoryEntity>? categories,
    List<ProductAggregate>? products,
    List<UnitOfMeasureEntity>? units,
    List<CustomerEntity>? customers,
    String? selectedCustomerId,
    bool clearSelectedCustomer = false,
    PosPaymentMode? paymentMode,
    List<PosCartItem>? cartItems,
    int? invoiceDiscountMinor,
    String? activeCartCheckoutKey,
    List<SalesInvoiceEntity>? salesHistory,
    List<CashMovementEntity>? cashMovements,
    ReceiptDocument? lastPrintedReceipt,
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
      units: units ?? this.units,
      customers: customers ?? this.customers,
      selectedCustomerId: clearSelectedCustomer
          ? null
          : (selectedCustomerId ?? this.selectedCustomerId),
      paymentMode: paymentMode ?? this.paymentMode,
      cartItems: cartItems ?? this.cartItems,
      invoiceDiscountMinor: invoiceDiscountMinor ?? this.invoiceDiscountMinor,
      activeCartCheckoutKey:
          activeCartCheckoutKey ?? this.activeCartCheckoutKey,
      salesHistory: salesHistory ?? this.salesHistory,
      cashMovements: cashMovements ?? this.cashMovements,
      lastPrintedReceipt: lastPrintedReceipt ?? this.lastPrintedReceipt,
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
  String? _selectedCustomerId;
  PosPaymentMode _paymentMode = PosPaymentMode.cash;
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
    return _loadWorkspace(ctx, cashierName: user?.fullName ?? 'كاشير النظام');
  }

  Future<PosState> _loadWorkspace(
    AccessContext ctx, {
    required String cashierName,
  }) async {
    final companyId = ctx.actorCompanyId;
    final companyRepo = ref.read(companyRepositoryProvider);
    final catalogRepo = ref.read(catalogRepositoryProvider);
    final posRepo = ref.read(posRepositoryProvider);

    final companiesRes = await companyRepo.getAllCompanies();
    final branchesRes = await companyRepo.getBranchesByCompany(
      companyId,
      accessContext: ctx,
    );
    final warehousesRes = await companyRepo.getWarehousesByCompany(
      companyId,
      accessContext: ctx,
    );
    final categoriesRes = await catalogRepo.getCategories(
      accessContext: ctx,
      companyId: companyId,
    );
    final productsRes = await catalogRepo.searchProducts(
      accessContext: ctx,
      companyId: companyId,
      filter: const ProductFilterQuery(activeOnly: true),
    );
    final unitsRes = await catalogRepo.getUnits(
      accessContext: ctx,
      companyId: companyId,
    );

    final companies = companiesRes.fold((_) => <CompanyEntity>[], (r) => r);
    final company = companies.where((c) => c.id == companyId).firstOrNull;
    final branches =
        branchesRes.fold((_) => <BranchEntity>[], (r) => r).where((b) => b.isActive).toList();
    final warehouses =
        warehousesRes.fold((_) => <WarehouseEntity>[], (r) => r).where((w) => w.isActive).toList();
    final categories = categoriesRes
        .fold((_) => <CategoryEntity>[], (r) => r)
        .where((c) => c.isActive)
        .toList();
    final products = productsRes.fold((_) => <ProductAggregate>[], (r) => r);
    final units = unitsRes.fold((_) => <UnitOfMeasureEntity>[], (r) => r);

    final resolvedWhId = _selectedWarehouseId ??
        (warehouses.isNotEmpty ? warehouses.first.id : null);
    final selectedWh =
        warehouses.where((w) => w.id == resolvedWhId).firstOrNull;
    final resolvedBranchId =
        selectedWh?.branchId ?? _selectedBranchId ?? (branches.isNotEmpty ? branches.first.id : null);

    _selectedWarehouseId = resolvedWhId;
    _selectedBranchId = resolvedBranchId;

    final customersRepo = ref.read(customersRepositoryProvider);
    final customersRes = await customersRepo.listCustomers(
      accessContext: ctx,
      companyId: companyId,
    );
    final customers = customersRes.fold((_) => <CustomerEntity>[], (r) => r);

    final salesRes = await posRepo.getSalesHistory(
      accessContext: ctx,
      companyId: companyId,
      branchId: resolvedBranchId,
    );
    final cashRes = await posRepo.getCashMovements(
      accessContext: ctx,
      companyId: companyId,
      branchId: resolvedBranchId,
    );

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
      categories: categories,
      products: products,
      units: units,
      customers: customers,
      selectedCustomerId: _selectedCustomerId,
      paymentMode: _paymentMode,
      cartItems: _cartItems,
      invoiceDiscountMinor: _invoiceDiscountMinor,
      activeCartCheckoutKey: _activeCartCheckoutKey,
      salesHistory: salesRes.fold((_) => const [], (r) => r),
      cashMovements: cashRes.fold((_) => const [], (r) => r),
      lastPrintedReceipt: _lastPrintedReceipt,
      errorMessage: _lastErrorMessage,
      successMessage: _lastSuccessMessage,
    );
  }

  void selectCustomer(String? customerId) {
    final current = state.valueOrNull;
    if (current == null) return;
    _selectedCustomerId = customerId;
    state = AsyncData(
      current.copyWith(
        selectedCustomerId: customerId,
        clearSelectedCustomer: customerId == null,
        clearMessages: true,
      ),
    );
  }

  void setPaymentMode(PosPaymentMode mode) {
    final current = state.valueOrNull;
    if (current == null) return;
    _paymentMode = mode;
    state = AsyncData(
      current.copyWith(paymentMode: mode, clearMessages: true),
    );
  }

  Future<void> selectWarehouse(String warehouseId) async {
    final current = state.valueOrNull;
    if (current == null) return;
    final wh = current.warehouses.where((w) => w.id == warehouseId).firstOrNull;
    if (wh == null) return;

    _selectedWarehouseId = wh.id;
    _selectedBranchId = wh.branchId;
    _lastErrorMessage = null;
    _lastSuccessMessage = null;
    ref.invalidateSelf();
  }

  void addProductAggregateToCart(
    ProductAggregate aggregate, {
    ProductVariantEntity? variant,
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
                code: 'PCS',
                nameAr: 'قطعة',
              ));

    final primaryBarcode = aggregate.barcodes
        .where((b) =>
            b.variantId == chosenVariant.id &&
            b.unitId == baseUnit.id &&
            b.isActive)
        .firstOrNull;

    final lineKey = '${chosenVariant.id}_${baseUnit.id}';
    final updated = List<PosCartItem>.from(_cartItems);
    final existingIdx = updated.indexWhere((i) => i.cartLineKey == lineKey);

    if (existingIdx >= 0) {
      final item = updated[existingIdx];
      updated[existingIdx] = item.copyWith(
        quantityScaled: item.quantityScaled + AppConstants.quantityScaleFactor,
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
          quantityScaled: AppConstants.quantityScaleFactor,
          unitPriceMinor: chosenVariant.salePriceMinor,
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
      (f) {
        _lastErrorMessage = f.messageAr;
        _lastSuccessMessage = null;
        state = AsyncData(
          current.copyWith(errorMessage: f.messageAr, successMessage: null),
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
    _activeCartCheckoutKey = IdGenerator.newUuidV7();
    _lastErrorMessage = null;
    _lastSuccessMessage = null;
    state = AsyncData(
      current.copyWith(
        cartItems: _cartItems,
        invoiceDiscountMinor: 0,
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
