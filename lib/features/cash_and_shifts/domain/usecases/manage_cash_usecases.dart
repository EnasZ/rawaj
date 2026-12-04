import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/cash_and_shifts/domain/entities/cash_entities.dart';
import 'package:bizflow/features/cash_and_shifts/domain/repositories/i_cash_repository.dart';
import 'package:bizflow/features/pos_and_sales/domain/entities/pos_entities.dart';

/// Domain UseCases for Sprint 7: Cash Management, Shifts, Expenses, and Treasury Movements.
class ManageCashUseCases {
  final ICashRepository _repository;

  const ManageCashUseCases(this._repository);

  Future<Either<Failure, ExpenseCategoryEntity>> createExpenseCategory({
    required AccessContext accessContext,
    required String companyId,
    required String code,
    required String nameAr,
    String? nameEn,
    String? description,
  }) async {
    if (code.trim().isEmpty || nameAr.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_EXPENSE_CATEGORY',
          messageAr: 'يرجى إدخال رمز واسم تصنيف المصروفات باللغة العربية.',
          messageEn: 'Expense category code and Arabic name are required.',
        ),
      );
    }

    return _repository.createExpenseCategory(
      accessContext: accessContext,
      companyId: companyId,
      code: code.trim().toUpperCase(),
      nameAr: nameAr.trim(),
      nameEn: nameEn?.trim(),
      description: description?.trim(),
    );
  }

  Future<Either<Failure, CashShiftEntity>> openCashShift({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String cashierNameSnapshot,
    String currencyCode = 'SAR',
    required int openingCashMinor,
    required String idempotencyKey,
    String? openingNotes,
  }) async {
    if (idempotencyKey.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_MISSING_SHIFT_IDEMPOTENCY_KEY',
          messageAr: 'معرف عدم تكرار فتح الوردية مطلوب.',
          messageEn: 'Shift opening idempotency key is required.',
        ),
      );
    }

    if (openingCashMinor < 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_NEGATIVE_OPENING_CASH',
          messageAr: 'لا يمكن أن يكون الرصيد الافتتاحي للصندوق بالسالب.',
          messageEn: 'Opening cash balance cannot be negative.',
        ),
      );
    }

    return _repository.openCashShift(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      cashierNameSnapshot: cashierNameSnapshot.trim().isEmpty
          ? 'أمين الصندوق'
          : cashierNameSnapshot.trim(),
      currencyCode: currencyCode,
      openingCashMinor: openingCashMinor,
      idempotencyKey: idempotencyKey.trim(),
      openingNotes: openingNotes?.trim(),
    );
  }

  Future<Either<Failure, CashShiftEntity>> closeCashShift({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
    required int countedCashMinor,
    required String closeIdempotencyKey,
    String? closingNotes,
  }) async {
    if (closeIdempotencyKey.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_MISSING_CLOSE_IDEMPOTENCY_KEY',
          messageAr: 'معرف عدم تكرار إغلاق الوردية مطلوب.',
          messageEn: 'Shift closing idempotency key is required.',
        ),
      );
    }

    if (countedCashMinor < 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_NEGATIVE_COUNTED_CASH',
          messageAr: 'لا يمكن أن يكون النقد الفعلي المعدود في الصندوق بالسالب.',
          messageEn: 'Counted physical cash cannot be negative.',
        ),
      );
    }

    return _repository.closeCashShift(
      accessContext: accessContext,
      companyId: companyId,
      shiftId: shiftId,
      countedCashMinor: countedCashMinor,
      closeIdempotencyKey: closeIdempotencyKey.trim(),
      closingNotes: closingNotes?.trim(),
    );
  }

  Future<Either<Failure, CashShiftEntity>> reviewShiftDiscrepancy({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
    required String reviewNote,
  }) async {
    if (reviewNote.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_MISSING_DISCREPANCY_REVIEW_NOTE',
          messageAr: 'يرجى كتابة ملاحظة المراجعة والتسوية لاعتماد فارق الجرد.',
          messageEn: 'Discrepancy review note is required.',
        ),
      );
    }

    return _repository.reviewShiftDiscrepancy(
      accessContext: accessContext,
      companyId: companyId,
      shiftId: shiftId,
      reviewNote: reviewNote.trim(),
    );
  }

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
    if (idempotencyKey.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_MISSING_EXPENSE_IDEMPOTENCY_KEY',
          messageAr: 'معرف عدم تكرار المصروف مطلوب.',
          messageEn: 'Expense idempotency key is required.',
        ),
      );
    }

    if (amountMinor <= 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_EXPENSE_AMOUNT',
          messageAr: 'يجب أن تكون قيمة المصروف النقدي أكبر من صفر.',
          messageEn: 'Cash expense amount must be greater than zero.',
        ),
      );
    }

    return _repository.recordCashExpense(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      shiftId: shiftId,
      categoryId: categoryId,
      amountMinor: amountMinor,
      beneficiaryName: beneficiaryName?.trim(),
      referenceNumber: referenceNumber?.trim(),
      idempotencyKey: idempotencyKey.trim(),
      notes: notes?.trim(),
    );
  }

  Future<Either<Failure, CashExpenseEntity>> reverseCashExpense({
    required AccessContext accessContext,
    required String companyId,
    required String expenseId,
    required String reversalReason,
    required String idempotencyKey,
  }) async {
    if (reversalReason.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_MISSING_EXPENSE_REVERSAL_REASON',
          messageAr: 'يرجى إدخال سبب عكس/تصحيح المصروف النقدي لأغراض التدقيق.',
          messageEn: 'Expense reversal reason is required for audit trail.',
        ),
      );
    }

    if (idempotencyKey.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_MISSING_REVERSAL_IDEMPOTENCY_KEY',
          messageAr: 'معرف عدم تكرار عكس المصروف مطلوب.',
          messageEn: 'Reversal idempotency key is required.',
        ),
      );
    }

    return _repository.reverseCashExpense(
      accessContext: accessContext,
      companyId: companyId,
      expenseId: expenseId,
      reversalReason: reversalReason.trim(),
      idempotencyKey: idempotencyKey.trim(),
    );
  }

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
    if (idempotencyKey.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_MISSING_TREASURY_IDEMPOTENCY_KEY',
          messageAr: 'معرف عدم تكرار حركة الخزينة مطلوب.',
          messageEn: 'Treasury movement idempotency key is required.',
        ),
      );
    }

    if (amountMinor <= 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_TREASURY_AMOUNT',
          messageAr: 'يجب أن يكون مبلغ الإيداع أو السحب أكبر من صفر.',
          messageEn: 'Deposit or withdrawal amount must be greater than zero.',
        ),
      );
    }

    if (reasonNotes.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_MISSING_TREASURY_REASON',
          messageAr: 'يرجى إدخال بيان/سبب الإيداع أو السحب النقدي لأغراض الرقابة.',
          messageEn: 'Reason note is required for cash deposit or withdrawal.',
        ),
      );
    }

    return _repository.recordTreasuryCashMovement(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      shiftId: shiftId,
      direction: direction,
      amountMinor: amountMinor,
      reasonNotes: reasonNotes.trim(),
      idempotencyKey: idempotencyKey.trim(),
    );
  }

  Future<Either<Failure, List<ExpenseCategoryEntity>>> getExpenseCategories({
    required AccessContext accessContext,
    required String companyId,
    bool activeOnly = false,
  }) {
    return _repository.getExpenseCategories(
      accessContext: accessContext,
      companyId: companyId,
      activeOnly: activeOnly,
    );
  }

  Future<Either<Failure, EmployeeShiftSummaryEntity>> getShiftSummary({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
  }) {
    return _repository.getShiftSummary(
      accessContext: accessContext,
      companyId: companyId,
      shiftId: shiftId,
    );
  }

  Future<Either<Failure, CashShiftEntity>> openShift({
    required AccessContext accessContext,
    required OpenCashShiftInput input,
  }) {
    return openCashShift(
      accessContext: accessContext,
      companyId: input.companyId,
      branchId: input.branchId,
      cashierNameSnapshot: input.cashierNameSnapshot,
      currencyCode: input.currencyCode,
      openingCashMinor: input.openingCashMinor,
      idempotencyKey: input.idempotencyKey,
      openingNotes: input.openingNotes,
    );
  }

  Future<Either<Failure, CashShiftEntity>> closeShift({
    required AccessContext accessContext,
    required CloseCashShiftInput input,
  }) {
    return closeCashShift(
      accessContext: accessContext,
      companyId: input.companyId,
      shiftId: input.shiftId,
      countedCashMinor: input.countedCashMinor,
      closeIdempotencyKey: input.closeIdempotencyKey,
      closingNotes: input.closingNotes,
    );
  }

  Future<Either<Failure, CashExpenseEntity>> recordExpense({
    required AccessContext accessContext,
    required RecordCashExpenseInput input,
  }) {
    return recordCashExpense(
      accessContext: accessContext,
      companyId: input.companyId,
      branchId: input.branchId,
      shiftId: input.shiftId,
      categoryId: input.categoryId,
      amountMinor: input.amountMinor,
      beneficiaryName: input.beneficiaryName,
      referenceNumber: input.referenceNumber,
      idempotencyKey: input.idempotencyKey,
      notes: input.notes,
    );
  }

  Future<Either<Failure, CashExpenseEntity>> reverseExpense({
    required AccessContext accessContext,
    required ReverseCashExpenseInput input,
  }) {
    return reverseCashExpense(
      accessContext: accessContext,
      companyId: input.companyId,
      expenseId: input.expenseId,
      reversalReason: input.reversalReason,
      idempotencyKey: input.idempotencyKey,
    );
  }

  Future<Either<Failure, List<ShiftNoteEntity>>> getShiftNotes({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
    bool includeDeleted = false,
  }) {
    return _repository.getShiftNotes(
      accessContext: accessContext,
      companyId: companyId,
      shiftId: shiftId,
      includeDeleted: includeDeleted,
    );
  }

  Future<Either<Failure, List<ShiftNoteAuditEntryEntity>>>
      getShiftNoteAuditLogs({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
  }) {
    return _repository.getShiftNoteAuditLogs(
      accessContext: accessContext,
      companyId: companyId,
      shiftId: shiftId,
    );
  }

  Future<Either<Failure, ShiftNoteEntity>> addShiftNote({
    required AccessContext accessContext,
    required String companyId,
    required String shiftId,
    required String authorNameSnapshot,
    required String noteText,
  }) async {
    if (noteText.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_EMPTY_SHIFT_NOTE',
          messageAr: 'يرجى كتابة نص الملاحظة قبل الحفظ.',
          messageEn: 'Shift note text cannot be empty.',
        ),
      );
    }
    return _repository.addShiftNote(
      accessContext: accessContext,
      companyId: companyId,
      shiftId: shiftId,
      authorNameSnapshot: authorNameSnapshot.trim().isEmpty
          ? 'موظف النظام'
          : authorNameSnapshot.trim(),
      noteText: noteText.trim(),
    );
  }

  Future<Either<Failure, ShiftNoteEntity>> updateShiftNote({
    required AccessContext accessContext,
    required String companyId,
    required String noteId,
    required String actorNameSnapshot,
    required String newNoteText,
  }) async {
    if (newNoteText.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_EMPTY_SHIFT_NOTE',
          messageAr: 'نص الملاحظة لا يمكن أن يكون فارغاً.',
          messageEn: 'Shift note text cannot be empty.',
        ),
      );
    }
    return _repository.updateShiftNote(
      accessContext: accessContext,
      companyId: companyId,
      noteId: noteId,
      actorNameSnapshot: actorNameSnapshot.trim().isEmpty
          ? 'موظف النظام'
          : actorNameSnapshot.trim(),
      newNoteText: newNoteText.trim(),
    );
  }

  Future<Either<Failure, Unit>> deleteShiftNote({
    required AccessContext accessContext,
    required String companyId,
    required String noteId,
    required String actorNameSnapshot,
  }) {
    return _repository.deleteShiftNote(
      accessContext: accessContext,
      companyId: companyId,
      noteId: noteId,
      actorNameSnapshot: actorNameSnapshot.trim().isEmpty
          ? 'موظف النظام'
          : actorNameSnapshot.trim(),
    );
  }
}

