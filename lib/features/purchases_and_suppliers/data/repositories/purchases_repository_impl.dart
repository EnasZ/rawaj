import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/database/invoice_number_allocator.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/inventory/data/repositories/inventory_repository_impl.dart';
import 'package:bizflow/features/inventory/domain/entities/inventory_entities.dart';
import 'package:bizflow/features/inventory/domain/repositories/i_inventory_repository.dart';
import 'package:bizflow/features/purchases_and_suppliers/domain/entities/purchase_entities.dart';
import 'package:bizflow/features/purchases_and_suppliers/domain/repositories/i_purchases_repository.dart';

class _PurchaseTxException implements Exception {
  final Failure failure;
  const _PurchaseTxException(this.failure);
}

class PurchasesRepositoryImpl implements IPurchasesRepository {
  final AppDatabase _db;
  final IInventoryRepository _inventoryRepository;

  PurchasesRepositoryImpl(this._db, [IInventoryRepository? inventoryRepository])
      : _inventoryRepository =
            inventoryRepository ?? InventoryRepositoryImpl(_db);

  // ===========================================================================
  // 1. SUPPLIER MANAGEMENT
  // ===========================================================================

  @override
  Future<Either<Failure, List<SupplierEntity>>> getSuppliers({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    bool activeOnly = false,
    String searchQuery = '',
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    if (branchId != null &&
        branchId.trim().isNotEmpty &&
        !accessContext.canAccessBranch(branchId.trim())) {
      return const Left(BranchAccessDeniedFailure());
    }

    try {
      final effectiveBranchId =
          (branchId != null && branchId.trim().isNotEmpty)
              ? branchId.trim()
              : null;

      final vars = <Variable<Object>>[Variable.withString(companyId)];
      final where = StringBuffer(
        'WHERE company_id = ? AND deleted_at IS NULL',
      );
      if (activeOnly) {
        where.write(' AND is_active = 1');
      }
      if (searchQuery.trim().isNotEmpty) {
        final pattern = '%${searchQuery.trim()}%';
        where.write(
          ' AND (name_ar LIKE ? OR code LIKE ? OR COALESCE(phone, \'\') LIKE ?)',
        );
        vars.addAll([
          Variable.withString(pattern),
          Variable.withString(pattern),
          Variable.withString(pattern),
        ]);
      }

      final rows = await _db.customSelect(
        '''
        SELECT * FROM suppliers
        $where
        ORDER BY name_ar ASC;
        ''',
        variables: vars,
      ).get();

      final assignedMap = await _loadSupplierBranchAssignmentsMap(companyId);
      final branchStats = await _loadSupplierBranchBalances(
        companyId: companyId,
        accessContext: accessContext,
        branchId: effectiveBranchId,
      );

      final result = <SupplierEntity>[];
      for (final r in rows) {
        final supId = r.read<String>('id');
        final assigned = assignedMap[supId] ?? const <String>[];
        if (effectiveBranchId != null) {
          if (assigned.isNotEmpty && !assigned.contains(effectiveBranchId)) {
            continue;
          }
        } else if (!accessContext.isOwner && assigned.isNotEmpty) {
          final hasAllowedBranch = assigned.any(accessContext.canAccessBranch);
          if (!hasAllowedBranch) continue;
        }
        final stats = branchStats[supId];
        result.add(
          _mapSupplierRow(
            r,
            assignedBranchIds: assigned,
            branchInvoicedMinor: stats?.invoicedMinor ?? 0,
            branchPaidMinor: stats?.paidMinor ?? 0,
            branchBalanceMinor: stats?.balanceMinor ?? 0,
          ),
        );
      }

      return Right(result);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_SUPPLIERS',
          messageAr: 'تعذر جلب قائمة الموردين.',
          messageEn: 'Failed to load suppliers: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, SupplierEntity>> getSupplierById({
    required AccessContext accessContext,
    required String companyId,
    required String supplierId,
    String? branchId,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final rows = await _db.customSelect(
        '''
        SELECT * FROM suppliers
        WHERE company_id = ? AND id = ? AND deleted_at IS NULL
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(supplierId),
        ],
      ).get();

      if (rows.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_SUPPLIER_NOT_FOUND',
            messageAr: 'المورد المطلوب غير موجود في هذه الشركة.',
            messageEn: 'Supplier not found in this company.',
          ),
        );
      }

      final assignedMap = await _loadSupplierBranchAssignmentsMap(
        companyId,
        supplierId: supplierId,
      );
      final assigned = assignedMap[supplierId] ?? const <String>[];
      if (!accessContext.isOwner &&
          assigned.isNotEmpty &&
          !assigned.any(accessContext.canAccessBranch)) {
        return const Left(BranchAccessDeniedFailure());
      }

      final stats = await _loadSupplierBranchBalances(
        companyId: companyId,
        accessContext: accessContext,
        branchId: branchId,
        supplierId: supplierId,
      );
      final sStat = stats[supplierId];

      return Right(
        _mapSupplierRow(
          rows.first,
          assignedBranchIds: assigned,
          branchInvoicedMinor: sStat?.invoicedMinor ?? 0,
          branchPaidMinor: sStat?.paidMinor ?? 0,
          branchBalanceMinor: sStat?.balanceMinor ?? 0,
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_SUPPLIER_BY_ID',
          messageAr: 'تعذر جلب بيانات المورد.',
          messageEn: 'Failed to load supplier: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, SupplierEntity>> createSupplier({
    required AccessContext accessContext,
    required String companyId,
    required String code,
    required String nameAr,
    String? nameEn,
    String? phone,
    String? email,
    String? taxNumber,
    String? address,
    String currencyCode = 'SAR',
    int openingBalanceMinor = 0,
    String? notes,
    List<String>? branchIds,
  }) async {
    final permCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.purchasesManage,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final normalizedCode = code.trim().toUpperCase();
      final supplierId = IdGenerator.newUuidV7();
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        final dup = await _db.customSelect(
          'SELECT id FROM suppliers WHERE company_id = ? AND code = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(normalizedCode),
          ],
        ).get();

        if (dup.isNotEmpty) {
          throw const _PurchaseTxException(
            ConflictFailure(
              code: 'ERR_DUPLICATE_SUPPLIER_CODE',
              messageAr: 'رمز المورد مسجل مسبقاً في هذه الشركة.',
              messageEn: 'Supplier code already exists in this company.',
            ),
          );
        }

        await _db.customStatement(
          '''
          INSERT INTO suppliers (
            id, company_id, code, name_ar, name_en, phone, email, tax_number,
            address, currency_code, opening_balance_minor, total_invoiced_minor,
            total_returned_minor, total_paid_minor, current_balance_minor,
            notes, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 0, 0, ?, ?, 1, ?, ?);
          ''',
          [
            supplierId,
            companyId,
            normalizedCode,
            nameAr.trim(),
            nameEn?.trim(),
            phone?.trim(),
            email?.trim(),
            taxNumber?.trim(),
            address?.trim(),
            currencyCode,
            openingBalanceMinor,
            openingBalanceMinor, // initial current_balance_minor == opening_balance_minor
            notes?.trim(),
            now,
            now,
          ],
        );

        final targetBranches = await _resolveTargetBranchIdsInTx(
          accessContext: accessContext,
          companyId: companyId,
          requestedBranchIds: branchIds,
        );
        for (final bId in targetBranches) {
          await _db.customStatement(
            '''
            INSERT OR IGNORE INTO branch_suppliers (
              id, company_id, branch_id, supplier_id, is_active, created_at, updated_at
            ) VALUES (?, ?, ?, ?, 1, ?, ?);
            ''',
            [IdGenerator.newUuidV7(), companyId, bId, supplierId, now, now],
          );
        }

        await _insertAuditLogInTx(
          companyId: companyId,
          actorUserId: accessContext.actorUserId,
          actionType: 'SUPPLIER_CREATED',
          entityTable: 'suppliers',
          entityId: supplierId,
          payload: {
            'code': normalizedCode,
            'nameAr': nameAr.trim(),
            'openingBalanceMinor': openingBalanceMinor,
            'branchIds': targetBranches,
          },
          timestamp: now,
        );
      });

      return await getSupplierById(
        accessContext: accessContext,
        companyId: companyId,
        supplierId: supplierId,
      );
    } on _PurchaseTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CREATE_SUPPLIER',
          messageAr: 'تعذر حفظ بيانات المورد الجديد.',
          messageEn: 'Failed to create supplier: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, SupplierEntity>> updateSupplier({
    required AccessContext accessContext,
    required String companyId,
    required String supplierId,
    required String nameAr,
    String? nameEn,
    String? phone,
    String? email,
    String? taxNumber,
    String? address,
    String? notes,
    required bool isActive,
    List<String>? branchIds,
  }) async {
    final permCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.purchasesManage,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        final existing = await _db.customSelect(
          'SELECT id FROM suppliers WHERE company_id = ? AND id = ? AND deleted_at IS NULL LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(supplierId),
          ],
        ).get();

        if (existing.isEmpty) {
          throw const _PurchaseTxException(
            ValidationFailure(
              code: 'ERR_SUPPLIER_NOT_FOUND',
              messageAr: 'المورد المطلوب تعديله غير موجود.',
              messageEn: 'Supplier not found.',
            ),
          );
        }

        await _db.customStatement(
          '''
          UPDATE suppliers
          SET name_ar = ?, name_en = ?, phone = ?, email = ?, tax_number = ?,
              address = ?, notes = ?, is_active = ?, updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            nameAr.trim(),
            nameEn?.trim(),
            phone?.trim(),
            email?.trim(),
            taxNumber?.trim(),
            address?.trim(),
            notes?.trim(),
            isActive ? 1 : 0,
            now,
            companyId,
            supplierId,
          ],
        );

        if (branchIds != null && branchIds.isNotEmpty) {
          final targetBranches = await _resolveTargetBranchIdsInTx(
            accessContext: accessContext,
            companyId: companyId,
            requestedBranchIds: branchIds,
          );
          await _db.customStatement(
            'DELETE FROM branch_suppliers WHERE company_id = ? AND supplier_id = ?;',
            [companyId, supplierId],
          );
          for (final bId in targetBranches) {
            await _db.customStatement(
              '''
              INSERT INTO branch_suppliers (
                id, company_id, branch_id, supplier_id, is_active, created_at, updated_at
              ) VALUES (?, ?, ?, ?, 1, ?, ?);
              ''',
              [IdGenerator.newUuidV7(), companyId, bId, supplierId, now, now],
            );
          }
        }

        await _insertAuditLogInTx(
          companyId: companyId,
          actorUserId: accessContext.actorUserId,
          actionType: 'SUPPLIER_UPDATED',
          entityTable: 'suppliers',
          entityId: supplierId,
          payload: {
            'nameAr': nameAr.trim(),
            'isActive': isActive,
            if (branchIds != null) 'branchIds': branchIds,
          },
          timestamp: now,
        );
      });

      return await getSupplierById(
        accessContext: accessContext,
        companyId: companyId,
        supplierId: supplierId,
      );
    } on _PurchaseTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_UPDATE_SUPPLIER',
          messageAr: 'تعذر تحديث بيانات المورد.',
          messageEn: 'Failed to update supplier: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, SupplierEntity>> setSupplierBranches({
    required AccessContext accessContext,
    required String companyId,
    required String supplierId,
    required List<String> branchIds,
  }) async {
    final permCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.purchasesManage,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        final existing = await _db.customSelect(
          'SELECT id FROM suppliers WHERE company_id = ? AND id = ? AND deleted_at IS NULL LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(supplierId),
          ],
        ).get();
        if (existing.isEmpty) {
          throw const _PurchaseTxException(
            ValidationFailure(
              code: 'ERR_SUPPLIER_NOT_FOUND',
              messageAr: 'المورد المطلوب غير موجود.',
              messageEn: 'Supplier not found.',
            ),
          );
        }

        final targetBranches = await _resolveTargetBranchIdsInTx(
          accessContext: accessContext,
          companyId: companyId,
          requestedBranchIds: branchIds,
        );

        await _db.customStatement(
          'DELETE FROM branch_suppliers WHERE company_id = ? AND supplier_id = ?;',
          [companyId, supplierId],
        );

        for (final bId in targetBranches) {
          await _db.customStatement(
            '''
            INSERT INTO branch_suppliers (
              id, company_id, branch_id, supplier_id, is_active, created_at, updated_at
            ) VALUES (?, ?, ?, ?, 1, ?, ?);
            ''',
            [IdGenerator.newUuidV7(), companyId, bId, supplierId, now, now],
          );
        }

        await _insertAuditLogInTx(
          companyId: companyId,
          actorUserId: accessContext.actorUserId,
          actionType: 'SUPPLIER_BRANCHES_UPDATED',
          entityTable: 'branch_suppliers',
          entityId: supplierId,
          payload: {'branchIds': targetBranches},
          timestamp: now,
        );
      });

      return await getSupplierById(
        accessContext: accessContext,
        companyId: companyId,
        supplierId: supplierId,
      );
    } on _PurchaseTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_SET_SUPPLIER_BRANCHES',
          messageAr: 'تعذر تحديث فروع المورد.',
          messageEn: 'Failed to assign supplier branches: $e',
        ),
      );
    }
  }

  // ===========================================================================
  // 2. PURCHASE INVOICES & STOCK RECEIVING
  // ===========================================================================

  @override
  Future<Either<Failure, PurchaseInvoiceEntity>> createPurchaseInvoice({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String supplierId,
    String? supplierReferenceNumber,
    required String currencyCode,
    required List<PurchaseLineDraft> lines,
    int invoiceDiscountMinor = 0,
    int additionalCostsMinor = 0,
    int paidAmountMinor = 0,
    SupplierPaymentMethod paymentMethod = SupplierPaymentMethod.cash,
    required bool receiveImmediately,
    required String idempotencyKey,
    String? notes,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.purchasesManage,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      // 1. Fast Idempotency Check: repeated submission returns existing invoice without duplicating stock!
      final existingRows = await _db.customSelect(
        'SELECT id FROM purchase_invoices WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(idempotencyKey.trim()),
        ],
      ).get();

      if (existingRows.isNotEmpty) {
        return await getPurchaseInvoiceById(
          accessContext: accessContext,
          companyId: companyId,
          invoiceId: existingRows.first.read<String>('id'),
        );
      }

      final invoiceId = IdGenerator.newUuidV7();
      final now = DateTime.now().millisecondsSinceEpoch;
      final totals = PurchaseTotals.calculate(
        items: lines,
        invoiceDiscountMinor: invoiceDiscountMinor,
        additionalCostsMinor: additionalCostsMinor,
      );

      await _db.transaction(() async {
        // Re-check idempotency inside transaction
        final txExisting = await _db.customSelect(
          'SELECT id FROM purchase_invoices WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(idempotencyKey.trim()),
          ],
        ).get();
        if (txExisting.isNotEmpty) {
          return;
        }

        // Validate Supplier belongs to companyId and is active
        final supRows = await _db.customSelect(
          'SELECT name_ar, is_active FROM suppliers WHERE company_id = ? AND id = ? AND deleted_at IS NULL LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(supplierId),
          ],
        ).get();

        if (supRows.isEmpty || supRows.first.read<int>('is_active') != 1) {
          throw const _PurchaseTxException(
            ValidationFailure(
              code: 'ERR_INVALID_OR_INACTIVE_SUPPLIER',
              messageAr: 'المورد المحدد غير موجود في هذه الشركة أو أنه معطل.',
              messageEn: 'Selected supplier does not belong to this company or is inactive.',
            ),
          );
        }
        final supplierNameSnapshot = supRows.first.read<String>('name_ar');

        // Enforce per-branch supplier assignment when mappings exist for this supplier
        await _ensureSupplierAllowedOnBranchInTx(
          companyId: companyId,
          branchId: branchId,
          supplierId: supplierId,
        );

        // Validate Branch & Receiving Warehouse belong to companyId and are active
        final bwRows = await _db.customSelect(
          '''
          SELECT b.invoice_prefix, b.is_active AS b_active, w.is_active AS w_active
          FROM branches b
          INNER JOIN warehouses w ON w.company_id = b.company_id AND w.branch_id = b.id
          WHERE b.company_id = ? AND b.id = ? AND w.id = ?
            AND b.deleted_at IS NULL AND w.deleted_at IS NULL
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
            Variable.withString(warehouseId),
          ],
        ).get();

        if (bwRows.isEmpty ||
            bwRows.first.read<int>('b_active') != 1 ||
            bwRows.first.read<int>('w_active') != 1) {
          throw const _PurchaseTxException(
            ValidationFailure(
              code: 'ERR_INVALID_PURCHASE_BRANCH_WAREHOUSE',
              messageAr:
                  'فرع ومستودع الاستلام المحددان غير نشطين أو لا ينتميان للشركة.',
              messageEn:
                  'Selected branch or receiving warehouse is inactive or invalid for this company.',
            ),
          );
        }
        final branchPrefix = bwRows.first.read<String>('invoice_prefix');

        // Generate sequential purchase invoice number (<PREFIX>-PUR-000001)
        final invoiceNumber = await _nextPurchaseDocNumberInTx(
          companyId: companyId,
          branchId: branchId,
          branchPrefix: branchPrefix,
          docTag: 'PUR',
        );

        final initialStatus = receiveImmediately
            ? PurchaseInvoiceStatus.received
            : PurchaseInvoiceStatus.draft;
        final receiveKey =
            receiveImmediately ? 'rx_init_${idempotencyKey.trim()}' : null;

        await _db.customStatement(
          '''
          INSERT INTO purchase_invoices (
            id, company_id, branch_id, warehouse_id, supplier_id,
            supplier_name_snapshot, invoice_number, supplier_reference_number,
            invoice_type, status, original_invoice_id, currency_code,
            subtotal_minor, line_discounts_total_minor, invoice_discount_minor,
            additional_costs_minor, tax_total_minor, net_total_minor,
            paid_amount_minor, idempotency_key, receive_idempotency_key,
            created_by_user_id, received_by_user_id, notes,
            created_at, received_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            invoiceId,
            companyId,
            branchId,
            warehouseId,
            supplierId,
            supplierNameSnapshot,
            invoiceNumber,
            supplierReferenceNumber,
            PurchaseInvoiceType.purchase.code,
            initialStatus.code,
            currencyCode,
            totals.subtotalMinor,
            totals.lineDiscountsTotalMinor,
            totals.invoiceDiscountMinor,
            totals.additionalCostsMinor,
            totals.taxTotalMinor,
            totals.netTotalMinor,
            receiveImmediately ? paidAmountMinor : 0,
            idempotencyKey.trim(),
            receiveKey,
            accessContext.actorUserId,
            receiveImmediately ? accessContext.actorUserId : null,
            notes,
            now,
            receiveImmediately ? now : null,
            now,
          ],
        );

        // Insert historical purchase lines
        final persistedLines = <_InsertedPurchaseLineMeta>[];
        for (final calc in totals.calculatedLines) {
          final draft = calc.item;

          // Verify product, variant, and unit belong to companyId
          final metaRows = await _db.customSelect(
            '''
            SELECT p.sku, p.name_ar AS p_name, p.base_unit_id,
                   v.name_ar AS v_name, u.name_ar AS u_name
            FROM products p
            INNER JOIN product_variants v ON v.company_id = p.company_id AND v.product_id = p.id
            INNER JOIN units_of_measure u ON u.company_id = p.company_id AND u.id = ?
            WHERE p.company_id = ? AND p.id = ? AND v.id = ?
              AND p.deleted_at IS NULL AND v.deleted_at IS NULL
            LIMIT 1;
            ''',
            variables: [
              Variable.withString(draft.unit.id),
              Variable.withString(companyId),
              Variable.withString(draft.product.id),
              Variable.withString(draft.variant.id),
            ],
          ).get();

          if (metaRows.isEmpty) {
            throw const _PurchaseTxException(
              ValidationFailure(
                code: 'ERR_INVALID_PURCHASE_PRODUCT_RELATION',
                messageAr:
                    'أحد الأصناف أو الوحدات في فاتورة المشتريات لا ينتمي لهذه الشركة.',
                messageEn:
                    'A product, variant, or unit in the purchase invoice does not belong to this company.',
              ),
            );
          }

          final meta = metaRows.first;
          final lineId = IdGenerator.newUuidV7();
          final baseQtyScaled = draft.baseQuantityScaled;

          await _db.customStatement(
            '''
            INSERT INTO purchase_invoice_lines (
              id, company_id, invoice_id, original_line_id,
              product_id, variant_id, unit_id,
              product_sku_snapshot, product_name_ar_snapshot,
              variant_name_ar_snapshot, unit_name_ar_snapshot,
              conversion_factor_scaled, quantity_scaled, base_quantity_scaled,
              returned_quantity_scaled, unit_cost_minor, line_gross_minor,
              line_discount_minor, allocated_invoice_discount_minor,
              allocated_landed_cost_minor, effective_base_unit_cost_minor,
              tax_rate_bps_snapshot, is_tax_inclusive_snapshot,
              line_tax_minor, line_net_minor, created_at
            ) VALUES (?, ?, ?, NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            ''',
            [
              lineId,
              companyId,
              invoiceId,
              draft.product.id,
              draft.variant.id,
              draft.unit.id,
              meta.read<String>('sku'),
              meta.read<String>('p_name'),
              meta.read<String>('v_name'),
              meta.read<String>('u_name'),
              draft.conversionFactorScaled,
              draft.quantityScaled,
              baseQtyScaled,
              draft.unitCostMinor,
              calc.lineGrossMinor,
              calc.lineDiscountMinor,
              calc.allocatedInvoiceDiscountMinor,
              calc.allocatedLandedCostMinor,
              calc.effectiveBaseUnitCostMinor,
              draft.taxRateBps,
              draft.isTaxInclusive ? 1 : 0,
              calc.lineTaxMinor,
              calc.lineNetMinor,
              now,
            ],
          );

          persistedLines.add(
            _InsertedPurchaseLineMeta(
              lineId: lineId,
              productId: draft.product.id,
              variantId: draft.variant.id,
              unitId: draft.unit.id,
              conversionFactorScaled: draft.conversionFactorScaled,
              quantityScaled: draft.quantityScaled,
              effectiveBaseUnitCostMinor: calc.effectiveBaseUnitCostMinor,
            ),
          );
        }

        // If receiveImmediately == true, receive stock & update supplier balances atomically
        if (receiveImmediately) {
          await _executeReceiveStockAndSupplierUpdateInTx(
            accessContext: accessContext,
            companyId: companyId,
            branchId: branchId,
            warehouseId: warehouseId,
            supplierId: supplierId,
            invoiceId: invoiceId,
            invoiceNumber: invoiceNumber,
            currencyCode: currencyCode,
            netTotalMinor: totals.netTotalMinor,
            initialPaidMinor: paidAmountMinor,
            paymentMethod: paymentMethod,
            lines: persistedLines,
            timestamp: now,
          );
        }

        await _insertAuditLogInTx(
          companyId: companyId,
          actorUserId: accessContext.actorUserId,
          actionType: receiveImmediately
              ? 'PURCHASE_INVOICE_CREATED_AND_RECEIVED'
              : 'PURCHASE_INVOICE_DRAFT_CREATED',
          entityTable: 'purchase_invoices',
          entityId: invoiceId,
          payload: {
            'invoiceNumber': invoiceNumber,
            'supplierId': supplierId,
            'warehouseId': warehouseId,
            'netTotalMinor': totals.netTotalMinor,
            'paidAmountMinor': receiveImmediately ? paidAmountMinor : 0,
            'status': initialStatus.code,
          },
          timestamp: now,
        );
      });

      return await getPurchaseInvoiceById(
        accessContext: accessContext,
        companyId: companyId,
        invoiceId: invoiceId,
      );
    } on _PurchaseTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CREATE_PURCHASE_INVOICE',
          messageAr: 'تعذر حفظ فاتورة المشتريات.',
          messageEn: 'Failed to create purchase invoice: $e',
        ),
      );
    }
  }

  Future<Either<Failure, PurchaseInvoiceEntity>> createDraftPurchaseInvoice({
    required AccessContext accessContext,
    required CreatePurchaseInvoiceInput input,
  }) {
    return createPurchaseInvoice(
      accessContext: accessContext,
      companyId: input.companyId,
      branchId: input.branchId,
      warehouseId: input.warehouseId,
      supplierId: input.supplierId,
      supplierReferenceNumber: input.supplierReferenceNumber,
      currencyCode: input.currencyCode,
      lines: input.lines.map((l) => l.toDraft()).toList(),
      invoiceDiscountMinor: input.invoiceDiscountMinor,
      additionalCostsMinor: input.additionalCostsMinor,
      paidAmountMinor: input.paidAmountMinor,
      paymentMethod: input.paymentMethod,
      receiveImmediately: false,
      idempotencyKey: input.idempotencyKey,
      notes: input.notes,
    );
  }

  @override
  Future<Either<Failure, PurchaseInvoiceEntity>> receivePurchaseInvoice({
    required AccessContext accessContext,
    required String companyId,
    required String invoiceId,
    required String receiveIdempotencyKey,
    int initialPaidAmountMinor = 0,
    String? notes,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        final invRows = await _db.customSelect(
          '''
          SELECT * FROM purchase_invoices
          WHERE company_id = ? AND id = ?
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(invoiceId),
          ],
        ).get();

        if (invRows.isEmpty) {
          throw const _PurchaseTxException(
            ValidationFailure(
              code: 'ERR_PURCHASE_INVOICE_NOT_FOUND',
              messageAr: 'فاتورة المشتريات غير موجودة في هذه الشركة.',
              messageEn: 'Purchase invoice not found in this company.',
            ),
          );
        }

        final inv = invRows.first;
        final branchId = inv.read<String>('branch_id');

        final permCheck = AuthorizationGuard.checkBranchPermission(
          context: accessContext,
          targetCompanyId: companyId,
          targetBranchId: branchId,
          requiredPermission: PermissionKeys.purchasesManage,
        );
        if (permCheck.isLeft()) {
          throw _PurchaseTxException(permCheck.getLeft().toNullable()!);
        }

        final currentStatus =
            PurchaseInvoiceStatus.fromCode(inv.read<String>('status'));
        final existingReceiveKey =
            inv.readNullable<String>('receive_idempotency_key');

        // Idempotent retry with the same receiveIdempotencyKey: return without duplicating stock!
        if (currentStatus != PurchaseInvoiceStatus.draft &&
            existingReceiveKey == receiveIdempotencyKey.trim()) {
          return;
        }

        // Prevent receiving a purchase more than once!
        if (currentStatus != PurchaseInvoiceStatus.draft) {
          throw const _PurchaseTxException(
            ConflictFailure(
              code: 'ERR_PURCHASE_ALREADY_RECEIVED',
              messageAr:
                  'تم استلام بضاعة فاتورة المشتريات هذه مسبقاً ولا يمكن تكرار الاستلام.',
              messageEn:
                  'This purchase invoice has already been received into inventory.',
            ),
          );
        }

        final warehouseId = inv.read<String>('warehouse_id');
        final supplierId = inv.read<String>('supplier_id');
        final invoiceNumber = inv.read<String>('invoice_number');
        final currencyCode = inv.read<String>('currency_code');
        final netTotalMinor = inv.read<int>('net_total_minor');

        final lineRows = await _db.customSelect(
          '''
          SELECT * FROM purchase_invoice_lines
          WHERE company_id = ? AND invoice_id = ?
          ORDER BY rowid ASC;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(invoiceId),
          ],
        ).get();

        final linesMeta = lineRows
            .map(
              (r) => _InsertedPurchaseLineMeta(
                lineId: r.read<String>('id'),
                productId: r.read<String>('product_id'),
                variantId: r.read<String>('variant_id'),
                unitId: r.read<String>('unit_id'),
                conversionFactorScaled: r.read<int>('conversion_factor_scaled'),
                quantityScaled: r.read<int>('quantity_scaled'),
                effectiveBaseUnitCostMinor:
                    r.read<int>('effective_base_unit_cost_minor'),
              ),
            )
            .toList();

        await _db.customStatement(
          '''
          UPDATE purchase_invoices
          SET status = ?,
              paid_amount_minor = paid_amount_minor + ?,
              receive_idempotency_key = ?,
              received_by_user_id = ?,
              received_at = ?,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            PurchaseInvoiceStatus.received.code,
            initialPaidAmountMinor > 0 ? initialPaidAmountMinor : 0,
            receiveIdempotencyKey.trim(),
            accessContext.actorUserId,
            now,
            now,
            companyId,
            invoiceId,
          ],
        );

        await _executeReceiveStockAndSupplierUpdateInTx(
          accessContext: accessContext,
          companyId: companyId,
          branchId: branchId,
          warehouseId: warehouseId,
          supplierId: supplierId,
          invoiceId: invoiceId,
          invoiceNumber: invoiceNumber,
          currencyCode: currencyCode,
          netTotalMinor: netTotalMinor,
          initialPaidMinor: initialPaidAmountMinor > 0 ? initialPaidAmountMinor : 0,
          paymentMethod: SupplierPaymentMethod.cash,
          lines: linesMeta,
          timestamp: now,
        );

        await _insertAuditLogInTx(
          companyId: companyId,
          actorUserId: accessContext.actorUserId,
          actionType: 'PURCHASE_INVOICE_RECEIVED',
          entityTable: 'purchase_invoices',
          entityId: invoiceId,
          payload: {
            'invoiceNumber': invoiceNumber,
            'warehouseId': warehouseId,
            'netTotalMinor': netTotalMinor,
            'notes': notes,
          },
          timestamp: now,
        );
      });

      return await getPurchaseInvoiceById(
        accessContext: accessContext,
        companyId: companyId,
        invoiceId: invoiceId,
      );
    } on _PurchaseTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_RECEIVE_PURCHASE_INVOICE',
          messageAr: 'تعذر إتمام استلام بضاعة فاتورة المشتريات.',
          messageEn: 'Failed to receive purchase invoice: $e',
        ),
      );
    }
  }

  // ===========================================================================
  // 3. PURCHASE RETURNS
  // ===========================================================================

  Future<Either<Failure, PurchaseInvoiceEntity>> submitPurchaseReturn({
    required AccessContext accessContext,
    required SubmitPurchaseReturnInput input,
  }) {
    return createPurchaseReturn(
      accessContext: accessContext,
      companyId: input.companyId,
      originalInvoiceId: input.originalInvoiceId,
      returnLines: input.lines,
      idempotencyKey: input.idempotencyKey,
      notes: input.notes,
    );
  }

  @override
  Future<Either<Failure, PurchaseInvoiceEntity>> createPurchaseReturn({
    required AccessContext accessContext,
    required String companyId,
    required String originalInvoiceId,
    required List<PurchaseReturnLineInput> returnLines,
    required String idempotencyKey,
    String? notes,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      // 1. Fast Idempotency Check
      final existingRows = await _db.customSelect(
        'SELECT id FROM purchase_invoices WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(idempotencyKey.trim()),
        ],
      ).get();

      if (existingRows.isNotEmpty) {
        return await getPurchaseInvoiceById(
          accessContext: accessContext,
          companyId: companyId,
          invoiceId: existingRows.first.read<String>('id'),
        );
      }

      final returnInvoiceId = IdGenerator.newUuidV7();
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        final txExisting = await _db.customSelect(
          'SELECT id FROM purchase_invoices WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(idempotencyKey.trim()),
          ],
        ).get();
        if (txExisting.isNotEmpty) {
          return;
        }

        // Load original purchase invoice
        final origRows = await _db.customSelect(
          '''
          SELECT * FROM purchase_invoices
          WHERE company_id = ? AND id = ?
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(originalInvoiceId),
          ],
        ).get();

        if (origRows.isEmpty) {
          throw const _PurchaseTxException(
            ValidationFailure(
              code: 'ERR_ORIGINAL_PURCHASE_NOT_FOUND',
              messageAr: 'فاتورة المشتريات الأصلية غير موجودة في هذه الشركة.',
              messageEn: 'Original purchase invoice not found in this company.',
            ),
          );
        }

        final orig = origRows.first;
        final branchId = orig.read<String>('branch_id');
        final warehouseId = orig.read<String>('warehouse_id');
        final supplierId = orig.read<String>('supplier_id');
        final supplierNameSnapshot = orig.read<String>('supplier_name_snapshot');
        final currencyCode = orig.read<String>('currency_code');
        final origType =
            PurchaseInvoiceType.fromCode(orig.read<String>('invoice_type'));
        final origStatus =
            PurchaseInvoiceStatus.fromCode(orig.read<String>('status'));

        final permCheck = AuthorizationGuard.checkBranchPermission(
          context: accessContext,
          targetCompanyId: companyId,
          targetBranchId: branchId,
          requiredPermission: PermissionKeys.purchasesManage,
        );
        if (permCheck.isLeft()) {
          throw _PurchaseTxException(permCheck.getLeft().toNullable()!);
        }

        if (origType != PurchaseInvoiceType.purchase ||
            (origStatus != PurchaseInvoiceStatus.received &&
                origStatus != PurchaseInvoiceStatus.partiallyReturned)) {
          throw const _PurchaseTxException(
            ValidationFailure(
              code: 'ERR_PURCHASE_NOT_ELIGIBLE_FOR_RETURN',
              messageAr:
                  'لا يمكن إصدار مرتجع مشتريات إلا لفاتورة مشتريات تم استلام بضاعتها فعلياً.',
              messageEn:
                  'Purchase returns can only reference a received purchase invoice.',
            ),
          );
        }

        final origLineRows = await _db.customSelect(
          '''
          SELECT * FROM purchase_invoice_lines
          WHERE company_id = ? AND invoice_id = ?;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(originalInvoiceId),
          ],
        ).get();

        final origLinesById = {
          for (final r in origLineRows) r.read<String>('id'): r,
        };

        final branchRow = await _db.customSelect(
          'SELECT invoice_prefix FROM branches WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
          ],
        ).getSingle();
        final branchPrefix = branchRow.read<String>('invoice_prefix');

        final returnNumber = await _nextPurchaseDocNumberInTx(
          companyId: companyId,
          branchId: branchId,
          branchPrefix: branchPrefix,
          docTag: 'PRET',
        );

        int returnSubtotalMinor = 0;
        int returnLineDiscMinor = 0;
        int returnAllocInvDiscMinor = 0;
        int returnAllocLandedMinor = 0;
        int returnTaxMinor = 0;
        int returnNetMinor = 0;

        final returnLineInserts = <Map<String, Object?>>[];

        for (final req in returnLines) {
          if (req.returnQuantityScaled <= 0) continue;

          final origLine = origLinesById[req.originalLineId];
          if (origLine == null) {
            throw const _PurchaseTxException(
              ValidationFailure(
                code: 'ERR_RETURN_LINE_NOT_IN_PURCHASE',
                messageAr:
                    'أحد بنود المرتجع لا ينتمي إلى فاتورة المشتريات الأصلية.',
                messageEn:
                    'Return line does not belong to the original purchase invoice.',
              ),
            );
          }

          final origQtyScaled = origLine.read<int>('quantity_scaled');
          final alreadyReturnedScaled =
              origLine.read<int>('returned_quantity_scaled');
          final remainingScaled = origQtyScaled - alreadyReturnedScaled;

          if (req.returnQuantityScaled > remainingScaled) {
            throw const _PurchaseTxException(
              ValidationFailure(
                code: 'ERR_PURCHASE_RETURN_EXCEEDS_RECEIVED_QTY',
                messageAr:
                    'الكمية المرتجعة للمورد تتجاوز الكمية المتبقية القابلة للإرجاع في الفاتورة الأصلية.',
                messageEn:
                    'Purchase return quantity exceeds remaining returnable quantity on the original invoice.',
              ),
            );
          }

          final convFactorScaled =
              origLine.read<int>('conversion_factor_scaled');
          final retBaseQtyScaled =
              UnitConversionCalculator.toBaseQuantityScaled(
            unitQuantityScaled: req.returnQuantityScaled,
            conversionFactorScaled: convFactorScaled,
          );

          // Pro-rata historical amounts from the original purchase line
          final origGross = origLine.read<int>('line_gross_minor');
          final origLineDisc = origLine.read<int>('line_discount_minor');
          final origInvDisc =
              origLine.read<int>('allocated_invoice_discount_minor');
          final origLanded =
              origLine.read<int>('allocated_landed_cost_minor');
          final origTax = origLine.read<int>('line_tax_minor');
          final origNet = origLine.read<int>('line_net_minor');
          final effectiveBaseCost =
              origLine.read<int>('effective_base_unit_cost_minor');

          late final int retGross;
          late final int retLineDisc;
          late final int retInvDisc;
          late final int retLanded;
          late final int retTax;
          late final int retNet;

          if (req.returnQuantityScaled == remainingScaled) {
            // Final return for this line: reconcile exact remainder against prior returns
            final priorSums = await _db.customSelect(
              '''
              SELECT
                COALESCE(SUM(line_gross_minor), 0) AS sum_gross,
                COALESCE(SUM(line_discount_minor), 0) AS sum_line_disc,
                COALESCE(SUM(allocated_invoice_discount_minor), 0) AS sum_inv_disc,
                COALESCE(SUM(allocated_landed_cost_minor), 0) AS sum_landed,
                COALESCE(SUM(line_tax_minor), 0) AS sum_tax,
                COALESCE(SUM(line_net_minor), 0) AS sum_net
              FROM purchase_invoice_lines
              WHERE company_id = ? AND original_line_id = ?;
              ''',
              variables: [
                Variable.withString(companyId),
                Variable.withString(req.originalLineId),
              ],
            ).getSingle();

            retGross = origGross - priorSums.read<int>('sum_gross');
            retLineDisc = origLineDisc - priorSums.read<int>('sum_line_disc');
            retInvDisc = origInvDisc - priorSums.read<int>('sum_inv_disc');
            retLanded = origLanded - priorSums.read<int>('sum_landed');
            retTax = origTax - priorSums.read<int>('sum_tax');
            retNet = origNet - priorSums.read<int>('sum_net');
          } else {
            retGross =
                (origGross * req.returnQuantityScaled) ~/ origQtyScaled;
            retLineDisc =
                (origLineDisc * req.returnQuantityScaled) ~/ origQtyScaled;
            retInvDisc =
                (origInvDisc * req.returnQuantityScaled) ~/ origQtyScaled;
            retLanded =
                (origLanded * req.returnQuantityScaled) ~/ origQtyScaled;
            retTax =
                (origTax * req.returnQuantityScaled) ~/ origQtyScaled;
            retNet =
                (origNet * req.returnQuantityScaled) ~/ origQtyScaled;
          }

          returnSubtotalMinor += retGross;
          returnLineDiscMinor += retLineDisc;
          returnAllocInvDiscMinor += retInvDisc;
          returnAllocLandedMinor += retLanded;
          returnTaxMinor += retTax;
          returnNetMinor += retNet;

          final retLineId = IdGenerator.newUuidV7();
          returnLineInserts.add({
            'id': retLineId,
            'orig_line_id': req.originalLineId,
            'product_id': origLine.read<String>('product_id'),
            'variant_id': origLine.read<String>('variant_id'),
            'unit_id': origLine.read<String>('unit_id'),
            'sku': origLine.read<String>('product_sku_snapshot'),
            'p_name': origLine.read<String>('product_name_ar_snapshot'),
            'v_name': origLine.read<String>('variant_name_ar_snapshot'),
            'u_name': origLine.read<String>('unit_name_ar_snapshot'),
            'conv': convFactorScaled,
            'qty_scaled': req.returnQuantityScaled,
            'base_qty_scaled': retBaseQtyScaled,
            'unit_cost_minor': origLine.read<int>('unit_cost_minor'),
            'gross': retGross,
            'line_disc': retLineDisc,
            'inv_disc': retInvDisc,
            'landed': retLanded,
            'eff_base_cost': effectiveBaseCost,
            'tax_rate': origLine.read<int>('tax_rate_bps_snapshot'),
            'tax_inc': origLine.read<int>('is_tax_inclusive_snapshot'),
            'tax': retTax,
            'net': retNet,
          });

          // Update returned_quantity_scaled on original line
          await _db.customStatement(
            '''
            UPDATE purchase_invoice_lines
            SET returned_quantity_scaled = returned_quantity_scaled + ?
            WHERE company_id = ? AND id = ?;
            ''',
            [
              req.returnQuantityScaled,
              companyId,
              req.originalLineId,
            ],
          );
        }

        // Insert PURCHASE_RETURN header
        await _db.customStatement(
          '''
          INSERT INTO purchase_invoices (
            id, company_id, branch_id, warehouse_id, supplier_id,
            supplier_name_snapshot, invoice_number, supplier_reference_number,
            invoice_type, status, original_invoice_id, currency_code,
            subtotal_minor, line_discounts_total_minor, invoice_discount_minor,
            additional_costs_minor, tax_total_minor, net_total_minor,
            paid_amount_minor, idempotency_key, receive_idempotency_key,
            created_by_user_id, received_by_user_id, notes,
            created_at, received_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, NULL, ?, ?, ?, ?, ?, ?);
          ''',
          [
            returnInvoiceId,
            companyId,
            branchId,
            warehouseId,
            supplierId,
            supplierNameSnapshot,
            returnNumber,
            PurchaseInvoiceType.purchaseReturn.code,
            PurchaseInvoiceStatus.received.code,
            originalInvoiceId,
            currencyCode,
            returnSubtotalMinor,
            returnLineDiscMinor,
            returnAllocInvDiscMinor,
            returnAllocLandedMinor,
            returnTaxMinor,
            returnNetMinor,
            idempotencyKey.trim(),
            accessContext.actorUserId,
            accessContext.actorUserId,
            notes,
            now,
            now,
            now,
          ],
        );

        // Insert return lines & deduct inventory from warehouse
        for (final rl in returnLineInserts) {
          final retLineId = rl['id'] as String;
          await _db.customStatement(
            '''
            INSERT INTO purchase_invoice_lines (
              id, company_id, invoice_id, original_line_id,
              product_id, variant_id, unit_id,
              product_sku_snapshot, product_name_ar_snapshot,
              variant_name_ar_snapshot, unit_name_ar_snapshot,
              conversion_factor_scaled, quantity_scaled, base_quantity_scaled,
              returned_quantity_scaled, unit_cost_minor, line_gross_minor,
              line_discount_minor, allocated_invoice_discount_minor,
              allocated_landed_cost_minor, effective_base_unit_cost_minor,
              tax_rate_bps_snapshot, is_tax_inclusive_snapshot,
              line_tax_minor, line_net_minor, created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            ''',
            [
              retLineId,
              companyId,
              returnInvoiceId,
              rl['orig_line_id'],
              rl['product_id'],
              rl['variant_id'],
              rl['unit_id'],
              rl['sku'],
              rl['p_name'],
              rl['v_name'],
              rl['u_name'],
              rl['conv'],
              rl['qty_scaled'],
              rl['base_qty_scaled'],
              rl['unit_cost_minor'],
              rl['gross'],
              rl['line_disc'],
              rl['inv_disc'],
              rl['landed'],
              rl['eff_base_cost'],
              rl['tax_rate'],
              rl['tax_inc'],
              rl['tax'],
              rl['net'],
              now,
            ],
          );

          final moveRes = await _inventoryRepository.recordStockMovement(
            accessContext: accessContext,
            companyId: companyId,
            branchId: branchId,
            warehouseId: warehouseId,
            productId: rl['product_id'] as String,
            variantId: rl['variant_id'] as String,
            unitId: rl['unit_id'] as String,
            movementType: StockMovementType.purchaseReturn,
            conversionFactorScaled: rl['conv'] as int,
            enteredQuantityScaled: rl['qty_scaled'] as int,
            unitCostMinor: rl['eff_base_cost'] as int,
            referenceType: 'PURCHASE_RETURN',
            referenceId: returnInvoiceId,
            idempotencyKey: 'pur_ret_${returnInvoiceId}_$retLineId',
            reasonNote: 'مرتجع مشتريات رقم $returnNumber',
          );

          if (moveRes.isLeft()) {
            throw _PurchaseTxException(moveRes.getLeft().toNullable()!);
          }
        }

        // Update original purchase invoice status (PARTIALLY_RETURNED or RETURNED)
        final updatedOrigLines = await _db.customSelect(
          '''
          SELECT quantity_scaled, returned_quantity_scaled
          FROM purchase_invoice_lines
          WHERE company_id = ? AND invoice_id = ?;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(originalInvoiceId),
          ],
        ).get();

        final allReturned = updatedOrigLines.every(
          (r) =>
              r.read<int>('returned_quantity_scaled') >=
              r.read<int>('quantity_scaled'),
        );
        final newOrigStatus = allReturned
            ? PurchaseInvoiceStatus.returned
            : PurchaseInvoiceStatus.partiallyReturned;

        await _db.customStatement(
          '''
          UPDATE purchase_invoices
          SET status = ?, updated_at = ?, sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            newOrigStatus.code,
            now,
            companyId,
            originalInvoiceId,
          ],
        );

        // Update supplier balances: increase total_returned_minor and recompute current_balance_minor
        await _db.customStatement(
          '''
          UPDATE suppliers
          SET total_returned_minor = total_returned_minor + ?,
              current_balance_minor = opening_balance_minor + total_invoiced_minor - (total_returned_minor + ?) - total_paid_minor,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            returnNetMinor,
            returnNetMinor,
            now,
            companyId,
            supplierId,
          ],
        );

        await _insertAuditLogInTx(
          companyId: companyId,
          actorUserId: accessContext.actorUserId,
          actionType: 'PURCHASE_RETURN_CREATED',
          entityTable: 'purchase_invoices',
          entityId: returnInvoiceId,
          payload: {
            'returnNumber': returnNumber,
            'originalInvoiceId': originalInvoiceId,
            'supplierId': supplierId,
            'warehouseId': warehouseId,
            'returnNetMinor': returnNetMinor,
          },
          timestamp: now,
        );
      });

      return await getPurchaseInvoiceById(
        accessContext: accessContext,
        companyId: companyId,
        invoiceId: returnInvoiceId,
      );
    } on _PurchaseTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CREATE_PURCHASE_RETURN',
          messageAr: 'تعذر إصدار مرتجع المشتريات.',
          messageEn: 'Failed to create purchase return: $e',
        ),
      );
    }
  }

  // ===========================================================================
  // 4. SUPPLIER PAYMENTS & QUERIES
  // ===========================================================================

  @override
  Future<Either<Failure, SupplierPaymentEntity>> recordSupplierPayment({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String supplierId,
    String? purchaseInvoiceId,
    required int amountMinor,
    SupplierPaymentMethod paymentMethod = SupplierPaymentMethod.cash,
    String? referenceNumber,
    required String idempotencyKey,
    String? notes,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.purchasesManage,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      // 1. Idempotency check
      final existingRows = await _db.customSelect(
        '''
        SELECT sp.*, s.name_ar AS supplier_name_ar
        FROM supplier_payments sp
        INNER JOIN suppliers s ON s.company_id = sp.company_id AND s.id = sp.supplier_id
        WHERE sp.company_id = ? AND sp.idempotency_key = ?
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(idempotencyKey.trim()),
        ],
      ).get();

      if (existingRows.isNotEmpty) {
        return Right(_mapSupplierPaymentRow(existingRows.first));
      }

      final paymentId = IdGenerator.newUuidV7();
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        final txExisting = await _db.customSelect(
          'SELECT id FROM supplier_payments WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(idempotencyKey.trim()),
          ],
        ).get();
        if (txExisting.isNotEmpty) {
          return;
        }

        // Validate Supplier belongs to companyId
        final supRows = await _db.customSelect(
          'SELECT currency_code, is_active FROM suppliers WHERE company_id = ? AND id = ? AND deleted_at IS NULL LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(supplierId),
          ],
        ).get();

        if (supRows.isEmpty || supRows.first.read<int>('is_active') != 1) {
          throw const _PurchaseTxException(
            ValidationFailure(
              code: 'ERR_SUPPLIER_NOT_FOUND_OR_INACTIVE',
              messageAr: 'المورد غير موجود في هذه الشركة أو أنه معطل.',
              messageEn: 'Supplier not found in this company or inactive.',
            ),
          );
        }
        final currencyCode = supRows.first.read<String>('currency_code');

        await _ensureSupplierAllowedOnBranchInTx(
          companyId: companyId,
          branchId: branchId,
          supplierId: supplierId,
        );

        // Validate Branch belongs to companyId
        final branchRows = await _db.customSelect(
          'SELECT invoice_prefix FROM branches WHERE company_id = ? AND id = ? AND deleted_at IS NULL LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
          ],
        ).get();
        if (branchRows.isEmpty) {
          throw const _PurchaseTxException(
            ValidationFailure(
              code: 'ERR_INVALID_PAYMENT_BRANCH',
              messageAr: 'الفرع المحدد لا ينتمي إلى هذه الشركة.',
              messageEn: 'Branch does not belong to this company.',
            ),
          );
        }
        final branchPrefix = branchRows.first.read<String>('invoice_prefix');

        // Optional: if linked to a specific purchase invoice, validate & update its paid_amount_minor
        if (purchaseInvoiceId != null && purchaseInvoiceId.trim().isNotEmpty) {
          final invRows = await _db.customSelect(
            '''
            SELECT supplier_id, status, net_total_minor, paid_amount_minor
            FROM purchase_invoices
            WHERE company_id = ? AND id = ?
            LIMIT 1;
            ''',
            variables: [
              Variable.withString(companyId),
              Variable.withString(purchaseInvoiceId),
            ],
          ).get();

          if (invRows.isEmpty ||
              invRows.first.read<String>('supplier_id') != supplierId) {
            throw const _PurchaseTxException(
              ValidationFailure(
                code: 'ERR_PAYMENT_INVOICE_MISMATCH',
                messageAr:
                    'فاتورة المشتريات المرتبطة بالدفعة غير موجودة أو لا تخص هذا المورد.',
                messageEn:
                    'Linked purchase invoice not found or does not belong to this supplier.',
              ),
            );
          }

          final inv = invRows.first;
          if (inv.read<String>('status') == PurchaseInvoiceStatus.draft.code) {
            throw const _PurchaseTxException(
              ValidationFailure(
                code: 'ERR_CANNOT_PAY_DRAFT_PURCHASE',
                messageAr:
                    'يجب استلام فاتورة المشتريات أولاً قبل تسجيل دفعات سداد عليها.',
                messageEn:
                    'Cannot record payment against a draft purchase invoice before it is received.',
              ),
            );
          }

          final netMinor = inv.read<int>('net_total_minor');
          final paidMinor = inv.read<int>('paid_amount_minor');
          if (paidMinor + amountMinor > netMinor) {
            throw const _PurchaseTxException(
              ValidationFailure(
                code: 'ERR_PAYMENT_EXCEEDS_INVOICE_OUTSTANDING',
                messageAr:
                    'قيمة الدفعة تتجاوز الرصيد المتبقي المستحق على فاتورة المشتريات المحددة.',
                messageEn:
                    'Payment amount exceeds the outstanding balance of the selected purchase invoice.',
              ),
            );
          }

          await _db.customStatement(
            '''
            UPDATE purchase_invoices
            SET paid_amount_minor = paid_amount_minor + ?,
                updated_at = ?,
                sync_version = sync_version + 1
            WHERE company_id = ? AND id = ?;
            ''',
            [
              amountMinor,
              now,
              companyId,
              purchaseInvoiceId,
            ],
          );
        }

        final paymentNumber = await _nextPurchaseDocNumberInTx(
          companyId: companyId,
          branchId: branchId,
          branchPrefix: branchPrefix,
          docTag: 'SPAY',
        );

        await _db.customStatement(
          '''
          INSERT INTO supplier_payments (
            id, company_id, branch_id, supplier_id, purchase_invoice_id,
            payment_number, amount_minor, currency_code, payment_method,
            reference_number, idempotency_key, recorded_by_user_id, notes, created_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            paymentId,
            companyId,
            branchId,
            supplierId,
            purchaseInvoiceId,
            paymentNumber,
            amountMinor,
            currencyCode,
            paymentMethod.code,
            referenceNumber,
            idempotencyKey.trim(),
            accessContext.actorUserId,
            notes,
            now,
          ],
        );

        await _db.customStatement(
          '''
          UPDATE suppliers
          SET total_paid_minor = total_paid_minor + ?,
              current_balance_minor = opening_balance_minor + total_invoiced_minor - total_returned_minor - (total_paid_minor + ?),
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            amountMinor,
            amountMinor,
            now,
            companyId,
            supplierId,
          ],
        );

        await _insertAuditLogInTx(
          companyId: companyId,
          actorUserId: accessContext.actorUserId,
          actionType: 'SUPPLIER_PAYMENT_RECORDED',
          entityTable: 'supplier_payments',
          entityId: paymentId,
          payload: {
            'paymentNumber': paymentNumber,
            'supplierId': supplierId,
            'purchaseInvoiceId': purchaseInvoiceId,
            'amountMinor': amountMinor,
            'paymentMethod': paymentMethod.code,
          },
          timestamp: now,
        );
      });

      final createdRows = await _db.customSelect(
        '''
        SELECT sp.*, s.name_ar AS supplier_name_ar
        FROM supplier_payments sp
        INNER JOIN suppliers s ON s.company_id = sp.company_id AND s.id = sp.supplier_id
        WHERE sp.company_id = ? AND sp.id = ?
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(paymentId),
        ],
      ).get();

      return Right(_mapSupplierPaymentRow(createdRows.first));
    } on _PurchaseTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_RECORD_SUPPLIER_PAYMENT',
          messageAr: 'تعذر تسجيل دفعة السداد للمورد.',
          messageEn: 'Failed to record supplier payment: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<PurchaseInvoiceEntity>>> getPurchaseInvoices({
    required AccessContext accessContext,
    required String companyId,
    PurchaseFilterQuery filter = const PurchaseFilterQuery(),
    int limit = 200,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final vars = <Variable<Object>>[Variable.withString(companyId)];
      final where = StringBuffer('WHERE pi.company_id = ?');

      if (filter.branchId != null && filter.branchId!.isNotEmpty) {
        where.write(' AND pi.branch_id = ?');
        vars.add(Variable.withString(filter.branchId!));
      }
      if (filter.supplierId != null && filter.supplierId!.isNotEmpty) {
        where.write(' AND pi.supplier_id = ?');
        vars.add(Variable.withString(filter.supplierId!));
      }
      if (filter.warehouseId != null && filter.warehouseId!.isNotEmpty) {
        where.write(' AND pi.warehouse_id = ?');
        vars.add(Variable.withString(filter.warehouseId!));
      }
      if (filter.status != null) {
        where.write(' AND pi.status = ?');
        vars.add(Variable.withString(filter.status!.code));
      }
      if (filter.invoiceType != null) {
        where.write(' AND pi.invoice_type = ?');
        vars.add(Variable.withString(filter.invoiceType!.code));
      }
      if (filter.searchQuery.trim().isNotEmpty) {
        final pattern = '%${filter.searchQuery.trim()}%';
        where.write(
          ' AND (pi.invoice_number LIKE ? OR pi.supplier_name_snapshot LIKE ? OR COALESCE(pi.supplier_reference_number, \'\') LIKE ?)',
        );
        vars.addAll([
          Variable.withString(pattern),
          Variable.withString(pattern),
          Variable.withString(pattern),
        ]);
      }

      vars.add(Variable.withInt(limit));

      final rows = await _db.customSelect(
        '''
        SELECT
          pi.*,
          b.name_ar AS branch_name_ar,
          w.name_ar AS warehouse_name_ar
        FROM purchase_invoices pi
        INNER JOIN branches b ON b.company_id = pi.company_id AND b.id = pi.branch_id
        INNER JOIN warehouses w ON w.company_id = pi.company_id AND w.id = pi.warehouse_id
        $where
        ORDER BY pi.created_at DESC, pi.rowid DESC
        LIMIT ?;
        ''',
        variables: vars,
      ).get();

      final list = <PurchaseInvoiceEntity>[];
      for (final r in rows) {
        final bId = r.read<String>('branch_id');
        if (!accessContext.canAccessBranch(bId)) continue;
        final invId = r.read<String>('id');
        final lines = await _loadPurchaseLines(companyId, invId);
        list.add(_mapPurchaseInvoiceRow(r, lines));
      }

      return Right(list);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_PURCHASE_INVOICES',
          messageAr: 'تعذر جلب سجل فواتير المشتريات.',
          messageEn: 'Failed to load purchase invoices: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, PurchaseInvoiceEntity>> getPurchaseInvoiceById({
    required AccessContext accessContext,
    required String companyId,
    required String invoiceId,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final rows = await _db.customSelect(
        '''
        SELECT
          pi.*,
          b.name_ar AS branch_name_ar,
          w.name_ar AS warehouse_name_ar
        FROM purchase_invoices pi
        INNER JOIN branches b ON b.company_id = pi.company_id AND b.id = pi.branch_id
        INNER JOIN warehouses w ON w.company_id = pi.company_id AND w.id = pi.warehouse_id
        WHERE pi.company_id = ? AND pi.id = ?
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(invoiceId),
        ],
      ).get();

      if (rows.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_PURCHASE_INVOICE_NOT_FOUND',
            messageAr: 'فاتورة المشتريات غير موجودة في هذه الشركة.',
            messageEn: 'Purchase invoice not found in this company.',
          ),
        );
      }

      final r = rows.first;
      if (!accessContext.canAccessBranch(r.read<String>('branch_id'))) {
        return const Left(TenantIsolationFailure());
      }

      final lines = await _loadPurchaseLines(companyId, invoiceId);
      return Right(_mapPurchaseInvoiceRow(r, lines));
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_PURCHASE_INVOICE_BY_ID',
          messageAr: 'تعذر جلب تفاصيل فاتورة المشتريات.',
          messageEn: 'Failed to load purchase invoice details: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<SupplierPaymentEntity>>> getSupplierPayments({
    required AccessContext accessContext,
    required String companyId,
    String? supplierId,
    int limit = 200,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final vars = <Variable<Object>>[Variable.withString(companyId)];
      final where = StringBuffer('WHERE sp.company_id = ?');
      if (supplierId != null && supplierId.isNotEmpty) {
        where.write(' AND sp.supplier_id = ?');
        vars.add(Variable.withString(supplierId));
      }
      vars.add(Variable.withInt(limit));

      final rows = await _db.customSelect(
        '''
        SELECT sp.*, s.name_ar AS supplier_name_ar
        FROM supplier_payments sp
        INNER JOIN suppliers s ON s.company_id = sp.company_id AND s.id = sp.supplier_id
        $where
        ORDER BY sp.created_at DESC, sp.rowid DESC
        LIMIT ?;
        ''',
        variables: vars,
      ).get();

      final list = <SupplierPaymentEntity>[];
      for (final r in rows) {
        if (!accessContext.canAccessBranch(r.read<String>('branch_id'))) {
          continue;
        }
        list.add(_mapSupplierPaymentRow(r));
      }
      return Right(list);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_SUPPLIER_PAYMENTS',
          messageAr: 'تعذر جلب سجل دفعات الموردين.',
          messageEn: 'Failed to load supplier payments: $e',
        ),
      );
    }
  }

  // ===========================================================================
  // INTERNAL TRANSACTIONAL HELPERS & MAPPERS
  // ===========================================================================

  Future<void> _executeReceiveStockAndSupplierUpdateInTx({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String supplierId,
    required String invoiceId,
    required String invoiceNumber,
    required String currencyCode,
    required int netTotalMinor,
    required int initialPaidMinor,
    required SupplierPaymentMethod paymentMethod,
    required List<_InsertedPurchaseLineMeta> lines,
    required int timestamp,
  }) async {
    for (final line in lines) {
      final moveRes = await _inventoryRepository.recordStockMovement(
        accessContext: accessContext,
        companyId: companyId,
        branchId: branchId,
        warehouseId: warehouseId,
        productId: line.productId,
        variantId: line.variantId,
        unitId: line.unitId,
        movementType: StockMovementType.purchaseReceipt,
        conversionFactorScaled: line.conversionFactorScaled,
        enteredQuantityScaled: line.quantityScaled,
        unitCostMinor: line.effectiveBaseUnitCostMinor,
        referenceType: 'PURCHASE_INVOICE',
        referenceId: invoiceId,
        idempotencyKey: 'pur_rx_${invoiceId}_${line.lineId}',
        reasonNote: 'استلام فاتورة مشتريات رقم $invoiceNumber',
      );

      if (moveRes.isLeft()) {
        throw _PurchaseTxException(moveRes.getLeft().toNullable()!);
      }

      // Update latest reference purchase cost on the variant while historical lines stay immutable
      if (line.effectiveBaseUnitCostMinor > 0) {
        await _db.customStatement(
          '''
          UPDATE product_variants
          SET purchase_price_minor = ?,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            line.effectiveBaseUnitCostMinor,
            timestamp,
            companyId,
            line.variantId,
          ],
        );
      }
    }

    // If an initial payment was made with the purchase invoice, record a supplier_payment row
    if (initialPaidMinor > 0) {
      final branchRow = await _db.customSelect(
        'SELECT invoice_prefix FROM branches WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(branchId),
        ],
      ).getSingle();
      final paymentNumber = await _nextPurchaseDocNumberInTx(
        companyId: companyId,
        branchId: branchId,
        branchPrefix: branchRow.read<String>('invoice_prefix'),
        docTag: 'SPAY',
      );

      await _db.customStatement(
        '''
        INSERT INTO supplier_payments (
          id, company_id, branch_id, supplier_id, purchase_invoice_id,
          payment_number, amount_minor, currency_code, payment_method,
          reference_number, idempotency_key, recorded_by_user_id, notes, created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        ''',
        [
          IdGenerator.newUuidV7(),
          companyId,
          branchId,
          supplierId,
          invoiceId,
          paymentNumber,
          initialPaidMinor,
          currencyCode,
          paymentMethod.code,
          invoiceNumber,
          'pur_init_pay_$invoiceId',
          accessContext.actorUserId,
          'دفعة مصاحبة لفاتورة المشتريات $invoiceNumber',
          timestamp,
        ],
      );
    }

    // Atomically update supplier financial totals & current_balance_minor
    await _db.customStatement(
      '''
      UPDATE suppliers
      SET total_invoiced_minor = total_invoiced_minor + ?,
          total_paid_minor = total_paid_minor + ?,
          current_balance_minor = opening_balance_minor + (total_invoiced_minor + ?) - total_returned_minor - (total_paid_minor + ?),
          updated_at = ?,
          sync_version = sync_version + 1
      WHERE company_id = ? AND id = ?;
      ''',
      [
        netTotalMinor,
        initialPaidMinor,
        netTotalMinor,
        initialPaidMinor,
        timestamp,
        companyId,
        supplierId,
      ],
    );
  }

  Future<String> _nextPurchaseDocNumberInTx({
    required String companyId,
    required String branchId,
    required String branchPrefix,
    required String docTag,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final docType = switch (docTag) {
      'PUR' => 'PURCHASE',
      'PRET' => 'PURCHASE_RETURN',
      'SPAY' => 'SUPPLIER_PAYMENT',
      _ => docTag,
    };

    if (docTag == 'PUR' || docTag == 'PRET') {
      // Purchase invoices and purchase returns share the device invoice
      // counter with sales: <prefix>-<sequence>, one series per device.
      return DeviceInvoiceNumberAllocator(_db).nextNumber(
        companyId: companyId,
        branchId: branchId,
        branchPrefix: branchPrefix,
        timestamp: now,
      );
    }

    await _db.customStatement(
      '''
      INSERT INTO branch_invoice_sequences (
        id, company_id, branch_id, doc_type, last_number, updated_at
      ) VALUES (?, ?, ?, ?, 1, ?)
      ON CONFLICT(company_id, branch_id, doc_type)
      DO UPDATE SET
        last_number = last_number + 1,
        updated_at = excluded.updated_at;
      ''',
      [
        IdGenerator.newUuidV7(),
        companyId,
        branchId,
        docType,
        now,
      ],
    );

    final seqRow = await _db.customSelect(
      '''
      SELECT last_number FROM branch_invoice_sequences
      WHERE company_id = ? AND branch_id = ? AND doc_type = ?
      LIMIT 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(branchId),
        Variable.withString(docType),
      ],
    ).getSingle();

    final nextSeq = seqRow.read<int>('last_number');
    final padded = nextSeq.toString().padLeft(6, '0');
    return '$branchPrefix-$docTag-$padded';
  }

  Future<List<PurchaseInvoiceLineEntity>> _loadPurchaseLines(
    String companyId,
    String invoiceId,
  ) async {
    final rows = await _db.customSelect(
      '''
      SELECT * FROM purchase_invoice_lines
      WHERE company_id = ? AND invoice_id = ?
      ORDER BY rowid ASC;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(invoiceId),
      ],
    ).get();

    return rows
        .map(
          (r) => PurchaseInvoiceLineEntity(
            id: r.read<String>('id'),
            companyId: r.read<String>('company_id'),
            invoiceId: r.read<String>('invoice_id'),
            originalLineId: r.readNullable<String>('original_line_id'),
            productId: r.read<String>('product_id'),
            variantId: r.read<String>('variant_id'),
            unitId: r.read<String>('unit_id'),
            productSkuSnapshot: r.read<String>('product_sku_snapshot'),
            productNameArSnapshot: r.read<String>('product_name_ar_snapshot'),
            variantNameArSnapshot: r.read<String>('variant_name_ar_snapshot'),
            unitNameArSnapshot: r.read<String>('unit_name_ar_snapshot'),
            conversionFactorScaled: r.read<int>('conversion_factor_scaled'),
            quantityScaled: r.read<int>('quantity_scaled'),
            baseQuantityScaled: r.read<int>('base_quantity_scaled'),
            returnedQuantityScaled: r.read<int>('returned_quantity_scaled'),
            unitCostMinor: r.read<int>('unit_cost_minor'),
            lineGrossMinor: r.read<int>('line_gross_minor'),
            lineDiscountMinor: r.read<int>('line_discount_minor'),
            allocatedInvoiceDiscountMinor:
                r.read<int>('allocated_invoice_discount_minor'),
            allocatedLandedCostMinor:
                r.read<int>('allocated_landed_cost_minor'),
            effectiveBaseUnitCostMinor:
                r.read<int>('effective_base_unit_cost_minor'),
            taxRateBpsSnapshot: r.read<int>('tax_rate_bps_snapshot'),
            isTaxInclusiveSnapshot:
                r.read<int>('is_tax_inclusive_snapshot') == 1,
            lineTaxMinor: r.read<int>('line_tax_minor'),
            lineNetMinor: r.read<int>('line_net_minor'),
          ),
        )
        .toList();
  }

  SupplierEntity _mapSupplierRow(
    QueryRow r, {
    List<String> assignedBranchIds = const [],
    int branchInvoicedMinor = 0,
    int branchPaidMinor = 0,
    int branchBalanceMinor = 0,
  }) {
    return SupplierEntity(
      id: r.read<String>('id'),
      companyId: r.read<String>('company_id'),
      code: r.read<String>('code'),
      nameAr: r.read<String>('name_ar'),
      nameEn: r.readNullable<String>('name_en'),
      phone: r.readNullable<String>('phone'),
      email: r.readNullable<String>('email'),
      taxNumber: r.readNullable<String>('tax_number'),
      address: r.readNullable<String>('address'),
      currencyCode: r.read<String>('currency_code'),
      openingBalanceMinor: r.read<int>('opening_balance_minor'),
      totalInvoicedMinor: r.read<int>('total_invoiced_minor'),
      totalReturnedMinor: r.read<int>('total_returned_minor'),
      totalPaidMinor: r.read<int>('total_paid_minor'),
      currentBalanceMinor: r.read<int>('current_balance_minor'),
      notes: r.readNullable<String>('notes'),
      isActive: r.read<int>('is_active') == 1,
      createdAt: r.read<int>('created_at'),
      assignedBranchIds: assignedBranchIds,
      branchInvoicedMinor: branchInvoicedMinor,
      branchPaidMinor: branchPaidMinor,
      branchBalanceMinor: branchBalanceMinor,
    );
  }

  Future<Map<String, List<String>>> _loadSupplierBranchAssignmentsMap(
    String companyId, {
    String? supplierId,
  }) async {
    final rows = await _db.customSelect(
      '''
      SELECT supplier_id, branch_id
      FROM branch_suppliers
      WHERE company_id = ? AND is_active = 1
      ${supplierId != null ? 'AND supplier_id = ?' : ''}
      ORDER BY created_at ASC;
      ''',
      variables: [
        Variable.withString(companyId),
        if (supplierId != null) Variable.withString(supplierId),
      ],
    ).get();

    final map = <String, List<String>>{};
    for (final r in rows) {
      final sId = r.read<String>('supplier_id');
      final bId = r.read<String>('branch_id');
      map.putIfAbsent(sId, () => <String>[]).add(bId);
    }
    return map;
  }

  Future<Map<String, _SupplierBranchStat>> _loadSupplierBranchBalances({
    required String companyId,
    required AccessContext accessContext,
    String? branchId,
    String? supplierId,
  }) async {
    final allowedBranchIds = branchId != null && branchId.isNotEmpty
        ? [branchId]
        : (accessContext.isOwner
            ? const <String>[]
            : accessContext.permittedBranchIds.toList());

    final invWhere = StringBuffer(
      "WHERE company_id = ? AND status IN ('RECEIVED', 'PARTIALLY_RETURNED', 'RETURNED')",
    );
    final invVars = <Variable<Object>>[Variable.withString(companyId)];
    if (supplierId != null) {
      invWhere.write(' AND supplier_id = ?');
      invVars.add(Variable.withString(supplierId));
    }
    if (allowedBranchIds.isNotEmpty) {
      final placeholders = List.filled(allowedBranchIds.length, '?').join(', ');
      invWhere.write(' AND branch_id IN ($placeholders)');
      invVars.addAll(allowedBranchIds.map(Variable.withString));
    }

    final invRows = await _db.customSelect(
      '''
      SELECT
        supplier_id,
        COALESCE(SUM(CASE WHEN invoice_type = 'PURCHASE' THEN net_total_minor ELSE 0 END), 0) AS invoiced_minor,
        COALESCE(SUM(CASE WHEN invoice_type = 'PURCHASE_RETURN' THEN net_total_minor ELSE 0 END), 0) AS returned_minor
      FROM purchase_invoices
      $invWhere
      GROUP BY supplier_id;
      ''',
      variables: invVars,
    ).get();

    final payWhere = StringBuffer('WHERE company_id = ?');
    final payVars = <Variable<Object>>[Variable.withString(companyId)];
    if (supplierId != null) {
      payWhere.write(' AND supplier_id = ?');
      payVars.add(Variable.withString(supplierId));
    }
    if (allowedBranchIds.isNotEmpty) {
      final placeholders = List.filled(allowedBranchIds.length, '?').join(', ');
      payWhere.write(' AND branch_id IN ($placeholders)');
      payVars.addAll(allowedBranchIds.map(Variable.withString));
    }

    final payRows = await _db.customSelect(
      '''
      SELECT supplier_id, COALESCE(SUM(amount_minor), 0) AS paid_minor
      FROM supplier_payments
      $payWhere
      GROUP BY supplier_id;
      ''',
      variables: payVars,
    ).get();

    final invoicedBySup = <String, int>{};
    final returnedBySup = <String, int>{};
    for (final r in invRows) {
      final sId = r.read<String>('supplier_id');
      invoicedBySup[sId] = r.read<int>('invoiced_minor');
      returnedBySup[sId] = r.read<int>('returned_minor');
    }
    final paidBySup = <String, int>{};
    for (final r in payRows) {
      paidBySup[r.read<String>('supplier_id')] = r.read<int>('paid_minor');
    }

    final allSupIds = <String>{
      ...invoicedBySup.keys,
      ...returnedBySup.keys,
      ...paidBySup.keys,
    };
    final stats = <String, _SupplierBranchStat>{};
    for (final sId in allSupIds) {
      final inv = invoicedBySup[sId] ?? 0;
      final ret = returnedBySup[sId] ?? 0;
      final paid = paidBySup[sId] ?? 0;
      stats[sId] = _SupplierBranchStat(
        invoicedMinor: inv,
        paidMinor: paid,
        balanceMinor: inv - ret - paid,
      );
    }
    return stats;
  }

  Future<List<String>> _resolveTargetBranchIdsInTx({
    required AccessContext accessContext,
    required String companyId,
    List<String>? requestedBranchIds,
  }) async {
    if (requestedBranchIds != null && requestedBranchIds.isNotEmpty) {
      final dedup = requestedBranchIds
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList();
      for (final bId in dedup) {
        if (!accessContext.canAccessBranch(bId)) {
          throw const _PurchaseTxException(BranchAccessDeniedFailure());
        }
        final bRow = await _db.customSelect(
          'SELECT id FROM branches WHERE company_id = ? AND id = ? AND deleted_at IS NULL LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(bId),
          ],
        ).get();
        if (bRow.isEmpty) {
          throw const _PurchaseTxException(
            ValidationFailure(
              code: 'ERR_INVALID_SUPPLIER_BRANCH',
              messageAr: 'أحد الفروع المحددة للمورد غير موجود في هذه الشركة.',
              messageEn: 'Selected supplier branch does not belong to this company.',
            ),
          );
        }
      }
      return dedup;
    }

    if (!accessContext.isOwner && accessContext.permittedBranchIds.isNotEmpty) {
      return accessContext.permittedBranchIds.toList();
    }

    final rows = await _db.customSelect(
      'SELECT id FROM branches WHERE company_id = ? AND deleted_at IS NULL;',
      variables: [Variable.withString(companyId)],
    ).get();
    return rows.map((r) => r.read<String>('id')).toList();
  }

  Future<void> _ensureSupplierAllowedOnBranchInTx({
    required String companyId,
    required String branchId,
    required String supplierId,
  }) async {
    final rows = await _db.customSelect(
      '''
      SELECT branch_id FROM branch_suppliers
      WHERE company_id = ? AND supplier_id = ? AND is_active = 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(supplierId),
      ],
    ).get();
    if (rows.isEmpty) {
      return;
    }
    final allowed = rows.any((r) => r.read<String>('branch_id') == branchId);
    if (!allowed) {
      throw const _PurchaseTxException(
        ValidationFailure(
          code: 'ERR_SUPPLIER_NOT_ASSIGNED_TO_BRANCH',
          messageAr:
              'المورد المحدد غير مرتبط بهذا الفرع ولا يمكن إجراء معاملات له هنا.',
          messageEn: 'Selected supplier is not assigned to this branch.',
        ),
      );
    }
  }

  PurchaseInvoiceEntity _mapPurchaseInvoiceRow(
    QueryRow r,
    List<PurchaseInvoiceLineEntity> lines,
  ) {
    return PurchaseInvoiceEntity(
      id: r.read<String>('id'),
      companyId: r.read<String>('company_id'),
      branchId: r.read<String>('branch_id'),
      branchNameAr: r.read<String>('branch_name_ar'),
      warehouseId: r.read<String>('warehouse_id'),
      warehouseNameAr: r.read<String>('warehouse_name_ar'),
      supplierId: r.read<String>('supplier_id'),
      supplierNameSnapshot: r.read<String>('supplier_name_snapshot'),
      invoiceNumber: r.read<String>('invoice_number'),
      supplierReferenceNumber:
          r.readNullable<String>('supplier_reference_number'),
      invoiceType:
          PurchaseInvoiceType.fromCode(r.read<String>('invoice_type')),
      status: PurchaseInvoiceStatus.fromCode(r.read<String>('status')),
      originalInvoiceId: r.readNullable<String>('original_invoice_id'),
      currencyCode: r.read<String>('currency_code'),
      subtotalMinor: r.read<int>('subtotal_minor'),
      lineDiscountsTotalMinor: r.read<int>('line_discounts_total_minor'),
      invoiceDiscountMinor: r.read<int>('invoice_discount_minor'),
      additionalCostsMinor: r.read<int>('additional_costs_minor'),
      taxTotalMinor: r.read<int>('tax_total_minor'),
      netTotalMinor: r.read<int>('net_total_minor'),
      paidAmountMinor: r.read<int>('paid_amount_minor'),
      idempotencyKey: r.read<String>('idempotency_key'),
      receiveIdempotencyKey: r.readNullable<String>('receive_idempotency_key'),
      createdByUserId: r.read<String>('created_by_user_id'),
      receivedByUserId: r.readNullable<String>('received_by_user_id'),
      notes: r.readNullable<String>('notes'),
      createdAt: r.read<int>('created_at'),
      receivedAt: r.readNullable<int>('received_at'),
      lines: lines,
    );
  }

  SupplierPaymentEntity _mapSupplierPaymentRow(QueryRow r) {
    return SupplierPaymentEntity(
      id: r.read<String>('id'),
      companyId: r.read<String>('company_id'),
      branchId: r.read<String>('branch_id'),
      supplierId: r.read<String>('supplier_id'),
      supplierNameAr: r.read<String>('supplier_name_ar'),
      purchaseInvoiceId: r.readNullable<String>('purchase_invoice_id'),
      paymentNumber: r.read<String>('payment_number'),
      amountMinor: r.read<int>('amount_minor'),
      currencyCode: r.read<String>('currency_code'),
      paymentMethod:
          SupplierPaymentMethod.fromCode(r.read<String>('payment_method')),
      referenceNumber: r.readNullable<String>('reference_number'),
      idempotencyKey: r.read<String>('idempotency_key'),
      recordedByUserId: r.read<String>('recorded_by_user_id'),
      notes: r.readNullable<String>('notes'),
      createdAt: r.read<int>('created_at'),
    );
  }

  Future<void> _insertAuditLogInTx({
    required String companyId,
    String? branchId,
    required String actorUserId,
    required String actionType,
    required String entityTable,
    required String entityId,
    required Map<String, Object?> payload,
    required int timestamp,
  }) async {
    await _db.customStatement(
      '''
      INSERT INTO audit_logs (
        id, company_id, branch_id, actor_user_id, action_key, entity_type, entity_id,
        details_json, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
      ''',
      [
        IdGenerator.newUuidV7(),
        companyId,
        branchId,
        actorUserId,
        actionType,
        entityTable,
        entityId,
        jsonEncode(payload),
        timestamp,
      ],
    );
  }
}

class _InsertedPurchaseLineMeta {
  final String lineId;
  final String productId;
  final String variantId;
  final String unitId;
  final int conversionFactorScaled;
  final int quantityScaled;
  final int effectiveBaseUnitCostMinor;

  const _InsertedPurchaseLineMeta({
    required this.lineId,
    required this.productId,
    required this.variantId,
    required this.unitId,
    required this.conversionFactorScaled,
    required this.quantityScaled,
    required this.effectiveBaseUnitCostMinor,
  });
}

class _SupplierBranchStat {
  final int invoicedMinor;
  final int paidMinor;
  final int balanceMinor;

  const _SupplierBranchStat({
    required this.invoicedMinor,
    required this.paidMinor,
    required this.balanceMinor,
  });
}
