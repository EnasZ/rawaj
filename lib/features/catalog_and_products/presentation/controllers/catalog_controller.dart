import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

  final Set<String> _stockInitializedCompanies = <String>{};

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

    if (!_stockInitializedCompanies.contains(companyId)) {
      await _ensureAllProductsHaveInitialStockThirty(companyId);
      _stockInitializedCompanies.add(companyId);
    }

    final results = await Future.wait([
      repo.getCategories(accessContext: accessContext, companyId: companyId),
      repo.getUnits(accessContext: accessContext, companyId: companyId),
      repo.searchProducts(
        accessContext: accessContext,
        companyId: companyId,
        filter: filter,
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

    return CatalogState(
      companyId: companyId,
      categories: categories,
      units: units,
      products: products,
      filterQuery: filter,
      lastResolvedBarcode: state.valueOrNull?.lastResolvedBarcode,
    );
  }

  /// Ensures every product variant in the active company has an initial stock balance
  /// of at least 30 units/kg (300,000 scaled) if it had no stock balance row yet.
  Future<void> _ensureAllProductsHaveInitialStockThirty(String companyId) async {
    if (companyId.trim().isEmpty) return;
    try {
      final db = ref.read(appDatabaseProvider);
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.customStatement(
        '''
        INSERT OR IGNORE INTO stock_balances (
          id, company_id, branch_id, warehouse_id, product_id, variant_id,
          quantity_on_hand_scaled, reserved_quantity_scaled, weighted_avg_cost_scaled,
          last_movement_at, updated_at
        )
        SELECT
          w.id || '_' || v.id,
          w.company_id,
          w.branch_id,
          w.id,
          p.id,
          v.id,
          300000,
          0,
          CASE WHEN v.purchase_price_minor > 0 THEN v.purchase_price_minor ELSE (v.sale_price_minor * 70) / 100 END,
          ?,
          ?
        FROM warehouses w
        INNER JOIN products p ON p.company_id = w.company_id
        INNER JOIN product_variants v ON v.company_id = p.company_id AND v.product_id = p.id
        LEFT JOIN stock_balances sb ON sb.company_id = w.company_id AND sb.warehouse_id = w.id AND sb.variant_id = v.id
        WHERE w.company_id = ? AND sb.id IS NULL;
        ''',
        [now, now, companyId],
      );
    } catch (_) {
      // Non-blocking fallback
    }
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
    int initialStockScaled = 300000, // Default 30.0000 units/kg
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

    if (initialStockScaled > 0 && created.variants.isNotEmpty) {
      final db = ref.read(appDatabaseProvider);
      final variantId = created.variants.first.id;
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
        WHERE w.company_id = ? AND w.deleted_at IS NULL;
        ''',
        [
          variantId,
          created.product.id,
          variantId,
          initialStockScaled,
          effectivePurchaseMinor,
          now,
          now,
          ctx.actorCompanyId,
        ],
      );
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

  /// Seeds a large 30-item Coffee Roastery & Beverages demo catalog into the active company,
  /// setting stock = 30 (300,000 scaled) for every single item across all active warehouses.
  /// Runs inside a single fast SQLite transaction for instant execution.
  Future<int> seedLargeCoffeeAndRetailDemo({int stockPerItem = 30}) async {
    final ctx = _resolveAccessContext();
    final companyId = ctx.actorCompanyId;
    if (companyId.trim().isEmpty) return 0;

    final db = ref.read(appDatabaseProvider);
    final now = DateTime.now().millisecondsSinceEpoch;
    final stockScaled = stockPerItem * 10000;

    await db.seedDefaultUnitsForCompany(companyId: companyId, timestamp: now);

    // Enable decimal quantities on all units in this company so gram fractions (e.g., 250g = 0.250 kg) always succeed
    await db.customStatement(
      'UPDATE units_of_measure SET allow_decimal_qty = 1 WHERE company_id = ?;',
      [companyId],
    );

    String kgUnitId = '';
    String pcsUnitId = '';
    final uRows = await db.customSelect(
      'SELECT id, code FROM units_of_measure WHERE company_id = ?;',
      variables: [Variable.withString(companyId)],
    ).get();

    for (final r in uRows) {
      final code = r.readNullable<String>('code') ?? '';
      final id = r.readNullable<String>('id') ?? '';
      if (code == 'KG') kgUnitId = id;
      if (code == 'PCS') pcsUnitId = id;
      if (kgUnitId.isEmpty && code == 'GRM') kgUnitId = id;
    }
    if (kgUnitId.isEmpty && uRows.isNotEmpty) {
      kgUnitId = uRows.first.read<String>('id');
    }
    if (pcsUnitId.isEmpty) pcsUnitId = kgUnitId;
    if (kgUnitId.isEmpty) return 0;

    // Ensure Demo Categories exist in the active company
    final demoCategories = [
      (code: 'CAT-COFFEE', nameAr: 'بن ومحمصة (يباع بالجرام والكيلو)'),
      (code: 'CAT-SPICES', nameAr: 'تحويجة وحبهان وإضافات'),
      (code: 'CAT-DRINKS', nameAr: 'مشروبات وكافيه'),
      (code: 'CAT-NUTS', nameAr: 'تمور ومكسرات فاخرة'),
    ];
    final catIds = <String, String>{};

    // 30 Realistic Coffee Roastery, Spices, Beverages & Nuts items with Kilo/Unit prices
    final items = <({
      String sku,
      String nameAr,
      String catCode,
      bool isWeighed,
      int salePriceMajor,
      String barcode,
    })>[
      (sku: 'CF-001', nameAr: 'الزهراني غامق (سعر الكيلو)', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 800, barcode: '6281100000011'),
      (sku: 'CF-002', nameAr: 'كولومبي سوبريمو فاخر (سعر الكيلو)', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 1000, barcode: '6281100000028'),
      (sku: 'CF-003', nameAr: 'حبشي هرري أصلي (سعر الكيلو)', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 650, barcode: '6281100000035'),
      (sku: 'CF-004', nameAr: 'بن يمني خولاني ملكي (سعر الكيلو)', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 1200, barcode: '6281100000042'),
      (sku: 'CF-005', nameAr: 'بن برازيلي سانتوس فاتح (سعر الكيلو)', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 720, barcode: '6281100000059'),
      (sku: 'CF-006', nameAr: 'بن برازيلي سانتوس وسط (سعر الكيلو)', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 740, barcode: '6281100000066'),
      (sku: 'CF-007', nameAr: 'بن برازيلي سانتوس غامق (سعر الكيلو)', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 760, barcode: '6281100000073'),
      (sku: 'CF-008', nameAr: 'بن تركي سادة مخصوص (سعر الكيلو)', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 700, barcode: '6281100000080'),
      (sku: 'CF-009', nameAr: 'بن تركي محوج بالحبهان (سعر الكيلو)', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 850, barcode: '6281100000097'),
      (sku: 'CF-010', nameAr: 'بن محوج ملكي بالزعفران والمستكة', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 980, barcode: '6281100000103'),
      (sku: 'CF-011', nameAr: 'بن إسبريسو إيطالي 100% أرابيكا', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 950, barcode: '6281100000110'),
      (sku: 'CF-012', nameAr: 'بن فرنسي بالحليب والكريمة', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 820, barcode: '6281100000127'),
      (sku: 'CF-013', nameAr: 'بن بالبندق الطبيعي المحمص', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 860, barcode: '6281100000134'),
      (sku: 'CF-014', nameAr: 'بن بالكراميل والفانيليا', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 860, barcode: '6281100000141'),
      (sku: 'CF-015', nameAr: 'بن بالشوكولاتة السويسرية', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 880, barcode: '6281100000158'),
      (sku: 'CF-016', nameAr: 'قهوة عربي شقراء بالهيل والزعفران', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 920, barcode: '6281100000165'),
      (sku: 'CF-017', nameAr: 'بن هندي روبوستا كريما ثقيلة', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 620, barcode: '6281100000172'),
      (sku: 'CF-018', nameAr: 'بن جوتيمالي مختص (Specialty)', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 1100, barcode: '6281100000189'),
      (sku: 'CF-019', nameAr: 'بن كيني مختص V60 فاكهي', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 1150, barcode: '6281100000196'),
      (sku: 'CF-020', nameAr: 'بن إثيوبي ييرجاشيف مختص', catCode: 'CAT-COFFEE', isWeighed: true, salePriceMajor: 1080, barcode: '6281100000202'),
      (sku: 'SP-021', nameAr: 'حبهان (هيل) أمريكي جامبو رقم 1', catCode: 'CAT-SPICES', isWeighed: true, salePriceMajor: 1800, barcode: '6281100000219'),
      (sku: 'SP-022', nameAr: 'تحويجة بن مخصوص بالمستكة اليوناني', catCode: 'CAT-SPICES', isWeighed: true, salePriceMajor: 1400, barcode: '6281100000226'),
      (sku: 'SP-023', nameAr: 'جوزة الطيب وقرنفل مطحون للقهوة', catCode: 'CAT-SPICES', isWeighed: true, salePriceMajor: 900, barcode: '6281100000233'),
      (sku: 'DR-024', nameAr: 'نسكافيه جولد كلاسيك (بالوزن)', catCode: 'CAT-DRINKS', isWeighed: true, salePriceMajor: 950, barcode: '6281100000240'),
      (sku: 'DR-025', nameAr: 'كاكاو خام أسباني فاخر (بالوزن)', catCode: 'CAT-DRINKS', isWeighed: true, salePriceMajor: 580, barcode: '6281100000257'),
      (sku: 'DR-026', nameAr: 'سحلب ملكي بالمكسرات والفستق (بالوزن)', catCode: 'CAT-DRINKS', isWeighed: true, salePriceMajor: 480, barcode: '6281100000264'),
      (sku: 'DR-027', nameAr: 'شاي كيني خرز فاخر (بالوزن)', catCode: 'CAT-DRINKS', isWeighed: true, salePriceMajor: 420, barcode: '6281100000271'),
      (sku: 'NT-028', nameAr: 'فستق حلبي جامبو محمص (بالوزن)', catCode: 'CAT-NUTS', isWeighed: true, salePriceMajor: 1100, barcode: '6281100000288'),
      (sku: 'NT-029', nameAr: 'كاجو فيتنامي مشوي جامبو (بالوزن)', catCode: 'CAT-NUTS', isWeighed: true, salePriceMajor: 890, barcode: '6281100000295'),
      (sku: 'NT-030', nameAr: 'لوز أمريكي وبندق محمص مشكل (بالوزن)', catCode: 'CAT-NUTS', isWeighed: true, salePriceMajor: 840, barcode: '6281100000301'),
    ];

    int seededCount = 0;

    await db.transaction(() async {
      for (final c in demoCategories) {
        final existingCat = await db.customSelect(
          'SELECT id FROM categories WHERE company_id = ? AND (code = ? OR name_ar = ?) LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(c.code),
            Variable.withString(c.nameAr),
          ],
        ).get();
        if (existingCat.isNotEmpty) {
          catIds[c.code] = existingCat.first.read<String>('id');
        } else {
          final newCatId =
              'cat-${c.code.toLowerCase()}-${companyId.hashCode.abs()}';
          await db.customStatement(
            '''
            INSERT OR IGNORE INTO categories (id, company_id, code, name_ar, is_active, created_at, updated_at)
            VALUES (?, ?, ?, ?, 1, ?, ?);
            ''',
            [newCatId, companyId, c.code, c.nameAr, now, now],
          );
          catIds[c.code] = newCatId;
        }
      }

      for (final item in items) {
        final saleMinor = item.salePriceMajor * 100;
        final costMinor = (saleMinor * 70) ~/ 100;
        final unitId = item.isWeighed ? kgUnitId : pcsUnitId;
        final categoryId = catIds[item.catCode];

        final existingProd = await db.customSelect(
          'SELECT id FROM products WHERE company_id = ? AND (sku = ? OR name_ar = ?) LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(item.sku),
            Variable.withString(item.nameAr),
          ],
        ).get();

        late final String productId;
        late final String variantId;

        if (existingProd.isEmpty) {
          productId =
              'prd-${item.sku.toLowerCase()}-${companyId.hashCode.abs()}';
          variantId =
              'var-${item.sku.toLowerCase()}-${companyId.hashCode.abs()}';

          await db.customStatement(
            '''
            INSERT OR IGNORE INTO products (
              id, company_id, category_id, base_unit_id, sku, name_ar, name_en,
              track_inventory, has_variants, track_expiry, tax_rate_bps,
              is_tax_inclusive, reorder_level_scaled, is_active, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, 1, 0, 0, 1500, 1, 50000, 1, ?, ?);
            ''',
            [
              productId,
              companyId,
              categoryId,
              unitId,
              item.sku,
              item.nameAr,
              item.sku,
              now,
              now,
            ],
          );

          await db.customStatement(
            '''
            INSERT OR IGNORE INTO product_variants (
              id, company_id, product_id, variant_code, name_ar,
              purchase_price_minor, sale_price_minor, min_sale_price_minor,
              wholesale_price_minor, reorder_level_scaled, is_active, created_at, updated_at
            ) VALUES (?, ?, ?, 'DEFAULT', ?, ?, ?, ?, ?, 50000, 1, ?, ?);
            ''',
            [
              variantId,
              companyId,
              productId,
              item.nameAr,
              costMinor,
              saleMinor,
              costMinor,
              costMinor,
              now,
              now,
            ],
          );

          await db.customStatement(
            '''
            INSERT OR IGNORE INTO product_barcodes (
              id, company_id, product_id, variant_id, unit_id, barcode,
              conversion_factor_scaled, unit_purchase_price_minor, unit_sale_price_minor,
              is_primary, is_active, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, 10000, ?, ?, 1, 1, ?, ?);
            ''',
            [
              'bc-${item.sku.toLowerCase()}-${companyId.hashCode.abs()}',
              companyId,
              productId,
              variantId,
              unitId,
              item.barcode,
              costMinor,
              saleMinor,
              now,
              now,
            ],
          );
          seededCount++;
        } else {
          productId = existingProd.first.read<String>('id');
          final varRows = await db.customSelect(
            'SELECT id FROM product_variants WHERE company_id = ? AND product_id = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(productId),
            ],
          ).get();
          if (varRows.isEmpty) continue;
          variantId = varRows.first.read<String>('id');
        }

        // Ensure stock balance is at least 30 (300,000 scaled) in every active warehouse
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
          WHERE w.company_id = ?;
          ''',
          [
            variantId,
            productId,
            variantId,
            stockScaled,
            costMinor,
            now,
            now,
            companyId,
          ],
        );
      }

      // Also top up ALL existing products in the company to at least 30 stock (300,000 scaled)
      await db.customStatement(
        '''
        UPDATE stock_balances
        SET quantity_on_hand_scaled = CASE
              WHEN quantity_on_hand_scaled < ? THEN ?
              ELSE quantity_on_hand_scaled
            END,
            updated_at = ?
        WHERE company_id = ?;
        ''',
        [stockScaled, stockScaled, now, companyId],
      );
    });

    await _ensureAllProductsHaveInitialStockThirty(companyId);

    state = await AsyncValue.guard(() => _loadCatalog(ctx, _currentFilter));
    return seededCount;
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
