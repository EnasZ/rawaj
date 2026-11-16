import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/catalog_and_products/presentation/controllers/catalog_controller.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:bizflow/features/inventory/presentation/controllers/inventory_controller.dart';
import 'package:bizflow/features/restaurant_and_cafe/data/repositories/restaurant_repository_impl.dart';
import 'package:bizflow/features/restaurant_and_cafe/domain/entities/restaurant_entities.dart';
import 'package:bizflow/features/restaurant_and_cafe/domain/repositories/i_restaurant_repository.dart';

final restaurantRepositoryProvider = Provider<IRestaurantRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final invRepo = ref.watch(inventoryRepositoryProvider);
  return RestaurantRepositoryImpl(db, invRepo);
});

class RestaurantWorkspaceState {
  final String companyId;
  final String currencyCode;
  final String selectedBranchId;
  final String selectedWarehouseId;
  final List<BranchEntity> branches;
  final List<WarehouseEntity> warehouses;
  final List<ProductAggregate> menuProducts;
  final List<UnitOfMeasureEntity> units;
  final List<DiningTableEntity> tables;
  final List<RestaurantOrderEntity> activeOrders;
  final List<RestaurantOrderEntity> recentOrders;
  final RestaurantOrderEntity? selectedOrder;
  final List<ProductRecipeEntity> recipes;
  final RestaurantOperationalReportEntity? operationalReport;
  final String? feedbackMessage;
  final String? errorMessage;

  const RestaurantWorkspaceState({
    required this.companyId,
    required this.currencyCode,
    required this.selectedBranchId,
    required this.selectedWarehouseId,
    required this.branches,
    required this.warehouses,
    required this.menuProducts,
    required this.units,
    required this.tables,
    required this.activeOrders,
    required this.recentOrders,
    this.selectedOrder,
    required this.recipes,
    this.operationalReport,
    this.feedbackMessage,
    this.errorMessage,
  });

  RestaurantWorkspaceState copyWith({
    String? selectedBranchId,
    String? selectedWarehouseId,
    List<DiningTableEntity>? tables,
    List<RestaurantOrderEntity>? activeOrders,
    List<RestaurantOrderEntity>? recentOrders,
    RestaurantOrderEntity? selectedOrder,
    bool clearSelectedOrder = false,
    List<ProductRecipeEntity>? recipes,
    RestaurantOperationalReportEntity? operationalReport,
    String? feedbackMessage,
    bool clearFeedback = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return RestaurantWorkspaceState(
      companyId: companyId,
      currencyCode: currencyCode,
      selectedBranchId: selectedBranchId ?? this.selectedBranchId,
      selectedWarehouseId: selectedWarehouseId ?? this.selectedWarehouseId,
      branches: branches,
      warehouses: warehouses,
      menuProducts: menuProducts,
      units: units,
      tables: tables ?? this.tables,
      activeOrders: activeOrders ?? this.activeOrders,
      recentOrders: recentOrders ?? this.recentOrders,
      selectedOrder:
          clearSelectedOrder ? null : (selectedOrder ?? this.selectedOrder),
      recipes: recipes ?? this.recipes,
      operationalReport: operationalReport ?? this.operationalReport,
      feedbackMessage:
          clearFeedback ? null : (feedbackMessage ?? this.feedbackMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final restaurantControllerProvider =
    AsyncNotifierProvider<RestaurantController, RestaurantWorkspaceState>(
  RestaurantController.new,
);

class RestaurantController extends AsyncNotifier<RestaurantWorkspaceState> {
  String? _selectedBranchId;
  String? _selectedWarehouseId;
  String? _selectedOrderId;

  AccessContext? _buildAccessContext() {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return null;
    return AccessContext(
      actorUserId: user.id,
      actorCompanyId: user.companyId,
      roleCode: user.roleCode,
      isActorActive: user.isActive,
      grantedPermissions: user.permissions.toSet(),
      permittedBranchIds: user.permittedBranchIds.toSet(),
    );
  }

  @override
  Future<RestaurantWorkspaceState> build() async {
    final user = await ref.watch(authControllerProvider.future);
    final companyState = await ref.watch(companyControllerProvider.future);
    final activeCompany = companyState.activeCompany;

    if (user == null || activeCompany == null) {
      return const RestaurantWorkspaceState(
        companyId: '',
        currencyCode: 'SAR',
        selectedBranchId: '',
        selectedWarehouseId: '',
        branches: [],
        warehouses: [],
        menuProducts: [],
        units: [],
        tables: [],
        activeOrders: [],
        recentOrders: [],
        recipes: [],
      );
    }

    final accessContext = AccessContext(
      actorUserId: user.id,
      actorCompanyId: user.companyId,
      roleCode: user.roleCode,
      isActorActive: user.isActive,
      grantedPermissions: user.permissions.toSet(),
      permittedBranchIds: user.permittedBranchIds.toSet(),
    );

    final permittedBranches = companyState.branches
        .where((b) => b.isActive && accessContext.canAccessBranch(b.id))
        .toList();

    if (permittedBranches.isEmpty) {
      return RestaurantWorkspaceState(
        companyId: activeCompany.id,
        currencyCode: activeCompany.baseCurrency,
        selectedBranchId: '',
        selectedWarehouseId: '',
        branches: const [],
        warehouses: const [],
        menuProducts: const [],
        units: const [],
        tables: const [],
        activeOrders: const [],
        recentOrders: const [],
        recipes: const [],
      );
    }

    final branchId = (_selectedBranchId != null &&
            permittedBranches.any((b) => b.id == _selectedBranchId))
        ? _selectedBranchId!
        : permittedBranches.first.id;
    _selectedBranchId = branchId;

    final branchWarehouses = companyState.warehouses
        .where((w) => w.isActive && w.branchId == branchId)
        .toList();
    final warehouseId = (_selectedWarehouseId != null &&
            branchWarehouses.any((w) => w.id == _selectedWarehouseId))
        ? _selectedWarehouseId!
        : (branchWarehouses.isNotEmpty ? branchWarehouses.first.id : '');
    _selectedWarehouseId = warehouseId;

    final catalogRepo = ref.watch(catalogRepositoryProvider);
    final restRepo = ref.watch(restaurantRepositoryProvider);

    final productsRes = await catalogRepo.searchProducts(
      accessContext: accessContext,
      companyId: activeCompany.id,
      filter: const ProductFilterQuery(activeOnly: true),
    );
    final unitsRes = await catalogRepo.getUnits(
      accessContext: accessContext,
      companyId: activeCompany.id,
    );
    final tablesRes = await restRepo.getDiningTables(
      accessContext: accessContext,
      companyId: activeCompany.id,
      branchId: branchId,
    );
    final recentOrdersRes = await restRepo.getOrders(
      accessContext: accessContext,
      companyId: activeCompany.id,
      branchId: branchId,
      onlyActive: false,
    );
    final recipesRes = await restRepo.getRecipes(
      accessContext: accessContext,
      companyId: activeCompany.id,
      warehouseIdForCosting: warehouseId,
    );
    final reportRes = await restRepo.getRestaurantReport(
      accessContext: accessContext,
      companyId: activeCompany.id,
      branchId: branchId,
    );

    final recentOrders = recentOrdersRes.getOrElse((_) => const []);
    final activeOrders =
        recentOrders.where((o) => o.status.isActive).toList();

    RestaurantOrderEntity? selectedOrder;
    if (_selectedOrderId != null) {
      selectedOrder =
          recentOrders.where((o) => o.id == _selectedOrderId).firstOrNull;
    }
    selectedOrder ??= activeOrders.firstOrNull;
    _selectedOrderId = selectedOrder?.id;

    return RestaurantWorkspaceState(
      companyId: activeCompany.id,
      currencyCode: activeCompany.baseCurrency,
      selectedBranchId: branchId,
      selectedWarehouseId: warehouseId,
      branches: permittedBranches,
      warehouses: branchWarehouses,
      menuProducts: productsRes.getOrElse((_) => const []),
      units: unitsRes.getOrElse((_) => const []),
      tables: tablesRes.getOrElse((_) => const []),
      activeOrders: activeOrders,
      recentOrders: recentOrders,
      selectedOrder: selectedOrder,
      recipes: recipesRes.getOrElse((_) => const []),
      operationalReport: reportRes.fold((_) => null, (r) => r),
    );
  }

  Future<void> selectBranch(String branchId) async {
    _selectedBranchId = branchId;
    _selectedWarehouseId = null;
    _selectedOrderId = null;
    ref.invalidateSelf();
  }

  void selectOrder(String orderId) {
    final current = state.valueOrNull;
    if (current == null) return;
    _selectedOrderId = orderId;
    final found =
        current.recentOrders.where((o) => o.id == orderId).firstOrNull;
    state = AsyncData(
      current.copyWith(
        selectedOrder: found,
        clearError: true,
        clearFeedback: true,
      ),
    );
  }

  Future<void> upsertTable({
    required String code,
    required String nameAr,
    required String sectionNameAr,
    required int capacity,
  }) async {
    final current = state.valueOrNull;
    final ctx = _buildAccessContext();
    if (current == null || ctx == null) return;

    final repo = ref.read(restaurantRepositoryProvider);
    final res = await repo.upsertDiningTable(
      accessContext: ctx,
      companyId: current.companyId,
      branchId: current.selectedBranchId,
      code: code,
      nameAr: nameAr,
      sectionNameAr: sectionNameAr,
      capacity: capacity,
    );

    res.fold(
      (f) => state = AsyncData(
        current.copyWith(errorMessage: f.messageAr, clearFeedback: true),
      ),
      (_) => ref.invalidateSelf(),
    );
  }

  Future<void> openNewOrder({
    required RestaurantOrderType orderType,
    String? tableId,
    int guestCount = 1,
    String? customerName,
    String? customerPhone,
    String? notes,
  }) async {
    final current = state.valueOrNull;
    final ctx = _buildAccessContext();
    final user = ref.read(authControllerProvider).valueOrNull;
    if (current == null || ctx == null || user == null) return;

    final repo = ref.read(restaurantRepositoryProvider);
    final res = await repo.openOrder(
      accessContext: ctx,
      companyId: current.companyId,
      branchId: current.selectedBranchId,
      warehouseId: current.selectedWarehouseId,
      orderType: orderType,
      tableId: tableId,
      guestCount: guestCount,
      customerName: customerName,
      customerPhone: customerPhone,
      waiterNameSnapshot: user.fullName,
      currencyCode: current.currencyCode,
      idempotencyKey: IdGenerator.newUuidV7(),
      notes: notes,
    );

    res.fold(
      (f) => state = AsyncData(
        current.copyWith(errorMessage: f.messageAr, clearFeedback: true),
      ),
      (created) {
        _selectedOrderId = created.id;
        ref.invalidateSelf();
      },
    );
  }

  Future<void> addItemToSelectedOrder({
    required String productId,
    required String variantId,
    required String unitId,
    required int quantityScaled,
    int lineDiscountMinor = 0,
    String kitchenStation = 'MAIN_KITCHEN',
    String? specialNotes,
    List<OrderItemModifierInput> modifiers = const [],
  }) async {
    final current = state.valueOrNull;
    final ctx = _buildAccessContext();
    final order = current?.selectedOrder;
    if (current == null || ctx == null || order == null) return;

    final repo = ref.read(restaurantRepositoryProvider);
    final res = await repo.addOrderItem(
      accessContext: ctx,
      companyId: current.companyId,
      orderId: order.id,
      productId: productId,
      variantId: variantId,
      unitId: unitId,
      quantityScaled: quantityScaled,
      lineDiscountMinor: lineDiscountMinor,
      kitchenStation: kitchenStation,
      specialNotes: specialNotes,
      modifiers: modifiers,
    );

    res.fold(
      (f) => state = AsyncData(
        current.copyWith(errorMessage: f.messageAr, clearFeedback: true),
      ),
      (_) => ref.invalidateSelf(),
    );
  }

  Future<void> updateOrderItemQuantity({
    required String orderItemId,
    required int newQuantityScaled,
  }) async {
    final current = state.valueOrNull;
    final ctx = _buildAccessContext();
    final order = current?.selectedOrder;
    if (current == null || ctx == null || order == null) return;

    final repo = ref.read(restaurantRepositoryProvider);
    final res = await repo.updateOrderItemQuantity(
      accessContext: ctx,
      companyId: current.companyId,
      orderId: order.id,
      orderItemId: orderItemId,
      newQuantityScaled: newQuantityScaled,
    );

    res.fold(
      (f) => state = AsyncData(
        current.copyWith(errorMessage: f.messageAr, clearFeedback: true),
      ),
      (_) => ref.invalidateSelf(),
    );
  }

  Future<void> fireOrderToKitchen(String orderId) async {
    final current = state.valueOrNull;
    final ctx = _buildAccessContext();
    if (current == null || ctx == null) return;

    final repo = ref.read(restaurantRepositoryProvider);
    final res = await repo.fireOrderToKitchen(
      accessContext: ctx,
      companyId: current.companyId,
      orderId: orderId,
      idempotencyKey: 'fire_${orderId}_${DateTime.now().millisecondsSinceEpoch}',
    );

    res.fold(
      (f) => state = AsyncData(
        current.copyWith(errorMessage: f.messageAr, clearFeedback: true),
      ),
      (_) {
        ref.invalidate(inventoryControllerProvider);
        ref.invalidateSelf();
      },
    );
  }

  Future<void> advanceKitchenItemStatus({
    required String orderId,
    required String orderItemId,
    required KitchenPrepStatus newStatus,
  }) async {
    final current = state.valueOrNull;
    final ctx = _buildAccessContext();
    if (current == null || ctx == null) return;

    final repo = ref.read(restaurantRepositoryProvider);
    final res = await repo.updateKitchenItemStatus(
      accessContext: ctx,
      companyId: current.companyId,
      orderId: orderId,
      orderItemId: orderItemId,
      newStatus: newStatus,
    );

    res.fold(
      (f) => state = AsyncData(
        current.copyWith(errorMessage: f.messageAr, clearFeedback: true),
      ),
      (_) => ref.invalidateSelf(),
    );
  }

  Future<void> settleBillSplit({
    required String orderId,
    required String splitLabelAr,
    required List<BillSplitItemInput> splitItems,
    int additionalDiscountMinor = 0,
    required int paidCashMinor,
  }) async {
    final current = state.valueOrNull;
    final ctx = _buildAccessContext();
    final user = ref.read(authControllerProvider).valueOrNull;
    if (current == null || ctx == null || user == null) return;

    final repo = ref.read(restaurantRepositoryProvider);
    final res = await repo.settleOrderBillSplit(
      accessContext: ctx,
      companyId: current.companyId,
      orderId: orderId,
      cashierNameSnapshot: user.fullName,
      splitLabelAr: splitLabelAr,
      splitItems: splitItems,
      additionalDiscountMinor: additionalDiscountMinor,
      paidCashMinor: paidCashMinor,
      idempotencyKey: IdGenerator.newUuidV7(),
    );

    res.fold(
      (f) => state = AsyncData(
        current.copyWith(errorMessage: f.messageAr, clearFeedback: true),
      ),
      (_) {
        ref.invalidate(inventoryControllerProvider);
        ref.invalidateSelf();
      },
    );
  }

  Future<void> mergeOrders({
    required String sourceOrderId,
    required String targetOrderId,
  }) async {
    final current = state.valueOrNull;
    final ctx = _buildAccessContext();
    if (current == null || ctx == null) return;

    final repo = ref.read(restaurantRepositoryProvider);
    final res = await repo.mergeOrders(
      accessContext: ctx,
      companyId: current.companyId,
      sourceOrderId: sourceOrderId,
      targetOrderId: targetOrderId,
      idempotencyKey: 'merge_${sourceOrderId}_into_$targetOrderId',
    );

    res.fold(
      (f) => state = AsyncData(
        current.copyWith(errorMessage: f.messageAr, clearFeedback: true),
      ),
      (mergedTarget) {
        _selectedOrderId = mergedTarget.id;
        ref.invalidateSelf();
      },
    );
  }

  Future<void> transferOrderTable({
    required String orderId,
    required String targetTableId,
  }) async {
    final current = state.valueOrNull;
    final ctx = _buildAccessContext();
    if (current == null || ctx == null) return;

    final repo = ref.read(restaurantRepositoryProvider);
    final res = await repo.transferOrderTable(
      accessContext: ctx,
      companyId: current.companyId,
      orderId: orderId,
      targetTableId: targetTableId,
    );

    res.fold(
      (f) => state = AsyncData(
        current.copyWith(errorMessage: f.messageAr, clearFeedback: true),
      ),
      (updatedOrder) {
        _selectedOrderId = updatedOrder.id;
        ref.invalidateSelf();
      },
    );
  }

  Future<void> cancelOrderItem({
    required String orderId,
    required String orderItemId,
    required String reason,
    required bool wasPreparedAndWasted,
  }) async {
    final current = state.valueOrNull;
    final ctx = _buildAccessContext();
    if (current == null || ctx == null) return;

    final repo = ref.read(restaurantRepositoryProvider);
    final res = await repo.cancelOrderItem(
      accessContext: ctx,
      companyId: current.companyId,
      orderId: orderId,
      orderItemId: orderItemId,
      cancellationReason: reason,
      wasPreparedAndWasted: wasPreparedAndWasted,
      idempotencyKey: 'cancel_item_$orderItemId',
    );

    res.fold(
      (f) => state = AsyncData(
        current.copyWith(errorMessage: f.messageAr, clearFeedback: true),
      ),
      (_) {
        ref.invalidate(inventoryControllerProvider);
        ref.invalidateSelf();
      },
    );
  }

  Future<void> cancelEntireOrder({
    required String orderId,
    required String reason,
    required bool wasPreparedAndWasted,
  }) async {
    final current = state.valueOrNull;
    final ctx = _buildAccessContext();
    if (current == null || ctx == null) return;

    final repo = ref.read(restaurantRepositoryProvider);
    final res = await repo.cancelEntireOrder(
      accessContext: ctx,
      companyId: current.companyId,
      orderId: orderId,
      cancellationReason: reason,
      wasPreparedAndWasted: wasPreparedAndWasted,
      idempotencyKey: 'cancel_order_$orderId',
    );

    res.fold(
      (f) => state = AsyncData(
        current.copyWith(errorMessage: f.messageAr, clearFeedback: true),
      ),
      (_) {
        ref.invalidate(inventoryControllerProvider);
        ref.invalidateSelf();
      },
    );
  }

  Future<void> saveRecipe({
    required String productId,
    required String variantId,
    required String nameAr,
    required int yieldQuantityScaled,
    String? prepNotes,
    required List<RecipeIngredientInput> ingredients,
  }) async {
    final current = state.valueOrNull;
    final ctx = _buildAccessContext();
    if (current == null || ctx == null) return;

    final repo = ref.read(restaurantRepositoryProvider);
    final res = await repo.saveProductRecipe(
      accessContext: ctx,
      companyId: current.companyId,
      productId: productId,
      variantId: variantId,
      nameAr: nameAr,
      yieldQuantityScaled: yieldQuantityScaled,
      prepNotes: prepNotes,
      ingredients: ingredients,
      warehouseIdForCosting: current.selectedWarehouseId,
    );

    res.fold(
      (f) => state = AsyncData(
        current.copyWith(errorMessage: f.messageAr, clearFeedback: true),
      ),
      (_) => ref.invalidateSelf(),
    );
  }

  Future<void> recordWaste({
    required String wasteType,
    required String productId,
    required String variantId,
    required String unitId,
    required int conversionFactorScaled,
    required int quantityScaled,
    required String reasonCode,
    String? reasonNote,
  }) async {
    final current = state.valueOrNull;
    final ctx = _buildAccessContext();
    if (current == null || ctx == null) return;

    final repo = ref.read(restaurantRepositoryProvider);
    final res = await repo.recordKitchenWaste(
      accessContext: ctx,
      companyId: current.companyId,
      branchId: current.selectedBranchId,
      warehouseId: current.selectedWarehouseId,
      wasteType: wasteType,
      productId: productId,
      variantId: variantId,
      unitId: unitId,
      conversionFactorScaled: conversionFactorScaled,
      quantityScaled: quantityScaled,
      reasonCode: reasonCode,
      reasonNote: reasonNote,
      idempotencyKey: IdGenerator.newUuidV7(),
    );

    res.fold(
      (f) => state = AsyncData(
        current.copyWith(errorMessage: f.messageAr, clearFeedback: true),
      ),
      (_) {
        ref.invalidate(inventoryControllerProvider);
        ref.invalidateSelf();
      },
    );
  }
}
