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
import 'package:bizflow/features/inventory/data/repositories/inventory_repository_impl.dart';
import 'package:bizflow/features/inventory/domain/entities/inventory_entities.dart';
import 'package:bizflow/features/inventory/domain/repositories/i_inventory_repository.dart';
import 'package:bizflow/features/inventory/domain/usecases/manage_inventory_usecases.dart';

final inventoryRepositoryProvider = Provider<IInventoryRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return InventoryRepositoryImpl(db);
});

final manageInventoryUseCasesProvider =
    Provider<ManageInventoryUseCases>((ref) {
  final repo = ref.watch(inventoryRepositoryProvider);
  return ManageInventoryUseCases(repo);
});

class InventoryState {
  final String companyId;
  final String? selectedWarehouseId;
  final bool onlyLowStock;
  final List<BranchEntity> branches;
  final List<WarehouseEntity> warehouses;
  final List<CategoryEntity> categories;
  final List<ProductAggregate> products;
  final List<UnitOfMeasureEntity> units;
  final List<WarehouseStockBalanceEntity> balances;
  final List<StockMovementEntity> movements;
  final List<StocktakingSessionEntity> stocktakingSessions;
  final List<StockTransferEntity> transfers;
  final WarehouseReconciliationReport? lastReconciliationReport;

  const InventoryState({
    required this.companyId,
    this.selectedWarehouseId,
    this.onlyLowStock = false,
    required this.branches,
    required this.warehouses,
    this.categories = const [],
    required this.products,
    required this.units,
    required this.balances,
    required this.movements,
    required this.stocktakingSessions,
    required this.transfers,
    this.lastReconciliationReport,
  });

  int get lowStockAlertsCount =>
      balances.where((b) => b.isBelowReorderThreshold).length;

  int get inTransitTransfersCount => transfers
      .where((t) => t.status == StockTransferStatus.dispatched)
      .length;
}

final inventoryControllerProvider =
    AsyncNotifierProvider<InventoryController, InventoryState>(
  InventoryController.new,
);

class InventoryController extends AsyncNotifier<InventoryState> {
  String? _selectedWarehouseId;
  bool _onlyLowStock = false;
  WarehouseReconciliationReport? _lastReconciliation;

  AccessContext _resolveAccessContext() {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user != null) {
      return user.toAccessContext();
    }
    return const AccessContext.unauthenticated();
  }

  @override
  Future<InventoryState> build() async {
    final user = ref.watch(authControllerProvider).valueOrNull;
    final ctx = user?.toAccessContext() ?? _resolveAccessContext();
    return _loadInventoryState(ctx);
  }

  Future<InventoryState> _loadInventoryState(AccessContext ctx) async {
    final companyId = ctx.actorCompanyId;
    final companyRepo = ref.read(companyRepositoryProvider);
    final catalogRepo = ref.read(catalogRepositoryProvider);
    final invRepo = ref.read(inventoryRepositoryProvider);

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
    );
    final unitsRes = await catalogRepo.getUnits(
      accessContext: ctx,
      companyId: companyId,
    );

    final branches = branchesRes.fold((_) => <BranchEntity>[], (r) => r);
    final warehouses = warehousesRes.fold((_) => <WarehouseEntity>[], (r) => r);
    final categories = categoriesRes
        .fold((_) => <CategoryEntity>[], (r) => r)
        .where((c) => c.isActive)
        .toList();
    final products = productsRes.fold((_) => <ProductAggregate>[], (r) => r);
    final units = unitsRes.fold((_) => <UnitOfMeasureEntity>[], (r) => r);

    final balancesRes = await invRepo.getStockBalances(
      accessContext: ctx,
      companyId: companyId,
      warehouseId: _selectedWarehouseId,
      onlyLowStock: _onlyLowStock,
    );
    final movementsRes = await invRepo.getStockMovements(
      accessContext: ctx,
      companyId: companyId,
      warehouseId: _selectedWarehouseId,
    );
    final stocktakingRes = await invRepo.getStocktakingSessions(
      accessContext: ctx,
      companyId: companyId,
      warehouseId: _selectedWarehouseId,
    );
    final transfersRes = await invRepo.getStockTransfers(
      accessContext: ctx,
      companyId: companyId,
      warehouseId: _selectedWarehouseId,
    );

    return InventoryState(
      companyId: companyId,
      selectedWarehouseId: _selectedWarehouseId,
      onlyLowStock: _onlyLowStock,
      branches: branches,
      warehouses: warehouses,
      categories: categories,
      products: products,
      units: units,
      balances: balancesRes.fold((_) => <WarehouseStockBalanceEntity>[], (r) => r),
      movements: movementsRes.fold((_) => <StockMovementEntity>[], (r) => r),
      stocktakingSessions:
          stocktakingRes.fold((_) => <StocktakingSessionEntity>[], (r) => r),
      transfers: transfersRes.fold((_) => <StockTransferEntity>[], (r) => r),
      lastReconciliationReport: _lastReconciliation,
    );
  }

  Future<void> filterByWarehouse(String? warehouseId) async {
    _selectedWarehouseId = warehouseId;
    final ctx = _resolveAccessContext();
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => _loadInventoryState(ctx));
  }

  Future<void> toggleLowStockFilter(bool onlyLowStock) async {
    _onlyLowStock = onlyLowStock;
    final ctx = _resolveAccessContext();
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => _loadInventoryState(ctx));
  }

  Future<void> recordReceiptOrIssue({
    required String branchId,
    required String warehouseId,
    required String productId,
    required String variantId,
    required String unitId,
    required bool isReceipt,
    required int conversionFactorScaled,
    required int enteredQuantityScaled,
    int unitCostMinor = 0,
    String? reasonNote,
    String? customIdempotencyKey,
  }) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageInventoryUseCasesProvider);
    final res = await useCases.recordReceiptOrIssue(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      branchId: branchId,
      warehouseId: warehouseId,
      productId: productId,
      variantId: variantId,
      unitId: unitId,
      isReceipt: isReceipt,
      conversionFactorScaled: conversionFactorScaled,
      enteredQuantityScaled: enteredQuantityScaled,
      unitCostMinor: unitCostMinor,
      idempotencyKey: customIdempotencyKey ?? IdGenerator.newUuidV7(),
      reasonNote: reasonNote,
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});
    state = await AsyncValue.guard(() => _loadInventoryState(ctx));
  }

  Future<void> recordAuthorizedAdjustment({
    required String branchId,
    required String warehouseId,
    required String productId,
    required String variantId,
    required String unitId,
    required bool isAddition,
    bool isAuthorizedCorrection = false,
    required int conversionFactorScaled,
    required int enteredQuantityScaled,
    required String reasonNote,
    String? customIdempotencyKey,
  }) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageInventoryUseCasesProvider);
    final res = await useCases.recordAuthorizedAdjustment(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      branchId: branchId,
      warehouseId: warehouseId,
      productId: productId,
      variantId: variantId,
      unitId: unitId,
      isAddition: isAddition,
      isAuthorizedCorrection: isAuthorizedCorrection,
      conversionFactorScaled: conversionFactorScaled,
      enteredQuantityScaled: enteredQuantityScaled,
      reasonNote: reasonNote,
      idempotencyKey: customIdempotencyKey ?? IdGenerator.newUuidV7(),
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});
    state = await AsyncValue.guard(() => _loadInventoryState(ctx));
  }

  Future<void> startStocktakingSession({
    required String branchId,
    required String warehouseId,
    required String sessionNumber,
    String? notes,
  }) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageInventoryUseCasesProvider);
    final res = await useCases.startStocktakingSession(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      branchId: branchId,
      warehouseId: warehouseId,
      sessionNumber: sessionNumber,
      notes: notes,
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});
    state = await AsyncValue.guard(() => _loadInventoryState(ctx));
  }

  Future<void> updateStocktakingCount({
    required String sessionId,
    required String variantId,
    required int countedQtyScaled,
    String? reasonNote,
  }) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageInventoryUseCasesProvider);
    final res = await useCases.recordStocktakingCount(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      sessionId: sessionId,
      variantId: variantId,
      countedQtyScaled: countedQtyScaled,
      reasonNote: reasonNote,
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});
    state = await AsyncValue.guard(() => _loadInventoryState(ctx));
  }

  Future<void> finalizeStocktakingSession({
    required String sessionId,
  }) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageInventoryUseCasesProvider);
    final res = await useCases.finalizeStocktakingSession(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      sessionId: sessionId,
      idempotencyKey: 'st_complete_$sessionId',
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});
    state = await AsyncValue.guard(() => _loadInventoryState(ctx));
  }

  Future<void> cancelStocktakingSession({
    required String sessionId,
    required String reasonNote,
  }) async {
    final ctx = _resolveAccessContext();
    final repo = ref.read(inventoryRepositoryProvider);
    final res = await repo.cancelStocktakingSession(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      sessionId: sessionId,
      reasonNote: reasonNote,
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});
    state = await AsyncValue.guard(() => _loadInventoryState(ctx));
  }

  Future<void> createTransferDraft({
    required String transferNumber,
    required String sourceBranchId,
    required String sourceWarehouseId,
    required String destinationBranchId,
    required String destinationWarehouseId,
    required List<StockTransferDraftItemInput> items,
    String? notes,
  }) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageInventoryUseCasesProvider);
    final res = await useCases.createTransferDraft(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      transferNumber: transferNumber,
      sourceBranchId: sourceBranchId,
      sourceWarehouseId: sourceWarehouseId,
      destinationBranchId: destinationBranchId,
      destinationWarehouseId: destinationWarehouseId,
      items: items,
      idempotencyKey: 'tr_draft_${transferNumber.trim().toUpperCase()}',
      notes: notes,
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});
    state = await AsyncValue.guard(() => _loadInventoryState(ctx));
  }

  Future<void> dispatchTransfer(String transferId) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageInventoryUseCasesProvider);
    final res = await useCases.dispatchTransfer(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      transferId: transferId,
      idempotencyKey: 'tr_dispatch_$transferId',
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});
    state = await AsyncValue.guard(() => _loadInventoryState(ctx));
  }

  Future<void> confirmTransferReceipt(String transferId) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageInventoryUseCasesProvider);
    final res = await useCases.confirmTransferReceipt(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      transferId: transferId,
      idempotencyKey: 'tr_receive_$transferId',
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});
    state = await AsyncValue.guard(() => _loadInventoryState(ctx));
  }

  Future<void> cancelTransfer({
    required String transferId,
    required String reasonNote,
  }) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageInventoryUseCasesProvider);
    final res = await useCases.cancelTransfer(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      transferId: transferId,
      reasonNote: reasonNote,
      idempotencyKey: 'tr_cancel_$transferId',
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});
    state = await AsyncValue.guard(() => _loadInventoryState(ctx));
  }

  Future<WarehouseReconciliationReport> reconcileWarehouse(
    String warehouseId,
  ) async {
    final ctx = _resolveAccessContext();
    final repo = ref.read(inventoryRepositoryProvider);
    final res = await repo.reconcileWarehouseStockBalances(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      warehouseId: warehouseId,
    );
    final report = res.fold((failure) => throw Exception(failure.messageAr), (r) => r);
    _lastReconciliation = report;
    state = await AsyncValue.guard(() => _loadInventoryState(ctx));
    return report;
  }
}
