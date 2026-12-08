import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/employees/domain/entities/employee_entities.dart';
import 'package:bizflow/features/employees/domain/repositories/i_employees_repository.dart';
import 'package:bizflow/features/employees/domain/services/commission_calculator.dart';

class EmployeesRepositoryImpl implements IEmployeesRepository {
  final AppDatabase _db;

  const EmployeesRepositoryImpl(this._db);

  @override
  Future<Either<Failure, List<EmployeeEntity>>> listEmployees({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? searchQuery,
    bool includeInactive = false,
  }) async {
    final canView = accessContext.hasPermission(PermissionKeys.employeesManage) ||
        accessContext.hasPermission(PermissionKeys.employeesPayroll) ||
        accessContext.hasPermission(PermissionKeys.accountingViewReports);
    if (!accessContext.isActorActive || !canView) {
      return const Left(
        AuthorizationFailure(requiredPermission: PermissionKeys.employeesManage),
      );
    }
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final where = StringBuffer('company_id = ? AND deleted_at IS NULL');
      final vars = <Variable<Object>>[Variable.withString(companyId)];

      if (!includeInactive) {
        where.write(' AND is_active = 1');
      }
      if (branchId != null && branchId.trim().isNotEmpty) {
        where.write(' AND branch_id = ?');
        vars.add(Variable.withString(branchId));
      }
      if (searchQuery != null && searchQuery.trim().isNotEmpty) {
        final q = '%${searchQuery.trim()}%';
        where.write(
          ' AND (full_name_ar LIKE ? OR code LIKE ? OR job_title_ar LIKE ? OR IFNULL(phone, "") LIKE ?)',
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
        SELECT * FROM employees
        WHERE $where
        ORDER BY is_active DESC, full_name_ar ASC;
        ''',
        variables: vars,
      ).get();

      return Right(rows.map(_mapEmployee).toList(growable: false));
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_EMPLOYEE_LIST',
          messageAr: 'تعذر تحميل قائمة الموظفين.',
          messageEn: 'Failed to load employees: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, EmployeeEntity>> createEmployee({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String code,
    required String fullNameAr,
    String? fullNameEn,
    String? phone,
    String? nationalId,
    required String jobTitleAr,
    String? departmentAr,
    String employmentType = 'FULL_TIME',
    required int baseSalaryMinor,
    String currencyCode = 'SAR',
    int? hireDate,
    String? notes,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.employeesManage,
    );
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    final cleanCode = code.trim().toUpperCase();
    final cleanName = fullNameAr.trim();
    final cleanJob = jobTitleAr.trim();
    if (cleanCode.isEmpty || cleanName.isEmpty || cleanJob.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_EMPLOYEE_VALIDATION',
          messageAr: 'كود الموظف، الاسم بالعربية، والمسمى الوظيفي حقول إلزامية.',
          messageEn: 'Employee code, Arabic name, and job title are required.',
        ),
      );
    }
    if (baseSalaryMinor < 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_NEGATIVE_SALARY',
          messageAr: 'الراتب الأساسي لا يمكن أن يكون سالباً.',
          messageEn: 'Base salary cannot be negative.',
        ),
      );
    }

    try {
      return await _db.transaction(() async {
        final duplicate = await _db.customSelect(
          'SELECT id FROM employees WHERE company_id = ? AND code = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(cleanCode),
          ],
        ).getSingleOrNull();

        if (duplicate != null) {
          return const Left(
            ValidationFailure(
              code: 'ERR_DUPLICATE_EMPLOYEE_CODE',
              messageAr: 'كود الموظف مستخدم مسبقاً داخل نفس الشركة.',
              messageEn: 'Employee code already exists in this company.',
            ),
          );
        }

        final now = DateTime.now().millisecondsSinceEpoch;
        final empId = IdGenerator.newUuidV7();
        final resolvedHireDate = hireDate ?? now;

        await _db.customStatement(
          '''
          INSERT INTO employees (
            id, company_id, branch_id, code, full_name_ar, full_name_en,
            phone, national_id, job_title_ar, department_ar, employment_type,
            base_salary_minor, currency_code, hire_date,
            outstanding_advances_minor, total_advances_minor, total_salaries_paid_minor,
            linked_user_id, commission_type, commission_rate_bps, commission_fixed_minor,
            is_active, notes, created_at, updated_at, sync_version, sync_status
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 0, 0, NULL, 'NONE', 0, 0, 1, ?, ?, ?, 1, 'PENDING');
          ''',
          [
            empId,
            companyId,
            branchId,
            cleanCode,
            cleanName,
            fullNameEn?.trim(),
            phone?.trim(),
            nationalId?.trim(),
            cleanJob,
            departmentAr?.trim(),
            employmentType,
            baseSalaryMinor,
            currencyCode,
            resolvedHireDate,
            notes?.trim(),
            now,
            now,
          ],
        );

        await _enqueueOutbox(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          entityType: 'EMPLOYEE',
          entityId: empId,
          operationType: 'EMPLOYEE_UPSERT',
          idempotencyKey: 'outbox-emp-create-$empId',
          payload: {
            'id': empId,
            'company_id': companyId,
            'branch_id': branchId,
            'code': cleanCode,
            'full_name_ar': cleanName,
            'full_name_en': fullNameEn?.trim(),
            'phone': phone?.trim(),
            'national_id': nationalId?.trim(),
            'job_title_ar': cleanJob,
            'department_ar': departmentAr?.trim(),
            'employment_type': employmentType,
            'base_salary_minor': baseSalaryMinor,
            'currency_code': currencyCode,
            'hire_date': resolvedHireDate,
            'is_active': 1,
            'linked_user_id': null,
            'commission_type': 'NONE',
            'commission_rate_bps': 0,
            'commission_fixed_minor': 0,
          },
          timestampMs: now,
        );

        await _insertAuditLog(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'EMPLOYEE_CREATED',
          entityType: 'employees',
          entityId: empId,
          detailsJson: jsonEncode({
            'code': cleanCode,
            'full_name_ar': cleanName,
            'job_title_ar': cleanJob,
            'base_salary_minor': baseSalaryMinor,
          }),
          timestampMs: now,
        );

        final createdRow = await _db.customSelect(
          'SELECT * FROM employees WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(empId),
          ],
        ).getSingle();

        return Right(_mapEmployee(createdRow));
      });
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_EMPLOYEE_CREATE',
          messageAr: 'تعذر إنشاء ملف الموظف.',
          messageEn: 'Failed to create employee: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, EmployeeEntity>> updateEmployee({
    required AccessContext accessContext,
    required String companyId,
    required String employeeId,
    required String branchId,
    required String fullNameAr,
    String? fullNameEn,
    String? phone,
    String? nationalId,
    required String jobTitleAr,
    String? departmentAr,
    String employmentType = 'FULL_TIME',
    required int baseSalaryMinor,
    required bool isActive,
    String? notes,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.employeesManage,
    );
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    try {
      return await _db.transaction(() async {
        final existing = await _db.customSelect(
          'SELECT * FROM employees WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(employeeId),
          ],
        ).getSingleOrNull();

        if (existing == null) {
          return const Left(
            ValidationFailure(
              code: 'ERR_EMPLOYEE_NOT_FOUND',
              messageAr: 'الموظف غير موجود.',
              messageEn: 'Employee not found.',
            ),
          );
        }

        final now = DateTime.now().millisecondsSinceEpoch;
        final nextSyncVersion = existing.read<int>('sync_version') + 1;

        await _db.customStatement(
          '''
          UPDATE employees
          SET branch_id = ?,
              full_name_ar = ?,
              full_name_en = ?,
              phone = ?,
              national_id = ?,
              job_title_ar = ?,
              department_ar = ?,
              employment_type = ?,
              base_salary_minor = ?,
              is_active = ?,
              notes = ?,
              updated_at = ?,
              sync_version = ?,
              sync_status = 'PENDING'
          WHERE company_id = ? AND id = ?;
          ''',
          [
            branchId,
            fullNameAr.trim(),
            fullNameEn?.trim(),
            phone?.trim(),
            nationalId?.trim(),
            jobTitleAr.trim(),
            departmentAr?.trim(),
            employmentType,
            baseSalaryMinor,
            isActive ? 1 : 0,
            notes?.trim(),
            now,
            nextSyncVersion,
            companyId,
            employeeId,
          ],
        );

        final updated = await _db.customSelect(
          'SELECT * FROM employees WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(employeeId),
          ],
        ).getSingle();

        return Right(_mapEmployee(updated));
      });
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_EMPLOYEE_UPDATE',
          messageAr: 'تعذر تحديث بيانات الموظف.',
          messageEn: 'Failed to update employee: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, EmployeeAttendanceEntity>> recordAttendance({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String employeeId,
    required String attendanceDate,
    required String status,
    int? checkInAt,
    int? checkOutAt,
    int workedMinutes = 480,
    int overtimeMinutes = 0,
    String? notes,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.employeesManage,
    );
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    try {
      return await _db.transaction(() async {
        final now = DateTime.now().millisecondsSinceEpoch;
        final existing = await _db.customSelect(
          '''
          SELECT id, sync_version FROM employee_attendance
          WHERE company_id = ? AND employee_id = ? AND attendance_date = ?
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(employeeId),
            Variable.withString(attendanceDate.trim()),
          ],
        ).getSingleOrNull();

        late final String attId;
        late final int syncVer;

        if (existing == null) {
          attId = IdGenerator.newUuidV7();
          syncVer = 1;
          await _db.customStatement(
            '''
            INSERT INTO employee_attendance (
              id, company_id, branch_id, employee_id, attendance_date,
              status, check_in_at, check_out_at, worked_minutes, overtime_minutes,
              recorded_by_user_id, notes, created_at, updated_at, sync_version, sync_status
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 'PENDING');
            ''',
            [
              attId,
              companyId,
              branchId,
              employeeId,
              attendanceDate.trim(),
              status,
              checkInAt ?? now,
              checkOutAt,
              workedMinutes,
              overtimeMinutes,
              accessContext.actorUserId,
              notes?.trim(),
              now,
              now,
            ],
          );
        } else {
          attId = existing.read<String>('id');
          syncVer = existing.read<int>('sync_version') + 1;
          await _db.customStatement(
            '''
            UPDATE employee_attendance
            SET status = ?,
                check_in_at = COALESCE(?, check_in_at),
                check_out_at = COALESCE(?, check_out_at),
                worked_minutes = ?,
                overtime_minutes = ?,
                notes = ?,
                updated_at = ?,
                sync_version = ?,
                sync_status = 'PENDING'
            WHERE company_id = ? AND id = ?;
            ''',
            [
              status,
              checkInAt,
              checkOutAt,
              workedMinutes,
              overtimeMinutes,
              notes?.trim(),
              now,
              syncVer,
              companyId,
              attId,
            ],
          );
        }

        await _enqueueOutbox(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          entityType: 'EMPLOYEE_ATTENDANCE',
          entityId: attId,
          operationType: 'EMPLOYEE_ATTENDANCE',
          baseSyncVersion: syncVer,
          idempotencyKey: 'outbox-att-$attId-v$syncVer',
          payload: {
            'id': attId,
            'company_id': companyId,
            'branch_id': branchId,
            'employee_id': employeeId,
            'attendance_date': attendanceDate.trim(),
            'status': status,
            'worked_minutes': workedMinutes,
            'overtime_minutes': overtimeMinutes,
            'recorded_by_user_id': accessContext.actorUserId,
          },
          timestampMs: now,
        );

        final savedRow = await _db.customSelect(
          '''
          SELECT a.*, e.full_name_ar AS employee_name_ar
          FROM employee_attendance a
          INNER JOIN employees e ON e.company_id = a.company_id AND e.id = a.employee_id
          WHERE a.company_id = ? AND a.id = ?
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(attId),
          ],
        ).getSingle();

        return Right(_mapAttendance(savedRow));
      });
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_EMPLOYEE_ATTENDANCE',
          messageAr: 'تعذر تسجيل حضور الموظف.',
          messageEn: 'Failed to record employee attendance: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<EmployeeAttendanceEntity>>> listAttendance({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? employeeId,
    String? attendanceDate,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    try {
      final where = StringBuffer('a.company_id = ?');
      final vars = <Variable<Object>>[Variable.withString(companyId)];
      if (branchId != null && branchId.trim().isNotEmpty) {
        where.write(' AND a.branch_id = ?');
        vars.add(Variable.withString(branchId));
      }
      if (employeeId != null && employeeId.trim().isNotEmpty) {
        where.write(' AND a.employee_id = ?');
        vars.add(Variable.withString(employeeId));
      }
      if (attendanceDate != null && attendanceDate.trim().isNotEmpty) {
        where.write(' AND a.attendance_date = ?');
        vars.add(Variable.withString(attendanceDate.trim()));
      }

      final rows = await _db.customSelect(
        '''
        SELECT a.*, e.full_name_ar AS employee_name_ar
        FROM employee_attendance a
        INNER JOIN employees e ON e.company_id = a.company_id AND e.id = a.employee_id
        WHERE $where
        ORDER BY a.attendance_date DESC, a.created_at DESC;
        ''',
        variables: vars,
      ).get();

      return Right(rows.map(_mapAttendance).toList(growable: false));
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_LIST_ATTENDANCE',
          messageAr: 'تعذر تحميل سجل الحضور والانصراف.',
          messageEn: 'Failed to list attendance: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, EmployeeFinancialTransactionEntity>>
      recordEmployeeAdvance({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    String? shiftId,
    required String employeeId,
    required int amountMinor,
    String currencyCode = 'SAR',
    String paymentMethod = 'CASH',
    required String idempotencyKey,
    String? notes,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.employeesPayroll,
    );
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    if (amountMinor <= 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_ADVANCE_AMOUNT',
          messageAr: 'مبلغ السلفة يجب أن يكون أكبر من الصفر.',
          messageEn: 'Advance amount must be greater than zero.',
        ),
      );
    }

    try {
      return await _db.transaction(() async {
        // 1. Idempotency check
        final existing = await _db.customSelect(
          '''
          SELECT t.*, e.full_name_ar AS employee_name_ar
          FROM employee_financial_transactions t
          INNER JOIN employees e ON e.company_id = t.company_id AND e.id = t.employee_id
          WHERE t.company_id = ? AND t.idempotency_key = ?
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(idempotencyKey),
          ],
        ).getSingleOrNull();

        if (existing != null) {
          return Right(_mapTransaction(existing));
        }

        final empRow = await _db.customSelect(
          'SELECT * FROM employees WHERE company_id = ? AND id = ? AND deleted_at IS NULL LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(employeeId),
          ],
        ).getSingleOrNull();

        if (empRow == null || empRow.read<int>('is_active') != 1) {
          return const Left(
            ValidationFailure(
              code: 'ERR_EMPLOYEE_NOT_ACTIVE',
              messageAr: 'الموظف غير موجود أو غير نشط.',
              messageEn: 'Employee not found or inactive.',
            ),
          );
        }

        final now = DateTime.now().millisecondsSinceEpoch;
        final txId = IdGenerator.newUuidV7();
        final seq = await _nextSequenceNumber(
          companyId: companyId,
          branchId: branchId,
          docType: 'EMPLOYEE_ADVANCE',
          timestampMs: now,
        );
        final txNumber = 'ADV-$seq';

        String? resolvedShiftId = shiftId;
        String? cashMovementId;
        if (paymentMethod == 'CASH') {
          resolvedShiftId ??= await _findOpenShiftId(companyId, branchId);
          cashMovementId = IdGenerator.newUuidV7();
          await _db.customStatement(
            '''
            INSERT INTO cash_movements (
              id, company_id, branch_id, shift_id, invoice_id,
              source_type, source_id, movement_type, amount_minor,
              currency_code, cashier_user_id, authorized_by_user_id,
              idempotency_key, notes, created_at, sync_version, sync_status
            ) VALUES (?, ?, ?, ?, NULL, 'EMPLOYEE_ADVANCE', ?, 'EMPLOYEE_ADVANCE_OUT', ?, ?, ?, ?, ?, ?, ?, 1, 'PENDING');
            ''',
            [
              cashMovementId,
              companyId,
              branchId,
              resolvedShiftId,
              txId,
              -amountMinor,
              currencyCode,
              accessContext.actorUserId,
              accessContext.actorUserId,
              'cm-adv-$idempotencyKey',
              notes ?? 'سلفة موظف رقم $txNumber',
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
              [amountMinor, now, companyId, resolvedShiftId],
            );
          }
        }

        await _db.customStatement(
          '''
          INSERT INTO employee_financial_transactions (
            id, company_id, branch_id, shift_id, employee_id, cash_movement_id,
            transaction_number, transaction_type, amount_minor,
            gross_salary_minor, advance_deducted_minor, other_deductions_minor, bonuses_minor,
            currency_code, payment_method, period_month, idempotency_key,
            recorded_by_user_id, notes, is_reversed, created_at, updated_at,
            sync_version, sync_status
          ) VALUES (?, ?, ?, ?, ?, ?, ?, 'ADVANCE', ?, 0, 0, 0, 0, ?, ?, NULL, ?, ?, ?, 0, ?, ?, 1, 'PENDING');
          ''',
          [
            txId,
            companyId,
            branchId,
            resolvedShiftId,
            employeeId,
            cashMovementId,
            txNumber,
            amountMinor,
            currencyCode,
            paymentMethod,
            idempotencyKey,
            accessContext.actorUserId,
            notes?.trim(),
            now,
            now,
          ],
        );

        await _db.customStatement(
          '''
          UPDATE employees
          SET outstanding_advances_minor = outstanding_advances_minor + ?,
              total_advances_minor = total_advances_minor + ?,
              updated_at = ?,
              sync_version = sync_version + 1,
              sync_status = 'PENDING'
          WHERE company_id = ? AND id = ?;
          ''',
          [amountMinor, amountMinor, now, companyId, employeeId],
        );

        await _enqueueOutbox(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          entityType: 'EMPLOYEE_TRANSACTION',
          entityId: txId,
          operationType: 'EMPLOYEE_TRANSACTION',
          idempotencyKey: 'outbox-emptx-$idempotencyKey',
          payload: {
            'id': txId,
            'company_id': companyId,
            'branch_id': branchId,
            'shift_id': resolvedShiftId,
            'employee_id': employeeId,
            'transaction_number': txNumber,
            'transaction_type': 'ADVANCE',
            'amount_minor': amountMinor,
            'currency_code': currencyCode,
            'payment_method': paymentMethod,
            'idempotency_key': idempotencyKey,
            'recorded_by_user_id': accessContext.actorUserId,
            'created_at': now,
          },
          timestampMs: now,
        );

        await _insertAuditLog(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'EMPLOYEE_ADVANCE_RECORDED',
          entityType: 'employee_financial_transactions',
          entityId: txId,
          detailsJson: jsonEncode({
            'transaction_number': txNumber,
            'employee_id': employeeId,
            'amount_minor': amountMinor,
          }),
          timestampMs: now,
        );

        final savedRow = await _db.customSelect(
          '''
          SELECT t.*, e.full_name_ar AS employee_name_ar
          FROM employee_financial_transactions t
          INNER JOIN employees e ON e.company_id = t.company_id AND e.id = t.employee_id
          WHERE t.company_id = ? AND t.id = ?
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(txId),
          ],
        ).getSingle();

        return Right(_mapTransaction(savedRow));
      });
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_EMPLOYEE_ADVANCE',
          messageAr: 'تعذر تسجيل سلفة الموظف.',
          messageEn: 'Failed to record employee advance: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, EmployeeFinancialTransactionEntity>>
      disburseEmployeeSalary({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    String? shiftId,
    required String employeeId,
    required String periodMonth,
    int? grossSalaryMinor,
    int advanceDeductedMinor = 0,
    int otherDeductionsMinor = 0,
    int bonusesMinor = 0,
    String currencyCode = 'SAR',
    String paymentMethod = 'CASH',
    required String idempotencyKey,
    String? notes,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.employeesPayroll,
    );
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    try {
      return await _db.transaction(() async {
        // 1. Idempotency check
        final existing = await _db.customSelect(
          '''
          SELECT t.*, e.full_name_ar AS employee_name_ar
          FROM employee_financial_transactions t
          INNER JOIN employees e ON e.company_id = t.company_id AND e.id = t.employee_id
          WHERE t.company_id = ? AND t.idempotency_key = ?
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(idempotencyKey),
          ],
        ).getSingleOrNull();

        if (existing != null) {
          return Right(_mapTransaction(existing));
        }

        final empRow = await _db.customSelect(
          'SELECT * FROM employees WHERE company_id = ? AND id = ? AND deleted_at IS NULL LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(employeeId),
          ],
        ).getSingleOrNull();

        if (empRow == null || empRow.read<int>('is_active') != 1) {
          return const Left(
            ValidationFailure(
              code: 'ERR_EMPLOYEE_NOT_ACTIVE',
              messageAr: 'الموظف غير موجود أو غير نشط.',
              messageEn: 'Employee not found or inactive.',
            ),
          );
        }

        final baseSalary = empRow.read<int>('base_salary_minor');
        final outstandingAdv = empRow.read<int>('outstanding_advances_minor');
        final resolvedGross = grossSalaryMinor ?? baseSalary;

        if (advanceDeductedMinor < 0 || advanceDeductedMinor > outstandingAdv) {
          return Left(
            ValidationFailure(
              code: 'ERR_ADVANCE_DEDUCTION_EXCEEDS_OUTSTANDING',
              messageAr:
                  'مبلغ استقطاع السلفة يتجاوز رصيد السلف القائمة على الموظف (${(outstandingAdv / 100).toStringAsFixed(2)}).',
              messageEn:
                  'Advance deduction exceeds employee outstanding advances.',
            ),
          );
        }

        final netPayoutMinor = resolvedGross +
            bonusesMinor -
            advanceDeductedMinor -
            otherDeductionsMinor;
        if (netPayoutMinor < 0) {
          return const Left(
            ValidationFailure(
              code: 'ERR_NEGATIVE_SALARY_PAYOUT',
              messageAr: 'صافي الراتب المستحق للصرف لا يمكن أن يكون بالسالب.',
              messageEn: 'Net salary payout cannot be negative.',
            ),
          );
        }

        final now = DateTime.now().millisecondsSinceEpoch;
        final txId = IdGenerator.newUuidV7();
        final seq = await _nextSequenceNumber(
          companyId: companyId,
          branchId: branchId,
          docType: 'EMPLOYEE_SALARY',
          timestampMs: now,
        );
        final txNumber = 'SAL-$seq';

        String? resolvedShiftId = shiftId;
        String? cashMovementId;
        if (paymentMethod == 'CASH' && netPayoutMinor > 0) {
          resolvedShiftId ??= await _findOpenShiftId(companyId, branchId);
          cashMovementId = IdGenerator.newUuidV7();
          await _db.customStatement(
            '''
            INSERT INTO cash_movements (
              id, company_id, branch_id, shift_id, invoice_id,
              source_type, source_id, movement_type, amount_minor,
              currency_code, cashier_user_id, authorized_by_user_id,
              idempotency_key, notes, created_at, sync_version, sync_status
            ) VALUES (?, ?, ?, ?, NULL, 'EMPLOYEE_SALARY', ?, 'EMPLOYEE_SALARY_OUT', ?, ?, ?, ?, ?, ?, ?, 1, 'PENDING');
            ''',
            [
              cashMovementId,
              companyId,
              branchId,
              resolvedShiftId,
              txId,
              -netPayoutMinor,
              currencyCode,
              accessContext.actorUserId,
              accessContext.actorUserId,
              'cm-sal-$idempotencyKey',
              notes ?? 'صرف راتب شهر $periodMonth ($txNumber)',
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
              [netPayoutMinor, now, companyId, resolvedShiftId],
            );
          }
        }

        await _db.customStatement(
          '''
          INSERT INTO employee_financial_transactions (
            id, company_id, branch_id, shift_id, employee_id, cash_movement_id,
            transaction_number, transaction_type, amount_minor,
            gross_salary_minor, advance_deducted_minor, other_deductions_minor, bonuses_minor,
            currency_code, payment_method, period_month, idempotency_key,
            recorded_by_user_id, notes, is_reversed, created_at, updated_at,
            sync_version, sync_status
          ) VALUES (?, ?, ?, ?, ?, ?, ?, 'SALARY_PAYOUT', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, 1, 'PENDING');
          ''',
          [
            txId,
            companyId,
            branchId,
            resolvedShiftId,
            employeeId,
            cashMovementId,
            txNumber,
            netPayoutMinor,
            resolvedGross,
            advanceDeductedMinor,
            otherDeductionsMinor,
            bonusesMinor,
            currencyCode,
            paymentMethod,
            periodMonth.trim(),
            idempotencyKey,
            accessContext.actorUserId,
            notes?.trim(),
            now,
            now,
          ],
        );

        await _db.customStatement(
          '''
          UPDATE employees
          SET outstanding_advances_minor = outstanding_advances_minor - ?,
              total_salaries_paid_minor = total_salaries_paid_minor + ?,
              updated_at = ?,
              sync_version = sync_version + 1,
              sync_status = 'PENDING'
          WHERE company_id = ? AND id = ?;
          ''',
          [
            advanceDeductedMinor,
            netPayoutMinor,
            now,
            companyId,
            employeeId,
          ],
        );

        await _enqueueOutbox(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          entityType: 'EMPLOYEE_TRANSACTION',
          entityId: txId,
          operationType: 'EMPLOYEE_TRANSACTION',
          idempotencyKey: 'outbox-empsal-$idempotencyKey',
          payload: {
            'id': txId,
            'company_id': companyId,
            'branch_id': branchId,
            'shift_id': resolvedShiftId,
            'employee_id': employeeId,
            'transaction_number': txNumber,
            'transaction_type': 'SALARY_PAYOUT',
            'amount_minor': netPayoutMinor,
            'gross_salary_minor': resolvedGross,
            'advance_deducted_minor': advanceDeductedMinor,
            'other_deductions_minor': otherDeductionsMinor,
            'bonuses_minor': bonusesMinor,
            'period_month': periodMonth.trim(),
            'currency_code': currencyCode,
            'payment_method': paymentMethod,
            'idempotency_key': idempotencyKey,
            'recorded_by_user_id': accessContext.actorUserId,
            'created_at': now,
          },
          timestampMs: now,
        );

        await _insertAuditLog(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'EMPLOYEE_SALARY_DISBURSED',
          entityType: 'employee_financial_transactions',
          entityId: txId,
          detailsJson: jsonEncode({
            'transaction_number': txNumber,
            'employee_id': employeeId,
            'period_month': periodMonth,
            'gross_salary_minor': resolvedGross,
            'advance_deducted_minor': advanceDeductedMinor,
            'net_payout_minor': netPayoutMinor,
          }),
          timestampMs: now,
        );

        final savedRow = await _db.customSelect(
          '''
          SELECT t.*, e.full_name_ar AS employee_name_ar
          FROM employee_financial_transactions t
          INNER JOIN employees e ON e.company_id = t.company_id AND e.id = t.employee_id
          WHERE t.company_id = ? AND t.id = ?
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(txId),
          ],
        ).getSingle();

        return Right(_mapTransaction(savedRow));
      });
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_EMPLOYEE_SALARY',
          messageAr: 'تعذر صرف راتب الموظف.',
          messageEn: 'Failed to disburse employee salary: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<EmployeeFinancialTransactionEntity>>>
      listEmployeeTransactions({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? employeeId,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    try {
      final where = StringBuffer('t.company_id = ?');
      final vars = <Variable<Object>>[Variable.withString(companyId)];
      if (branchId != null && branchId.trim().isNotEmpty) {
        where.write(' AND t.branch_id = ?');
        vars.add(Variable.withString(branchId));
      }
      if (employeeId != null && employeeId.trim().isNotEmpty) {
        where.write(' AND t.employee_id = ?');
        vars.add(Variable.withString(employeeId));
      }

      final rows = await _db.customSelect(
        '''
        SELECT t.*, e.full_name_ar AS employee_name_ar
        FROM employee_financial_transactions t
        INNER JOIN employees e ON e.company_id = t.company_id AND e.id = t.employee_id
        WHERE $where
        ORDER BY t.created_at DESC;
        ''',
        variables: vars,
      ).get();

      return Right(rows.map(_mapTransaction).toList(growable: false));
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_LIST_EMP_TX',
          messageAr: 'تعذر تحميل الحركات المالية للموظفين.',
          messageEn: 'Failed to list employee financial transactions: $e',
        ),
      );
    }
  }

  Future<String?> _findOpenShiftId(String companyId, String branchId) async {
    final row = await _db.customSelect(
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
        [IdGenerator.newUuidV7(), companyId, branchId, docType, timestampMs],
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
    required String actionKey,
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
        actionKey,
        entityType,
        entityId,
        detailsJson,
        timestampMs,
      ],
    );
  }

  EmployeeEntity _mapEmployee(QueryRow row) {
    return EmployeeEntity(
      id: row.read<String>('id'),
      companyId: row.read<String>('company_id'),
      branchId: row.read<String>('branch_id'),
      linkedUserId: row.readNullable<String>('linked_user_id'),
      commissionType: row.read<String>('commission_type'),
      commissionRateBps: row.read<int>('commission_rate_bps'),
      commissionFixedMinor: row.read<int>('commission_fixed_minor'),
      code: row.read<String>('code'),
      fullNameAr: row.read<String>('full_name_ar'),
      fullNameEn: row.readNullable<String>('full_name_en'),
      phone: row.readNullable<String>('phone'),
      nationalId: row.readNullable<String>('national_id'),
      jobTitleAr: row.read<String>('job_title_ar'),
      departmentAr: row.readNullable<String>('department_ar'),
      employmentType: row.read<String>('employment_type'),
      baseSalaryMinor: row.read<int>('base_salary_minor'),
      currencyCode: row.read<String>('currency_code'),
      hireDate: row.read<int>('hire_date'),
      outstandingAdvancesMinor: row.read<int>('outstanding_advances_minor'),
      totalAdvancesMinor: row.read<int>('total_advances_minor'),
      totalSalariesPaidMinor: row.read<int>('total_salaries_paid_minor'),
      isActive: row.read<int>('is_active') == 1,
      notes: row.readNullable<String>('notes'),
      createdAt: row.read<int>('created_at'),
      updatedAt: row.read<int>('updated_at'),
    );
  }

  EmployeeAttendanceEntity _mapAttendance(QueryRow row) {
    return EmployeeAttendanceEntity(
      id: row.read<String>('id'),
      companyId: row.read<String>('company_id'),
      branchId: row.read<String>('branch_id'),
      employeeId: row.read<String>('employee_id'),
      employeeNameAr: row.readNullable<String>('employee_name_ar') ?? '',
      attendanceDate: row.read<String>('attendance_date'),
      status: row.read<String>('status'),
      checkInAt: row.readNullable<int>('check_in_at'),
      checkOutAt: row.readNullable<int>('check_out_at'),
      workedMinutes: row.read<int>('worked_minutes'),
      overtimeMinutes: row.read<int>('overtime_minutes'),
      recordedByUserId: row.read<String>('recorded_by_user_id'),
      notes: row.readNullable<String>('notes'),
      createdAt: row.read<int>('created_at'),
    );
  }

  EmployeeFinancialTransactionEntity _mapTransaction(QueryRow row) {
    return EmployeeFinancialTransactionEntity(
      id: row.read<String>('id'),
      companyId: row.read<String>('company_id'),
      branchId: row.read<String>('branch_id'),
      shiftId: row.readNullable<String>('shift_id'),
      employeeId: row.read<String>('employee_id'),
      employeeNameAr: row.readNullable<String>('employee_name_ar') ?? '',
      cashMovementId: row.readNullable<String>('cash_movement_id'),
      transactionNumber: row.read<String>('transaction_number'),
      transactionType: row.read<String>('transaction_type'),
      amountMinor: row.read<int>('amount_minor'),
      grossSalaryMinor: row.read<int>('gross_salary_minor'),
      advanceDeductedMinor: row.read<int>('advance_deducted_minor'),
      otherDeductionsMinor: row.read<int>('other_deductions_minor'),
      bonusesMinor: row.read<int>('bonuses_minor'),
      currencyCode: row.read<String>('currency_code'),
      paymentMethod: row.read<String>('payment_method'),
      periodMonth: row.readNullable<String>('period_month'),
      idempotencyKey: row.read<String>('idempotency_key'),
      recordedByUserId: row.read<String>('recorded_by_user_id'),
      notes: row.readNullable<String>('notes'),
      isReversed: row.read<int>('is_reversed') == 1,
      reversedByUserId: row.readNullable<String>('reversed_by_user_id'),
      reversalReason: row.readNullable<String>('reversal_reason'),
      reversedAt: row.readNullable<int>('reversed_at'),
      createdAt: row.read<int>('created_at'),
    );
  }

  @override
  Future<Either<Failure, EmployeeEntity>> setEmployeeCommissionRule({
    required AccessContext accessContext,
    required String companyId,
    required String employeeId,
    EmployeeCommissionRule rule = EmployeeCommissionRule.none,
    String? linkedUserId,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.employeesManage,
      );
      final invalid = rule.validate();
      if (invalid != null) {
        return Left(ValidationFailure(
          code: 'ERR_EMPLOYEE_COMMISSION_RULE_INVALID',
          messageAr: invalid,
          messageEn: invalid,
        ));
      }
      final linked = linkedUserId?.trim();
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.customStatement(
        '''
        UPDATE employees
        SET linked_user_id = ?, commission_type = ?, commission_rate_bps = ?,
            commission_fixed_minor = ?, updated_at = ?,
            sync_version = sync_version + 1, sync_status = 'LOCAL_ONLY'
        WHERE company_id = ? AND id = ? AND deleted_at IS NULL;
        ''',
        [
          (linked == null || linked.isEmpty) ? null : linked,
          rule.type.code,
          rule.rateBps,
          rule.fixedMinor,
          now,
          companyId,
          employeeId,
        ],
      );
      final rows = await _db.customSelect(
        'SELECT * FROM employees WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(employeeId),
        ],
      ).get();
      if (rows.isEmpty) {
        return const Left(DatabaseFailure(
          code: 'ERR_EMPLOYEE_NOT_FOUND',
          messageAr: 'الموظف غير موجود.',
          messageEn: 'Employee not found.',
        ));
      }
      return Right(_mapEmployee(rows.first));
    } catch (e) {
      return Left(DatabaseFailure(
        code: 'ERR_EMPLOYEE_COMMISSION_RULE_SET',
        messageAr: 'تعذر حفظ قاعدة العمولة: $e',
        messageEn: 'Failed to save the commission rule: $e',
      ));
    }
  }

  @override
  Future<Either<Failure, List<EmployeeCommissionEntity>>>
      listEmployeeCommissions({
    required AccessContext accessContext,
    required String companyId,
    String? employeeId,
    int? fromEpochMs,
    int? toEpochMs,
  }) async {
    try {
      final canView =
          accessContext.hasPermission(PermissionKeys.employeesManage) ||
              accessContext.hasPermission(PermissionKeys.employeesPayroll) ||
              accessContext.hasPermission(PermissionKeys.accountingViewReports);
      if (!canView) {
        return Left(AuthorizationFailure(
          requiredPermission: PermissionKeys.employeesManage,
        ));
      }
      final rows = await _db.customSelect(
        '''
        SELECT * FROM employee_commissions
        WHERE company_id = ?
          AND (? IS NULL OR employee_id = ?)
          AND (? IS NULL OR computed_at >= ?)
          AND (? IS NULL OR computed_at <= ?)
        ORDER BY computed_at DESC, created_at DESC
        LIMIT 500;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable<String>(employeeId),
          Variable<String>(employeeId),
          Variable<int>(fromEpochMs),
          Variable<int>(fromEpochMs),
          Variable<int>(toEpochMs),
          Variable<int>(toEpochMs),
        ],
      ).get();
      return Right(rows
          .map((r) => EmployeeCommissionEntity(
                id: r.read<String>('id'),
                companyId: r.read<String>('company_id'),
                branchId: r.read<String>('branch_id'),
                employeeId: r.read<String>('employee_id'),
                invoiceId: r.read<String>('invoice_id'),
                invoiceNumber: r.read<String>('invoice_number'),
                commissionType: r.read<String>('commission_type'),
                rateBps: r.read<int>('rate_bps'),
                fixedMinor: r.read<int>('fixed_minor'),
                baseAmountMinor: r.read<int>('base_amount_minor'),
                itemCount: r.read<int>('item_count'),
                commissionMinor: r.read<int>('commission_minor'),
                computedAtEpochMs: r.read<int>('computed_at'),
              ))
          .toList(growable: false));
    } catch (e) {
      return Left(DatabaseFailure(
        code: 'ERR_EMPLOYEE_COMMISSIONS_LIST',
        messageAr: 'تعذر تحميل سجل العمولات: $e',
        messageEn: 'Failed to load the commission ledger: $e',
      ));
    }
  }

  @override
  Future<Either<Failure, int>> totalEmployeeCommissions({
    required AccessContext accessContext,
    required String companyId,
    String? employeeId,
    int? fromEpochMs,
    int? toEpochMs,
  }) async {
    final listed = await listEmployeeCommissions(
      accessContext: accessContext,
      companyId: companyId,
      employeeId: employeeId,
      fromEpochMs: fromEpochMs,
      toEpochMs: toEpochMs,
    );
    return listed.fold(
      (failure) => Left(failure),
      (rows) => Right(CommissionCalculator.total(
        rows.map((row) => row.commissionMinor),
      )),
    );
  }
}
