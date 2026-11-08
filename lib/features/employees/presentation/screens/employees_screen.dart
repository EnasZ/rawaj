import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/features/employees/domain/entities/employee_entities.dart';
import 'package:bizflow/features/employees/presentation/controllers/employees_controller.dart';

class EmployeesScreen extends ConsumerWidget {
  const EmployeesScreen({super.key});

  String _formatMinor(int minor) => '${(minor / 100.0).toStringAsFixed(2)} ر.س';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(employeesControllerProvider);
    final controller = ref.read(employeesControllerProvider.notifier);

    return RawajBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: const Row(
            children: [
              RawajBrandHeader(compact: true),
              SizedBox(width: 12),
              Text(
                'الموظفون والحضور والرواتب والسلفيات',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              ),
            ],
          ),
          actions: [
            FilledButton.icon(
              onPressed: () => _showAddEmployeeDialog(context, controller),
              icon: const Icon(Icons.badge_outlined),
              label: const Text('موظف جديد'),
            ),
            const SizedBox(width: 16),
          ],
        ),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: RawajGlassCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('إجمالي الموظفين النشطين'),
                          const SizedBox(height: 6),
                          Text(
                            '${state.employees.length}',
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: RawajGlassCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('إجمالي الرواتب الأساسية الشهرية'),
                          const SizedBox(height: 6),
                          Text(
                            _formatMinor(state.totalMonthlyPayrollMinor),
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              color: RawajColors.royalBlue,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: RawajGlassCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('إجمالي السلفيات القائمة غير المسددة'),
                          const SizedBox(height: 6),
                          Text(
                            _formatMinor(state.totalOutstandingAdvancesMinor),
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFFD97706),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Employees Directory & Actions
                    Expanded(
                      flex: 6,
                      child: RawajGlassCard(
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
                                            return ListTile(
                                              title: Text(
                                                '${emp.fullNameAr} — ${emp.jobTitleAr} (${emp.code})',
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              subtitle: Text(
                                                'الراتب: ${_formatMinor(emp.baseSalaryMinor)} | سلف قائمة: ${_formatMinor(emp.outstandingAdvancesMinor)} | حالة اليوم: ${todayAtt?.status ?? "غير مسجل"}',
                                              ),
                                              trailing: Wrap(
                                                spacing: 6,
                                                children: [
                                                  OutlinedButton(
                                                    onPressed: () => controller
                                                        .markAttendance(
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
                      ),
                    ),
                    const SizedBox(width: 16),
                    // Recent Financial Transactions (Advances & Payroll)
                    Expanded(
                      flex: 5,
                      child: RawajGlassCard(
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
                                            tx.transactionType ==
                                                    'SALARY_PAYOUT'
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
                      ),
                    ),
                  ],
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
  ) async {
    final codeCtrl = TextEditingController(
      text: 'EMP-${DateTime.now().millisecondsSinceEpoch % 10000}',
    );
    final nameCtrl = TextEditingController();
    final jobCtrl = TextEditingController(text: 'كاشير / مبيعات');
    final phoneCtrl = TextEditingController();
    final salaryCtrl = TextEditingController(text: '4500');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة موظف جديد (بدون اشتراط حساب مستخدم)'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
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
                decoration: const InputDecoration(labelText: 'المسمى الوظيفي'),
              ),
              TextField(
                controller: phoneCtrl,
                decoration: const InputDecoration(labelText: 'رقم الجوال'),
              ),
              TextField(
                controller: salaryCtrl,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'الراتب الأساسي الشهري (ر.س)'),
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
              final salaryMinor =
                  ((double.tryParse(salaryCtrl.text.trim()) ?? 0) * 100)
                      .round();
              final ok = await controller.createEmployee(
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
