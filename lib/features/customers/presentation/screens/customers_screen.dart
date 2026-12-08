import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/features/customer_messaging/domain/services/customer_messaging.dart';
import 'package:bizflow/features/customer_messaging/presentation/widgets/customer_message_button.dart';
import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/services/refresh_connectivity_helper.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:bizflow/features/customers/domain/entities/customer_entities.dart';
import 'package:bizflow/features/customers/presentation/controllers/customers_controller.dart';

class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  String _invoiceStatusFilter = 'OPEN'; // ALL, OPEN, OVERDUE, DUE_TODAY

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  String _formatMinor(int minor, [String currency = 'ر.س']) {
    final val = (minor / 100.0).toStringAsFixed(2);
    return '$val $currency';
  }

  String _formatDate(int? epochMs) {
    if (epochMs == null) return 'غير محدد';
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final y = dt.year;
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _paymentStatusLabel(CustomerCreditInvoiceEntity inv) {
    if (inv.isPaid) return 'مسددة بالكامل';
    if (inv.paymentStatus == 'PARTIALLY_PAID' || inv.paidAmountMinor > 0) {
      return 'سداد جزئي';
    }
    return 'غير مسددة';
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(customersControllerProvider);
    final controller = ref.read(customersControllerProvider.notifier);
    final companyWorkspace = ref.watch(companyControllerProvider).valueOrNull;
    final user = ref.watch(authControllerProvider).valueOrNull;
    final accessContext = user?.toAccessContext();
    final isOwner = accessContext?.isOwner ?? false;
    final allBranches = companyWorkspace?.branches ?? const <BranchEntity>[];
    final permittedBranches = accessContext == null
        ? allBranches
        : allBranches
            .where((b) => accessContext.canAccessBranch(b.id))
            .toList();
    final currency =
        companyWorkspace?.activeCompany?.baseCurrency ?? 'ر.س';

    return RawajBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RawajAppBar(
                  title: 'إدارة العملاء والبيع الآجل وسندات القبض',
                  icon: Icons.people_alt_rounded,
                  module: RawajModule.customers,
                  onHomeTap: () => context.go(RouteNames.dashboard),
                  onRefreshWithOutcome: () => ref
                      .read(refreshConnectivityHelperProvider)
                      .runCheckedRefresh(
                        localReload: controller.refreshCustomersPreservingSelection,
                      ),
                  actions: [
                    RawajPrimaryButton(
                      label: 'عميل جديد',
                      icon: Icons.person_add_alt_1_rounded,
                      onPressed: () =>
                          _showCreateCustomerDialog(context, controller),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Alerts & Feedback Banners
                if (state.errorMessageAr != null) ...[
                  _buildBanner(
                    color: RawajColors.danger,
                    bg: RawajColors.dangerSoft,
                    icon: Icons.error_outline_rounded,
                    text: state.errorMessageAr!,
                  ),
                  const SizedBox(height: 8),
                ],
                if (state.successMessageAr != null) ...[
                  _buildBanner(
                    color: RawajColors.success,
                    bg: RawajColors.successSoft,
                    icon: Icons.check_circle_outline_rounded,
                    text: state.successMessageAr!,
                  ),
                  const SizedBox(height: 8),
                ],
                if (state.overdueInvoicesCount > 0 ||
                    state.dueTodayInvoicesCount > 0) ...[
                  _buildDueAlertBanner(state),
                  const SizedBox(height: 10),
                ],

                // Responsive KPI & Branch Filter Strip
                _buildKpiAndFilterHeader(
                  context: context,
                  state: state,
                  controller: controller,
                  permittedBranches: permittedBranches,
                  isOwner: isOwner,
                  currency: currency,
                ),
                const SizedBox(height: 10),

                // Consolidated Multi-Branch Receivables Summary (Owner / Multi-Branch)
                if (state.consolidatedSummary != null &&
                    state.consolidatedSummary!.byBranch.isNotEmpty) ...[
                  _buildConsolidatedSummaryStrip(
                    context,
                    state.consolidatedSummary!,
                    currency,
                  ),
                  const SizedBox(height: 10),
                ],

                // Module Tabs
                RawajGlassCard(
                  module: RawajModule.customers,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  child: TabBar(
                    controller: _tabController,
                    isScrollable: true,
                    tabs: [
                      Tab(
                        icon: const Icon(Icons.groups_rounded, size: 18),
                        text: 'دليل العملاء وكشف الحساب (${state.customers.length})',
                      ),
                      Tab(
                        icon: const Icon(Icons.event_note_rounded, size: 18),
                        text:
                            'فواتير الآجل وتواريخ الاستحقاق (${state.creditInvoices.length})',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildCustomersAndStatementTab(
                        context: context,
                        state: state,
                        controller: controller,
                        permittedBranches: permittedBranches,
                        currency: currency,
                      ),
                      _buildCreditInvoicesTab(
                        context: context,
                        state: state,
                        controller: controller,
                        currency: currency,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBanner({
    required Color color,
    required Color bg,
    required IconData icon,
    required String text,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: RawajRadius.circularSm,
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDueAlertBanner(CustomersState state) {
    final parts = <String>[];
    if (state.overdueInvoicesCount > 0) {
      parts.add('${state.overdueInvoicesCount} فاتورة متأخرة عن السداد');
    }
    if (state.dueTodayInvoicesCount > 0) {
      parts.add('${state.dueTodayInvoicesCount} فاتورة تستحق اليوم');
    }
    final isDanger = state.overdueInvoicesCount > 0;
    final color = isDanger ? RawajColors.danger : RawajColors.warning;
    final bg = isDanger ? RawajColors.dangerSoft : RawajColors.warningSoft;

    return InkWell(
      onTap: () {
        setState(() {
          _invoiceStatusFilter =
              state.overdueInvoicesCount > 0 ? 'OVERDUE' : 'DUE_TODAY';
        });
        _tabController.animateTo(1);
      },
      borderRadius: RawajRadius.circularSm,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: RawajRadius.circularSm,
          border: Border.all(color: color, width: 1.2),
        ),
        child: Row(
          children: [
            Icon(Icons.notifications_active_rounded, color: color, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'تنبيه المستحقات الآجلة: ${parts.join(' • ')} — اضغط للمراجعة والتحصيل',
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ),
            Icon(Icons.arrow_forward_ios_rounded, size: 14, color: color),
          ],
        ),
      ),
    );
  }

  Widget _buildKpiAndFilterHeader({
    required BuildContext context,
    required CustomersState state,
    required CustomersController controller,
    required List<BranchEntity> permittedBranches,
    required bool isOwner,
    required String currency,
  }) {
    final currentBranchValue = state.selectedBranchIdFilter != null &&
            permittedBranches.any((b) => b.id == state.selectedBranchIdFilter)
        ? state.selectedBranchIdFilter
        : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 760;
        final kpiCards = [
          _buildKpiTile(
            label: 'العملاء النشطين',
            value: '${state.customers.length}',
            color: RawajColors.navy,
          ),
          _buildKpiTile(
            label: 'إجمالي الذمم المستحقة',
            value: _formatMinor(state.totalReceivablesMinor, currency),
            color: RawajColors.warning,
          ),
          _buildKpiTile(
            label: 'فواتير متأخرة / تستحق اليوم',
            value:
                '${state.overdueInvoicesCount} متأخرة • ${state.dueTodayInvoicesCount} اليوم',
            color: state.overdueInvoicesCount > 0
                ? RawajColors.danger
                : RawajColors.success,
          ),
          _buildKpiTile(
            label: 'سندات القبض المسجلة',
            value: '${state.recentReceipts.length}',
            color: RawajColors.success,
          ),
        ];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isNarrow)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: kpiCards
                    .map((w) => SizedBox(
                          width: (constraints.maxWidth - 8) / 2,
                          child: w,
                        ))
                    .toList(),
              )
            else
              Row(
                children: [
                  for (int i = 0; i < kpiCards.length; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: kpiCards[i]),
                  ],
                ],
              ),
            const SizedBox(height: 10),
            RawajGlassCard(
              module: RawajModule.customers,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: isNarrow ? constraints.maxWidth - 28 : 300,
                    child: RawajSearchField(
                      controller: _searchController,
                      hintText: 'ابحث باسم العميل، الكود، أو رقم الجوال...',
                      onSubmitted: (val) =>
                          controller.loadCustomers(searchQuery: val),
                      onClear: () {
                        _searchController.clear();
                        controller.loadCustomers(searchQuery: '');
                      },
                    ),
                  ),
                  if (permittedBranches.isNotEmpty)
                    SizedBox(
                      width: isNarrow ? constraints.maxWidth - 28 : 260,
                      child: DropdownButtonFormField<String?>(
                        isExpanded: true,
                        initialValue: currentBranchValue,
                        decoration: const InputDecoration(
                          labelText: 'تصفية حسب الفرع',
                          prefixIcon:
                              Icon(Icons.store_mall_directory_outlined, size: 18),
                          isDense: true,
                        ),
                        items: [
                          if (isOwner)
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text(
                                'جميع الفروع (تقرير مجمع للمالك)',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ...permittedBranches.map(
                            (b) => DropdownMenuItem<String?>(
                              value: b.id,
                              child: Text(
                                b.nameAr,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (branchId) {
                          controller.selectBranchFilter(branchId);
                        },
                      ),
                    ),
                  FilledButton.icon(
                    onPressed: () => controller.loadCustomers(
                      searchQuery: _searchController.text,
                    ),
                    icon: const Icon(Icons.search_rounded, size: 18),
                    label: const Text('بحث'),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildKpiTile({
    required String label,
    required String value,
    required Color color,
  }) {
    return RawajGlassCard(
      module: RawajModule.customers,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: Colors.blueGrey),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConsolidatedSummaryStrip(
    BuildContext context,
    OwnerConsolidatedReceivablesSummaryEntity summary,
    String currency,
  ) {
    return RawajGlassCard(
      module: RawajModule.customers,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.analytics_outlined,
                  size: 17, color: RawajColors.navy),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'ملخص الذمم المدينة المجمع للفروع — المفتوح: ${_formatMinor(summary.totalOpenMinor, currency)} (${summary.openCreditInvoicesCount} فاتورة) • المتأخر: ${_formatMinor(summary.overdueAmountMinor, currency)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final b in summary.byBranch)
                  Container(
                    margin: const EdgeInsetsDirectional.only(end: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: b.overdueCount > 0
                          ? RawajColors.dangerSoft
                          : RawajColors.infoSoft,
                      borderRadius: RawajRadius.circularSm,
                      border: Border.all(
                        color: (b.overdueCount > 0
                                ? RawajColors.danger
                                : RawajColors.blue)
                            .withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      '${b.branchNameAr}: ${_formatMinor(b.remainingMinor, currency)} (${b.openInvoicesCount} فاتورة'
                      '${b.overdueCount > 0 ? " • ${b.overdueCount} متأخرة" : ""})',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: b.overdueCount > 0
                            ? RawajColors.danger
                            : RawajColors.navy,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 1: CUSTOMERS LIST + STATEMENT & BRANCH CREDIT LIMITS
  // ===========================================================================

  Widget _buildCustomersAndStatementTab({
    required BuildContext context,
    required CustomersState state,
    required CustomersController controller,
    required List<BranchEntity> permittedBranches,
    required String currency,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 820;

        final customersListCard = RawajGlassCard(
          module: RawajModule.customers,
          padding: const EdgeInsets.all(10),
          child: state.isLoading
              ? const Center(child: CircularProgressIndicator())
              : state.customers.isEmpty
                  ? const Center(
                      child: Text('لا يوجد عملاء مسجلون حالياً.'),
                    )
                  : ListView.separated(
                      itemCount: state.customers.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, idx) {
                        final c = state.customers[idx];
                        final isSelected =
                            state.selectedStatement?.customer.id == c.id;
                        return ListTile(
                          selected: isSelected,
                          title: Text(
                            '${c.nameAr} (${c.code})',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            'جوال: ${c.phone ?? "-"} | حد الائتمان: ${_formatMinor(c.creditLimitMinor, currency)} | مدة السداد: ${c.paymentTermsDays} يوم',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  const Text(
                                    'الرصيد المستحق',
                                    style: TextStyle(fontSize: 11),
                                  ),
                                  Text(
                                    _formatMinor(
                                      c.currentBalanceMinor,
                                      currency,
                                    ),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: c.currentBalanceMinor > 0
                                          ? RawajColors.warning
                                          : RawajColors.success,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(width: 6),
                              CustomerMessageButton.forPhone(
                                phone: c.phone,
                                template:
                                    CustomerMessageTemplate.paymentReminder,
                                buildMessage: (shopName) =>
                                    CustomerMessaging.balanceReminderMessage(
                                  shopName: shopName,
                                  customerName: c.nameAr,
                                  balanceMinor: c.currentBalanceMinor,
                                  currency: currency,
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'تسجيل سند قبض',
                                icon: const Icon(
                                  Icons.payments_outlined,
                                  color: RawajColors.success,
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
                          onTap: () => controller.loadCustomerStatement(c.id),
                        );
                      },
                    ),
        );

        final statementCard = RawajGlassCard(
          module: RawajModule.customers,
          padding: const EdgeInsets.all(14),
          child: state.selectedStatement == null
              ? const Center(
                  child: Text(
                    'اختر عميلاً من القائمة لعرض كشف الحساب التفصيلي وحدود الائتمان حسب الفرع.',
                    textAlign: TextAlign.center,
                  ),
                )
              : _buildStatementPanel(
                  context: context,
                  state: state,
                  statement: state.selectedStatement!,
                  controller: controller,
                  permittedBranches: permittedBranches,
                  currency: currency,
                ),
        );

        if (isWide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 5, child: customersListCard),
              const SizedBox(width: 12),
              Expanded(flex: 6, child: statementCard),
            ],
          );
        }

        return Column(
          children: [
            Expanded(flex: 5, child: customersListCard),
            const SizedBox(height: 10),
            Expanded(flex: 6, child: statementCard),
          ],
        );
      },
    );
  }

  Widget _buildStatementPanel({
    required BuildContext context,
    required CustomersState state,
    required CustomerAccountStatement statement,
    required CustomersController controller,
    required List<BranchEntity> permittedBranches,
    required String currency,
  }) {
    final c = statement.customer;
    final customerOpenInvoices = state.creditInvoices
        .where((i) => i.customerId == c.id && !i.isPaid)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'كشف حساب العميل: ${c.nameAr} (${c.code})',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800),
                ),
                Text(
                  'الفواتير: ${_formatMinor(c.totalInvoicedMinor, currency)} | المسدد: ${_formatMinor(c.totalPaidMinor, currency)} | المتبقي: ${_formatMinor(c.currentBalanceMinor, currency)} | نقاط الولاء: ${c.loyaltyPoints}',
                  style: const TextStyle(fontSize: 12.5, color: Colors.blueGrey),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _showBranchCreditLimitsDialog(
                    context,
                    controller,
                    c,
                    permittedBranches,
                    currency,
                  ),
                  icon: const Icon(Icons.tune_rounded, size: 17),
                  label: const Text('حدود الائتمان بالفروع'),
                ),
                if (c.currentBalanceMinor > 0)
                  FilledButton.icon(
                    onPressed: () => _showRecordReceiptDialog(
                      context,
                      controller,
                      c,
                    ),
                    icon: const Icon(Icons.payments_outlined, size: 17),
                    label: const Text('سند قبض'),
                  ),
              ],
            ),
          ],
        ),
        if (state.selectedCustomerBranchLimits.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final lim in state.selectedCustomerBranchLimits)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: lim.isCreditAllowed
                        ? RawajColors.infoSoft
                        : RawajColors.dangerSoft,
                    borderRadius: RawajRadius.circularXs,
                  ),
                  child: Text(
                    lim.isCreditAllowed
                        ? '${lim.branchNameAr}: حد ${_formatMinor(lim.creditLimitMinor, currency)} (${lim.paymentTermsDays} يوم)'
                        : '${lim.branchNameAr}: الآجل معطل',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: lim.isCreditAllowed
                          ? RawajColors.navy
                          : RawajColors.danger,
                    ),
                  ),
                ),
            ],
          ),
        ],
        if (customerOpenInvoices.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'فواتير آجلة مفتوحة لهذا العميل (${customerOpenInvoices.length}):',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 78,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: customerOpenInvoices.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final inv = customerOpenInvoices[idx];
                final badgeColor = inv.isOverdue
                    ? RawajColors.danger
                    : (inv.isDueToday
                        ? RawajColors.warning
                        : RawajColors.blue);
                return Container(
                  width: 240,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.08),
                    borderRadius: RawajRadius.circularSm,
                    border: Border.all(
                      color: badgeColor.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              inv.invoiceNumber,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          Text(
                            'استحقاق: ${_formatDate(inv.dueDate)}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: badgeColor,
                            ),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'متبقي: ${_formatMinor(inv.remainingAmountMinor, inv.currencyCode)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                          InkWell(
                            onTap: () => _showRecordReceiptDialog(
                              context,
                              controller,
                              c,
                              invoice: inv,
                            ),
                            child: Text(
                              'تحصيل',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 12,
                                color: badgeColor,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
        const Divider(height: 18),
        const Text(
          'حركات دفتر الأستاذ للعميل (Customer Ledger)',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: statement.entries.isEmpty
              ? const Center(
                  child: Text('لا توجد حركات مالية مسجلة لهذا العميل.'),
                )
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
                      subtitle: Text(
                        '${_formatDate(e.createdAt)}${e.notes != null && e.notes!.isNotEmpty ? " • ${e.notes}" : ""}',
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            e.debitMinor > 0
                                ? '+ مدين: ${_formatMinor(e.debitMinor, currency)}'
                                : '- دائن: ${_formatMinor(e.creditMinor, currency)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: e.debitMinor > 0
                                  ? RawajColors.warning
                                  : RawajColors.success,
                            ),
                          ),
                          Text(
                            'الرصيد بعد الحركة: ${_formatMinor(e.balanceAfterMinor, currency)}',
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

  // ===========================================================================
  // TAB 2: CREDIT INVOICES, DUE DATES & PARTIAL COLLECTION
  // ===========================================================================

  Widget _buildCreditInvoicesTab({
    required BuildContext context,
    required CustomersState state,
    required CustomersController controller,
    required String currency,
  }) {
    final filtered = state.creditInvoices.where((inv) {
      switch (_invoiceStatusFilter) {
        case 'OPEN':
          return !inv.isPaid;
        case 'OVERDUE':
          return inv.isOverdue;
        case 'DUE_TODAY':
          return inv.isDueToday;
        default:
          return true;
      }
    }).toList();

    return RawajGlassCard(
      module: RawajModule.customers,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: Text('غير مسددة (${state.creditInvoices.where((i) => !i.isPaid).length})'),
                selected: _invoiceStatusFilter == 'OPEN',
                onSelected: (_) =>
                    setState(() => _invoiceStatusFilter = 'OPEN'),
              ),
              ChoiceChip(
                label: Text('متأخرة (${state.overdueInvoicesCount})'),
                selected: _invoiceStatusFilter == 'OVERDUE',
                onSelected: (_) =>
                    setState(() => _invoiceStatusFilter = 'OVERDUE'),
              ),
              ChoiceChip(
                label: Text('تستحق اليوم (${state.dueTodayInvoicesCount})'),
                selected: _invoiceStatusFilter == 'DUE_TODAY',
                onSelected: (_) =>
                    setState(() => _invoiceStatusFilter = 'DUE_TODAY'),
              ),
              ChoiceChip(
                label: Text('جميع الفواتير الآجلة (${state.creditInvoices.length})'),
                selected: _invoiceStatusFilter == 'ALL',
                onSelected: (_) =>
                    setState(() => _invoiceStatusFilter = 'ALL'),
              ),
            ],
          ),
          const Divider(height: 16),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Text('لا توجد فواتير آجلة مطابقة للتصفية الحالية.'),
                  )
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, idx) {
                      final inv = filtered[idx];
                      final statusColor = inv.isPaid
                          ? RawajColors.success
                          : (inv.isOverdue
                              ? RawajColors.danger
                              : (inv.isDueToday
                                  ? RawajColors.warning
                                  : RawajColors.blue));

                      final matchingCustomer = state.customers
                          .where((c) => c.id == inv.customerId)
                          .firstOrNull;

                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: statusColor.withValues(alpha: 0.14),
                          child: Icon(
                            inv.isPaid
                                ? Icons.verified_rounded
                                : (inv.isOverdue
                                    ? Icons.warning_amber_rounded
                                    : Icons.event_available_rounded),
                            color: statusColor,
                          ),
                        ),
                        title: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '${inv.invoiceNumber} — ${inv.customerNameAr}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.12),
                                borderRadius: RawajRadius.circularXs,
                              ),
                              child: Text(
                                inv.isOverdue
                                    ? 'متأخرة ${inv.daysOverdue} يوم'
                                    : (inv.isDueToday
                                        ? 'تستحق اليوم'
                                        : _paymentStatusLabel(inv)),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: statusColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Text(
                          'الفرع: ${inv.branchNameAr} | تاريخ الاستحقاق: ${_formatDate(inv.dueDate)} | '
                          'الإجمالي: ${_formatMinor(inv.netTotalMinor, inv.currencyCode)} | '
                          'المسدد: ${_formatMinor(inv.paidAmountMinor, inv.currencyCode)} | '
                          'المتبقي: ${_formatMinor(inv.remainingAmountMinor, inv.currencyCode)}',
                        ),
                        trailing: Wrap(
                          spacing: 6,
                          children: [
                            OutlinedButton(
                              onPressed: () {
                                controller.loadCustomerStatement(inv.customerId);
                                _tabController.animateTo(0);
                              },
                              child: const Text('كشف العميل'),
                            ),
                            if (!inv.isPaid)
                              FilledButton.icon(
                                onPressed: () {
                                  final cust = matchingCustomer ??
                                      CustomerEntity(
                                        id: inv.customerId,
                                        companyId: inv.companyId,
                                        branchId: inv.branchId,
                                        code: '-',
                                        nameAr: inv.customerNameAr,
                                        currencyCode: inv.currencyCode,
                                        currentBalanceMinor:
                                            inv.remainingAmountMinor,
                                        createdAt: inv.createdAt,
                                        updatedAt: inv.createdAt,
                                      );
                                  _showRecordReceiptDialog(
                                    context,
                                    controller,
                                    cust,
                                    invoice: inv,
                                  );
                                },
                                icon: const Icon(Icons.payments_outlined,
                                    size: 16),
                                label: const Text('تحصيل / سداد جزئي'),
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
  }

  // ===========================================================================
  // DIALOGS
  // ===========================================================================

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
    final termsCtrl = TextEditingController(text: '30');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة عميل جديد'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: codeCtrl,
                  decoration: const InputDecoration(labelText: 'كود العميل'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: nameCtrl,
                  decoration:
                      const InputDecoration(labelText: 'اسم العميل بالعربية'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phoneCtrl,
                  decoration: const InputDecoration(labelText: 'رقم الجوال'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: limitCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'حد الائتمان المسموح (ر.س)',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: termsCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'مدة السداد الافتراضية (أيام)',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: openingCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'الرصيد الافتتاحي (ر.س)',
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
              final limitMinor =
                  ((double.tryParse(limitCtrl.text.trim()) ?? 0) * 100).round();
              final openingMinor =
                  ((double.tryParse(openingCtrl.text.trim()) ?? 0) * 100)
                      .round();
              final termsDays = int.tryParse(termsCtrl.text.trim()) ?? 30;
              final ok = await controller.createCustomer(
                code: codeCtrl.text,
                nameAr: nameCtrl.text,
                phone: phoneCtrl.text,
                creditLimitMinor: limitMinor,
                openingBalanceMinor: openingMinor,
                paymentTermsDays: termsDays < 0 ? 30 : termsDays,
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
    CustomerEntity customer, {
    CustomerCreditInvoiceEntity? invoice,
  }) async {
    final maxMinor = invoice?.remainingAmountMinor ?? customer.currentBalanceMinor;
    final amountCtrl = TextEditingController(
      text: (maxMinor / 100.0).toStringAsFixed(2),
    );
    final notesCtrl = TextEditingController(
      text: invoice != null ? 'سداد على الفاتورة ${invoice.invoiceNumber}' : '',
    );
    String paymentMethod = 'CASH';

    final user = ref.read(authControllerProvider).valueOrNull;
    final branchId = invoice?.branchId ??
        user?.defaultBranchId ??
        (user != null && user.assignedBranchIds.isNotEmpty
            ? user.assignedBranchIds.first
            : '');

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
            invoice != null
                ? 'تحصيل فاتورة آجلة: ${invoice.invoiceNumber}'
                : 'سند قبض من العميل: ${customer.nameAr}',
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (invoice != null) ...[
                  Text(
                    'العميل: ${customer.nameAr} | الفرع: ${invoice.branchNameAr}',
                    style: const TextStyle(fontSize: 13),
                  ),
                  Text(
                    'تاريخ الاستحقاق: ${_formatDate(invoice.dueDate)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: invoice.isOverdue
                          ? RawajColors.danger
                          : RawajColors.navy,
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  invoice != null
                      ? 'المبلغ المتبقي على الفاتورة: ${_formatMinor(invoice.remainingAmountMinor, invoice.currencyCode)}'
                      : 'الرصيد المستحق حالياً: ${_formatMinor(customer.currentBalanceMinor, customer.currencyCode)}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: paymentMethod,
                  decoration: const InputDecoration(
                    labelText: 'طريقة السداد',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'CASH', child: Text('نقدي')),
                    DropdownMenuItem(value: 'CARD', child: Text('شبكة / بطاقة')),
                    DropdownMenuItem(
                      value: 'BANK_TRANSFER',
                      child: Text('تحويل بنكي'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setDialogState(() => paymentMethod = v);
                    }
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'المبلغ المقبوض (يدعم السداد الجزئي)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  decoration:
                      const InputDecoration(labelText: 'بيان / ملاحظات السند'),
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
                  salesInvoiceId: invoice?.invoiceId,
                  amountMinor: amountMinor,
                  paymentMethod: paymentMethod,
                  notes: notesCtrl.text,
                );
                if (ok && ctx.mounted) {
                  Navigator.of(ctx).pop();
                }
              },
              child: const Text('تأكيد السداد'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showBranchCreditLimitsDialog(
    BuildContext context,
    CustomersController controller,
    CustomerEntity customer,
    List<BranchEntity> branches,
    String currency,
  ) async {
    if (branches.isEmpty) return;
    await controller.loadCustomerBranchCreditLimits(customer.id);
    if (!context.mounted) return;

    final existingLimits =
        ref.read(customersControllerProvider).selectedCustomerBranchLimits;
    String selectedBranchId = branches.first.id;

    CustomerBranchCreditLimitEntity? findLimit(String branchId) =>
        existingLimits.where((l) => l.branchId == branchId).firstOrNull;

    final firstLim = findLimit(selectedBranchId);
    bool isCreditAllowed = firstLim?.isCreditAllowed ?? true;
    final limitCtrl = TextEditingController(
      text: ((firstLim?.creditLimitMinor ?? customer.creditLimitMinor) / 100.0)
          .toStringAsFixed(0),
    );
    final termsCtrl = TextEditingController(
      text: '${firstLim?.paymentTermsDays ?? customer.paymentTermsDays}',
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('حد ائتمان العميل حسب الفرع: ${customer.nameAr}'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: selectedBranchId,
                  decoration: const InputDecoration(labelText: 'الفرع'),
                  items: branches
                      .map(
                        (b) => DropdownMenuItem(
                          value: b.id,
                          child: Text(b.nameAr, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (val) {
                    if (val == null) return;
                    final lim = findLimit(val);
                    setDialogState(() {
                      selectedBranchId = val;
                      isCreditAllowed = lim?.isCreditAllowed ?? true;
                      limitCtrl.text =
                          ((lim?.creditLimitMinor ?? customer.creditLimitMinor) /
                                  100.0)
                              .toStringAsFixed(0);
                      termsCtrl.text =
                          '${lim?.paymentTermsDays ?? customer.paymentTermsDays}';
                    });
                  },
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('السماح بالبيع الآجل لهذا العميل في الفرع'),
                  value: isCreditAllowed,
                  onChanged: (v) => setDialogState(() => isCreditAllowed = v),
                ),
                TextField(
                  controller: limitCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'الحد الائتماني داخل الفرع ($currency)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: termsCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'مدة الاستحقاق المخصصة داخل الفرع (أيام)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق'),
            ),
            FilledButton(
              onPressed: () async {
                final limitMinor =
                    ((double.tryParse(limitCtrl.text.trim()) ?? 0) * 100)
                        .round();
                final termsDays = int.tryParse(termsCtrl.text.trim()) ?? 30;
                final ok = await controller.upsertCustomerBranchCreditLimit(
                  branchId: selectedBranchId,
                  customerId: customer.id,
                  isCreditAllowed: isCreditAllowed,
                  creditLimitMinor: limitMinor,
                  paymentTermsDays: termsDays < 0 ? 30 : termsDays,
                );
                if (ok && ctx.mounted) {
                  Navigator.of(ctx).pop();
                }
              },
              child: const Text('حفظ إعداد الفرع'),
            ),
          ],
        ),
      ),
    );
  }
}
