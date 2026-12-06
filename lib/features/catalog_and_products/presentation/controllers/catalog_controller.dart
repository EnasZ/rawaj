import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/catalog_and_products/data/repositories/catalog_repository_impl.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/catalog_and_products/domain/repositories/i_catalog_repository.dart';
import 'package:bizflow/features/catalog_and_products/domain/usecases/manage_catalog_usecases.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';

final catalogRepositoryProvider = Provider<ICatalogRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return CatalogRepositoryImpl(db);
});

final manageCatalogUseCasesProvider = Provider<ManageCatalogUseCases>((ref) {
  final repo = ref.watch(catalogRepositoryProvider);
  return ManageCatalogUseCases(repo);
});

class CatalogState {
  final String companyId;
  final List<WarehouseEntity> warehouses;
  final List<CategoryEntity> categories;
  final List<UnitOfMeasureEntity> units;
  final List<ProductAggregate> products;
  final ProductFilterQuery filterQuery;
  final BarcodeResolutionResult? lastResolvedBarcode;

  const CatalogState({
    required this.companyId,
    this.warehouses = const [],
    required this.categories,
    required this.units,
    required this.products,
    required this.filterQuery,
    this.lastResolvedBarcode,
  });

  CatalogState copyWith({
    String? companyId,
    List<WarehouseEntity>? warehouses,
    List<CategoryEntity>? categories,
    List<UnitOfMeasureEntity>? units,
    List<ProductAggregate>? products,
    ProductFilterQuery? filterQuery,
    BarcodeResolutionResult? lastResolvedBarcode,
    bool clearLastResolvedBarcode = false,
  }) {
    return CatalogState(
      companyId: companyId ?? this.companyId,
      warehouses: warehouses ?? this.warehouses,
      categories: categories ?? this.categories,
      units: units ?? this.units,
      products: products ?? this.products,
      filterQuery: filterQuery ?? this.filterQuery,
      lastResolvedBarcode: clearLastResolvedBarcode
          ? null
          : (lastResolvedBarcode ?? this.lastResolvedBarcode),
    );
  }
}

final catalogControllerProvider =
    AsyncNotifierProvider<CatalogController, CatalogState>(
  CatalogController.new,
);

class CatalogController extends AsyncNotifier<CatalogState> {
  ProductFilterQuery _currentFilter = const ProductFilterQuery();

  AccessContext _resolveAccessContext() {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user != null) {
      return user.toAccessContext();
    }
    return const AccessContext.unauthenticated();
  }

  @override
  Future<CatalogState> build() async {
    final user = ref.watch(authControllerProvider).valueOrNull;
    final ctx = user?.toAccessContext() ?? _resolveAccessContext();
    return _loadCatalog(ctx, _currentFilter);
  }

  Future<CatalogState> _loadCatalog(
    AccessContext accessContext,
    ProductFilterQuery filter,
  ) async {
    final repo = ref.read(catalogRepositoryProvider);
    final companyRepo = ref.read(companyRepositoryProvider);
    final companyId = accessContext.actorCompanyId;

    final results = await Future.wait([
      repo.getCategories(accessContext: accessContext, companyId: companyId),
      repo.getUnits(accessContext: accessContext, companyId: companyId),
      repo.searchProducts(
        accessContext: accessContext,
        companyId: companyId,
        filter: filter,
      ),
      companyRepo.getWarehousesByCompany(
        companyId,
        accessContext: accessContext,
      ),
    ]);

    final categories = (results[0] as dynamic).fold(
      (l) => <CategoryEntity>[],
      (r) => r as List<CategoryEntity>,
    ) as List<CategoryEntity>;
    final units = (results[1] as dynamic).fold(
      (l) => <UnitOfMeasureEntity>[],
      (r) => r as List<UnitOfMeasureEntity>,
    ) as List<UnitOfMeasureEntity>;
    final products = (results[2] as dynamic).fold(
      (l) => <ProductAggregate>[],
      (r) => r as List<ProductAggregate>,
    ) as List<ProductAggregate>;
    final warehouses = ((results[3] as dynamic).fold(
      (l) => <WarehouseEntity>[],
      (r) => r as List<WarehouseEntity>,
    ) as List<WarehouseEntity>)
        .where((w) => w.isActive)
        .toList();

    return CatalogState(
      companyId: companyId,
      warehouses: warehouses,
      categories: categories,
      units: units,
      products: products,
      filterQuery: filter,
      lastResolvedBarcode: state.valueOrNull?.lastResolvedBarcode,
    );
  }

  Future<void> updateFilter(ProductFilterQuery filter) async {
    _currentFilter = filter;
    final ctx = _resolveAccessContext();
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => _loadCatalog(ctx, _currentFilter));
  }

  Future<void> refreshCatalog() async {
    final ctx = _resolveAccessContext();
    final reloaded = await _loadCatalog(ctx, _currentFilter);
    state = AsyncData(reloaded);
  }

  Future<void> createCategory({
    required String code,
    required String nameAr,
    String? nameEn,
    String? parentId,
  }) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageCatalogUseCasesProvider);
    final effectiveCode = code.trim().isEmpty
        ? 'CAT-${DateTime.now().millisecondsSinceEpoch % 100000}'
        : code.trim();
    final res = await useCases.createCategory(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      code: effectiveCode,
      nameAr: nameAr,
      nameEn: nameEn,
      parentId: parentId,
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});
    state = await AsyncValue.guard(() => _loadCatalog(ctx, _currentFilter));
  }

  Future<void> createProduct({
    String? categoryId,
    required String baseUnitId,
    required bool baseUnitAllowsDecimals,
    required String sku,
    required String nameAr,
    String? nameEn,
    String? description,
    required int purchasePriceMinor,
    required int salePriceMinor,
    required int minSalePriceMinor,
    required int reorderLevelScaled,
    required bool trackInventory,
    required bool hasVariants,
    String? primaryBarcode,
    String? imagePath,
    String? targetWarehouseId,
    int initialStockScaled = 0,
  }) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageCatalogUseCasesProvider);
    final now = DateTime.now().millisecondsSinceEpoch;
    final effectiveSku = sku.trim().isEmpty
        ? 'RWJ-${(now % 1000000).toString().padLeft(6, '0')}'
        : sku.trim();
    final effectivePurchaseMinor =
        (purchasePriceMinor <= 0 && salePriceMinor > 0)
            ? ((salePriceMinor * 70) ~/ 100)
            : purchasePriceMinor;
    final effectiveMinSaleMinor =
        minSalePriceMinor > salePriceMinor ? salePriceMinor : minSalePriceMinor;

    final res = await useCases.createProduct(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      categoryId: categoryId,
      baseUnitId: baseUnitId,
      baseUnitAllowsDecimals: baseUnitAllowsDecimals,
      sku: effectiveSku,
      nameAr: nameAr,
      nameEn: nameEn,
      description: description,
      imagePath: imagePath,
      purchasePriceMinor: effectivePurchaseMinor,
      salePriceMinor: salePriceMinor,
      minSalePriceMinor: effectiveMinSaleMinor,
      reorderLevelScaled: reorderLevelScaled,
      trackInventory: trackInventory,
      hasVariants: hasVariants,
      primaryBarcode: primaryBarcode,
    );
    final created = res.fold(
      (failure) => throw Exception(failure.messageAr),
      (agg) => agg,
    );

    if (created.variants.isNotEmpty) {
      final db = ref.read(appDatabaseProvider);
      final variantId = created.variants.first.id;
      String? resolvedWhId = (targetWarehouseId != null &&
              targetWarehouseId.trim().isNotEmpty)
          ? targetWarehouseId.trim()
          : _currentFilter.warehouseId;

      if ((resolvedWhId == null || resolvedWhId.isEmpty) &&
          initialStockScaled > 0) {
        final fallbackWh = await db.customSelect(
          '''
          SELECT id FROM warehouses
          WHERE company_id = ? AND deleted_at IS NULL AND is_active = 1
          ORDER BY is_default_pos_warehouse DESC, created_at ASC
          LIMIT 1;
          ''',
          variables: [Variable.withString(ctx.actorCompanyId)],
        ).getSingleOrNull();
        resolvedWhId = fallbackWh?.read<String>('id');
      }

      if (resolvedWhId != null &&
          resolvedWhId.isNotEmpty &&
          (trackInventory || initialStockScaled > 0)) {
        final effectiveQty = initialStockScaled > 0 ? initialStockScaled : 0;
        await db.customStatement(
          '''
          INSERT OR REPLACE INTO stock_balances (
            id, company_id, branch_id, warehouse_id, product_id, variant_id,
            quantity_on_hand_scaled, reserved_quantity_scaled, weighted_avg_cost_scaled,
            last_movement_at, updated_at
          )
          SELECT
            w.id || '_' || ?,
            w.company_id,
            w.branch_id,
            w.id,
            ?,
            ?,
            ?,
            0,
            ?,
            ?,
            ?
          FROM warehouses w
          WHERE w.company_id = ? AND w.id = ? AND w.deleted_at IS NULL;
          ''',
          [
            variantId,
            created.product.id,
            variantId,
            effectiveQty,
            effectivePurchaseMinor,
            now,
            now,
            ctx.actorCompanyId,
            resolvedWhId,
          ],
        );
      }
    }

    state = await AsyncValue.guard(() => _loadCatalog(ctx, _currentFilter));
  }

  Future<void> updateProductMetadata(
    ProductEntity updatedProduct, {
    int? salePriceMinor,
    int? purchasePriceMinor,
    int? minSalePriceMinor,
  }) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageCatalogUseCasesProvider);
    final res = await useCases.updateProductMetadata(
      accessContext: ctx,
      updatedProduct: updatedProduct,
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});

    if (salePriceMinor != null || purchasePriceMinor != null) {
      final db = ref.read(appDatabaseProvider);
      final now = DateTime.now().millisecondsSinceEpoch;
      final effSale = salePriceMinor ?? 0;
      final effPurchase = (purchasePriceMinor == null || purchasePriceMinor <= 0)
          ? ((effSale * 70) ~/ 100)
          : purchasePriceMinor;
      final effMin = (minSalePriceMinor != null && minSalePriceMinor <= effSale)
          ? minSalePriceMinor
          : 0;
      await db.customStatement(
        '''
        UPDATE product_variants
        SET sale_price_minor = ?,
            purchase_price_minor = ?,
            min_sale_price_minor = ?,
            updated_at = ?,
            sync_version = sync_version + 1
        WHERE company_id = ? AND product_id = ?;
        ''',
        [
          effSale,
          effPurchase,
          effMin,
          now,
          updatedProduct.companyId,
          updatedProduct.id,
        ],
      );
      await db.customStatement(
        '''
        UPDATE product_barcodes
        SET unit_sale_price_minor = ?,
            unit_purchase_price_minor = ?,
            updated_at = ?,
            sync_version = sync_version + 1
        WHERE company_id = ? AND product_id = ? AND conversion_factor_scaled = 10000;
        ''',
        [
          effSale,
          effPurchase,
          now,
          updatedProduct.companyId,
          updatedProduct.id,
        ],
      );
    }

    state = await AsyncValue.guard(() => _loadCatalog(ctx, _currentFilter));
  }



  Future<void> setProductActiveState({
    required String productId,
    required bool isActive,
  }) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageCatalogUseCasesProvider);
    final res = await useCases.setProductActiveStatus(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      productId: productId,
      isActive: isActive,
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});
    state = await AsyncValue.guard(() => _loadCatalog(ctx, _currentFilter));
  }

  Future<void> createVariant({
    required String productId,
    required String variantCode,
    required String nameAr,
    String? nameEn,
    String? sizeLabel,
    String? colorLabel,
    required int purchasePriceMinor,
    required int salePriceMinor,
  }) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageCatalogUseCasesProvider);
    final res = await useCases.addVariant(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      productId: productId,
      variantCode: variantCode,
      nameAr: nameAr,
      nameEn: nameEn,
      sizeLabel: sizeLabel,
      colorLabel: colorLabel,
      purchasePriceMinor: purchasePriceMinor,
      salePriceMinor: salePriceMinor,
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});
    state = await AsyncValue.guard(() => _loadCatalog(ctx, _currentFilter));
  }

  Future<void> addBarcode({
    required String productId,
    required String variantId,
    required String unitId,
    required bool baseUnitAllowsDecimals,
    required String rawBarcode,
    required int conversionFactorScaled,
    required int unitPurchasePriceMinor,
    required int unitSalePriceMinor,
    required bool isPrimary,
  }) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageCatalogUseCasesProvider);
    final res = await useCases.addBarcode(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      productId: productId,
      variantId: variantId,
      unitId: unitId,
      baseUnitAllowsDecimals: baseUnitAllowsDecimals,
      rawBarcode: rawBarcode,
      conversionFactorScaled: conversionFactorScaled,
      unitPurchasePriceMinor: unitPurchasePriceMinor,
      unitSalePriceMinor: unitSalePriceMinor,
      isPrimary: isPrimary,
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});
    state = await AsyncValue.guard(() => _loadCatalog(ctx, _currentFilter));
  }

  Future<BarcodeResolutionResult?> resolveBarcode(String barcode) async {
    final ctx = _resolveAccessContext();
    final repo = ref.read(catalogRepositoryProvider);
    final res = await repo.resolveBarcode(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      scannedBarcode: barcode,
    );
    final resolved = res.fold((_) => null, (r) => r);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(
          lastResolvedBarcode: resolved,
          clearLastResolvedBarcode: resolved == null,
        ),
      );
    }
    return resolved;
  }

  Future<String> exportCatalogJson() async {
    final ctx = _resolveAccessContext();
    final repo = ref.read(catalogRepositoryProvider);
    final res = await repo.exportCatalogJson(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
    );
    return res.fold((l) => throw Exception(l.messageAr), (r) => r);
  }
}
