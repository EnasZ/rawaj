import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/services/refresh_connectivity_helper.dart';
import 'package:bizflow/core/theme/design_tokens.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_button.dart';
import 'package:bizflow/core/widgets/biz_state_views.dart';
import 'package:bizflow/core/widgets/biz_text_field.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/cash_and_shifts/domain/entities/cash_entities.dart';
import 'package:bizflow/features/cash_and_shifts/presentation/controllers/cash_controller.dart';

/// Sprint 7 Screen: Cash Management, Shifts, Expenses, Withdrawals/Deposits & Discrepancy Review.
class CashAndShiftsScreen extends ConsumerStatefulWidget {
  const CashAndShiftsScreen({super.key});

  @override
  ConsumerState<CashAndShiftsScreen> createState() =>
      _CashAndShiftsScreenState();
}

class _CashAndShiftsScreenState extends ConsumerState<CashAndShiftsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  String _formatMoney(int minor, String currency) {
    final sign = minor < 0 ? '-' : '';
    final abs = minor.abs();
    final major = abs ~/ 100;
    final rem = (abs % 100).toString().padLeft(2, '0');
    return '$sign$major.$rem $currency';
  }

  String _formatTimestamp(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final y = dt.year;
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final asyncState = ref.watch(cashControllerProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            RawajSpacing.md,
            RawajSpacing.sm,
            RawajSpacing.md,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RawajAppBar(
                title: 'الحسابات والخزينة والورديات والمصروفات',
                icon: Icons.account_balance_wallet_rounded,
                module: RawajModule.finance,
                onHomeTap: () => context.go(RouteNames.dashboard),
                onRefreshWithOutcome: () => ref
                    .read(refreshConnectivityHelperProvider)
                    .runCheckedRefresh(
                      localReload:
                          ref.read(cashControllerProvider.notifier).refreshWorkspace,
                    ),
              ),
              const SizedBox(height: RawajSpacing.xs),
              RawajGlassCard(
                module: RawajModule.finance,
                padding: const EdgeInsets.symmetric(
                  horizontal: RawajSpacing.md,
                  vertical: 2,
                ),
                child: TabBar(
                  controller: _tabController,
                  isScrollable: true,
                  tabs: const [
                    Tab(
                      icon: Icon(Icons.point_of_sale_outlined, size: 18),
                      text: 'الوردية النشطة والصندوق',
                    ),
                    Tab(
                      icon: Icon(Icons.receipt_long_outlined, size: 18),
                      text: 'المصروفات النقدية وبنودها',
                    ),
                    Tab(
                      icon: Icon(Icons.swap_vert_circle_outlined, size: 18),
                      text: 'الإيداعات والمسحوبات وحركة النقد',
                    ),
                    Tab(
                      icon: Icon(Icons.fact_check_outlined, size: 18),
                      text: 'سجل الورديات وفروقات الجرد والملاحظات',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: asyncState.when(
            loading: () => const BizFlowLoadingView(
              message: 'جاري تحميل بيانات الصندوق والورديات والمصروفات...',
            ),
            error: (err, _) => BizFlowErrorView(
              title: 'تعذر تحميل وحدة الصندوق والورديات',
              message: err.toString(),
              onRetry: () => ref.invalidate(cashControllerProvider),
            ),
            data: (state) {
              if (state.companyId.isEmpty) {
                return const BizFlowEmptyView(
                  title: 'لا توجد شركة نشطة',
                  subtitle:
                      'يرجى تأسيس الشركة والفروع أولاً قبل إدارة الورديات النقدية.',
                  icon: Icons.store_mall_directory_outlined,
                );
              }

              return Column(
                children: [
                  _buildBranchAndKpiHeader(context, state),
                  if (state.errorMessage != null)
                    Container(
                      width: double.infinity,
                      color: RawajColors.dangerSoft,
                      padding: const EdgeInsets.symmetric(
                        horizontal: DesignTokens.spacingMd,
                        vertical: DesignTokens.spacingSm,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline,
                            color: RawajColors.danger,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              state.errorMessage!,
                              style: const TextStyle(
                                color: RawajColors.danger,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (state.successMessage != null)
                    Container(
                      width: double.infinity,
                      color: RawajColors.successSoft,
                      padding: const EdgeInsets.symmetric(
                        horizontal: DesignTokens.spacingMd,
                        vertical: DesignTokens.spacingSm,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.check_circle_outline,
                            color: RawajColors.success,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              state.successMessage!,
                              style: const TextStyle(
                                color: RawajColors.success,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        _buildActiveShiftTab(context, state),
                        _buildExpensesAndCategoriesTab(context, state),
                        _buildTreasuryAndMovementsTab(context, state),
                        _buildShiftHistoryAndDiscrepanciesTab(context, state),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildBranchAndKpiHeader(
    BuildContext context,
    CashAndShiftsState state,
  ) {
    final activeShift = state.activeShift;
    final summary = state.activeShiftSummary;

    return Container(
      padding: const EdgeInsets.all(DesignTokens.spacingMd),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: Wrap(
        spacing: DesignTokens.spacingMd,
        runSpacing: DesignTokens.spacingSm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 180, maxWidth: 260),
            child: DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: state.selectedBranchId,
              decoration: const InputDecoration(
                labelText: 'الفرع الحالي',
                prefixIcon: Icon(Icons.account_tree_outlined),
                isDense: true,
              ),
              items: state.branches
                  .map(
                    (b) => DropdownMenuItem(
                      value: b.id,
                      child: Text(b.nameAr, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (val) {
                if (val != null) {
                  ref.read(cashControllerProvider.notifier).selectBranch(val);
                }
              },
            ),
          ),
          _buildKpiBadge(
            context,
            label: 'حالة الوردية',
            value: activeShift != null
                ? 'مفتوحة (${activeShift.shiftNumber})'
                : 'لا توجد وردية مفتوحة',
            color: activeShift != null ? Colors.green : Colors.orange,
          ),
          if (activeShift != null) ...[
            _buildKpiBadge(
              context,
              label: 'الرصيد الافتتاحي',
              value: _formatMoney(
                activeShift.openingCashMinor,
                state.currencyCode,
              ),
              color: Colors.blueGrey,
            ),
            _buildKpiBadge(
              context,
              label: 'النقد المتوقع بالصندوق',
              value: _formatMoney(
                activeShift.expectedCashMinor,
                state.currencyCode,
              ),
              color: Colors.indigo,
            ),
          ],
          if (summary != null)
            _buildKpiBadge(
              context,
              label: 'صافي المصروفات النقدية بالوردية',
              value: _formatMoney(
                summary.netExpensesOutMinor,
                state.currencyCode,
              ),
              color: Colors.deepOrange,
            ),
          _buildKpiBadge(
            context,
            label: 'ورديات بفروقات بانتظار المراجعة',
            value: '${state.unreviewedDiscrepanciesCount}',
            color: state.unreviewedDiscrepanciesCount > 0
                ? Colors.red
                : Colors.teal,
          ),
        ],
      ),
    );
  }

  Widget _buildKpiBadge(
    BuildContext context, {
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(DesignTokens.radiusMd),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.bold,
                ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 1: ACTIVE SHIFT SUMMARY, OPEN SHIFT & CLOSE SHIFT
  // ===========================================================================

  Widget _buildActiveShiftTab(
    BuildContext context,
    CashAndShiftsState state,
  ) {
    final activeShift = state.activeShift;
    final summary = state.activeShiftSummary;

    if (activeShift == null) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(
            margin: const EdgeInsets.all(DesignTokens.spacingLg),
            child: Padding(
              padding: const EdgeInsets.all(DesignTokens.spacingLg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.lock_open_rounded,
                    size: 56,
                    color: Colors.indigo,
                  ),
                  const SizedBox(height: DesignTokens.spacingMd),
                  Text(
                    'لا توجد وردية صندوق مفتوحة حالياً في هذا الفرع',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: DesignTokens.spacingSm),
                  const Text(
                    'افتح وردية جديدة وحدد الرصيد النقدي الافتتاحي (العهدة) لبدء استلام المبيعات النقدية وتسجيل المصروفات وحركات الصندوق.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: DesignTokens.spacingLg),
                  BizFlowPrimaryButton(
                    label: 'فتح وردية نقدية جديدة',
                    icon: Icons.play_circle_outline,
                    onPressed: () => _showOpenShiftDialog(context, state),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(DesignTokens.spacingMd),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(DesignTokens.spacingMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: DesignTokens.spacingMd,
                  runSpacing: DesignTokens.spacingSm,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'الوردية النشطة رقم: ${activeShift.shiftNumber}',
                          style:
                              Theme.of(context).textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'أمين الصندوق: ${activeShift.cashierNameSnapshot} | الفرع: ${activeShift.branchNameAr} | وقت الفتح: ${_formatTimestamp(activeShift.openedAt)}',
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: DesignTokens.spacingSm,
                      children: [
                        BizFlowSecondaryButton(
                          label: 'تسجيل مصروف نقدي',
                          icon: Icons.money_off_csred_outlined,
                          onPressed: () =>
                              _showRecordExpenseDialog(context, state),
                        ),
                        BizFlowSecondaryButton(
                          label: 'إيداع / سحب نقدي',
                          icon: Icons.swap_horiz_outlined,
                          onPressed: () =>
                              _showTreasuryMovementDialog(context, state),
                        ),
                        BizFlowPrimaryButton(
                          label: 'جرد وإغلاق الوردية',
                          icon: Icons.lock_clock_outlined,
                          onPressed: () =>
                              _showCloseShiftDialog(context, state, activeShift),
                        ),
                      ],
                    ),
                  ],
                ),
                const Divider(height: DesignTokens.spacingLg),
                if (summary != null) ...[
                  Text(
                    'ملخص التسوية النقدية للوردية (تفرقة واضحة بين النقد المتوقع بالصندوق وتدفقات العمليات)',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: DesignTokens.spacingMd),
                  Wrap(
                    spacing: DesignTokens.spacingMd,
                    runSpacing: DesignTokens.spacingMd,
                    children: [
                      _buildBreakdownTile(
                        context,
                        title: '1. الرصيد الافتتاحي (+)',
                        amount: _formatMoney(
                          summary.openingCashMinor,
                          state.currencyCode,
                        ),
                        subtitle: 'عهدة بداية الوردية',
                        color: Colors.blueGrey,
                      ),
                      _buildBreakdownTile(
                        context,
                        title: '2. مقبوضات المبيعات النقدية (+)',
                        amount: _formatMoney(
                          summary.cashSalesInMinor,
                          state.currencyCode,
                        ),
                        subtitle: '${summary.salesMovementCount} عملية بيع نقدي',
                        color: Colors.green.shade700,
                      ),
                      _buildBreakdownTile(
                        context,
                        title: '3. مرتجعات وإلغاءات المبيعات (-)',
                        amount: _formatMoney(
                          summary.cashReturnsOutMinor +
                              summary.cashVoidsOutMinor,
                          state.currencyCode,
                        ),
                        subtitle:
                            '${summary.returnAndVoidCount} عملية مرتجع/إلغاء',
                        color: Colors.orange.shade800,
                      ),
                      _buildBreakdownTile(
                        context,
                        title: '4. إيداعات نقدية بالصندوق (+)',
                        amount: _formatMoney(
                          summary.depositsInMinor,
                          state.currencyCode,
                        ),
                        subtitle: 'تغذية صندوق معتمدة',
                        color: Colors.teal.shade700,
                      ),
                      _buildBreakdownTile(
                        context,
                        title: '5. مسحوبات وتوريد للخزينة (-)',
                        amount: _formatMoney(
                          summary.withdrawalsOutMinor,
                          state.currencyCode,
                        ),
                        subtitle: 'سحب نقدي معتمد',
                        color: Colors.purple.shade700,
                      ),
                      _buildBreakdownTile(
                        context,
                        title: '6. صافي المصروفات النقدية (-)',
                        amount: _formatMoney(
                          summary.netExpensesOutMinor,
                          state.currencyCode,
                        ),
                        subtitle:
                            '${summary.activeExpenseCount} سند مصروف فعال',
                        color: Colors.red.shade700,
                      ),
                      _buildBreakdownTile(
                        context,
                        title: 'النقد المتوقع بالصندوق (=)',
                        amount: _formatMoney(
                          summary.expectedCashMinor,
                          state.currencyCode,
                        ),
                        subtitle:
                            'رصيد الصندوق الدفتري المتوقع قبل العد الفعلي (ليس صافي ربح محاسبي)',
                        color: Colors.indigo.shade800,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: DesignTokens.spacingMd),
        _buildActiveShiftNotesSection(context, state, activeShift, summary),
      ],
    );
  }

  Widget _buildActiveShiftNotesSection(
    BuildContext context,
    CashAndShiftsState state,
    CashShiftEntity activeShift,
    EmployeeShiftSummaryEntity? summary,
  ) {
    final user = ref.watch(authControllerProvider).valueOrNull;
    final accessContext = user?.toAccessContext();
    final isManagerOrOwner = (accessContext?.isOwner ?? false) ||
        (user?.roleCode == RoleCodes.manager) ||
        (accessContext?.hasPermission(PermissionKeys.cashTreasuryManage) ?? false);
    final notes = summary?.shiftNotes ?? const <ShiftNoteEntity>[];
    final auditLogs = summary?.shiftNoteAuditLogs ?? const <ShiftNoteAuditEntryEntity>[];

    return RawajGlassCard(
      module: RawajModule.finance,
      padding: const EdgeInsets.all(DesignTokens.spacingMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.sticky_note_2_outlined,
                      color: RawajColors.navy),
                  const SizedBox(width: 8),
                  Text(
                    'ملاحظات الوردية (Shift Notes) — ${activeShift.totalNotesIndicatorCount}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () =>
                        _showShiftDetailsAndNotesDialog(context, activeShift),
                    icon: const Icon(Icons.history_edu_rounded, size: 17),
                    label: const Text('تفاصيل وسجل التعديلات'),
                  ),
                  FilledButton.icon(
                    onPressed: () => _showAddOrEditShiftNoteDialog(
                      context,
                      shiftId: activeShift.id,
                    ),
                    icon: const Icon(Icons.add_comment_outlined, size: 17),
                    label: const Text('إضافة ملاحظة'),
                  ),
                ],
              ),
            ],
          ),
          if (activeShift.openingNotes != null &&
              activeShift.openingNotes!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: RawajColors.infoSoft,
                borderRadius: RawajRadius.circularSm,
              ),
              child: Text(
                'ملاحظة فتح الوردية (${activeShift.cashierNameSnapshot}): ${activeShift.openingNotes!}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: RawajColors.navy,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (notes.isEmpty)
            const Text(
              'لا توجد ملاحظات إضافية مسجلة على هذه الوردية بعد.',
              style: TextStyle(color: Colors.blueGrey),
            )
          else
            Column(
              children: [
                for (final note in notes)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: RawajRadius.circularSm,
                      border: Border.all(color: Theme.of(context).dividerColor),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.comment_outlined,
                            size: 18, color: RawajColors.navy),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                note.noteText,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'الكاتب: ${note.authorNameSnapshot} | الفرع: ${activeShift.branchNameAr} | ${_formatTimestamp(note.createdAt)}'
                                '${note.wasEdited ? " (معدّلة ${_formatTimestamp(note.updatedAt)})" : ""}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        if (isManagerOrOwner ||
                            (activeShift.isOpen &&
                                note.authorUserId == user?.id)) ...[
                          IconButton(
                            tooltip: 'تعديل الملاحظة',
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            onPressed: () => _showAddOrEditShiftNoteDialog(
                              context,
                              shiftId: activeShift.id,
                              existingNote: note,
                            ),
                          ),
                          IconButton(
                            tooltip: 'حذف الملاحظة',
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: RawajColors.danger,
                            ),
                            onPressed: () =>
                                _confirmDeleteShiftNote(context, note),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          if (isManagerOrOwner && auditLogs.isNotEmpty) ...[
            const Divider(height: 18),
            Text(
              'سجل تعديلات وحذف الملاحظات (متاح للمدير والمالك - ${auditLogs.length}):',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 6),
            for (final log in auditLogs.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• [${log.actionType}] ${log.actorNameSnapshot} (${_formatTimestamp(log.createdAt)}): '
                  '${log.previousText ?? ""} → ${log.newText ?? "(محذوفة)"}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildBreakdownTile(
    BuildContext context, {
    required String title,
    required String amount,
    required String subtitle,
    required Color color,
  }) {
    return Container(
      width: 250,
      padding: const EdgeInsets.all(DesignTokens.spacingMd),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(DesignTokens.radiusMd),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            amount,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: color,
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 2: CASH EXPENSES & EXPENSE CATEGORIES
  // ===========================================================================

  Widget _buildExpensesAndCategoriesTab(
    BuildContext context,
    CashAndShiftsState state,
  ) {
    return Padding(
      padding: const EdgeInsets.all(DesignTokens.spacingMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: DesignTokens.spacingMd,
            runSpacing: DesignTokens.spacingSm,
            alignment: WrapAlignment.spaceBetween,
            children: [
              BizFlowPrimaryButton(
                label: 'تسجيل سند مصروف نقدي',
                icon: Icons.add_card_outlined,
                onPressed: state.activeShift == null
                    ? null
                    : () => _showRecordExpenseDialog(context, state),
              ),
              BizFlowSecondaryButton(
                label: 'إضافة تصنيف مصروفات جديد',
                icon: Icons.category_outlined,
                onPressed: () =>
                    _showCreateExpenseCategoryDialog(context, state),
              ),
            ],
          ),
          const SizedBox(height: DesignTokens.spacingMd),
          Wrap(
            spacing: DesignTokens.spacingSm,
            runSpacing: DesignTokens.spacingXs,
            children: state.expenseCategories
                .map(
                  (c) => Chip(
                    avatar: const Icon(Icons.label_outline, size: 16),
                    label: Text('${c.code} — ${c.nameAr}'),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: DesignTokens.spacingMd),
          Expanded(
            child: state.expenses.isEmpty
                ? const BizFlowEmptyView(
                    title: 'لا توجد مصروفات نقدية مسجلة',
                    subtitle:
                        'يمكنك تسجيل المصروفات النقدية على الوردية المفتوحة مع ربطها بتصنيف المصروف.',
                    icon: Icons.receipt_long_outlined,
                  )
                : ListView.separated(
                    itemCount: state.expenses.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final exp = state.expenses[index];
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: exp.isReversed
                              ? Colors.grey.shade200
                              : Colors.red.shade50,
                          child: Icon(
                            exp.isReversed
                                ? Icons.undo_rounded
                                : Icons.trending_down_rounded,
                            color: exp.isReversed ? Colors.grey : Colors.red,
                          ),
                        ),
                        title: Text(
                          '${exp.expenseNumber} — ${exp.categoryNameArSnapshot}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            decoration: exp.isReversed
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        subtitle: Text(
                          'الوردية: ${exp.shiftNumber} | المستفيد: ${exp.beneficiaryName ?? "-"} | المرجع: ${exp.referenceNumber ?? "-"} | ${_formatTimestamp(exp.createdAt)}'
                          '${exp.isReversed ? "\n[معكوس للتصحيح: ${exp.reversalReason}]" : ""}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _formatMoney(exp.amountMinor, exp.currencyCode),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color:
                                    exp.isReversed ? Colors.grey : Colors.red,
                              ),
                            ),
                            if (!exp.isReversed &&
                                state.activeShift?.id == exp.shiftId) ...[
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'عكس/تصحيح المصروف مع سجل تدقيق',
                                icon: const Icon(Icons.replay_circle_filled),
                                onPressed: () =>
                                    _showReverseExpenseDialog(context, exp),
                              ),
                            ],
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
  // TAB 3: AUTHORIZED DEPOSITS, WITHDRAWALS & UNIFIED CASH MOVEMENTS LEDGER
  // ===========================================================================

  Widget _buildTreasuryAndMovementsTab(
    BuildContext context,
    CashAndShiftsState state,
  ) {
    return Padding(
      padding: const EdgeInsets.all(DesignTokens.spacingMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              BizFlowPrimaryButton(
                label: 'تسجيل إيداع أو سحب نقدي معتمد',
                icon: Icons.account_balance_wallet_outlined,
                onPressed: state.activeShift == null
                    ? null
                    : () => _showTreasuryMovementDialog(context, state),
              ),
            ],
          ),
          const SizedBox(height: DesignTokens.spacingMd),
          Expanded(
            child: state.movements.isEmpty
                ? const BizFlowEmptyView(
                    title: 'لا توجد حركات نقدية مسجلة',
                    subtitle:
                        'تظهر هنا جميع حركات الصندوق (رصيد افتتاحي، مبيعات نقدية، مرتجعات، مصروفات، إيداعات ومسحوبات).',
                    icon: Icons.swap_vert_circle_outlined,
                  )
                : ListView.separated(
                    itemCount: state.movements.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final mov = state.movements[index];
                      final isInflow = mov.amountMinor >= 0;
                      return ListTile(
                        leading: Icon(
                          isInflow
                              ? Icons.arrow_downward_rounded
                              : Icons.arrow_upward_rounded,
                          color: isInflow ? Colors.green : Colors.red,
                        ),
                        title: Text(
                          '${mov.movementType.labelAr()} (${mov.sourceType})',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          'المستخدم: ${mov.cashierUserId} | التوقيت: ${_formatTimestamp(mov.createdAt)}\n${mov.notes ?? ""}',
                        ),
                        trailing: Text(
                          _formatMoney(mov.amountMinor, mov.currencyCode),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: isInflow ? Colors.green.shade700 : Colors.red,
                          ),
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
  // TAB 4: EMPLOYEE SHIFT HISTORY & CASH DISCREPANCY REVIEW
  // ===========================================================================

  Widget _buildShiftHistoryAndDiscrepanciesTab(
    BuildContext context,
    CashAndShiftsState state,
  ) {
    return Padding(
      padding: const EdgeInsets.all(DesignTokens.spacingMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              FilterChip(
                label: const Text('إظهار الورديات ذات فروقات الجرد فقط (عجز / فائض)'),
                selected: state.discrepanciesOnlyFilter,
                onSelected: (val) {
                  ref
                      .read(cashControllerProvider.notifier)
                      .toggleDiscrepanciesFilter(val);
                },
              ),
            ],
          ),
          const SizedBox(height: DesignTokens.spacingMd),
          Expanded(
            child: state.shiftsHistory.isEmpty
                ? const BizFlowEmptyView(
                    title: 'لا توجد ورديات مطابقة للفلتر',
                    subtitle: 'سيظهر هنا سجل ورديات الموظفين وفروقات الصندوق.',
                    icon: Icons.history_rounded,
                  )
                : ListView.separated(
                    itemCount: state.shiftsHistory.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final sh = state.shiftsHistory[index];
                      final disc = sh.discrepancyMinor ?? 0;
                      final discColor = disc == 0
                          ? Colors.green
                          : (disc < 0 ? Colors.red : Colors.orange.shade800);

                      return RawajGlassCard(
                        module: RawajModule.finance,
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        onTap: () =>
                            _showShiftDetailsAndNotesDialog(context, sh),
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${sh.shiftNumber} — ${sh.cashierNameSnapshot} (${sh.status.labelAr()})',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold),
                              ),
                              if (sh.totalNotesIndicatorCount > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: RawajColors.infoSoft,
                                    borderRadius: RawajRadius.circularXs,
                                  ),
                                  child: Text(
                                    'ملاحظات (${sh.totalNotesIndicatorCount})',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: RawajColors.navy,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'الفرع: ${sh.branchNameAr} | فتح: ${_formatTimestamp(sh.openedAt)}'
                                '${sh.closedAt != null ? " | إغلاق: ${_formatTimestamp(sh.closedAt!)}" : ""}',
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 16,
                                children: [
                                  Text(
                                    'الافتتاحي: ${_formatMoney(sh.openingCashMinor, sh.currencyCode)}',
                                  ),
                                  Text(
                                    'المتوقع: ${_formatMoney(sh.expectedCashMinor, sh.currencyCode)}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (sh.isClosed) ...[
                                    Text(
                                      'المعدود فعلياً: ${_formatMoney(sh.countedCashMinor ?? 0, sh.currencyCode)}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      'الفارق: ${_formatMoney(disc, sh.currencyCode)} (${sh.discrepancyStatus.labelAr()})',
                                      style: TextStyle(
                                        color: discColor,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              if (sh.openingNotes != null &&
                                  sh.openingNotes!.trim().isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    'ملاحظة الفتح: ${sh.openingNotes}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: RawajColors.navy,
                                    ),
                                  ),
                                ),
                              if (sh.closingNotes != null &&
                                  sh.closingNotes!.trim().isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    'ملاحظة الإغلاق: ${sh.closingNotes}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: RawajColors.blue,
                                    ),
                                  ),
                                ),
                              if (sh.discrepancyReviewNote != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    'ملاحظة مراجعة الإدارة: ${sh.discrepancyReviewNote}',
                                    style: const TextStyle(color: Colors.teal),
                                  ),
                                ),
                            ],
                          ),
                          trailing: Wrap(
                            spacing: 6,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () =>
                                    _showShiftDetailsAndNotesDialog(
                                        context, sh),
                                icon: const Icon(
                                    Icons.sticky_note_2_outlined,
                                    size: 16),
                                label: const Text('التفاصيل والملاحظات'),
                              ),
                              if (sh.needsDiscrepancyReview)
                                BizFlowSecondaryButton(
                                  label: 'مراجعة الفارق',
                                  icon: Icons.verified_user_outlined,
                                  onPressed: () =>
                                      _showReviewDiscrepancyDialog(context, sh),
                                ),
                            ],
                          ),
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

  Future<void> _showOpenShiftDialog(
    BuildContext context,
    CashAndShiftsState state,
  ) async {
    final openingCtrl = TextEditingController(text: '0.00');
    final notesCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('فتح وردية صندوق جديدة'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BizFlowTextField(
                controller: openingCtrl,
                label: 'الرصيد النقدي الافتتاحي بالعهدة (${state.currencyCode})',
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
              ),
              const SizedBox(height: DesignTokens.spacingMd),
              BizFlowTextField(
                controller: notesCtrl,
                label: 'ملاحظات فتح الوردية (اختياري)',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              final parsed = double.tryParse(openingCtrl.text.trim()) ?? 0.0;
              final minor = (parsed * 100).round();
              final ok =
                  await ref.read(cashControllerProvider.notifier).openShift(
                        openingCashMinor: minor,
                        openingNotes: notesCtrl.text.trim().isEmpty
                            ? null
                            : notesCtrl.text.trim(),
                      );
              if (ok && dialogCtx.mounted) {
                Navigator.of(dialogCtx).pop();
              }
            },
            child: const Text('فتح الوردية الآن'),
          ),
        ],
      ),
    );
  }

  Future<void> _showCloseShiftDialog(
    BuildContext context,
    CashAndShiftsState state,
    CashShiftEntity activeShift,
  ) async {
    final countedCtrl = TextEditingController(
      text: (activeShift.expectedCashMinor / 100).toStringAsFixed(2),
    );
    final notesCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final parsed = double.tryParse(countedCtrl.text.trim()) ?? 0.0;
          final countedMinor = (parsed * 100).round();
          final previewDisc = activeShift.previewDiscrepancyMinor(countedMinor);

          return AlertDialog(
            title: Text('جرد وإغلاق الوردية (${activeShift.shiftNumber})'),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'النقد المتوقع بالصندوق دفترياً: ${_formatMoney(activeShift.expectedCashMinor, state.currencyCode)}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: DesignTokens.spacingMd),
                  BizFlowTextField(
                    controller: countedCtrl,
                    label:
                        'النقد الفعلي المعدود بالصندوق (${state.currencyCode})',
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setDialogState(() {}),
                  ),
                  const SizedBox(height: DesignTokens.spacingSm),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(DesignTokens.spacingSm),
                    decoration: BoxDecoration(
                      color: previewDisc == 0
                          ? Colors.green.shade50
                          : (previewDisc < 0
                              ? Colors.red.shade50
                              : Colors.orange.shade50),
                      borderRadius:
                          BorderRadius.circular(DesignTokens.radiusSm),
                    ),
                    child: Text(
                      previewDisc == 0
                          ? 'نتيجة الجرد: مطابق تماماً (0.00)'
                          : (previewDisc < 0
                              ? 'نتيجة الجرد: عجز في الصندوق بمقدار ${_formatMoney(previewDisc, state.currencyCode)}'
                              : 'نتيجة الجرد: فائض في الصندوق بمقدار +${_formatMoney(previewDisc, state.currencyCode)}'),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: previewDisc == 0
                            ? Colors.green.shade800
                            : (previewDisc < 0
                                ? Colors.red.shade800
                                : Colors.orange.shade900),
                      ),
                    ),
                  ),
                  const SizedBox(height: DesignTokens.spacingMd),
                  BizFlowTextField(
                    controller: notesCtrl,
                    label: 'ملاحظات إغلاق الوردية / تفسير الفروقات',
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: const Text('تراجع'),
              ),
              FilledButton(
                onPressed: () async {
                  final ok = await ref
                      .read(cashControllerProvider.notifier)
                      .closeActiveShift(
                        countedCashMinor: countedMinor,
                        closingNotes: notesCtrl.text.trim().isEmpty
                            ? null
                            : notesCtrl.text.trim(),
                      );
                  if (ok && dialogCtx.mounted) {
                    Navigator.of(dialogCtx).pop();
                  }
                },
                child: const Text('اعتماد الجرد وإغلاق الوردية نهائياً'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showRecordExpenseDialog(
    BuildContext context,
    CashAndShiftsState state,
  ) async {
    final activeCategories =
        state.expenseCategories.where((c) => c.isActive).toList();
    if (activeCategories.isEmpty) return;

    String selectedCategoryId = activeCategories.first.id;
    final amountCtrl = TextEditingController();
    final beneficiaryCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('تسجيل سند مصروف نقدي من الصندوق'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: selectedCategoryId,
                    decoration: const InputDecoration(
                      labelText: 'تصنيف المصروف',
                    ),
                    items: activeCategories
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(c.nameAr, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() => selectedCategoryId = val);
                      }
                    },
                  ),
                  const SizedBox(height: DesignTokens.spacingMd),
                  BizFlowTextField(
                    controller: amountCtrl,
                    label: 'المبلغ (${state.currencyCode})',
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                  const SizedBox(height: DesignTokens.spacingMd),
                  BizFlowTextField(
                    controller: beneficiaryCtrl,
                    label: 'اسم المستفيد / الجهة (اختياري)',
                  ),
                  const SizedBox(height: DesignTokens.spacingMd),
                  BizFlowTextField(
                    controller: refCtrl,
                    label: 'رقم الإيصال / الفاتورة الورقية (اختياري)',
                  ),
                  const SizedBox(height: DesignTokens.spacingMd),
                  BizFlowTextField(
                    controller: notesCtrl,
                    label: 'البيان / الملاحظات',
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final parsed = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                final minor = (parsed * 100).round();
                final ok = await ref
                    .read(cashControllerProvider.notifier)
                    .recordExpense(
                      categoryId: selectedCategoryId,
                      amountMinor: minor,
                      beneficiaryName: beneficiaryCtrl.text.trim().isEmpty
                          ? null
                          : beneficiaryCtrl.text.trim(),
                      referenceNumber: refCtrl.text.trim().isEmpty
                          ? null
                          : refCtrl.text.trim(),
                      notes: notesCtrl.text.trim().isEmpty
                          ? null
                          : notesCtrl.text.trim(),
                    );
                if (ok && dialogCtx.mounted) {
                  Navigator.of(dialogCtx).pop();
                }
              },
              child: const Text('حفظ وصرف المبلغ'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showReverseExpenseDialog(
    BuildContext context,
    CashExpenseEntity expense,
  ) async {
    final reasonCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('عكس سند المصروف (${expense.expenseNumber})'),
        content: SizedBox(
          width: 420,
          child: BizFlowTextField(
            controller: reasonCtrl,
            label: 'سبب عكس/تصحيح العملية (إلزامي لسجل التدقيق)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('تراجع'),
          ),
          FilledButton(
            onPressed: () async {
              final ok = await ref
                  .read(cashControllerProvider.notifier)
                  .reverseExpense(
                    expenseId: expense.id,
                    reversalReason: reasonCtrl.text,
                  );
              if (ok && dialogCtx.mounted) {
                Navigator.of(dialogCtx).pop();
              }
            },
            child: const Text('تأكيد عكس المصروف'),
          ),
        ],
      ),
    );
  }

  Future<void> _showTreasuryMovementDialog(
    BuildContext context,
    CashAndShiftsState state,
  ) async {
    var direction = TreasuryMovementDirection.withdrawalOut;
    final amountCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('تسجيل إيداع أو سحب نقدي معتمد'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<TreasuryMovementDirection>(
                  isExpanded: true,
                  initialValue: direction,
                  decoration: const InputDecoration(
                    labelText: 'نوع الحركة النقدية',
                  ),
                  items: TreasuryMovementDirection.values
                      .map(
                        (d) => DropdownMenuItem(
                          value: d,
                          child: Text(
                            d.labelAr(),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setDialogState(() => direction = val);
                    }
                  },
                ),
                const SizedBox(height: DesignTokens.spacingMd),
                BizFlowTextField(
                  controller: amountCtrl,
                  label: 'المبلغ (${state.currencyCode})',
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                ),
                const SizedBox(height: DesignTokens.spacingMd),
                BizFlowTextField(
                  controller: reasonCtrl,
                  label: 'سبب الإيداع / السحب (إلزامي)',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final parsed = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                final minor = (parsed * 100).round();
                final ok = await ref
                    .read(cashControllerProvider.notifier)
                    .recordTreasuryMovement(
                      direction: direction,
                      amountMinor: minor,
                      reasonNotes: reasonCtrl.text,
                    );
                if (ok && dialogCtx.mounted) {
                  Navigator.of(dialogCtx).pop();
                }
              },
              child: const Text('اعتماد الحركة'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCreateExpenseCategoryDialog(
    BuildContext context,
    CashAndShiftsState state,
  ) async {
    final codeCtrl = TextEditingController();
    final nameArCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('إضافة تصنيف مصروفات جديد'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BizFlowTextField(
                controller: codeCtrl,
                label: 'رمز التصنيف (مثال: EXP-RENT)',
              ),
              const SizedBox(height: DesignTokens.spacingMd),
              BizFlowTextField(
                controller: nameArCtrl,
                label: 'اسم التصنيف بالعربية',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              final ok = await ref
                  .read(cashControllerProvider.notifier)
                  .createExpenseCategory(
                    code: codeCtrl.text,
                    nameAr: nameArCtrl.text,
                  );
              if (ok && dialogCtx.mounted) {
                Navigator.of(dialogCtx).pop();
              }
            },
            child: const Text('حفظ التصنيف'),
          ),
        ],
      ),
    );
  }

  Future<void> _showReviewDiscrepancyDialog(
    BuildContext context,
    CashShiftEntity shift,
  ) async {
    final noteCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('مراجعة واعتماد فارق جرد (${shift.shiftNumber})'),
        content: SizedBox(
          width: 420,
          child: BizFlowTextField(
            controller: noteCtrl,
            label: 'قرار وملاحظة المراجعة المالية (إلزامي)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              final ok = await ref
                  .read(cashControllerProvider.notifier)
                  .reviewShiftDiscrepancy(
                    shiftId: shift.id,
                    reviewNote: noteCtrl.text,
                  );
              if (ok && dialogCtx.mounted) {
                Navigator.of(dialogCtx).pop();
              }
            },
            child: const Text('اعتماد التسوية'),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddOrEditShiftNoteDialog(
    BuildContext context, {
    required String shiftId,
    ShiftNoteEntity? existingNote,
  }) async {
    final noteCtrl = TextEditingController(text: existingNote?.noteText ?? '');
    final isEdit = existingNote != null;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(isEdit ? 'تعديل ملاحظة الوردية' : 'إضافة ملاحظة وردية'),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: noteCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'نص الملاحظة',
              hintText: 'اكتب الملاحظة التشغيلية أو المالية الخاصة بالوردية...',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              final text = noteCtrl.text.trim();
              if (text.isEmpty) return;
              final notifier = ref.read(cashControllerProvider.notifier);
              final ok = isEdit
                  ? await notifier.updateShiftNote(
                      noteId: existingNote.id,
                      newNoteText: text,
                    )
                  : await notifier.addShiftNote(
                      shiftId: shiftId,
                      noteText: text,
                    );
              if (ok && dialogCtx.mounted) {
                Navigator.of(dialogCtx).pop();
              }
            },
            child: Text(isEdit ? 'حفظ التعديل' : 'حفظ الملاحظة'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDeleteShiftNote(
    BuildContext context,
    ShiftNoteEntity note,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('حذف ملاحظة الوردية'),
        content: Text(
          'سيتم إخفاء هذه الملاحظة مع الاحتفاظ بنسختها الأصلية في سجل التعديلات والمراجعة:\n\n"${note.noteText}"',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('تراجع'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: RawajColors.danger,
            ),
            onPressed: () async {
              final ok = await ref
                  .read(cashControllerProvider.notifier)
                  .deleteShiftNote(noteId: note.id);
              if (ok && dialogCtx.mounted) {
                Navigator.of(dialogCtx).pop();
              }
            },
            child: const Text('تأكيد الحذف'),
          ),
        ],
      ),
    );
  }

  Future<void> _showShiftDetailsAndNotesDialog(
    BuildContext context,
    CashShiftEntity shift,
  ) async {
    final notifier = ref.read(cashControllerProvider.notifier);
    EmployeeShiftSummaryEntity? summary =
        await notifier.loadShiftSummaryById(shift.id);
    if (!context.mounted) return;

    final user = ref.read(authControllerProvider).valueOrNull;
    final accessContext = user?.toAccessContext();
    final isManagerOrOwner = (accessContext?.isOwner ?? false) ||
        (user?.roleCode == RoleCodes.manager) ||
        (accessContext?.hasPermission(PermissionKeys.cashTreasuryManage) ??
            false);
    final newNoteCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final notes = summary?.shiftNotes ?? const <ShiftNoteEntity>[];
          final auditLogs =
              summary?.shiftNoteAuditLogs ?? const <ShiftNoteAuditEntryEntity>[];

          return AlertDialog(
            title: Text(
              'تفاصيل وملاحظات الوردية: ${shift.shiftNumber}',
            ),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'الموظف: ${shift.cashierNameSnapshot} | الفرع: ${shift.branchNameAr}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      'الفتح: ${_formatTimestamp(shift.openedAt)}'
                      '${shift.closedAt != null ? " | الإغلاق: ${_formatTimestamp(shift.closedAt!)}" : " | (وردية مفتوحة)"}',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      children: [
                        Text(
                          'الافتتاحي: ${_formatMoney(shift.openingCashMinor, shift.currencyCode)}',
                        ),
                        Text(
                          'المتوقع: ${_formatMoney(shift.expectedCashMinor, shift.currencyCode)}',
                        ),
                        if (shift.countedCashMinor != null)
                          Text(
                            'المعدود: ${_formatMoney(shift.countedCashMinor!, shift.currencyCode)}',
                          ),
                      ],
                    ),
                    if (shift.openingNotes != null &&
                        shift.openingNotes!.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: RawajColors.infoSoft,
                          borderRadius: RawajRadius.circularXs,
                        ),
                        child: Text(
                          'ملاحظة الفتح (${shift.cashierNameSnapshot}): ${shift.openingNotes}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                    if (shift.closingNotes != null &&
                        shift.closingNotes!.trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: RawajColors.warningSoft,
                          borderRadius: RawajRadius.circularXs,
                        ),
                        child: Text(
                          'ملاحظة الإغلاق: ${shift.closingNotes}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                    const Divider(height: 20),
                    Text(
                      'قسم ملاحظات الوردية (Shift Notes — ${notes.length})',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    if (shift.isOpen || isManagerOrOwner)
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: newNoteCtrl,
                              decoration: const InputDecoration(
                                labelText: 'أضف ملاحظة مرتبطة بهذه الوردية...',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () async {
                              final txt = newNoteCtrl.text.trim();
                              if (txt.isEmpty) return;
                              final ok = await notifier.addShiftNote(
                                shiftId: shift.id,
                                noteText: txt,
                              );
                              if (ok) {
                                newNoteCtrl.clear();
                                final updated = await notifier
                                    .loadShiftSummaryById(shift.id);
                                if (ctx.mounted) {
                                  setDialogState(() => summary = updated);
                                }
                              }
                            },
                            child: const Text('إضافة'),
                          ),
                        ],
                      ),
                    const SizedBox(height: 8),
                    if (notes.isEmpty)
                      const Text(
                        'لا توجد ملاحظات مسجلة في سجل هذه الوردية.',
                        style: TextStyle(color: Colors.blueGrey),
                      )
                    else
                      for (final n in notes)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.comment_outlined, size: 18),
                          title: Text(
                            n.noteText,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            'الكاتب: ${n.authorNameSnapshot} | الفرع: ${shift.branchNameAr} | ${_formatTimestamp(n.createdAt)}'
                            '${n.wasEdited ? " (معدّلة)" : ""}',
                          ),
                          trailing: (isManagerOrOwner ||
                                  (shift.isOpen && n.authorUserId == user?.id))
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'تعديل',
                                      icon: const Icon(Icons.edit_outlined,
                                          size: 17),
                                      onPressed: () async {
                                        await _showAddOrEditShiftNoteDialog(
                                          ctx,
                                          shiftId: shift.id,
                                          existingNote: n,
                                        );
                                        final updated = await notifier
                                            .loadShiftSummaryById(shift.id);
                                        if (ctx.mounted) {
                                          setDialogState(
                                              () => summary = updated);
                                        }
                                      },
                                    ),
                                    IconButton(
                                      tooltip: 'حذف',
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 17,
                                        color: RawajColors.danger,
                                      ),
                                      onPressed: () async {
                                        await _confirmDeleteShiftNote(ctx, n);
                                        final updated = await notifier
                                            .loadShiftSummaryById(shift.id);
                                        if (ctx.mounted) {
                                          setDialogState(
                                              () => summary = updated);
                                        }
                                      },
                                    ),
                                  ],
                                )
                              : null,
                        ),
                    if (isManagerOrOwner && auditLogs.isNotEmpty) ...[
                      const Divider(height: 20),
                      Text(
                        'سجل التعديلات المحفوظ للمراجعة (${auditLogs.length})',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final log in auditLogs)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '• [${log.actionType}] ${log.actorNameSnapshot} (${_formatTimestamp(log.createdAt)}): '
                            '${log.previousText ?? ""} → ${log.newText ?? "(محذوفة)"}',
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: const Text('إغلاق'),
              ),
            ],
          );
        },
      ),
    );
  }
}
