import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/services/refresh_connectivity_helper.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/features/employees/domain/entities/employee_entities.dart';
import 'package:bizflow/features/employees/domain/services/commission_calculator.dart';
import 'package:bizflow/features/employees/presentation/controllers/employees_controller.dart';

class EmployeesScreen extends ConsumerWidget {
  const EmployeesScreen({super.key});

  String _formatMinor(int minor) => '${(minor / 100.0).toStringAsFixed(2)} ر.س';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(employeesControllerProvider);
    final controller = ref.read(employeesControllerProvider.notifier);

    return RawajBackground(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RawajAppBar(
                title: 'الموظفون والحضور والرواتب والسلفيات',
                icon: Icons.badge_rounded,
                module: RawajModule.employees,
                onHomeTap: () => context.go(RouteNames.dashboardPath),
                onRefreshWithOutcome: () => ref
                    .read(refreshConnectivityHelperProvider)
                    .runCheckedRefresh(
                      localReload: controller.loadWorkspace,
                    ),
                actions: [
                  if (state.branches.isNotEmpty)
                    SizedBox(
                      width: 240,
                      child: DropdownButtonFormField<String?>(
                        initialValue: state.selectedBranchId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'تصفية حسب الفرع',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('جميع الفروع المصرح بها'),
                          ),
                          ...state.branches.map(
                            (b) => DropdownMenuItem<String?>(
                              value: b.id,
                              child: Text(
                                b.nameAr,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (val) => controller.selectBranch(val),
                      ),
                    ),
                  FilledButton.icon(
                    onPressed: () =>
                        _showAddEmployeeDialog(context, controller, state),
                    icon: const Icon(Icons.badge_outlined, size: 18),
                    label: const Text('موظف جديد'),
                  ),
                ],
              ),
              if (state.errorMessageAr != null ||
                  state.successMessageAr != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: state.errorMessageAr != null
                        ? RawajColors.danger.withValues(alpha: 0.1)
                        : RawajColors.success.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    state.errorMessageAr ?? state.successMessageAr!,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: state.errorMessageAr != null
                          ? RawajColors.danger
                          : RawajColors.success,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, kpiConstraints) {
                  final kpiCards = [
                    RawajGlassCard(
                      module: RawajModule.employees,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('إجمالي الموظفين النشطين'),
                          const SizedBox(height: 4),
                          Text(
                            '${state.employees.length}',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                    RawajGlassCard(
                      module: RawajModule.employees,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('إجمالي الرواتب الأساسية الشهرية'),
                          const SizedBox(height: 4),
                          Text(
                            _formatMinor(state.totalMonthlyPayrollMinor),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: RawajColors.royalBlue,
                            ),
                          ),
                        ],
                      ),
                    ),
                    RawajGlassCard(
                      module: RawajModule.employees,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('إجمالي السلفيات القائمة غير المسددة'),
                          const SizedBox(height: 4),
                          Text(
                            _formatMinor(state.totalOutstandingAdvancesMinor),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFFD97706),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ];

                  if (kpiConstraints.maxWidth >= 700) {
                    return Row(
                      children: [
                        Expanded(child: kpiCards[0]),
                        const SizedBox(width: 12),
                        Expanded(child: kpiCards[1]),
                        const SizedBox(width: 12),
                        Expanded(child: kpiCards[2]),
                      ],
                    );
                  }
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: kpiCards
                        .map((c) => SizedBox(
                              width: kpiConstraints.maxWidth,
                              child: c,
                            ))
                        .toList(),
                  );
                },
              ),
              const SizedBox(height: 14),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 820;
                    final employeesDirCard = RawajGlassCard(
                      module: RawajModule.employees,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'سجل الموظفين والحضور اليومي (${state.selectedDate})',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Divider(height: 20),
                          Expanded(
                            child: state.isLoading
                                ? const Center(
                                    child: CircularProgressIndicator(),
                                  )
                                : state.employees.isEmpty
                                    ? const Center(
                                        child: Text(
                                          'لا يوجد موظفون مسجلون حالياً.',
                                        ),
                                      )
                                    : ListView.separated(
                                        itemCount: state.employees.length,
                                        separatorBuilder: (_, __) =>
                                            const Divider(height: 1),
                                        itemBuilder: (context, idx) {
                                          final emp = state.employees[idx];
                                          final todayAtt = state
                                              .attendanceRecords
                                              .where((a) =>
                                                  a.employeeId == emp.id)
                                              .firstOrNull;
                                          final branchName =
                                              state.branchNameFor(emp.branchId);
                                          return ListTile(
                                            title: Text(
                                              '${emp.fullNameAr} — ${emp.jobTitleAr} (${emp.code})',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            subtitle: Text(
                                              'الفرع: $branchName | الراتب: ${_formatMinor(emp.baseSalaryMinor)} | سلف قائمة: ${_formatMinor(emp.outstandingAdvancesMinor)} | حالة اليوم: ${todayAtt?.status ?? "غير مسجل"} | عمولة: ${CommissionCalculator.describe(emp.commissionRule)}',
                                            ),
                                            trailing: Wrap(
                                              spacing: 6,
                                              children: [
                                                IconButton(
                                                  tooltip:
                                                      'تعديل / نقل الفرع',
                                                  onPressed: () =>
                                                      _showEditEmployeeDialog(
                                                    context,
                                                    controller,
                                                    state,
                                                    emp,
                                                  ),
                                                  icon: const Icon(
                                                    Icons.edit_outlined,
                                                    size: 20,
                                                  ),
                                                ),
                                                OutlinedButton(
                                                  onPressed: () =>
                                                      controller.markAttendance(
                                                    employeeId: emp.id,
                                                    status: 'PRESENT',
                                                  ),
                                                  child: const Text('حاضر'),
                                                ),
                                                OutlinedButton(
                                                  onPressed: () =>
                                                      _showAdvanceDialog(
                                                    context,
                                                    controller,
                                                    emp,
                                                  ),
                                                  child: const Text('صرف سلفة'),
                                                ),
                                                FilledButton.tonal(
                                                  onPressed: () =>
                                                      _showSalaryDialog(
                                                    context,
                                                    controller,
                                                    emp,
                                                  ),
                                                  child: const Text(
                                                    'صرف الراتب',
                                                  ),
                                                ),
                                              ],
                                            ),
                                          );
                                        },
                                      ),
                          ),
                        ],
                      ),
                    );

                    final transactionsCard = RawajGlassCard(
                      module: RawajModule.employees,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'سجل الحركات المالية للموظفين (السلفيات والرواتب)',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Divider(height: 20),
                          Expanded(
                            child: state.transactions.isEmpty
                                ? const Center(
                                    child: Text(
                                      'لا توجد حركات رواتب أو سلفيات مسجلة.',
                                    ),
                                  )
                                : ListView.separated(
                                    itemCount: state.transactions.length,
                                    separatorBuilder: (_, __) =>
                                        const Divider(height: 1),
                                    itemBuilder: (context, idx) {
                                      final tx = state.transactions[idx];
                                      return ListTile(
                                        dense: true,
                                        title: Text(
                                          '${tx.transactionNumber} — ${tx.employeeNameAr} (${tx.transactionType})',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        subtitle: Text(
                                          tx.transactionType == 'SALARY_PAYOUT'
                                              ? 'شهر ${tx.periodMonth ?? "-"} | استقطاع سلف: ${_formatMinor(tx.advanceDeductedMinor)}'
                                              : (tx.notes ?? 'سلفة نقدية'),
                                        ),
                                        trailing: Text(
                                          _formatMinor(tx.amountMinor),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            color: RawajColors.royalBlue,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ),
                    );

                    if (isWide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 6, child: employeesDirCard),
                          const SizedBox(width: 16),
                          Expanded(flex: 5, child: transactionsCard),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        Expanded(flex: 6, child: employeesDirCard),
                        const SizedBox(height: 12),
                        Expanded(flex: 4, child: transactionsCard),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAddEmployeeDialog(
    BuildContext context,
    EmployeesController controller,
    EmployeesState state,
  ) async {
    final codeCtrl = TextEditingController(
      text: 'EMP-${DateTime.now().millisecondsSinceEpoch % 10000}',
    );
    final nameCtrl = TextEditingController();
    final jobCtrl = TextEditingController(text: 'كاشير / مبيعات');
    final phoneCtrl = TextEditingController();
    final salaryCtrl = TextEditingController(text: '4500');
    String? chosenBranchId =
        state.selectedBranchId ?? state.branches.firstOrNull?.id;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('إضافة موظف جديد وتحديد الفرع'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (state.branches.isNotEmpty) ...[
                    DropdownButtonFormField<String>(
                      initialValue: chosenBranchId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'الفرع التابع له الموظف',
                      ),
                      items: state.branches
                          .map(
                            (b) => DropdownMenuItem<String>(
                              value: b.id,
                              child: Text(b.nameAr),
                            ),
                          )
                          .toList(),
                      onChanged: (val) =>
                          setDialogState(() => chosenBranchId = val),
                    ),
                    const SizedBox(height: 8),
                  ],
                  TextField(
                    controller: codeCtrl,
                    decoration: const InputDecoration(labelText: 'كود الموظف'),
                  ),
                  TextField(
                    controller: nameCtrl,
                    decoration:
                        const InputDecoration(labelText: 'اسم الموظف الكامل'),
                  ),
                  TextField(
                    controller: jobCtrl,
                    decoration:
                        const InputDecoration(labelText: 'المسمى الوظيفي'),
                  ),
                  TextField(
                    controller: phoneCtrl,
                    decoration: const InputDecoration(labelText: 'رقم الجوال'),
                  ),
                  TextField(
                    controller: salaryCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'الراتب الأساسي الشهري (ر.س)',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final salaryMinor =
                    ((double.tryParse(salaryCtrl.text.trim()) ?? 0) * 100)
                        .round();
                final ok = await controller.createEmployee(
                  branchId: chosenBranchId,
                  code: codeCtrl.text,
                  fullNameAr: nameCtrl.text,
                  jobTitleAr: jobCtrl.text,
                  phone: phoneCtrl.text,
                  baseSalaryMinor: salaryMinor,
                );
                if (ok && ctx.mounted) {
                  Navigator.of(ctx).pop();
                }
              },
              child: const Text('حفظ الموظف'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showEditEmployeeDialog(
    BuildContext context,
    EmployeesController controller,
    EmployeesState state,
    EmployeeEntity emp,
  ) async {
    final nameCtrl = TextEditingController(text: emp.fullNameAr);
    final jobCtrl = TextEditingController(text: emp.jobTitleAr);
    final phoneCtrl = TextEditingController(text: emp.phone ?? '');
    final salaryCtrl = TextEditingController(
      text: (emp.baseSalaryMinor / 100.0).toStringAsFixed(2),
    );
    String chosenBranchId = state.branches.any((b) => b.id == emp.branchId)
        ? emp.branchId
        : (state.branches.firstOrNull?.id ?? emp.branchId);
    bool isActive = emp.isActive;
    EmployeeCommissionType commissionType = emp.commissionRule.type;
    final commissionValueCtrl = TextEditingController(
      text: emp.commissionRule.type == EmployeeCommissionType.percentOfSales
          ? (emp.commissionRule.rateBps / 100).toStringAsFixed(2)
          : emp.commissionRule.fixedMinor > 0
              ? (emp.commissionRule.fixedMinor / 100).toStringAsFixed(2)
              : '',
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('تعديل بيانات الموظف: ${emp.fullNameAr}'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (state.branches.isNotEmpty) ...[
                    DropdownButtonFormField<String>(
                      initialValue: chosenBranchId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'الفرع التابع له الموظف',
                      ),
                      items: state.branches
                          .map(
                            (b) => DropdownMenuItem<String>(
                              value: b.id,
                              child: Text(b.nameAr),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() => chosenBranchId = val);
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                  ],
                  TextField(
                    controller: nameCtrl,
                    decoration:
                        const InputDecoration(labelText: 'اسم الموظف الكامل'),
                  ),
                  TextField(
                    controller: jobCtrl,
                    decoration:
                        const InputDecoration(labelText: 'المسمى الوظيفي'),
                  ),
                  TextField(
                    controller: phoneCtrl,
                    decoration: const InputDecoration(labelText: 'رقم الجوال'),
                  ),
                  TextField(
                    controller: salaryCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'الراتب الأساسي الشهري (ر.س)',
                    ),
                  ),
                  DropdownButtonFormField<EmployeeCommissionType>(
                    initialValue: commissionType,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'عمولة المبيعات',
                    ),
                    items: EmployeeCommissionType.values
                        .map(
                          (t) => DropdownMenuItem<EmployeeCommissionType>(
                            value: t,
                            child: Text(t.labelAr),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() => commissionType = val);
                      }
                    },
                  ),
                  if (commissionType != EmployeeCommissionType.none) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: commissionValueCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: commissionType ==
                                EmployeeCommissionType.percentOfSales
                            ? 'نسبة العمولة % (مثال 2.5)'
                            : 'قيمة العمولة (ر.س) لكل فاتورة أو صنف',
                      ),
                    ),
                  ],
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: isActive,
                    onChanged: (val) => setDialogState(() => isActive = val),
                    title: const Text('موظف نشط'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final salaryMinor =
                    ((double.tryParse(salaryCtrl.text.trim()) ?? 0) * 100)
                        .round();
                final ok = await controller.updateEmployee(
                  existing: emp,
                  branchId: chosenBranchId,
                  fullNameAr: nameCtrl.text,
                  jobTitleAr: jobCtrl.text,
                  phone: phoneCtrl.text,
                  baseSalaryMinor: salaryMinor,
                  isActive: isActive,
                );
                if (!ok) return;
                final commissionValueMinor =
                    ((double.tryParse(commissionValueCtrl.text.trim()) ?? 0) *
                            100)
                        .round();
                final commissionSaved =
                    await controller.setEmployeeCommissionRule(
                  employee: emp,
                  type: commissionType,
                  rateBps: commissionValueMinor,
                  fixedMinor: commissionValueMinor,
                );
                if (commissionSaved && ctx.mounted) {
                  Navigator.of(ctx).pop();
                }
              },
              child: const Text('حفظ التعديلات'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAdvanceDialog(
    BuildContext context,
    EmployeesController controller,
    EmployeeEntity emp,
  ) async {
    final amountCtrl = TextEditingController(text: '500');
    final notesCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('صرف سلفة للموظف: ${emp.fullNameAr}'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'مبلغ السلفة النقدية (ر.س)'),
              ),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(labelText: 'ملاحظات السلفة'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              final minor =
                  ((double.tryParse(amountCtrl.text.trim()) ?? 0) * 100)
                      .round();
              final ok = await controller.recordAdvance(
                employeeId: emp.id,
                amountMinor: minor,
                notes: notesCtrl.text,
              );
              if (ok && ctx.mounted) {
                Navigator.of(ctx).pop();
              }
            },
            child: const Text('تأكيد صرف السلفة'),
          ),
        ],
      ),
    );
  }

  Future<void> _showSalaryDialog(
    BuildContext context,
    EmployeesController controller,
    EmployeeEntity emp,
  ) async {
    final periodCtrl = TextEditingController(
      text: DateTime.now().toIso8601String().substring(0, 7),
    );
    final grossCtrl = TextEditingController(
      text: (emp.baseSalaryMinor / 100.0).toStringAsFixed(2),
    );
    final advDeductCtrl = TextEditingController(
      text: (emp.outstandingAdvancesMinor / 100.0).toStringAsFixed(2),
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('صرف راتب الموظف: ${emp.fullNameAr}'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: periodCtrl,
                decoration: const InputDecoration(labelText: 'شهر الراتب (YYYY-MM)'),
              ),
              TextField(
                controller: grossCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'إجمالي الراتب (ر.س)'),
              ),
              TextField(
                controller: advDeductCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText:
                      'استقطاع السلف القائمة (المتاح: ${_formatMinor(emp.outstandingAdvancesMinor)})',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              final grossMinor =
                  ((double.tryParse(grossCtrl.text.trim()) ?? 0) * 100).round();
              final deductMinor =
                  ((double.tryParse(advDeductCtrl.text.trim()) ?? 0) * 100)
                      .round();
              final ok = await controller.disburseSalary(
                employeeId: emp.id,
                periodMonth: periodCtrl.text,
                grossSalaryMinor: grossMinor,
                advanceDeductedMinor: deductMinor,
              );
              if (ok && ctx.mounted) {
                Navigator.of(ctx).pop();
              }
            },
            child: const Text('تأكيد صرف الراتب'),
          ),
        ],
      ),
    );
  }
}
