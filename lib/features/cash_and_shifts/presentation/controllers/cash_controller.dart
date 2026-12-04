import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/cash_and_shifts/data/repositories/cash_repository_impl.dart';
import 'package:bizflow/features/cash_and_shifts/domain/entities/cash_entities.dart';
import 'package:bizflow/features/cash_and_shifts/domain/repositories/i_cash_repository.dart';
import 'package:bizflow/features/cash_and_shifts/domain/usecases/manage_cash_usecases.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:bizflow/features/pos_and_sales/domain/entities/pos_entities.dart';

final cashRepositoryProvider = Provider<ICashRepository>((ref) {
  return CashRepositoryImpl(ref.watch(appDatabaseProvider));
});

final manageCashUseCasesProvider = Provider<ManageCashUseCases>((ref) {
  return ManageCashUseCases(ref.watch(cashRepositoryProvider));
});

class CashAndShiftsState {
  final String companyId;
  final String currencyCode;
  final String? selectedBranchId;
  final List<BranchEntity> branches;
  final List<ExpenseCategoryEntity> expenseCategories;
  final CashShiftEntity? activeShift;
  final EmployeeShiftSummaryEntity? activeShiftSummary;
  final List<CashShiftEntity> shiftsHistory;
  final List<CashExpenseEntity> expenses;
  final List<CashMovementEntity> movements;
  final bool discrepanciesOnlyFilter;
  final String activeOperationIdempotencyKey;
  final bool isSubmitting;
  final String? errorMessage;
  final String? successMessage;

  const CashAndShiftsState({
    required this.companyId,
    this.currencyCode = 'SAR',
    this.selectedBranchId,
    this.branches = const [],
    this.expenseCategories = const [],
    this.activeShift,
    this.activeShiftSummary,
    this.shiftsHistory = const [],
    this.expenses = const [],
    this.movements = const [],
    this.discrepanciesOnlyFilter = false,
    required this.activeOperationIdempotencyKey,
    this.isSubmitting = false,
    this.errorMessage,
    this.successMessage,
  });

  int get unreviewedDiscrepanciesCount =>
      shiftsHistory.where((s) => s.needsDiscrepancyReview).length;

  CashAndShiftsState copyWith({
    String? selectedBranchId,
    List<BranchEntity>? branches,
    List<ExpenseCategoryEntity>? expenseCategories,
    CashShiftEntity? activeShift,
    bool clearActiveShift = false,
    EmployeeShiftSummaryEntity? activeShiftSummary,
    bool clearActiveShiftSummary = false,
    List<CashShiftEntity>? shiftsHistory,
    List<CashExpenseEntity>? expenses,
    List<CashMovementEntity>? movements,
    bool? discrepanciesOnlyFilter,
    String? activeOperationIdempotencyKey,
    bool? isSubmitting,
    String? errorMessage,
    String? successMessage,
    bool clearMessages = false,
  }) {
    return CashAndShiftsState(
      companyId: companyId,
      currencyCode: currencyCode,
      selectedBranchId: selectedBranchId ?? this.selectedBranchId,
      branches: branches ?? this.branches,
      expenseCategories: expenseCategories ?? this.expenseCategories,
      activeShift: clearActiveShift ? null : (activeShift ?? this.activeShift),
      activeShiftSummary: clearActiveShiftSummary
          ? null
          : (activeShiftSummary ?? this.activeShiftSummary),
      shiftsHistory: shiftsHistory ?? this.shiftsHistory,
      expenses: expenses ?? this.expenses,
      movements: movements ?? this.movements,
      discrepanciesOnlyFilter:
          discrepanciesOnlyFilter ?? this.discrepanciesOnlyFilter,
      activeOperationIdempotencyKey:
          activeOperationIdempotencyKey ?? this.activeOperationIdempotencyKey,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: clearMessages ? null : (errorMessage ?? this.errorMessage),
      successMessage:
          clearMessages ? null : (successMessage ?? this.successMessage),
    );
  }
}

class CashController extends AsyncNotifier<CashAndShiftsState> {
  @override
  Future<CashAndShiftsState> build() async {
    final companiesState = await ref.watch(companyControllerProvider.future);
    final activeCompany = companiesState.activeCompany;
    if (activeCompany == null) {
      return CashAndShiftsState(
        companyId: '',
        activeOperationIdempotencyKey: IdGenerator.newUuidV7(),
      );
    }

    return _loadWorkspace(company: activeCompany);
  }

  AccessContext _resolveAccessContext(
    String companyId,
    List<BranchEntity> branches,
  ) {
    final session = ref.read(authControllerProvider).valueOrNull;
    if (session != null && session.companyId == companyId) {
      return session.toAccessContext();
    }
    return const AccessContext.unauthenticated();
  }

  String _resolveActorDisplayName() {
    final session = ref.read(authControllerProvider).valueOrNull;
    return session?.fullName ?? 'أمين الصندوق الرئيسي';
  }

  Future<CashAndShiftsState> _loadWorkspace({
    required CompanyEntity company,
    String? preferredBranchId,
    bool discrepanciesOnly = false,
  }) async {
    final compRepo = ref.read(companyRepositoryProvider);
    final cashRepo = ref.read(cashRepositoryProvider);

    final branchesRes = await compRepo.getBranchesForCompany(company.id);
    final allBranches =
        branchesRes.fold((_) => <BranchEntity>[], (list) => list);
    final accessContext = _resolveAccessContext(company.id, allBranches);
    final permittedBranches =
        allBranches.where((b) => accessContext.canAccessBranch(b.id)).toList();

    final selectedBranchId = preferredBranchId ??
        (permittedBranches.isNotEmpty ? permittedBranches.first.id : null);

    final catsRes = await cashRepo.getExpenseCategories(
      accessContext: accessContext,
      companyId: company.id,
    );
    final categories =
        catsRes.fold((_) => <ExpenseCategoryEntity>[], (list) => list);

    CashShiftEntity? activeShift;
    EmployeeShiftSummaryEntity? activeShiftSummary;

    if (selectedBranchId != null) {
      final activeRes = await cashRepo.getActiveShiftForBranch(
        accessContext: accessContext,
        companyId: company.id,
        branchId: selectedBranchId,
      );
      activeShift = activeRes.fold((_) => null, (s) => s);

      if (activeShift != null) {
        final summaryRes = await cashRepo.getShiftSummary(
          accessContext: accessContext,
          companyId: company.id,
          shiftId: activeShift.id,
        );
        activeShiftSummary = summaryRes.fold((_) => null, (sum) => sum);
      }
    }

    final shiftsRes = await cashRepo.getShiftsHistory(
      accessContext: accessContext,
      companyId: company.id,
      branchId: selectedBranchId,
      discrepanciesOnly: discrepanciesOnly,
    );

    final expensesRes = await cashRepo.getCashExpenses(
      accessContext: accessContext,
      companyId: company.id,
      branchId: selectedBranchId,
      shiftId: activeShift?.id,
    );

    final movementsRes = await cashRepo.getShiftCashMovements(
      accessContext: accessContext,
      companyId: company.id,
      branchId: selectedBranchId,
      shiftId: activeShift?.id,
    );

    return CashAndShiftsState(
      companyId: company.id,
      currencyCode: company.baseCurrency,
      selectedBranchId: selectedBranchId,
      branches: permittedBranches,
      expenseCategories: categories,
      activeShift: activeShift,
      activeShiftSummary: activeShiftSummary,
      shiftsHistory:
          shiftsRes.fold((_) => <CashShiftEntity>[], (list) => list),
      expenses:
          expensesRes.fold((_) => <CashExpenseEntity>[], (list) => list),
      movements:
          movementsRes.fold((_) => <CashMovementEntity>[], (list) => list),
      discrepanciesOnlyFilter: discrepanciesOnly,
      activeOperationIdempotencyKey: IdGenerator.newUuidV7(),
    );
  }

  Future<void> selectBranch(String branchId) async {
    final current = state.valueOrNull;
    final companiesState = await ref.read(companyControllerProvider.future);
    final activeCompany = companiesState.activeCompany;
    if (current == null || activeCompany == null) return;

    final refreshed = await _loadWorkspace(
      company: activeCompany,
      preferredBranchId: branchId,
      discrepanciesOnly: current.discrepanciesOnlyFilter,
    );
    state = AsyncData(refreshed);
  }

  Future<void> toggleDiscrepanciesFilter(bool discrepanciesOnly) async {
    final current = state.valueOrNull;
    final companiesState = await ref.read(companyControllerProvider.future);
    final activeCompany = companiesState.activeCompany;
    if (current == null || activeCompany == null) return;

    final refreshed = await _loadWorkspace(
      company: activeCompany,
      preferredBranchId: current.selectedBranchId,
      discrepanciesOnly: discrepanciesOnly,
    );
    state = AsyncData(refreshed);
  }

  Future<bool> openShift({
    required int openingCashMinor,
    String? openingNotes,
  }) async {
    final current = state.valueOrNull;
    if (current == null || current.isSubmitting) return false;
    if (current.selectedBranchId == null) {
      state = AsyncData(
        current.copyWith(
          errorMessage: 'يرجى اختيار الفرع أولاً قبل فتح الوردية النقدية.',
        ),
      );
      return false;
    }

    state = AsyncData(
      current.copyWith(isSubmitting: true, clearMessages: true),
    );
    final accessContext =
        _resolveAccessContext(current.companyId, current.branches);
    final useCases = ref.read(manageCashUseCasesProvider);

    final res = await useCases.openCashShift(
      accessContext: accessContext,
      companyId: current.companyId,
      branchId: current.selectedBranchId!,
      cashierNameSnapshot: _resolveActorDisplayName(),
      currencyCode: current.currencyCode,
      openingCashMinor: openingCashMinor,
      idempotencyKey: current.activeOperationIdempotencyKey,
      openingNotes: openingNotes,
    );

    return res.fold(
      (failure) {
        state = AsyncData(
          current.copyWith(
            isSubmitting: false,
            errorMessage: failure.messageAr,
          ),
        );
        return false;
      },
      (openedShift) async {
        final companiesState = await ref.read(companyControllerProvider.future);
        final refreshed = await _loadWorkspace(
          company: companiesState.activeCompany!,
          preferredBranchId: current.selectedBranchId,
          discrepanciesOnly: current.discrepanciesOnlyFilter,
        );
        state = AsyncData(
          refreshed.copyWith(
            successMessage:
                'تم فتح الوردية النقدية رقم (${openedShift.shiftNumber}) بنجاح.',
          ),
        );
        return true;
      },
    );
  }

  Future<bool> closeActiveShift({
    required int countedCashMinor,
    String? closingNotes,
  }) async {
    final current = state.valueOrNull;
    if (current == null || current.isSubmitting) return false;
    final activeShift = current.activeShift;
    if (activeShift == null) {
      state = AsyncData(
        current.copyWith(
          errorMessage: 'لا توجد وردية مفتوحة حالياً لإغلاقها.',
        ),
      );
      return false;
    }

    state = AsyncData(
      current.copyWith(isSubmitting: true, clearMessages: true),
    );
    final accessContext =
        _resolveAccessContext(current.companyId, current.branches);
    final useCases = ref.read(manageCashUseCasesProvider);

    final res = await useCases.closeCashShift(
      accessContext: accessContext,
      companyId: current.companyId,
      shiftId: activeShift.id,
      countedCashMinor: countedCashMinor,
      closeIdempotencyKey: current.activeOperationIdempotencyKey,
      closingNotes: closingNotes,
    );

    return res.fold(
      (failure) {
        state = AsyncData(
          current.copyWith(
            isSubmitting: false,
            errorMessage: failure.messageAr,
          ),
        );
        return false;
      },
      (closedShift) async {
        final companiesState = await ref.read(companyControllerProvider.future);
        final refreshed = await _loadWorkspace(
          company: companiesState.activeCompany!,
          preferredBranchId: current.selectedBranchId,
          discrepanciesOnly: current.discrepanciesOnlyFilter,
        );
        state = AsyncData(
          refreshed.copyWith(
            successMessage:
                'تم إغلاق الوردية رقم (${closedShift.shiftNumber}) واعتماد الجرد (${closedShift.discrepancyStatus.labelAr()}).',
          ),
        );
        return true;
      },
    );
  }

  Future<bool> recordExpense({
    required String categoryId,
    required int amountMinor,
    String? beneficiaryName,
    String? referenceNumber,
    String? notes,
  }) async {
    final current = state.valueOrNull;
    if (current == null || current.isSubmitting) return false;
    final activeShift = current.activeShift;
    if (activeShift == null || current.selectedBranchId == null) {
      state = AsyncData(
        current.copyWith(
          errorMessage:
              'يجب فتح وردية نقدية نشطة في الفرع أولاً قبل تسجيل المصروفات النقدية.',
        ),
      );
      return false;
    }

    state = AsyncData(
      current.copyWith(isSubmitting: true, clearMessages: true),
    );
    final accessContext =
        _resolveAccessContext(current.companyId, current.branches);
    final useCases = ref.read(manageCashUseCasesProvider);

    final res = await useCases.recordCashExpense(
      accessContext: accessContext,
      companyId: current.companyId,
      branchId: current.selectedBranchId!,
      shiftId: activeShift.id,
      categoryId: categoryId,
      amountMinor: amountMinor,
      beneficiaryName: beneficiaryName,
      referenceNumber: referenceNumber,
      idempotencyKey: current.activeOperationIdempotencyKey,
      notes: notes,
    );

    return res.fold(
      (failure) {
        state = AsyncData(
          current.copyWith(
            isSubmitting: false,
            errorMessage: failure.messageAr,
          ),
        );
        return false;
      },
      (expense) async {
        final companiesState = await ref.read(companyControllerProvider.future);
        final refreshed = await _loadWorkspace(
          company: companiesState.activeCompany!,
          preferredBranchId: current.selectedBranchId,
          discrepanciesOnly: current.discrepanciesOnlyFilter,
        );
        state = AsyncData(
          refreshed.copyWith(
            successMessage:
                'تم تسجيل سند المصروف النقدي رقم (${expense.expenseNumber}) وخصمه من النقد المتوقع بالصندوق.',
          ),
        );
        return true;
      },
    );
  }

  Future<bool> reverseExpense({
    required String expenseId,
    required String reversalReason,
  }) async {
    final current = state.valueOrNull;
    if (current == null || current.isSubmitting) return false;

    state = AsyncData(
      current.copyWith(isSubmitting: true, clearMessages: true),
    );
    final accessContext =
        _resolveAccessContext(current.companyId, current.branches);
    final useCases = ref.read(manageCashUseCasesProvider);

    final res = await useCases.reverseCashExpense(
      accessContext: accessContext,
      companyId: current.companyId,
      expenseId: expenseId,
      reversalReason: reversalReason,
      idempotencyKey: current.activeOperationIdempotencyKey,
    );

    return res.fold(
      (failure) {
        state = AsyncData(
          current.copyWith(
            isSubmitting: false,
            errorMessage: failure.messageAr,
          ),
        );
        return false;
      },
      (reversed) async {
        final companiesState = await ref.read(companyControllerProvider.future);
        final refreshed = await _loadWorkspace(
          company: companiesState.activeCompany!,
          preferredBranchId: current.selectedBranchId,
          discrepanciesOnly: current.discrepanciesOnlyFilter,
        );
        state = AsyncData(
          refreshed.copyWith(
            successMessage:
                'تم عكس سند المصروف رقم (${reversed.expenseNumber}) وإعادة المبلغ للنقد المتوقع.',
          ),
        );
        return true;
      },
    );
  }

  Future<bool> recordTreasuryMovement({
    required TreasuryMovementDirection direction,
    required int amountMinor,
    required String reasonNotes,
  }) async {
    final current = state.valueOrNull;
    if (current == null || current.isSubmitting) return false;
    final activeShift = current.activeShift;
    if (activeShift == null || current.selectedBranchId == null) {
      state = AsyncData(
        current.copyWith(
          errorMessage:
              'يجب وجود وردية نقدية مفتوحة في الفرع لتسجيل الإيداعات أو المسحوبات النقدية.',
        ),
      );
      return false;
    }

    state = AsyncData(
      current.copyWith(isSubmitting: true, clearMessages: true),
    );
    final accessContext =
        _resolveAccessContext(current.companyId, current.branches);
    final useCases = ref.read(manageCashUseCasesProvider);

    final res = await useCases.recordTreasuryCashMovement(
      accessContext: accessContext,
      companyId: current.companyId,
      branchId: current.selectedBranchId!,
      shiftId: activeShift.id,
      direction: direction,
      amountMinor: amountMinor,
      reasonNotes: reasonNotes,
      idempotencyKey: current.activeOperationIdempotencyKey,
    );

    return res.fold(
      (failure) {
        state = AsyncData(
          current.copyWith(
            isSubmitting: false,
            errorMessage: failure.messageAr,
          ),
        );
        return false;
      },
      (_) async {
        final companiesState = await ref.read(companyControllerProvider.future);
        final refreshed = await _loadWorkspace(
          company: companiesState.activeCompany!,
          preferredBranchId: current.selectedBranchId,
          discrepanciesOnly: current.discrepanciesOnlyFilter,
        );
        state = AsyncData(
          refreshed.copyWith(
            successMessage: direction == TreasuryMovementDirection.depositIn
                ? 'تم تسجيل الإيداع النقدي بالصندوق وتحديث الرصيد المتوقع.'
                : 'تم تسجيل السحب النقدي من الصندوق وتحديث الرصيد المتوقع.',
          ),
        );
        return true;
      },
    );
  }

  Future<bool> createExpenseCategory({
    required String code,
    required String nameAr,
    String? nameEn,
    String? description,
  }) async {
    final current = state.valueOrNull;
    if (current == null || current.isSubmitting) return false;

    state = AsyncData(
      current.copyWith(isSubmitting: true, clearMessages: true),
    );
    final accessContext =
        _resolveAccessContext(current.companyId, current.branches);
    final useCases = ref.read(manageCashUseCasesProvider);

    final res = await useCases.createExpenseCategory(
      accessContext: accessContext,
      companyId: current.companyId,
      code: code,
      nameAr: nameAr,
      nameEn: nameEn,
      description: description,
    );

    return res.fold(
      (failure) {
        state = AsyncData(
          current.copyWith(
            isSubmitting: false,
            errorMessage: failure.messageAr,
          ),
        );
        return false;
      },
      (cat) async {
        final companiesState = await ref.read(companyControllerProvider.future);
        final refreshed = await _loadWorkspace(
          company: companiesState.activeCompany!,
          preferredBranchId: current.selectedBranchId,
          discrepanciesOnly: current.discrepanciesOnlyFilter,
        );
        state = AsyncData(
          refreshed.copyWith(
            successMessage: 'تم إضافة تصنيف المصروفات (${cat.nameAr}) بنجاح.',
          ),
        );
        return true;
      },
    );
  }

  Future<bool> reviewShiftDiscrepancy({
    required String shiftId,
    required String reviewNote,
  }) async {
    final current = state.valueOrNull;
    if (current == null || current.isSubmitting) return false;

    state = AsyncData(
      current.copyWith(isSubmitting: true, clearMessages: true),
    );
    final accessContext =
        _resolveAccessContext(current.companyId, current.branches);
    final useCases = ref.read(manageCashUseCasesProvider);

    final res = await useCases.reviewShiftDiscrepancy(
      accessContext: accessContext,
      companyId: current.companyId,
      shiftId: shiftId,
      reviewNote: reviewNote,
    );

    return res.fold(
      (failure) {
        state = AsyncData(
          current.copyWith(
            isSubmitting: false,
            errorMessage: failure.messageAr,
          ),
        );
        return false;
      },
      (reviewedShift) async {
        final companiesState = await ref.read(companyControllerProvider.future);
        final refreshed = await _loadWorkspace(
          company: companiesState.activeCompany!,
          preferredBranchId: current.selectedBranchId,
          discrepanciesOnly: current.discrepanciesOnlyFilter,
        );
        state = AsyncData(
          refreshed.copyWith(
            successMessage:
                'تم اعتماد مراجعة فارق الجرد للوردية (${reviewedShift.shiftNumber}).',
          ),
        );
        return true;
      },
    );
  }

  Future<void> refreshWorkspace() async {
    final current = state.valueOrNull;
    final companiesState = await ref.read(companyControllerProvider.future);
    final activeCompany = companiesState.activeCompany;
    if (activeCompany == null) return;

    final refreshed = await _loadWorkspace(
      company: activeCompany,
      preferredBranchId: current?.selectedBranchId,
      discrepanciesOnly: current?.discrepanciesOnlyFilter ?? false,
    );
    state = AsyncData(refreshed);
  }

  Future<EmployeeShiftSummaryEntity?> loadShiftSummaryById(String shiftId) async {
    final current = state.valueOrNull;
    if (current == null) return null;
    final accessContext =
        _resolveAccessContext(current.companyId, current.branches);
    final res = await ref.read(manageCashUseCasesProvider).getShiftSummary(
          accessContext: accessContext,
          companyId: current.companyId,
          shiftId: shiftId,
        );
    return res.fold((_) => null, (summary) => summary);
  }

  Future<bool> addShiftNote({
    required String shiftId,
    required String noteText,
  }) async {
    final current = state.valueOrNull;
    if (current == null || current.isSubmitting) return false;
    state = AsyncData(
      current.copyWith(isSubmitting: true, clearMessages: true),
    );
    final accessContext =
        _resolveAccessContext(current.companyId, current.branches);
    final res = await ref.read(manageCashUseCasesProvider).addShiftNote(
          accessContext: accessContext,
          companyId: current.companyId,
          shiftId: shiftId,
          authorNameSnapshot: _resolveActorDisplayName(),
          noteText: noteText,
        );
    return res.fold(
      (failure) {
        state = AsyncData(
          current.copyWith(
            isSubmitting: false,
            errorMessage: failure.messageAr,
          ),
        );
        return false;
      },
      (_) async {
        final companiesState = await ref.read(companyControllerProvider.future);
        final refreshed = await _loadWorkspace(
          company: companiesState.activeCompany!,
          preferredBranchId: current.selectedBranchId,
          discrepanciesOnly: current.discrepanciesOnlyFilter,
        );
        state = AsyncData(
          refreshed.copyWith(
            successMessage: 'تمت إضافة ملاحظة الوردية وحفظها في السجل.',
          ),
        );
        return true;
      },
    );
  }

  Future<bool> updateShiftNote({
    required String noteId,
    required String newNoteText,
  }) async {
    final current = state.valueOrNull;
    if (current == null || current.isSubmitting) return false;
    state = AsyncData(
      current.copyWith(isSubmitting: true, clearMessages: true),
    );
    final accessContext =
        _resolveAccessContext(current.companyId, current.branches);
    final res = await ref.read(manageCashUseCasesProvider).updateShiftNote(
          accessContext: accessContext,
          companyId: current.companyId,
          noteId: noteId,
          actorNameSnapshot: _resolveActorDisplayName(),
          newNoteText: newNoteText,
        );
    return res.fold(
      (failure) {
        state = AsyncData(
          current.copyWith(
            isSubmitting: false,
            errorMessage: failure.messageAr,
          ),
        );
        return false;
      },
      (_) async {
        final companiesState = await ref.read(companyControllerProvider.future);
        final refreshed = await _loadWorkspace(
          company: companiesState.activeCompany!,
          preferredBranchId: current.selectedBranchId,
          discrepanciesOnly: current.discrepanciesOnlyFilter,
        );
        state = AsyncData(
          refreshed.copyWith(
            successMessage: 'تم تعديل الملاحظة مع توثيق التعديل في سجل المراجعة.',
          ),
        );
        return true;
      },
    );
  }

  Future<bool> deleteShiftNote({required String noteId}) async {
    final current = state.valueOrNull;
    if (current == null || current.isSubmitting) return false;
    state = AsyncData(
      current.copyWith(isSubmitting: true, clearMessages: true),
    );
    final accessContext =
        _resolveAccessContext(current.companyId, current.branches);
    final res = await ref.read(manageCashUseCasesProvider).deleteShiftNote(
          accessContext: accessContext,
          companyId: current.companyId,
          noteId: noteId,
          actorNameSnapshot: _resolveActorDisplayName(),
        );
    return res.fold(
      (failure) {
        state = AsyncData(
          current.copyWith(
            isSubmitting: false,
            errorMessage: failure.messageAr,
          ),
        );
        return false;
      },
      (_) async {
        final companiesState = await ref.read(companyControllerProvider.future);
        final refreshed = await _loadWorkspace(
          company: companiesState.activeCompany!,
          preferredBranchId: current.selectedBranchId,
          discrepanciesOnly: current.discrepanciesOnlyFilter,
        );
        state = AsyncData(
          refreshed.copyWith(
            successMessage:
                'تم حذف الملاحظة مع بقاء سجل التعديلات محفوظاً للمراجعة.',
          ),
        );
        return true;
      },
    );
  }
}

final cashControllerProvider =
    AsyncNotifierProvider<CashController, CashAndShiftsState>(
  CashController.new,
);

