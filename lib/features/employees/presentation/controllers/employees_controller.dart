import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:bizflow/features/employees/data/repositories/employees_repository_impl.dart';
import 'package:bizflow/features/employees/domain/entities/employee_entities.dart';
import 'package:bizflow/features/employees/domain/repositories/i_employees_repository.dart';
import 'package:bizflow/features/employees/domain/services/commission_calculator.dart';
import 'package:bizflow/features/employees/domain/usecases/manage_employees_usecases.dart';

final employeesRepositoryProvider = Provider<IEmployeesRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return EmployeesRepositoryImpl(db);
});

final manageEmployeesUseCasesProvider = Provider<ManageEmployeesUseCases>((ref) {
  return ManageEmployeesUseCases(ref.watch(employeesRepositoryProvider));
});

class EmployeesState {
  final bool isLoading;
  final List<BranchEntity> branches;
  final String? selectedBranchId;
  final List<EmployeeEntity> employees;
  final List<EmployeeAttendanceEntity> attendanceRecords;
  final List<EmployeeFinancialTransactionEntity> transactions;
  final String selectedDate;
  final String? errorMessageAr;
  final String? successMessageAr;

  const EmployeesState({
    this.isLoading = false,
    this.branches = const [],
    this.selectedBranchId,
    this.employees = const [],
    this.attendanceRecords = const [],
    this.transactions = const [],
    this.selectedDate = '',
    this.errorMessageAr,
    this.successMessageAr,
  });

  int get totalMonthlyPayrollMinor =>
      employees.fold<int>(0, (sum, e) => sum + e.baseSalaryMinor);

  int get totalOutstandingAdvancesMinor =>
      employees.fold<int>(0, (sum, e) => sum + e.outstandingAdvancesMinor);

  String branchNameFor(String branchId) {
    return branches.where((b) => b.id == branchId).firstOrNull?.nameAr ??
        branchId;
  }

  EmployeesState copyWith({
    bool? isLoading,
    List<BranchEntity>? branches,
    String? selectedBranchId,
    bool clearSelectedBranch = false,
    List<EmployeeEntity>? employees,
    List<EmployeeAttendanceEntity>? attendanceRecords,
    List<EmployeeFinancialTransactionEntity>? transactions,
    String? selectedDate,
    String? errorMessageAr,
    String? successMessageAr,
  }) {
    return EmployeesState(
      isLoading: isLoading ?? this.isLoading,
      branches: branches ?? this.branches,
      selectedBranchId: clearSelectedBranch
          ? null
          : (selectedBranchId ?? this.selectedBranchId),
      employees: employees ?? this.employees,
      attendanceRecords: attendanceRecords ?? this.attendanceRecords,
      transactions: transactions ?? this.transactions,
      selectedDate: selectedDate ?? this.selectedDate,
      errorMessageAr: errorMessageAr,
      successMessageAr: successMessageAr,
    );
  }
}

class EmployeesController extends Notifier<EmployeesState> {
  String? _selectedBranchFilterId;

  @override
  EmployeesState build() {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    Future.microtask(loadWorkspace);
    return EmployeesState(
      isLoading: true,
      selectedBranchId: _selectedBranchFilterId,
      selectedDate: today,
    );
  }

  AccessContext _resolveAccessContext(String companyId) {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user != null && user.companyId == companyId) {
      return user.toAccessContext();
    }
    return const AccessContext.unauthenticated();
  }

  String _resolveBranchId() {
    if (_selectedBranchFilterId != null && _selectedBranchFilterId!.isNotEmpty) {
      return _selectedBranchFilterId!;
    }
    if (state.branches.isNotEmpty) {
      return state.branches.first.id;
    }
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return '';
    return user.defaultBranchId ??
        (user.assignedBranchIds.isNotEmpty ? user.assignedBranchIds.first : '');
  }

  String _resolveBranchForEmployee(String employeeId) {
    final matched =
        state.employees.where((e) => e.id == employeeId).firstOrNull;
    if (matched != null && matched.branchId.isNotEmpty) {
      return matched.branchId;
    }
    return _resolveBranchId();
  }

  Future<void> selectBranch(String? branchId) async {
    _selectedBranchFilterId =
        (branchId == null || branchId.trim().isEmpty) ? null : branchId;
    state = state.copyWith(
      selectedBranchId: _selectedBranchFilterId,
      clearSelectedBranch: _selectedBranchFilterId == null,
    );
    await loadWorkspace();
  }

  Future<void> loadWorkspace() async {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) {
      state = state.copyWith(isLoading: false);
      return;
    }
    final companyId = user.companyId;
    final ctx = _resolveAccessContext(companyId);
    final useCases = ref.read(manageEmployeesUseCasesProvider);
    final companyRepo = ref.read(companyRepositoryProvider);

    state = state.copyWith(isLoading: true);

    final branchesRes = await companyRepo.getBranchesByCompany(
      companyId,
      accessContext: ctx,
    );
    final loadedBranches = branchesRes
        .getRight()
        .toNullable()
        ?.where((b) => b.isActive)
        .toList(growable: false) ??
        const <BranchEntity>[];

    if (_selectedBranchFilterId != null &&
        !loadedBranches.any((b) => b.id == _selectedBranchFilterId)) {
      _selectedBranchFilterId = null;
    }

    final empRes = await useCases.listEmployees(
      accessContext: ctx,
      companyId: companyId,
      branchId: _selectedBranchFilterId,
    );
    final attRes = await useCases.listAttendance(
      accessContext: ctx,
      companyId: companyId,
      branchId: _selectedBranchFilterId,
      attendanceDate: state.selectedDate,
    );
    final txRes = await useCases.listEmployeeTransactions(
      accessContext: ctx,
      companyId: companyId,
      branchId: _selectedBranchFilterId,
    );

    empRes.fold(
      (failure) {
        state = state.copyWith(
          isLoading: false,
          branches: loadedBranches,
          selectedBranchId: _selectedBranchFilterId,
          clearSelectedBranch: _selectedBranchFilterId == null,
          errorMessageAr: failure.messageAr,
        );
      },
      (employees) {
        state = state.copyWith(
          isLoading: false,
          branches: loadedBranches,
          selectedBranchId: _selectedBranchFilterId,
          clearSelectedBranch: _selectedBranchFilterId == null,
          employees: employees,
          attendanceRecords: attRes.getRight().toNullable() ?? const [],
          transactions: txRes.getRight().toNullable() ?? const [],
        );
      },
    );
  }

  Future<bool> createEmployee({
    String? branchId,
    required String code,
    required String fullNameAr,
    required String jobTitleAr,
    String? departmentAr,
    String? phone,
    required int baseSalaryMinor,
  }) async {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return false;
    final companyId = user.companyId;
    final resolvedBranchId =
        (branchId != null && branchId.trim().isNotEmpty)
            ? branchId.trim()
            : _resolveBranchId();
    final ctx = _resolveAccessContext(companyId);

    final res = await ref.read(manageEmployeesUseCasesProvider).createEmployee(
          accessContext: ctx,
          companyId: companyId,
          branchId: resolvedBranchId,
          code: code,
          fullNameAr: fullNameAr,
          jobTitleAr: jobTitleAr,
          departmentAr: departmentAr,
          phone: phone,
          baseSalaryMinor: baseSalaryMinor,
        );

    return res.fold(
      (failure) {
        state = state.copyWith(errorMessageAr: failure.messageAr);
        return false;
      },
      (emp) async {
        await loadWorkspace();
        state = state.copyWith(
          successMessageAr:
              'تم إضافة الموظف "${emp.fullNameAr}" في فرع "${state.branchNameFor(emp.branchId)}" بنجاح.',
        );
        return true;
      },
    );
  }

  Future<bool> updateEmployee({
    required EmployeeEntity existing,
    required String branchId,
    required String fullNameAr,
    required String jobTitleAr,
    String? departmentAr,
    String? phone,
    required int baseSalaryMinor,
    bool isActive = true,
  }) async {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return false;
    final companyId = user.companyId;
    final ctx = _resolveAccessContext(companyId);

    final res = await ref.read(manageEmployeesUseCasesProvider).updateEmployee(
          accessContext: ctx,
          companyId: companyId,
          employeeId: existing.id,
          branchId: branchId.trim().isEmpty ? existing.branchId : branchId.trim(),
          fullNameAr: fullNameAr,
          fullNameEn: existing.fullNameEn,
          phone: phone,
          nationalId: existing.nationalId,
          jobTitleAr: jobTitleAr,
          departmentAr: departmentAr,
          employmentType: existing.employmentType,
          baseSalaryMinor: baseSalaryMinor,
          isActive: isActive,
          notes: existing.notes,
        );

    return res.fold(
      (failure) {
        state = state.copyWith(errorMessageAr: failure.messageAr);
        return false;
      },
      (emp) async {
        await loadWorkspace();
        state = state.copyWith(
          successMessageAr:
              'تم تحديث بيانات "${emp.fullNameAr}" وتخصيصه لفرع "${state.branchNameFor(emp.branchId)}".',
        );
        return true;
      },
    );
  }

  Future<void> markAttendance({
    required String employeeId,
    required String status,
  }) async {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return;
    final companyId = user.companyId;
    final branchId = _resolveBranchForEmployee(employeeId);
    final ctx = _resolveAccessContext(companyId);

    final res = await ref.read(manageEmployeesUseCasesProvider).recordAttendance(
          accessContext: ctx,
          companyId: companyId,
          branchId: branchId,
          employeeId: employeeId,
          attendanceDate: state.selectedDate,
          status: status,
        );

    await res.fold(
      (failure) async =>
          state = state.copyWith(errorMessageAr: failure.messageAr),
      (_) async {
        await loadWorkspace();
        state = state.copyWith(
          successMessageAr: 'تم تحديث حالة الحضور بنجاح.',
        );
      },
    );
  }

  Future<bool> recordAdvance({
    required String employeeId,
    required int amountMinor,
    String? notes,
  }) async {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return false;
    final companyId = user.companyId;
    final branchId = _resolveBranchForEmployee(employeeId);
    final ctx = _resolveAccessContext(companyId);

    final res =
        await ref.read(manageEmployeesUseCasesProvider).recordEmployeeAdvance(
              accessContext: ctx,
              companyId: companyId,
              branchId: branchId,
              employeeId: employeeId,
              amountMinor: amountMinor,
              idempotencyKey: 'adv-${IdGenerator.newUuidV7()}',
              notes: notes,
            );

    return res.fold(
      (failure) {
        state = state.copyWith(errorMessageAr: failure.messageAr);
        return false;
      },
      (tx) async {
        await loadWorkspace();
        state = state.copyWith(
          successMessageAr: 'تم صرف السلفة (${tx.transactionNumber}) بنجاح.',
        );
        return true;
      },
    );
  }

  Future<bool> disburseSalary({
    required String employeeId,
    required String periodMonth,
    required int grossSalaryMinor,
    required int advanceDeductedMinor,
    int bonusesMinor = 0,
    int otherDeductionsMinor = 0,
    String? notes,
  }) async {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return false;
    final companyId = user.companyId;
    final branchId = _resolveBranchForEmployee(employeeId);
    final ctx = _resolveAccessContext(companyId);

    final res =
        await ref.read(manageEmployeesUseCasesProvider).disburseEmployeeSalary(
              accessContext: ctx,
              companyId: companyId,
              branchId: branchId,
              employeeId: employeeId,
              periodMonth: periodMonth,
              grossSalaryMinor: grossSalaryMinor,
              advanceDeductedMinor: advanceDeductedMinor,
              bonusesMinor: bonusesMinor,
              otherDeductionsMinor: otherDeductionsMinor,
              idempotencyKey: 'sal-${IdGenerator.newUuidV7()}',
              notes: notes,
            );

    return res.fold(
      (failure) {
        state = state.copyWith(errorMessageAr: failure.messageAr);
        return false;
      },
      (tx) async {
        await loadWorkspace();
        state = state.copyWith(
          successMessageAr:
              'تم صرف الراتب (${tx.transactionNumber}) بنجاح.',
        );
        return true;
      },
    );
  }

  /// Saves the commission rule of one employee and refreshes the list.
  Future<bool> setEmployeeCommissionRule({
    required EmployeeEntity employee,
    required EmployeeCommissionType type,
    int rateBps = 0,
    int fixedMinor = 0,
    String? linkedUserId,
  }) async {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return false;
    final rule = EmployeeCommissionRule(
      type: type,
      rateBps: rateBps,
      fixedMinor: fixedMinor,
    );
    final invalid = rule.validate();
    if (invalid != null) {
      state = state.copyWith(errorMessageAr: invalid);
      return false;
    }
    final res = await ref
        .read(manageEmployeesUseCasesProvider)
        .setEmployeeCommissionRule(
          accessContext: _resolveAccessContext(user.companyId),
          companyId: user.companyId,
          employeeId: employee.id,
          rule: rule,
          linkedUserId: linkedUserId,
        );
    return res.fold(
      (failure) {
        state = state.copyWith(errorMessageAr: failure.messageAr);
        return false;
      },
      (emp) async {
        await loadWorkspace();
        state = state.copyWith(
          successMessageAr:
              'تم تحديث عمولة "${emp.fullNameAr}": ${CommissionCalculator.describe(rule)}.',
        );
        return true;
      },
    );
  }
}

final employeesControllerProvider =
    NotifierProvider<EmployeesController, EmployeesState>(
  EmployeesController.new,
);