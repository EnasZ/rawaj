import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fpdart/fpdart.dart';

import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/database/app_database.dart';
import 'package:rawaj/features/customers/domain/services/loyalty_calculator.dart';
import 'package:rawaj/features/employees/domain/services/commission_calculator.dart';
import 'package:rawaj/core/database/invoice_number_allocator.dart';
import 'package:rawaj/core/error/failures.dart';
import 'package:rawaj/core/security/permission_guard.dart';
import 'package:rawaj/core/utils/id_generator.dart';
import 'package:rawaj/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:rawaj/features/inventory/domain/entities/inventory_entities.dart';
import 'package:rawaj/features/inventory/domain/repositories/i_inventory_repository.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/pos_entities.dart';
import 'package:rawaj/features/restaurant_and_cafe/data/services/recipe_deduction_service.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/return_allocation.dart';
import 'package:rawaj/features/pos_and_sales/domain/repositories/i_pos_repository.dart';

class _PosTxException implements Exception {
  final Failure failure;
  const _PosTxException(this.failure);
}

class PosRepositoryImpl implements IPosRepository {
  final AppDatabase _db;
  final IInventoryRepository _inventoryRepository;

  const PosRepositoryImpl(this._db, this._inventoryRepository);

  Future<Either<Failure, SalesInvoiceEntity>> submitSaleCheckout({
    required AccessContext accessContext,
    required SubmitPosCheckoutInput input,
  }) {
    return createCashSale(
      accessContext: accessContext,
      companyId: input.companyId,
      branchId: input.branchId,
      warehouseId: input.warehouseId,
      cashierNameSnapshot: input.cashierNameSnapshot,
      currencyCode: input.currencyCode,
      cartItems: input.cartLines,
      invoiceDiscountMinor: input.invoiceDiscountMinor,
      paidCashMinor: input.paidCashMinor,
      idempotencyKey: input.idempotencyKey,
      customerId: input.customerId,
      paymentMode: input.paymentMode,
      dueDate: input.dueDate,
      notes: input.notes,
    );
  }

  Future<Either<Failure, SalesInvoiceEntity>> submitSalesReturn({
    required AccessContext accessContext,
    required SubmitSalesReturnInput input,
  }) {
    return createSalesReturn(
      accessContext: accessContext,
      companyId: input.companyId,
      originalInvoiceId: input.originalInvoiceId,
      cashierNameSnapshot: input.cashierNameSnapshot,
      returnLines: input.lines,
      idempotencyKey: input.idempotencyKey,
      notes: input.notes,
    );
  }

  @override
  Future<Either<Failure, SalesInvoiceEntity>> createCashSale({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String cashierNameSnapshot,
    required String currencyCode,
    required List<PosCartItem> cartItems,
    required int invoiceDiscountMinor,
    required int paidCashMinor,
    required String idempotencyKey,
    String? customerId,
    PosPaymentMode paymentMode = PosPaymentMode.cash,
    int? dueDate,
    String? notes,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.posOperate,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (paymentMode != PosPaymentMode.cash) {
      final creditPermCheck = AuthorizationGuard.checkBranchPermission(
        context: accessContext,
        targetCompanyId: companyId,
        targetBranchId: branchId,
        requiredPermission: PermissionKeys.posCreditSale,
      );
      if (creditPermCheck.isLeft()) {
        return creditPermCheck.fold(
          Left.new,
          (_) => throw StateError('Unreachable'),
        );
      }
    }

    try {
      // 1. Fast Idempotency Check: if sale with (companyId, idempotencyKey) already exists, return it!
      final existingRows = await _db.customSelect(
        'SELECT id FROM sales_invoices WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(idempotencyKey.trim()),
        ],
      ).get();

      if (existingRows.isNotEmpty) {
        return await getInvoiceById(
          accessContext: accessContext,
          companyId: companyId,
          invoiceId: existingRows.first.read<String>('id'),
        );
      }

      final invoiceId = IdGenerator.newUuidV7();
      final now = DateTime.now().millisecondsSinceEpoch;
      final totals = PosCartTotals.calculate(
        items: cartItems,
        invoiceDiscountMinor: invoiceDiscountMinor,
      );

      late final int effectivePaidCashMinor;
      late final int paidAmountMinor;
      late final int remainingAmountMinor;
      late final int changeDueMinor;
      late final String paymentStatus;

      if (paymentMode == PosPaymentMode.credit) {
        effectivePaidCashMinor = 0;
        paidAmountMinor = 0;
        remainingAmountMinor = totals.netTotalMinor;
        changeDueMinor = 0;
        paymentStatus = 'UNPAID';
      } else if (paymentMode == PosPaymentMode.partial) {
        effectivePaidCashMinor = paidCashMinor.clamp(0, totals.netTotalMinor);
        paidAmountMinor = effectivePaidCashMinor;
        remainingAmountMinor = totals.netTotalMinor - paidAmountMinor;
        changeDueMinor = 0;
        paymentStatus = remainingAmountMinor == 0 ? 'PAID' : 'PARTIALLY_PAID';
      } else {
        effectivePaidCashMinor = paidCashMinor;
        paidAmountMinor = totals.netTotalMinor;
        remainingAmountMinor = 0;
        changeDueMinor =
            (paidCashMinor - totals.netTotalMinor).clamp(0, 999999999);
        paymentStatus = 'PAID';
      }

      await _db.transaction(() async {
        // Re-check idempotency inside transaction
        final txExisting = await _db.customSelect(
          'SELECT id FROM sales_invoices WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(idempotencyKey.trim()),
          ],
        ).get();
        if (txExisting.isNotEmpty) {
          return;
        }

        // 2. Validate Branch & Warehouse relationship
        final branchWhRows = await _db.customSelect(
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

        if (branchWhRows.isEmpty ||
            branchWhRows.first.read<int>('b_active') != 1 ||
            branchWhRows.first.read<int>('w_active') != 1) {
          throw const _PosTxException(
            ValidationFailure(
              code: 'ERR_INVALID_POS_BRANCH_WAREHOUSE',
              messageAr: 'الفرع أو المستودع المحدد لنقطة البيع غير نشط أو غير متطابق.',
              messageEn: 'POS branch or warehouse is inactive or mismatched.',
            ),
          );
        }

        // 2a. Check per-branch credit settings
        final branchCreditRow = await _db.customSelect(
          '''
          SELECT credit_enabled, default_due_days, require_manager_approval_over_limit
          FROM branch_credit_settings
          WHERE company_id = ? AND branch_id = ?
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
          ],
        ).getSingleOrNull();

        final branchCreditEnabled = branchCreditRow == null
            ? true
            : branchCreditRow.read<int>('credit_enabled') == 1;
        final branchDefaultDueDays = branchCreditRow == null
            ? 30
            : branchCreditRow.read<int>('default_due_days');

        if (paymentMode != PosPaymentMode.cash && !branchCreditEnabled) {
          throw const _PosTxException(
            ValidationFailure(
              code: 'ERR_BRANCH_CREDIT_DISABLED',
              messageAr:
                  'البيع الآجل والدفع الجزئي معطل حالياً في إعدادات هذا الفرع.',
              messageEn:
                  'Credit and partial payment sales are disabled for this branch.',
            ),
          );
        }

        // 2b. Validate Customer & Credit Limit if customerId is provided or required
        String? resolvedCustomerId =
            (customerId != null && customerId.trim().isNotEmpty)
                ? customerId.trim()
                : null;
        String? customerNameSnapshot;
        int customerBalanceBeforeMinor = 0;
        int? resolvedDueDate = dueDate;

        if (paymentMode != PosPaymentMode.cash && resolvedCustomerId == null) {
          throw const _PosTxException(
            ValidationFailure(
              code: 'ERR_CUSTOMER_REQUIRED',
              messageAr: 'يجب اختيار عميل لإتمام عملية البيع الآجل أو الدفع الجزئي.',
              messageEn: 'Customer is required for credit or partial payment sale.',
            ),
          );
        }

        if (resolvedCustomerId != null) {
          final custRow = await _db.customSelect(
            '''
            SELECT id, name_ar, credit_limit_minor, current_balance_minor,
                   payment_terms_days, is_active
            FROM customers
            WHERE company_id = ? AND id = ? AND deleted_at IS NULL
            LIMIT 1;
            ''',
            variables: [
              Variable.withString(companyId),
              Variable.withString(resolvedCustomerId),
            ],
          ).getSingleOrNull();

          if (custRow == null || custRow.read<int>('is_active') != 1) {
            throw const _PosTxException(
              ValidationFailure(
                code: 'ERR_CUSTOMER_NOT_FOUND_OR_INACTIVE',
                messageAr: 'العميل المحدد غير موجود أو غير نشط.',
                messageEn: 'Selected customer does not exist or is inactive.',
              ),
            );
          }

          final branchCustLimitRow = await _db.customSelect(
            '''
            SELECT is_credit_allowed, credit_limit_minor, payment_terms_days
            FROM customer_branch_credit_limits
            WHERE company_id = ? AND branch_id = ? AND customer_id = ?
            LIMIT 1;
            ''',
            variables: [
              Variable.withString(companyId),
              Variable.withString(branchId),
              Variable.withString(resolvedCustomerId),
            ],
          ).getSingleOrNull();

          customerNameSnapshot = custRow.read<String>('name_ar');
          customerBalanceBeforeMinor = custRow.read<int>('current_balance_minor');
          final masterLimitMinor = custRow.read<int>('credit_limit_minor');
          final masterTermsDays = custRow.read<int>('payment_terms_days');

          final branchAllowsCustomerCredit = branchCustLimitRow == null
              ? true
              : branchCustLimitRow.read<int>('is_credit_allowed') == 1;
          final branchLimitOverride = branchCustLimitRow == null
              ? 0
              : branchCustLimitRow.read<int>('credit_limit_minor');
          final branchTermsOverride = branchCustLimitRow == null
              ? 0
              : branchCustLimitRow.read<int>('payment_terms_days');

          final effectiveCreditLimitMinor = branchLimitOverride > 0
              ? branchLimitOverride
              : masterLimitMinor;
          final effectiveTermsDays = branchTermsOverride > 0
              ? branchTermsOverride
              : (masterTermsDays > 0
                  ? masterTermsDays
                  : (branchDefaultDueDays > 0 ? branchDefaultDueDays : 30));

          if (remainingAmountMinor > 0) {
            if (!branchAllowsCustomerCredit) {
              throw _PosTxException(
                ValidationFailure(
                  code: 'ERR_CUSTOMER_BRANCH_CREDIT_BLOCKED',
                  messageAr:
                      'البيع الآجل موقوف للعميل ($customerNameSnapshot) في هذا الفرع.',
                  messageEn:
                      'Credit sales are disabled for $customerNameSnapshot in this branch.',
                ),
              );
            }
            if (effectiveCreditLimitMinor <= 0 ||
                (customerBalanceBeforeMinor + remainingAmountMinor) >
                    effectiveCreditLimitMinor) {
              throw _PosTxException(
                ValidationFailure(
                  code: 'ERR_CREDIT_LIMIT_EXCEEDED',
                  messageAr:
                      'تم تجاوز حد الائتمان المسموح للعميل ($customerNameSnapshot). الرصيد الحالي + المتبقي يتجاوز الحد (${(effectiveCreditLimitMinor / 100).toStringAsFixed(2)}).',
                  messageEn:
                      'Customer credit limit exceeded for $customerNameSnapshot.',
                ),
              );
            }
            resolvedDueDate ??=
                now + Duration(days: effectiveTermsDays).inMilliseconds;
          }
        }

        final invoicePrefix = branchWhRows.first.read<String>('invoice_prefix');
        final invoiceNumber = await _nextInvoiceNumberInTx(
          companyId: companyId,
          branchId: branchId,
          invoicePrefix: invoicePrefix,
          docType: 'SALE',
          timestamp: now,
        );

        // 3. Insert Sales Invoice Header
        await _db.customStatement(
          '''
          INSERT INTO sales_invoices (
            id, company_id, branch_id, warehouse_id, invoice_number,
            invoice_type, status, original_invoice_id,
            customer_id, customer_name_snapshot, payment_status,
            paid_amount_minor, remaining_amount_minor, due_date,
            cashier_user_id, cashier_name_snapshot, currency_code,
            subtotal_minor, line_discounts_total_minor, invoice_discount_minor,
            tax_total_minor, net_total_minor, paid_cash_minor, change_due_minor,
            idempotency_key, notes, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, 'SALE', 'COMPLETED', NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            invoiceId,
            companyId,
            branchId,
            warehouseId,
            invoiceNumber,
            resolvedCustomerId,
            customerNameSnapshot,
            paymentStatus,
            paidAmountMinor,
            remainingAmountMinor,
            resolvedDueDate,
            accessContext.actorUserId,
            cashierNameSnapshot,
            currencyCode,
            totals.subtotalMinor,
            totals.lineDiscountsTotalMinor,
            totals.invoiceDiscountMinor,
            totals.taxTotalMinor,
            totals.netTotalMinor,
            effectivePaidCashMinor,
            changeDueMinor,
            idempotencyKey.trim(),
            notes,
            now,
            now,
          ],
        );

        // 4. Insert Historical Invoice Lines & Deduct Inventory via IInventoryRepository
        for (final calcLine in totals.calculatedLines) {
          final item = calcLine.item;
          final lineId = IdGenerator.newUuidV7();
          final baseQtyScaled = item.baseQuantityScaled;

          await _db.customStatement(
            '''
            INSERT INTO sales_invoice_lines (
              id, company_id, invoice_id, original_line_id,
              product_id, variant_id, unit_id,
              barcode_snapshot, product_sku_snapshot, product_name_ar_snapshot,
              variant_name_ar_snapshot, unit_name_ar_snapshot,
              conversion_factor_scaled, quantity_scaled, base_quantity_scaled,
              returned_quantity_scaled, unit_price_minor, unit_cost_minor_snapshot,
              line_gross_minor, line_discount_minor, allocated_invoice_discount_minor,
              tax_rate_bps_snapshot, is_tax_inclusive_snapshot,
              line_tax_minor, line_net_minor, created_at
            ) VALUES (?, ?, ?, NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            ''',
            [
              lineId,
              companyId,
              invoiceId,
              item.product.id,
              item.variant.id,
              item.unit.id,
              item.barcode,
              item.product.sku,
              item.product.nameAr,
              item.variant.nameAr,
              item.unit.nameAr,
              item.conversionFactorScaled,
              item.quantityScaled,
              baseQtyScaled,
              item.unitPriceMinor,
              item.variant.purchasePriceMinor,
              calcLine.lineGrossMinor,
              calcLine.lineDiscountMinor,
              calcLine.allocatedInvoiceDiscountMinor,
              item.product.taxRateBps,
              item.product.isTaxInclusive ? 1 : 0,
              calcLine.lineTaxMinor,
              calcLine.lineNetMinor,
              now,
            ],
          );

          // A recipe (توليفة) for this variant replaces the item itself: what
          // leaves the branch warehouse is its ingredients, expanded by the
          // shared recipe service. Deterministic keys make a retried or
          // duplicated checkout idempotent. A variant with no recipe falls
          // through to the unchanged item-level deduction below.
          var deductedByRecipe = false;
          try {
            deductedByRecipe = await RecipeDeductionService.deductForSoldQuantity(
              db: _db,
              inventoryRepository: _inventoryRepository,
              accessContext: accessContext,
              companyId: companyId,
              branchId: branchId,
              warehouseId: warehouseId,
              variantId: item.variant.id,
              soldQuantityBaseScaled: baseQtyScaled,
              movementType: StockMovementType.posSale,
              referenceType: 'POS_SALE_INVOICE',
              referenceId: invoiceId,
              idempotencyKeyPrefix: '${idempotencyKey.trim()}_line_$lineId',
              reasonNote:
                  'فاتورة مبيعات رقم $invoiceNumber - مكونات توليفة (${item.product.nameAr})',
            );
          } on RecipeDeductionFailure catch (e) {
            throw _PosTxException(e.failure as Failure);
          }

          if (!deductedByRecipe && item.product.trackInventory) {
            final stockRes = await _inventoryRepository.recordStockMovement(
              accessContext: accessContext,
              companyId: companyId,
              branchId: branchId,
              warehouseId: warehouseId,
              productId: item.product.id,
              variantId: item.variant.id,
              unitId: item.unit.id,
              movementType: StockMovementType.posSale,
              conversionFactorScaled: item.conversionFactorScaled,
              enteredQuantityScaled: item.quantityScaled,
              unitCostMinor: item.variant.purchasePriceMinor,
              referenceType: 'POS_SALE_INVOICE',
              referenceId: invoiceId,
              idempotencyKey: '${idempotencyKey.trim()}_line_$lineId',
              reasonNote: 'فاتورة مبيعات رقم $invoiceNumber',
            );

            stockRes.fold(
              (failure) => throw _PosTxException(failure),
              (_) {},
            );
          }
        }

        // 4a. Loyalty points for the customer on this invoice. Never changes a
        // sale total; the points are a separate ledger and balance.
        if (resolvedCustomerId != null && resolvedCustomerId.trim().isNotEmpty) {
          await _accrueLoyaltyPointsInTx(
            companyId: companyId,
            branchId: branchId,
            customerId: resolvedCustomerId,
            invoiceId: invoiceId,
            invoiceNumber: invoiceNumber,
            netTotalMinor: totals.netTotalMinor,
            saleIdempotencyKey: idempotencyKey.trim(),
            now: now,
          );
        }

        // 4b. Staff sales commission ledger entry. Never changes a sale total.
        await _accrueStaffCommissionInTx(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          invoiceId: invoiceId,
          invoiceNumber: invoiceNumber,
          netTotalMinor: totals.netTotalMinor,
          itemCount: totals.calculatedLines.length,
          saleIdempotencyKey: idempotencyKey.trim(),
          now: now,
        );

        // 5. Record Cash Drawer Inflow (ONLY for the cash portion actually paid)
        if (paidAmountMinor > 0) {
          await _recordPosCashMovementInTx(
            companyId: companyId,
            branchId: branchId,
            invoiceId: invoiceId,
            movementType: 'CASH_SALE_IN',
            amountMinor: paidAmountMinor,
            currencyCode: currencyCode,
            cashierUserId: accessContext.actorUserId,
            idempotencyKey: '${idempotencyKey.trim()}_cash',
            notes: paymentMode == PosPaymentMode.partial
                ? 'دفعة نقدية جزئية على فاتورة رقم $invoiceNumber'
                : 'تحصيل نقدي فاتورة مبيعات رقم $invoiceNumber',
            timestamp: now,
          );
        }

        // 5b. Update Customer Receivable Balance & Customer Ledger Entry
        if (resolvedCustomerId != null) {
          final customerBalanceAfterMinor =
              customerBalanceBeforeMinor + remainingAmountMinor;
          await _db.customStatement(
            '''
            UPDATE customers
            SET total_invoiced_minor = total_invoiced_minor + ?,
                total_paid_minor = total_paid_minor + ?,
                current_balance_minor = ?,
                updated_at = ?,
                sync_version = sync_version + 1,
                sync_status = 'PENDING'
            WHERE company_id = ? AND id = ?;
            ''',
            [
              totals.netTotalMinor,
              paidAmountMinor,
              customerBalanceAfterMinor,
              now,
              companyId,
              resolvedCustomerId,
            ],
          );

          final ledgerEntryType = paymentMode == PosPaymentMode.credit
              ? 'CREDIT_SALE'
              : (paymentMode == PosPaymentMode.partial
                  ? 'PARTIAL_SALE'
                  : 'CASH_SALE');
          await _db.customStatement(
            '''
            INSERT INTO customer_ledger_entries (
              id, company_id, branch_id, customer_id, entry_type,
              reference_type, reference_id, reference_number,
              debit_minor, credit_minor, balance_before_minor, balance_after_minor,
              currency_code, actor_user_id, idempotency_key, notes,
              created_at, sync_version, sync_status
            ) VALUES (?, ?, ?, ?, ?, 'SALES_INVOICE', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 'PENDING');
            ''',
            [
              IdGenerator.newUuidV7(),
              companyId,
              branchId,
              resolvedCustomerId,
              ledgerEntryType,
              invoiceId,
              invoiceNumber,
              totals.netTotalMinor,
              paidAmountMinor,
              customerBalanceBeforeMinor,
              customerBalanceAfterMinor,
              currencyCode,
              accessContext.actorUserId,
              '${idempotencyKey.trim()}_cust_ledger',
              notes ?? 'فاتورة مبيعات رقم $invoiceNumber ($paymentStatus)',
              now,
            ],
          );
        }

        // 6. Audit Log
        await _insertAuditLog(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: paymentMode == PosPaymentMode.credit
              ? 'POS_CREDIT_SALE_COMPLETED'
              : (paymentMode == PosPaymentMode.partial
                  ? 'POS_PARTIAL_SALE_COMPLETED'
                  : 'POS_CASH_SALE_COMPLETED'),
          entityType: 'SALES_INVOICE',
          entityId: invoiceId,
          details: {
            'invoiceNumber': invoiceNumber,
            'paymentMode': paymentMode.code,
            'paymentStatus': paymentStatus,
            'customerId': resolvedCustomerId,
            'netTotalMinor': totals.netTotalMinor,
            'paidAmountMinor': paidAmountMinor,
            'remainingAmountMinor': remainingAmountMinor,
            'dueDate': resolvedDueDate,
            'paidCashMinor': effectivePaidCashMinor,
            'changeDueMinor': changeDueMinor,
            'lineCount': cartItems.length,
          },
          timestamp: now,
        );
      });

      final finalLookup = await _db.customSelect(
        'SELECT id FROM sales_invoices WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(idempotencyKey.trim()),
        ],
      ).get();

      return await getInvoiceById(
        accessContext: accessContext,
        companyId: companyId,
        invoiceId: finalLookup.first.read<String>('id'),
      );
    } on _PosTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      final firstLine = e.toString().split('\n').first.trim();
      return Left(
        DatabaseFailure(
          code: 'ERR_POS_SALE_TX',
          messageAr: 'تعذر حفظ فاتورة المبيعات في قاعدة البيانات ($firstLine).',
          messageEn: 'Failed to persist POS cash sale: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, SalesInvoiceEntity>> createSalesReturn({
    required AccessContext accessContext,
    required String companyId,
    required String originalInvoiceId,
    required String cashierNameSnapshot,
    required List<ReturnLineInput> returnLines,
    required String idempotencyKey,
    String? notes,
  }) async {
    try {
      // 1. Idempotency check
      final existingRows = await _db.customSelect(
        'SELECT id FROM sales_invoices WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(idempotencyKey.trim()),
        ],
      ).get();

      if (existingRows.isNotEmpty) {
        return await getInvoiceById(
          accessContext: accessContext,
          companyId: companyId,
          invoiceId: existingRows.first.read<String>('id'),
        );
      }

      // 2. Load Original Invoice
      final origRes = await getInvoiceById(
        accessContext: accessContext,
        companyId: companyId,
        invoiceId: originalInvoiceId,
      );
      if (origRes.isLeft()) return origRes;
      final origInvoice = origRes.getRight().toNullable()!;

      final permCheck = AuthorizationGuard.checkBranchPermission(
        context: accessContext,
        targetCompanyId: companyId,
        targetBranchId: origInvoice.branchId,
        requiredPermission: PermissionKeys.posOperate,
      );
      final permFailure = permCheck.getLeft().toNullable();
      if (permFailure != null) {
        return Left(permFailure);
      }

      if (origInvoice.invoiceType != SalesInvoiceType.sale) {
        return const Left(
          ValidationFailure(
            code: 'ERR_CANNOT_RETURN_NON_SALE',
            messageAr: 'لا يمكن عمل مرتجع إلا على فاتورة مبيعات أصلية.',
            messageEn: 'Returns can only reference an original SALE invoice.',
          ),
        );
      }

      if (origInvoice.status == SalesInvoiceStatus.voided) {
        return const Left(
          ValidationFailure(
            code: 'ERR_CANNOT_RETURN_VOIDED_INVOICE',
            messageAr: 'لا يمكن عمل مرتجع على فاتورة ملغاة.',
            messageEn: 'Cannot process a return on a voided invoice.',
          ),
        );
      }

      final returnInvoiceId = IdGenerator.newUuidV7();
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        // Re-read original lines inside transaction to prevent race conditions on remaining returnable quantity
        final freshLines = await _loadInvoiceLines(companyId, origInvoice.id);

        int returnSubtotalMinor = 0;
        int returnLineDiscMinor = 0;
        int returnAllocInvDiscMinor = 0;
        int returnTaxTotalMinor = 0;
        int returnNetTotalMinor = 0;

        final preparedReturnLines = <({
          SalesInvoiceLineEntity origLine,
          int returnQtyScaled,
          int returnBaseQtyScaled,
          int lineGross,
          int lineDisc,
          int allocInvDisc,
          int lineTax,
          int lineNet,
        })>[];

        // Quantities already returned earlier in this same request, per line.
        // Without this, two entries for the same line in one return would each
        // compute from the same starting point and refund the same money twice.
        final returnedInThisCall = <String, int>{};

        for (final input in returnLines) {
          if (input.returnQuantityScaled <= 0) continue;

          final origLine = freshLines
              .where((l) => l.id == input.originalLineId)
              .firstOrNull;
          if (origLine == null) {
            throw const _PosTxException(
              ValidationFailure(
                code: 'ERR_ORIGINAL_LINE_NOT_FOUND',
                messageAr: 'أحد الأصناف المرتجعة لا ينتمي إلى الفاتورة الأصلية.',
                messageEn: 'Returned line does not belong to the original sale invoice.',
              ),
            );
          }

          if (input.returnQuantityScaled >
              origLine.remainingReturnableQtyScaled) {
            throw _PosTxException(
              ValidationFailure(
                code: 'ERR_RETURN_EXCEEDS_REMAINING_QTY',
                messageAr:
                    'الكمية المرتجعة للصنف (${origLine.productNameArSnapshot}) تتجاوز الكمية المتبقية القابلة للإرجاع.',
                messageEn:
                    'Return quantity exceeds remaining returnable quantity for (${origLine.productSkuSnapshot}).',
              ),
            );
          }

          final origQty = origLine.quantityScaled;
          final retQty = input.returnQuantityScaled;

          // Proportional calculation preserving historical prices & discounts.
          // Cumulative rounding (see ReturnAllocation): returning the line one
          // unit at a time must refund exactly the amount charged, which plain
          // integer truncation does not do.
          final alreadyReturned =
              origQty - origLine.remainingReturnableQtyScaled;
          final baseReturned = alreadyReturned + (returnedInThisCall[origLine.id] ?? 0);
          returnedInThisCall[origLine.id] =
              (returnedInThisCall[origLine.id] ?? 0) + retQty;

          int allocate(int totalMinor) => ReturnAllocation.amountForStep(
                totalMinor: totalMinor,
                originalQtyScaled: origQty,
                alreadyReturnedScaled: baseReturned,
                newlyReturnedScaled: retQty,
              );

          final lineGross = allocate(origLine.lineGrossMinor);
          final lineDisc = allocate(origLine.lineDiscountMinor);
          final allocInvDisc = allocate(origLine.allocatedInvoiceDiscountMinor);
          final lineTax = allocate(origLine.lineTaxMinor);
          final lineNet = allocate(origLine.lineNetMinor);
          final retBaseQty = UnitConversionCalculator.toBaseQuantityScaled(
            unitQuantityScaled: retQty,
            conversionFactorScaled: origLine.conversionFactorScaled,
          );

          returnSubtotalMinor += lineGross;
          returnLineDiscMinor += lineDisc;
          returnAllocInvDiscMinor += allocInvDisc;
          returnTaxTotalMinor += lineTax;
          returnNetTotalMinor += lineNet;

          preparedReturnLines.add((
            origLine: origLine,
            returnQtyScaled: retQty,
            returnBaseQtyScaled: retBaseQty,
            lineGross: lineGross,
            lineDisc: lineDisc,
            allocInvDisc: allocInvDisc,
            lineTax: lineTax,
            lineNet: lineNet,
          ));
        }

        if (preparedReturnLines.isEmpty) {
          throw const _PosTxException(
            ValidationFailure(
              code: 'ERR_EMPTY_RETURN_LINES',
              messageAr: 'لم يتم تحديد أي كميات صالحة للإرجاع.',
              messageEn: 'No valid return quantities specified.',
            ),
          );
        }

        // Fetch branch invoice prefix
        final branchRow = await _db.customSelect(
          'SELECT invoice_prefix FROM branches WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(origInvoice.branchId),
          ],
        ).get();
        final prefix = branchRow.first.read<String>('invoice_prefix');
        final returnNumber = await _nextInvoiceNumberInTx(
          companyId: companyId,
          branchId: origInvoice.branchId,
          invoicePrefix: prefix,
          docType: 'RETURN',
          timestamp: now,
        );

        // Insert RETURN Invoice Header
        await _db.customStatement(
          '''
          INSERT INTO sales_invoices (
            id, company_id, branch_id, warehouse_id, invoice_number,
            invoice_type, status, original_invoice_id,
            cashier_user_id, cashier_name_snapshot, currency_code,
            subtotal_minor, line_discounts_total_minor, invoice_discount_minor,
            tax_total_minor, net_total_minor, paid_cash_minor, change_due_minor,
            idempotency_key, notes, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, 'RETURN', 'COMPLETED', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?);
          ''',
          [
            returnInvoiceId,
            companyId,
            origInvoice.branchId,
            origInvoice.warehouseId,
            returnNumber,
            origInvoice.id,
            accessContext.actorUserId,
            cashierNameSnapshot,
            origInvoice.currencyCode,
            returnSubtotalMinor,
            returnLineDiscMinor,
            returnAllocInvDiscMinor,
            returnTaxTotalMinor,
            returnNetTotalMinor,
            returnNetTotalMinor,
            idempotencyKey.trim(),
            notes ?? 'مرتجع على فاتورة رقم ${origInvoice.invoiceNumber}',
            now,
            now,
          ],
        );

        // Insert RETURN Lines, Update Original Line returned_quantity_scaled, and Restore Inventory
        for (final prep in preparedReturnLines) {
          final retLineId = IdGenerator.newUuidV7();
          final orig = prep.origLine;

          await _db.customStatement(
            '''
            INSERT INTO sales_invoice_lines (
              id, company_id, invoice_id, original_line_id,
              product_id, variant_id, unit_id,
              barcode_snapshot, product_sku_snapshot, product_name_ar_snapshot,
              variant_name_ar_snapshot, unit_name_ar_snapshot,
              conversion_factor_scaled, quantity_scaled, base_quantity_scaled,
              returned_quantity_scaled, unit_price_minor, unit_cost_minor_snapshot,
              line_gross_minor, line_discount_minor, allocated_invoice_discount_minor,
              tax_rate_bps_snapshot, is_tax_inclusive_snapshot,
              line_tax_minor, line_net_minor, created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            ''',
            [
              retLineId,
              companyId,
              returnInvoiceId,
              orig.id,
              orig.productId,
              orig.variantId,
              orig.unitId,
              orig.barcodeSnapshot,
              orig.productSkuSnapshot,
              orig.productNameArSnapshot,
              orig.variantNameArSnapshot,
              orig.unitNameArSnapshot,
              orig.conversionFactorScaled,
              prep.returnQtyScaled,
              prep.returnBaseQtyScaled,
              orig.unitPriceMinor,
              orig.unitCostMinorSnapshot,
              prep.lineGross,
              prep.lineDisc,
              prep.allocInvDisc,
              orig.taxRateBpsSnapshot,
              orig.isTaxInclusiveSnapshot ? 1 : 0,
              prep.lineTax,
              prep.lineNet,
              now,
            ],
          );

          // Update returned_quantity_scaled on the original sale line
          await _db.customStatement(
            '''
            UPDATE sales_invoice_lines
            SET returned_quantity_scaled = returned_quantity_scaled + ?
            WHERE company_id = ? AND id = ?;
            ''',
            [prep.returnQtyScaled, companyId, orig.id],
          );

          // Check if product tracks inventory
          final prodRow = await _db.customSelect(
            'SELECT track_inventory FROM products WHERE company_id = ? AND id = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(orig.productId),
            ],
          ).get();
          final tracksInventory = prodRow.isNotEmpty &&
              prodRow.first.read<int>('track_inventory') == 1;

          // If the sale deducted recipe ingredients, the return puts those
          // exact ingredients back (pro rata for a partial return) instead of
          // adding the finished item to stock, which was never taken from it.
          var restoredByRecipe = false;
          try {
            restoredByRecipe =
                await RecipeDeductionService.restoreForReturnedQuantity(
              db: _db,
              inventoryRepository: _inventoryRepository,
              accessContext: accessContext,
              companyId: companyId,
              branchId: origInvoice.branchId,
              warehouseId: origInvoice.warehouseId,
              invoiceId: origInvoice.id,
              saleLineId: orig.id,
              ratioNumerator: prep.returnBaseQtyScaled,
              ratioDenominator: orig.baseQuantityScaled,
              movementType: StockMovementType.posReturn,
              referenceType: 'POS_RETURN_INVOICE',
              referenceId: returnInvoiceId,
              idempotencyKeyPrefix: '${idempotencyKey.trim()}_retline_$retLineId',
              reasonNote:
                  'مرتجع مبيعات رقم $returnNumber (فاتورة أصلية ${origInvoice.invoiceNumber}) - إرجاع مكونات توليفة',
            );
          } on RecipeDeductionFailure catch (e) {
            throw _PosTxException(e.failure as Failure);
          }

          if (!restoredByRecipe && tracksInventory) {
            final stockRes = await _inventoryRepository.recordStockMovement(
              accessContext: accessContext,
              companyId: companyId,
              branchId: origInvoice.branchId,
              warehouseId: origInvoice.warehouseId,
              productId: orig.productId,
              variantId: orig.variantId,
              unitId: orig.unitId,
              movementType: StockMovementType.posReturn,
              conversionFactorScaled: orig.conversionFactorScaled,
              enteredQuantityScaled: prep.returnQtyScaled,
              unitCostMinor: orig.unitCostMinorSnapshot,
              referenceType: 'POS_RETURN_INVOICE',
              referenceId: returnInvoiceId,
              idempotencyKey: '${idempotencyKey.trim()}_retline_$retLineId',
              reasonNote:
                  'مرتجع مبيعات رقم $returnNumber (فاتورة أصلية ${origInvoice.invoiceNumber})',
            );

            stockRes.fold(
              (failure) => throw _PosTxException(failure),
              (_) {},
            );
          }
        }

        // Check whether the original invoice is now fully or partially returned
        final updatedOrigLines =
            await _loadInvoiceLines(companyId, origInvoice.id);
        final allReturned = updatedOrigLines
            .every((l) => l.remainingReturnableQtyScaled == 0);
        final newOrigStatus = allReturned
            ? SalesInvoiceStatus.returned.code
            : SalesInvoiceStatus.partiallyReturned.code;

        // Determine how much of the return reduces unpaid customer receivable vs cash refund
        final origHeaderRow = await _db.customSelect(
          '''
          SELECT customer_id, customer_name_snapshot, paid_amount_minor, remaining_amount_minor
          FROM sales_invoices
          WHERE company_id = ? AND id = ?
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(origInvoice.id),
          ],
        ).getSingle();
        final origCustomerId = origHeaderRow.readNullable<String>('customer_id');
        final origPaidMinor = origHeaderRow.read<int>('paid_amount_minor');
        final origRemMinor = origHeaderRow.read<int>('remaining_amount_minor');

        final receivableReductionMinor =
            returnNetTotalMinor.clamp(0, origRemMinor);
        final cashRefundMinor = returnNetTotalMinor - receivableReductionMinor;
        final nextOrigRemMinor = origRemMinor - receivableReductionMinor;
        final nextOrigPaidMinor =
            (origPaidMinor - cashRefundMinor).clamp(0, origInvoice.netTotalMinor);
        final nextOrigPaymentStatus =
            nextOrigRemMinor == 0 ? 'PAID' : (nextOrigPaidMinor > 0 ? 'PARTIALLY_PAID' : 'UNPAID');

        await _db.customStatement(
          '''
          UPDATE sales_invoices
          SET status = ?,
              paid_amount_minor = ?,
              remaining_amount_minor = ?,
              payment_status = ?,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            newOrigStatus,
            nextOrigPaidMinor,
            nextOrigRemMinor,
            nextOrigPaymentStatus,
            now,
            companyId,
            origInvoice.id,
          ],
        );

        // Update RETURN invoice header with customer linkage and actual cash refunded
        await _db.customStatement(
          '''
          UPDATE sales_invoices
          SET customer_id = ?,
              customer_name_snapshot = ?,
              paid_cash_minor = ?,
              paid_amount_minor = ?,
              remaining_amount_minor = 0,
              payment_status = 'PAID'
          WHERE company_id = ? AND id = ?;
          ''',
          [
            origCustomerId,
            origHeaderRow.readNullable<String>('customer_name_snapshot'),
            cashRefundMinor,
            cashRefundMinor,
            companyId,
            returnInvoiceId,
          ],
        );

        // Update Customer Receivable & Ledger if invoice belonged to a customer
        if (origCustomerId != null) {
          final custRow = await _db.customSelect(
            'SELECT current_balance_minor FROM customers WHERE company_id = ? AND id = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(origCustomerId),
            ],
          ).getSingleOrNull();

          if (custRow != null) {
            final balBefore = custRow.read<int>('current_balance_minor');
            final balAfter = balBefore - receivableReductionMinor;

            await _db.customStatement(
              '''
              UPDATE customers
              SET total_returned_minor = total_returned_minor + ?,
                  current_balance_minor = ?,
                  updated_at = ?,
                  sync_version = sync_version + 1,
                  sync_status = 'PENDING'
              WHERE company_id = ? AND id = ?;
              ''',
              [
                returnNetTotalMinor,
                balAfter,
                now,
                companyId,
                origCustomerId,
              ],
            );

            await _db.customStatement(
              '''
              INSERT INTO customer_ledger_entries (
                id, company_id, branch_id, customer_id, entry_type,
                reference_type, reference_id, reference_number,
                debit_minor, credit_minor, balance_before_minor, balance_after_minor,
                currency_code, actor_user_id, idempotency_key, notes,
                created_at, sync_version, sync_status
              ) VALUES (?, ?, ?, ?, 'SALES_RETURN', 'SALES_RETURN', ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, 1, 'PENDING');
              ''',
              [
                IdGenerator.newUuidV7(),
                companyId,
                origInvoice.branchId,
                origCustomerId,
                returnInvoiceId,
                returnNumber,
                receivableReductionMinor,
                balBefore,
                balAfter,
                origInvoice.currencyCode,
                accessContext.actorUserId,
                '${idempotencyKey.trim()}_ret_ledger',
                'مرتجع مبيعات رقم $returnNumber (تخفيض ذمة: ${(receivableReductionMinor / 100).toStringAsFixed(2)}، رد نقدي: ${(cashRefundMinor / 100).toStringAsFixed(2)})',
                now,
              ],
            );
          }
        }

        // Record Cash Outflow (`CASH_RETURN_OUT` as negative amount_minor) ONLY for cashRefundMinor > 0
        if (cashRefundMinor > 0) {
          await _recordPosCashMovementInTx(
            companyId: companyId,
            branchId: origInvoice.branchId,
            invoiceId: returnInvoiceId,
            movementType: 'CASH_RETURN_OUT',
            amountMinor: -cashRefundMinor,
            currencyCode: origInvoice.currencyCode,
            cashierUserId: accessContext.actorUserId,
            idempotencyKey: '${idempotencyKey.trim()}_ret_cash',
            notes: 'رد نقدي لمرتجع مبيعات رقم $returnNumber',
            timestamp: now,
          );
        }

        // Audit Log
        await _insertAuditLog(
          companyId: companyId,
          branchId: origInvoice.branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'POS_SALES_RETURN_COMPLETED',
          entityType: 'SALES_INVOICE',
          entityId: returnInvoiceId,
          details: {
            'returnNumber': returnNumber,
            'originalInvoiceId': origInvoice.id,
            'originalInvoiceNumber': origInvoice.invoiceNumber,
            'refundNetTotalMinor': returnNetTotalMinor,
            'receivableReductionMinor': receivableReductionMinor,
            'cashRefundMinor': cashRefundMinor,
          },
          timestamp: now,
        );
      });

      return await getInvoiceById(
        accessContext: accessContext,
        companyId: companyId,
        invoiceId: returnInvoiceId,
      );
    } on _PosTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_POS_RETURN_TX',
          messageAr: 'تعذر حفظ مرتجع المبيعات في قاعدة البيانات.',
          messageEn: 'Failed to process POS sales return: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, SalesInvoiceEntity>> voidSalesInvoice({
    required AccessContext accessContext,
    required String companyId,
    required String invoiceId,
    required String voidReason,
    required String idempotencyKey,
  }) async {
    try {
      final invRes = await getInvoiceById(
        accessContext: accessContext,
        companyId: companyId,
        invoiceId: invoiceId,
      );
      if (invRes.isLeft()) return invRes;
      final invoice = invRes.getRight().toNullable()!;

      final permCheck = AuthorizationGuard.checkBranchPermission(
        context: accessContext,
        targetCompanyId: companyId,
        targetBranchId: invoice.branchId,
        requiredPermission: PermissionKeys.posCancelOrReturn,
      );
      final permFailure = permCheck.getLeft().toNullable();
      if (permFailure != null) {
        return Left(permFailure);
      }

      if (invoice.status == SalesInvoiceStatus.voided) {
        return Right(invoice);
      }

      if (!invoice.canVoid) {
        return const Left(
          ValidationFailure(
            code: 'ERR_INVOICE_CANNOT_BE_VOIDED',
            messageAr:
                'لا يمكن إلغاء فاتورة تم إجراء مرتجعات عليها؛ استخدم شاشة المرتجعات لإرجاع الكميات المتبقية.',
            messageEn:
                'Cannot void an invoice that already has partial or full returns.',
          ),
        );
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          UPDATE sales_invoices
          SET status = 'VOIDED',
              payment_status = 'VOIDED',
              remaining_amount_minor = 0,
              voided_by_user_id = ?,
              void_reason = ?,
              voided_at = ?,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            accessContext.actorUserId,
            voidReason.trim(),
            now,
            now,
            companyId,
            invoice.id,
          ],
        );

        for (final line in invoice.lines) {
          final prodRow = await _db.customSelect(
            'SELECT track_inventory FROM products WHERE company_id = ? AND id = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(line.productId),
            ],
          ).get();
          final tracksInventory = prodRow.isNotEmpty &&
              prodRow.first.read<int>('track_inventory') == 1;

          var restoredByRecipe = false;
          try {
            restoredByRecipe =
                await RecipeDeductionService.restoreForReturnedQuantity(
              db: _db,
              inventoryRepository: _inventoryRepository,
              accessContext: accessContext,
              companyId: companyId,
              branchId: invoice.branchId,
              warehouseId: invoice.warehouseId,
              invoiceId: invoice.id,
              saleLineId: line.id,
              ratioNumerator: 1,
              ratioDenominator: 1,
              movementType: StockMovementType.posVoidReversal,
              referenceType: 'POS_VOID_INVOICE',
              referenceId: invoice.id,
              idempotencyKeyPrefix: '${idempotencyKey.trim()}_voidline_${line.id}',
              reasonNote:
                  'عكس مخزني لإلغاء الفاتورة رقم ${invoice.invoiceNumber}: $voidReason - إرجاع مكونات توليفة',
            );
          } on RecipeDeductionFailure catch (e) {
            throw _PosTxException(e.failure as Failure);
          }

          if (!restoredByRecipe && tracksInventory) {
            final stockRes = await _inventoryRepository.recordStockMovement(
              accessContext: accessContext,
              companyId: companyId,
              branchId: invoice.branchId,
              warehouseId: invoice.warehouseId,
              productId: line.productId,
              variantId: line.variantId,
              unitId: line.unitId,
              movementType: StockMovementType.posVoidReversal,
              conversionFactorScaled: line.conversionFactorScaled,
              enteredQuantityScaled: line.quantityScaled,
              unitCostMinor: line.unitCostMinorSnapshot,
              referenceType: 'POS_VOID_INVOICE',
              referenceId: invoice.id,
              idempotencyKey:
                  '${idempotencyKey.trim()}_voidline_${line.id}',
              reasonNote:
                  'عكس مخزني لإلغاء الفاتورة رقم ${invoice.invoiceNumber}: $voidReason',
            );

            stockRes.fold(
              (failure) => throw _PosTxException(failure),
              (_) {},
            );
          }
        }

        // Reverse Customer Receivable Balance if invoice had remaining credit balance
        if (invoice.customerId != null && invoice.remainingAmountMinor > 0) {
          final custRow = await _db.customSelect(
            'SELECT current_balance_minor FROM customers WHERE company_id = ? AND id = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(invoice.customerId!),
            ],
          ).getSingleOrNull();
          if (custRow != null) {
            final balBefore = custRow.read<int>('current_balance_minor');
            final balAfter = balBefore - invoice.remainingAmountMinor;
            await _db.customStatement(
              '''
              UPDATE customers
              SET current_balance_minor = ?,
                  updated_at = ?,
                  sync_version = sync_version + 1,
                  sync_status = 'PENDING'
              WHERE company_id = ? AND id = ?;
              ''',
              [
                balAfter,
                now,
                companyId,
                invoice.customerId!,
              ],
            );
            await _db.customStatement(
              '''
              INSERT INTO customer_ledger_entries (
                id, company_id, branch_id, customer_id, entry_type,
                reference_type, reference_id, reference_number,
                debit_minor, credit_minor, balance_before_minor, balance_after_minor,
                currency_code, actor_user_id, idempotency_key, notes,
                created_at, sync_version, sync_status
              ) VALUES (?, ?, ?, ?, 'INVOICE_VOID', 'SALES_INVOICE', ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, 1, 'PENDING');
              ''',
              [
                IdGenerator.newUuidV7(),
                companyId,
                invoice.branchId,
                invoice.customerId!,
                invoice.id,
                invoice.invoiceNumber,
                invoice.remainingAmountMinor,
                balBefore,
                balAfter,
                invoice.currencyCode,
                accessContext.actorUserId,
                '${idempotencyKey.trim()}_void_ledger',
                'إلغاء فاتورة رقم ${invoice.invoiceNumber}: $voidReason',
                now,
              ],
            );
          }
        }

        // Reverse Cash Drawer Movement (`CASH_VOID_OUT`) ONLY for the cash paid portion
        if (invoice.paidAmountMinor > 0) {
          await _recordPosCashMovementInTx(
            companyId: companyId,
            branchId: invoice.branchId,
            invoiceId: invoice.id,
            movementType: 'CASH_VOID_OUT',
            amountMinor: -invoice.paidAmountMinor,
            currencyCode: invoice.currencyCode,
            cashierUserId: accessContext.actorUserId,
            idempotencyKey: '${idempotencyKey.trim()}_void_cash',
            notes: 'عكس نقدي لإلغاء فاتورة رقم ${invoice.invoiceNumber}: $voidReason',
            timestamp: now,
          );
        }

        await _insertAuditLog(
          companyId: companyId,
          branchId: invoice.branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'POS_INVOICE_VOIDED',
          entityType: 'SALES_INVOICE',
          entityId: invoice.id,
          details: {
            'invoiceNumber': invoice.invoiceNumber,
            'reversedNetTotalMinor': invoice.netTotalMinor,
            'reversedCashPaidMinor': invoice.paidAmountMinor,
            'reversedReceivableMinor': invoice.remainingAmountMinor,
            'voidReason': voidReason,
          },
          timestamp: now,
        );
      });

      return await getInvoiceById(
        accessContext: accessContext,
        companyId: companyId,
        invoiceId: invoice.id,
      );
    } on _PosTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_POS_VOID_TX',
          messageAr: 'تعذر إلغاء الفاتورة وعكس أثرها المالي والمخزني.',
          messageEn: 'Failed to void sales invoice: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<SalesInvoiceEntity>>> getSalesHistory({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? warehouseId,
    int limit = 200,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final variables = <Variable<Object>>[Variable.withString(companyId)];
      final filter = StringBuffer('WHERE i.company_id = ?');
      if (branchId != null && branchId.isNotEmpty) {
        filter.write(' AND i.branch_id = ?');
        variables.add(Variable.withString(branchId));
      }
      if (warehouseId != null && warehouseId.isNotEmpty) {
        filter.write(' AND i.warehouse_id = ?');
        variables.add(Variable.withString(warehouseId));
      }
      variables.add(Variable.withInt(limit));

      final rows = await _db.customSelect(
        '''
        SELECT
          i.id, i.company_id, i.branch_id, b.name_ar AS branch_name_ar,
          i.warehouse_id, w.name_ar AS warehouse_name_ar,
          i.invoice_number, i.invoice_type, i.status, i.original_invoice_id,
          i.customer_id, i.customer_name_snapshot, i.payment_status,
          i.paid_amount_minor, i.remaining_amount_minor, i.due_date,
          i.cashier_user_id, i.cashier_name_snapshot,
          i.voided_by_user_id, i.void_reason, i.currency_code,
          i.subtotal_minor, i.line_discounts_total_minor, i.invoice_discount_minor,
          i.tax_total_minor, i.net_total_minor, i.paid_cash_minor, i.change_due_minor,
          i.idempotency_key, i.notes, i.created_at, i.voided_at
        FROM sales_invoices i
        INNER JOIN branches b ON b.company_id = i.company_id AND b.id = i.branch_id
        INNER JOIN warehouses w ON w.company_id = i.company_id AND w.id = i.warehouse_id
        $filter
        ORDER BY i.created_at DESC, i.rowid DESC
        LIMIT ?;
        ''',
        variables: variables,
      ).get();

      final list = <SalesInvoiceEntity>[];
      for (final r in rows) {
        final bId = r.read<String>('branch_id');
        if (!accessContext.canAccessBranch(bId)) continue;
        final invId = r.read<String>('id');
        final lines = await _loadInvoiceLines(companyId, invId);
        list.add(_mapInvoiceHeader(r, lines));
      }

      return Right(list);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_SALES_HISTORY_QUERY',
          messageAr: 'تعذر جلب سجل المبيعات والفواتير.',
          messageEn: 'Failed to load sales history: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, SalesInvoiceEntity>> getInvoiceById({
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
          i.id, i.company_id, i.branch_id, b.name_ar AS branch_name_ar,
          i.warehouse_id, w.name_ar AS warehouse_name_ar,
          i.invoice_number, i.invoice_type, i.status, i.original_invoice_id,
          i.customer_id, i.customer_name_snapshot, i.payment_status,
          i.paid_amount_minor, i.remaining_amount_minor, i.due_date,
          i.cashier_user_id, i.cashier_name_snapshot,
          i.voided_by_user_id, i.void_reason, i.currency_code,
          i.subtotal_minor, i.line_discounts_total_minor, i.invoice_discount_minor,
          i.tax_total_minor, i.net_total_minor, i.paid_cash_minor, i.change_due_minor,
          i.idempotency_key, i.notes, i.created_at, i.voided_at
        FROM sales_invoices i
        INNER JOIN branches b ON b.company_id = i.company_id AND b.id = i.branch_id
        INNER JOIN warehouses w ON w.company_id = i.company_id AND w.id = i.warehouse_id
        WHERE i.company_id = ? AND i.id = ?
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
            code: 'ERR_INVOICE_NOT_FOUND',
            messageAr: 'الفاتورة المطلوبة غير موجودة.',
            messageEn: 'Sales invoice not found.',
          ),
        );
      }

      final r = rows.first;
      final bId = r.read<String>('branch_id');
      if (!accessContext.canAccessBranch(bId)) {
        return const Left(TenantIsolationFailure());
      }

      final lines = await _loadInvoiceLines(companyId, invoiceId);
      return Right(_mapInvoiceHeader(r, lines));
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_INVOICE_BY_ID',
          messageAr: 'تعذر جلب تفاصيل الفاتورة.',
          messageEn: 'Failed to load invoice details: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<CashMovementEntity>>> getCashMovements({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    int limit = 200,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final variables = <Variable<Object>>[Variable.withString(companyId)];
      final filter = StringBuffer('WHERE company_id = ?');
      if (branchId != null && branchId.isNotEmpty) {
        filter.write(' AND branch_id = ?');
        variables.add(Variable.withString(branchId));
      }
      variables.add(Variable.withInt(limit));

      final rows = await _db.customSelect(
        '''
        SELECT id, company_id, branch_id, shift_id, invoice_id,
               source_type, source_id, movement_type,
               amount_minor, currency_code, cashier_user_id,
               authorized_by_user_id, idempotency_key,
               notes, created_at
        FROM cash_movements
        $filter
        ORDER BY created_at DESC, rowid DESC
        LIMIT ?;
        ''',
        variables: variables,
      ).get();

      final list = <CashMovementEntity>[];
      for (final r in rows) {
        final bId = r.read<String>('branch_id');
        if (!accessContext.canAccessBranch(bId)) continue;
        list.add(
          CashMovementEntity(
            id: r.read<String>('id'),
            companyId: r.read<String>('company_id'),
            branchId: bId,
            shiftId: r.readNullable<String>('shift_id'),
            invoiceId: r.readNullable<String>('invoice_id') ?? '',
            sourceType: r.read<String>('source_type'),
            sourceId: r.readNullable<String>('source_id'),
            movementType: CashMovementType.fromCode(
              r.read<String>('movement_type'),
            ),
            amountMinor: r.read<int>('amount_minor'),
            currencyCode: r.read<String>('currency_code'),
            cashierUserId: r.read<String>('cashier_user_id'),
            authorizedByUserId: r.readNullable<String>('authorized_by_user_id'),
            idempotencyKey: r.read<String>('idempotency_key'),
            notes: r.readNullable<String>('notes'),
            createdAt: r.read<int>('created_at'),
          ),
        );
      }

      return Right(list);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CASH_MOVEMENTS_QUERY',
          messageAr: 'تعذر جلب سجل حركات الصندوق النقدي.',
          messageEn: 'Failed to query cash movements: $e',
        ),
      );
    }
  }

  Future<void> _recordPosCashMovementInTx({
    required String companyId,
    required String branchId,
    required String invoiceId,
    required String movementType,
    required int amountMinor,
    required String currencyCode,
    required String cashierUserId,
    required String idempotencyKey,
    required String notes,
    required int timestamp,
  }) async {
    // Find open shift for this cashier in this branch, or fallback to open shift in this branch
    final shiftRows = await _db.customSelect(
      '''
      SELECT id FROM cash_shifts
      WHERE company_id = ? AND branch_id = ? AND status = 'OPEN'
      ORDER BY CASE WHEN cashier_user_id = ? THEN 0 ELSE 1 END, opened_at DESC
      LIMIT 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(branchId),
        Variable.withString(cashierUserId),
      ],
    ).get();

    final shiftId =
        shiftRows.isNotEmpty ? shiftRows.first.read<String>('id') : null;

    await _db.customStatement(
      '''
      INSERT INTO cash_movements (
        id, company_id, branch_id, shift_id, invoice_id,
        source_type, source_id, movement_type,
        amount_minor, currency_code, cashier_user_id, idempotency_key,
        notes, created_at
      ) VALUES (?, ?, ?, ?, ?, 'POS_INVOICE', ?, ?, ?, ?, ?, ?, ?, ?);
      ''',
      [
        IdGenerator.newUuidV7(),
        companyId,
        branchId,
        shiftId,
        invoiceId,
        invoiceId,
        movementType,
        amountMinor,
        currencyCode,
        cashierUserId,
        idempotencyKey,
        notes,
        timestamp,
      ],
    );

    if (shiftId != null) {
      await _db.customStatement(
        '''
        UPDATE cash_shifts
        SET expected_cash_minor = expected_cash_minor + ?,
            updated_at = ?,
            sync_version = sync_version + 1
        WHERE company_id = ? AND id = ? AND status = 'OPEN';
        ''',
        [amountMinor, timestamp, companyId, shiftId],
      );
    }
  }

  Future<String> _nextInvoiceNumberInTx({
    required String companyId,
    required String branchId,
    required String invoicePrefix,
    required String docType,
    required int timestamp,
  }) {
    // One device counter shared with purchase invoices, so a sale and a
    // purchase created on this device can never carry the same number.
    return DeviceInvoiceNumberAllocator(_db).nextNumber(
      companyId: companyId,
      branchId: branchId,
      branchPrefix: invoicePrefix,
      timestamp: timestamp,
    );
  }

  Future<List<SalesInvoiceLineEntity>> _loadInvoiceLines(
    String companyId,
    String invoiceId,
  ) async {
    final rows = await _db.customSelect(
      '''
      SELECT
        id, company_id, invoice_id, original_line_id,
        product_id, variant_id, unit_id,
        barcode_snapshot, product_sku_snapshot, product_name_ar_snapshot,
        variant_name_ar_snapshot, unit_name_ar_snapshot,
        conversion_factor_scaled, quantity_scaled, base_quantity_scaled,
        returned_quantity_scaled, unit_price_minor, unit_cost_minor_snapshot,
        line_gross_minor, line_discount_minor, allocated_invoice_discount_minor,
        tax_rate_bps_snapshot, is_tax_inclusive_snapshot,
        line_tax_minor, line_net_minor
      FROM sales_invoice_lines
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
          (r) => SalesInvoiceLineEntity(
            id: r.read<String>('id'),
            companyId: r.read<String>('company_id'),
            invoiceId: r.read<String>('invoice_id'),
            originalLineId: r.readNullable<String>('original_line_id'),
            productId: r.read<String>('product_id'),
            variantId: r.read<String>('variant_id'),
            unitId: r.read<String>('unit_id'),
            barcodeSnapshot: r.readNullable<String>('barcode_snapshot'),
            productSkuSnapshot: r.read<String>('product_sku_snapshot'),
            productNameArSnapshot: r.read<String>('product_name_ar_snapshot'),
            variantNameArSnapshot: r.read<String>('variant_name_ar_snapshot'),
            unitNameArSnapshot: r.read<String>('unit_name_ar_snapshot'),
            conversionFactorScaled: r.read<int>('conversion_factor_scaled'),
            quantityScaled: r.read<int>('quantity_scaled'),
            baseQuantityScaled: r.read<int>('base_quantity_scaled'),
            returnedQuantityScaled: r.read<int>('returned_quantity_scaled'),
            unitPriceMinor: r.read<int>('unit_price_minor'),
            unitCostMinorSnapshot: r.read<int>('unit_cost_minor_snapshot'),
            lineGrossMinor: r.read<int>('line_gross_minor'),
            lineDiscountMinor: r.read<int>('line_discount_minor'),
            allocatedInvoiceDiscountMinor:
                r.read<int>('allocated_invoice_discount_minor'),
            taxRateBpsSnapshot: r.read<int>('tax_rate_bps_snapshot'),
            isTaxInclusiveSnapshot:
                r.read<int>('is_tax_inclusive_snapshot') == 1,
            lineTaxMinor: r.read<int>('line_tax_minor'),
            lineNetMinor: r.read<int>('line_net_minor'),
          ),
        )
        .toList();
  }

  SalesInvoiceEntity _mapInvoiceHeader(
    QueryRow r,
    List<SalesInvoiceLineEntity> lines,
  ) {
    return SalesInvoiceEntity(
      id: r.read<String>('id'),
      companyId: r.read<String>('company_id'),
      branchId: r.read<String>('branch_id'),
      branchNameAr: r.read<String>('branch_name_ar'),
      warehouseId: r.read<String>('warehouse_id'),
      warehouseNameAr: r.read<String>('warehouse_name_ar'),
      invoiceNumber: r.read<String>('invoice_number'),
      invoiceType: SalesInvoiceType.fromCode(r.read<String>('invoice_type')),
      status: SalesInvoiceStatus.fromCode(r.read<String>('status')),
      originalInvoiceId: r.readNullable<String>('original_invoice_id'),
      customerId: r.readNullable<String>('customer_id'),
      customerNameSnapshot: r.readNullable<String>('customer_name_snapshot'),
      paymentStatus: r.readNullable<String>('payment_status') ?? 'PAID',
      paidAmountMinor:
          r.readNullable<int>('paid_amount_minor') ?? r.read<int>('net_total_minor'),
      remainingAmountMinor: r.readNullable<int>('remaining_amount_minor') ?? 0,
      dueDate: r.readNullable<int>('due_date'),
      cashierUserId: r.read<String>('cashier_user_id'),
      cashierNameSnapshot: r.read<String>('cashier_name_snapshot'),
      voidedByUserId: r.readNullable<String>('voided_by_user_id'),
      voidReason: r.readNullable<String>('void_reason'),
      currencyCode: r.read<String>('currency_code'),
      subtotalMinor: r.read<int>('subtotal_minor'),
      lineDiscountsTotalMinor: r.read<int>('line_discounts_total_minor'),
      invoiceDiscountMinor: r.read<int>('invoice_discount_minor'),
      taxTotalMinor: r.read<int>('tax_total_minor'),
      netTotalMinor: r.read<int>('net_total_minor'),
      paidCashMinor: r.read<int>('paid_cash_minor'),
      changeDueMinor: r.read<int>('change_due_minor'),
      idempotencyKey: r.read<String>('idempotency_key'),
      notes: r.readNullable<String>('notes'),
      createdAt: r.read<int>('created_at'),
      voidedAt: r.readNullable<int>('voided_at'),
      lines: lines,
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

  /// Writes the commission an employee earned on a just-saved POS invoice.
  ///
  /// Commission is a payroll convenience, never part of the sale: this runs
  /// inside the sale transaction but swallows its own errors so a missing rule,
  /// an unlinked cashier or an old database can never roll back a real sale.
  Future<void> _accrueStaffCommissionInTx({
    required String companyId,
    required String branchId,
    required String actorUserId,
    required String invoiceId,
    required String invoiceNumber,
    required int netTotalMinor,
    required int itemCount,
    required String saleIdempotencyKey,
    required int now,
  }) async {
    try {
      if (actorUserId.trim().isEmpty) return;
      final rows = await _db.customSelect(
        '''
        SELECT id, commission_type, commission_rate_bps, commission_fixed_minor
        FROM employees
        WHERE company_id = ?
          AND linked_user_id = ?
          AND is_active = 1
          AND deleted_at IS NULL
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(actorUserId.trim()),
        ],
      ).get();
      if (rows.isEmpty) return;
      final row = rows.first;
      final rule = EmployeeCommissionRule(
        type: EmployeeCommissionType.fromCode(row.read<String>('commission_type')),
        rateBps: row.read<int>('commission_rate_bps'),
        fixedMinor: row.read<int>('commission_fixed_minor'),
      );
      if (!rule.isActive) return;
      final computed = CommissionCalculator.compute(
        rule: rule,
        netTotalMinor: netTotalMinor,
        itemCount: itemCount,
      );
      if (computed.commissionMinor <= 0) return;
      await _db.customStatement(
        '''
        INSERT INTO employee_commissions (
          id, company_id, branch_id, employee_id, invoice_id, invoice_number,
          commission_type, rate_bps, fixed_minor, base_amount_minor, item_count,
          commission_minor, computed_at, idempotency_key, created_at,
          sync_version, sync_status
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 'LOCAL_ONLY')
        ON CONFLICT(company_id, idempotency_key) DO NOTHING;
        ''',
        [
          IdGenerator.newUuidV7(),
          companyId,
          branchId,
          row.read<String>('id'),
          invoiceId,
          invoiceNumber,
          rule.type.code,
          rule.rateBps,
          rule.fixedMinor,
          computed.baseMinor,
          computed.itemCount,
          computed.commissionMinor,
          now,
          '$saleIdempotencyKey:commission',
          now,
        ],
      );
    } catch (_) {
      // Commission must never break a sale.
    }
  }

  /// Awards loyalty points for a sale that names a customer.
  ///
  /// Runs inside the sale transaction and swallows its own errors: points are a
  /// thank-you, never a condition for saving an invoice. The ledger row is
  /// checked first, so a retried sale cannot add the same points twice.
  Future<void> _accrueLoyaltyPointsInTx({
    required String companyId,
    required String branchId,
    required String customerId,
    required String invoiceId,
    required String invoiceNumber,
    required int netTotalMinor,
    required String saleIdempotencyKey,
    required int now,
  }) async {
    try {
      final points = LoyaltyCalculator.pointsEarned(
        netTotalMinor: netTotalMinor,
      );
      if (points <= 0) return;
      final ledgerKey = '$saleIdempotencyKey:loyalty';
      final existing = await _db.customSelect(
        '''
        SELECT id FROM loyalty_point_transactions
        WHERE company_id = ? AND idempotency_key = ?
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(ledgerKey),
        ],
      ).get();
      if (existing.isNotEmpty) return;

      final rows = await _db.customSelect(
        'SELECT loyalty_points FROM customers WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(customerId),
        ],
      ).get();
      if (rows.isEmpty) return;
      final balanceBefore = rows.first.read<int>('loyalty_points');
      final balanceAfter = balanceBefore + points;

      await _db.customStatement(
        '''
        UPDATE customers
        SET loyalty_points = ?, updated_at = ?, sync_version = sync_version + 1
        WHERE company_id = ? AND id = ?;
        ''',
        [balanceAfter, now, companyId, customerId],
      );
      await _db.customStatement(
        '''
        INSERT INTO loyalty_point_transactions (
          id, company_id, branch_id, customer_id, invoice_id, invoice_number,
          transaction_type, points_delta, balance_after, net_total_minor,
          note, computed_at, idempotency_key, created_at,
          sync_version, sync_status
        ) VALUES (?, ?, ?, ?, ?, ?, 'EARN', ?, ?, ?, ?, ?, ?, ?, 1, 'LOCAL_ONLY')
        ON CONFLICT(company_id, idempotency_key) DO NOTHING;
        ''',
        [
          IdGenerator.newUuidV7(),
          companyId,
          branchId,
          customerId,
          invoiceId,
          invoiceNumber,
          points,
          balanceAfter,
          netTotalMinor,
          'نقاط فاتورة $invoiceNumber',
          now,
          ledgerKey,
          now,
        ],
      );
    } catch (_) {
      // Points must never break a sale.
    }
  }
}
