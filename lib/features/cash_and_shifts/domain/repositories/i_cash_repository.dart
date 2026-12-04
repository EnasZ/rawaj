import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/cash_and_shifts/domain/entities/cash_entities.dart';
import 'package:bizflow/features/pos_and_sales/domain/entities/pos_entities.dart';

/// Repository contract for Sprint 7: Cash Management, Shifts, and Expenses.
abstract interface class ICashRepository {
  // ---------------------------------------------------------------------------
  // 1. EXPENSE CATEGORIES
  // ---------------------------------------------------------------------------

  Future<Either<Failure, List<ExpenseCategoryEntity>>> getExpenseCategories({
    required AccessContext accessContext,
    required String companyId,
    bool activeOnly = false,
  });

  Future<Either<Failure, ExpenseCategoryEntity>> createExpenseCategory({
    required AccessContext accessContext,
    required String companyId,
    required String code,
    required String nameAr,
    String? nameEn,
    String? description,
  });

  Future<Either<Failure, ExpenseCategoryEntity>> updateExpenseCategory({
    required AccessContext accessContext,
    required String companyId,
    required String categoryId,
    required String nameAr,
    String? nameEn,
    String? description,
    required bool isActive,
  });

  // ---------------------------------------------------------------------------
  // 2. CASH SESSIONS / SHIFTS (OPEN, CLOSE, DISCREPANCY REVIEW, SUMMARIES)
  // ---------------------------------------------------------------------------

  /// Opens a new cash shift with an opening float balance (`openingCashMinor >= 0`).
  /// Enforces that the cashier does not already have an open shift in the same branch.
  Future<Either<Failure, CashShiftEntity>> openCashShift({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String cashierNameSnapshot,
    required String currencyCode,
    required int openingCashMinor,
    required String idempotencyKey,
    String? openingNotes,
  });

  /// Returns the currently active (`OPEN`) shift for [branchId] (filtered by [cashierUserId] if provided).
  Future<Either<Failure, CashShiftEntity?>> getActiveShiftForBranch({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    String? cashierUserId,
  });

  /// Closes an `OPEN` cash shift after recording the physical counted cash (`countedCashMinor`),
  /// calculating the exact `expectedCashMinor` from `cash_movements`, and recording `discrepancyMinor`.
  Future<Either<Failure, CashShiftEntity>> closeCashShift({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
    required int countedCashMinor,
    required String closeIdempotencyKey,
    String? closingNotes,
  });

  /// Allows an authorized manager/owner/accountant (`cash.treasury_manage`) to review
  /// and sign off on a closed shift's cash discrepancy (`SHORTAGE` or `OVERAGE`).
  Future<Either<Failure, CashShiftEntity>> reviewShiftDiscrepancy({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
    required String reviewNote,
  });

  /// Loads the complete financial & movement breakdown for a single shift.
  Future<Either<Failure, EmployeeShiftSummaryEntity>> getShiftSummary({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
  });

  /// Lists shifts for employee shift history and discrepancy auditing.
  Future<Either<Failure, List<CashShiftEntity>>> getShiftsHistory({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? cashierUserId,
    CashShiftStatus? status,
    bool discrepanciesOnly = false,
    int limit = 200,
  });

  // ---------------------------------------------------------------------------
  // 3. CASH EXPENSES & REVERSALS
  // ---------------------------------------------------------------------------

  /// Records a cash expense paid out of an `OPEN` shift drawer.
  /// Rejects modifications if the target shift is already `CLOSED`.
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
  });

  /// Auditable correction/reversal of a completed cash expense while its shift is still `OPEN`.
  Future<Either<Failure, CashExpenseEntity>> reverseCashExpense({
    required AccessContext accessContext,
    required String companyId,
    required String expenseId,
    required String reversalReason,
    required String idempotencyKey,
  });

  Future<Either<Failure, List<CashExpenseEntity>>> getCashExpenses({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? shiftId,
    String? categoryId,
    int limit = 200,
  });

  // ---------------------------------------------------------------------------
  // 4. AUTHORIZED CASH WITHDRAWALS & DEPOSITS (TREASURY PAY-IN / PAY-OUT)
  // ---------------------------------------------------------------------------

  /// Records an authorized cash deposit (`DEPOSIT_IN`) or withdrawal (`WITHDRAWAL_OUT`)
  /// on an `OPEN` shift. Requires `PermissionKeys.cashTreasuryManage`.
  Future<Either<Failure, CashMovementEntity>> recordTreasuryCashMovement({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String shiftId,
    required TreasuryMovementDirection direction,
    required int amountMinor,
    required String reasonNotes,
    required String idempotencyKey,
  });

  /// Queries the unified `cash_movements` ledger filtered by branch or shift.
  Future<Either<Failure, List<CashMovementEntity>>> getShiftCashMovements({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? shiftId,
    int limit = 300,
  });

  // ---------------------------------------------------------------------------
  // 5. SHIFT NOTES & IMMUTABLE AUDIT HISTORY
  // ---------------------------------------------------------------------------

  Future<Either<Failure, List<ShiftNoteEntity>>> getShiftNotes({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
    bool includeDeleted = false,
  });

  Future<Either<Failure, List<ShiftNoteAuditEntryEntity>>>
      getShiftNoteAuditLogs({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
  });

  Future<Either<Failure, ShiftNoteEntity>> addShiftNote({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
    required String authorNameSnapshot,
    required String noteText,
  });

  Future<Either<Failure, ShiftNoteEntity>> updateShiftNote({
    required AccessContext accessContext,
    required String companyId,
    required String noteId,
    required String actorNameSnapshot,
    required String newNoteText,
  });

  Future<Either<Failure, Unit>> deleteShiftNote({
    required AccessContext accessContext,
    required String companyId,
    required String noteId,
    required String actorNameSnapshot,
  });
}

