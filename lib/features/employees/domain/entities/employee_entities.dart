import 'package:bizflow/features/employees/domain/services/commission_calculator.dart';

/// Domain entities for Employees & HR (الموظفون والحضور والانصراف والسلفيات والرواتب).
/// Employees are independent from system `users` (no login account required).
class EmployeeEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String code;
  final String fullNameAr;
  final String? fullNameEn;
  final String? phone;
  final String? nationalId;
  final String jobTitleAr;
  final String? departmentAr;
  final String employmentType;
  final int baseSalaryMinor;
  final String currencyCode;
  final int hireDate;
  final int outstandingAdvancesMinor;
  final int totalAdvancesMinor;
  final int totalSalariesPaidMinor;

  /// Linked system user, so a sale rung up by that user earns this employee's
  /// commission. Null when the employee has no login account.
  final String? linkedUserId;
  final String commissionType;
  final int commissionRateBps;
  final int commissionFixedMinor;

  final bool isActive;
  final String? notes;
  final int createdAt;
  final int updatedAt;

  const EmployeeEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.code,
    required this.fullNameAr,
    this.fullNameEn,
    this.phone,
    this.nationalId,
    required this.jobTitleAr,
    this.departmentAr,
    this.employmentType = 'FULL_TIME',
    required this.baseSalaryMinor,
    this.currencyCode = 'SAR',
    required this.hireDate,
    this.outstandingAdvancesMinor = 0,
    this.totalAdvancesMinor = 0,
    this.totalSalariesPaidMinor = 0,
    this.linkedUserId,
    this.commissionType = 'NONE',
    this.commissionRateBps = 0,
    this.commissionFixedMinor = 0,
    this.isActive = true,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  /// The commission rule as the calculator understands it.
  EmployeeCommissionRule get commissionRule => EmployeeCommissionRule(
        type: EmployeeCommissionType.fromCode(commissionType),
        rateBps: commissionRateBps,
        fixedMinor: commissionFixedMinor,
      );

  /// Net payable salary after deducting outstanding advances.
  int get netPayableAfterAdvancesMinor {
    final net = baseSalaryMinor - outstandingAdvancesMinor;
    return net > 0 ? net : 0;
  }
}

class EmployeeAttendanceEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String employeeId;
  final String employeeNameAr;
  final String attendanceDate; // YYYY-MM-DD
  final String status; // PRESENT, ABSENT, LATE, LEAVE, HOLIDAY
  final int? checkInAt;
  final int? checkOutAt;
  final int workedMinutes;
  final int overtimeMinutes;
  final String recordedByUserId;
  final String? notes;
  final int createdAt;

  const EmployeeAttendanceEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.employeeId,
    this.employeeNameAr = '',
    required this.attendanceDate,
    required this.status,
    this.checkInAt,
    this.checkOutAt,
    this.workedMinutes = 480,
    this.overtimeMinutes = 0,
    required this.recordedByUserId,
    this.notes,
    required this.createdAt,
  });
}

class EmployeeFinancialTransactionEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String? shiftId;
  final String employeeId;
  final String employeeNameAr;
  final String? cashMovementId;
  final String transactionNumber;
  final String transactionType; // ADVANCE, SALARY_PAYOUT, BONUS, DEDUCTION
  final int amountMinor;
  final int grossSalaryMinor;
  final int advanceDeductedMinor;
  final int otherDeductionsMinor;
  final int bonusesMinor;
  final String currencyCode;
  final String paymentMethod;
  final String? periodMonth; // YYYY-MM
  final String idempotencyKey;
  final String recordedByUserId;
  final String? notes;
  final bool isReversed;
  final String? reversedByUserId;
  final String? reversalReason;
  final int? reversedAt;
  final int createdAt;

  const EmployeeFinancialTransactionEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    this.shiftId,
    required this.employeeId,
    this.employeeNameAr = '',
    this.cashMovementId,
    required this.transactionNumber,
    required this.transactionType,
    required this.amountMinor,
    this.grossSalaryMinor = 0,
    this.advanceDeductedMinor = 0,
    this.otherDeductionsMinor = 0,
    this.bonusesMinor = 0,
    this.currencyCode = 'SAR',
    this.paymentMethod = 'CASH',
    this.periodMonth,
    required this.idempotencyKey,
    required this.recordedByUserId,
    this.notes,
    this.isReversed = false,
    this.reversedByUserId,
    this.reversalReason,
    this.reversedAt,
    required this.createdAt,
  });
}

/// One row of the employee commission ledger: the commission an employee
/// earned on one sales invoice, stored when the sale is saved so payroll never
/// has to recompute history from rules that may have changed since.
class EmployeeCommissionEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String employeeId;
  final String invoiceId;
  final String invoiceNumber;
  final String commissionType;
  final int rateBps;
  final int fixedMinor;
  final int baseAmountMinor;
  final int itemCount;
  final int commissionMinor;
  final int computedAtEpochMs;

  const EmployeeCommissionEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.employeeId,
    required this.invoiceId,
    required this.invoiceNumber,
    required this.commissionType,
    required this.rateBps,
    required this.fixedMinor,
    required this.baseAmountMinor,
    required this.itemCount,
    required this.commissionMinor,
    required this.computedAtEpochMs,
  });

  EmployeeCommissionRule get rule => EmployeeCommissionRule(
        type: EmployeeCommissionType.fromCode(commissionType),
        rateBps: rateBps,
        fixedMinor: fixedMinor,
      );

  String get ruleDescription => CommissionCalculator.describe(rule);
}
