import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/customers/domain/entities/customer_entities.dart';
import 'package:bizflow/features/customers/presentation/controllers/customers_controller.dart';

class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _formatMinor(int minor, [String currency = 'ر.س']) {
    final val = (minor / 100.0).toStringAsFixed(2);
    return '$val $currency';
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(customersControllerProvider);
    final controller = ref.read(customersControllerProvider.notifier);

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
                'إدارة العملاء والبيع الآجل وسندات القبض',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              ),
            ],
          ),
          actions: [
            FilledButton.icon(
              onPressed: () => _showCreateCustomerDialog(context, controller),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('عميل جديد'),
            ),
            const SizedBox(width: 16),
          ],
        ),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              // Summary KPI Strip
              Row(
                children: [
                  Expanded(
                    child: RawajGlassCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'إجمالي العملاء النشطين',
                            style: TextStyle(fontSize: 13, color: Colors.blueGrey),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${state.customers.length}',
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
                          const Text(
                            'إجمالي الذمم المدينة المستحقة (الآجل)',
                            style: TextStyle(fontSize: 13, color: Colors.blueGrey),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _formatMinor(state.totalReceivablesMinor),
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
                  const SizedBox(width: 12),
                  Expanded(
                    child: RawajGlassCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'عدد سندات القبض المسجلة',
                            style: TextStyle(fontSize: 13, color: Colors.blueGrey),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${state.recentReceipts.length}',
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF0E9F6E),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Search & Filter Bar
              RawajGlassCard(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    const Icon(Icons.search_rounded),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        decoration: const InputDecoration(
                          hintText: 'ابحث باسم العميل، الكود، أو رقم الجوال...',
                          border: InputBorder.none,
                        ),
                        onSubmitted: (val) =>
                            controller.loadCustomers(searchQuery: val),
                      ),
                    ),
                    IconButton(
                      onPressed: () => controller.loadCustomers(
                        searchQuery: _searchController.text,
                      ),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Main Master-Detail Content
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Customers List
                    Expanded(
                      flex: 5,
                      child: RawajGlassCard(
                        padding: const EdgeInsets.all(12),
                        child: state.isLoading
                            ? const Center(child: CircularProgressIndicator())
                            : state.customers.isEmpty
                                ? const Center(
                                    child: Text('لا يوجد عملاء مسجلون حالياً.'),
                                  )
                                : ListView.separated(
                                    itemCount: state.customers.length,
                                    separatorBuilder: (_, __) =>
                                        const Divider(height: 1),
                                    itemBuilder: (context, idx) {
                                      final c = state.customers[idx];
                                      final isSelected = state
                                              .selectedStatement?.customer.id ==
                                          c.id;
                                      return ListTile(
                                        selected: isSelected,
                                        title: Text(
                                          '${c.nameAr} (${c.code})',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        subtitle: Text(
                                          'جوال: ${c.phone ?? "-"} | حد الائتمان: ${_formatMinor(c.creditLimitMinor)}',
                                        ),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.end,
                                              children: [
                                                const Text(
                                                  'الرصيد المستحق',
                                                  style: TextStyle(fontSize: 11),
                                                ),
                                                Text(
                                                  _formatMinor(
                                                    c.currentBalanceMinor,
                                                  ),
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    color: c.currentBalanceMinor >
                                                            0
                                                        ? const Color(0xFFD97706)
                                                        : const Color(0xFF0E9F6E),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(width: 8),
                                            IconButton(
                                              tooltip: 'تسجيل سند قبض',
                                              icon: const Icon(
                                                Icons.payments_outlined,
                                                color: Color(0xFF0E9F6E),
                                              ),
                                              onPressed: c.currentBalanceMinor > 0
                                                  ? () => _showRecordReceiptDialog(
                                                        context,
                                                        controller,
                                                        c,
                                                      )
                                                  : null,
                                            ),
                                          ],
                                        ),
                                        onTap: () => controller
                                            .loadCustomerStatement(c.id),
                                      );
                                    },
                                  ),
                      ),
                    ),
                    const SizedBox(width: 16),

                    // Customer Statement Panel
                    Expanded(
                      flex: 6,
                      child: RawajGlassCard(
                        padding: const EdgeInsets.all(16),
                        child: state.selectedStatement == null
                            ? const Center(
                                child: Text(
                                  'اختر عميلاً من القائمة لعرض كشف الحساب التفصيلي وسندات القبض.',
                                ),
                              )
                            : _buildStatementPanel(state.selectedStatement!),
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

  Widget _buildStatementPanel(CustomerAccountStatement statement) {
    final c = statement.customer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'كشف حساب العميل: ${c.nameAr} (${c.code})',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          'إجمالي الفواتير الآجلة: ${_formatMinor(c.totalInvoicedMinor)} | إجمالي المسدد: ${_formatMinor(c.totalPaidMinor)} | الرصيد الحالي: ${_formatMinor(c.currentBalanceMinor)}',
          style: const TextStyle(fontSize: 13, color: Colors.blueGrey),
        ),
        const Divider(height: 24),
        const Text(
          'حركات دفتر الأستاذ للعميل (Customer Ledger)',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: statement.entries.isEmpty
              ? const Center(child: Text('لا توجد حركات مالية مسجلة لهذا العميل.'))
              : ListView.separated(
                  itemCount: statement.entries.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, idx) {
                    final e = statement.entries[idx];
                    return ListTile(
                      dense: true,
                      title: Text(
                        '${e.referenceNumber} — ${e.entryType}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(e.notes ?? ''),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            e.debitMinor > 0
                                ? '+ مدين: ${_formatMinor(e.debitMinor)}'
                                : '- دائن: ${_formatMinor(e.creditMinor)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: e.debitMinor > 0
                                  ? const Color(0xFFD97706)
                                  : const Color(0xFF0E9F6E),
                            ),
                          ),
                          Text(
                            'الرصيد بعد الحركة: ${_formatMinor(e.balanceAfterMinor)}',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _showCreateCustomerDialog(
    BuildContext context,
    CustomersController controller,
  ) async {
    final codeCtrl = TextEditingController(
      text: 'CUST-${DateTime.now().millisecondsSinceEpoch % 10000}',
    );
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final limitCtrl = TextEditingController(text: '5000');
    final openingCtrl = TextEditingController(text: '0');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة عميل جديد'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: codeCtrl,
                decoration: const InputDecoration(labelText: 'كود العميل'),
              ),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'اسم العميل بالعربية'),
              ),
              TextField(
                controller: phoneCtrl,
                decoration: const InputDecoration(labelText: 'رقم الجوال'),
              ),
              TextField(
                controller: limitCtrl,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'حد الائتمان المسموح (ر.س)'),
              ),
              TextField(
                controller: openingCtrl,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'الرصيد الافتتاحي (ر.س)'),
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
              final limitMinor =
                  ((double.tryParse(limitCtrl.text.trim()) ?? 0) * 100).round();
              final openingMinor =
                  ((double.tryParse(openingCtrl.text.trim()) ?? 0) * 100)
                      .round();
              final ok = await controller.createCustomer(
                code: codeCtrl.text,
                nameAr: nameCtrl.text,
                phone: phoneCtrl.text,
                creditLimitMinor: limitMinor,
                openingBalanceMinor: openingMinor,
              );
              if (ok && ctx.mounted) {
                Navigator.of(ctx).pop();
              }
            },
            child: const Text('حفظ العميل'),
          ),
        ],
      ),
    );
  }

  Future<void> _showRecordReceiptDialog(
    BuildContext context,
    CustomersController controller,
    CustomerEntity customer,
  ) async {
    final amountCtrl = TextEditingController(
      text: (customer.currentBalanceMinor / 100.0).toStringAsFixed(2),
    );
    final notesCtrl = TextEditingController();
    final user = ref.read(authControllerProvider).valueOrNull;
    final branchId = user?.defaultBranchId ??
        (user != null && user.assignedBranchIds.isNotEmpty
            ? user.assignedBranchIds.first
            : '');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('سند قبض من العميل: ${customer.nameAr}'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'الرصيد المستحق حالياً: ${_formatMinor(customer.currentBalanceMinor)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'المبلغ المقبوض نقداً (ر.س)'),
              ),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(labelText: 'بيان / ملاحظات السند'),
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
              final amountMinor =
                  ((double.tryParse(amountCtrl.text.trim()) ?? 0) * 100)
                      .round();
              final ok = await controller.recordCustomerReceipt(
                branchId: branchId,
                customerId: customer.id,
                amountMinor: amountMinor,
                notes: notesCtrl.text,
              );
              if (ok && ctx.mounted) {
                Navigator.of(ctx).pop();
              }
            },
            child: const Text('تأكيد سند القبض'),
          ),
        ],
      ),
    );
  }
}
