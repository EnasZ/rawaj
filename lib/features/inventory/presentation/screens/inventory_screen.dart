import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/localization/app_localizations.dart';
import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/services/refresh_connectivity_helper.dart';
import 'package:bizflow/core/theme/design_tokens.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_button.dart';
import 'package:bizflow/core/widgets/biz_dialogs.dart';
import 'package:bizflow/core/widgets/biz_state_views.dart';
import 'package:bizflow/core/widgets/biz_text_field.dart';
import 'package:bizflow/features/inventory/domain/entities/inventory_entities.dart';
import 'package:bizflow/features/inventory/presentation/controllers/inventory_controller.dart';

/// Sprint 4 Responsive Inventory, Stock Movements, Stocktaking, and Transfers Screen.
class InventoryScreen extends ConsumerStatefulWidget {
  const InventoryScreen({super.key});

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedCategoryId;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  String _formatQty(int scaled) {
    final val = scaled / AppConstants.quantityScaleFactor;
    if (scaled % AppConstants.quantityScaleFactor == 0) {
      return val.toInt().toString();
    }
    return val.toStringAsFixed(2);
  }

  int _parseQtyToScaled(String raw) {
    final parsed = double.tryParse(raw.trim()) ?? -1;
    if (parsed < 0) return -1;
    return (parsed * AppConstants.quantityScaleFactor).round();
  }

  String _formatMoney(int minor) => (minor / 100.0).toStringAsFixed(2);

  int _parseMoneyToMinor(String raw) {
    final parsed = double.tryParse(raw.trim()) ?? 0;
    if (parsed < 0) return -1;
    return (parsed * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    final strings = BizStrings.of(context);
    final inventoryAsync = ref.watch(inventoryControllerProvider);

    return inventoryAsync.when(
      loading: () => const BizLoadingView(
        message: 'جاري تحميل أرصدة المستودعات وسجل الحركات والجرد والتحويلات...',
      ),
      error: (err, _) => BizErrorView(
        title: strings.inventoryTitle,
        message: err.toString(),
        onRetry: () => ref.invalidate(inventoryControllerProvider),
      ),
      data: (invState) {
        return LayoutBuilder(
          builder: (context, screenConstraints) {
            final isNarrow = screenConstraints.maxWidth < 600;
            return Padding(
              padding: EdgeInsets.all(
                isNarrow ? BizDesignTokens.spaceSm : BizDesignTokens.spaceLg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildTopOverviewHeader(context, strings, invState),
                  const SizedBox(height: BizDesignTokens.spaceMd),
                  _buildKpiSummaryBar(context, invState),
                  const SizedBox(height: BizDesignTokens.spaceMd),
                  TabBar(
                    controller: _tabController,
                    isScrollable: true,
                    tabs: [
                      Tab(
                        icon: const Icon(Icons.warehouse_outlined),
                        text:
                            'أرصدة المستودعات والنواقص (${invState.balances.length})',
                      ),
                      Tab(
                        icon: const Icon(Icons.history_edu_outlined),
                        text: 'حركات المخزون (${invState.movements.length})',
                      ),
                      Tab(
                        icon: const Icon(Icons.fact_check_outlined),
                        text:
                            'الجرد الفعلي والفروقات (${invState.stocktakingSessions.length})',
                      ),
                      Tab(
                        icon: const Icon(Icons.local_shipping_outlined),
                        text:
                            'التحويلات المخزنية (${invState.transfers.length})',
                      ),
                    ],
                  ),
                  const SizedBox(height: BizDesignTokens.spaceMd),
                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        _buildBalancesAndAlertsTab(context, strings, invState),
                        _buildMovementsHistoryTab(context, invState),
                        _buildStocktakingTab(context, invState),
                        _buildTransfersTab(context, invState),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildTopOverviewHeader(
    BuildContext context,
    BizStrings strings,
    InventoryState state,
  ) {
    return RawajAppBar(
      title: 'المخازن وإدارة الأرصدة',
      icon: Icons.inventory_2_outlined,
      module: RawajModule.warehouses,
      onHomeTap: () => context.go(RouteNames.dashboardPath),
      onRefreshWithOutcome: () => ref
          .read(refreshConnectivityHelperProvider)
          .runCheckedRefresh(
            localReload: () async {
              ref.invalidate(inventoryControllerProvider);
              await ref.read(inventoryControllerProvider.future);
            },
          ),
      actions: [
        BizButton(
          label: 'توريد / صرف مخزني',
          icon: Icons.swap_vert,
          onPressed: state.products.isEmpty || state.warehouses.isEmpty
              ? null
              : () => _showReceiptOrIssueDialog(context, state),
        ),
        const SizedBox(width: 6),
        BizButton(
          label: 'تسوية / تصحيح معتمد',
          icon: Icons.tune,
          variant: BizButtonVariant.secondary,
          onPressed: state.products.isEmpty || state.warehouses.isEmpty
              ? null
              : () => _showAuthorizedAdjustmentDialog(context, state),
        ),
        const SizedBox(width: 6),
        BizButton(
          label: 'إنشاء تحويل مخزني',
          icon: Icons.local_shipping_outlined,
          variant: BizButtonVariant.secondary,
          onPressed: state.warehouses.length < 2 || state.products.isEmpty
              ? null
              : () => _showCreateTransferDialog(context, state),
        ),
      ],
    );
  }

  Widget _buildKpiSummaryBar(BuildContext context, InventoryState state) {
    return Wrap(
      spacing: BizDesignTokens.spaceMd,
      runSpacing: BizDesignTokens.spaceSm,
      children: [
        _buildKpiCard(
          context,
          title: 'إجمالي بنود المخزون',
          value: '${state.balances.length}',
          icon: Icons.inventory_2_outlined,
          color: BizDesignTokens.primaryBlue,
        ),
        _buildKpiCard(
          context,
          title: 'تنبيهات حد إعادة الطلب',
          value: '${state.lowStockAlertsCount}',
          icon: Icons.warning_amber_rounded,
          color: state.lowStockAlertsCount > 0
              ? BizDesignTokens.amberWarning
              : BizDesignTokens.emeraldGreen,
        ),
        _buildKpiCard(
          context,
          title: 'تحويلات بالطريق (بانتظار الاستلام)',
          value: '${state.inTransitTransfersCount}',
          icon: Icons.local_shipping_outlined,
          color: BizDesignTokens.primaryBlue,
        ),
        _buildKpiCard(
          context,
          title: 'حركات مخزنية موثقة',
          value: '${state.movements.length}',
          icon: Icons.receipt_long_outlined,
          color: BizDesignTokens.emeraldGreen,
        ),
      ],
    );
  }

  Widget _buildKpiCard(
    BuildContext context, {
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 160, maxWidth: 235),
      child: RawajGlassCard(
        module: RawajModule.warehouses,
        padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.14),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: BizDesignTokens.spaceMd),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 1: WAREHOUSE BALANCES & REORDER ALERTS (RAWAJ Category Rail + Stock Rows)
  // ---------------------------------------------------------------------------
  Widget _buildBalancesAndAlertsTab(
    BuildContext context,
    BizStrings strings,
    InventoryState state,
  ) {
    final categoryByProductId = <String, String?>{
      for (final agg in state.products) agg.product.id: agg.product.categoryId,
    };

    final visibleCategoryIds = state.balances
        .map((b) => categoryByProductId[b.productId])
        .whereType<String>()
        .toSet();
    final visibleCategories = state.selectedWarehouseId == null
        ? state.categories
        : state.categories
            .where((c) => visibleCategoryIds.contains(c.id))
            .toList();
    final effectiveCategoryId = (_selectedCategoryId != null &&
            visibleCategories.any((c) => c.id == _selectedCategoryId))
        ? _selectedCategoryId
        : null;

    final filteredBalances = state.balances.where((b) {
      if (effectiveCategoryId != null &&
          categoryByProductId[b.productId] != effectiveCategoryId) {
        return false;
      }
      if (_searchQuery.trim().isEmpty) return true;
      final q = _searchQuery.trim().toLowerCase();
      return b.productNameAr.toLowerCase().contains(q) ||
          b.productSku.toLowerCase().contains(q) ||
          b.warehouseNameAr.toLowerCase().contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RawajGlassCard(
          module: RawajModule.warehouses,
          padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
          child: Wrap(
            spacing: BizDesignTokens.spaceMd,
            runSpacing: BizDesignTokens.spaceSm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 180, maxWidth: 280),
                child: RawajSearchField(
                  controller: _searchController,
                  hintText: 'البحث في المخزون بالاسم أو الكود...',
                  onChanged: (v) => setState(() => _searchQuery = v),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 180, maxWidth: 260),
                child: DropdownButtonFormField<String?>(
                  initialValue: state.selectedWarehouseId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'تصفية حسب المستودع',
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'جميع المستودعات المصرح بها',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...state.warehouses.map(
                      (w) => DropdownMenuItem<String?>(
                        value: w.id,
                        child: Text(
                          '${w.nameAr} (${w.code})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: (whId) {
                    ref
                        .read(inventoryControllerProvider.notifier)
                        .filterByWarehouse(whId);
                  },
                ),
              ),
              FilterChip(
                label: const Text('النواقص فقط'),
                selected: state.onlyLowStock,
                onSelected: (selected) {
                  ref
                      .read(inventoryControllerProvider.notifier)
                      .toggleLowStockFilter(selected);
                },
              ),
              if (state.warehouses.isNotEmpty)
                BizButton(
                  label: 'مطابقة الأرصدة مع دفتر الحركات',
                  icon: Icons.verified_outlined,
                  variant: BizButtonVariant.secondary,
                  onPressed: () async {
                    final targetWhId = state.selectedWarehouseId ??
                        state.warehouses.first.id;
                    final report = await ref
                        .read(inventoryControllerProvider.notifier)
                        .reconcileWarehouse(targetWhId);
                    if (!context.mounted) return;
                    await BizDialogs.showInfo(
                      context: context,
                      title: 'نتيجة مطابقة أرصدة المستودع',
                      message: report.isConsistent
                          ? 'تمت مطابقة ${report.checkedVariantsCount} صنف/متغير بنجاح: الأرصدة الحالية تطابق مجموع الحركات المخزنية بنسبة 100%.'
                          : 'تنبيه: توجد فروقات غير مطابقة في ${report.mismatchedVariantIds.length} صنف.',
                    );
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: BizDesignTokens.spaceSm),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 680;
              final listWidget = filteredBalances.isEmpty
                  ? const BizEmptyView(
                      title: 'لا توجد أرصدة مخزنية مطابقة',
                      subtitle:
                          'قم بإضافة أصناف تتبع المخزون في دليل الأصناف أو قم بتسجيل سند توريد مخزني.',
                      icon: Icons.warehouse_outlined,
                    )
                  : RawajGlassCard(
                      module: RawajModule.warehouses,
                      padding: const EdgeInsets.all(BizDesignTokens.spaceSm),
                      child: ListView.separated(
                        itemCount: filteredBalances.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, idx) {
                            final b = filteredBalances[idx];
                            final isLow = b.isBelowReorderThreshold;
                            final isDark =
                                Theme.of(context).brightness == Brightness.dark;
                            final prodCatId = categoryByProductId[b.productId];
                            final prodCatName = state.categories
                                .where((c) => c.id == prodCatId)
                                .map((c) => c.nameAr)
                                .firstOrNull;
                            final catVisual = RawajCategoryPalette.forCategory(
                              categoryId: prodCatId,
                              categoryName: prodCatName ?? b.productNameAr,
                              isDark: isDark,
                            );

                            final qtyAndActions = Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: catVisual.accent
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '${_formatQty(b.quantityOnHandScaled)} ${b.baseUnitNameAr}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13,
                                        color: catVisual.accent,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  tooltip: 'توريد سريع',
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(
                                    Icons.add_circle_outline,
                                    color: BizDesignTokens.emeraldGreen,
                                  ),
                                  onPressed: () => _showReceiptOrIssueDialog(
                                    context,
                                    state,
                                    preselectedBalance: b,
                                    initialIsReceipt: true,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'صرف سريع',
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(
                                    Icons.remove_circle_outline,
                                    color: BizDesignTokens.crimsonRed,
                                  ),
                                  onPressed: () => _showReceiptOrIssueDialog(
                                    context,
                                    state,
                                    preselectedBalance: b,
                                    initialIsReceipt: false,
                                  ),
                                ),
                              ],
                            );

                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? RawajColors.darkSurface
                                        .withValues(alpha: 0.72)
                                    : Colors.white.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  width: 1.6,
                                  color: isLow
                                      ? RawajColors.warningAmber
                                          .withValues(alpha: 0.75)
                                      : catVisual.border,
                                ),
                              ),
                              child: LayoutBuilder(
                                builder: (rowCtx, rowConstraints) {
                                  final compactRow =
                                      rowConstraints.maxWidth < 460;
                                  final infoCol = Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            '${b.productNameAr} (${b.variantCode}) — ${b.warehouseNameAr}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 14.5,
                                            ),
                                          ),
                                          if (isLow)
                                            RawajStatusBadge(
                                              label:
                                                  'نقص (${_formatQty(b.reorderShortageScaled)} ${b.baseUnitNameAr})',
                                              color: RawajColors.warningAmber,
                                              icon: Icons.warning_amber_rounded,
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        'SKU: ${b.productSku} • الفرع: ${b.branchNameAr} • متوسط التكلفة: ${_formatMoney(b.weightedAvgCostScaled)}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ],
                                  );

                                  if (compactRow) {
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        infoCol,
                                        const SizedBox(height: 6),
                                        Align(
                                          alignment:
                                              AlignmentDirectional.centerEnd,
                                          child: qtyAndActions,
                                        ),
                                      ],
                                    );
                                  }

                                  return Row(
                                    children: [
                                      Icon(
                                        catVisual.icon,
                                        color: catVisual.accent,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(child: infoCol),
                                      const SizedBox(width: 8),
                                      qtyAndActions,
                                    ],
                                  );
                                },
                              ),
                            );
                          },
                        ),
                      );

              final isDark = Theme.of(context).brightness == Brightness.dark;

              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 205,
                      child: RawajGlassCard(
                        module: RawajModule.warehouses,
                        padding: const EdgeInsets.all(10),
                        child: ListView(
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: RawajCategoryPill(
                                label: 'كل الأصناف (${state.balances.length})',
                                selected: effectiveCategoryId == null,
                                onTap: () =>
                                    setState(() => _selectedCategoryId = null),
                              ),
                            ),
                            ...visibleCategories.map((cat) {
                              final catPalette =
                                  RawajCategoryPalette.forCategory(
                                categoryId: cat.id,
                                categoryName: cat.nameAr,
                                isDark: isDark,
                              );
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: RawajCategoryPill(
                                  label: cat.nameAr,
                                  accentColor: catPalette.accent,
                                  selected: effectiveCategoryId == cat.id,
                                  onTap: () => setState(
                                    () => _selectedCategoryId = cat.id,
                                  ),
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: BizDesignTokens.spaceMd),
                    Expanded(child: listWidget),
                  ],
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        RawajCategoryPill(
                          label: 'كل الأصناف (${state.balances.length})',
                          selected: effectiveCategoryId == null,
                          onTap: () =>
                              setState(() => _selectedCategoryId = null),
                        ),
                        const SizedBox(width: 8),
                        ...visibleCategories.map((cat) {
                          final catPalette = RawajCategoryPalette.forCategory(
                            categoryId: cat.id,
                            categoryName: cat.nameAr,
                            isDark: isDark,
                          );
                          return Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: RawajCategoryPill(
                              label: cat.nameAr,
                              accentColor: catPalette.accent,
                              selected: effectiveCategoryId == cat.id,
                              onTap: () => setState(
                                () => _selectedCategoryId = cat.id,
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                  const SizedBox(height: BizDesignTokens.spaceSm),
                  Expanded(child: listWidget),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 2: IMMUTABLE STOCK MOVEMENT HISTORY
  // ---------------------------------------------------------------------------
  Widget _buildMovementsHistoryTab(
    BuildContext context,
    InventoryState state,
  ) {
    if (state.movements.isEmpty) {
      return const BizEmptyView(
        title: 'سجل حركات المخزون فارغ',
        subtitle:
            'كل عملية توريد أو صرف أو جرد أو تحويل يتم توثيقها هنا بشكل غير قابل للحذف أو التعديل.',
        icon: Icons.history_edu_outlined,
      );
    }

    return Card(
      child: ListView.separated(
        padding: const EdgeInsets.all(BizDesignTokens.spaceSm),
        itemCount: state.movements.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, idx) {
          final m = state.movements[idx];
          final isPositive = m.isInflow;
          final sign = isPositive ? '+' : '';
          return ListTile(
            leading: CircleAvatar(
              backgroundColor: isPositive
                  ? BizDesignTokens.emeraldGreen.withValues(alpha: 0.14)
                  : BizDesignTokens.crimsonRed.withValues(alpha: 0.14),
              child: Icon(
                isPositive ? Icons.south_west : Icons.north_east,
                color: isPositive
                    ? BizDesignTokens.emeraldGreen
                    : BizDesignTokens.crimsonRed,
              ),
            ),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    '${m.movementType.labelAr()} — ${m.productNameAr} (${m.variantCode})',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  '$sign${_formatQty(m.quantityDeltaScaled)} (${m.unitCode})',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: isPositive
                        ? BizDesignTokens.emeraldGreen
                        : BizDesignTokens.crimsonRed,
                  ),
                ),
              ],
            ),
            subtitle: Text(
              'المستودع: ${m.warehouseNameAr} • '
              'الرصيد قبل: ${_formatQty(m.balanceBeforeScaled)} ← الرصيد بعد: ${_formatQty(m.balanceAfterScaled)} • '
              'المرجع: ${m.referenceType}'
              '${m.reasonNote != null && m.reasonNote!.isNotEmpty ? " • البيان: ${m.reasonNote}" : ""}',
            ),
            onTap: () {
              BizDialogs.showInfo(
                context: context,
                title: 'تفاصيل حركة المخزون المحمية',
                message: 'معرف الحركة: ${m.id}\n'
                    'النوع: ${m.movementType.labelAr()} (${m.movementType.code})\n'
                    'الصنف: ${m.productNameAr} (${m.productSku})\n'
                    'المستودع: ${m.warehouseNameAr}\n'
                    'الكمية المدخلة: ${_formatQty(m.enteredQuantityScaled)} (معامل التحويل: ×${_formatQty(m.conversionFactorScaled)})\n'
                    'الأثر بالوحدة الأساسية: ${_formatQty(m.quantityDeltaScaled)}\n'
                    'الرصيد قبل الحركة: ${_formatQty(m.balanceBeforeScaled)}\n'
                    'الرصيد بعد الحركة: ${_formatQty(m.balanceAfterScaled)}\n'
                    'مفتاح عدم التكرار (Idempotency): ${m.idempotencyKey}\n'
                    'البيان / السبب: ${m.reasonNote ?? "-"}',
              );
            },
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 3: STOCKTAKING SESSIONS & DISCREPANCY INDICATORS
  // ---------------------------------------------------------------------------
  Widget _buildStocktakingTab(BuildContext context, InventoryState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: BizDesignTokens.spaceSm,
          runSpacing: BizDesignTokens.spaceSm,
          children: [
            Text(
              'جلسات الجرد الفعلي ومؤشرات الفروقات (العجز / الفائض)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            BizButton(
              label: 'بدء جلسة جرد جديدة',
              icon: Icons.playlist_add_check,
              onPressed: state.warehouses.isEmpty
                  ? null
                  : () => _showCreateStocktakingDialog(context, state),
            ),
          ],
        ),
        const SizedBox(height: BizDesignTokens.spaceSm),
        Expanded(
          child: state.stocktakingSessions.isEmpty
              ? const BizEmptyView(
                  title: 'لا توجد جلسات جرد مخزني',
                  subtitle:
                      'ابدأ جلسة جرد جديدة لأي مستودع لمقارنة الرصيد الدفتري بالعد الفعلي وترحيل الفروقات آلياً.',
                  icon: Icons.fact_check_outlined,
                )
              : ListView.builder(
                  itemCount: state.stocktakingSessions.length,
                  itemBuilder: (context, idx) {
                    final session = state.stocktakingSessions[idx];
                    final isDraft = session.status == StocktakingStatus.draft;
                    return Card(
                      margin: const EdgeInsets.only(
                        bottom: BizDesignTokens.spaceMd,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: BizDesignTokens.spaceSm,
                              runSpacing: BizDesignTokens.spaceSm,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'جلسة جرد رقم: ${session.sessionNumber} — ${session.warehouseNameAr}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    Text(
                                      'الحالة: ${session.status.labelAr()} • '
                                      'إجمالي الأصناف: ${session.lines.length} • '
                                      'الأصناف ذات الفروقات: ${session.discrepancyLineCount}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ],
                                ),
                                if (isDraft)
                                  Wrap(
                                    spacing: BizDesignTokens.spaceSm,
                                    runSpacing: 6,
                                    children: [
                                      BizButton(
                                        label: 'اعتماد الجرد وترحيل الفروقات',
                                        icon: Icons.check_circle_outline,
                                        onPressed: () async {
                                          try {
                                            await ref
                                                .read(
                                                  inventoryControllerProvider
                                                      .notifier,
                                                )
                                                .finalizeStocktakingSession(
                                                  sessionId: session.id,
                                                );
                                          } catch (e) {
                                            if (!context.mounted) return;
                                            await BizDialogs.showInfo(
                                              context: context,
                                              title: 'خطأ في اعتماد الجرد',
                                              message: e.toString(),
                                            );
                                          }
                                        },
                                      ),
                                      BizButton(
                                        label: 'إلغاء الجلسة',
                                        variant: BizButtonVariant.danger,
                                        onPressed: () async {
                                          await ref
                                              .read(
                                                inventoryControllerProvider
                                                    .notifier,
                                              )
                                              .cancelStocktakingSession(
                                                sessionId: session.id,
                                                reasonNote: 'إلغاء بواسطة المستخدم',
                                              );
                                        },
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                            const Divider(height: BizDesignTokens.spaceLg),
                            ...session.lines.map((line) {
                              final Color badgeColor;
                              final String discrepancyLabel;
                              if (!line.hasDiscrepancy) {
                                badgeColor = BizDesignTokens.emeraldGreen;
                                discrepancyLabel = 'مطابق (0)';
                              } else if (line.isSurplus) {
                                badgeColor = BizDesignTokens.primaryBlue;
                                discrepancyLabel =
                                    'فائض +${_formatQty(line.discrepancyQtyScaled)} ${line.baseUnitNameAr}';
                              } else {
                                badgeColor = BizDesignTokens.crimsonRed;
                                discrepancyLabel =
                                    'عجز ${_formatQty(line.discrepancyQtyScaled)} ${line.baseUnitNameAr}';
                              }

                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  '${line.productNameAr} (${line.variantCode})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  'الرصيد الدفتري المتوقع: ${_formatQty(line.expectedQtyScaled)} ${line.baseUnitNameAr} • '
                                  'العد الفعلي: ${_formatQty(line.countedQtyScaled)} ${line.baseUnitNameAr}',
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: badgeColor.withValues(
                                          alpha: 0.14,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          BizDesignTokens.radiusSm,
                                        ),
                                      ),
                                      child: Text(
                                        discrepancyLabel,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: badgeColor,
                                        ),
                                      ),
                                    ),
                                    if (isDraft) ...[
                                      const SizedBox(width: 8),
                                      IconButton(
                                        tooltip: 'تعديل العد الفعلي',
                                        icon: const Icon(Icons.edit_outlined),
                                        onPressed: () =>
                                            _showUpdateStocktakeLineDialog(
                                          context,
                                          session.id,
                                          line,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 4: INTER-WAREHOUSE & INTER-BRANCH STOCK TRANSFERS
  // ---------------------------------------------------------------------------
  Widget _buildTransfersTab(BuildContext context, InventoryState state) {
    if (state.transfers.isEmpty) {
      return const BizEmptyView(
        title: 'لا توجد تحويلات مخزنية',
        subtitle:
            'أنشئ تحويلاً مخزنياً بين مستودعين أو فرعين. لا يتم إضافة الرصيد للمستودع الوجهة إلا بعد تأكيد الاستلام الفعلي.',
        icon: Icons.local_shipping_outlined,
      );
    }

    return ListView.builder(
      itemCount: state.transfers.length,
      itemBuilder: (context, idx) {
        final t = state.transfers[idx];
        return Card(
          margin: const EdgeInsets.only(bottom: BizDesignTokens.spaceMd),
          child: Padding(
            padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: BizDesignTokens.spaceSm,
                  runSpacing: BizDesignTokens.spaceSm,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'تحويل رقم: ${t.transferNumber} (${t.isInterBranch ? "تحويل بين فروع" : "تحويل داخلي بين مستودعات"})',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          'من: ${t.sourceWarehouseNameAr} (${t.sourceBranchNameAr}) ← '
                          'إلى: ${t.destinationWarehouseNameAr} (${t.destinationBranchNameAr})',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text(
                          'الحالة: ${t.status.labelAr()}',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: t.status == StockTransferStatus.received
                                ? BizDesignTokens.emeraldGreen
                                : t.status == StockTransferStatus.cancelled
                                    ? BizDesignTokens.crimsonRed
                                    : BizDesignTokens.primaryBlue,
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: BizDesignTokens.spaceSm,
                      children: [
                        if (t.status == StockTransferStatus.draft)
                          BizButton(
                            label: 'إرسال التحويل (خصم من المصدر)',
                            icon: Icons.send_outlined,
                            onPressed: () async {
                              try {
                                await ref
                                    .read(inventoryControllerProvider.notifier)
                                    .dispatchTransfer(t.id);
                              } catch (e) {
                                if (!context.mounted) return;
                                await BizDialogs.showInfo(
                                  context: context,
                                  title: 'تعذر إرسال التحويل',
                                  message: e.toString(),
                                );
                              }
                            },
                          ),
                        if (t.status == StockTransferStatus.dispatched)
                          BizButton(
                            label: 'تأكيد الاستلام في المستودع الوجهة',
                            icon: Icons.inventory_outlined,
                            onPressed: () async {
                              try {
                                await ref
                                    .read(inventoryControllerProvider.notifier)
                                    .confirmTransferReceipt(t.id);
                              } catch (e) {
                                if (!context.mounted) return;
                                await BizDialogs.showInfo(
                                  context: context,
                                  title: 'تعذر تأكيد الاستلام',
                                  message: e.toString(),
                                );
                              }
                            },
                          ),
                        if (t.status == StockTransferStatus.draft ||
                            t.status == StockTransferStatus.dispatched)
                          BizButton(
                            label: 'إلغاء التحويل',
                            variant: BizButtonVariant.danger,
                            onPressed: () =>
                                _showCancelTransferDialog(context, t),
                          ),
                      ],
                    ),
                  ],
                ),
                if (t.status == StockTransferStatus.dispatched) ...[
                  const SizedBox(height: BizDesignTokens.spaceSm),
                  Container(
                    padding: const EdgeInsets.all(BizDesignTokens.spaceSm),
                    decoration: BoxDecoration(
                      color: BizDesignTokens.amberWarning.withValues(
                        alpha: 0.12,
                      ),
                      borderRadius: BorderRadius.circular(
                        BizDesignTokens.radiusSm,
                      ),
                    ),
                    child: const Text(
                      'تنبيه: تم خصم الأصناف من المستودع المصدر وهي حالياً بالطريق. لن تدخل في رصيد المستودع الوجهة حتى يتم الضغط على (تأكيد الاستلام).',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
                const Divider(height: BizDesignTokens.spaceMd),
                ...t.items.map(
                  (item) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.subdirectory_arrow_left, size: 18),
                    title: Text(
                      '${item.productNameAr} (${item.variantCode})',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      'الكمية المحولة: ${_formatQty(item.unitQuantityScaled)} ${item.unitNameAr} '
                      '(إجمالي بالوحدة الأساسية: ${_formatQty(item.baseQuantityScaled)})',
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // DIALOGS
  // ---------------------------------------------------------------------------

  Future<void> _showReceiptOrIssueDialog(
    BuildContext context,
    InventoryState state, {
    WarehouseStockBalanceEntity? preselectedBalance,
    bool initialIsReceipt = true,
  }) async {
    bool isReceipt = initialIsReceipt;
    String selectedWarehouseId = preselectedBalance?.warehouseId ??
        state.selectedWarehouseId ??
        state.warehouses.first.id;
    String selectedProductId =
        preselectedBalance?.productId ?? state.products.first.product.id;

    final qtyCtrl = TextEditingController(text: '1');
    final costCtrl = TextEditingController(text: '0.00');
    final reasonCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final selectedProductAgg = state.products
                    .where((p) => p.product.id == selectedProductId)
                    .firstOrNull ??
                state.products.first;
            final selectedVariant = selectedProductAgg.variants.first;
            final selectedWarehouse = state.warehouses
                .firstWhere((w) => w.id == selectedWarehouseId);

            return AlertDialog(
              title: Text(
                isReceipt ? 'سند توريد / استلام مخزني' : 'سند صرف مخزني',
              ),
              content: SizedBox(
                width: 460,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(
                            value: true,
                            label: Text('توريد (إضافة للمخزون)'),
                            icon: Icon(Icons.add_box_outlined),
                          ),
                          ButtonSegment(
                            value: false,
                            label: Text('صرف (خصم من المخزون)'),
                            icon: Icon(Icons.indeterminate_check_box_outlined),
                          ),
                        ],
                        selected: {isReceipt},
                        onSelectionChanged: (s) =>
                            setDialogState(() => isReceipt = s.first),
                      ),
                      const SizedBox(height: BizDesignTokens.spaceMd),
                      DropdownButtonFormField<String>(
                        initialValue: selectedWarehouseId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'المستودع',
                        ),
                        items: state.warehouses
                            .map(
                              (w) => DropdownMenuItem<String>(
                                value: w.id,
                                child: Text(
                                  '${w.nameAr} (${w.code})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setDialogState(() => selectedWarehouseId = val);
                          }
                        },
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      DropdownButtonFormField<String>(
                        initialValue: selectedProductId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'الصنف',
                        ),
                        items: state.products
                            .map(
                              (p) => DropdownMenuItem<String>(
                                value: p.product.id,
                                child: Text(
                                  '${p.product.nameAr} (${p.product.sku})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setDialogState(() => selectedProductId = val);
                          }
                        },
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      BizTextField(
                        controller: qtyCtrl,
                        label: 'الكمية بالوحدة الأساسية',
                        keyboardType: TextInputType.number,
                      ),
                      if (isReceipt) ...[
                        const SizedBox(height: BizDesignTokens.spaceSm),
                        BizTextField(
                          controller: costCtrl,
                          label: 'تكلفة الوحدة (اختياري لتحديث متوسط التكلفة)',
                          keyboardType: TextInputType.number,
                        ),
                      ],
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      BizTextField(
                        controller: reasonCtrl,
                        label: 'البيان / الملاحظات (اختياري)',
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
                BizButton(
                  label: 'حفظ وترحيل الحركة',
                  onPressed: () async {
                    final qtyScaled = _parseQtyToScaled(qtyCtrl.text);
                    final costMinor = _parseMoneyToMinor(costCtrl.text);

                    try {
                      await ref
                          .read(inventoryControllerProvider.notifier)
                          .recordReceiptOrIssue(
                            branchId: selectedWarehouse.branchId,
                            warehouseId: selectedWarehouse.id,
                            productId: selectedProductAgg.product.id,
                            variantId: selectedVariant.id,
                            unitId: selectedProductAgg.product.baseUnitId,
                            isReceipt: isReceipt,
                            conversionFactorScaled:
                                AppConstants.quantityScaleFactor,
                            enteredQuantityScaled: qtyScaled,
                            unitCostMinor: costMinor,
                            reasonNote: reasonCtrl.text,
                          );
                      if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                    } catch (e) {
                      if (!dialogCtx.mounted) return;
                      await BizDialogs.showInfo(
                        context: dialogCtx,
                        title: 'تعذر تنفيذ الحركة المخزنية',
                        message: e.toString(),
                      );
                    }
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showAuthorizedAdjustmentDialog(
    BuildContext context,
    InventoryState state,
  ) async {
    bool isAddition = true;
    bool isAuthorizedCorrection = true;
    String selectedWarehouseId =
        state.selectedWarehouseId ?? state.warehouses.first.id;
    String selectedProductId = state.products.first.product.id;

    final qtyCtrl = TextEditingController(text: '1');
    final reasonCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final selectedProductAgg = state.products
                    .where((p) => p.product.id == selectedProductId)
                    .firstOrNull ??
                state.products.first;
            final selectedVariant = selectedProductAgg.variants.first;
            final selectedWarehouse = state.warehouses
                .firstWhere((w) => w.id == selectedWarehouseId);

            return AlertDialog(
              title: const Text('تسوية مخزنية / تصحيح رصيد معتمد'),
              content: SizedBox(
                width: 460,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(
                            value: true,
                            label: Text('زيادة رصيد (+)'),
                          ),
                          ButtonSegment(
                            value: false,
                            label: Text('تخفيض / عجز (-)'),
                          ),
                        ],
                        selected: {isAddition},
                        onSelectionChanged: (s) =>
                            setDialogState(() => isAddition = s.first),
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      SwitchListTile(
                        title: const Text('تصحيح إداري معتمد (Authorized Correction)'),
                        value: isAuthorizedCorrection,
                        onChanged: (v) =>
                            setDialogState(() => isAuthorizedCorrection = v),
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      DropdownButtonFormField<String>(
                        initialValue: selectedWarehouseId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'المستودع',
                        ),
                        items: state.warehouses
                            .map(
                              (w) => DropdownMenuItem<String>(
                                value: w.id,
                                child: Text(
                                  '${w.nameAr} (${w.code})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setDialogState(() => selectedWarehouseId = val);
                          }
                        },
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      DropdownButtonFormField<String>(
                        initialValue: selectedProductId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'الصنف',
                        ),
                        items: state.products
                            .map(
                              (p) => DropdownMenuItem<String>(
                                value: p.product.id,
                                child: Text(
                                  '${p.product.nameAr} (${p.product.sku})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setDialogState(() => selectedProductId = val);
                          }
                        },
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      BizTextField(
                        controller: qtyCtrl,
                        label: 'الكمية المراد تسويتها',
                        keyboardType: TextInputType.number,
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      BizTextField(
                        controller: reasonCtrl,
                        label: 'سبب التسوية / التصحيح (إلزامي للتدقيق)',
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
                BizButton(
                  label: 'اعتماد التسوية',
                  onPressed: () async {
                    final qtyScaled = _parseQtyToScaled(qtyCtrl.text);
                    try {
                      await ref
                          .read(inventoryControllerProvider.notifier)
                          .recordAuthorizedAdjustment(
                            branchId: selectedWarehouse.branchId,
                            warehouseId: selectedWarehouse.id,
                            productId: selectedProductAgg.product.id,
                            variantId: selectedVariant.id,
                            unitId: selectedProductAgg.product.baseUnitId,
                            isAddition: isAddition,
                            isAuthorizedCorrection: isAuthorizedCorrection,
                            conversionFactorScaled:
                                AppConstants.quantityScaleFactor,
                            enteredQuantityScaled: qtyScaled,
                            reasonNote: reasonCtrl.text,
                          );
                      if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                    } catch (e) {
                      if (!dialogCtx.mounted) return;
                      await BizDialogs.showInfo(
                        context: dialogCtx,
                        title: 'تعذر حفظ التسوية المخزنية',
                        message: e.toString(),
                      );
                    }
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showCreateStocktakingDialog(
    BuildContext context,
    InventoryState state,
  ) async {
    String selectedWarehouseId =
        state.selectedWarehouseId ?? state.warehouses.first.id;
    final numberCtrl = TextEditingController(
      text: 'ST-${DateTime.now().millisecondsSinceEpoch % 100000}',
    );
    final notesCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final wh = state.warehouses
                .firstWhere((w) => w.id == selectedWarehouseId);
            return AlertDialog(
              title: const Text('بدء جلسة جرد فعلي جديدة'),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: selectedWarehouseId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'المستودع المراد جرده',
                      ),
                      items: state.warehouses
                          .map(
                            (w) => DropdownMenuItem<String>(
                              value: w.id,
                              child: Text(
                                '${w.nameAr} (${w.code})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() => selectedWarehouseId = val);
                        }
                      },
                    ),
                    const SizedBox(height: BizDesignTokens.spaceSm),
                    BizTextField(
                      controller: numberCtrl,
                      label: 'رقم جلسة الجرد',
                    ),
                    const SizedBox(height: BizDesignTokens.spaceSm),
                    BizTextField(
                      controller: notesCtrl,
                      label: 'ملاحظات الجرد (اختياري)',
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('إلغاء'),
                ),
                BizButton(
                  label: 'إنشاء جلسة الجرد',
                  onPressed: () async {
                    try {
                      await ref
                          .read(inventoryControllerProvider.notifier)
                          .startStocktakingSession(
                            branchId: wh.branchId,
                            warehouseId: wh.id,
                            sessionNumber: numberCtrl.text,
                            notes: notesCtrl.text,
                          );
                      if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                    } catch (e) {
                      if (!dialogCtx.mounted) return;
                      await BizDialogs.showInfo(
                        context: dialogCtx,
                        title: 'تعذر بدء جلسة الجرد',
                        message: e.toString(),
                      );
                    }
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showUpdateStocktakeLineDialog(
    BuildContext context,
    String sessionId,
    StocktakingLineEntity line,
  ) async {
    final countedCtrl = TextEditingController(
      text: _formatQty(line.countedQtyScaled),
    );
    final reasonCtrl = TextEditingController(text: line.reasonNote ?? '');

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          title: Text('تحديث العد الفعلي — ${line.productNameAr}'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'الرصيد الدفتري المتوقع: ${_formatQty(line.expectedQtyScaled)} ${line.baseUnitNameAr}',
                ),
                const SizedBox(height: BizDesignTokens.spaceSm),
                BizTextField(
                  controller: countedCtrl,
                  label: 'الكمية الفعلية المعدودة',
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: BizDesignTokens.spaceSm),
                BizTextField(
                  controller: reasonCtrl,
                  label: 'ملاحظة على الفرق (اختياري)',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('إلغاء'),
            ),
            BizButton(
              label: 'حفظ العد',
              onPressed: () async {
                final countedScaled = _parseQtyToScaled(countedCtrl.text);
                try {
                  await ref
                      .read(inventoryControllerProvider.notifier)
                      .updateStocktakingCount(
                        sessionId: sessionId,
                        variantId: line.variantId,
                        countedQtyScaled: countedScaled,
                        reasonNote: reasonCtrl.text,
                      );
                  if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                } catch (e) {
                  if (!dialogCtx.mounted) return;
                  await BizDialogs.showInfo(
                    context: dialogCtx,
                    title: 'خطأ في تحديث العد',
                    message: e.toString(),
                  );
                }
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> _showCreateTransferDialog(
    BuildContext context,
    InventoryState state,
  ) async {
    String sourceWarehouseId = state.warehouses.first.id;
    String destinationWarehouseId = state.warehouses.length > 1
        ? state.warehouses[1].id
        : state.warehouses.first.id;
    String selectedProductId = state.products.first.product.id;

    final transferNumberCtrl = TextEditingController(
      text: 'TR-${DateTime.now().millisecondsSinceEpoch % 100000}',
    );
    final qtyCtrl = TextEditingController(text: '1');
    final notesCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final srcWh = state.warehouses
                .firstWhere((w) => w.id == sourceWarehouseId);
            final dstWh = state.warehouses
                .firstWhere((w) => w.id == destinationWarehouseId);
            final prodAgg = state.products
                .firstWhere((p) => p.product.id == selectedProductId);

            return AlertDialog(
              title: const Text('إنشاء مستند تحويل مخزني (مسودة)'),
              content: SizedBox(
                width: 480,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      BizTextField(
                        controller: transferNumberCtrl,
                        label: 'رقم مستند التحويل',
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      DropdownButtonFormField<String>(
                        initialValue: sourceWarehouseId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'المستودع المصدر (المرسل)',
                        ),
                        items: state.warehouses
                            .map(
                              (w) => DropdownMenuItem<String>(
                                value: w.id,
                                child: Text(
                                  '${w.nameAr} (${w.code})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setDialogState(() => sourceWarehouseId = val);
                          }
                        },
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      DropdownButtonFormField<String>(
                        initialValue: destinationWarehouseId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'المستودع الوجهة (المستلم)',
                        ),
                        items: state.warehouses
                            .map(
                              (w) => DropdownMenuItem<String>(
                                value: w.id,
                                child: Text(
                                  '${w.nameAr} (${w.code})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setDialogState(() => destinationWarehouseId = val);
                          }
                        },
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      DropdownButtonFormField<String>(
                        initialValue: selectedProductId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'الصنف المراد تحويله',
                        ),
                        items: state.products
                            .map(
                              (p) => DropdownMenuItem<String>(
                                value: p.product.id,
                                child: Text(
                                  '${p.product.nameAr} (${p.product.sku})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setDialogState(() => selectedProductId = val);
                          }
                        },
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      BizTextField(
                        controller: qtyCtrl,
                        label: 'الكمية المحولة',
                        keyboardType: TextInputType.number,
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      BizTextField(
                        controller: notesCtrl,
                        label: 'ملاحظات التحويل (اختياري)',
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
                BizButton(
                  label: 'حفظ كمسودة تحويل',
                  onPressed: () async {
                    final qtyScaled = _parseQtyToScaled(qtyCtrl.text);
                    try {
                      await ref
                          .read(inventoryControllerProvider.notifier)
                          .createTransferDraft(
                            transferNumber: transferNumberCtrl.text,
                            sourceBranchId: srcWh.branchId,
                            sourceWarehouseId: srcWh.id,
                            destinationBranchId: dstWh.branchId,
                            destinationWarehouseId: dstWh.id,
                            items: [
                              StockTransferDraftItemInput(
                                productId: prodAgg.product.id,
                                variantId: prodAgg.variants.first.id,
                                unitId: prodAgg.product.baseUnitId,
                                unitQuantityScaled: qtyScaled,
                              ),
                            ],
                            notes: notesCtrl.text,
                          );
                      if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                    } catch (e) {
                      if (!dialogCtx.mounted) return;
                      await BizDialogs.showInfo(
                        context: dialogCtx,
                        title: 'تعذر إنشاء التحويل المخزني',
                        message: e.toString(),
                      );
                    }
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showCancelTransferDialog(
    BuildContext context,
    StockTransferEntity transfer,
  ) async {
    final reasonCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          title: Text('إلغاء التحويل رقم ${transfer.transferNumber}'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (transfer.status == StockTransferStatus.dispatched)
                  const Text(
                    'ملاحظة: بما أن التحويل قد تم إرساله مسبقاً، فسيقوم النظام بإعادة الكميات المخصومة إلى المستودع المصدر آلياً بحركة استرداد موثقة.',
                  ),
                const SizedBox(height: BizDesignTokens.spaceSm),
                BizTextField(
                  controller: reasonCtrl,
                  label: 'سبب الإلغاء (إلزامي)',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('تراجع'),
            ),
            BizButton(
              label: 'تأكيد الإلغاء',
              variant: BizButtonVariant.danger,
              onPressed: () async {
                try {
                  await ref
                      .read(inventoryControllerProvider.notifier)
                      .cancelTransfer(
                        transferId: transfer.id,
                        reasonNote: reasonCtrl.text,
                      );
                  if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                } catch (e) {
                  if (!dialogCtx.mounted) return;
                  await BizDialogs.showInfo(
                    context: dialogCtx,
                    title: 'تعذر إلغاء التحويل',
                    message: e.toString(),
                  );
                }
              },
            ),
          ],
        );
      },
    );
  }
}
