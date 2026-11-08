import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/employees/domain/entities/employee_entities.dart';

abstract interface class IEmployeesRepository {
  Future<Either<Failure, List<EmployeeEntity>>> listEmployees({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? searchQuery,
    bool includeInactive = false,
  });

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
  });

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
  });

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
  });

  Future<Either<Failure, List<EmployeeAttendanceEntity>>> listAttendance({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? employeeId,
    String? attendanceDate,
  });

  /// Records an Employee Advance (`سلفة موظف` — `ADVANCE`) atomically:
  /// 1. Validates idempotency key.
  /// 2. Records cash outflow (`EMPLOYEE_ADVANCE_OUT`) in `cash_movements` and decrements open `cash_shifts.expected_cash_minor`.
  /// 3. Increments `employees.outstanding_advances_minor` and `employees.total_advances_minor`.
  /// 4. Persists `employee_financial_transactions`.
  Future<Either<Failure, EmployeeFinancialTransactionEntity>> recordEmployeeAdvance({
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
  });

  /// Disburses an Employee Salary Payout (`صرف راتب` — `SALARY_PAYOUT`) atomically:
  /// 1. Validates idempotency key and ensures `advanceDeductedMinor <= employee.outstandingAdvancesMinor`.
  /// 2. Computes net cash payout `amountMinor = grossSalaryMinor + bonusesMinor - advanceDeductedMinor - otherDeductionsMinor`.
  /// 3. Records cash outflow (`EMPLOYEE_SALARY_OUT`) in `cash_movements` and decrements open `cash_shifts.expected_cash_minor`.
  /// 4. Decrements `employees.outstanding_advances_minor` by `advanceDeductedMinor` and increments `employees.total_salaries_paid_minor` by `amountMinor`.
  /// 5. Persists `employee_financial_transactions`.
  Future<Either<Failure, EmployeeFinancialTransactionEntity>> disburseEmployeeSalary({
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
  });

  Future<Either<Failure, List<EmployeeFinancialTransactionEntity>>>
      listEmployeeTransactions({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? employeeId,
  });
}
