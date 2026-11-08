import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/catalog_and_products/data/repositories/catalog_repository_impl.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/catalog_and_products/domain/repositories/i_catalog_repository.dart';
import 'package:bizflow/features/catalog_and_products/domain/usecases/manage_catalog_usecases.dart';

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
  final List<CategoryEntity> categories;
  final List<UnitOfMeasureEntity> units;
  final List<ProductAggregate> products;
  final ProductFilterQuery filterQuery;
  final BarcodeResolutionResult? lastResolvedBarcode;

  const CatalogState({
    required this.companyId,
    required this.categories,
    required this.units,
    required this.products,
    required this.filterQuery,
    this.lastResolvedBarcode,
  });

  CatalogState copyWith({
    String? companyId,
    List<CategoryEntity>? categories,
    List<UnitOfMeasureEntity>? units,
    List<ProductAggregate>? products,
    ProductFilterQuery? filterQuery,
    BarcodeResolutionResult? lastResolvedBarcode,
    bool clearLastResolvedBarcode = false,
  }) {
    return CatalogState(
      companyId: companyId ?? this.companyId,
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
    final companyId = accessContext.actorCompanyId;

    final categoriesRes = await repo.getCategories(
      accessContext: accessContext,
      companyId: companyId,
    );
    final unitsRes = await repo.getUnits(
      accessContext: accessContext,
      companyId: companyId,
    );
    final productsRes = await repo.searchProducts(
      accessContext: accessContext,
      companyId: companyId,
      filter: filter,
    );

    final categories = categoriesRes.fold((l) => <CategoryEntity>[], (r) => r);
    final units = unitsRes.fold((l) => <UnitOfMeasureEntity>[], (r) => r);
    final products = productsRes.fold((l) => <ProductAggregate>[], (r) => r);

    return CatalogState(
      companyId: companyId,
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

  Future<void> createCategory({
    required String code,
    required String nameAr,
    String? nameEn,
    String? parentId,
  }) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageCatalogUseCasesProvider);
    final res = await useCases.createCategory(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      code: code,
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
  }) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageCatalogUseCasesProvider);
    final res = await useCases.createProduct(
      accessContext: ctx,
      companyId: ctx.actorCompanyId,
      categoryId: categoryId,
      baseUnitId: baseUnitId,
      baseUnitAllowsDecimals: baseUnitAllowsDecimals,
      sku: sku,
      nameAr: nameAr,
      nameEn: nameEn,
      description: description,
      purchasePriceMinor: purchasePriceMinor,
      salePriceMinor: salePriceMinor,
      minSalePriceMinor: minSalePriceMinor,
      reorderLevelScaled: reorderLevelScaled,
      trackInventory: trackInventory,
      hasVariants: hasVariants,
      primaryBarcode: primaryBarcode,
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});
    state = await AsyncValue.guard(() => _loadCatalog(ctx, _currentFilter));
  }

  Future<void> updateProductMetadata(ProductEntity updatedProduct) async {
    final ctx = _resolveAccessContext();
    final useCases = ref.read(manageCatalogUseCasesProvider);
    final res = await useCases.updateProductMetadata(
      accessContext: ctx,
      updatedProduct: updatedProduct,
    );
    res.fold((failure) => throw Exception(failure.messageAr), (_) {});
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
