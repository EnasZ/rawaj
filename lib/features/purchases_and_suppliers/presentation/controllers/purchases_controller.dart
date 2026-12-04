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
import 'package:bizflow/features/inventory/presentation/controllers/inventory_controller.dart';
import 'package:bizflow/features/purchases_and_suppliers/data/repositories/purchases_repository_impl.dart';
import 'package:bizflow/features/purchases_and_suppliers/domain/entities/purchase_entities.dart';
import 'package:bizflow/features/purchases_and_suppliers/domain/repositories/i_purchases_repository.dart';
import 'package:bizflow/features/purchases_and_suppliers/domain/usecases/manage_purchases_usecases.dart';

final purchasesRepositoryProvider = Provider<IPurchasesRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final inventoryRepo = ref.watch(inventoryRepositoryProvider);
  return PurchasesRepositoryImpl(db, inventoryRepo);
});

final managePurchasesUseCasesProvider =
    Provider<ManagePurchasesUseCases>((ref) {
  return ManagePurchasesUseCases(ref.watch(purchasesRepositoryProvider));
});

class PurchasesState {
  final String companyId;
  final String currencyCode;
  final String? selectedBranchId;
  final String? selectedWarehouseId;
  final String? selectedSupplierId;
  final List<BranchEntity> branches;
  final List<WarehouseEntity> warehouses;
  final List<SupplierEntity> suppliers;
  final List<SupplierEntity> allAccessibleSuppliers;
  final List<ProductAggregate> products;
  final List<UnitOfMeasureEntity> units;
  final List<PurchaseLineDraft> draftLines;
  final int invoiceDiscountMinor;
  final int additionalCostsMinor;
  final String activeDraftIdempotencyKey;
  final PurchaseFilterQuery historyFilter;
  final List<PurchaseInvoiceEntity> purchaseHistory;
  final List<SupplierPaymentEntity> supplierPayments;
  final bool isSubmitting;
  final String? errorMessage;
  final String? successMessage;

  const PurchasesState({
    required this.companyId,
    this.currencyCode = 'SAR',
    this.selectedBranchId,
    this.selectedWarehouseId,
    this.selectedSupplierId,
    this.branches = const [],
    this.warehouses = const [],
    this.suppliers = const [],
    this.allAccessibleSuppliers = const [],
    this.products = const [],
    this.units = const [],
    this.draftLines = const [],
    this.invoiceDiscountMinor = 0,
    this.additionalCostsMinor = 0,
    required this.activeDraftIdempotencyKey,
    this.historyFilter = const PurchaseFilterQuery(),
    this.purchaseHistory = const [],
    this.supplierPayments = const [],
    this.isSubmitting = false,
    this.errorMessage,
    this.successMessage,
  });

  PurchaseTotals get draftTotals => PurchaseTotals.calculate(
        items: draftLines,
        invoiceDiscountMinor: invoiceDiscountMinor,
        additionalCostsMinor: additionalCostsMinor,
      );

  int get totalSuppliersOutstandingMinor =>
      suppliers.fold(0, (sum, s) => sum + s.currentBalanceMinor);

  int get branchSuppliersOutstandingMinor =>
      suppliers.fold(0, (sum, s) => sum + s.branchBalanceMinor);

  int get pendingDraftInvoicesCount => purchaseHistory
      .where((p) => p.status == PurchaseInvoiceStatus.draft)
      .length;

  PurchasesState copyWith({
    String? selectedBranchId,
    String? selectedWarehouseId,
    String? selectedSupplierId,
    List<BranchEntity>? branches,
    List<WarehouseEntity>? warehouses,
    List<SupplierEntity>? suppliers,
    List<SupplierEntity>? allAccessibleSuppliers,
    List<ProductAggregate>? products,
    List<UnitOfMeasureEntity>? units,
    List<PurchaseLineDraft>? draftLines,
    int? invoiceDiscountMinor,
    int? additionalCostsMinor,
    String? activeDraftIdempotencyKey,
    PurchaseFilterQuery? historyFilter,
    List<PurchaseInvoiceEntity>? purchaseHistory,
    List<SupplierPaymentEntity>? supplierPayments,
    bool? isSubmitting,
    String? errorMessage,
    String? successMessage,
    bool clearMessages = false,
  }) {
    return PurchasesState(
      companyId: companyId,
      currencyCode: currencyCode,
      selectedBranchId: selectedBranchId ?? this.selectedBranchId,
      selectedWarehouseId: selectedWarehouseId ?? this.selectedWarehouseId,
      selectedSupplierId: selectedSupplierId ?? this.selectedSupplierId,
      branches: branches ?? this.branches,
      warehouses: warehouses ?? this.warehouses,
      suppliers: suppliers ?? this.suppliers,
      allAccessibleSuppliers:
          allAccessibleSuppliers ?? this.allAccessibleSuppliers,
      products: products ?? this.products,
      units: units ?? this.units,
      draftLines: draftLines ?? this.draftLines,
      invoiceDiscountMinor: invoiceDiscountMinor ?? this.invoiceDiscountMinor,
      additionalCostsMinor: additionalCostsMinor ?? this.additionalCostsMinor,
      activeDraftIdempotencyKey:
          activeDraftIdempotencyKey ?? this.activeDraftIdempotencyKey,
      historyFilter: historyFilter ?? this.historyFilter,
      purchaseHistory: purchaseHistory ?? this.purchaseHistory,
      supplierPayments: supplierPayments ?? this.supplierPayments,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage:
          clearMessages ? null : (errorMessage ?? this.errorMessage),
      successMessage:
          clearMessages ? null : (successMessage ?? this.successMessage),
    );
  }
}

final purchasesControllerProvider =
    AsyncNotifierProvider<PurchasesController, PurchasesState>(
  PurchasesController.new,
);

class PurchasesController extends AsyncNotifier<PurchasesState> {
  String? _selectedBranchId;
  String? _selectedWarehouseId;
  String? _selectedSupplierId;
  List<PurchaseLineDraft> _draftLines = const [];
  int _invoiceDiscountMinor = 0;
  int _additionalCostsMinor = 0;
  String _activeDraftIdempotencyKey = IdGenerator.newUuidV7();
  PurchaseFilterQuery _historyFilter = const PurchaseFilterQuery();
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
  Future<PurchasesState> build() async {
    final user = ref.watch(authControllerProvider).valueOrNull;
    final ctx = user?.toAccessContext() ?? _resolveAccessContext();
    return _loadWorkspace(ctx);
  }

  Future<PurchasesState> _loadWorkspace(AccessContext ctx) async {
    final companyId = ctx.actorCompanyId;
    final companyRepo = ref.read(companyRepositoryProvider);
    final catalogRepo = ref.read(catalogRepositoryProvider);
    final purchasesRepo = ref.read(purchasesRepositoryProvider);

    final companiesRes = await companyRepo.getAllCompanies();
    final branchesRes = await companyRepo.getBranchesByCompany(
      companyId,
      accessContext: ctx,
    );
    final warehousesRes = await companyRepo.getWarehousesByCompany(
      companyId,
      accessContext: ctx,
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
    final branches = branchesRes
        .fold((_) => <BranchEntity>[], (r) => r)
        .where((b) => b.isActive)
        .toList();
    final warehouses = warehousesRes
        .fold((_) => <WarehouseEntity>[], (r) => r)
        .where((w) => w.isActive)
        .toList();
    final resolvedWhId = _selectedWarehouseId ??
        (warehouses.isNotEmpty ? warehouses.first.id : null);
    final selectedWh =
        warehouses.where((w) => w.id == resolvedWhId).firstOrNull;
    final resolvedBranchId = selectedWh?.branchId ??
        _selectedBranchId ??
        (branches.isNotEmpty ? branches.first.id : null);

    final allSuppliersRes = await purchasesRepo.getSuppliers(
      accessContext: ctx,
      companyId: companyId,
    );
    final branchSuppliersRes = await purchasesRepo.getSuppliers(
      accessContext: ctx,
      companyId: companyId,
      branchId: resolvedBranchId,
    );
    final allAccessibleSuppliers =
        allSuppliersRes.fold((_) => <SupplierEntity>[], (r) => r);
    final suppliers =
        branchSuppliersRes.fold((_) => <SupplierEntity>[], (r) => r);
    final products =
        productsRes.fold((_) => <ProductAggregate>[], (r) => r);
    final units =
        unitsRes.fold((_) => <UnitOfMeasureEntity>[], (r) => r);

    final validSelectedSupplier = _selectedSupplierId != null &&
            suppliers.any((s) => s.id == _selectedSupplierId)
        ? _selectedSupplierId
        : null;
    final resolvedSupplierId = validSelectedSupplier ??
        (suppliers.where((s) => s.isActive).isNotEmpty
            ? suppliers.where((s) => s.isActive).first.id
            : null);

    _selectedWarehouseId = resolvedWhId;
    _selectedBranchId = resolvedBranchId;
    _selectedSupplierId = resolvedSupplierId;

    final historyRes = await purchasesRepo.getPurchaseInvoices(
      accessContext: ctx,
      companyId: companyId,
      filter: _historyFilter,
    );
    final paymentsRes = await purchasesRepo.getSupplierPayments(
      accessContext: ctx,
      companyId: companyId,
      supplierId: _historyFilter.supplierId,
    );

    return PurchasesState(
      companyId: companyId,
      currencyCode: company?.currencyCode ?? 'SAR',
      selectedBranchId: resolvedBranchId,
      selectedWarehouseId: resolvedWhId,
      selectedSupplierId: resolvedSupplierId,
      branches: branches,
      warehouses: warehouses,
      suppliers: suppliers,
      allAccessibleSuppliers: allAccessibleSuppliers,
      products: products,
      units: units,
      draftLines: _draftLines,
      invoiceDiscountMinor: _invoiceDiscountMinor,
      additionalCostsMinor: _additionalCostsMinor,
      activeDraftIdempotencyKey: _activeDraftIdempotencyKey,
      historyFilter: _historyFilter,
      purchaseHistory: historyRes.fold((_) => const [], (r) => r),
      supplierPayments: paymentsRes.fold((_) => const [], (r) => r),
      errorMessage: _lastErrorMessage,
      successMessage: _lastSuccessMessage,
    );
  }

  Future<void> refreshWorkspace() async {
    final ctx = _resolveAccessContext();
    final updated = await _loadWorkspace(ctx);
    state = AsyncData(updated);
  }

  void selectReceivingWarehouse(String warehouseId) {
    final current = state.valueOrNull;
    if (current == null) return;
    final wh = current.warehouses.where((w) => w.id == warehouseId).firstOrNull;
    if (wh == null) return;
    _selectedWarehouseId = wh.id;
    _selectedBranchId = wh.branchId;
    _lastErrorMessage = null;
    _lastSuccessMessage = null;
    refreshWorkspace();
  }

  void selectBranch(String branchId) {
    final current = state.valueOrNull;
    if (current == null) return;
    _selectedBranchId = branchId;
    final branchWh =
        current.warehouses.where((w) => w.branchId == branchId).firstOrNull;
    if (branchWh != null) {
      _selectedWarehouseId = branchWh.id;
    }
    _lastErrorMessage = null;
    _lastSuccessMessage = null;
    refreshWorkspace();
  }

  void selectSupplierForDraft(String supplierId) {
    final current = state.valueOrNull;
    if (current == null) return;
    _selectedSupplierId = supplierId;
    state = AsyncData(
      current.copyWith(
        selectedSupplierId: supplierId,
        clearMessages: true,
      ),
    );
  }

  void updateHistoryFilter(PurchaseFilterQuery filter) {
    _historyFilter = filter;
    _lastErrorMessage = null;
    _lastSuccessMessage = null;
    ref.invalidateSelf();
  }

  void addProductToDraft(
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

    final key = '${chosenVariant.id}_${baseUnit.id}';
    final updated = List<PurchaseLineDraft>.from(_draftLines);
    final idx = updated.indexWhere((l) => l.draftLineKey == key);

    if (idx >= 0) {
      final existing = updated[idx];
      updated[idx] = existing.copyWith(
        quantityScaled:
            existing.quantityScaled + AppConstants.quantityScaleFactor,
      );
    } else {
      updated.add(
        PurchaseLineDraft(
          draftLineKey: key,
          product: aggregate.product,
          variant: chosenVariant,
          unit: baseUnit,
          conversionFactorScaled: AppConstants.quantityScaleFactor,
          quantityScaled: AppConstants.quantityScaleFactor,
          unitCostMinor: chosenVariant.purchasePriceMinor,
          taxRateBps: aggregate.product.taxRateBps,
          isTaxInclusive: false,
        ),
      );
    }

    _draftLines = updated;
    state = AsyncData(
      current.copyWith(draftLines: _draftLines, clearMessages: true),
    );
  }

  void updateDraftLineQuantityScaled(String draftLineKey, int quantityScaled) {
    final current = state.valueOrNull;
    if (current == null) return;

    if (quantityScaled <= 0) {
      removeDraftLine(draftLineKey);
      return;
    }

    _draftLines = _draftLines
        .map(
          (l) => l.draftLineKey == draftLineKey
              ? l.copyWith(quantityScaled: quantityScaled)
              : l,
        )
        .toList();
    state = AsyncData(
      current.copyWith(draftLines: _draftLines, clearMessages: true),
    );
  }

  void updateDraftLineCostAndDiscount({
    required String draftLineKey,
    required int unitCostMinor,
    required int lineDiscountMinor,
  }) {
    final current = state.valueOrNull;
    if (current == null) return;

    _draftLines = _draftLines
        .map(
          (l) => l.draftLineKey == draftLineKey
              ? l.copyWith(
                  unitCostMinor: unitCostMinor < 0 ? 0 : unitCostMinor,
                  lineDiscountMinor:
                      lineDiscountMinor < 0 ? 0 : lineDiscountMinor,
                )
              : l,
        )
        .toList();
    state = AsyncData(
      current.copyWith(draftLines: _draftLines, clearMessages: true),
    );
  }

  void removeDraftLine(String draftLineKey) {
    final current = state.valueOrNull;
    if (current == null) return;

    _draftLines =
        _draftLines.where((l) => l.draftLineKey != draftLineKey).toList();
    state = AsyncData(
      current.copyWith(draftLines: _draftLines, clearMessages: true),
    );
  }

  void setDraftAdjustments({
    int? invoiceDiscountMinor,
    int? additionalCostsMinor,
  }) {
    final current = state.valueOrNull;
    if (current == null) return;

    if (invoiceDiscountMinor != null) {
      _invoiceDiscountMinor =
          invoiceDiscountMinor < 0 ? 0 : invoiceDiscountMinor;
    }
    if (additionalCostsMinor != null) {
      _additionalCostsMinor =
          additionalCostsMinor < 0 ? 0 : additionalCostsMinor;
    }
    state = AsyncData(
      current.copyWith(
        invoiceDiscountMinor: _invoiceDiscountMinor,
        additionalCostsMinor: _additionalCostsMinor,
        clearMessages: true,
      ),
    );
  }

  void clearDraft() {
    final current = state.valueOrNull;
    if (current == null) return;

    _draftLines = const [];
    _invoiceDiscountMinor = 0;
    _additionalCostsMinor = 0;
    _activeDraftIdempotencyKey = IdGenerator.newUuidV7();
    state = AsyncData(
      current.copyWith(
        draftLines: _draftLines,
        invoiceDiscountMinor: 0,
        additionalCostsMinor: 0,
        activeDraftIdempotencyKey: _activeDraftIdempotencyKey,
        clearMessages: true,
      ),
    );
  }

  Future<void> createSupplier({
    required String code,
    required String nameAr,
    String? nameEn,
    String? phone,
    String? taxNumber,
    String? address,
    int openingBalanceMinor = 0,
    String? notes,
    List<String>? branchIds,
  }) async {
    final current = state.valueOrNull;
    if (current == null) return;

    final ctx = _resolveAccessContext();
    final useCases = ref.read(managePurchasesUseCasesProvider);
    final res = await useCases.createSupplier(
      accessContext: ctx,
      companyId: current.companyId,
      code: code,
      nameAr: nameAr,
      nameEn: nameEn,
      phone: phone,
      taxNumber: taxNumber,
      address: address,
      currencyCode: current.currencyCode,
      openingBalanceMinor: openingBalanceMinor,
      notes: notes,
      branchIds: branchIds ??
          (current.selectedBranchId != null
              ? [current.selectedBranchId!]
              : null),
    );

    res.fold(
      (f) {
        _lastErrorMessage = f.messageAr;
        _lastSuccessMessage = null;
        state = AsyncData(current.copyWith(errorMessage: f.messageAr));
      },
      (supplier) {
        _selectedSupplierId = supplier.id;
        _lastErrorMessage = null;
        _lastSuccessMessage =
            'تم تسجيل المورد (${supplier.nameAr}) بنجاح بكود ${supplier.code}.';
        ref.invalidateSelf();
      },
    );
  }

  Future<void> setSupplierBranches({
    required String supplierId,
    required List<String> branchIds,
  }) async {
    final current = state.valueOrNull;
    if (current == null) return;

    final ctx = _resolveAccessContext();
    final useCases = ref.read(managePurchasesUseCasesProvider);
    final res = await useCases.setSupplierBranches(
      accessContext: ctx,
      companyId: current.companyId,
      supplierId: supplierId,
      branchIds: branchIds,
    );

    res.fold(
      (f) {
        _lastErrorMessage = f.messageAr;
        _lastSuccessMessage = null;
        state = AsyncData(current.copyWith(errorMessage: f.messageAr));
      },
      (supplier) {
        _lastErrorMessage = null;
        _lastSuccessMessage =
            'تم تحديث فروع المورد (${supplier.nameAr}) بنجاح.';
        ref.invalidateSelf();
      },
    );
  }

  Future<void> submitPurchaseInvoice({
    required bool receiveImmediately,
    required int paidAmountMinor,
    String? supplierReferenceNumber,
    String? notes,
  }) async {
    final current = state.valueOrNull;
    if (current == null || current.isSubmitting) return;

    final branchId = current.selectedBranchId;
    final warehouseId = current.selectedWarehouseId;
    final supplierId = current.selectedSupplierId;

    if (branchId == null || warehouseId == null || supplierId == null) {
      state = AsyncData(
        current.copyWith(
          errorMessage:
              'يرجى اختيار المورد ومستودع الاستلام قبل حفظ فاتورة المشتريات.',
        ),
      );
      return;
    }

    state = AsyncData(
      current.copyWith(isSubmitting: true, clearMessages: true),
    );

    final ctx = _resolveAccessContext();
    final useCases = ref.read(managePurchasesUseCasesProvider);
    final res = await useCases.createPurchaseInvoice(
      accessContext: ctx,
      companyId: current.companyId,
      branchId: branchId,
      warehouseId: warehouseId,
      supplierId: supplierId,
      supplierReferenceNumber: supplierReferenceNumber,
      currencyCode: current.currencyCode,
      lines: _draftLines,
      invoiceDiscountMinor: _invoiceDiscountMinor,
      additionalCostsMinor: _additionalCostsMinor,
      paidAmountMinor: paidAmountMinor,
      receiveImmediately: receiveImmediately,
      idempotencyKey: _activeDraftIdempotencyKey,
      notes: notes,
    );

    await res.fold(
      (f) async {
        _lastErrorMessage = f.messageAr;
        _lastSuccessMessage = null;
        state = AsyncData(
          current.copyWith(isSubmitting: false, errorMessage: f.messageAr),
        );
      },
      (invoice) async {
        _draftLines = const [];
        _invoiceDiscountMinor = 0;
        _additionalCostsMinor = 0;
        _activeDraftIdempotencyKey = IdGenerator.newUuidV7();
        _lastErrorMessage = null;
        _lastSuccessMessage = receiveImmediately
            ? 'تم حفظ فاتورة المشتريات ${invoice.invoiceNumber} واستلام البضاعة بالمستودع وتحديث رصيد المورد.'
            : 'تم حفظ فاتورة المشتريات ${invoice.invoiceNumber} كمسودة بانتظار الاستلام.';
        ref.invalidate(inventoryControllerProvider);
        ref.invalidateSelf();
      },
    );
  }

  Future<void> receiveDraftInvoice(String invoiceId) async {
    final current = state.valueOrNull;
    if (current == null) return;

    final ctx = _resolveAccessContext();
    final useCases = ref.read(managePurchasesUseCasesProvider);
    final res = await useCases.receivePurchaseInvoice(
      accessContext: ctx,
      companyId: current.companyId,
      invoiceId: invoiceId,
      receiveIdempotencyKey: IdGenerator.newUuidV7(),
      notes: 'تأكيد استلام مخزني لفاتورة المشتريات',
    );

    await res.fold(
      (f) async {
        _lastErrorMessage = f.messageAr;
        _lastSuccessMessage = null;
        state = AsyncData(current.copyWith(errorMessage: f.messageAr));
      },
      (received) async {
        _lastErrorMessage = null;
        _lastSuccessMessage =
            'تم استلام بضاعة الفاتورة ${received.invoiceNumber} في المستودع لمرة واحدة وتحديث التكلفة ورصيد المورد.';
        ref.invalidate(inventoryControllerProvider);
        ref.invalidateSelf();
      },
    );
  }

  Future<void> createPurchaseReturn({
    required String originalInvoiceId,
    required List<PurchaseReturnLineInput> returnLines,
    required String reason,
  }) async {
    final current = state.valueOrNull;
    if (current == null) return;

    final ctx = _resolveAccessContext();
    final useCases = ref.read(managePurchasesUseCasesProvider);
    final res = await useCases.createPurchaseReturn(
      accessContext: ctx,
      companyId: current.companyId,
      originalInvoiceId: originalInvoiceId,
      returnLines: returnLines,
      idempotencyKey: IdGenerator.newUuidV7(),
      notes: reason,
    );

    await res.fold(
      (f) async {
        _lastErrorMessage = f.messageAr;
        _lastSuccessMessage = null;
        state = AsyncData(current.copyWith(errorMessage: f.messageAr));
      },
      (retInv) async {
        _lastErrorMessage = null;
        _lastSuccessMessage =
            'تم إصدار إشعار مرتجع المشتريات ${retInv.invoiceNumber} وخصم المخزون وتخفيض مديونية المورد.';
        ref.invalidate(inventoryControllerProvider);
        ref.invalidateSelf();
      },
    );
  }

  Future<void> recordSupplierPayment({
    required String supplierId,
    String? purchaseInvoiceId,
    required int amountMinor,
    required SupplierPaymentMethod paymentMethod,
    String? referenceNumber,
    String? notes,
  }) async {
    final current = state.valueOrNull;
    if (current == null) return;

    final branchId = current.selectedBranchId ??
        (current.branches.isNotEmpty ? current.branches.first.id : null);
    if (branchId == null) return;

    final ctx = _resolveAccessContext();
    final useCases = ref.read(managePurchasesUseCasesProvider);
    final res = await useCases.recordSupplierPayment(
      accessContext: ctx,
      companyId: current.companyId,
      branchId: branchId,
      supplierId: supplierId,
      purchaseInvoiceId: purchaseInvoiceId,
      amountMinor: amountMinor,
      paymentMethod: paymentMethod,
      referenceNumber: referenceNumber,
      idempotencyKey: IdGenerator.newUuidV7(),
      notes: notes,
    );

    await res.fold(
      (f) async {
        _lastErrorMessage = f.messageAr;
        _lastSuccessMessage = null;
        state = AsyncData(current.copyWith(errorMessage: f.messageAr));
      },
      (payment) async {
        _lastErrorMessage = null;
        _lastSuccessMessage =
            'تم تسجيل سند الصرف للمورد برقم ${payment.paymentNumber} وتحديث الرصيد المستحق.';
        ref.invalidateSelf();
      },
    );
  }
}
