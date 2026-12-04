import 'package:bizflow/features/pos_and_sales/domain/entities/pos_entities.dart';

/// Lifecycle status of a Cash Session / Shift.
enum CashShiftStatus {
  open('OPEN'),
  closed('CLOSED');

  final String code;
  const CashShiftStatus(this.code);

  static CashShiftStatus fromCode(String raw) {
    return CashShiftStatus.values.firstWhere(
      (e) => e.code == raw,
      orElse: () => CashShiftStatus.open,
    );
  }

  String labelAr() => this == CashShiftStatus.open ? 'مفتوحة (نشطة)' : 'مغلقة';
}

/// Discrepancy classification when comparing actual counted cash against expected cash.
enum DiscrepancyStatus {
  none('NONE'),
  matched('MATCHED'),
  shortage('SHORTAGE'),
  overage('OVERAGE'),
  reviewed('REVIEWED');

  final String code;
  const DiscrepancyStatus(this.code);

  static DiscrepancyStatus fromCode(String raw) {
    return DiscrepancyStatus.values.firstWhere(
      (e) => e.code == raw,
      orElse: () => DiscrepancyStatus.none,
    );
  }

  String labelAr() {
    switch (this) {
      case DiscrepancyStatus.none:
        return 'لم يتم الجرد بعد';
      case DiscrepancyStatus.matched:
        return 'مطابق تماماً';
      case DiscrepancyStatus.shortage:
        return 'عجز في الصندوق (Shortage)';
      case DiscrepancyStatus.overage:
        return 'فائض في الصندوق (Overage)';
      case DiscrepancyStatus.reviewed:
        return 'تمت مراجعة واعتماد الفارق';
    }
  }
}

/// Direction of an authorized treasury drawer movement (Deposit In vs Withdrawal Out).
enum TreasuryMovementDirection {
  depositIn('DEPOSIT_IN'),
  withdrawalOut('WITHDRAWAL_OUT');

  final String code;
  const TreasuryMovementDirection(this.code);

  String labelAr() => this == TreasuryMovementDirection.depositIn
      ? 'إيداع نقدي بالصندوق (Pay-In)'
      : 'سحب نقدي من الصندوق (Pay-Out / توريد للخزينة)';
}

/// Expense Category Entity (`expense_categories` table).
class ExpenseCategoryEntity {
  final String id;
  final String companyId;
  final String code;
  final String nameAr;
  final String? nameEn;
  final String? description;
  final bool isSystem;
  final bool isActive;
  final int createdAt;

  const ExpenseCategoryEntity({
    required this.id,
    required this.companyId,
    required this.code,
    required this.nameAr,
    this.nameEn,
    this.description,
    required this.isSystem,
    required this.isActive,
    required this.createdAt,
  });
}

/// Cash Expense Entity (`cash_expenses` table).
class CashExpenseEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String branchNameAr;
  final String shiftId;
  final String shiftNumber;
  final String categoryId;
  final String categoryNameArSnapshot;
  final String expenseNumber;
  final int amountMinor;
  final String currencyCode;
  final String? beneficiaryName;
  final String? referenceNumber;
  final String recordedByUserId;
  final String idempotencyKey;
  final String? notes;
  final bool isReversed;
  final String? reversedByUserId;
  final String? reversalReason;
  final int? reversedAt;
  final int createdAt;

  const CashExpenseEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.branchNameAr,
    required this.shiftId,
    required this.shiftNumber,
    required this.categoryId,
    required this.categoryNameArSnapshot,
    required this.expenseNumber,
    required this.amountMinor,
    required this.currencyCode,
    this.beneficiaryName,
    this.referenceNumber,
    required this.recordedByUserId,
    required this.idempotencyKey,
    this.notes,
    required this.isReversed,
    this.reversedByUserId,
    this.reversalReason,
    this.reversedAt,
    required this.createdAt,
  });
}

/// Cash Session / Shift Entity (`cash_shifts` table).
/// Explicitly distinguishes `expectedCashMinor` (system-calculated drawer cash)
/// from `countedCashMinor` (physical cash counted at shift closing) and
/// `discrepancyMinor` (`countedCashMinor - expectedCashMinor`).
///
/// NOTE: `expectedCashMinor` is strictly a physical cash-drawer reconciliation
/// balance and MUST NOT be treated as accounting net profit.
class CashShiftEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String branchNameAr;
  final String shiftNumber;
  final String cashierUserId;
  final String cashierNameSnapshot;
  final CashShiftStatus status;
  final String currencyCode;
  final int openingCashMinor;
  final int expectedCashMinor;
  final int? countedCashMinor;
  final int? discrepancyMinor;
  final DiscrepancyStatus discrepancyStatus;
  final String? discrepancyReviewNote;
  final String? reviewedByUserId;
  final int? reviewedAt;
  final String? closedByUserId;
  final String? closingNotes;
  final String? openingNotes;
  final String idempotencyKey;
  final String? closeIdempotencyKey;
  final int openedAt;
  final int? closedAt;
  final int notesCount;

  const CashShiftEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.branchNameAr,
    required this.shiftNumber,
    required this.cashierUserId,
    required this.cashierNameSnapshot,
    required this.status,
    required this.currencyCode,
    required this.openingCashMinor,
    required this.expectedCashMinor,
    this.countedCashMinor,
    this.discrepancyMinor,
    required this.discrepancyStatus,
    this.discrepancyReviewNote,
    this.reviewedByUserId,
    this.reviewedAt,
    this.closedByUserId,
    this.closingNotes,
    this.openingNotes,
    required this.idempotencyKey,
    this.closeIdempotencyKey,
    required this.openedAt,
    this.closedAt,
    this.notesCount = 0,
  });

  int get totalNotesIndicatorCount =>
      notesCount +
      ((openingNotes != null && openingNotes!.trim().isNotEmpty) ? 1 : 0) +
      ((closingNotes != null && closingNotes!.trim().isNotEmpty) ? 1 : 0);

  bool get isOpen => status == CashShiftStatus.open;
  bool get isClosed => status == CashShiftStatus.closed;

  bool get hasDiscrepancy =>
      isClosed && discrepancyMinor != null && discrepancyMinor != 0;

  bool get needsDiscrepancyReview =>
      hasDiscrepancy && discrepancyStatus != DiscrepancyStatus.reviewed;

  /// Pure deterministic calculation of discrepancy when given a physical count.
  /// Positive = Overage (فائض), Negative = Shortage (عجز), Zero = Exact Match (مطابق).
  int previewDiscrepancyMinor(int physicalCountedCashMinor) =>
      physicalCountedCashMinor - expectedCashMinor;
}

/// Complete Employee Shift Summary & Cash Reconciliation Breakdown.
/// Derived directly from the immutable `cash_movements` ledger for the shift.
class EmployeeShiftSummaryEntity {
  final CashShiftEntity shift;
  final int openingCashMinor;
  final int cashSalesInMinor;
  final int cashReturnsOutMinor;
  final int cashVoidsOutMinor;
  final int depositsInMinor;
  final int withdrawalsOutMinor;
  final int grossExpensesOutMinor;
  final int reversedExpensesInMinor;
  final int netExpensesOutMinor;
  final int expectedCashMinor;
  final int? countedCashMinor;
  final int? discrepancyMinor;
  final int salesMovementCount;
  final int returnAndVoidCount;
  final int activeExpenseCount;
  final int treasuryMovementCount;
  final List<CashMovementEntity> movements;
  final List<CashExpenseEntity> expenses;
  final List<ShiftNoteEntity> shiftNotes;
  final List<ShiftNoteAuditEntryEntity> shiftNoteAuditLogs;

  const EmployeeShiftSummaryEntity({
    required this.shift,
    required this.openingCashMinor,
    required this.cashSalesInMinor,
    required this.cashReturnsOutMinor,
    required this.cashVoidsOutMinor,
    required this.depositsInMinor,
    required this.withdrawalsOutMinor,
    required this.grossExpensesOutMinor,
    required this.reversedExpensesInMinor,
    required this.netExpensesOutMinor,
    required this.expectedCashMinor,
    this.countedCashMinor,
    this.discrepancyMinor,
    required this.salesMovementCount,
    required this.returnAndVoidCount,
    required this.activeExpenseCount,
    required this.treasuryMovementCount,
    this.movements = const [],
    this.expenses = const [],
    this.shiftNotes = const [],
    this.shiftNoteAuditLogs = const [],
  });

  /// Net cash collected from POS sales after subtracting cash refunds and void reversals.
  int get netPosCashSalesMinor =>
      cashSalesInMinor - cashReturnsOutMinor - cashVoidsOutMinor;

  /// Verifies the fundamental cash drawer reconciliation identity:
  /// Expected = Opening + SalesIn - ReturnsOut - VoidsOut + DepositsIn - WithdrawalsOut - NetExpensesOut
  bool get isReconciliationConsistent {
    final computed = openingCashMinor +
        cashSalesInMinor -
        cashReturnsOutMinor -
        cashVoidsOutMinor +
        depositsInMinor -
        withdrawalsOutMinor -
        netExpensesOutMinor;
    return computed == expectedCashMinor;
  }
}

class OpenCashShiftInput {
  final String companyId;
  final String branchId;
  final String? cashierUserId;
  final String cashierNameSnapshot;
  final String currencyCode;
  final int openingCashMinor;
  final String idempotencyKey;
  final String? openingNotes;

  const OpenCashShiftInput({
    required this.companyId,
    required this.branchId,
    this.cashierUserId,
    required this.cashierNameSnapshot,
    this.currencyCode = 'SAR',
    required this.openingCashMinor,
    required this.idempotencyKey,
    this.openingNotes,
  });
}

class RecordCashExpenseInput {
  final String companyId;
  final String branchId;
  final String shiftId;
  final String categoryId;
  final int amountMinor;
  final String? beneficiaryName;
  final String? referenceNumber;
  final String idempotencyKey;
  final String? notes;

  const RecordCashExpenseInput({
    required this.companyId,
    required this.branchId,
    required this.shiftId,
    required this.categoryId,
    required this.amountMinor,
    this.beneficiaryName,
    this.referenceNumber,
    required this.idempotencyKey,
    this.notes,
  });
}

class ReverseCashExpenseInput {
  final String companyId;
  final String expenseId;
  final String reversalReason;
  final String idempotencyKey;

  const ReverseCashExpenseInput({
    required this.companyId,
    required this.expenseId,
    required this.reversalReason,
    required this.idempotencyKey,
  });
}

class CloseCashShiftInput {
  final String companyId;
  final String shiftId;
  final int countedCashMinor;
  final String closeIdempotencyKey;
  final String? closingNotes;

  const CloseCashShiftInput({
    required this.companyId,
    required this.shiftId,
    required this.countedCashMinor,
    required this.closeIdempotencyKey,
    this.closingNotes,
  });
}

class ShiftNoteEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String shiftId;
  final String authorUserId;
  final String authorNameSnapshot;
  final String noteText;
  final bool isDeleted;
  final String? deletedByUserId;
  final int? deletedAt;
  final int createdAt;
  final int updatedAt;

  const ShiftNoteEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.shiftId,
    required this.authorUserId,
    required this.authorNameSnapshot,
    required this.noteText,
    this.isDeleted = false,
    this.deletedByUserId,
    this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get wasEdited => updatedAt > createdAt;
}

class ShiftNoteAuditEntryEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String shiftNoteId;
  final String shiftId;
  final String actionType;
  final String actorUserId;
  final String actorNameSnapshot;
  final String? previousText;
  final String? newText;
  final int createdAt;

  const ShiftNoteAuditEntryEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.shiftNoteId,
    required this.shiftId,
    required this.actionType,
    required this.actorUserId,
    required this.actorNameSnapshot,
    this.previousText,
    this.newText,
    required this.createdAt,
  });
}

