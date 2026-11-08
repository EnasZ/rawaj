import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/employees/data/repositories/employees_repository_impl.dart';
import 'package:bizflow/features/employees/domain/entities/employee_entities.dart';
import 'package:bizflow/features/employees/domain/repositories/i_employees_repository.dart';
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
  final List<EmployeeEntity> employees;
  final List<EmployeeAttendanceEntity> attendanceRecords;
  final List<EmployeeFinancialTransactionEntity> transactions;
  final String selectedDate;
  final String? errorMessageAr;
  final String? successMessageAr;

  const EmployeesState({
    this.isLoading = false,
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

  EmployeesState copyWith({
    bool? isLoading,
    List<EmployeeEntity>? employees,
    List<EmployeeAttendanceEntity>? attendanceRecords,
    List<EmployeeFinancialTransactionEntity>? transactions,
    String? selectedDate,
    String? errorMessageAr,
    String? successMessageAr,
  }) {
    return EmployeesState(
      isLoading: isLoading ?? this.isLoading,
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
  @override
  EmployeesState build() {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    Future.microtask(loadWorkspace);
    return EmployeesState(isLoading: true, selectedDate: today);
  }

  AccessContext _resolveAccessContext(String companyId) {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user != null && user.companyId == companyId) {
      return user.toAccessContext();
    }
    return const AccessContext.unauthenticated();
  }

  String _resolveBranchId() {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return '';
    return user.defaultBranchId ??
        (user.assignedBranchIds.isNotEmpty ? user.assignedBranchIds.first : '');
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

    state = state.copyWith(isLoading: true);
    final empRes = await useCases.listEmployees(
      accessContext: ctx,
      companyId: companyId,
    );
    final attRes = await useCases.listAttendance(
      accessContext: ctx,
      companyId: companyId,
      attendanceDate: state.selectedDate,
    );
    final txRes = await useCases.listEmployeeTransactions(
      accessContext: ctx,
      companyId: companyId,
    );

    empRes.fold(
      (failure) {
        state = state.copyWith(
          isLoading: false,
          errorMessageAr: failure.messageAr,
        );
      },
      (employees) {
        state = state.copyWith(
          isLoading: false,
          employees: employees,
          attendanceRecords: attRes.getRight().toNullable() ?? const [],
          transactions: txRes.getRight().toNullable() ?? const [],
        );
      },
    );
  }

  Future<bool> createEmployee({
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
    final branchId = _resolveBranchId();
    final ctx = _resolveAccessContext(companyId);

    final res = await ref.read(manageEmployeesUseCasesProvider).createEmployee(
          accessContext: ctx,
          companyId: companyId,
          branchId: branchId,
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
      (emp) {
        loadWorkspace();
        state = state.copyWith(
          successMessageAr: 'تم إضافة الموظف "${emp.fullNameAr}" بنجاح.',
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
    final branchId = _resolveBranchId();
    final ctx = _resolveAccessContext(companyId);

    final res = await ref.read(manageEmployeesUseCasesProvider).recordAttendance(
          accessContext: ctx,
          companyId: companyId,
          branchId: branchId,
          employeeId: employeeId,
          attendanceDate: state.selectedDate,
          status: status,
        );

    res.fold(
      (failure) => state = state.copyWith(errorMessageAr: failure.messageAr),
      (_) {
        loadWorkspace();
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
    final branchId = _resolveBranchId();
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
      (tx) {
        loadWorkspace();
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
    final branchId = _resolveBranchId();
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
      (tx) {
        loadWorkspace();
        state = state.copyWith(
          successMessageAr:
              'تم صرف الراتب (${tx.transactionNumber}) بنجاح.',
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
