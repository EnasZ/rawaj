import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/customers/domain/entities/customer_entities.dart';
import 'package:bizflow/features/customers/domain/repositories/i_customers_repository.dart';

class CustomersRepositoryImpl implements ICustomersRepository {
  final AppDatabase _db;

  const CustomersRepositoryImpl(this._db);

  @override
  Future<Either<Failure, List<CustomerEntity>>> listCustomers({
    required AccessContext accessContext,
    required String companyId,
    String? searchQuery,
    bool includeInactive = false,
  }) async {
    final canView = accessContext.hasPermission(PermissionKeys.customersOperate) ||
        accessContext.hasPermission(PermissionKeys.customersManage) ||
        accessContext.hasPermission(PermissionKeys.posOperate) ||
        accessContext.hasPermission(PermissionKeys.accountingViewReports);
    if (!accessContext.isActorActive || !canView) {
      return const Left(
        AuthorizationFailure(requiredPermission: PermissionKeys.customersOperate),
      );
    }
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final whereBuffer = StringBuffer(
        'company_id = ? AND deleted_at IS NULL',
      );
      final vars = <Variable<Object>>[Variable.withString(companyId)];

      if (!includeInactive) {
        whereBuffer.write(' AND is_active = 1');
      }
      if (searchQuery != null && searchQuery.trim().isNotEmpty) {
        final q = '%${searchQuery.trim()}%';
        whereBuffer.write(
          ' AND (name_ar LIKE ? OR code LIKE ? OR IFNULL(phone, "") LIKE ? OR IFNULL(name_en, "") LIKE ?)',
        );
        vars.addAll([
          Variable.withString(q),
          Variable.withString(q),
          Variable.withString(q),
          Variable.withString(q),
        ]);
      }

      final rows = await _db.customSelect(
        '''
        SELECT * FROM customers
        WHERE $whereBuffer
        ORDER BY is_active DESC, name_ar ASC;
        ''',
        variables: vars,
      ).get();

      return Right(rows.map(_mapCustomer).toList(growable: false));
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CUSTOMER_LIST',
          messageAr: 'تعذر تحميل قائمة العملاء.',
          messageEn: 'Failed to load customers: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, CustomerEntity>> createCustomer({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    required String code,
    required String nameAr,
    String? nameEn,
    String? phone,
    String? email,
    String? taxNumber,
    String? nationalAddress,
    String currencyCode = 'SAR',
    required int creditLimitMinor,
    int openingBalanceMinor = 0,
    int paymentTermsDays = 30,
    String? notes,
  }) async {
    final permCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.customersManage,
    );
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    final cleanCode = code.trim().toUpperCase();
    final cleanNameAr = nameAr.trim();
    if (cleanCode.isEmpty || cleanNameAr.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_CUSTOMER_VALIDATION',
          messageAr: 'كود العميل واسمه بالعربية مطلوبان.',
          messageEn: 'Customer code and Arabic name are required.',
        ),
      );
    }
    if (creditLimitMinor < 0 || openingBalanceMinor < 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_CUSTOMER_NEGATIVE_LIMIT',
          messageAr: 'حد الائتمان والرصيد الافتتاحي لا يمكن أن يكونا بالسالب.',
          messageEn: 'Credit limit and opening balance cannot be negative.',
        ),
      );
    }

    try {
      return await _db.transaction(() async {
        final duplicate = await _db.customSelect(
          'SELECT id FROM customers WHERE company_id = ? AND code = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(cleanCode),
          ],
        ).getSingleOrNull();

        if (duplicate != null) {
          return const Left(
            ValidationFailure(
              code: 'ERR_DUPLICATE_CUSTOMER_CODE',
              messageAr: 'كود العميل مستخدم مسبقاً داخل نفس الشركة.',
              messageEn: 'Customer code already exists in this company.',
            ),
          );
        }

        final now = DateTime.now().millisecondsSinceEpoch;
        final customerId = IdGenerator.newUuidV7();
        final resolvedBranchId = branchId ?? await _resolveDefaultBranchId(companyId);

        await _db.customStatement(
          '''
          INSERT INTO customers (
            id, company_id, branch_id, code, name_ar, name_en, phone, email,
            tax_number, national_address, currency_code, credit_limit_minor,
            opening_balance_minor, total_invoiced_minor, total_returned_minor,
            total_paid_minor, current_balance_minor, payment_terms_days,
            notes, is_active, created_at, updated_at, sync_version, sync_status
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 0, 0, ?, ?, ?, 1, ?, ?, 1, 'PENDING');
          ''',
          [
            customerId,
            companyId,
            resolvedBranchId,
            cleanCode,
            cleanNameAr,
            nameEn?.trim(),
            phone?.trim(),
            email?.trim(),
            taxNumber?.trim(),
            nationalAddress?.trim(),
            currencyCode,
            creditLimitMinor,
            openingBalanceMinor,
            openingBalanceMinor,
            paymentTermsDays,
            notes?.trim(),
            now,
            now,
          ],
        );

        if (openingBalanceMinor > 0 && resolvedBranchId != null) {
          await _db.customStatement(
            '''
            INSERT INTO customer_ledger_entries (
              id, company_id, branch_id, customer_id, entry_type,
              reference_type, reference_id, reference_number,
              debit_minor, credit_minor, balance_before_minor, balance_after_minor,
              currency_code, actor_user_id, idempotency_key, notes,
              created_at, sync_version, sync_status
            ) VALUES (?, ?, ?, ?, 'OPENING_BALANCE', 'CUSTOMER', ?, ?, ?, 0, 0, ?, ?, ?, ?, ?, ?, 1, 'PENDING');
            ''',
            [
              IdGenerator.newUuidV7(),
              companyId,
              resolvedBranchId,
              customerId,
              customerId,
              'OPEN-$cleanCode',
              openingBalanceMinor,
              openingBalanceMinor,
              currencyCode,
              accessContext.actorUserId,
              'cust-open-$customerId',
              'رصيد افتتاحي للعميل',
              now,
            ],
          );
        }

        if (resolvedBranchId != null) {
          await _enqueueOutbox(
            companyId: companyId,
            branchId: resolvedBranchId,
            actorUserId: accessContext.actorUserId,
            entityType: 'CUSTOMER',
            entityId: customerId,
            operationType: 'CUSTOMER_UPSERT',
            idempotencyKey: 'outbox-cust-create-$customerId',
            payload: {
              'id': customerId,
              'company_id': companyId,
              'branch_id': resolvedBranchId,
              'code': cleanCode,
              'name_ar': cleanNameAr,
              'name_en': nameEn?.trim(),
              'phone': phone?.trim(),
              'email': email?.trim(),
              'tax_number': taxNumber?.trim(),
              'national_address': nationalAddress?.trim(),
              'currency_code': currencyCode,
              'credit_limit_minor': creditLimitMinor,
              'opening_balance_minor': openingBalanceMinor,
              'current_balance_minor': openingBalanceMinor,
              'payment_terms_days': paymentTermsDays,
              'is_active': 1,
            },
            timestampMs: now,
          );
        }

        await _insertAuditLog(
          companyId: companyId,
          branchId: resolvedBranchId,
          actorUserId: accessContext.actorUserId,
          action: 'CUSTOMER_CREATED',
          entityType: 'customers',
          entityId: customerId,
          detailsJson: jsonEncode({
            'code': cleanCode,
            'name_ar': cleanNameAr,
            'credit_limit_minor': creditLimitMinor,
            'opening_balance_minor': openingBalanceMinor,
          }),
          timestampMs: now,
        );

        final createdRow = await _db.customSelect(
          'SELECT * FROM customers WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(customerId),
          ],
        ).getSingle();

        return Right(_mapCustomer(createdRow));
      });
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CUSTOMER_CREATE',
          messageAr: 'تعذر إنشاء سجل العميل.',
          messageEn: 'Failed to create customer: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, CustomerEntity>> updateCustomer({
    required AccessContext accessContext,
    required String companyId,
    required String customerId,
    String? branchId,
    required String nameAr,
    String? nameEn,
    String? phone,
    String? email,
    String? taxNumber,
    String? nationalAddress,
    required int creditLimitMinor,
    int paymentTermsDays = 30,
    String? notes,
    required bool isActive,
  }) async {
    final permCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.customersManage,
    );
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }
    if (nameAr.trim().isEmpty || creditLimitMinor < 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_CUSTOMER_UPDATE_VALIDATION',
          messageAr: 'يرجى التحقق من اسم العميل وحد الائتمان.',
          messageEn: 'Please verify customer name and credit limit.',
        ),
      );
    }

    try {
      return await _db.transaction(() async {
        final existing = await _db.customSelect(
          'SELECT * FROM customers WHERE company_id = ? AND id = ? AND deleted_at IS NULL LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(customerId),
          ],
        ).getSingleOrNull();

        if (existing == null) {
          return const Left(
            ValidationFailure(
              code: 'ERR_CUSTOMER_NOT_FOUND',
              messageAr: 'العميل المطلوب غير موجود.',
              messageEn: 'Customer not found.',
            ),
          );
        }

        final now = DateTime.now().millisecondsSinceEpoch;
        final nextSyncVersion = existing.read<int>('sync_version') + 1;
        final resolvedBranchId = branchId ??
            existing.readNullable<String>('branch_id') ??
            await _resolveDefaultBranchId(companyId);

        await _db.customStatement(
          '''
          UPDATE customers
          SET branch_id = ?,
              name_ar = ?,
              name_en = ?,
              phone = ?,
              email = ?,
              tax_number = ?,
              national_address = ?,
              credit_limit_minor = ?,
              payment_terms_days = ?,
              notes = ?,
              is_active = ?,
              updated_at = ?,
              sync_version = ?,
              sync_status = 'PENDING'
          WHERE company_id = ? AND id = ?;
          ''',
          [
            resolvedBranchId,
            nameAr.trim(),
            nameEn?.trim(),
            phone?.trim(),
            email?.trim(),
            taxNumber?.trim(),
            nationalAddress?.trim(),
            creditLimitMinor,
            paymentTermsDays,
            notes?.trim(),
            isActive ? 1 : 0,
            now,
            nextSyncVersion,
            companyId,
            customerId,
          ],
        );

        final updatedRow = await _db.customSelect(
          'SELECT * FROM customers WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(customerId),
          ],
        ).getSingle();

        if (resolvedBranchId != null) {
          await _enqueueOutbox(
            companyId: companyId,
            branchId: resolvedBranchId,
            actorUserId: accessContext.actorUserId,
            entityType: 'CUSTOMER',
            entityId: customerId,
            operationType: 'CUSTOMER_UPSERT',
            baseSyncVersion: nextSyncVersion,
            idempotencyKey: 'outbox-cust-upd-$customerId-v$nextSyncVersion',
            payload: {
              'id': customerId,
              'company_id': companyId,
              'branch_id': resolvedBranchId,
              'code': updatedRow.read<String>('code'),
              'name_ar': nameAr.trim(),
              'name_en': nameEn?.trim(),
              'phone': phone?.trim(),
              'email': email?.trim(),
              'tax_number': taxNumber?.trim(),
              'national_address': nationalAddress?.trim(),
              'currency_code': updatedRow.read<String>('currency_code'),
              'credit_limit_minor': creditLimitMinor,
              'opening_balance_minor': updatedRow.read<int>('opening_balance_minor'),
              'current_balance_minor': updatedRow.read<int>('current_balance_minor'),
              'payment_terms_days': paymentTermsDays,
              'is_active': isActive ? 1 : 0,
            },
            timestampMs: now,
          );
        }

        return Right(_mapCustomer(updatedRow));
      });
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CUSTOMER_UPDATE',
          messageAr: 'تعذر تحديث بيانات العميل.',
          messageEn: 'Failed to update customer: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, CustomerReceiptEntity>> recordCustomerReceipt({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    String? shiftId,
    required String customerId,
    String? salesInvoiceId,
    required int amountMinor,
    String currencyCode = 'SAR',
    String paymentMethod = 'CASH',
    String? referenceNumber,
    required String idempotencyKey,
    String? notes,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.customersOperate,
    );
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    if (amountMinor <= 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_RECEIPT_AMOUNT',
          messageAr: 'مبلغ سند القبض يجب أن يكون أكبر من صفر.',
          messageEn: 'Receipt amount must be greater than zero.',
        ),
      );
    }

    try {
      return await _db.transaction(() async {
        // 1. Idempotency check
        final existingReceipt = await _db.customSelect(
          '''
          SELECT r.*, c.name_ar AS customer_name_ar, s.invoice_number AS sales_invoice_number
          FROM customer_receipts r
          INNER JOIN customers c ON c.company_id = r.company_id AND c.id = r.customer_id
          LEFT JOIN sales_invoices s ON s.company_id = r.company_id AND s.id = r.sales_invoice_id
          WHERE r.company_id = ? AND r.idempotency_key = ?
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(idempotencyKey),
          ],
        ).getSingleOrNull();

        if (existingReceipt != null) {
          return Right(_mapReceipt(existingReceipt));
        }

        // 2. Load customer
        final customerRow = await _db.customSelect(
          'SELECT * FROM customers WHERE company_id = ? AND id = ? AND deleted_at IS NULL LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(customerId),
          ],
        ).getSingleOrNull();

        if (customerRow == null) {
          return const Left(
            ValidationFailure(
              code: 'ERR_CUSTOMER_NOT_FOUND',
              messageAr: 'العميل غير موجود.',
              messageEn: 'Customer not found.',
            ),
          );
        }

        final balanceBefore = customerRow.read<int>('current_balance_minor');
        if (amountMinor > balanceBefore && balanceBefore > 0) {
          return Left(
            ValidationFailure(
              code: 'ERR_RECEIPT_EXCEEDS_BALANCE',
              messageAr:
                  'مبلغ التحصيل يتجاوز الرصيد المستحق على العميل (${(balanceBefore / 100).toStringAsFixed(2)}).',
              messageEn:
                  'Receipt amount exceeds customer outstanding balance (${(balanceBefore / 100).toStringAsFixed(2)}).',
            ),
          );
        }

        // 3. Resolve open shift if CASH payment
        String? resolvedShiftId = shiftId;
        if (paymentMethod == 'CASH') {
          if (resolvedShiftId == null || resolvedShiftId.trim().isEmpty) {
            final openShift = await _db.customSelect(
              '''
              SELECT id FROM cash_shifts
              WHERE company_id = ? AND branch_id = ? AND status = 'OPEN'
              ORDER BY opened_at DESC LIMIT 1;
              ''',
              variables: [
                Variable.withString(companyId),
                Variable.withString(branchId),
              ],
            ).getSingleOrNull();
            resolvedShiftId = openShift?.read<String>('id');
          } else {
            final shiftRow = await _db.customSelect(
              'SELECT status FROM cash_shifts WHERE company_id = ? AND id = ? LIMIT 1;',
              variables: [
                Variable.withString(companyId),
                Variable.withString(resolvedShiftId),
              ],
            ).getSingleOrNull();
            if (shiftRow == null || shiftRow.read<String>('status') != 'OPEN') {
              return const Left(
                ValidationFailure(
                  code: 'ERR_SHIFT_NOT_OPEN',
                  messageAr: 'الوردية المحددة غير مفتوحة لتسجيل تحصيل نقدي.',
                  messageEn: 'Selected cash shift is not open for cash receipt.',
                ),
              );
            }
          }
        }

        final now = DateTime.now().millisecondsSinceEpoch;
        final receiptId = IdGenerator.newUuidV7();
        final receiptSeq = await _nextSequenceNumber(
          companyId: companyId,
          branchId: branchId,
          docType: 'CUSTOMER_RECEIPT',
          timestampMs: now,
        );
        final receiptNumber = 'RCPT-$receiptSeq';

        // 4. Optional linked sales invoice update
        String? salesInvoiceNumber;
        if (salesInvoiceId != null && salesInvoiceId.trim().isNotEmpty) {
          final invRow = await _db.customSelect(
            '''
            SELECT id, branch_id, invoice_number, customer_id, status, net_total_minor,
                   paid_amount_minor, remaining_amount_minor
            FROM sales_invoices
            WHERE company_id = ? AND id = ?
            LIMIT 1;
            ''',
            variables: [
              Variable.withString(companyId),
              Variable.withString(salesInvoiceId),
            ],
          ).getSingleOrNull();

          if (invRow == null) {
            return const Left(
              ValidationFailure(
                code: 'ERR_INVOICE_NOT_FOUND',
                messageAr: 'الفاتورة المرتبطة بسند القبض غير موجودة.',
                messageEn: 'Linked sales invoice not found.',
              ),
            );
          }
          if (!accessContext.canAccessBranch(invRow.read<String>('branch_id'))) {
            return const Left(TenantIsolationFailure());
          }
          if (invRow.readNullable<String>('customer_id') != customerId) {
            return const Left(
              ValidationFailure(
                code: 'ERR_INVOICE_CUSTOMER_MISMATCH',
                messageAr: 'الفاتورة المحددة لا تخص هذا العميل.',
                messageEn: 'Selected invoice does not belong to this customer.',
              ),
            );
          }

          salesInvoiceNumber = invRow.read<String>('invoice_number');
          final prevPaid = invRow.read<int>('paid_amount_minor');
          final prevRem = invRow.read<int>('remaining_amount_minor');
          if (amountMinor > prevRem) {
            return const Left(
              ValidationFailure(
                code: 'ERR_RECEIPT_EXCEEDS_INVOICE_REMAINING',
                messageAr: 'مبلغ سند القبض يتجاوز المتبقي على الفاتورة المحددة.',
                messageEn: 'Receipt amount exceeds the invoice remaining balance.',
              ),
            );
          }

          final nextPaid = prevPaid + amountMinor;
          final nextRem = prevRem - amountMinor;
          final nextPaymentStatus = nextRem == 0 ? 'PAID' : 'PARTIALLY_PAID';

          await _db.customStatement(
            '''
            UPDATE sales_invoices
            SET paid_amount_minor = ?,
                remaining_amount_minor = ?,
                payment_status = ?,
                updated_at = ?,
                sync_version = sync_version + 1,
                sync_status = 'PENDING'
            WHERE company_id = ? AND id = ?;
            ''',
            [
              nextPaid,
              nextRem,
              nextPaymentStatus,
              now,
              companyId,
              salesInvoiceId,
            ],
          );
        }

        // 5. Record cash movement & update shift expected cash if CASH
        String? cashMovementId;
        if (paymentMethod == 'CASH') {
          cashMovementId = IdGenerator.newUuidV7();
          await _db.customStatement(
            '''
            INSERT INTO cash_movements (
              id, company_id, branch_id, shift_id, invoice_id,
              source_type, source_id, movement_type, amount_minor,
              currency_code, cashier_user_id, authorized_by_user_id,
              idempotency_key, notes, created_at, sync_version, sync_status
            ) VALUES (?, ?, ?, ?, ?, 'CUSTOMER_RECEIPT', ?, 'CUSTOMER_RECEIPT_IN', ?, ?, ?, ?, ?, ?, ?, 1, 'PENDING');
            ''',
            [
              cashMovementId,
              companyId,
              branchId,
              resolvedShiftId,
              salesInvoiceId,
              receiptId,
              amountMinor,
              currencyCode,
              accessContext.actorUserId,
              accessContext.actorUserId,
              'cm-$idempotencyKey',
              notes ?? 'سند قبض عميل $receiptNumber',
              now,
            ],
          );

          if (resolvedShiftId != null) {
            await _db.customStatement(
              '''
              UPDATE cash_shifts
              SET expected_cash_minor = expected_cash_minor + ?,
                  updated_at = ?
              WHERE company_id = ? AND id = ? AND status = 'OPEN';
              ''',
              [
                amountMinor,
                now,
                companyId,
                resolvedShiftId,
              ],
            );
          }
        }

        // 6. Insert customer receipt
        await _db.customStatement(
          '''
          INSERT INTO customer_receipts (
            id, company_id, branch_id, shift_id, customer_id, sales_invoice_id,
            cash_movement_id, receipt_number, amount_minor, currency_code,
            payment_method, reference_number, recorded_by_user_id,
            idempotency_key, notes, is_reversed, created_at, updated_at,
            sync_version, sync_status
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, 1, 'PENDING');
          ''',
          [
            receiptId,
            companyId,
            branchId,
            resolvedShiftId,
            customerId,
            salesInvoiceId,
            cashMovementId,
            receiptNumber,
            amountMinor,
            currencyCode,
            paymentMethod,
            referenceNumber?.trim(),
            accessContext.actorUserId,
            idempotencyKey,
            notes?.trim(),
            now,
            now,
          ],
        );

        // 7. Update customer balance & insert ledger entry
        final balanceAfter = balanceBefore - amountMinor;
        await _db.customStatement(
          '''
          UPDATE customers
          SET total_paid_minor = total_paid_minor + ?,
              current_balance_minor = ?,
              updated_at = ?,
              sync_version = sync_version + 1,
              sync_status = 'PENDING'
          WHERE company_id = ? AND id = ?;
          ''',
          [
            amountMinor,
            balanceAfter,
            now,
            companyId,
            customerId,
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
          ) VALUES (?, ?, ?, ?, 'CUSTOMER_RECEIPT', 'CUSTOMER_RECEIPT', ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, 1, 'PENDING');
          ''',
          [
            IdGenerator.newUuidV7(),
            companyId,
            branchId,
            customerId,
            receiptId,
            receiptNumber,
            amountMinor,
            balanceBefore,
            balanceAfter,
            currencyCode,
            accessContext.actorUserId,
            'ledger-$idempotencyKey',
            notes?.trim() ??
                (salesInvoiceNumber != null
                    ? 'تحصيل دفعة على فاتورة $salesInvoiceNumber'
                    : 'سند قبض عميل $receiptNumber'),
            now,
          ],
        );

        await _enqueueOutbox(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          entityType: 'CUSTOMER_RECEIPT',
          entityId: receiptId,
          operationType: 'CUSTOMER_RECEIPT',
          idempotencyKey: 'outbox-rcpt-$idempotencyKey',
          payload: {
            'id': receiptId,
            'company_id': companyId,
            'branch_id': branchId,
            'shift_id': resolvedShiftId,
            'customer_id': customerId,
            'sales_invoice_id': salesInvoiceId,
            'receipt_number': receiptNumber,
            'amount_minor': amountMinor,
            'currency_code': currencyCode,
            'payment_method': paymentMethod,
            'reference_number': referenceNumber?.trim(),
            'recorded_by_user_id': accessContext.actorUserId,
            'idempotency_key': idempotencyKey,
            'notes': notes?.trim(),
            'created_at': now,
          },
          timestampMs: now,
        );

        await _insertAuditLog(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          action: 'CUSTOMER_RECEIPT_RECORDED',
          entityType: 'customer_receipts',
          entityId: receiptId,
          detailsJson: jsonEncode({
            'receipt_number': receiptNumber,
            'customer_id': customerId,
            'amount_minor': amountMinor,
            'balance_before_minor': balanceBefore,
            'balance_after_minor': balanceAfter,
          }),
          timestampMs: now,
        );

        final savedRow = await _db.customSelect(
          '''
          SELECT r.*, c.name_ar AS customer_name_ar, s.invoice_number AS sales_invoice_number
          FROM customer_receipts r
          INNER JOIN customers c ON c.company_id = r.company_id AND c.id = r.customer_id
          LEFT JOIN sales_invoices s ON s.company_id = r.company_id AND s.id = r.sales_invoice_id
          WHERE r.company_id = ? AND r.id = ?
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(receiptId),
          ],
        ).getSingle();

        return Right(_mapReceipt(savedRow));
      });
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CUSTOMER_RECEIPT',
          messageAr: 'تعذر تسجيل سند القبض.',
          messageEn: 'Failed to record customer receipt: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, CustomerReceiptEntity>> reverseCustomerReceipt({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    String? shiftId,
    required String receiptId,
    required String reversalReason,
    required String idempotencyKey,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.customersManage,
    );
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    if (reversalReason.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_REVERSAL_REASON_REQUIRED',
          messageAr: 'سبب عكس سند القبض مطلوب لأغراض المراجعة.',
          messageEn: 'Reversal reason is required for audit trail.',
        ),
      );
    }

    try {
      return await _db.transaction(() async {
        final rcptRow = await _db.customSelect(
          'SELECT * FROM customer_receipts WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(receiptId),
          ],
        ).getSingleOrNull();

        if (rcptRow == null) {
          return const Left(
            ValidationFailure(
              code: 'ERR_RECEIPT_NOT_FOUND',
              messageAr: 'سند القبض غير موجود.',
              messageEn: 'Customer receipt not found.',
            ),
          );
        }

        if (rcptRow.read<int>('is_reversed') == 1) {
          final existingFull = await _db.customSelect(
            '''
            SELECT r.*, c.name_ar AS customer_name_ar, s.invoice_number AS sales_invoice_number
            FROM customer_receipts r
            INNER JOIN customers c ON c.company_id = r.company_id AND c.id = r.customer_id
            LEFT JOIN sales_invoices s ON s.company_id = r.company_id AND s.id = r.sales_invoice_id
            WHERE r.company_id = ? AND r.id = ?
            LIMIT 1;
            ''',
            variables: [
              Variable.withString(companyId),
              Variable.withString(receiptId),
            ],
          ).getSingle();
          return Right(_mapReceipt(existingFull));
        }

        final now = DateTime.now().millisecondsSinceEpoch;
        final customerId = rcptRow.read<String>('customer_id');
        final amountMinor = rcptRow.read<int>('amount_minor');
        final receiptNumber = rcptRow.read<String>('receipt_number');
        final paymentMethod = rcptRow.read<String>('payment_method');
        final salesInvoiceId = rcptRow.readNullable<String>('sales_invoice_id');
        final currencyCode = rcptRow.read<String>('currency_code');

        final custRow = await _db.customSelect(
          'SELECT current_balance_minor FROM customers WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(customerId),
          ],
        ).getSingle();
        final balanceBefore = custRow.read<int>('current_balance_minor');
        final balanceAfter = balanceBefore + amountMinor;

        // Mark receipt reversed
        await _db.customStatement(
          '''
          UPDATE customer_receipts
          SET is_reversed = 1,
              reversed_by_user_id = ?,
              reversal_reason = ?,
              reversed_at = ?,
              updated_at = ?,
              sync_version = sync_version + 1,
              sync_status = 'PENDING'
          WHERE company_id = ? AND id = ?;
          ''',
          [
            accessContext.actorUserId,
            reversalReason.trim(),
            now,
            now,
            companyId,
            receiptId,
          ],
        );

        // Restore customer receivable balance
        await _db.customStatement(
          '''
          UPDATE customers
          SET total_paid_minor = CASE WHEN total_paid_minor >= ? THEN total_paid_minor - ? ELSE 0 END,
              current_balance_minor = ?,
              updated_at = ?,
              sync_version = sync_version + 1,
              sync_status = 'PENDING'
          WHERE company_id = ? AND id = ?;
          ''',
          [
            amountMinor,
            amountMinor,
            balanceAfter,
            now,
            companyId,
            customerId,
          ],
        );

        // Restore linked sales invoice remaining amount if applicable
        if (salesInvoiceId != null) {
          final invRow = await _db.customSelect(
            'SELECT paid_amount_minor, remaining_amount_minor FROM sales_invoices WHERE company_id = ? AND id = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(salesInvoiceId),
            ],
          ).getSingleOrNull();
          if (invRow != null) {
            final prevPaid = invRow.read<int>('paid_amount_minor');
            final prevRem = invRow.read<int>('remaining_amount_minor');
            final nextPaid = (prevPaid - amountMinor) > 0 ? (prevPaid - amountMinor) : 0;
            final nextRem = prevRem + amountMinor;
            final nextStatus = nextPaid == 0 ? 'UNPAID' : 'PARTIALLY_PAID';
            await _db.customStatement(
              '''
              UPDATE sales_invoices
              SET paid_amount_minor = ?,
                  remaining_amount_minor = ?,
                  payment_status = ?,
                  updated_at = ?,
                  sync_version = sync_version + 1,
                  sync_status = 'PENDING'
              WHERE company_id = ? AND id = ?;
              ''',
              [
                nextPaid,
                nextRem,
                nextStatus,
                now,
                companyId,
                salesInvoiceId,
              ],
            );
          }
        }

        // Record compensating cash outflow if CASH
        if (paymentMethod == 'CASH') {
          final resolvedShiftId = shiftId ?? rcptRow.readNullable<String>('shift_id');
          await _db.customStatement(
            '''
            INSERT INTO cash_movements (
              id, company_id, branch_id, shift_id, invoice_id,
              source_type, source_id, movement_type, amount_minor,
              currency_code, cashier_user_id, authorized_by_user_id,
              idempotency_key, notes, created_at, sync_version, sync_status
            ) VALUES (?, ?, ?, ?, ?, 'CUSTOMER_RECEIPT_REVERSAL', ?, 'CUSTOMER_RECEIPT_REVERSAL_OUT', ?, ?, ?, ?, ?, ?, ?, 1, 'PENDING');
            ''',
            [
              IdGenerator.newUuidV7(),
              companyId,
              branchId,
              resolvedShiftId,
              salesInvoiceId,
              receiptId,
              -amountMinor,
              currencyCode,
              accessContext.actorUserId,
              accessContext.actorUserId,
              'cm-rev-$idempotencyKey',
              'عكس سند قبض $receiptNumber: ${reversalReason.trim()}',
              now,
            ],
          );

          if (resolvedShiftId != null) {
            await _db.customStatement(
              '''
              UPDATE cash_shifts
              SET expected_cash_minor = expected_cash_minor - ?,
                  updated_at = ?
              WHERE company_id = ? AND id = ? AND status = 'OPEN';
              ''',
              [
                amountMinor,
                now,
                companyId,
                resolvedShiftId,
              ],
            );
          }
        }

        // Insert ledger entry
        await _db.customStatement(
          '''
          INSERT INTO customer_ledger_entries (
            id, company_id, branch_id, customer_id, entry_type,
            reference_type, reference_id, reference_number,
            debit_minor, credit_minor, balance_before_minor, balance_after_minor,
            currency_code, actor_user_id, idempotency_key, notes,
            created_at, sync_version, sync_status
          ) VALUES (?, ?, ?, ?, 'RECEIPT_REVERSAL', 'CUSTOMER_RECEIPT', ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, 1, 'PENDING');
          ''',
          [
            IdGenerator.newUuidV7(),
            companyId,
            branchId,
            customerId,
            receiptId,
            'REV-$receiptNumber',
            amountMinor,
            balanceBefore,
            balanceAfter,
            currencyCode,
            accessContext.actorUserId,
            'ledger-rev-$idempotencyKey',
            'عكس سند قبض $receiptNumber: ${reversalReason.trim()}',
            now,
          ],
        );

        await _insertAuditLog(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          action: 'CUSTOMER_RECEIPT_REVERSED',
          entityType: 'customer_receipts',
          entityId: receiptId,
          detailsJson: jsonEncode({
            'receipt_number': receiptNumber,
            'reversal_reason': reversalReason.trim(),
            'amount_minor': amountMinor,
          }),
          timestampMs: now,
        );

        final updatedFull = await _db.customSelect(
          '''
          SELECT r.*, c.name_ar AS customer_name_ar, s.invoice_number AS sales_invoice_number
          FROM customer_receipts r
          INNER JOIN customers c ON c.company_id = r.company_id AND c.id = r.customer_id
          LEFT JOIN sales_invoices s ON s.company_id = r.company_id AND s.id = r.sales_invoice_id
          WHERE r.company_id = ? AND r.id = ?
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(receiptId),
          ],
        ).getSingle();

        return Right(_mapReceipt(updatedFull));
      });
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_RECEIPT_REVERSAL',
          messageAr: 'تعذر عكس سند القبض.',
          messageEn: 'Failed to reverse customer receipt: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, CustomerAccountStatement>> getCustomerStatement({
    required AccessContext accessContext,
    required String companyId,
    required String customerId,
    int? fromTimestampMs,
    int? toTimestampMs,
  }) async {
    final canView = accessContext.hasPermission(PermissionKeys.customersOperate) ||
        accessContext.hasPermission(PermissionKeys.customersManage) ||
        accessContext.hasPermission(PermissionKeys.accountingViewReports);
    if (!accessContext.isActorActive || !canView) {
      return const Left(
        AuthorizationFailure(requiredPermission: PermissionKeys.customersOperate),
      );
    }
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final customerRow = await _db.customSelect(
        'SELECT * FROM customers WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(customerId),
        ],
      ).getSingleOrNull();

      if (customerRow == null) {
        return const Left(
          ValidationFailure(
            code: 'ERR_CUSTOMER_NOT_FOUND',
            messageAr: 'العميل غير موجود.',
            messageEn: 'Customer not found.',
          ),
        );
      }

      final ledgerWhere = StringBuffer('company_id = ? AND customer_id = ?');
      final ledgerVars = <Variable<Object>>[
        Variable.withString(companyId),
        Variable.withString(customerId),
      ];
      if (fromTimestampMs != null) {
        ledgerWhere.write(' AND created_at >= ?');
        ledgerVars.add(Variable.withInt(fromTimestampMs));
      }
      if (toTimestampMs != null) {
        ledgerWhere.write(' AND created_at <= ?');
        ledgerVars.add(Variable.withInt(toTimestampMs));
      }

      final ledgerRows = await _db.customSelect(
        '''
        SELECT * FROM customer_ledger_entries
        WHERE $ledgerWhere
        ORDER BY created_at DESC;
        ''',
        variables: ledgerVars,
      ).get();

      final receiptRows = await _db.customSelect(
        '''
        SELECT r.*, c.name_ar AS customer_name_ar, s.invoice_number AS sales_invoice_number
        FROM customer_receipts r
        INNER JOIN customers c ON c.company_id = r.company_id AND c.id = r.customer_id
        LEFT JOIN sales_invoices s ON s.company_id = r.company_id AND s.id = r.sales_invoice_id
        WHERE r.company_id = ? AND r.customer_id = ?
        ORDER BY r.created_at DESC;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(customerId),
        ],
      ).get();

      final mappedReceipts = receiptRows
          .where((r) => accessContext.canAccessBranch(r.read<String>('branch_id')))
          .map(_mapReceipt)
          .toList(growable: false);
      final mappedLedger = ledgerRows
          .where((r) => accessContext.canAccessBranch(r.read<String>('branch_id')))
          .map(_mapLedgerEntry)
          .toList(growable: false);

      return Right(
        CustomerAccountStatement(
          customer: _mapCustomer(customerRow),
          entries: mappedLedger,
          receipts: mappedReceipts,
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CUSTOMER_STATEMENT',
          messageAr: 'تعذر تحميل كشف حساب العميل.',
          messageEn: 'Failed to load customer statement: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<CustomerReceiptEntity>>> listCustomerReceipts({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? customerId,
  }) async {
    final canView = accessContext.hasPermission(PermissionKeys.customersOperate) ||
        accessContext.hasPermission(PermissionKeys.customersManage) ||
        accessContext.hasPermission(PermissionKeys.accountingViewReports);
    if (!accessContext.isActorActive || !canView) {
      return const Left(
        AuthorizationFailure(requiredPermission: PermissionKeys.customersOperate),
      );
    }
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    if (branchId != null &&
        branchId.trim().isNotEmpty &&
        !accessContext.canAccessBranch(branchId.trim())) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final where = StringBuffer('r.company_id = ?');
      final vars = <Variable<Object>>[Variable.withString(companyId)];
      if (branchId != null && branchId.trim().isNotEmpty) {
        where.write(' AND r.branch_id = ?');
        vars.add(Variable.withString(branchId));
      }
      if (customerId != null && customerId.trim().isNotEmpty) {
        where.write(' AND r.customer_id = ?');
        vars.add(Variable.withString(customerId));
      }

      final rows = await _db.customSelect(
        '''
        SELECT r.*, c.name_ar AS customer_name_ar, s.invoice_number AS sales_invoice_number
        FROM customer_receipts r
        INNER JOIN customers c ON c.company_id = r.company_id AND c.id = r.customer_id
        LEFT JOIN sales_invoices s ON s.company_id = r.company_id AND s.id = r.sales_invoice_id
        WHERE $where
        ORDER BY r.created_at DESC;
        ''',
        variables: vars,
      ).get();

      return Right(
        rows
            .where((r) => accessContext.canAccessBranch(r.read<String>('branch_id')))
            .map(_mapReceipt)
            .toList(growable: false),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CUSTOMER_RECEIPTS_LIST',
          messageAr: 'تعذر تحميل سندات القبض.',
          messageEn: 'Failed to list customer receipts: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<CustomerCreditInvoiceEntity>>> listCreditInvoices({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? customerId,
    bool openOnly = true,
    bool overdueOnly = false,
  }) async {
    final canView = accessContext.hasPermission(PermissionKeys.customersOperate) ||
        accessContext.hasPermission(PermissionKeys.customersManage) ||
        accessContext.hasPermission(PermissionKeys.posOperate) ||
        accessContext.hasPermission(PermissionKeys.accountingViewReports);
    if (!accessContext.isActorActive || !canView) {
      return const Left(
        AuthorizationFailure(requiredPermission: PermissionKeys.customersOperate),
      );
    }
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    if (branchId != null &&
        branchId.trim().isNotEmpty &&
        !accessContext.canAccessBranch(branchId.trim())) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final where = StringBuffer(
        "i.company_id = ? AND i.invoice_type = 'SALE' AND i.status != 'VOIDED' AND i.customer_id IS NOT NULL",
      );
      final vars = <Variable<Object>>[Variable.withString(companyId)];

      if (openOnly) {
        where.write(
          " AND (i.remaining_amount_minor > 0 OR i.payment_status IN ('UNPAID', 'PARTIALLY_PAID'))",
        );
      } else {
        where.write(
          " AND (i.remaining_amount_minor > 0 OR i.due_date IS NOT NULL OR i.payment_status IN ('UNPAID', 'PARTIALLY_PAID'))",
        );
      }

      if (branchId != null && branchId.trim().isNotEmpty) {
        where.write(' AND i.branch_id = ?');
        vars.add(Variable.withString(branchId.trim()));
      }
      if (customerId != null && customerId.trim().isNotEmpty) {
        where.write(' AND i.customer_id = ?');
        vars.add(Variable.withString(customerId.trim()));
      }

      final rows = await _db.customSelect(
        '''
        SELECT
          i.id AS invoice_id,
          i.invoice_number,
          i.company_id,
          i.branch_id,
          b.name_ar AS branch_name_ar,
          i.customer_id,
          COALESCE(c.name_ar, i.customer_name_snapshot, '') AS customer_name_ar,
          i.currency_code,
          i.net_total_minor,
          i.paid_amount_minor,
          i.remaining_amount_minor,
          i.payment_status,
          i.due_date,
          i.created_at,
          i.notes
        FROM sales_invoices i
        INNER JOIN branches b ON b.company_id = i.company_id AND b.id = i.branch_id
        LEFT JOIN customers c ON c.company_id = i.company_id AND c.id = i.customer_id
        WHERE $where
        ORDER BY
          CASE WHEN i.due_date IS NULL THEN 1 ELSE 0 END ASC,
          i.due_date ASC,
          i.created_at DESC;
        ''',
        variables: vars,
      ).get();

      final list = <CustomerCreditInvoiceEntity>[];
      for (final r in rows) {
        final bId = r.read<String>('branch_id');
        if (!accessContext.canAccessBranch(bId)) continue;
        final entity = CustomerCreditInvoiceEntity(
          invoiceId: r.read<String>('invoice_id'),
          invoiceNumber: r.read<String>('invoice_number'),
          companyId: r.read<String>('company_id'),
          branchId: bId,
          branchNameAr: r.read<String>('branch_name_ar'),
          customerId: r.read<String>('customer_id'),
          customerNameAr: r.read<String>('customer_name_ar'),
          currencyCode: r.read<String>('currency_code'),
          netTotalMinor: r.read<int>('net_total_minor'),
          paidAmountMinor: r.readNullable<int>('paid_amount_minor') ?? 0,
          remainingAmountMinor:
              r.readNullable<int>('remaining_amount_minor') ?? 0,
          paymentStatus: r.readNullable<String>('payment_status') ?? 'UNPAID',
          dueDate: r.readNullable<int>('due_date'),
          createdAt: r.read<int>('created_at'),
          notes: r.readNullable<String>('notes'),
        );
        if (overdueOnly && !entity.isOverdue) continue;
        list.add(entity);
      }

      return Right(list);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CREDIT_INVOICES_LIST',
          messageAr: 'تعذر تحميل قائمة فواتير الآجل.',
          messageEn: 'Failed to list credit invoices: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<CustomerBranchCreditLimitEntity>>>
      getCustomerBranchCreditLimits({
    required AccessContext accessContext,
    required String companyId,
    required String customerId,
  }) async {
    final canView = accessContext.hasPermission(PermissionKeys.customersOperate) ||
        accessContext.hasPermission(PermissionKeys.customersManage) ||
        accessContext.hasPermission(PermissionKeys.posOperate);
    if (!accessContext.isActorActive || !canView) {
      return const Left(
        AuthorizationFailure(requiredPermission: PermissionKeys.customersOperate),
      );
    }
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final rows = await _db.customSelect(
        '''
        SELECT
          l.id, l.company_id, l.branch_id, b.name_ar AS branch_name_ar,
          l.customer_id, l.is_credit_allowed, l.credit_limit_minor,
          l.payment_terms_days, l.updated_at
        FROM customer_branch_credit_limits l
        INNER JOIN branches b ON b.company_id = l.company_id AND b.id = l.branch_id
        WHERE l.company_id = ? AND l.customer_id = ? AND b.deleted_at IS NULL
        ORDER BY b.name_ar ASC;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(customerId),
        ],
      ).get();

      return Right(
        rows
            .where((r) => accessContext.canAccessBranch(r.read<String>('branch_id')))
            .map(
              (r) => CustomerBranchCreditLimitEntity(
                id: r.read<String>('id'),
                companyId: r.read<String>('company_id'),
                branchId: r.read<String>('branch_id'),
                branchNameAr: r.read<String>('branch_name_ar'),
                customerId: r.read<String>('customer_id'),
                isCreditAllowed: r.read<int>('is_credit_allowed') == 1,
                creditLimitMinor: r.read<int>('credit_limit_minor'),
                paymentTermsDays: r.read<int>('payment_terms_days'),
                updatedAt: r.read<int>('updated_at'),
              ),
            )
            .toList(growable: false),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CUST_BRANCH_LIMITS_LOAD',
          messageAr: 'تعذر تحميل حدود الائتمان للعميل حسب الفروع.',
          messageEn: 'Failed to load customer branch credit limits: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, CustomerBranchCreditLimitEntity>>
      upsertCustomerBranchCreditLimit({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String customerId,
    required bool isCreditAllowed,
    required int creditLimitMinor,
    required int paymentTermsDays,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.customersManage,
    );
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }
    if (creditLimitMinor < 0 || paymentTermsDays <= 0 || paymentTermsDays > 3650) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_BRANCH_CREDIT_LIMIT',
          messageAr: 'حد الائتمان ومدة السداد يجب أن تكون قيماً موجبة صحيحة.',
          messageEn: 'Invalid credit limit or payment terms days.',
        ),
      );
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final existing = await _db.customSelect(
        '''
        SELECT id FROM customer_branch_credit_limits
        WHERE company_id = ? AND branch_id = ? AND customer_id = ?
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(branchId),
          Variable.withString(customerId),
        ],
      ).getSingleOrNull();

      final rowId = existing?.read<String>('id') ?? IdGenerator.newUuidV7();
      if (existing == null) {
        await _db.customStatement(
          '''
          INSERT INTO customer_branch_credit_limits (
            id, company_id, branch_id, customer_id,
            is_credit_allowed, credit_limit_minor, payment_terms_days,
            updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            rowId,
            companyId,
            branchId,
            customerId,
            isCreditAllowed ? 1 : 0,
            creditLimitMinor,
            paymentTermsDays,
            now,
          ],
        );
      } else {
        await _db.customStatement(
          '''
          UPDATE customer_branch_credit_limits
          SET is_credit_allowed = ?,
              credit_limit_minor = ?,
              payment_terms_days = ?,
              updated_at = ?
          WHERE company_id = ? AND id = ?;
          ''',
          [
            isCreditAllowed ? 1 : 0,
            creditLimitMinor,
            paymentTermsDays,
            now,
            companyId,
            rowId,
          ],
        );
      }

      final branchRow = await _db.customSelect(
        'SELECT name_ar FROM branches WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(branchId),
        ],
      ).getSingleOrNull();

      await _insertAuditLog(
        companyId: companyId,
        branchId: branchId,
        actorUserId: accessContext.actorUserId,
        action: 'CUSTOMER_BRANCH_CREDIT_LIMIT_UPDATED',
        entityType: 'customer_branch_credit_limits',
        entityId: rowId,
        detailsJson: jsonEncode({
          'customer_id': customerId,
          'branch_id': branchId,
          'is_credit_allowed': isCreditAllowed,
          'credit_limit_minor': creditLimitMinor,
          'payment_terms_days': paymentTermsDays,
        }),
        timestampMs: now,
      );

      return Right(
        CustomerBranchCreditLimitEntity(
          id: rowId,
          companyId: companyId,
          branchId: branchId,
          branchNameAr: branchRow?.read<String>('name_ar') ?? branchId,
          customerId: customerId,
          isCreditAllowed: isCreditAllowed,
          creditLimitMinor: creditLimitMinor,
          paymentTermsDays: paymentTermsDays,
          updatedAt: now,
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CUST_BRANCH_LIMIT_UPSERT',
          messageAr: 'تعذر حفظ حد الائتمان الخاص بالفرع.',
          messageEn: 'Failed to save customer branch credit limit: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, OwnerConsolidatedReceivablesSummaryEntity>>
      getConsolidatedReceivablesSummary({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
  }) async {
    final invoicesRes = await listCreditInvoices(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      openOnly: true,
    );
    return invoicesRes.map((invoices) {
      int totalOpenMinor = 0;
      int overdueCount = 0;
      int overdueMinor = 0;
      int dueTodayCount = 0;
      int dueTodayMinor = 0;

      final branchBuckets = <String, _MutableBranchReceivables>{};
      for (final inv in invoices) {
        totalOpenMinor += inv.remainingAmountMinor;
        final bucket = branchBuckets.putIfAbsent(
          inv.branchId,
          () => _MutableBranchReceivables(inv.branchId, inv.branchNameAr),
        );
        bucket.openCount += 1;
        bucket.remainingMinor += inv.remainingAmountMinor;
        if (inv.isOverdue) {
          overdueCount += 1;
          overdueMinor += inv.remainingAmountMinor;
          bucket.overdueCount += 1;
          bucket.overdueMinor += inv.remainingAmountMinor;
        } else if (inv.isDueToday) {
          dueTodayCount += 1;
          dueTodayMinor += inv.remainingAmountMinor;
          bucket.dueTodayCount += 1;
        }
      }

      return OwnerConsolidatedReceivablesSummaryEntity(
        totalOpenMinor: totalOpenMinor,
        openCreditInvoicesCount: invoices.length,
        overdueInvoicesCount: overdueCount,
        overdueAmountMinor: overdueMinor,
        dueTodayInvoicesCount: dueTodayCount,
        dueTodayAmountMinor: dueTodayMinor,
        byBranch: branchBuckets.values
            .map((b) => b.toEntity())
            .toList(growable: false),
      );
    });
  }

  Future<String?> _resolveDefaultBranchId(String companyId) async {
    final row = await _db.customSelect(
      'SELECT id FROM branches WHERE company_id = ? AND deleted_at IS NULL ORDER BY is_main_branch DESC, created_at ASC LIMIT 1;',
      variables: [Variable.withString(companyId)],
    ).getSingleOrNull();
    return row?.read<String>('id');
  }

  Future<int> _nextSequenceNumber({
    required String companyId,
    required String branchId,
    required String docType,
    required int timestampMs,
  }) async {
    final row = await _db.customSelect(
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
    ).getSingleOrNull();

    if (row == null) {
      await _db.customStatement(
        '''
        INSERT INTO branch_invoice_sequences (
          id, company_id, branch_id, doc_type, last_number, updated_at
        ) VALUES (?, ?, ?, ?, 1, ?);
        ''',
        [
          IdGenerator.newUuidV7(),
          companyId,
          branchId,
          docType,
          timestampMs,
        ],
      );
      return 1;
    }

    final next = row.read<int>('last_number') + 1;
    await _db.customStatement(
      '''
      UPDATE branch_invoice_sequences
      SET last_number = ?, updated_at = ?
      WHERE company_id = ? AND branch_id = ? AND doc_type = ?;
      ''',
      [next, timestampMs, companyId, branchId, docType],
    );
    return next;
  }

  Future<void> _enqueueOutbox({
    required String companyId,
    required String branchId,
    required String actorUserId,
    required String entityType,
    required String entityId,
    required String operationType,
    required String idempotencyKey,
    required Map<String, Object?> payload,
    required int timestampMs,
    int baseSyncVersion = 1,
  }) async {
    await _db.customStatement(
      '''
      INSERT INTO sync_outbox_operations (
        operation_id, idempotency_key, company_id, branch_id,
        source_device_id, actor_user_id, entity_type, entity_id,
        operation_type, base_sync_version, payload_json, status,
        client_created_at_ms, updated_at_ms
      ) VALUES (?, ?, ?, ?, 'LOCAL_DEVICE', ?, ?, ?, ?, ?, ?, 'PENDING', ?, ?)
      ON CONFLICT(company_id, idempotency_key) DO NOTHING;
      ''',
      [
        IdGenerator.newUuidV7(),
        idempotencyKey,
        companyId,
        branchId,
        actorUserId,
        entityType,
        entityId,
        operationType,
        baseSyncVersion,
        jsonEncode(payload),
        timestampMs,
        timestampMs,
      ],
    );
  }

  Future<void> _insertAuditLog({
    required String companyId,
    String? branchId,
    required String actorUserId,
    required String action,
    required String entityType,
    required String entityId,
    required String detailsJson,
    required int timestampMs,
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
        action,
        entityType,
        entityId,
        detailsJson,
        timestampMs,
      ],
    );
  }

  CustomerEntity _mapCustomer(QueryRow row) {
    return CustomerEntity(
      id: row.read<String>('id'),
      companyId: row.read<String>('company_id'),
      branchId: row.readNullable<String>('branch_id'),
      code: row.read<String>('code'),
      nameAr: row.read<String>('name_ar'),
      nameEn: row.readNullable<String>('name_en'),
      phone: row.readNullable<String>('phone'),
      email: row.readNullable<String>('email'),
      taxNumber: row.readNullable<String>('tax_number'),
      nationalAddress: row.readNullable<String>('national_address'),
      currencyCode: row.read<String>('currency_code'),
      creditLimitMinor: row.read<int>('credit_limit_minor'),
      openingBalanceMinor: row.read<int>('opening_balance_minor'),
      totalInvoicedMinor: row.read<int>('total_invoiced_minor'),
      totalReturnedMinor: row.read<int>('total_returned_minor'),
      totalPaidMinor: row.read<int>('total_paid_minor'),
      currentBalanceMinor: row.read<int>('current_balance_minor'),
        loyaltyPoints: row.read<int>('loyalty_points'),
      paymentTermsDays: row.read<int>('payment_terms_days'),
      notes: row.readNullable<String>('notes'),
      isActive: row.read<int>('is_active') == 1,
      createdAt: row.read<int>('created_at'),
      updatedAt: row.read<int>('updated_at'),
    );
  }

  CustomerReceiptEntity _mapReceipt(QueryRow row) {
    return CustomerReceiptEntity(
      id: row.read<String>('id'),
      companyId: row.read<String>('company_id'),
      branchId: row.read<String>('branch_id'),
      shiftId: row.readNullable<String>('shift_id'),
      customerId: row.read<String>('customer_id'),
      customerNameAr: row.readNullable<String>('customer_name_ar') ?? '',
      salesInvoiceId: row.readNullable<String>('sales_invoice_id'),
      salesInvoiceNumber: row.readNullable<String>('sales_invoice_number'),
      cashMovementId: row.readNullable<String>('cash_movement_id'),
      receiptNumber: row.read<String>('receipt_number'),
      amountMinor: row.read<int>('amount_minor'),
      currencyCode: row.read<String>('currency_code'),
      paymentMethod: row.read<String>('payment_method'),
      referenceNumber: row.readNullable<String>('reference_number'),
      recordedByUserId: row.read<String>('recorded_by_user_id'),
      idempotencyKey: row.read<String>('idempotency_key'),
      notes: row.readNullable<String>('notes'),
      isReversed: row.read<int>('is_reversed') == 1,
      reversedByUserId: row.readNullable<String>('reversed_by_user_id'),
      reversalReason: row.readNullable<String>('reversal_reason'),
      reversedAt: row.readNullable<int>('reversed_at'),
      createdAt: row.read<int>('created_at'),
    );
  }

  CustomerLedgerEntryEntity _mapLedgerEntry(QueryRow row) {
    return CustomerLedgerEntryEntity(
      id: row.read<String>('id'),
      companyId: row.read<String>('company_id'),
      branchId: row.read<String>('branch_id'),
      customerId: row.read<String>('customer_id'),
      entryType: row.read<String>('entry_type'),
      referenceType: row.read<String>('reference_type'),
      referenceId: row.read<String>('reference_id'),
      referenceNumber: row.read<String>('reference_number'),
      debitMinor: row.read<int>('debit_minor'),
      creditMinor: row.read<int>('credit_minor'),
      balanceBeforeMinor: row.read<int>('balance_before_minor'),
      balanceAfterMinor: row.read<int>('balance_after_minor'),
      currencyCode: row.read<String>('currency_code'),
      actorUserId: row.read<String>('actor_user_id'),
      idempotencyKey: row.read<String>('idempotency_key'),
      notes: row.readNullable<String>('notes'),
      createdAt: row.read<int>('created_at'),
    );
  }
}

class _MutableBranchReceivables {
  final String branchId;
  final String branchNameAr;
  int openCount = 0;
  int remainingMinor = 0;
  int overdueCount = 0;
  int overdueMinor = 0;
  int dueTodayCount = 0;

  _MutableBranchReceivables(this.branchId, this.branchNameAr);

  BranchReceivablesBreakdownEntity toEntity() =>
      BranchReceivablesBreakdownEntity(
        branchId: branchId,
        branchNameAr: branchNameAr,
        openInvoicesCount: openCount,
        remainingMinor: remainingMinor,
        overdueCount: overdueCount,
        overdueMinor: overdueMinor,
        dueTodayCount: dueTodayCount,
      );
}

