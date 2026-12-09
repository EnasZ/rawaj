import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fpdart/fpdart.dart';

import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/database/app_database.dart';
import 'package:rawaj/core/error/failures.dart';
import 'package:rawaj/core/security/permission_guard.dart';
import 'package:rawaj/core/utils/id_generator.dart';
import 'package:rawaj/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:rawaj/features/catalog_and_products/domain/repositories/i_catalog_repository.dart';

class CatalogRepositoryImpl implements ICatalogRepository {
  final AppDatabase _db;

  const CatalogRepositoryImpl(this._db);

  @override
  Future<Either<Failure, List<CategoryEntity>>> getCategories({
    required AccessContext accessContext,
    required String companyId,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    try {
      final rows = await _db.customSelect(
        '''
        SELECT id, company_id, parent_id, code, name_ar, name_en, is_active
        FROM categories
        WHERE company_id = ? AND deleted_at IS NULL
        ORDER BY created_at ASC;
        ''',
        variables: [Variable.withString(companyId)],
      ).get();

      return Right(
        rows
            .map(
              (r) => CategoryEntity(
                id: r.read<String>('id'),
                companyId: r.read<String>('company_id'),
                parentId: r.readNullable<String>('parent_id'),
                code: r.read<String>('code'),
                nameAr: r.read<String>('name_ar'),
                nameEn: r.readNullable<String>('name_en'),
                isActive: r.read<int>('is_active') == 1,
              ),
            )
            .toList(),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CATEGORIES_QUERY',
          messageAr: 'تعذر جلب التصنيفات.',
          messageEn: 'Failed to load categories: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, CategoryEntity>> createCategory({
    required AccessContext accessContext,
    required CategoryEntity category,
  }) async {
    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: category.companyId,
      requiredPermission: PermissionKeys.catalogManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          INSERT INTO categories (
            id, company_id, parent_id, code, name_ar, name_en, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            category.id,
            category.companyId,
            category.parentId,
            category.code,
            category.nameAr,
            category.nameEn,
            category.isActive ? 1 : 0,
            now,
            now,
          ],
        );

        await _insertAuditLog(
          companyId: category.companyId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'CATEGORY_CREATED',
          entityType: 'CATEGORY',
          entityId: category.id,
          details: {'code': category.code, 'nameAr': category.nameAr},
          timestamp: now,
        );
      });
      return Right(category);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_DUPLICATE_CATEGORY_CODE',
          messageAr: 'رمز التصنيف مستخدم مسبقاً في هذه الشركة.',
          messageEn: 'Category code already exists in this company: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<UnitOfMeasureEntity>>> getUnits({
    required AccessContext accessContext,
    required String companyId,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    try {
      final rows = await _db.customSelect(
        '''
        SELECT id, company_id, code, name_ar, name_en, allow_decimal_qty, is_active
        FROM units_of_measure
        WHERE company_id = ? AND deleted_at IS NULL
        ORDER BY created_at ASC;
        ''',
        variables: [Variable.withString(companyId)],
      ).get();

      return Right(
        rows
            .map(
              (r) => UnitOfMeasureEntity(
                id: r.read<String>('id'),
                companyId: r.read<String>('company_id'),
                code: r.read<String>('code'),
                nameAr: r.read<String>('name_ar'),
                nameEn: r.readNullable<String>('name_en'),
                allowDecimalQty: r.read<int>('allow_decimal_qty') == 1,
                isActive: r.read<int>('is_active') == 1,
              ),
            )
            .toList(),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_UNITS_QUERY',
          messageAr: 'تعذر جلب وحدات القياس.',
          messageEn: 'Failed to load units of measure: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, UnitOfMeasureEntity>> createUnit({
    required AccessContext accessContext,
    required UnitOfMeasureEntity unit,
  }) async {
    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: unit.companyId,
      requiredPermission: PermissionKeys.catalogManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.customStatement(
        '''
        INSERT INTO units_of_measure (
          id, company_id, code, name_ar, name_en, allow_decimal_qty, is_active, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
        ''',
        [
          unit.id,
          unit.companyId,
          unit.code,
          unit.nameAr,
          unit.nameEn,
          unit.allowDecimalQty ? 1 : 0,
          unit.isActive ? 1 : 0,
          now,
          now,
        ],
      );
      return Right(unit);
    } catch (e) {
      final isDuplicate = e.toString().contains('UNIQUE constraint failed');
      return Left(
        DatabaseFailure(
          code: isDuplicate ? 'ERR_DUPLICATE_UNIT_CODE' : 'ERR_UNIT_SAVE_FAILED',
          messageAr: isDuplicate
              ? 'رمز وحدة القياس مستخدم مسبقاً في هذه الشركة.'
              : 'تعذر حفظ وحدة القياس، حاولي مرة أخرى.',
          messageEn: isDuplicate
              ? 'Unit code already exists in this company: $e'
              : 'Failed to save unit of measure: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<ProductAggregate>>> searchProducts({
    required AccessContext accessContext,
    String? companyId,
    ProductFilterQuery filter = const ProductFilterQuery(),
  }) async {
    final effectiveCompanyId =
        companyId ?? filter.companyId ?? accessContext.actorCompanyId;
    if (accessContext.actorCompanyId != effectiveCompanyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final query = filter.searchQuery.trim();
      final variables = <Variable<Object>>[];
      final hasWarehouseFilter =
          filter.warehouseId != null && filter.warehouseId!.trim().isNotEmpty;

      // Plain product scan with EXISTS probes instead of JOINs: the barcode join
      // multiplied one row per barcode and the stock join one row per balance, so
      // every POS refresh paid for a DISTINCT sort over the whole result set.
      final buffer = StringBuffer('''
        SELECT p.id, p.company_id, p.category_id, p.base_unit_id,
               p.sku, p.name_ar, p.name_en, p.description, p.image_path, p.track_inventory,
               p.has_variants, p.track_expiry, p.tax_rate_bps, p.is_tax_inclusive,
               p.reorder_level_scaled, p.is_active, p.created_at
        FROM products p
      ''');

      buffer.write(' WHERE p.company_id = ? AND p.deleted_at IS NULL');
      variables.add(Variable.withString(effectiveCompanyId));

      // Warehouse scoping: a product belongs to the selected warehouse only when
      // that warehouse actually holds a balance row for it (zero quantity counts,
      // so a sold-out item stays visible where it lives).
      if (hasWarehouseFilter) {
        buffer.write('''
          AND EXISTS (
            SELECT 1 FROM stock_balances sb
            WHERE sb.company_id = p.company_id
              AND sb.product_id = p.id
              AND sb.warehouse_id = ?
          )
        ''');
        variables.add(Variable.withString(filter.warehouseId!.trim()));
      }

      if (filter.activeOnly) {
        buffer.write(' AND p.is_active = 1');
      }
      if (filter.categoryId != null && filter.categoryId!.isNotEmpty) {
        buffer.write(' AND p.category_id = ?');
        variables.add(Variable.withString(filter.categoryId!));
      }
      if (filter.hasVariantsFilter != null) {
        buffer.write(' AND p.has_variants = ?');
        variables.add(Variable.withInt(filter.hasVariantsFilter! ? 1 : 0));
      }
      if (query.isNotEmpty) {
        buffer.write(
          ' AND (p.sku LIKE ? OR p.name_ar LIKE ? OR IFNULL(p.name_en, \'\') LIKE ?'
          ' OR EXISTS (SELECT 1 FROM product_barcodes b'
          ' WHERE b.company_id = p.company_id AND b.product_id = p.id'
          ' AND b.deleted_at IS NULL AND b.barcode = ?))',
        );
        final likePattern = '%$query%';
        variables.addAll([
          Variable.withString(likePattern),
          Variable.withString(likePattern),
          Variable.withString(likePattern),
          Variable.withString(query),
        ]);
      }

      buffer.write(' ORDER BY p.created_at DESC;');

      final productRows = await _db
          .customSelect(buffer.toString(), variables: variables)
          .get();

      if (productRows.isEmpty) {
        return const Right(<ProductAggregate>[]);
      }

      // Batch-load variants and barcodes for exactly the products just selected.
      // This used to load every variant and barcode in the company on every POS
      // refresh and then discard the ones outside the selected warehouse.
      final productIds = productRows.map((r) => r.read<String>('id')).toList();
      const idChunkSize = 400;
      final allVariantRows = <QueryRow>[];
      final allBarcodeRows = <QueryRow>[];
      for (var start = 0; start < productIds.length; start += idChunkSize) {
        final end = (start + idChunkSize < productIds.length)
            ? start + idChunkSize
            : productIds.length;
        final chunk = productIds.sublist(start, end);
        final placeholders = List.filled(chunk.length, '?').join(',');
        final chunkVars = <Variable<Object>>[
          Variable.withString(effectiveCompanyId),
          ...chunk.map((id) => Variable.withString(id)),
        ];

        allVariantRows.addAll(
          await _db.customSelect(
            '''
            SELECT id, company_id, product_id, variant_code, name_ar, name_en,
                   size_label, color_label, purchase_price_minor, sale_price_minor,
                   min_sale_price_minor, wholesale_price_minor, reorder_level_scaled, is_active
            FROM product_variants
            WHERE company_id = ? AND deleted_at IS NULL AND product_id IN ($placeholders)
            ORDER BY created_at ASC;
            ''',
            variables: chunkVars,
          ).get(),
        );

        allBarcodeRows.addAll(
          await _db.customSelect(
            '''
            SELECT id, company_id, product_id, variant_id, unit_id, barcode,
                   conversion_factor_scaled, unit_purchase_price_minor,
                   unit_sale_price_minor, is_primary, is_active
            FROM product_barcodes
            WHERE company_id = ? AND deleted_at IS NULL AND product_id IN ($placeholders)
            ORDER BY is_primary DESC, created_at ASC;
            ''',
            variables: chunkVars,
          ).get(),
        );
      }

      final variantsByProduct = <String, List<ProductVariantEntity>>{};
      for (final r in allVariantRows) {
        final pid = r.read<String>('product_id');
        (variantsByProduct[pid] ??= <ProductVariantEntity>[]).add(
          ProductVariantEntity(
            id: r.read<String>('id'),
            companyId: r.read<String>('company_id'),
            productId: pid,
            variantCode: r.read<String>('variant_code'),
            nameAr: r.read<String>('name_ar'),
            nameEn: r.readNullable<String>('name_en'),
            sizeLabel: r.readNullable<String>('size_label'),
            colorLabel: r.readNullable<String>('color_label'),
            purchasePriceMinor: r.read<int>('purchase_price_minor'),
            salePriceMinor: r.read<int>('sale_price_minor'),
            minSalePriceMinor: r.read<int>('min_sale_price_minor'),
            wholesalePriceMinor: r.read<int>('wholesale_price_minor'),
            reorderLevelScaled: r.read<int>('reorder_level_scaled'),
            isActive: r.read<int>('is_active') == 1,
          ),
        );
      }

      final barcodesByProduct = <String, List<ProductBarcodeEntity>>{};
      for (final r in allBarcodeRows) {
        final pid = r.read<String>('product_id');
        (barcodesByProduct[pid] ??= <ProductBarcodeEntity>[]).add(
          ProductBarcodeEntity(
            id: r.read<String>('id'),
            companyId: r.read<String>('company_id'),
            productId: pid,
            variantId: r.read<String>('variant_id'),
            unitId: r.read<String>('unit_id'),
            barcode: r.read<String>('barcode'),
            conversionFactorScaled: r.read<int>('conversion_factor_scaled'),
            unitPurchasePriceMinor: r.read<int>('unit_purchase_price_minor'),
            unitSalePriceMinor: r.read<int>('unit_sale_price_minor'),
            isPrimary: r.read<int>('is_primary') == 1,
            isActive: r.read<int>('is_active') == 1,
          ),
        );
      }

      final aggregates = <ProductAggregate>[];
      for (final r in productRows) {
        final product = ProductEntity(
          id: r.read<String>('id'),
          companyId: r.read<String>('company_id'),
          categoryId: r.readNullable<String>('category_id'),
          baseUnitId: r.read<String>('base_unit_id'),
          sku: r.read<String>('sku'),
          nameAr: r.read<String>('name_ar'),
          nameEn: r.readNullable<String>('name_en'),
          description: r.readNullable<String>('description'),
          imagePath: r.readNullable<String>('image_path'),
          trackInventory: r.read<int>('track_inventory') == 1,
          hasVariants: r.read<int>('has_variants') == 1,
          trackExpiry: r.read<int>('track_expiry') == 1,
          taxRateBps: r.read<int>('tax_rate_bps'),
          isTaxInclusive: r.read<int>('is_tax_inclusive') == 1,
          reorderLevelScaled: r.read<int>('reorder_level_scaled'),
          isActive: r.read<int>('is_active') == 1,
          createdAt: r.read<int>('created_at'),
        );

        aggregates.add(
          ProductAggregate(
            product: product,
            variants: variantsByProduct[product.id] ?? const [],
            barcodes: barcodesByProduct[product.id] ?? const [],
          ),
        );
      }

      return Right(aggregates);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_PRODUCTS_SEARCH',
          messageAr: 'حدث خطأ أثناء البحث في كتالوج الأصناف.',
          messageEn: 'Failed to search products: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, ProductAggregate>> createProductAggregate({
    required AccessContext accessContext,
    required ProductEntity product,
    required List<ProductVariantEntity> variants,
    required List<ProductBarcodeEntity> barcodes,
  }) async {
    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: product.companyId,
      requiredPermission: PermissionKeys.catalogManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = product.createdAt;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          INSERT INTO products (
            id, company_id, category_id, base_unit_id, sku, name_ar, name_en,
            description, image_path, track_inventory, has_variants, track_expiry,
            tax_rate_bps, is_tax_inclusive, reorder_level_scaled, is_active,
            created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            product.id,
            product.companyId,
            product.categoryId,
            product.baseUnitId,
            product.sku,
            product.nameAr,
            product.nameEn,
            product.description,
            product.imagePath,
            product.trackInventory ? 1 : 0,
            product.hasVariants ? 1 : 0,
            product.trackExpiry ? 1 : 0,
            product.taxRateBps,
            product.isTaxInclusive ? 1 : 0,
            product.reorderLevelScaled,
            product.isActive ? 1 : 0,
            now,
            now,
          ],
        );

        for (final v in variants) {
          await _db.customStatement(
            '''
            INSERT INTO product_variants (
              id, company_id, product_id, variant_code, name_ar, name_en,
              size_label, color_label, purchase_price_minor, sale_price_minor,
              min_sale_price_minor, wholesale_price_minor, reorder_level_scaled,
              is_active, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            ''',
            [
              v.id,
              v.companyId,
              product.id,
              v.variantCode,
              v.nameAr,
              v.nameEn,
              v.sizeLabel,
              v.colorLabel,
              v.purchasePriceMinor,
              v.salePriceMinor,
              v.minSalePriceMinor,
              v.wholesalePriceMinor,
              v.reorderLevelScaled,
              v.isActive ? 1 : 0,
              now,
              now,
            ],
          );
        }

        for (final b in barcodes) {
          await _db.customStatement(
            '''
            INSERT INTO product_barcodes (
              id, company_id, product_id, variant_id, unit_id, barcode,
              conversion_factor_scaled, unit_purchase_price_minor,
              unit_sale_price_minor, is_primary, is_active, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            ''',
            [
              b.id,
              b.companyId,
              product.id,
              b.variantId,
              b.unitId,
              b.barcode,
              b.conversionFactorScaled,
              b.unitPurchasePriceMinor,
              b.unitSalePriceMinor,
              b.isPrimary ? 1 : 0,
              b.isActive ? 1 : 0,
              now,
              now,
            ],
          );
        }

        await _insertAuditLog(
          companyId: product.companyId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'PRODUCT_CREATED',
          entityType: 'PRODUCT',
          entityId: product.id,
          details: {
            'sku': product.sku,
            'nameAr': product.nameAr,
            'variantCount': variants.length,
            'barcodeCount': barcodes.length,
          },
          timestamp: now,
        );
      });

      return Right(
        ProductAggregate(
          product: product,
          variants: variants,
          barcodes: barcodes,
        ),
      );
    } catch (e) {
      final errStr = e.toString();
      if (errStr.contains('products.company_id, products.sku')) {
        return const Left(
          ValidationFailure(
            code: 'ERR_DUPLICATE_PRODUCT_SKU',
            messageAr: 'الرمز الداخلي للصنف (SKU) مستخدم مسبقاً داخل هذه الشركة.',
            messageEn: 'Product SKU already exists within this company.',
          ),
        );
      }
      if (errStr.contains('product_barcodes.company_id, product_barcodes.barcode')) {
        return const Left(
          ValidationFailure(
            code: 'ERR_DUPLICATE_BARCODE',
            messageAr: 'هذا الباركود مسجل مسبقاً لصنف أو وحدة أخرى في الشركة.',
            messageEn: 'Barcode is already registered to another product/unit in this company.',
          ),
        );
      }
      return Left(
        DatabaseFailure(
          code: 'ERR_PRODUCT_CREATE_TX',
          messageAr: 'تعذر حفظ الصنف في قاعدة البيانات.',
          messageEn: 'Failed to create product aggregate: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, ProductEntity>> updateProduct({
    required AccessContext accessContext,
    required ProductEntity product,
    ProductVariantEntity? defaultVariantPriceUpdate,
  }) async {
    final res = await updateProductMetadata(
      accessContext: accessContext,
      product: product,
    );
    if (res.isLeft()) return res;
    if (defaultVariantPriceUpdate != null) {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.customStatement(
        '''
        UPDATE product_variants
        SET purchase_price_minor = ?, sale_price_minor = ?, min_sale_price_minor = ?,
            reorder_level_scaled = ?, updated_at = ?, sync_version = sync_version + 1
        WHERE company_id = ? AND id = ?;
        ''',
        [
          defaultVariantPriceUpdate.purchasePriceMinor,
          defaultVariantPriceUpdate.salePriceMinor,
          defaultVariantPriceUpdate.minSalePriceMinor,
          defaultVariantPriceUpdate.reorderLevelScaled,
          now,
          product.companyId,
          defaultVariantPriceUpdate.id,
        ],
      );
    }
    return res;
  }

  @override
  Future<Either<Failure, ProductEntity>> updateProductMetadata({
    required AccessContext accessContext,
    required ProductEntity product,
  }) async {
    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: product.companyId,
      requiredPermission: PermissionKeys.catalogManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        // Strictly updates product catalog metadata; never touches stock_balances or historical invoices.
        await _db.customStatement(
          '''
          UPDATE products
          SET category_id = ?, sku = ?, name_ar = ?, name_en = ?, description = ?,
              image_path = ?, track_inventory = ?, has_variants = ?, track_expiry = ?,
              tax_rate_bps = ?, is_tax_inclusive = ?, reorder_level_scaled = ?,
              is_active = ?, updated_at = ?, sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            product.categoryId,
            product.sku.trim().toUpperCase(),
            product.nameAr.trim(),
            product.nameEn?.trim(),
            product.description?.trim(),
            product.imagePath,
            product.trackInventory ? 1 : 0,
            product.hasVariants ? 1 : 0,
            product.trackExpiry ? 1 : 0,
            product.taxRateBps,
            product.isTaxInclusive ? 1 : 0,
            product.reorderLevelScaled,
            product.isActive ? 1 : 0,
            now,
            product.companyId,
            product.id,
          ],
        );

        await _insertAuditLog(
          companyId: product.companyId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'PRODUCT_METADATA_UPDATED',
          entityType: 'PRODUCT',
          entityId: product.id,
          details: {
            'sku': product.sku,
            'nameAr': product.nameAr,
            'reorderLevelScaled': product.reorderLevelScaled,
          },
          timestamp: now,
        );
      });
      return Right(product);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_PRODUCT_UPDATE',
          messageAr: 'تعذر تحديث بيانات الصنف (تأكد من عدم تكرار رمز SKU).',
          messageEn: 'Failed to update product metadata: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, ProductEntity>> setProductActiveStatus({
    required AccessContext accessContext,
    required String companyId,
    required String productId,
    required bool isActive,
  }) async {
    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.catalogManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          UPDATE products
          SET is_active = ?, updated_at = ?, sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [isActive ? 1 : 0, now, companyId, productId],
        );

        await _insertAuditLog(
          companyId: companyId,
          actorUserId: accessContext.actorUserId,
          actionKey: isActive ? 'PRODUCT_ACTIVATED' : 'PRODUCT_DEACTIVATED',
          entityType: 'PRODUCT',
          entityId: productId,
          details: {'isActive': isActive},
          timestamp: now,
        );
      });

      final allRes = await searchProducts(
        accessContext: accessContext,
        companyId: companyId,
      );
      final Either<Failure, ProductEntity> result = allRes.fold(
        Left.new,
        (list) {
          final found =
              list.where((a) => a.product.id == productId).firstOrNull;
          if (found == null) {
            return const Left(
              DatabaseFailure(
                code: 'ERR_PRODUCT_NOT_FOUND',
                messageAr: 'الصنف غير موجود.',
                messageEn: 'Product not found.',
              ),
            );
          }
          return Right(found.product);
        },
      );
      return result;
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_PRODUCT_STATUS',
          messageAr: 'تعذر تغيير حالة الصنف.',
          messageEn: 'Failed to update product status: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, ProductVariantEntity>> addVariant({
    required AccessContext accessContext,
    required ProductVariantEntity variant,
  }) async {
    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: variant.companyId,
      requiredPermission: PermissionKeys.catalogManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          INSERT INTO product_variants (
            id, company_id, product_id, variant_code, name_ar, name_en,
            size_label, color_label, purchase_price_minor, sale_price_minor,
            min_sale_price_minor, wholesale_price_minor, reorder_level_scaled,
            is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            variant.id,
            variant.companyId,
            variant.productId,
            variant.variantCode,
            variant.nameAr,
            variant.nameEn,
            variant.sizeLabel,
            variant.colorLabel,
            variant.purchasePriceMinor,
            variant.salePriceMinor,
            variant.minSalePriceMinor,
            variant.wholesalePriceMinor,
            variant.reorderLevelScaled,
            variant.isActive ? 1 : 0,
            now,
            now,
          ],
        );

        await _db.customStatement(
          '''
          UPDATE products
          SET has_variants = 1, updated_at = ?
          WHERE company_id = ? AND id = ?;
          ''',
          [now, variant.companyId, variant.productId],
        );

        await _insertAuditLog(
          companyId: variant.companyId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'PRODUCT_VARIANT_ADDED',
          entityType: 'PRODUCT_VARIANT',
          entityId: variant.id,
          details: {
            'productId': variant.productId,
            'variantCode': variant.variantCode,
            'size': variant.sizeLabel,
            'color': variant.colorLabel,
          },
          timestamp: now,
        );
      });
      return Right(variant);
    } catch (e) {
      return Left(
         ValidationFailure(
          code: 'ERR_DUPLICATE_VARIANT_CODE',
          messageAr: 'رمز المتغير مستخدم مسبقاً لهذا الصنف.',
          messageEn: 'Variant code already exists for this product: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, ProductBarcodeEntity>> addBarcode({
    required AccessContext accessContext,
    required ProductBarcodeEntity barcode,
  }) async {
    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: barcode.companyId,
      requiredPermission: PermissionKeys.catalogManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          INSERT INTO product_barcodes (
            id, company_id, product_id, variant_id, unit_id, barcode,
            conversion_factor_scaled, unit_purchase_price_minor,
            unit_sale_price_minor, is_primary, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            barcode.id,
            barcode.companyId,
            barcode.productId,
            barcode.variantId,
            barcode.unitId,
            barcode.barcode,
            barcode.conversionFactorScaled,
            barcode.unitPurchasePriceMinor,
            barcode.unitSalePriceMinor,
            barcode.isPrimary ? 1 : 0,
            barcode.isActive ? 1 : 0,
            now,
            now,
          ],
        );

        await _insertAuditLog(
          companyId: barcode.companyId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'PRODUCT_BARCODE_ADDED',
          entityType: 'PRODUCT_BARCODE',
          entityId: barcode.id,
          details: {
            'barcode': barcode.barcode,
            'productId': barcode.productId,
            'conversionFactorScaled': barcode.conversionFactorScaled,
          },
          timestamp: now,
        );
      });
      return Right(barcode);
    } catch (e) {
      return Left(
        ValidationFailure(
          code: 'ERR_DUPLICATE_BARCODE',
          messageAr: 'هذا الباركود مسجل مسبقاً لصنف أو وحدة أخرى في نفس الشركة.',
          messageEn:
              'Barcode already exists within this company scope: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, BarcodeResolutionResult?>> resolveBarcode({
    required AccessContext accessContext,
    required String companyId,
    String? scannedBarcode,
    String? barcode,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    final effectiveBarcode = (scannedBarcode ?? barcode ?? '').trim();

    try {
      final rows = await _db.customSelect(
        '''
        SELECT
          b.id AS b_id, b.unit_id, b.barcode, b.conversion_factor_scaled,
          b.unit_purchase_price_minor, b.unit_sale_price_minor, b.is_primary, b.is_active AS b_active,
          p.id AS p_id, p.category_id, p.base_unit_id, p.sku, p.name_ar AS p_name_ar,
          p.name_en AS p_name_en, p.description, p.image_path, p.track_inventory, p.has_variants,
          p.track_expiry, p.tax_rate_bps, p.is_tax_inclusive, p.reorder_level_scaled AS p_reorder,
          p.is_active AS p_active, p.created_at AS p_created,
          v.id AS v_id, v.variant_code, v.name_ar AS v_name_ar, v.name_en AS v_name_en,
          v.size_label, v.color_label, v.purchase_price_minor, v.sale_price_minor,
          v.min_sale_price_minor, v.wholesale_price_minor, v.reorder_level_scaled AS v_reorder,
          v.is_active AS v_active,
          u.code AS u_code, u.name_ar AS u_name_ar, u.name_en AS u_name_en, u.allow_decimal_qty
        FROM product_barcodes b
        INNER JOIN products p ON p.company_id = b.company_id AND p.id = b.product_id
        INNER JOIN product_variants v ON v.company_id = b.company_id AND v.id = b.variant_id
        INNER JOIN units_of_measure u ON u.company_id = b.company_id AND u.id = b.unit_id
        WHERE b.company_id = ? AND b.barcode = ? AND b.deleted_at IS NULL AND p.deleted_at IS NULL
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(effectiveBarcode),
        ],
      ).get();

      if (rows.isEmpty) {
        return const Right(null);
      }

      final r = rows.first;
      final product = ProductEntity(
        id: r.read<String>('p_id'),
        companyId: companyId,
        categoryId: r.readNullable<String>('category_id'),
        baseUnitId: r.read<String>('base_unit_id'),
        sku: r.read<String>('sku'),
        nameAr: r.read<String>('p_name_ar'),
        nameEn: r.readNullable<String>('p_name_en'),
        description: r.readNullable<String>('description'),
        imagePath: r.readNullable<String>('image_path'),
        trackInventory: r.read<int>('track_inventory') == 1,
        hasVariants: r.read<int>('has_variants') == 1,
        trackExpiry: r.read<int>('track_expiry') == 1,
        taxRateBps: r.read<int>('tax_rate_bps'),
        isTaxInclusive: r.read<int>('is_tax_inclusive') == 1,
        reorderLevelScaled: r.read<int>('p_reorder'),
        isActive: r.read<int>('p_active') == 1,
        createdAt: r.read<int>('p_created'),
      );

      final variant = ProductVariantEntity(
        id: r.read<String>('v_id'),
        companyId: companyId,
        productId: product.id,
        variantCode: r.read<String>('variant_code'),
        nameAr: r.read<String>('v_name_ar'),
        nameEn: r.readNullable<String>('v_name_en'),
        sizeLabel: r.readNullable<String>('size_label'),
        colorLabel: r.readNullable<String>('color_label'),
        purchasePriceMinor: r.read<int>('purchase_price_minor'),
        salePriceMinor: r.read<int>('sale_price_minor'),
        minSalePriceMinor: r.read<int>('min_sale_price_minor'),
        wholesalePriceMinor: r.read<int>('wholesale_price_minor'),
        reorderLevelScaled: r.read<int>('v_reorder'),
        isActive: r.read<int>('v_active') == 1,
      );

      final unit = UnitOfMeasureEntity(
        id: r.read<String>('unit_id'),
        companyId: companyId,
        code: r.read<String>('u_code'),
        nameAr: r.read<String>('u_name_ar'),
        nameEn: r.readNullable<String>('u_name_en'),
        allowDecimalQty: r.read<int>('allow_decimal_qty') == 1,
      );

      final barcodeEntry = ProductBarcodeEntity(
        id: r.read<String>('b_id'),
        companyId: companyId,
        productId: product.id,
        variantId: variant.id,
        unitId: unit.id,
        barcode: r.read<String>('barcode'),
        conversionFactorScaled: r.read<int>('conversion_factor_scaled'),
        unitPurchasePriceMinor: r.read<int>('unit_purchase_price_minor'),
        unitSalePriceMinor: r.read<int>('unit_sale_price_minor'),
        isPrimary: r.read<int>('is_primary') == 1,
        isActive: r.read<int>('b_active') == 1,
      );

      return Right(
        BarcodeResolutionResult(
          product: product,
          variant: variant,
          unit: unit,
          barcodeEntry: barcodeEntry,
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_BARCODE_LOOKUP',
          messageAr: 'تعذر البحث عن الباركود.',
          messageEn: 'Failed to resolve barcode: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, String>> exportCatalogJson({
    required AccessContext accessContext,
    required String companyId,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    final productsRes = await searchProducts(
      accessContext: accessContext,
      companyId: companyId,
    );

    return productsRes.fold(
      Left.new,
      (aggregates) {
        final payload = {
          'companyId': companyId,
          'exportedAt': DateTime.now().toUtc().toIso8601String(),
          'products': [
            for (final a in aggregates)
              {
                'sku': a.product.sku,
                'nameAr': a.product.nameAr,
                'nameEn': a.product.nameEn,
                'trackInventory': a.product.trackInventory,
                'reorderLevelScaled': a.product.reorderLevelScaled,
                'variants': [
                  for (final v in a.variants)
                    {
                      'variantCode': v.variantCode,
                      'nameAr': v.nameAr,
                      'sizeLabel': v.sizeLabel,
                      'colorLabel': v.colorLabel,
                      'purchasePriceMinor': v.purchasePriceMinor,
                      'salePriceMinor': v.salePriceMinor,
                    },
                ],
                'barcodes': [
                  for (final b in a.barcodes)
                    {
                      'barcode': b.barcode,
                      'conversionFactorScaled': b.conversionFactorScaled,
                      'unitSalePriceMinor': b.unitSalePriceMinor,
                    },
                ],
              },
          ],
        };
        return Right(const JsonEncoder.withIndent('  ').convert(payload));
      },
    );
  }

  Future<void> _insertAuditLog({
    required String companyId,
    String? branchId,
    required String actorUserId,
    required String actionKey,
    required String entityType,
    required String entityId,
    required Map<String, Object?> details,
    required int timestamp,
  }) async {
    await _db.customStatement(
      '''
      INSERT INTO audit_logs (
        id, company_id, branch_id, actor_user_id, action_key,
        entity_type, entity_id, details_json, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
      ''',
      [
        IdGenerator.newUuidV7(),
        companyId,
        branchId,
        actorUserId,
        actionKey,
        entityType,
        entityId,
        jsonEncode(details),
        timestamp,
      ],
    );
  }
}
