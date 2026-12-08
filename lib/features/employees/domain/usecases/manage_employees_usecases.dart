import 'package:fpdart/fpdart.dart';
import 'package:bizflow/features/employees/domain/services/commission_calculator.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/employees/domain/entities/employee_entities.dart';
import 'package:bizflow/features/employees/domain/repositories/i_employees_repository.dart';

class ManageEmployeesUseCases {
  final IEmployeesRepository _repository;

  const ManageEmployeesUseCases(this._repository);

  Future<Either<Failure, List<EmployeeEntity>>> listEmployees({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? searchQuery,
    bool includeInactive = false,
  }) {
    return _repository.listEmployees(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      searchQuery: searchQuery,
      includeInactive: includeInactive,
    );
  }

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
  }) {
    return _repository.createEmployee(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      code: code,
      fullNameAr: fullNameAr,
      fullNameEn: fullNameEn,
      phone: phone,
      nationalId: nationalId,
      jobTitleAr: jobTitleAr,
      departmentAr: departmentAr,
      employmentType: employmentType,
      baseSalaryMinor: baseSalaryMinor,
      currencyCode: currencyCode,
      hireDate: hireDate,
      notes: notes,
    );
  }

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
  }) {
    return _repository.updateEmployee(
      accessContext: accessContext,
      companyId: companyId,
      employeeId: employeeId,
      branchId: branchId,
      fullNameAr: fullNameAr,
      fullNameEn: fullNameEn,
      phone: phone,
      nationalId: nationalId,
      jobTitleAr: jobTitleAr,
      departmentAr: departmentAr,
      employmentType: employmentType,
      baseSalaryMinor: baseSalaryMinor,
      isActive: isActive,
      notes: notes,
    );
  }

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
  }) {
    return _repository.recordAttendance(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      employeeId: employeeId,
      attendanceDate: attendanceDate,
      status: status,
      checkInAt: checkInAt,
      checkOutAt: checkOutAt,
      workedMinutes: workedMinutes,
      overtimeMinutes: overtimeMinutes,
      notes: notes,
    );
  }

  Future<Either<Failure, List<EmployeeAttendanceEntity>>> listAttendance({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? employeeId,
    String? attendanceDate,
  }) {
    return _repository.listAttendance(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      employeeId: employeeId,
      attendanceDate: attendanceDate,
    );
  }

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
  }) {
    return _repository.recordEmployeeAdvance(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      shiftId: shiftId,
      employeeId: employeeId,
      amountMinor: amountMinor,
      currencyCode: currencyCode,
      paymentMethod: paymentMethod,
      idempotencyKey: idempotencyKey,
      notes: notes,
    );
  }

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
  }) {
    return _repository.disburseEmployeeSalary(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      shiftId: shiftId,
      employeeId: employeeId,
      periodMonth: periodMonth,
      grossSalaryMinor: grossSalaryMinor,
      advanceDeductedMinor: advanceDeductedMinor,
      otherDeductionsMinor: otherDeductionsMinor,
      bonusesMinor: bonusesMinor,
      currencyCode: currencyCode,
      paymentMethod: paymentMethod,
      idempotencyKey: idempotencyKey,
      notes: notes,
    );
  }

  Future<Either<Failure, List<EmployeeFinancialTransactionEntity>>>
      listEmployeeTransactions({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? employeeId,
  }) {
    return _repository.listEmployeeTransactions(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      employeeId: employeeId,
    );
  }

  Future<Either<Failure, EmployeeEntity>> setEmployeeCommissionRule({
    required AccessContext accessContext,
    required String companyId,
    required String employeeId,
    EmployeeCommissionRule rule = EmployeeCommissionRule.none,
    String? linkedUserId,
  }) {
    return _repository.setEmployeeCommissionRule(
      accessContext: accessContext,
      companyId: companyId,
      employeeId: employeeId,
      rule: rule,
      linkedUserId: linkedUserId,
    );
  }
}
