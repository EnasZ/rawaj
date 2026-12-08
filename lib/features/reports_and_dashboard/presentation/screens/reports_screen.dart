import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/services/refresh_connectivity_helper.dart';
import 'package:bizflow/core/theme/design_tokens.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_button.dart';
import 'package:bizflow/core/widgets/biz_state_views.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/entities/report_entities.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/services/i_report_export_service.dart';
import 'package:bizflow/features/reports_and_dashboard/presentation/controllers/reports_controller.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 8, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  String _fmtMoney(int minor, [String currency = 'ر.س']) {
    return ReportExportServiceImpl.formatMinorCurrency(minor, currency);
  }

  String _fmtQty(int scaled) {
    return ReportExportServiceImpl.formatScaledQty(scaled);
  }

  String _fmtDateTime(int epochMs) {
    final d = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return '$y-$m-$day $hh:$mm';
  }

  Future<void> _pickCustomDateRange(
    BuildContext context,
    ReportsDashboardState dashboardState,
  ) async {
    final now = DateTime.now();
    final initialStart = dashboardState.filter.fromEpochMs != null
        ? DateTime.fromMillisecondsSinceEpoch(
            dashboardState.filter.fromEpochMs!,
          )
        : now.subtract(const Duration(days: 30));
    final initialEnd = dashboardState.filter.toEpochMs != null
        ? DateTime.fromMillisecondsSinceEpoch(dashboardState.filter.toEpochMs!)
        : now;

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(now.year + 2, 12, 31),
      initialDateRange: DateTimeRange(
        start: initialStart.isAfter(initialEnd) ? initialEnd : initialStart,
        end: initialEnd,
      ),
      helpText: 'اختر النطاق الزمني للتقارير',
      saveText: 'تطبيق النطاق',
    );

    if (picked != null) {
      final startMs = DateTime(
        picked.start.year,
        picked.start.month,
        picked.start.day,
      ).millisecondsSinceEpoch;
      final endMs = DateTime(
        picked.end.year,
        picked.end.month,
        picked.end.day,
        23,
        59,
        59,
        999,
      ).millisecondsSinceEpoch;

      await ref
          .read(reportsDashboardControllerProvider.notifier)
          .setCustomDateRange(fromEpochMs: startMs, toEpochMs: endMs);
    }
  }

  void _showExportAndPrintDialog(
    BuildContext context,
    ComprehensiveBusinessReportBundle bundle,
  ) {
    final exportService = ref.read(reportExportServiceProvider);
    final printableDoc = exportService.buildPrintableReportDocument(bundle);
    final csvContent = exportService.exportBundleToCsv(bundle);
    final jsonContent = exportService.exportBundleToJson(bundle);

    showDialog<void>(
      context: context,
      builder: (ctx) => DefaultTabController(
        length: 3,
        child: Dialog(
          insetPadding: const EdgeInsets.all(BizDesignTokens.spaceLg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960, maxHeight: 720),
            child: Padding(
              padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.print_rounded,
                        color: BizDesignTokens.primaryAccent,
                      ),
                      const SizedBox(width: BizDesignTokens.spaceSm),
                      Expanded(
                        child: Text(
                          printableDoc.titleAr,
                          style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: BizDesignTokens.spaceSm),
                  const TabBar(
                    tabs: [
                      Tab(text: 'معاينة وثيقة الطباعة'),
                      Tab(text: 'تصدير CSV (Excel)'),
                      Tab(text: 'تصدير JSON'),
                    ],
                  ),
                  const SizedBox(height: BizDesignTokens.spaceMd),
                  Expanded(
                    child: TabBarView(
                      children: [
                        // Printable view
                        ListView(
                          children: [
                            Text(
                              printableDoc.subtitleAr,
                              style: Theme.of(ctx).textTheme.bodyMedium,
                            ),
                            const SizedBox(height: BizDesignTokens.spaceSm),
                            Container(
                              padding: const EdgeInsets.all(
                                BizDesignTokens.spaceSm,
                              ),
                              decoration: BoxDecoration(
                                color: BizDesignTokens.primaryAccent
                                    .withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(
                                  BizDesignTokens.radiusMd,
                                ),
                              ),
                              child: Text(
                                printableDoc.costingMethodNoteAr,
                                style: Theme.of(ctx).textTheme.bodySmall,
                              ),
                            ),
                            const SizedBox(height: BizDesignTokens.spaceMd),
                            ...printableDoc.sections.map(
                              (sec) => Padding(
                                padding: const EdgeInsets.only(
                                  bottom: BizDesignTokens.spaceLg,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      sec.sectionTitleAr,
                                      style: Theme.of(ctx)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    const SizedBox(
                                      height: BizDesignTokens.spaceXs,
                                    ),
                                    SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: DataTable(
                                        columns: sec.headersAr
                                            .map(
                                              (h) => DataColumn(
                                                label: Text(
                                                  h,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            )
                                            .toList(),
                                        rows: sec.rows
                                            .map(
                                              (r) => DataRow(
                                                cells: r
                                                    .map(
                                                      (cell) => DataCell(
                                                        Text(cell),
                                                      ),
                                                    )
                                                    .toList(),
                                              ),
                                            )
                                            .toList(),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        // CSV export
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: FilledButton.icon(
                                onPressed: () {
                                  Clipboard.setData(
                                    ClipboardData(text: csvContent),
                                  );
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'تم نسخ بيانات CSV إلى الحافظة بنجاح.',
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.copy_rounded, size: 18),
                                label: const Text('نسخ CSV للحافظة'),
                              ),
                            ),
                            const SizedBox(height: BizDesignTokens.spaceSm),
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(
                                  BizDesignTokens.spaceMd,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(
                                    BizDesignTokens.radiusMd,
                                  ),
                                ),
                                child: SingleChildScrollView(
                                  child: SelectableText(
                                    csvContent,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        // JSON export
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: FilledButton.icon(
                                onPressed: () {
                                  Clipboard.setData(
                                    ClipboardData(text: jsonContent),
                                  );
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'تم نسخ بيانات JSON إلى الحافظة بنجاح.',
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.copy_rounded, size: 18),
                                label: const Text('نسخ JSON للحافظة'),
                              ),
                            ),
                            const SizedBox(height: BizDesignTokens.spaceSm),
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(
                                  BizDesignTokens.spaceMd,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(
                                    BizDesignTokens.radiusMd,
                                  ),
                                ),
                                child: SingleChildScrollView(
                                  child: SelectableText(
                                    jsonContent,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final asyncReports = ref.watch(reportsDashboardControllerProvider);

    return asyncReports.when(
      loading: () => const BizLoadingView(
        message: 'جاري تجميع التقارير المالية والتشغيلية ومطابقة السجلات...',
      ),
      error: (err, _) => BizErrorView(
        title: 'تعذر تحميل لوحة التحكم والتقارير',
        message: err.toString(),
        retryLabel: 'إعادة المحاولة',
        onRetry: () => ref.invalidate(reportsDashboardControllerProvider),
      ),
      data: (dashboardState) {
        if (dashboardState.companyId.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(BizDesignTokens.spaceXl),
              child: _ReportCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.add_business_rounded,
                      size: 56,
                      color: BizDesignTokens.primaryAccent,
                    ),
                    const SizedBox(height: BizDesignTokens.spaceMd),
                    Text(
                      'مرحباً بك في BizFlow ERP',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: BizDesignTokens.spaceSm),
                    const Text(
                      'الرجاء إتمام إعداد المنشأة والفرع الرئيسي للبدء في إصدار الفواتير وعرض التقارير.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: BizDesignTokens.spaceLg),
                    BizButton(
                      label: 'البدء بإعداد المنشأة',
                      icon: Icons.rocket_launch_rounded,
                      onPressed: () => context.go(RouteNames.companySetup),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final bundle = dashboardState.reportBundle;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildTopFilterHeader(
              context,
              dashboardState,
              bundle,
            ),
            Container(
              color: Theme.of(context).colorScheme.surface,
              child: TabBar(
                controller: _tabController,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: const [
                  Tab(
                    icon: Icon(Icons.analytics_rounded, size: 18),
                    text: 'نظرة عامة ومجمل الربح (12)',
                  ),
                  Tab(
                    icon: Icon(Icons.trending_up_rounded, size: 18),
                    text: 'المبيعات الدورية والفروع والكاشير (1-3)',
                  ),
                  Tab(
                    icon: Icon(Icons.star_rounded, size: 18),
                    text: 'الأكثر مبيعاً والمرتجعات (4 & 11)',
                  ),
                  Tab(
                    icon: Icon(Icons.inventory_2_rounded, size: 18),
                    text: 'المخزون والنواقص والتحويلات (5, 6, 10)',
                  ),
                  Tab(
                    icon: Icon(Icons.local_shipping_rounded, size: 18),
                    text: 'المشتريات والموردون (7)',
                  ),
                  Tab(
                    icon: Icon(Icons.point_of_sale_rounded, size: 18),
                    text: 'المصروفات وملخصات الورديات (8 & 9)',
                  ),
                  Tab(
                    icon: Icon(Icons.groups_rounded, size: 18),
                    text: 'العملاء والذمم الآجلة (13)',
                  ),
                  Tab(
                    icon: Icon(Icons.badge_rounded, size: 18),
                    text: 'الموظفون والرواتب والسلف (14)',
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (dashboardState.isLoading) const LinearProgressIndicator(),
            if (dashboardState.errorMessage != null)
              Container(
                color: BizDesignTokens.dangerCrimson.withValues(alpha: 0.1),
                padding: const EdgeInsets.symmetric(
                  horizontal: BizDesignTokens.spaceLg,
                  vertical: BizDesignTokens.spaceSm,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: BizDesignTokens.dangerCrimson,
                    ),
                    const SizedBox(width: BizDesignTokens.spaceSm),
                    Expanded(
                      child: Text(
                        dashboardState.errorMessage!,
                        style: const TextStyle(
                          color: BizDesignTokens.dangerCrimson,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: bundle == null
                  ? const Center(
                      child: Text(
                        'لا توجد بيانات تقارير متاحة للصلاحيات الحالية.',
                      ),
                    )
                  : TabBarView(
                      controller: _tabController,
                      children: [
                        _buildOverviewAndProfitTab(context, bundle),
                        _buildSalesAnalyticsTab(context, bundle),
                        _buildBestSellersAndReturnsTab(context, bundle),
                        _buildInventoryAndTransfersTab(context, bundle),
                        _buildPurchasesReportTab(context, bundle),
                        _buildExpensesAndShiftsTab(context, bundle),
                        _buildCustomersReportTab(context, bundle),
                        _buildEmployeesReportTab(context, bundle),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTopFilterHeader(
    BuildContext context,
    ReportsDashboardState dashboardState,
    ComprehensiveBusinessReportBundle? bundle,
  ) {
    final controller = ref.read(reportsDashboardControllerProvider.notifier);
    final isReconciled = bundle?.reconciliationCheck.isFullyReconciled ?? true;
    final reportsPalette = RawajModulePalette.of(
      RawajModule.reports,
      isDark: Theme.of(context).brightness == Brightness.dark,
    );

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: BizDesignTokens.spaceLg,
        vertical: BizDesignTokens.spaceMd,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: reportsPalette.border, width: 1.5),
        ),
      ),
      child: Wrap(
        spacing: BizDesignTokens.spaceMd,
        runSpacing: BizDesignTokens.spaceSm,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const RawajLogo(size: 32, showWordmark: false),
              const SizedBox(width: BizDesignTokens.spaceSm),
              Flexible(
                child: Text(
                  'التقارير المالية ولوحة المؤشرات — ${dashboardState.companyNameAr}',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ),
              const SizedBox(width: BizDesignTokens.spaceSm),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: BizDesignTokens.spaceSm,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: (isReconciled
                          ? BizDesignTokens.successGreen
                          : BizDesignTokens.warningAmber)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(
                    BizDesignTokens.radiusSm,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isReconciled
                          ? Icons.verified_rounded
                          : Icons.warning_amber_rounded,
                      size: 15,
                      color: isReconciled
                          ? BizDesignTokens.successGreen
                          : BizDesignTokens.warningAmber,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isReconciled
                          ? 'متطابق مع السجلات 100%'
                          : 'تنبيه مطابقة',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: isReconciled
                            ? BizDesignTokens.successGreen
                            : BizDesignTokens.warningAmber,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Wrap(
            spacing: BizDesignTokens.spaceSm,
            runSpacing: BizDesignTokens.spaceSm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 195,
                child: DropdownButtonFormField<String>(
                  initialValue: dashboardState.filter.branchId ?? '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'تصفية حسب الفرع',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: BizDesignTokens.spaceSm,
                      vertical: 8,
                    ),
                  ),
                  items: [
                    const DropdownMenuItem<String>(
                      value: '',
                      child: Text('جميع الفروع المصرح بها'),
                    ),
                    ...dashboardState.branches.map(
                      (b) => DropdownMenuItem<String>(
                        value: b.id,
                        child: Text(b.nameAr),
                      ),
                    ),
                  ],
                  onChanged: (val) => controller.setBranchFilter(
                    (val == null || val.isEmpty) ? null : val,
                  ),
                ),
              ),
              if (dashboardState.suppliers.isNotEmpty)
                SizedBox(
                  width: 195,
                  child: DropdownButtonFormField<String>(
                    initialValue: dashboardState.filter.supplierId ?? '',
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'تصفية حسب المورد',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: BizDesignTokens.spaceSm,
                        vertical: 8,
                      ),
                    ),
                    items: [
                      const DropdownMenuItem<String>(
                        value: '',
                        child: Text('جميع الموردين'),
                      ),
                      ...dashboardState.suppliers.map(
                        (s) => DropdownMenuItem<String>(
                          value: s.id,
                          child: Text(s.nameAr),
                        ),
                      ),
                    ],
                    onChanged: (val) => controller.setSupplierFilter(
                      (val == null || val.isEmpty) ? null : val,
                    ),
                  ),
                ),
              ChoiceChip(
                label: const Text('كل الأوقات'),
                selected:
                    dashboardState.activeDatePreset == ReportDatePreset.allTime,
                onSelected: (_) =>
                    controller.setDatePreset(ReportDatePreset.allTime),
              ),
              ChoiceChip(
                label: const Text('اليوم'),
                selected:
                    dashboardState.activeDatePreset == ReportDatePreset.today,
                onSelected: (_) =>
                    controller.setDatePreset(ReportDatePreset.today),
              ),
              ChoiceChip(
                label: const Text('آخر 7 أيام'),
                selected: dashboardState.activeDatePreset ==
                    ReportDatePreset.last7Days,
                onSelected: (_) =>
                    controller.setDatePreset(ReportDatePreset.last7Days),
              ),
              ChoiceChip(
                label: const Text('هذا الشهر'),
                selected: dashboardState.activeDatePreset ==
                    ReportDatePreset.thisMonth,
                onSelected: (_) =>
                    controller.setDatePreset(ReportDatePreset.thisMonth),
              ),
              ActionChip(
                avatar: const Icon(Icons.date_range_rounded, size: 16),
                label: Text(
                  dashboardState.activeDatePreset == ReportDatePreset.custom &&
                          dashboardState.filter.fromEpochMs != null
                      ? 'نطاق مخصص ✓'
                      : 'نطاق تاريخ مخصص',
                ),
                onPressed: () => _pickCustomDateRange(context, dashboardState),
              ),
              RawajRefreshButton(
                compact: true,
                accentColor: reportsPalette.accent,
                tooltip: 'تحديث التقارير',
                onRefreshWithOutcome: () => ref
                    .read(refreshConnectivityHelperProvider)
                    .runCheckedRefresh(
                      localReload: () => controller.refreshReports(),
                    ),
              ),
              if (bundle != null)
                FilledButton.tonalIcon(
                  onPressed: () => _showExportAndPrintDialog(context, bundle),
                  icon: const Icon(Icons.print_rounded, size: 18),
                  label: const Text('طباعة / تصدير'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 1: EXECUTIVE OVERVIEW & ESTIMATED GROSS PROFIT (Report 12)
  // ===========================================================================
  Widget _buildOverviewAndProfitTab(
    BuildContext context,
    ComprehensiveBusinessReportBundle bundle,
  ) {
    final p = bundle.estimatedProfitReport;
    final inv = bundle.inventoryStockReport;
    final pur = bundle.purchasesReport;
    final sh = bundle.shiftsReport;

    return ListView(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      children: [
        Wrap(
          spacing: BizDesignTokens.spaceMd,
          runSpacing: BizDesignTokens.spaceMd,
          children: [
            _KpiMetricCard(
              title: 'إجمالي المبيعات (قبل الخصم)',
              value: _fmtMoney(p.grossSalesSubtotalMinor),
              subtitle:
                  'الخصومات: ${_fmtMoney(p.totalSalesDiscountsMinor)} | المرتجعات: ${_fmtMoney(p.salesReturnsNetExclTaxMinor)}',
              icon: Icons.point_of_sale_rounded,
              color: BizDesignTokens.primaryAccent,
            ),
            _KpiMetricCard(
              title: 'صافي المبيعات (بدون الضريبة)',
              value: _fmtMoney(p.netSalesRevenueExclTaxMinor),
              subtitle:
                  'شامل الضريبة: ${_fmtMoney(p.netSalesRevenueInclTaxMinor)} (ضريبة: ${_fmtMoney(p.netTaxPayableOnSalesMinor)})',
              icon: Icons.receipt_long_rounded,
              color: BizDesignTokens.primaryAccentDark,
            ),
            _KpiMetricCard(
              title: 'صافي تكلفة البضاعة المباعة (COGS)',
              value: _fmtMoney(p.netCogsMinor),
              subtitle:
                  'إجمالي التكلفة: ${_fmtMoney(p.grossCogsMinor)} − تكلفة المرتجع: ${_fmtMoney(p.returnedMerchandiseCogsMinor)}',
              icon: Icons.inventory_rounded,
              color: BizDesignTokens.warningAmber,
            ),
            _KpiMetricCard(
              title: 'مجمل الربح التقديري (Gross Profit)',
              value: _fmtMoney(p.estimatedGrossProfitMinor),
              subtitle:
                  'هامش مجمل الربح: ${p.grossMarginPercent.toStringAsFixed(2)}%',
              icon: Icons.trending_up_rounded,
              color: p.estimatedGrossProfitMinor >= 0
                  ? BizDesignTokens.successGreen
                  : BizDesignTokens.dangerCrimson,
            ),
            _KpiMetricCard(
              title: 'المصروفات النقدية التشغيلية',
              value: _fmtMoney(p.operatingCashExpensesMinor),
              subtitle:
                  'عدد سندات الصرف المعتمدة: ${bundle.expensesReport.activeExpensesCount}',
              icon: Icons.money_off_csred_rounded,
              color: BizDesignTokens.dangerCrimson,
            ),
            _KpiMetricCard(
              title: 'الربح التشغيلي التقديري',
              value: _fmtMoney(p.estimatedOperatingProfitMinor),
              subtitle:
                  'مجمل الربح − المصروفات التشغيلية (${p.operatingMarginPercent.toStringAsFixed(2)}%)',
              icon: Icons.account_balance_wallet_rounded,
              color: p.estimatedOperatingProfitMinor >= 0
                  ? BizDesignTokens.successGreen
                  : BizDesignTokens.dangerCrimson,
            ),
            _KpiMetricCard(
              title: 'تقييم المخزون الحالي',
              value: _fmtMoney(inv.totalInventoryValuationMinor),
              subtitle:
                  'الأصناف: ${inv.totalSkuVariantsTracked} | نواقص تحت حد الطلب: ${inv.lowStockItemsCount}',
              icon: Icons.warehouse_rounded,
              color: BizDesignTokens.primaryAccent,
            ),
            _KpiMetricCard(
              title: 'صافي المشتريات المستلمة',
              value: _fmtMoney(pur.netPurchasesInclTaxMinor),
              subtitle:
                  'فواتير مستلمة: ${pur.receivedPurchaseInvoicesCount} | الورديات المفتوحة: ${sh.openShiftsCount}',
              icon: Icons.local_shipping_rounded,
              color: BizDesignTokens.primaryAccentDark,
            ),
          ],
        ),
        if (p.profitByCategory.isNotEmpty) ...[
          const SizedBox(height: BizDesignTokens.spaceLg),
          _ReportCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'الربح التقديري لكل تصنيف',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: BizDesignTokens.spaceXs),
                Text(
                  'الإيراد صافي من الضريبة، والتكلفة هي تكلفة الصنف وقت البيع، والمرتجعات تُخصم. مجموع التصنيفات يساوي مجمل الربح أعلاه.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const Divider(height: BizDesignTokens.spaceLg),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columns: const [
                      DataColumn(label: Text('التصنيف')),
                      DataColumn(label: Text('صافي الإيراد (بدون ضريبة)')),
                      DataColumn(label: Text('التكلفة')),
                      DataColumn(label: Text('الربح التقديري')),
                      DataColumn(label: Text('الهامش')),
                      DataColumn(label: Text('الكمية المباعة')),
                      DataColumn(label: Text('عدد السطور')),
                    ],
                    rows: [
                      for (final cat in p.profitByCategory)
                        DataRow(
                          cells: [
                            DataCell(Text(cat.categoryNameAr)),
                            DataCell(Text(_fmtMoney(cat.netRevenueExclTaxMinor))),
                            DataCell(Text(_fmtMoney(cat.netCogsMinor))),
                            DataCell(
                              Text(_fmtMoney(cat.estimatedGrossProfitMinor)),
                            ),
                            DataCell(
                              Text('${cat.marginPercent.toStringAsFixed(2)}%'),
                            ),
                            DataCell(Text(cat.quantityLabel)),
                            DataCell(Text('${cat.lineCount}')),
                          ],
                        ),
                      DataRow(
                        cells: [
                          const DataCell(
                            Text(
                              'الإجمالي',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                          DataCell(
                            Text(
                              _fmtMoney(
                                p.profitByCategory.fold<int>(
                                  0,
                                  (sum, c) => sum + c.netRevenueExclTaxMinor,
                                ),
                              ),
                            ),
                          ),
                          DataCell(
                            Text(
                              _fmtMoney(
                                p.profitByCategory.fold<int>(
                                  0,
                                  (sum, c) => sum + c.netCogsMinor,
                                ),
                              ),
                            ),
                          ),
                          DataCell(
                            Text(
                              _fmtMoney(
                                p.profitByCategory.fold<int>(
                                  0,
                                  (sum, c) => sum + c.estimatedGrossProfitMinor,
                                ),
                              ),
                            ),
                          ),
                          const DataCell(Text('-')),
                          const DataCell(Text('-')),
                          const DataCell(Text('-')),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: BizDesignTokens.spaceLg),
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'قائمة مجمل الربح التقديري والربح التشغيلي (تفصيل محاسبي دقيق)',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: BizDesignTokens.spaceXs),
              Text(
                p.costingDocumentation.operatingProfitSeparationRuleAr,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const Divider(height: BizDesignTokens.spaceLg),
              _buildWaterfallRow(
                '1. إجمالي المبيعات (Gross Sales Subtotal قبل الخصم)',
                _fmtMoney(p.grossSalesSubtotalMinor),
                isBold: true,
              ),
              _buildWaterfallRow(
                '2. (يُطرح) خصومات الأصناف + خصومات الفواتير',
                '- ${_fmtMoney(p.totalSalesDiscountsMinor)}',
                valueColor: BizDesignTokens.warningAmber,
              ),
              _buildWaterfallRow(
                '3. (يُطرح) صافي مرتجعات المبيعات (بدون الضريبة)',
                '- ${_fmtMoney(p.salesReturnsNetExclTaxMinor)}',
                valueColor: BizDesignTokens.dangerCrimson,
              ),
              _buildWaterfallRow(
                '4. صافي ضريبة القيمة المضافة المحصلة (لا تدخل ضمن الإيراد)',
                _fmtMoney(p.netTaxPayableOnSalesMinor),
              ),
              const Divider(),
              _buildWaterfallRow(
                '5. صافي إيرادات المبيعات الفعلية (Net Sales Excl. Tax)',
                _fmtMoney(p.netSalesRevenueExclTaxMinor),
                isBold: true,
                valueColor: BizDesignTokens.primaryAccent,
              ),
              _buildWaterfallRow(
                '6. تكلفة البضاعة المباعة الإجمالية (Gross COGS)',
                _fmtMoney(p.grossCogsMinor),
              ),
              _buildWaterfallRow(
                '7. (يُطرح) تكلفة البضاعة المستردة في مرتجعات المبيعات',
                '- ${_fmtMoney(p.returnedMerchandiseCogsMinor)}',
                valueColor: BizDesignTokens.successGreen,
              ),
              _buildWaterfallRow(
                '8. صافي تكلفة البضاعة المباعة (Net COGS)',
                '- ${_fmtMoney(p.netCogsMinor)}',
                isBold: true,
                valueColor: BizDesignTokens.warningAmber,
              ),
              const Divider(),
              _buildWaterfallRow(
                '9. مجمل الربح التقديري (Estimated Gross Profit = 5 − 8)',
                '${_fmtMoney(p.estimatedGrossProfitMinor)} (${p.grossMarginPercent.toStringAsFixed(2)}%)',
                isBold: true,
                valueColor: p.estimatedGrossProfitMinor >= 0
                    ? BizDesignTokens.successGreen
                    : BizDesignTokens.dangerCrimson,
              ),
              _buildWaterfallRow(
                '10. (يُطرح) المصروفات النقدية التشغيلية المعتمدة (غير المعكوسة)',
                '- ${_fmtMoney(p.operatingCashExpensesMinor)}',
                valueColor: BizDesignTokens.dangerCrimson,
              ),
              const Divider(),
              _buildWaterfallRow(
                '11. صافي الربح التشغيلي التقديري (Estimated Operating Profit = 9 − 10)',
                '${_fmtMoney(p.estimatedOperatingProfitMinor)} (${p.operatingMarginPercent.toStringAsFixed(2)}%)',
                isBold: true,
                valueColor: p.estimatedOperatingProfitMinor >= 0
                    ? BizDesignTokens.successGreen
                    : BizDesignTokens.dangerCrimson,
              ),
            ],
          ),
        ),
        const SizedBox(height: BizDesignTokens.spaceMd),
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.menu_book_rounded,
                    color: BizDesignTokens.primaryAccent,
                  ),
                  const SizedBox(width: BizDesignTokens.spaceSm),
                  Expanded(
                    child: Text(
                      'توثيق السياسة المحاسبية وطريقة احتساب تكلفة المخزون ومجمل الربح',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              Text('• ${p.costingDocumentation.titleAr}'),
              const SizedBox(height: 4),
              Text('• ${p.costingDocumentation.inventoryValuationFormulaAr}'),
              const SizedBox(height: 4),
              Text('• ${p.costingDocumentation.cogsRecognitionFormulaAr}'),
              const SizedBox(height: 4),
              Text('• ${p.costingDocumentation.grossProfitFormulaAr}'),
            ],
          ),
        ),
        const SizedBox(height: BizDesignTokens.spaceMd),
        Wrap(
          spacing: BizDesignTokens.spaceSm,
          runSpacing: BizDesignTokens.spaceSm,
          children: [
            FilledButton.tonalIcon(
              onPressed: () => context.go(RouteNames.pos),
              icon: const Icon(Icons.point_of_sale_rounded),
              label: const Text('نقطة البيع (POS)'),
            ),
            FilledButton.tonalIcon(
              onPressed: () => context.go(RouteNames.cashShifts),
              icon: const Icon(Icons.account_balance_wallet_rounded),
              label: const Text('الصندوق والورديات'),
            ),
            FilledButton.tonalIcon(
              onPressed: () => context.go(RouteNames.purchases),
              icon: const Icon(Icons.shopping_bag_rounded),
              label: const Text('المشتريات والموردون'),
            ),
            FilledButton.tonalIcon(
              onPressed: () => context.go(RouteNames.inventory),
              icon: const Icon(Icons.warehouse_rounded),
              label: const Text('المخزون والتحويلات'),
            ),
            FilledButton.tonalIcon(
              onPressed: () => context.go(RouteNames.catalog),
              icon: const Icon(Icons.qr_code_2_rounded),
              label: const Text('كتالوج الأصناف'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildWaterfallRow(
    String label,
    String value, {
    bool isBold = false,
    Color? valueColor,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: isBold ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 2: DAILY/MONTHLY SALES, BRANCH SALES & CASHIER SALES (Reports 1, 2, 3)
  // ===========================================================================
  Widget _buildSalesAnalyticsTab(
    BuildContext context,
    ComprehensiveBusinessReportBundle bundle,
  ) {
    return ListView(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      children: [
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '1-أ. تقرير المبيعات اليومية (Daily Sales)',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              bundle.dailySales.isEmpty
                  ? const Text('لا توجد حركات مبيعات يومية ضمن النطاق المحدد.')
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('التاريخ')),
                          DataColumn(label: Text('فواتير البيع')),
                          DataColumn(label: Text('فواتير المرتجع')),
                          DataColumn(label: Text('إجمالي المبيعات')),
                          DataColumn(label: Text('الخصومات')),
                          DataColumn(label: Text('صافي المرتجعات')),
                          DataColumn(label: Text('صافي المبيعات (بدون ضريبة)')),
                          DataColumn(label: Text('التكلفة (COGS)')),
                          DataColumn(label: Text('مجمل الربح التقديري')),
                        ],
                        rows: bundle.dailySales
                            .map(
                              (d) => DataRow(
                                cells: [
                                  DataCell(Text(d.periodKey)),
                                  DataCell(
                                    Text(d.salesInvoicesCount.toString()),
                                  ),
                                  DataCell(
                                    Text(d.returnInvoicesCount.toString()),
                                  ),
                                  DataCell(Text(_fmtMoney(d.grossSalesMinor))),
                                  DataCell(
                                    Text(_fmtMoney(d.discountsTotalMinor)),
                                  ),
                                  DataCell(
                                    Text(_fmtMoney(d.salesReturnsNetMinor)),
                                  ),
                                  DataCell(
                                    Text(_fmtMoney(d.netSalesExclTaxMinor)),
                                  ),
                                  DataCell(Text(_fmtMoney(d.netCogsMinor))),
                                  DataCell(
                                    Text(
                                      _fmtMoney(d.estimatedGrossProfitMinor),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
            ],
          ),
        ),
        const SizedBox(height: BizDesignTokens.spaceMd),
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '1-ب. تقرير المبيعات الشهرية (Monthly Sales)',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              bundle.monthlySales.isEmpty
                  ? const Text('لا توجد حركات مبيعات شهرية ضمن النطاق المحدد.')
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('الشهر')),
                          DataColumn(label: Text('فواتير البيع')),
                          DataColumn(label: Text('فواتير المرتجع')),
                          DataColumn(label: Text('إجمالي المبيعات')),
                          DataColumn(label: Text('الخصومات')),
                          DataColumn(label: Text('صافي المبيعات (بدون ضريبة)')),
                          DataColumn(label: Text('مجمل الربح التقديري')),
                        ],
                        rows: bundle.monthlySales
                            .map(
                              (m) => DataRow(
                                cells: [
                                  DataCell(Text(m.periodKey)),
                                  DataCell(
                                    Text(m.salesInvoicesCount.toString()),
                                  ),
                                  DataCell(
                                    Text(m.returnInvoicesCount.toString()),
                                  ),
                                  DataCell(Text(_fmtMoney(m.grossSalesMinor))),
                                  DataCell(
                                    Text(_fmtMoney(m.discountsTotalMinor)),
                                  ),
                                  DataCell(
                                    Text(_fmtMoney(m.netSalesExclTaxMinor)),
                                  ),
                                  DataCell(
                                    Text(
                                      _fmtMoney(m.estimatedGrossProfitMinor),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
            ],
          ),
        ),
        const SizedBox(height: BizDesignTokens.spaceMd),
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '2. تقرير المبيعات حسب الفرع (Sales by Branch)',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              bundle.salesByBranch.isEmpty
                  ? const Text('لا توجد مبيعات فروع مسجلة.')
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('الفرع')),
                          DataColumn(label: Text('عدد المبيعات')),
                          DataColumn(label: Text('عدد المرتجعات')),
                          DataColumn(label: Text('إجمالي المبيعات')),
                          DataColumn(label: Text('الخصومات')),
                          DataColumn(label: Text('صافي المرتجعات')),
                          DataColumn(label: Text('صافي المبيعات (بدون ضريبة)')),
                          DataColumn(label: Text('مجمل الربح التقديري')),
                        ],
                        rows: bundle.salesByBranch
                            .map(
                              (b) => DataRow(
                                cells: [
                                  DataCell(
                                    Text('${b.branchNameAr} (${b.branchCode})'),
                                  ),
                                  DataCell(Text(b.salesCount.toString())),
                                  DataCell(Text(b.returnsCount.toString())),
                                  DataCell(Text(_fmtMoney(b.grossSalesMinor))),
                                  DataCell(Text(_fmtMoney(b.discountsMinor))),
                                  DataCell(Text(_fmtMoney(b.returnsNetMinor))),
                                  DataCell(
                                    Text(_fmtMoney(b.netSalesExclTaxMinor)),
                                  ),
                                  DataCell(
                                    Text(
                                      _fmtMoney(b.estimatedGrossProfitMinor),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
            ],
          ),
        ),
        const SizedBox(height: BizDesignTokens.spaceMd),
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '3. تقرير المبيعات حسب الكاشير (Sales by Cashier)',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              bundle.salesByCashier.isEmpty
                  ? const Text('لا توجد مبيعات كاشير مسجلة.')
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('اسم الكاشير')),
                          DataColumn(label: Text('فواتير البيع')),
                          DataColumn(label: Text('فواتير المرتجع')),
                          DataColumn(label: Text('الفواتير الملغاة (Void)')),
                          DataColumn(label: Text('إجمالي المبيعات')),
                          DataColumn(label: Text('الخصومات')),
                          DataColumn(label: Text('صافي المبيعات (بدون ضريبة)')),
                          DataColumn(label: Text('صافي المبيعات (شامل ضريبة)')),
                        ],
                        rows: bundle.salesByCashier
                            .map(
                              (c) => DataRow(
                                cells: [
                                  DataCell(Text(c.cashierNameAr)),
                                  DataCell(Text(c.salesCount.toString())),
                                  DataCell(Text(c.returnsCount.toString())),
                                  DataCell(Text(c.voidedCount.toString())),
                                  DataCell(Text(_fmtMoney(c.grossSalesMinor))),
                                  DataCell(Text(_fmtMoney(c.discountsMinor))),
                                  DataCell(
                                    Text(_fmtMoney(c.netSalesExclTaxMinor)),
                                  ),
                                  DataCell(
                                    Text(_fmtMoney(c.netSalesInclTaxMinor)),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
            ],
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 3: BEST-SELLING PRODUCTS & RETURNS (Reports 4 & 11)
  // ===========================================================================
  Widget _buildBestSellersAndReturnsTab(
    BuildContext context,
    ComprehensiveBusinessReportBundle bundle,
  ) {
    final ret = bundle.returnsReport;

    return ListView(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      children: [
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '4. تقرير الأصناف الأكثر مبيعاً (Best-Selling Products)',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              bundle.bestSellingProducts.isEmpty
                  ? const Text('لا توجد أصناف مباعة ضمن النطاق المحدد.')
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('SKU')),
                          DataColumn(label: Text('الصنف / المتغير')),
                          DataColumn(label: Text('الكمية المباعة')),
                          DataColumn(label: Text('الكمية المرتجعة')),
                          DataColumn(label: Text('صافي الكمية المباعة')),
                          DataColumn(label: Text('صافي الإيراد (بدون ضريبة)')),
                          DataColumn(label: Text('صافي التكلفة (COGS)')),
                          DataColumn(label: Text('مجمل الربح التقديري')),
                        ],
                        rows: bundle.bestSellingProducts
                            .map(
                              (item) => DataRow(
                                cells: [
                                  DataCell(Text(item.sku)),
                                  DataCell(
                                    Text(
                                      '${item.productNameAr} (${item.variantNameAr})',
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      '${_fmtQty(item.grossSoldBaseQtyScaled)} ${item.baseUnitNameAr}',
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      '${_fmtQty(item.returnedBaseQtyScaled)} ${item.baseUnitNameAr}',
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      '${_fmtQty(item.netSoldBaseQtyScaled)} ${item.baseUnitNameAr}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Text(_fmtMoney(item.netRevenueExclTaxMinor)),
                                  ),
                                  DataCell(Text(_fmtMoney(item.netCogsMinor))),
                                  DataCell(
                                    Text(
                                      _fmtMoney(item.estimatedGrossProfitMinor),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
            ],
          ),
        ),
        const SizedBox(height: BizDesignTokens.spaceMd),
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '11. تقرير المرتجعات الشامل (مرتجعات المبيعات ومرتجعات المشتريات)',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              Wrap(
                spacing: BizDesignTokens.spaceMd,
                runSpacing: BizDesignTokens.spaceSm,
                children: [
                  Chip(
                    label: Text(
                      'مرتجعات المبيعات (${ret.salesReturnsCount}): ${_fmtMoney(ret.salesReturnsNetInclTaxMinor)}',
                    ),
                  ),
                  Chip(
                    label: Text(
                      'تكلفة البضاعة المستردة للمخزون: ${_fmtMoney(ret.salesReturnsCogsRecoveredMinor)}',
                    ),
                  ),
                  Chip(
                    label: Text(
                      'مرتجعات المشتريات للموردين (${ret.purchaseReturnsCount}): ${_fmtMoney(ret.purchaseReturnsNetInclTaxMinor)}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              ret.returnTransactions.isEmpty
                  ? const Text('لا توجد حركات مرتجعات ضمن النطاق المحدد.')
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('رقم المستند')),
                          DataColumn(label: Text('نوع المرتجع')),
                          DataColumn(label: Text('الفرع')),
                          DataColumn(label: Text('المستخدم / المورد')),
                          DataColumn(label: Text('الضريبة')),
                          DataColumn(label: Text('الصافي الشامل')),
                          DataColumn(label: Text('الأثر التكاليفي')),
                          DataColumn(label: Text('التاريخ')),
                        ],
                        rows: ret.returnTransactions
                            .map(
                              (r) => DataRow(
                                cells: [
                                  DataCell(Text(r.documentNumber)),
                                  DataCell(
                                    Text(
                                      r.returnType == 'SALES_RETURN'
                                          ? 'مرتجع مبيعات'
                                          : 'مرتجع مشتريات',
                                    ),
                                  ),
                                  DataCell(Text(r.branchNameAr)),
                                  DataCell(Text(r.actorNameAr)),
                                  DataCell(Text(_fmtMoney(r.taxMinor))),
                                  DataCell(Text(_fmtMoney(r.netTotalMinor))),
                                  DataCell(Text(_fmtMoney(r.costImpactMinor))),
                                  DataCell(
                                    Text(_fmtDateTime(r.createdAtEpochMs)),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
            ],
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 4: CURRENT STOCK, LOW STOCK & INVENTORY TRANSFERS (Reports 5, 6, 10)
  // ===========================================================================
  Widget _buildInventoryAndTransfersTab(
    BuildContext context,
    ComprehensiveBusinessReportBundle bundle,
  ) {
    final inv = bundle.inventoryStockReport;
    final tr = bundle.transfersReport;

    return ListView(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      children: [
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: BizDesignTokens.warningAmber,
                  ),
                  const SizedBox(width: BizDesignTokens.spaceSm),
                  Text(
                    '6. تقرير الأصناف منخفضة المخزون وتنبيهات إعادة الطلب (${inv.lowStockItemsCount})',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              inv.lowStockItems.isEmpty
                  ? const Text(
                      'جميع الأصناف فوق حد إعادة الطلب — لا توجد نواقص حالياً.',
                    )
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('الفرع / المستودع')),
                          DataColumn(label: Text('SKU')),
                          DataColumn(label: Text('الصنف')),
                          DataColumn(label: Text('الكمية الحالية')),
                          DataColumn(label: Text('حد إعادة الطلب')),
                          DataColumn(label: Text('مقدار النقص')),
                        ],
                        rows: inv.lowStockItems
                            .map(
                              (item) => DataRow(
                                cells: [
                                  DataCell(
                                    Text(
                                      '${item.branchNameAr} - ${item.warehouseNameAr}',
                                    ),
                                  ),
                                  DataCell(Text(item.sku)),
                                  DataCell(
                                    Text(
                                      '${item.productNameAr} (${item.variantNameAr})',
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      '${_fmtQty(item.quantityOnHandScaled)} ${item.unitNameAr}',
                                      style: const TextStyle(
                                        color: BizDesignTokens.dangerCrimson,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      '${_fmtQty(item.reorderLevelScaled)} ${item.unitNameAr}',
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      '${_fmtQty(item.deficitScaled)} ${item.unitNameAr}',
                                    ),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
            ],
          ),
        ),
        const SizedBox(height: BizDesignTokens.spaceMd),
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '5. تقرير المخزون الحالي وتقييم المتوسط المرجح (إجمالي التقييم: ${_fmtMoney(inv.totalInventoryValuationMinor)})',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              inv.currentStockItems.isEmpty
                  ? const Text('لا توجد أرصدة مخزنية مسجلة.')
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('الفرع / المستودع')),
                          DataColumn(label: Text('SKU')),
                          DataColumn(label: Text('الصنف')),
                          DataColumn(label: Text('الكمية الفعلية')),
                          DataColumn(label: Text('الكمية المتاحة')),
                          DataColumn(label: Text('متوسط التكلفة للوحدة')),
                          DataColumn(label: Text('قيمة المخزون')),
                        ],
                        rows: inv.currentStockItems
                            .map(
                              (item) => DataRow(
                                cells: [
                                  DataCell(
                                    Text(
                                      '${item.branchNameAr} - ${item.warehouseNameAr}',
                                    ),
                                  ),
                                  DataCell(Text(item.sku)),
                                  DataCell(
                                    Text(
                                      '${item.productNameAr} (${item.variantNameAr})',
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      '${_fmtQty(item.quantityOnHandScaled)} ${item.unitNameAr}',
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      '${_fmtQty(item.availableQuantityScaled)} ${item.unitNameAr}',
                                    ),
                                  ),
                                  DataCell(
                                    Text(_fmtMoney(item.weightedAvgCostScaled)),
                                  ),
                                  DataCell(
                                    Text(
                                      _fmtMoney(item.inventoryValueMinor),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
            ],
          ),
        ),
        const SizedBox(height: BizDesignTokens.spaceMd),
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '10. تقرير التحويلات المخزنية بين الفروع والمستودعات (${tr.totalTransfersCount})',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: BizDesignTokens.spaceXs),
              Text(
                'مكتملة (RECEIVED): ${tr.receivedCompletedCount} | بالطريق (DISPATCHED): ${tr.dispatchedInTransitCount} | مسودة: ${tr.draftCount} | ملغاة: ${tr.cancelledCount} | قيمة التحويلات المكتملة: ${_fmtMoney(tr.totalTransferredValueMinor)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              tr.transfers.isEmpty
                  ? const Text('لا توجد تحويلات مخزنية ضمن النطاق المحدد.')
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('رقم التحويل')),
                          DataColumn(label: Text('من مستودع')),
                          DataColumn(label: Text('إلى مستودع')),
                          DataColumn(label: Text('الحالة')),
                          DataColumn(label: Text('عدد البنود')),
                          DataColumn(label: Text('إجمالي الكمية الأساسية')),
                          DataColumn(label: Text('التكلفة الإجمالية')),
                        ],
                        rows: tr.transfers
                            .map(
                              (t) => DataRow(
                                cells: [
                                  DataCell(Text(t.transferNumber)),
                                  DataCell(
                                    Text(
                                      '${t.sourceBranchNameAr} - ${t.sourceWarehouseNameAr}',
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      '${t.destinationBranchNameAr} - ${t.destinationWarehouseNameAr}',
                                    ),
                                  ),
                                  DataCell(Text(t.status)),
                                  DataCell(Text(t.lineItemsCount.toString())),
                                  DataCell(
                                    Text(_fmtQty(t.totalBaseQuantityScaled)),
                                  ),
                                  DataCell(
                                    Text(_fmtMoney(t.totalTransferCostMinor)),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
            ],
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 5: PURCHASES & SUPPLIERS REPORT (Report 7)
  // ===========================================================================
  Widget _buildPurchasesReportTab(
    BuildContext context,
    ComprehensiveBusinessReportBundle bundle,
  ) {
    final pur = bundle.purchasesReport;

    return ListView(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      children: [
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '7. ملخص تقرير المشتريات والتكاليف الإضافية والمرتجعات',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const Divider(height: BizDesignTokens.spaceLg),
              _buildWaterfallRow(
                'فواتير المشتريات المستلمة (لا تشمل المسودات البالغ عددها ${pur.draftPurchaseInvoicesCount})',
                pur.receivedPurchaseInvoicesCount.toString(),
              ),
              _buildWaterfallRow(
                'إجمالي قيمة البضاعة المشتراة (قبل الخصم والمصاريف)',
                _fmtMoney(pur.grossReceivedSubtotalMinor),
              ),
              _buildWaterfallRow(
                'خصومات المشتريات المكتسبة',
                '- ${_fmtMoney(pur.totalPurchaseDiscountsMinor)}',
              ),
              _buildWaterfallRow(
                'المصاريف الإضافية المحملة على التكلفة (شحن / جمارك / نقل)',
                _fmtMoney(pur.totalAdditionalLandedCostsMinor),
              ),
              _buildWaterfallRow(
                'ضريبة المدخلات على المشتريات',
                _fmtMoney(pur.totalPurchaseTaxMinor),
              ),
              _buildWaterfallRow(
                'إجمالي المشتريات المستلمة (شامل الضريبة)',
                _fmtMoney(pur.grossReceivedNetTotalMinor),
                isBold: true,
              ),
              _buildWaterfallRow(
                'مرتجعات المشتريات للموردين (${pur.purchaseReturnInvoicesCount} فاتورة)',
                '- ${_fmtMoney(pur.purchaseReturnsNetTotalMinor)}',
                valueColor: BizDesignTokens.warningAmber,
              ),
              const Divider(),
              _buildWaterfallRow(
                'صافي المشتريات (بدون ضريبة)',
                _fmtMoney(pur.netPurchasesExclTaxMinor),
                isBold: true,
              ),
              _buildWaterfallRow(
                'صافي المشتريات (شامل الضريبة)',
                _fmtMoney(pur.netPurchasesInclTaxMinor),
                isBold: true,
                valueColor: BizDesignTokens.primaryAccent,
              ),
              _buildWaterfallRow(
                'المدفوعات المسددة على فواتير المشتريات',
                _fmtMoney(pur.totalPaidOnInvoicesMinor),
              ),
            ],
          ),
        ),
        const SizedBox(height: BizDesignTokens.spaceMd),
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'تفصيل المشتريات والأرصدة حسب المورد',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              pur.supplierBreakdowns.isEmpty
                  ? const Text(
                      'لا توجد حركات مشتريات مستلمة ضمن النطاق المحدد.',
                    )
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('المورد')),
                          DataColumn(label: Text('فواتير الشراء')),
                          DataColumn(label: Text('فواتير المرتجع')),
                          DataColumn(label: Text('إجمالي المشتريات')),
                          DataColumn(label: Text('المرتجعات')),
                          DataColumn(label: Text('صافي المشتريات')),
                          DataColumn(label: Text('المدفوع ضمن الفواتير')),
                          DataColumn(label: Text('الرصيد القائم للمورد')),
                        ],
                        rows: pur.supplierBreakdowns
                            .map(
                              (s) => DataRow(
                                cells: [
                                  DataCell(Text(s.supplierNameAr)),
                                  DataCell(
                                    Text(s.receivedInvoicesCount.toString()),
                                  ),
                                  DataCell(
                                    Text(s.returnInvoicesCount.toString()),
                                  ),
                                  DataCell(
                                    Text(_fmtMoney(s.grossPurchasesMinor)),
                                  ),
                                  DataCell(
                                    Text(_fmtMoney(s.purchaseReturnsMinor)),
                                  ),
                                  DataCell(
                                    Text(
                                      _fmtMoney(s.netPurchasesMinor),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  DataCell(Text(_fmtMoney(s.paidAmountMinor))),
                                  DataCell(
                                    Text(_fmtMoney(s.currentBalanceMinor)),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
            ],
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 6: EXPENSES & SHIFT SUMMARIES (Reports 8 & 9)
  // ===========================================================================
  Widget _buildExpensesAndShiftsTab(
    BuildContext context,
    ComprehensiveBusinessReportBundle bundle,
  ) {
    final exp = bundle.expensesReport;
    final sh = bundle.shiftsReport;

    return ListView(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      children: [
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '8. تقرير المصروفات النقدية التشغيلية حسب التصنيف',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: BizDesignTokens.spaceXs),
              Text(
                'إجمالي المصروفات المعتمدة: ${_fmtMoney(exp.totalActiveExpensesMinor)} (${exp.activeExpensesCount} سند) | المصروفات المعكوسة المستبعدة: ${_fmtMoney(exp.totalReversedExpensesMinor)} (${exp.reversedExpensesCount} سند)',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              exp.categoryBreakdowns.isEmpty
                  ? const Text('لا توجد مصروفات مسجلة ضمن النطاق المحدد.')
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('تصنيف المصروف')),
                          DataColumn(label: Text('عدد السندات المعتمدة')),
                          DataColumn(label: Text('إجمالي المبلغ المعتمد')),
                          DataColumn(label: Text('السندات المعكوسة')),
                          DataColumn(label: Text('المبلغ المعكوس (مستبعد)')),
                        ],
                        rows: exp.categoryBreakdowns
                            .map(
                              (c) => DataRow(
                                cells: [
                                  DataCell(Text(c.categoryNameAr)),
                                  DataCell(
                                    Text(c.activeExpensesCount.toString()),
                                  ),
                                  DataCell(
                                    Text(
                                      _fmtMoney(c.activeAmountMinor),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Text(c.reversedExpensesCount.toString()),
                                  ),
                                  DataCell(
                                    Text(_fmtMoney(c.reversedAmountMinor)),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
            ],
          ),
        ),
        const SizedBox(height: BizDesignTokens.spaceMd),
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '9. تقرير ملخصات الورديات ومطابقة النقدية (${sh.totalShiftsCount} وردية)',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: BizDesignTokens.spaceXs),
              Text(
                'مفتوحة: ${sh.openShiftsCount} | مغلقة: ${sh.closedShiftsCount} | إجمالي العجز: ${_fmtMoney(sh.totalShortageMinor)} | إجمالي الزيادة: ${_fmtMoney(sh.totalOverageMinor)} | صافي الفروقات: ${_fmtMoney(sh.netDiscrepancyMinor)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              sh.shifts.isEmpty
                  ? const Text('لا توجد ورديات مسجلة ضمن النطاق المحدد.')
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('رقم الوردية')),
                          DataColumn(label: Text('الفرع')),
                          DataColumn(label: Text('الكاشير')),
                          DataColumn(label: Text('الحالة')),
                          DataColumn(label: Text('الرصيد الافتتاحي')),
                          DataColumn(label: Text('النقد المتوقع بالدرج')),
                          DataColumn(label: Text('النقد الفعلي المعدود')),
                          DataColumn(label: Text('الفرق (عجز/زيادة)')),
                          DataColumn(label: Text('حالة المراجعة')),
                        ],
                        rows: sh.shifts
                            .map(
                              (s) => DataRow(
                                cells: [
                                  DataCell(Text(s.shiftNumber)),
                                  DataCell(Text(s.branchNameAr)),
                                  DataCell(Text(s.cashierNameAr)),
                                  DataCell(
                                    Text(
                                      s.status == 'OPEN' ? 'مفتوحة' : 'مغلقة',
                                    ),
                                  ),
                                  DataCell(
                                    Text(_fmtMoney(s.openingCashMinor)),
                                  ),
                                  DataCell(
                                    Text(_fmtMoney(s.expectedCashMinor)),
                                  ),
                                  DataCell(
                                    Text(
                                      s.countedCashMinor != null
                                          ? _fmtMoney(s.countedCashMinor!)
                                          : '—',
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      s.discrepancyMinor != null
                                          ? _fmtMoney(s.discrepancyMinor!)
                                          : '—',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: (s.discrepancyMinor ?? 0) < 0
                                            ? BizDesignTokens.dangerCrimson
                                            : (s.discrepancyMinor ?? 0) > 0
                                                ? BizDesignTokens.warningAmber
                                                : BizDesignTokens.successGreen,
                                      ),
                                    ),
                                  ),
                                  DataCell(Text(s.discrepancyStatus)),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
            ],
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 7: CUSTOMERS, CREDIT SALES & RECEIVABLES REPORT (Report 13)
  // ===========================================================================
  Widget _buildCustomersReportTab(
    BuildContext context,
    ComprehensiveBusinessReportBundle bundle,
  ) {
    final cust = bundle.customersReport;

    return ListView(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      children: [
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '13. ملخص تقارير العملاء والمبيعات الآجلة وسندات القبض',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const Divider(height: BizDesignTokens.spaceLg),
              _buildWaterfallRow(
                'إجمالي العملاء النشطين (المديونون حالياً: ${cust.customersWithBalanceCount} | متجاوزو الحد الائتماني: ${cust.overCreditLimitCount})',
                cust.totalActiveCustomersCount.toString(),
              ),
              _buildWaterfallRow(
                'عدد فواتير البيع الآجل الكامل (UNPAID)',
                cust.creditInvoicesCount.toString(),
              ),
              _buildWaterfallRow(
                'عدد فواتير الدفع الجزئي (PARTIALLY_PAID)',
                cust.partialPaymentInvoicesCount.toString(),
              ),
              _buildWaterfallRow(
                'إجمالي قيمة المبيعات الآجلة والجزئية في الفترة',
                _fmtMoney(cust.totalCreditAndPartialSalesMinor),
                isBold: true,
              ),
              _buildWaterfallRow(
                'الدفعات المقدمة المسددة ضمن فواتير الدفع الجزئي',
                _fmtMoney(cust.totalInitialPaidOnPartialMinor),
              ),
              _buildWaterfallRow(
                'إجمالي سندات القبض المحصلة من العملاء في الفترة',
                _fmtMoney(cust.totalReceiptsCollectedMinor),
                valueColor: BizDesignTokens.successGreen,
              ),
              _buildWaterfallRow(
                'فواتير متأخرة السداد (تجاوزت تاريخ الاستحقاق)',
                '${cust.overdueInvoicesCount} فاتورة (${_fmtMoney(cust.overdueAmountMinor)})',
                valueColor: cust.overdueInvoicesCount > 0
                    ? BizDesignTokens.dangerCrimson
                    : BizDesignTokens.successGreen,
              ),
              _buildWaterfallRow(
                'فواتير مستحقة اليوم',
                '${cust.dueTodayInvoicesCount} فاتورة',
                valueColor: cust.dueTodayInvoicesCount > 0
                    ? BizDesignTokens.warningAmber
                    : BizDesignTokens.successGreen,
              ),
              const Divider(),
              _buildWaterfallRow(
                'إجمالي الذمم المدينة القائمة على العملاء حالياً',
                _fmtMoney(cust.totalOutstandingReceivablesMinor),
                isBold: true,
                valueColor: cust.totalOutstandingReceivablesMinor > 0
                    ? BizDesignTokens.warningAmber
                    : BizDesignTokens.successGreen,
              ),
            ],
          ),
        ),
        const SizedBox(height: BizDesignTokens.spaceMd),
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'كشف أرصدة ومديونيات العملاء والالتزام بالحد الائتماني',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              cust.customerBreakdowns.isEmpty
                  ? const Text('لا يوجد عملاء مسجلون حالياً.')
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('كود العميل')),
                          DataColumn(label: Text('اسم العميل')),
                          DataColumn(label: Text('فواتير الآجل')),
                          DataColumn(label: Text('إجمالي المبيعات الآجلة')),
                          DataColumn(label: Text('سندات القبض')),
                          DataColumn(label: Text('إجمالي المحصل')),
                          DataColumn(label: Text('الرصيد القائم حالياً')),
                          DataColumn(label: Text('الحد الائتماني')),
                          DataColumn(label: Text('الحالة الائتمانية')),
                        ],
                        rows: cust.customerBreakdowns
                            .map(
                              (c) => DataRow(
                                cells: [
                                  DataCell(Text(c.customerCode)),
                                  DataCell(Text(c.nameAr)),
                                  DataCell(
                                    Text(c.creditInvoicesCount.toString()),
                                  ),
                                  DataCell(
                                    Text(_fmtMoney(c.creditSalesNetMinor)),
                                  ),
                                  DataCell(Text(c.receiptsCount.toString())),
                                  DataCell(
                                    Text(
                                      _fmtMoney(c.receiptsCollectedMinor),
                                      style: const TextStyle(
                                        color: BizDesignTokens.successGreen,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      _fmtMoney(c.currentBalanceMinor),
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: c.currentBalanceMinor > 0
                                            ? BizDesignTokens.warningAmber
                                            : BizDesignTokens.successGreen,
                                      ),
                                    ),
                                  ),
                                  DataCell(Text(_fmtMoney(c.creditLimitMinor))),
                                  DataCell(
                                    Text(
                                      c.isOverCreditLimit
                                          ? 'تجاوز الحد الائتماني'
                                          : 'ضمن الحد المسموح',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: c.isOverCreditLimit
                                            ? BizDesignTokens.dangerCrimson
                                            : BizDesignTokens.successGreen,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
            ],
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 8: EMPLOYEES, ATTENDANCE, ADVANCES & PAYROLL REPORT (Report 14)
  // ===========================================================================
  Widget _buildEmployeesReportTab(
    BuildContext context,
    ComprehensiveBusinessReportBundle bundle,
  ) {
    final emp = bundle.employeesReport;

    return ListView(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      children: [
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '14. ملخص تقارير الموظفين والحضور والرواتب والسلفيات',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const Divider(height: BizDesignTokens.spaceLg),
              _buildWaterfallRow(
                'إجمالي الموظفين النشطين',
                emp.totalActiveEmployeesCount.toString(),
              ),
              _buildWaterfallRow(
                'سجلات الحضور والانصراف المسجلة (حضور: ${emp.totalPresentRecordsCount} | غياب: ${emp.totalAbsentRecordsCount})',
                '${emp.totalPresentRecordsCount + emp.totalAbsentRecordsCount} سجل',
              ),
              _buildWaterfallRow(
                'إجمالي السلف المصروفة للموظفين في الفترة',
                _fmtMoney(emp.totalAdvancesIssuedMinor),
                valueColor: BizDesignTokens.warningAmber,
              ),
              _buildWaterfallRow(
                'إجمالي المكافآت والحوافز المصروفة',
                _fmtMoney(emp.totalBonusesPaidMinor),
              ),
              _buildWaterfallRow(
                'إجمالي الخصومات والجزاءات المسجلة',
                _fmtMoney(emp.totalDeductionsMinor),
              ),
              _buildWaterfallRow(
                'إجمالي الرواتب الصافية المصروفة في الفترة',
                _fmtMoney(emp.totalSalariesPaidMinor),
                isBold: true,
                valueColor: BizDesignTokens.primaryAccent,
              ),
              const Divider(),
              _buildWaterfallRow(
                'إجمالي أرصدة السلف القائمة غير المسددة حالياً',
                _fmtMoney(emp.totalOutstandingAdvancesMinor),
                isBold: true,
                valueColor: emp.totalOutstandingAdvancesMinor > 0
                    ? BizDesignTokens.warningAmber
                    : BizDesignTokens.successGreen,
              ),
            ],
          ),
        ),
        const SizedBox(height: BizDesignTokens.spaceMd),
        _ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'تفصيل مسير الرواتب والحضور والسلفيات حسب الموظف',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              emp.employeeBreakdowns.isEmpty
                  ? const Text('لا يوجد موظفون مسجلون حالياً.')
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('كود الموظف')),
                          DataColumn(label: Text('اسم الموظف')),
                          DataColumn(label: Text('المسمى الوظيفي')),
                          DataColumn(label: Text('الراتب الأساسي')),
                          DataColumn(label: Text('أيام الحضور / الغياب')),
                          DataColumn(label: Text('ساعات العمل')),
                          DataColumn(label: Text('السلف المصروفة')),
                          DataColumn(label: Text('المكافآت')),
                          DataColumn(label: Text('الخصومات')),
                          DataColumn(label: Text('الرواتب المسددة')),
                          DataColumn(label: Text('رصيد السلفة القائم')),
                        ],
                        rows: emp.employeeBreakdowns
                            .map(
                              (e) => DataRow(
                                cells: [
                                  DataCell(Text(e.employeeCode)),
                                  DataCell(Text(e.fullName)),
                                  DataCell(Text(e.jobTitle)),
                                  DataCell(
                                    Text(_fmtMoney(e.salaryAmountMinor)),
                                  ),
                                  DataCell(
                                    Text(
                                      '${e.presentDaysCount} ح / ${e.absentDaysCount} غ',
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      '${(e.totalWorkedMinutes / 60.0).toStringAsFixed(1)} س',
                                    ),
                                  ),
                                  DataCell(
                                    Text(_fmtMoney(e.advancesIssuedMinor)),
                                  ),
                                  DataCell(Text(_fmtMoney(e.bonusesPaidMinor))),
                                  DataCell(Text(_fmtMoney(e.deductionsMinor))),
                                  DataCell(
                                    Text(
                                      _fmtMoney(e.salariesPaidMinor),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: BizDesignTokens.primaryAccent,
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      _fmtMoney(e.currentAdvanceBalanceMinor),
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: e.currentAdvanceBalanceMinor > 0
                                            ? BizDesignTokens.warningAmber
                                            : BizDesignTokens.successGreen,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReportCard extends StatelessWidget {
  final Widget child;

  const _ReportCard({required this.child});

  @override
  Widget build(BuildContext context) {
    final border = RawajModulePalette.of(
      RawajModule.reports,
      isDark: Theme.of(context).brightness == Brightness.dark,
    ).border;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BizDesignTokens.radiusMd),
        side: BorderSide(color: border, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
        child: child,
      ),
    );
  }
}

class _KpiMetricCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color color;

  const _KpiMetricCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 295,
      child: _ReportCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(
                      BizDesignTokens.radiusSm,
                    ),
                  ),
                  child: Icon(icon, color: color, size: 20),
                ),
                const SizedBox(width: BizDesignTokens.spaceSm),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: BizDesignTokens.spaceSm),
            Text(
              value,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 11.5,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
