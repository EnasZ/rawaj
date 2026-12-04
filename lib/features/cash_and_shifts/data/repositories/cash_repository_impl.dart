import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/cash_and_shifts/domain/entities/cash_entities.dart';
import 'package:bizflow/features/cash_and_shifts/domain/repositories/i_cash_repository.dart';
import 'package:bizflow/features/pos_and_sales/domain/entities/pos_entities.dart';

class _CashTxException implements Exception {
  final Failure failure;
  const _CashTxException(this.failure);
}

class CashRepositoryImpl implements ICashRepository {
  final AppDatabase _db;

  const CashRepositoryImpl(this._db);

  // ===========================================================================
  // 1. EXPENSE CATEGORIES
  // ===========================================================================

  @override
  Future<Either<Failure, List<ExpenseCategoryEntity>>> getExpenseCategories({
    required AccessContext accessContext,
    required String companyId,
    bool activeOnly = false,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final where = StringBuffer('WHERE company_id = ? AND deleted_at IS NULL');
      if (activeOnly) {
        where.write(' AND is_active = 1');
      }

      final rows = await _db.customSelect(
        '''
        SELECT * FROM expense_categories
        $where
        ORDER BY is_system DESC, name_ar ASC;
        ''',
        variables: [Variable.withString(companyId)],
      ).get();

      return Right(rows.map(_mapExpenseCategoryRow).toList());
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_EXPENSE_CATEGORIES',
          messageAr: 'تعذر جلب تصنيفات المصروفات.',
          messageEn: 'Failed to load expense categories: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, ExpenseCategoryEntity>> createExpenseCategory({
    required AccessContext accessContext,
    required String companyId,
    required String code,
    required String nameAr,
    String? nameEn,
    String? description,
  }) async {
    final permCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.cashTreasuryManage,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final normalizedCode = code.trim().toUpperCase();
      final categoryId = IdGenerator.newUuidV7();
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        final dup = await _db.customSelect(
          'SELECT id FROM expense_categories WHERE company_id = ? AND code = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(normalizedCode),
          ],
        ).get();

        if (dup.isNotEmpty) {
          throw const _CashTxException(
            ConflictFailure(
              code: 'ERR_DUPLICATE_EXPENSE_CATEGORY_CODE',
              messageAr: 'رمز تصنيف المصروفات مسجل مسبقاً في هذه الشركة.',
              messageEn: 'Expense category code already exists in this company.',
            ),
          );
        }

        await _db.customStatement(
          '''
          INSERT INTO expense_categories (
            id, company_id, code, name_ar, name_en, description,
            is_system, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, 0, 1, ?, ?);
          ''',
          [
            categoryId,
            companyId,
            normalizedCode,
            nameAr.trim(),
            nameEn?.trim(),
            description?.trim(),
            now,
            now,
          ],
        );

        await _insertAuditLogInTx(
          companyId: companyId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'EXPENSE_CATEGORY_CREATED',
          entityType: 'EXPENSE_CATEGORY',
          entityId: categoryId,
          details: {
            'code': normalizedCode,
            'nameAr': nameAr.trim(),
          },
          timestamp: now,
        );
      });

      final created = await _db.customSelect(
        'SELECT * FROM expense_categories WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(categoryId),
        ],
      ).getSingle();

      return Right(_mapExpenseCategoryRow(created));
    } on _CashTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CREATE_EXPENSE_CATEGORY',
          messageAr: 'تعذر حفظ تصنيف المصروفات الجديد.',
          messageEn: 'Failed to create expense category: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, ExpenseCategoryEntity>> updateExpenseCategory({
    required AccessContext accessContext,
    required String companyId,
    required String categoryId,
    required String nameAr,
    String? nameEn,
    String? description,
    required bool isActive,
  }) async {
    final permCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.cashTreasuryManage,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        final existing = await _db.customSelect(
          'SELECT id FROM expense_categories WHERE company_id = ? AND id = ? AND deleted_at IS NULL LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(categoryId),
          ],
        ).get();

        if (existing.isEmpty) {
          throw const _CashTxException(
            ValidationFailure(
              code: 'ERR_EXPENSE_CATEGORY_NOT_FOUND',
              messageAr: 'تصنيف المصروفات المطلوب تعديله غير موجود.',
              messageEn: 'Expense category not found.',
            ),
          );
        }

        await _db.customStatement(
          '''
          UPDATE expense_categories
          SET name_ar = ?, name_en = ?, description = ?, is_active = ?,
              updated_at = ?, sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            nameAr.trim(),
            nameEn?.trim(),
            description?.trim(),
            isActive ? 1 : 0,
            now,
            companyId,
            categoryId,
          ],
        );

        await _insertAuditLogInTx(
          companyId: companyId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'EXPENSE_CATEGORY_UPDATED',
          entityType: 'EXPENSE_CATEGORY',
          entityId: categoryId,
          details: {
            'nameAr': nameAr.trim(),
            'isActive': isActive,
          },
          timestamp: now,
        );
      });

      final updated = await _db.customSelect(
        'SELECT * FROM expense_categories WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(categoryId),
        ],
      ).getSingle();

      return Right(_mapExpenseCategoryRow(updated));
    } on _CashTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_UPDATE_EXPENSE_CATEGORY',
          messageAr: 'تعذر تحديث تصنيف المصروفات.',
          messageEn: 'Failed to update expense category: $e',
        ),
      );
    }
  }

  // ===========================================================================
  // 2. CASH SESSIONS / SHIFTS (OPEN, CLOSE, DISCREPANCY REVIEW, SUMMARIES)
  // ===========================================================================

  @override
  Future<Either<Failure, CashShiftEntity>> openCashShift({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String cashierNameSnapshot,
    required String currencyCode,
    required int openingCashMinor,
    required String idempotencyKey,
    String? openingNotes,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.cashOperate,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      // 1. Fast Idempotency Check
      final existingRows = await _db.customSelect(
        'SELECT id FROM cash_shifts WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(idempotencyKey.trim()),
        ],
      ).get();

      if (existingRows.isNotEmpty) {
        return await _getShiftByIdInternal(
          accessContext: accessContext,
          companyId: companyId,
          shiftId: existingRows.first.read<String>('id'),
        );
      }

      final shiftId = IdGenerator.newUuidV7();
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        final txExisting = await _db.customSelect(
          'SELECT id FROM cash_shifts WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(idempotencyKey.trim()),
          ],
        ).get();
        if (txExisting.isNotEmpty) {
          return;
        }

        // Validate Branch belongs to companyId and is active
        final branchRows = await _db.customSelect(
          'SELECT invoice_prefix, is_active FROM branches WHERE company_id = ? AND id = ? AND deleted_at IS NULL LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
          ],
        ).get();

        if (branchRows.isEmpty || branchRows.first.read<int>('is_active') != 1) {
          throw const _CashTxException(
            ValidationFailure(
              code: 'ERR_INVALID_SHIFT_BRANCH',
              messageAr: 'الفرع المحدد لفتح الوردية غير موجود أو غير نشط.',
              messageEn: 'Selected branch is invalid or inactive.',
            ),
          );
        }

        // Prevent opening a second concurrent OPEN shift for the same cashier in the same branch
        final openShiftRows = await _db.customSelect(
          '''
          SELECT id, shift_number FROM cash_shifts
          WHERE company_id = ? AND branch_id = ? AND cashier_user_id = ? AND status = 'OPEN'
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
            Variable.withString(accessContext.actorUserId),
          ],
        ).get();

        if (openShiftRows.isNotEmpty) {
          final existingShiftNum =
              openShiftRows.first.read<String>('shift_number');
          throw _CashTxException(
            ConflictFailure(
              code: 'ERR_USER_ALREADY_HAS_OPEN_SHIFT',
              messageAr:
                  'يوجد لديك بالفعل وردية نقدية مفتوحة في هذا الفرع برقم ($existingShiftNum). يرجى إغلاقها أولاً.',
              messageEn:
                  'User already has an open cash shift ($existingShiftNum) in this branch.',
            ),
          );
        }

        final branchPrefix = branchRows.first.read<String>('invoice_prefix');
        final shiftNumber = await _nextCashDocNumberInTx(
          companyId: companyId,
          branchId: branchId,
          branchPrefix: branchPrefix,
          docTag: 'SHF',
        );

        await _db.customStatement(
          '''
          INSERT INTO cash_shifts (
            id, company_id, branch_id, shift_number,
            cashier_user_id, cashier_name_snapshot, status, currency_code,
            opening_cash_minor, expected_cash_minor,
            counted_cash_minor, discrepancy_minor, discrepancy_status,
            opening_notes, idempotency_key, opened_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, 'OPEN', ?, ?, ?, NULL, NULL, 'NONE', ?, ?, ?, ?);
          ''',
          [
            shiftId,
            companyId,
            branchId,
            shiftNumber,
            accessContext.actorUserId,
            cashierNameSnapshot,
            currencyCode,
            openingCashMinor,
            openingCashMinor,
            openingNotes,
            idempotencyKey.trim(),
            now,
            now,
          ],
        );

        // Record Opening Float in cash_movements ledger
        await _db.customStatement(
          '''
          INSERT INTO cash_movements (
            id, company_id, branch_id, shift_id, invoice_id,
            source_type, source_id, movement_type,
            amount_minor, currency_code, cashier_user_id, idempotency_key,
            notes, created_at
          ) VALUES (?, ?, ?, ?, NULL, 'SHIFT_OPENING', ?, 'OPENING_FLOAT_IN', ?, ?, ?, ?, ?, ?);
          ''',
          [
            IdGenerator.newUuidV7(),
            companyId,
            branchId,
            shiftId,
            shiftId,
            openingCashMinor,
            currencyCode,
            accessContext.actorUserId,
            'shift_open_float_${idempotencyKey.trim()}',
            openingNotes ?? 'رصيد افتتاح الوردية رقم $shiftNumber',
            now,
          ],
        );

        await _insertAuditLogInTx(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'CASH_SHIFT_OPENED',
          entityType: 'CASH_SHIFT',
          entityId: shiftId,
          details: {
            'shiftNumber': shiftNumber,
            'openingCashMinor': openingCashMinor,
            'currencyCode': currencyCode,
          },
          timestamp: now,
        );
      });

      return await _getShiftByIdInternal(
        accessContext: accessContext,
        companyId: companyId,
        shiftId: shiftId,
      );
    } on _CashTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_OPEN_CASH_SHIFT',
          messageAr: 'تعذر فتح الوردية النقدية.',
          messageEn: 'Failed to open cash shift: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, CashShiftEntity?>> getActiveShiftForBranch({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    String? cashierUserId,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    if (!accessContext.canAccessBranch(branchId)) {
      return const Left(BranchAccessDeniedFailure());
    }

    try {
      final vars = <Variable<Object>>[
        Variable.withString(companyId),
        Variable.withString(branchId),
      ];
      final where = StringBuffer(
        "WHERE cs.company_id = ? AND cs.branch_id = ? AND cs.status = 'OPEN'",
      );
      if (cashierUserId != null && cashierUserId.trim().isNotEmpty) {
        where.write(' AND cs.cashier_user_id = ?');
        vars.add(Variable.withString(cashierUserId.trim()));
      }

      final rows = await _db.customSelect(
        '''
        SELECT cs.*,
               b.name_ar AS branch_name_ar,
               (SELECT COUNT(*) FROM shift_notes sn
                WHERE sn.company_id = cs.company_id AND sn.shift_id = cs.id AND sn.is_deleted = 0) AS notes_count
        FROM cash_shifts cs
        INNER JOIN branches b ON b.company_id = cs.company_id AND b.id = cs.branch_id
        $where
        ORDER BY cs.opened_at DESC
        LIMIT 1;
        ''',
        variables: vars,
      ).get();

      if (rows.isEmpty) {
        return const Right(null);
      }

      return Right(_mapShiftRow(rows.first));
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_ACTIVE_SHIFT',
          messageAr: 'تعذر جلب بيانات الوردية النشطة.',
          messageEn: 'Failed to load active cash shift: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, CashShiftEntity>> closeCashShift({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
    required int countedCashMinor,
    required String closeIdempotencyKey,
    String? closingNotes,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        final shiftRows = await _db.customSelect(
          'SELECT * FROM cash_shifts WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(shiftId),
          ],
        ).get();

        if (shiftRows.isEmpty) {
          throw const _CashTxException(
            ValidationFailure(
              code: 'ERR_CASH_SHIFT_NOT_FOUND',
              messageAr: 'الوردية النقدية غير موجودة في هذه الشركة.',
              messageEn: 'Cash shift not found in this company.',
            ),
          );
        }

        final shift = shiftRows.first;
        final branchId = shift.read<String>('branch_id');

        final permCheck = AuthorizationGuard.checkBranchPermission(
          context: accessContext,
          targetCompanyId: companyId,
          targetBranchId: branchId,
          requiredPermission: PermissionKeys.cashOperate,
        );
        if (permCheck.isLeft()) {
          throw _CashTxException(permCheck.getLeft().toNullable()!);
        }

        final currentStatus =
            CashShiftStatus.fromCode(shift.read<String>('status'));
        final existingCloseKey =
            shift.readNullable<String>('close_idempotency_key');

        // Idempotent retry with the same closeIdempotencyKey
        if (currentStatus == CashShiftStatus.closed &&
            existingCloseKey == closeIdempotencyKey.trim()) {
          return;
        }

        // Prevent closing an already-closed shift with a different key
        if (currentStatus == CashShiftStatus.closed) {
          throw const _CashTxException(
            ConflictFailure(
              code: 'ERR_SHIFT_ALREADY_CLOSED',
              messageAr:
                  'تم إغلاق هذه الوردية النقدية مسبقاً ولا يمكن تعديلها أو إعادة إغلاقها.',
              messageEn:
                  'This cash shift is already closed and cannot be modified or closed again.',
            ),
          );
        }

        // Recompute exact expectedCashMinor from all cash_movements attached to this shift
        final sumRow = await _db.customSelect(
          '''
          SELECT COALESCE(SUM(amount_minor), 0) AS total_expected
          FROM cash_movements
          WHERE company_id = ? AND shift_id = ?;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(shiftId),
          ],
        ).getSingle();

        final expectedCashMinor = sumRow.read<int>('total_expected');
        final discrepancyMinor = countedCashMinor - expectedCashMinor;
        final discrepancyStatus = discrepancyMinor == 0
            ? DiscrepancyStatus.matched
            : (discrepancyMinor < 0
                ? DiscrepancyStatus.shortage
                : DiscrepancyStatus.overage);

        await _db.customStatement(
          '''
          UPDATE cash_shifts
          SET status = 'CLOSED',
              expected_cash_minor = ?,
              counted_cash_minor = ?,
              discrepancy_minor = ?,
              discrepancy_status = ?,
              closed_by_user_id = ?,
              closing_notes = ?,
              close_idempotency_key = ?,
              closed_at = ?,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            expectedCashMinor,
            countedCashMinor,
            discrepancyMinor,
            discrepancyStatus.code,
            accessContext.actorUserId,
            closingNotes,
            closeIdempotencyKey.trim(),
            now,
            now,
            companyId,
            shiftId,
          ],
        );

        await _insertAuditLogInTx(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'CASH_SHIFT_CLOSED',
          entityType: 'CASH_SHIFT',
          entityId: shiftId,
          details: {
            'shiftNumber': shift.read<String>('shift_number'),
            'openingCashMinor': shift.read<int>('opening_cash_minor'),
            'expectedCashMinor': expectedCashMinor,
            'countedCashMinor': countedCashMinor,
            'discrepancyMinor': discrepancyMinor,
            'discrepancyStatus': discrepancyStatus.code,
          },
          timestamp: now,
        );
      });

      return await _getShiftByIdInternal(
        accessContext: accessContext,
        companyId: companyId,
        shiftId: shiftId,
      );
    } on _CashTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CLOSE_CASH_SHIFT',
          messageAr: 'تعذر إغلاق الوردية النقدية.',
          messageEn: 'Failed to close cash shift: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, CashShiftEntity>> reviewShiftDiscrepancy({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
    required String reviewNote,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        final shiftRows = await _db.customSelect(
          'SELECT * FROM cash_shifts WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(shiftId),
          ],
        ).get();

        if (shiftRows.isEmpty) {
          throw const _CashTxException(
            ValidationFailure(
              code: 'ERR_CASH_SHIFT_NOT_FOUND',
              messageAr: 'الوردية المطلوبة غير موجودة.',
              messageEn: 'Cash shift not found.',
            ),
          );
        }

        final shift = shiftRows.first;
        final branchId = shift.read<String>('branch_id');

        final permCheck = AuthorizationGuard.checkBranchPermission(
          context: accessContext,
          targetCompanyId: companyId,
          targetBranchId: branchId,
          requiredPermission: PermissionKeys.cashTreasuryManage,
        );
        if (permCheck.isLeft()) {
          throw _CashTxException(permCheck.getLeft().toNullable()!);
        }

        if (shift.read<String>('status') != CashShiftStatus.closed.code) {
          throw const _CashTxException(
            ValidationFailure(
              code: 'ERR_CANNOT_REVIEW_OPEN_SHIFT',
              messageAr: 'لا يمكن مراجعة فروقات الجرد إلا بعد إغلاق الوردية.',
              messageEn: 'Can only review discrepancy on a closed shift.',
            ),
          );
        }

        await _db.customStatement(
          '''
          UPDATE cash_shifts
          SET discrepancy_status = 'REVIEWED',
              discrepancy_review_note = ?,
              reviewed_by_user_id = ?,
              reviewed_at = ?,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            reviewNote.trim(),
            accessContext.actorUserId,
            now,
            now,
            companyId,
            shiftId,
          ],
        );

        await _insertAuditLogInTx(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'CASH_SHIFT_DISCREPANCY_REVIEWED',
          entityType: 'CASH_SHIFT',
          entityId: shiftId,
          details: {
            'shiftNumber': shift.read<String>('shift_number'),
            'discrepancyMinor': shift.readNullable<int>('discrepancy_minor'),
            'reviewNote': reviewNote.trim(),
          },
          timestamp: now,
        );
      });

      return await _getShiftByIdInternal(
        accessContext: accessContext,
        companyId: companyId,
        shiftId: shiftId,
      );
    } on _CashTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_REVIEW_SHIFT_DISCREPANCY',
          messageAr: 'تعذر حفظ مراجعة فارق الصندوق.',
          messageEn: 'Failed to review shift discrepancy: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, EmployeeShiftSummaryEntity>> getShiftSummary({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
  }) async {
    final shiftRes = await _getShiftByIdInternal(
      accessContext: accessContext,
      companyId: companyId,
      shiftId: shiftId,
    );
    if (shiftRes.isLeft()) {
      return shiftRes.fold(Left.new, (_) => throw StateError('Unreachable'));
    }
    final shift = shiftRes.getRight().toNullable()!;

    final movRes = await getShiftCashMovements(
      accessContext: accessContext,
      companyId: companyId,
      branchId: shift.branchId,
      shiftId: shift.id,
      limit: 1000,
    );
    if (movRes.isLeft()) {
      return movRes.fold(Left.new, (_) => throw StateError('Unreachable'));
    }
    final movements = movRes.getRight().toNullable()!;

    final expRes = await getCashExpenses(
      accessContext: accessContext,
      companyId: companyId,
      branchId: shift.branchId,
      shiftId: shift.id,
      limit: 500,
    );
    if (expRes.isLeft()) {
      return expRes.fold(Left.new, (_) => throw StateError('Unreachable'));
    }
    final expenses = expRes.getRight().toNullable()!;

    int openingCash = 0;
    int cashSalesIn = 0;
    int cashReturnsOut = 0;
    int cashVoidsOut = 0;
    int depositsIn = 0;
    int withdrawalsOut = 0;
    int grossExpensesOut = 0;
    int reversedExpensesIn = 0;

    int salesMovementCount = 0;
    int returnAndVoidCount = 0;
    int treasuryMovementCount = 0;

    for (final m in movements) {
      switch (m.movementType) {
        case CashMovementType.openingFloatIn:
          openingCash += m.amountMinor;
        case CashMovementType.cashSaleIn:
          cashSalesIn += m.amountMinor;
          salesMovementCount++;
        case CashMovementType.cashReturnOut:
          cashReturnsOut += m.amountMinor.abs();
          returnAndVoidCount++;
        case CashMovementType.cashVoidOut:
          cashVoidsOut += m.amountMinor.abs();
          returnAndVoidCount++;
        case CashMovementType.cashDepositIn:
          depositsIn += m.amountMinor;
          treasuryMovementCount++;
        case CashMovementType.cashWithdrawalOut:
          withdrawalsOut += m.amountMinor.abs();
          treasuryMovementCount++;
        case CashMovementType.expenseOut:
          grossExpensesOut += m.amountMinor.abs();
        case CashMovementType.expenseReversalIn:
          reversedExpensesIn += m.amountMinor;
      }
    }

    final netExpensesOut = grossExpensesOut - reversedExpensesIn;
    final activeExpenseCount = expenses.where((e) => !e.isReversed).length;

    final notesRes = await getShiftNotes(
      accessContext: accessContext,
      companyId: companyId,
      shiftId: shift.id,
      includeDeleted: false,
    );
    final shiftNotes = notesRes.fold((_) => <ShiftNoteEntity>[], (r) => r);

    final canViewAudit = accessContext.isOwner ||
        accessContext.hasPermission(PermissionKeys.cashTreasuryManage) ||
        accessContext.hasPermission(PermissionKeys.branchManage);
    List<ShiftNoteAuditEntryEntity> noteAuditLogs = const [];
    if (canViewAudit) {
      final auditRes = await getShiftNoteAuditLogs(
        accessContext: accessContext,
        companyId: companyId,
        shiftId: shift.id,
      );
      noteAuditLogs =
          auditRes.fold((_) => <ShiftNoteAuditEntryEntity>[], (r) => r);
    }

    return Right(
      EmployeeShiftSummaryEntity(
        shift: shift,
        openingCashMinor: openingCash,
        cashSalesInMinor: cashSalesIn,
        cashReturnsOutMinor: cashReturnsOut,
        cashVoidsOutMinor: cashVoidsOut,
        depositsInMinor: depositsIn,
        withdrawalsOutMinor: withdrawalsOut,
        grossExpensesOutMinor: grossExpensesOut,
        reversedExpensesInMinor: reversedExpensesIn,
        netExpensesOutMinor: netExpensesOut,
        expectedCashMinor: shift.expectedCashMinor,
        countedCashMinor: shift.countedCashMinor,
        discrepancyMinor: shift.discrepancyMinor,
        salesMovementCount: salesMovementCount,
        returnAndVoidCount: returnAndVoidCount,
        activeExpenseCount: activeExpenseCount,
        treasuryMovementCount: treasuryMovementCount,
        movements: movements,
        expenses: expenses,
        shiftNotes: shiftNotes,
        shiftNoteAuditLogs: noteAuditLogs,
      ),
    );
  }

  @override
  Future<Either<Failure, List<CashShiftEntity>>> getShiftsHistory({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? cashierUserId,
    CashShiftStatus? status,
    bool discrepanciesOnly = false,
    int limit = 200,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final vars = <Variable<Object>>[Variable.withString(companyId)];
      final where = StringBuffer('WHERE cs.company_id = ?');

      if (branchId != null && branchId.isNotEmpty) {
        where.write(' AND cs.branch_id = ?');
        vars.add(Variable.withString(branchId));
      }
      if (cashierUserId != null && cashierUserId.isNotEmpty) {
        where.write(' AND cs.cashier_user_id = ?');
        vars.add(Variable.withString(cashierUserId));
      }
      if (status != null) {
        where.write(' AND cs.status = ?');
        vars.add(Variable.withString(status.code));
      }
      if (discrepanciesOnly) {
        where.write(
          " AND cs.status = 'CLOSED' AND COALESCE(cs.discrepancy_minor, 0) != 0",
        );
      }
      vars.add(Variable.withInt(limit));

      final rows = await _db.customSelect(
        '''
        SELECT cs.*,
               b.name_ar AS branch_name_ar,
               (SELECT COUNT(*) FROM shift_notes sn
                WHERE sn.company_id = cs.company_id AND sn.shift_id = cs.id AND sn.is_deleted = 0) AS notes_count
        FROM cash_shifts cs
        INNER JOIN branches b ON b.company_id = cs.company_id AND b.id = cs.branch_id
        $where
        ORDER BY cs.opened_at DESC, cs.rowid DESC
        LIMIT ?;
        ''',
        variables: vars,
      ).get();

      final list = <CashShiftEntity>[];
      for (final r in rows) {
        if (!accessContext.canAccessBranch(r.read<String>('branch_id'))) {
          continue;
        }
        list.add(_mapShiftRow(r));
      }
      return Right(list);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_SHIFTS_HISTORY',
          messageAr: 'تعذر جلب سجل الورديات النقدية.',
          messageEn: 'Failed to load shifts history: $e',
        ),
      );
    }
  }

  // ===========================================================================
  // 3. CASH EXPENSES & AUDITABLE REVERSALS
  // ===========================================================================

  @override
  Future<Either<Failure, CashExpenseEntity>> recordCashExpense({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String shiftId,
    required String categoryId,
    required int amountMinor,
    String? beneficiaryName,
    String? referenceNumber,
    required String idempotencyKey,
    String? notes,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.cashOperate,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      // 1. Fast Idempotency Check
      final existingRows = await _db.customSelect(
        'SELECT id FROM cash_expenses WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(idempotencyKey.trim()),
        ],
      ).get();

      if (existingRows.isNotEmpty) {
        return await _getExpenseByIdInternal(
          companyId: companyId,
          expenseId: existingRows.first.read<String>('id'),
        );
      }

      final expenseId = IdGenerator.newUuidV7();
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        final txExisting = await _db.customSelect(
          'SELECT id FROM cash_expenses WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(idempotencyKey.trim()),
          ],
        ).get();
        if (txExisting.isNotEmpty) {
          return;
        }

        // Verify Shift belongs to (companyId, branchId) and is OPEN
        final shiftRows = await _db.customSelect(
          'SELECT status, currency_code, shift_number FROM cash_shifts WHERE company_id = ? AND branch_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
            Variable.withString(shiftId),
          ],
        ).get();

        if (shiftRows.isEmpty) {
          throw const _CashTxException(
            ValidationFailure(
              code: 'ERR_EXPENSE_SHIFT_NOT_FOUND',
              messageAr: 'الوردية النقدية المحددة غير موجودة في هذا الفرع.',
              messageEn: 'Target cash shift not found in this branch.',
            ),
          );
        }

        final shift = shiftRows.first;
        if (shift.read<String>('status') != CashShiftStatus.open.code) {
          throw const _CashTxException(
            ConflictFailure(
              code: 'ERR_SHIFT_CLOSED_MODIFICATION_FORBIDDEN',
              messageAr:
                  'لا يمكن تسجيل مصروفات نقدية على وردية مغلقة. يجب استخدام وردية مفتوحة.',
              messageEn:
                  'Cannot record cash expenses against a closed shift.',
            ),
          );
        }
        final currencyCode = shift.read<String>('currency_code');

        // Verify Expense Category belongs to companyId and is active
        final catRows = await _db.customSelect(
          'SELECT name_ar, is_active FROM expense_categories WHERE company_id = ? AND id = ? AND deleted_at IS NULL LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(categoryId),
          ],
        ).get();

        if (catRows.isEmpty || catRows.first.read<int>('is_active') != 1) {
          throw const _CashTxException(
            ValidationFailure(
              code: 'ERR_INVALID_OR_INACTIVE_EXPENSE_CATEGORY',
              messageAr:
                  'تصنيف المصروفات المحدد غير موجود في هذه الشركة أو أنه معطل.',
              messageEn:
                  'Expense category does not belong to this company or is inactive.',
            ),
          );
        }
        final categoryNameArSnapshot = catRows.first.read<String>('name_ar');

        final branchRow = await _db.customSelect(
          'SELECT invoice_prefix FROM branches WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
          ],
        ).getSingle();
        final branchPrefix = branchRow.read<String>('invoice_prefix');

        final expenseNumber = await _nextCashDocNumberInTx(
          companyId: companyId,
          branchId: branchId,
          branchPrefix: branchPrefix,
          docTag: 'EXP',
        );

        await _db.customStatement(
          '''
          INSERT INTO cash_expenses (
            id, company_id, branch_id, shift_id, category_id,
            category_name_ar_snapshot, expense_number, amount_minor,
            currency_code, beneficiary_name, reference_number,
            recorded_by_user_id, idempotency_key, notes,
            is_reversed, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?);
          ''',
          [
            expenseId,
            companyId,
            branchId,
            shiftId,
            categoryId,
            categoryNameArSnapshot,
            expenseNumber,
            amountMinor,
            currencyCode,
            beneficiaryName,
            referenceNumber,
            accessContext.actorUserId,
            idempotencyKey.trim(),
            notes,
            now,
            now,
          ],
        );

        // Record Cash Outflow in cash_movements (-amountMinor)
        await _db.customStatement(
          '''
          INSERT INTO cash_movements (
            id, company_id, branch_id, shift_id, invoice_id,
            source_type, source_id, movement_type,
            amount_minor, currency_code, cashier_user_id, idempotency_key,
            notes, created_at
          ) VALUES (?, ?, ?, ?, NULL, 'CASH_EXPENSE', ?, 'EXPENSE_OUT', ?, ?, ?, ?, ?, ?);
          ''',
          [
            IdGenerator.newUuidV7(),
            companyId,
            branchId,
            shiftId,
            expenseId,
            -amountMinor,
            currencyCode,
            accessContext.actorUserId,
            'exp_cash_${idempotencyKey.trim()}',
            'مصروف نقدي رقم $expenseNumber ($categoryNameArSnapshot)',
            now,
          ],
        );

        // Decrement expected_cash_minor on the open shift
        await _db.customStatement(
          '''
          UPDATE cash_shifts
          SET expected_cash_minor = expected_cash_minor - ?,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ? AND status = 'OPEN';
          ''',
          [amountMinor, now, companyId, shiftId],
        );

        await _insertAuditLogInTx(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'CASH_EXPENSE_RECORDED',
          entityType: 'CASH_EXPENSE',
          entityId: expenseId,
          details: {
            'expenseNumber': expenseNumber,
            'shiftId': shiftId,
            'categoryId': categoryId,
            'categoryNameAr': categoryNameArSnapshot,
            'amountMinor': amountMinor,
            'beneficiaryName': beneficiaryName,
          },
          timestamp: now,
        );
      });

      return await _getExpenseByIdInternal(
        companyId: companyId,
        expenseId: expenseId,
      );
    } on _CashTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_RECORD_CASH_EXPENSE',
          messageAr: 'تعذر تسجيل المصروف النقدي.',
          messageEn: 'Failed to record cash expense: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, CashExpenseEntity>> reverseCashExpense({
    required AccessContext accessContext,
    required String companyId,
    required String expenseId,
    required String reversalReason,
    required String idempotencyKey,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        final expRows = await _db.customSelect(
          'SELECT * FROM cash_expenses WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(expenseId),
          ],
        ).get();

        if (expRows.isEmpty) {
          throw const _CashTxException(
            ValidationFailure(
              code: 'ERR_EXPENSE_NOT_FOUND',
              messageAr: 'سند المصروف النقدي المطلوب عكسه غير موجود.',
              messageEn: 'Cash expense not found.',
            ),
          );
        }

        final exp = expRows.first;
        final branchId = exp.read<String>('branch_id');
        final shiftId = exp.read<String>('shift_id');

        final permCheck = AuthorizationGuard.checkBranchPermission(
          context: accessContext,
          targetCompanyId: companyId,
          targetBranchId: branchId,
          requiredPermission: PermissionKeys.cashTreasuryManage,
        );
        if (permCheck.isLeft()) {
          throw _CashTxException(permCheck.getLeft().toNullable()!);
        }

        if (exp.read<int>('is_reversed') == 1) {
          return; // Idempotent if already reversed
        }

        // Verify shift is still OPEN (cannot alter closed shift figures!)
        final shiftRow = await _db.customSelect(
          'SELECT status FROM cash_shifts WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(shiftId),
          ],
        ).getSingle();

        if (shiftRow.read<String>('status') != CashShiftStatus.open.code) {
          throw const _CashTxException(
            ConflictFailure(
              code: 'ERR_SHIFT_CLOSED_MODIFICATION_FORBIDDEN',
              messageAr:
                  'لا يمكن عكس مصروف نقدي ينتمي إلى وردية مغلقة للحفاظ على سلامة إغلاق الصندوق.',
              messageEn:
                  'Cannot reverse a cash expense belonging to a closed shift.',
            ),
          );
        }

        final amountMinor = exp.read<int>('amount_minor');
        final currencyCode = exp.read<String>('currency_code');
        final expenseNumber = exp.read<String>('expense_number');

        await _db.customStatement(
          '''
          UPDATE cash_expenses
          SET is_reversed = 1,
              reversed_by_user_id = ?,
              reversal_reason = ?,
              reversed_at = ?,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            accessContext.actorUserId,
            reversalReason.trim(),
            now,
            now,
            companyId,
            expenseId,
          ],
        );

        // Insert compensating cash movement (+amountMinor)
        await _db.customStatement(
          '''
          INSERT INTO cash_movements (
            id, company_id, branch_id, shift_id, invoice_id,
            source_type, source_id, movement_type,
            amount_minor, currency_code, cashier_user_id,
            authorized_by_user_id, idempotency_key, notes, created_at
          ) VALUES (?, ?, ?, ?, NULL, 'CORRECTION_REVERSAL', ?, 'EXPENSE_REVERSAL_IN', ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            IdGenerator.newUuidV7(),
            companyId,
            branchId,
            shiftId,
            expenseId,
            amountMinor,
            currencyCode,
            accessContext.actorUserId,
            accessContext.actorUserId,
            'exp_rev_${idempotencyKey.trim()}',
            'عكس مصروف نقدي رقم $expenseNumber: ${reversalReason.trim()}',
            now,
          ],
        );

        // Restore expected_cash_minor on the open shift
        await _db.customStatement(
          '''
          UPDATE cash_shifts
          SET expected_cash_minor = expected_cash_minor + ?,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ? AND status = 'OPEN';
          ''',
          [amountMinor, now, companyId, shiftId],
        );

        await _insertAuditLogInTx(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'CASH_EXPENSE_REVERSED',
          entityType: 'CASH_EXPENSE',
          entityId: expenseId,
          details: {
            'expenseNumber': expenseNumber,
            'shiftId': shiftId,
            'reversedAmountMinor': amountMinor,
            'reversalReason': reversalReason.trim(),
          },
          timestamp: now,
        );
      });

      return await _getExpenseByIdInternal(
        companyId: companyId,
        expenseId: expenseId,
      );
    } on _CashTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_REVERSE_CASH_EXPENSE',
          messageAr: 'تعذر عكس المصروف النقدي.',
          messageEn: 'Failed to reverse cash expense: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<CashExpenseEntity>>> getCashExpenses({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? shiftId,
    String? categoryId,
    int limit = 200,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final vars = <Variable<Object>>[Variable.withString(companyId)];
      final where = StringBuffer('WHERE ce.company_id = ?');

      if (branchId != null && branchId.isNotEmpty) {
        where.write(' AND ce.branch_id = ?');
        vars.add(Variable.withString(branchId));
      }
      if (shiftId != null && shiftId.isNotEmpty) {
        where.write(' AND ce.shift_id = ?');
        vars.add(Variable.withString(shiftId));
      }
      if (categoryId != null && categoryId.isNotEmpty) {
        where.write(' AND ce.category_id = ?');
        vars.add(Variable.withString(categoryId));
      }
      vars.add(Variable.withInt(limit));

      final rows = await _db.customSelect(
        '''
        SELECT
          ce.*,
          b.name_ar AS branch_name_ar,
          cs.shift_number
        FROM cash_expenses ce
        INNER JOIN branches b ON b.company_id = ce.company_id AND b.id = ce.branch_id
        INNER JOIN cash_shifts cs ON cs.company_id = ce.company_id AND cs.id = ce.shift_id
        $where
        ORDER BY ce.created_at DESC, ce.rowid DESC
        LIMIT ?;
        ''',
        variables: vars,
      ).get();

      final list = <CashExpenseEntity>[];
      for (final r in rows) {
        if (!accessContext.canAccessBranch(r.read<String>('branch_id'))) {
          continue;
        }
        list.add(_mapExpenseRow(r));
      }
      return Right(list);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_CASH_EXPENSES',
          messageAr: 'تعذر جلب سجل المصروفات النقدية.',
          messageEn: 'Failed to load cash expenses: $e',
        ),
      );
    }
  }

  // ===========================================================================
  // 4. AUTHORIZED CASH WITHDRAWALS & DEPOSITS (TREASURY PAY-IN / PAY-OUT)
  // ===========================================================================

  @override
  Future<Either<Failure, CashMovementEntity>> recordTreasuryCashMovement({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String shiftId,
    required TreasuryMovementDirection direction,
    required int amountMinor,
    required String reasonNotes,
    required String idempotencyKey,
  }) async {
    // Requires `cash.treasury_manage` (Owner, Manager, Accountant — NOT Cashier)
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.cashTreasuryManage,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      // 1. Idempotency check
      final existingRows = await _db.customSelect(
        'SELECT * FROM cash_movements WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(idempotencyKey.trim()),
        ],
      ).get();

      if (existingRows.isNotEmpty) {
        return Right(_mapCashMovementRow(existingRows.first));
      }

      final movementId = IdGenerator.newUuidV7();
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        final txExisting = await _db.customSelect(
          'SELECT id FROM cash_movements WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(idempotencyKey.trim()),
          ],
        ).get();
        if (txExisting.isNotEmpty) {
          return;
        }

        // Verify Shift belongs to (companyId, branchId) and is OPEN
        final shiftRows = await _db.customSelect(
          'SELECT status, currency_code, shift_number, expected_cash_minor FROM cash_shifts WHERE company_id = ? AND branch_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
            Variable.withString(shiftId),
          ],
        ).get();

        if (shiftRows.isEmpty) {
          throw const _CashTxException(
            ValidationFailure(
              code: 'ERR_TREASURY_SHIFT_NOT_FOUND',
              messageAr: 'الوردية النقدية المحددة غير موجودة في هذا الفرع.',
              messageEn: 'Target cash shift not found in this branch.',
            ),
          );
        }

        final shift = shiftRows.first;
        if (shift.read<String>('status') != CashShiftStatus.open.code) {
          throw const _CashTxException(
            ConflictFailure(
              code: 'ERR_SHIFT_CLOSED_MODIFICATION_FORBIDDEN',
              messageAr:
                  'لا يمكن تسجيل إيداع أو سحب نقدي على وردية مغلقة.',
              messageEn:
                  'Cannot record cash deposit or withdrawal on a closed shift.',
            ),
          );
        }

        final currencyCode = shift.read<String>('currency_code');
        final signedAmountMinor =
            direction == TreasuryMovementDirection.depositIn
                ? amountMinor
                : -amountMinor;
        final movementType = direction == TreasuryMovementDirection.depositIn
            ? CashMovementType.cashDepositIn.code
            : CashMovementType.cashWithdrawalOut.code;
        final sourceType = direction == TreasuryMovementDirection.depositIn
            ? 'TREASURY_DEPOSIT'
            : 'TREASURY_WITHDRAWAL';

        await _db.customStatement(
          '''
          INSERT INTO cash_movements (
            id, company_id, branch_id, shift_id, invoice_id,
            source_type, source_id, movement_type,
            amount_minor, currency_code, cashier_user_id,
            authorized_by_user_id, idempotency_key, notes, created_at
          ) VALUES (?, ?, ?, ?, NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            movementId,
            companyId,
            branchId,
            shiftId,
            sourceType,
            shiftId,
            movementType,
            signedAmountMinor,
            currencyCode,
            accessContext.actorUserId,
            accessContext.actorUserId,
            idempotencyKey.trim(),
            reasonNotes.trim(),
            now,
          ],
        );

        await _db.customStatement(
          '''
          UPDATE cash_shifts
          SET expected_cash_minor = expected_cash_minor + ?,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ? AND status = 'OPEN';
          ''',
          [signedAmountMinor, now, companyId, shiftId],
        );

        await _insertAuditLogInTx(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: direction == TreasuryMovementDirection.depositIn
              ? 'CASH_TREASURY_DEPOSIT'
              : 'CASH_TREASURY_WITHDRAWAL',
          entityType: 'CASH_MOVEMENT',
          entityId: movementId,
          details: {
            'shiftId': shiftId,
            'shiftNumber': shift.read<String>('shift_number'),
            'direction': direction.code,
            'amountMinor': amountMinor,
            'signedAmountMinor': signedAmountMinor,
            'reasonNotes': reasonNotes.trim(),
          },
          timestamp: now,
        );
      });

      final created = await _db.customSelect(
        'SELECT * FROM cash_movements WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(movementId),
        ],
      ).getSingle();

      return Right(_mapCashMovementRow(created));
    } on _CashTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_RECORD_TREASURY_MOVEMENT',
          messageAr: 'تعذر تسجيل حركة الإيداع/السحب النقدي.',
          messageEn: 'Failed to record treasury cash movement: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<CashMovementEntity>>> getShiftCashMovements({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? shiftId,
    int limit = 300,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final vars = <Variable<Object>>[Variable.withString(companyId)];
      final where = StringBuffer('WHERE company_id = ?');

      if (branchId != null && branchId.isNotEmpty) {
        where.write(' AND branch_id = ?');
        vars.add(Variable.withString(branchId));
      }
      if (shiftId != null && shiftId.isNotEmpty) {
        where.write(' AND shift_id = ?');
        vars.add(Variable.withString(shiftId));
      }
      vars.add(Variable.withInt(limit));

      final rows = await _db.customSelect(
        '''
        SELECT * FROM cash_movements
        $where
        ORDER BY created_at DESC, rowid DESC
        LIMIT ?;
        ''',
        variables: vars,
      ).get();

      final list = <CashMovementEntity>[];
      for (final r in rows) {
        if (!accessContext.canAccessBranch(r.read<String>('branch_id'))) {
          continue;
        }
        list.add(_mapCashMovementRow(r));
      }
      return Right(list);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_SHIFT_CASH_MOVEMENTS',
          messageAr: 'تعذر جلب سجل حركات الصندوق.',
          messageEn: 'Failed to load shift cash movements: $e',
        ),
      );
    }
  }

  // ===========================================================================
  // 5. SHIFT NOTES & IMMUTABLE AUDIT HISTORY
  // ===========================================================================

  @override
  Future<Either<Failure, List<ShiftNoteEntity>>> getShiftNotes({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
    bool includeDeleted = false,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final shiftCheck = await _getShiftByIdInternal(
        accessContext: accessContext,
        companyId: companyId,
        shiftId: shiftId,
      );
      final shiftFailure = shiftCheck.getLeft().toNullable();
      if (shiftFailure != null) {
        return Left(shiftFailure);
      }

      final filter = includeDeleted ? '' : 'AND is_deleted = 0';
      final rows = await _db.customSelect(
        '''
        SELECT * FROM shift_notes
        WHERE company_id = ? AND shift_id = ? $filter
        ORDER BY created_at DESC;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(shiftId),
        ],
      ).get();

      return Right(rows.map(_mapShiftNoteRow).toList(growable: false));
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_SHIFT_NOTES',
          messageAr: 'تعذر تحميل ملاحظات الوردية.',
          messageEn: 'Failed to load shift notes: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<ShiftNoteAuditEntryEntity>>>
      getShiftNoteAuditLogs({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    final canAudit = accessContext.isOwner ||
        accessContext.hasPermission(PermissionKeys.cashTreasuryManage) ||
        accessContext.hasPermission(PermissionKeys.branchManage);
    if (!accessContext.isActorActive || !canAudit) {
      return const Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.cashTreasuryManage,
        ),
      );
    }

    try {
      final shiftCheck = await _getShiftByIdInternal(
        accessContext: accessContext,
        companyId: companyId,
        shiftId: shiftId,
      );
      final shiftFailure = shiftCheck.getLeft().toNullable();
      if (shiftFailure != null) {
        return Left(shiftFailure);
      }

      final rows = await _db.customSelect(
        '''
        SELECT * FROM shift_note_audit_logs
        WHERE company_id = ? AND shift_id = ?
        ORDER BY created_at DESC;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(shiftId),
        ],
      ).get();

      return Right(
        rows
            .map(
              (r) => ShiftNoteAuditEntryEntity(
                id: r.read<String>('id'),
                companyId: r.read<String>('company_id'),
                branchId: r.read<String>('branch_id'),
                shiftNoteId: r.read<String>('shift_note_id'),
                shiftId: r.read<String>('shift_id'),
                actionType: r.read<String>('action_type'),
                actorUserId: r.read<String>('actor_user_id'),
                actorNameSnapshot: r.read<String>('actor_name_snapshot'),
                previousText: r.readNullable<String>('previous_text'),
                newText: r.readNullable<String>('new_text'),
                createdAt: r.read<int>('created_at'),
              ),
            )
            .toList(growable: false),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_SHIFT_NOTE_AUDIT_LOGS',
          messageAr: 'تعذر تحميل سجل مراجعة ملاحظات الوردية.',
          messageEn: 'Failed to load shift note audit logs: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, ShiftNoteEntity>> addShiftNote({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
    required String authorNameSnapshot,
    required String noteText,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    if (noteText.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_EMPTY_SHIFT_NOTE',
          messageAr: 'يرجى كتابة نص الملاحظة.',
          messageEn: 'Shift note text cannot be empty.',
        ),
      );
    }

    try {
      final shiftRow = await _db.customSelect(
        'SELECT id, branch_id FROM cash_shifts WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(shiftId),
        ],
      ).getSingleOrNull();

      if (shiftRow == null) {
        return const Left(
          ValidationFailure(
            code: 'ERR_CASH_SHIFT_NOT_FOUND',
            messageAr: 'الوردية المطلوبة غير موجودة.',
            messageEn: 'Cash shift not found.',
          ),
        );
      }

      final branchId = shiftRow.read<String>('branch_id');
      final canOperate = accessContext.canAccessBranch(branchId) &&
          (accessContext.hasPermission(PermissionKeys.cashOperate) ||
              accessContext.hasPermission(PermissionKeys.cashTreasuryManage) ||
              accessContext.hasPermission(PermissionKeys.branchManage));
      if (!accessContext.isActorActive || !canOperate) {
        return const Left(
          AuthorizationFailure(requiredPermission: PermissionKeys.cashOperate),
        );
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      final noteId = IdGenerator.newUuidV7();
      final cleanText = noteText.trim();
      final cleanAuthor = authorNameSnapshot.trim().isEmpty
          ? 'موظف النظام'
          : authorNameSnapshot.trim();

      await _db.transaction(() async {
        await _db.customStatement(
          '''
          INSERT INTO shift_notes (
            id, company_id, branch_id, shift_id, author_user_id,
            author_name_snapshot, note_text, is_deleted,
            created_at, updated_at, sync_version, sync_status
          ) VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?, ?, 1, 'PENDING');
          ''',
          [
            noteId,
            companyId,
            branchId,
            shiftId,
            accessContext.actorUserId,
            cleanAuthor,
            cleanText,
            now,
            now,
          ],
        );

        await _db.customStatement(
          '''
          INSERT INTO shift_note_audit_logs (
            id, company_id, branch_id, shift_note_id, shift_id,
            action_type, actor_user_id, actor_name_snapshot,
            previous_text, new_text, created_at
          ) VALUES (?, ?, ?, ?, ?, 'CREATED', ?, ?, NULL, ?, ?);
          ''',
          [
            IdGenerator.newUuidV7(),
            companyId,
            branchId,
            noteId,
            shiftId,
            accessContext.actorUserId,
            cleanAuthor,
            cleanText,
            now,
          ],
        );

        await _insertAuditLogInTx(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'SHIFT_NOTE_CREATED',
          entityType: 'SHIFT_NOTE',
          entityId: noteId,
          details: {
            'shiftId': shiftId,
            'authorName': cleanAuthor,
          },
          timestamp: now,
        );
      });

      final created = await _db.customSelect(
        'SELECT * FROM shift_notes WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(noteId),
        ],
      ).getSingle();

      return Right(_mapShiftNoteRow(created));
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_ADD_SHIFT_NOTE',
          messageAr: 'تعذر حفظ ملاحظة الوردية.',
          messageEn: 'Failed to add shift note: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, ShiftNoteEntity>> updateShiftNote({
    required AccessContext accessContext,
    required String companyId,
    required String noteId,
    required String actorNameSnapshot,
    required String newNoteText,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    if (newNoteText.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_EMPTY_SHIFT_NOTE',
          messageAr: 'نص الملاحظة لا يمكن أن يكون فارغاً.',
          messageEn: 'Shift note text cannot be empty.',
        ),
      );
    }

    try {
      final noteRow = await _db.customSelect(
        '''
        SELECT sn.*, cs.status AS shift_status
        FROM shift_notes sn
        INNER JOIN cash_shifts cs ON cs.company_id = sn.company_id AND cs.id = sn.shift_id
        WHERE sn.company_id = ? AND sn.id = ? AND sn.is_deleted = 0
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(noteId),
        ],
      ).getSingleOrNull();

      if (noteRow == null) {
        return const Left(
          ValidationFailure(
            code: 'ERR_SHIFT_NOTE_NOT_FOUND',
            messageAr: 'ملاحظة الوردية غير موجودة.',
            messageEn: 'Shift note not found.',
          ),
        );
      }

      final branchId = noteRow.read<String>('branch_id');
      if (!accessContext.canAccessBranch(branchId)) {
        return const Left(BranchAccessDeniedFailure());
      }

      final isManager = accessContext.isOwner ||
          accessContext.hasPermission(PermissionKeys.cashTreasuryManage) ||
          accessContext.hasPermission(PermissionKeys.branchManage);
      final isAuthorOpenShift =
          noteRow.read<String>('author_user_id') == accessContext.actorUserId &&
              noteRow.read<String>('shift_status') == CashShiftStatus.open.code;

      if (!isManager && !isAuthorOpenShift) {
        return const Left(
          AuthorizationFailure(
            requiredPermission: PermissionKeys.cashTreasuryManage,
          ),
        );
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      final previousText = noteRow.read<String>('note_text');
      final cleanNew = newNoteText.trim();
      final shiftId = noteRow.read<String>('shift_id');
      final cleanActor = actorNameSnapshot.trim().isEmpty
          ? 'موظف النظام'
          : actorNameSnapshot.trim();

      await _db.transaction(() async {
        await _db.customStatement(
          '''
          UPDATE shift_notes
          SET note_text = ?,
              updated_at = ?,
              sync_version = sync_version + 1,
              sync_status = 'PENDING'
          WHERE company_id = ? AND id = ?;
          ''',
          [cleanNew, now, companyId, noteId],
        );

        await _db.customStatement(
          '''
          INSERT INTO shift_note_audit_logs (
            id, company_id, branch_id, shift_note_id, shift_id,
            action_type, actor_user_id, actor_name_snapshot,
            previous_text, new_text, created_at
          ) VALUES (?, ?, ?, ?, ?, 'EDITED', ?, ?, ?, ?, ?);
          ''',
          [
            IdGenerator.newUuidV7(),
            companyId,
            branchId,
            noteId,
            shiftId,
            accessContext.actorUserId,
            cleanActor,
            previousText,
            cleanNew,
            now,
          ],
        );

        await _insertAuditLogInTx(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'SHIFT_NOTE_EDITED',
          entityType: 'SHIFT_NOTE',
          entityId: noteId,
          details: {
            'shiftId': shiftId,
            'previousText': previousText,
            'newText': cleanNew,
          },
          timestamp: now,
        );
      });

      final updated = await _db.customSelect(
        'SELECT * FROM shift_notes WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(noteId),
        ],
      ).getSingle();

      return Right(_mapShiftNoteRow(updated));
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_UPDATE_SHIFT_NOTE',
          messageAr: 'تعذر تعديل ملاحظة الوردية.',
          messageEn: 'Failed to update shift note: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, Unit>> deleteShiftNote({
    required AccessContext accessContext,
    required String companyId,
    required String noteId,
    required String actorNameSnapshot,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final noteRow = await _db.customSelect(
        '''
        SELECT sn.*, cs.status AS shift_status
        FROM shift_notes sn
        INNER JOIN cash_shifts cs ON cs.company_id = sn.company_id AND cs.id = sn.shift_id
        WHERE sn.company_id = ? AND sn.id = ? AND sn.is_deleted = 0
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(noteId),
        ],
      ).getSingleOrNull();

      if (noteRow == null) {
        return const Left(
          ValidationFailure(
            code: 'ERR_SHIFT_NOTE_NOT_FOUND',
            messageAr: 'ملاحظة الوردية غير موجودة.',
            messageEn: 'Shift note not found.',
          ),
        );
      }

      final branchId = noteRow.read<String>('branch_id');
      if (!accessContext.canAccessBranch(branchId)) {
        return const Left(BranchAccessDeniedFailure());
      }

      final isManager = accessContext.isOwner ||
          accessContext.hasPermission(PermissionKeys.cashTreasuryManage) ||
          accessContext.hasPermission(PermissionKeys.branchManage);
      final isAuthorOpenShift =
          noteRow.read<String>('author_user_id') == accessContext.actorUserId &&
              noteRow.read<String>('shift_status') == CashShiftStatus.open.code;

      if (!isManager && !isAuthorOpenShift) {
        return const Left(
          AuthorizationFailure(
            requiredPermission: PermissionKeys.cashTreasuryManage,
          ),
        );
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      final previousText = noteRow.read<String>('note_text');
      final shiftId = noteRow.read<String>('shift_id');
      final cleanActor = actorNameSnapshot.trim().isEmpty
          ? 'موظف النظام'
          : actorNameSnapshot.trim();

      await _db.transaction(() async {
        await _db.customStatement(
          '''
          UPDATE shift_notes
          SET is_deleted = 1,
              deleted_by_user_id = ?,
              deleted_at = ?,
              updated_at = ?,
              sync_version = sync_version + 1,
              sync_status = 'PENDING'
          WHERE company_id = ? AND id = ?;
          ''',
          [accessContext.actorUserId, now, now, companyId, noteId],
        );

        await _db.customStatement(
          '''
          INSERT INTO shift_note_audit_logs (
            id, company_id, branch_id, shift_note_id, shift_id,
            action_type, actor_user_id, actor_name_snapshot,
            previous_text, new_text, created_at
          ) VALUES (?, ?, ?, ?, ?, 'DELETED', ?, ?, ?, NULL, ?);
          ''',
          [
            IdGenerator.newUuidV7(),
            companyId,
            branchId,
            noteId,
            shiftId,
            accessContext.actorUserId,
            cleanActor,
            previousText,
            now,
          ],
        );

        await _insertAuditLogInTx(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'SHIFT_NOTE_DELETED',
          entityType: 'SHIFT_NOTE',
          entityId: noteId,
          details: {
            'shiftId': shiftId,
            'deletedText': previousText,
          },
          timestamp: now,
        );
      });

      return const Right(unit);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_DELETE_SHIFT_NOTE',
          messageAr: 'تعذر حذف ملاحظة الوردية.',
          messageEn: 'Failed to delete shift note: $e',
        ),
      );
    }
  }

  // ===========================================================================
  // INTERNAL HELPERS & MAPPERS
  // ===========================================================================

  Future<Either<Failure, CashShiftEntity>> _getShiftByIdInternal({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
  }) async {
    final rows = await _db.customSelect(
      '''
      SELECT cs.*,
             b.name_ar AS branch_name_ar,
             (SELECT COUNT(*) FROM shift_notes sn
              WHERE sn.company_id = cs.company_id AND sn.shift_id = cs.id AND sn.is_deleted = 0) AS notes_count
      FROM cash_shifts cs
      INNER JOIN branches b ON b.company_id = cs.company_id AND b.id = cs.branch_id
      WHERE cs.company_id = ? AND cs.id = ?
      LIMIT 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(shiftId),
      ],
    ).get();

    if (rows.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_CASH_SHIFT_NOT_FOUND',
          messageAr: 'الوردية النقدية غير موجودة.',
          messageEn: 'Cash shift not found.',
        ),
      );
    }

    final r = rows.first;
    if (!accessContext.canAccessBranch(r.read<String>('branch_id'))) {
      return const Left(BranchAccessDeniedFailure());
    }

    return Right(_mapShiftRow(r));
  }

  Future<Either<Failure, CashExpenseEntity>> _getExpenseByIdInternal({
    required String companyId,
    required String expenseId,
  }) async {
    final rows = await _db.customSelect(
      '''
      SELECT
        ce.*,
        b.name_ar AS branch_name_ar,
        cs.shift_number
      FROM cash_expenses ce
      INNER JOIN branches b ON b.company_id = ce.company_id AND b.id = ce.branch_id
      INNER JOIN cash_shifts cs ON cs.company_id = ce.company_id AND cs.id = ce.shift_id
      WHERE ce.company_id = ? AND ce.id = ?
      LIMIT 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(expenseId),
      ],
    ).get();

    if (rows.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_CASH_EXPENSE_NOT_FOUND',
          messageAr: 'سند المصروف النقدي غير موجود.',
          messageEn: 'Cash expense not found.',
        ),
      );
    }

    return Right(_mapExpenseRow(rows.first));
  }

  Future<String> _nextCashDocNumberInTx({
    required String companyId,
    required String branchId,
    required String branchPrefix,
    required String docTag,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final docType = switch (docTag) {
      'SHF' => 'CASH_SHIFT',
      'EXP' => 'CASH_EXPENSE',
      _ => docTag,
    };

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

  ExpenseCategoryEntity _mapExpenseCategoryRow(QueryRow r) {
    return ExpenseCategoryEntity(
      id: r.read<String>('id'),
      companyId: r.read<String>('company_id'),
      code: r.read<String>('code'),
      nameAr: r.read<String>('name_ar'),
      nameEn: r.readNullable<String>('name_en'),
      description: r.readNullable<String>('description'),
      isSystem: r.read<int>('is_system') == 1,
      isActive: r.read<int>('is_active') == 1,
      createdAt: r.read<int>('created_at'),
    );
  }

  CashShiftEntity _mapShiftRow(QueryRow r) {
    return CashShiftEntity(
      id: r.read<String>('id'),
      companyId: r.read<String>('company_id'),
      branchId: r.read<String>('branch_id'),
      branchNameAr: r.read<String>('branch_name_ar'),
      shiftNumber: r.read<String>('shift_number'),
      cashierUserId: r.read<String>('cashier_user_id'),
      cashierNameSnapshot: r.read<String>('cashier_name_snapshot'),
      status: CashShiftStatus.fromCode(r.read<String>('status')),
      currencyCode: r.read<String>('currency_code'),
      openingCashMinor: r.read<int>('opening_cash_minor'),
      expectedCashMinor: r.read<int>('expected_cash_minor'),
      countedCashMinor: r.readNullable<int>('counted_cash_minor'),
      discrepancyMinor: r.readNullable<int>('discrepancy_minor'),
      discrepancyStatus:
          DiscrepancyStatus.fromCode(r.read<String>('discrepancy_status')),
      discrepancyReviewNote: r.readNullable<String>('discrepancy_review_note'),
      reviewedByUserId: r.readNullable<String>('reviewed_by_user_id'),
      reviewedAt: r.readNullable<int>('reviewed_at'),
      closedByUserId: r.readNullable<String>('closed_by_user_id'),
      closingNotes: r.readNullable<String>('closing_notes'),
      openingNotes: r.readNullable<String>('opening_notes'),
      idempotencyKey: r.read<String>('idempotency_key'),
      closeIdempotencyKey: r.readNullable<String>('close_idempotency_key'),
      openedAt: r.read<int>('opened_at'),
      closedAt: r.readNullable<int>('closed_at'),
      notesCount: r.readNullable<int>('notes_count') ?? 0,
    );
  }

  ShiftNoteEntity _mapShiftNoteRow(QueryRow r) {
    return ShiftNoteEntity(
      id: r.read<String>('id'),
      companyId: r.read<String>('company_id'),
      branchId: r.read<String>('branch_id'),
      shiftId: r.read<String>('shift_id'),
      authorUserId: r.read<String>('author_user_id'),
      authorNameSnapshot: r.read<String>('author_name_snapshot'),
      noteText: r.read<String>('note_text'),
      isDeleted: r.read<int>('is_deleted') == 1,
      deletedByUserId: r.readNullable<String>('deleted_by_user_id'),
      deletedAt: r.readNullable<int>('deleted_at'),
      createdAt: r.read<int>('created_at'),
      updatedAt: r.read<int>('updated_at'),
    );
  }

  CashExpenseEntity _mapExpenseRow(QueryRow r) {
    return CashExpenseEntity(
      id: r.read<String>('id'),
      companyId: r.read<String>('company_id'),
      branchId: r.read<String>('branch_id'),
      branchNameAr: r.read<String>('branch_name_ar'),
      shiftId: r.read<String>('shift_id'),
      shiftNumber: r.read<String>('shift_number'),
      categoryId: r.read<String>('category_id'),
      categoryNameArSnapshot: r.read<String>('category_name_ar_snapshot'),
      expenseNumber: r.read<String>('expense_number'),
      amountMinor: r.read<int>('amount_minor'),
      currencyCode: r.read<String>('currency_code'),
      beneficiaryName: r.readNullable<String>('beneficiary_name'),
      referenceNumber: r.readNullable<String>('reference_number'),
      recordedByUserId: r.read<String>('recorded_by_user_id'),
      idempotencyKey: r.read<String>('idempotency_key'),
      notes: r.readNullable<String>('notes'),
      isReversed: r.read<int>('is_reversed') == 1,
      reversedByUserId: r.readNullable<String>('reversed_by_user_id'),
      reversalReason: r.readNullable<String>('reversal_reason'),
      reversedAt: r.readNullable<int>('reversed_at'),
      createdAt: r.read<int>('created_at'),
    );
  }

  CashMovementEntity _mapCashMovementRow(QueryRow r) {
    return CashMovementEntity(
      id: r.read<String>('id'),
      companyId: r.read<String>('company_id'),
      branchId: r.read<String>('branch_id'),
      shiftId: r.readNullable<String>('shift_id'),
      invoiceId: r.readNullable<String>('invoice_id') ?? '',
      sourceType: r.read<String>('source_type'),
      sourceId: r.readNullable<String>('source_id'),
      movementType: CashMovementType.fromCode(r.read<String>('movement_type')),
      amountMinor: r.read<int>('amount_minor'),
      currencyCode: r.read<String>('currency_code'),
      cashierUserId: r.read<String>('cashier_user_id'),
      authorizedByUserId: r.readNullable<String>('authorized_by_user_id'),
      idempotencyKey: r.read<String>('idempotency_key'),
      notes: r.readNullable<String>('notes'),
      createdAt: r.read<int>('created_at'),
    );
  }

  Future<void> _insertAuditLogInTx({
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
