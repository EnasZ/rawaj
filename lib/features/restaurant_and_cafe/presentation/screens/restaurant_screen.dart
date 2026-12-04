import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/services/refresh_connectivity_helper.dart';
import 'package:bizflow/core/theme/design_tokens.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_state_views.dart';
import 'package:bizflow/features/restaurant_and_cafe/domain/entities/restaurant_entities.dart';
import 'package:bizflow/features/restaurant_and_cafe/presentation/controllers/restaurant_controller.dart';

class RestaurantScreen extends ConsumerStatefulWidget {
  const RestaurantScreen({super.key});

  @override
  ConsumerState<RestaurantScreen> createState() => _RestaurantScreenState();
}

class _RestaurantScreenState extends ConsumerState<RestaurantScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  String _fmtMoney(int minor, [String currency = 'ر.س']) {
    final major = minor / 100.0;
    return '${major.toStringAsFixed(2)} $currency';
  }

  String _fmtQty(int scaled) {
    final val = scaled / AppConstants.quantityScaleFactor;
    if (val == val.roundToDouble()) {
      return val.toInt().toString();
    }
    return val.toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    final asyncState = ref.watch(restaurantControllerProvider);

    return asyncState.when(
      loading: () => const BizLoadingView(
        message: 'جاري تحميل صالة المطعم والطلبات النشطة وشاشة المطبخ...',
      ),
      error: (err, _) => BizErrorView(
        title: 'تعذر تحميل وحدة المطاعم والكافيهات',
        message: err.toString(),
        retryLabel: 'إعادة المحاولة',
        onRetry: () => ref.invalidate(restaurantControllerProvider),
      ),
      data: (ws) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildTopBar(context, ws),
            Container(
              color: Theme.of(context).colorScheme.surface,
              child: TabBar(
                controller: _tabController,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  Tab(
                    icon: const Icon(Icons.table_restaurant_rounded, size: 18),
                    text: 'خريطة الطاولات (${ws.tables.length})',
                  ),
                  Tab(
                    icon: const Icon(Icons.receipt_long_rounded, size: 18),
                    text:
                        'الطلبات وتقسيم الفاتورة (${ws.activeOrders.length})',
                  ),
                  Tab(
                    icon: const Icon(Icons.soup_kitchen_rounded, size: 18),
                    text:
                        'شاشة تحضير المطبخ KDS (${ws.operationalReport?.pendingKitchenItemsCount ?? 0})',
                  ),
                  Tab(
                    icon: const Icon(Icons.menu_book_rounded, size: 18),
                    text: 'الوصفات والمكونات والهدر (${ws.recipes.length})',
                  ),
                  const Tab(
                    icon: Icon(Icons.assessment_rounded, size: 18),
                    text: 'تقارير المطعم وتكلفة الأغذية',
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (ws.errorMessage != null)
              Container(
                color: BizDesignTokens.dangerCrimson.withValues(alpha: 0.12),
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
                        ws.errorMessage!,
                        style: const TextStyle(
                          color: BizDesignTokens.dangerCrimson,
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
                  _buildTablesOverviewTab(context, ws),
                  _buildActiveOrdersAndBillingTab(context, ws),
                  _buildKitchenDisplayTab(context, ws),
                  _buildRecipesAndWasteTab(context, ws),
                  _buildRestaurantReportsTab(context, ws),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTopBar(BuildContext context, RestaurantWorkspaceState ws) {
    final controller = ref.read(restaurantControllerProvider.notifier);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        BizDesignTokens.spaceLg,
        BizDesignTokens.spaceMd,
        BizDesignTokens.spaceLg,
        BizDesignTokens.spaceSm,
      ),
      child: RawajAppBar(
        title: 'المطاعم والكافيهات وشاشة المطبخ (KDS)',
        icon: Icons.restaurant_menu_rounded,
        module: RawajModule.restaurant,
        onHomeTap: () => context.go(RouteNames.dashboardPath),
        onRefreshWithOutcome: () => ref
            .read(refreshConnectivityHelperProvider)
            .runCheckedRefresh(
              localReload: () async {
                ref.invalidate(restaurantControllerProvider);
                await ref.read(restaurantControllerProvider.future);
              },
            ),
        actions: [
          if (ws.branches.isNotEmpty) ...[
            SizedBox(
              width: 185,
              child: DropdownButtonFormField<String>(
                initialValue: ws.selectedBranchId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'الفرع النشط',
                  isDense: true,
                ),
                items: ws.branches
                    .map(
                      (b) => DropdownMenuItem(
                        value: b.id,
                        child: Text(b.nameAr),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) controller.selectBranch(val);
                },
              ),
            ),
            const SizedBox(width: 8),
          ],
          FilledButton.icon(
            onPressed: () {
              controller.openNewOrder(
                orderType: RestaurantOrderType.takeaway,
              );
              _tabController.animateTo(1);
            },
            icon: const Icon(Icons.takeout_dining_rounded, size: 18),
            label: const Text('طلب سفري سريع'),
          ),
          const SizedBox(width: 6),
          FilledButton.tonalIcon(
            onPressed: () {
              controller.openNewOrder(
                orderType: RestaurantOrderType.delivery,
              );
              _tabController.animateTo(1);
            },
            icon: const Icon(Icons.delivery_dining_rounded, size: 18),
            label: const Text('طلب توصيل'),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 1: TABLES OVERVIEW
  // ===========================================================================
  Widget _buildTablesOverviewTab(
    BuildContext context,
    RestaurantWorkspaceState ws,
  ) {
    final controller = ref.read(restaurantControllerProvider.notifier);

    return ListView(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'خريطة الطاولات وحالة الإشغال اللحظية',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            FilledButton.icon(
              onPressed: () => _showAddTableDialog(context),
              icon: const Icon(Icons.add_rounded),
              label: const Text('إضافة طاولة جديدة'),
            ),
          ],
        ),
        const SizedBox(height: BizDesignTokens.spaceMd),
        if (ws.tables.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(BizDesignTokens.spaceXl),
              child: Center(
                child: Text(
                  'لا توجد طاولات مسجلة في هذا الفرع. اضغط "إضافة طاولة جديدة" للبدء.',
                ),
              ),
            ),
          )
        else
          Wrap(
            spacing: BizDesignTokens.spaceMd,
            runSpacing: BizDesignTokens.spaceMd,
            children: ws.tables.map((t) {
              final isOccupied = t.status == DiningTableStatus.occupied;
              final isReservedOrBill =
                  t.status == DiningTableStatus.reserved ||
                  t.status == DiningTableStatus.billPrinted;
              final Color cardTint = isOccupied
                  ? RawajColors.tableOccupiedBg
                  : (isReservedOrBill
                      ? RawajColors.tableReservedBg
                      : RawajColors.tableAvailableBg);
              final Color statusAccent = isOccupied
                  ? RawajColors.royalBlue
                  : (isReservedOrBill
                      ? RawajColors.warningAmber
                      : RawajColors.successEmerald);

              return SizedBox(
                width: 240,
                child: RawajGlassCard(
                  backgroundColor: cardTint,
                  borderColor: statusAccent.withValues(alpha: 0.55),
                  onTap: () {
                    if (t.isOccupied && t.activeOrderId != null) {
                      controller.selectOrder(t.activeOrderId!);
                      _tabController.animateTo(1);
                    } else {
                      controller.openNewOrder(
                        orderType: RestaurantOrderType.dineIn,
                        tableId: t.id,
                        guestCount: t.capacity,
                      );
                      _tabController.animateTo(1);
                    }
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: statusAccent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              t.code,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: statusAccent,
                              ),
                            ),
                          ),
                          Text(
                            '${t.capacity} مقاعد',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Icon(
                        Icons.table_bar_rounded,
                        size: 36,
                        color: statusAccent,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        t.nameAr,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      Text(
                        t.sectionNameAr,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const Divider(height: BizDesignTokens.spaceMd),
                      if (t.isOccupied) ...[
                        Text(
                          'مشغولة — ${t.activeOrderNumber ?? ''}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: statusAccent,
                          ),
                        ),
                        Text(
                          _fmtMoney(t.activeOrderNetMinor ?? 0, ws.currencyCode),
                          style: const TextStyle(
                            color: RawajColors.deepNavy,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ] else
                        Text(
                          isReservedOrBill ? 'محجوزة' : 'متاحة',
                          style: TextStyle(
                            color: statusAccent,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
      ],
    );
  }

  // ===========================================================================
  // TAB 2: ACTIVE ORDERS, BILL SPLITTING, MERGING & CANCELLATION
  // ===========================================================================
  Widget _buildActiveOrdersAndBillingTab(
    BuildContext context,
    RestaurantWorkspaceState ws,
  ) {
    final controller = ref.read(restaurantControllerProvider.notifier);
    final selectedOrder = ws.selectedOrder;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 860;
        final menuPane = RawajGlassCard(
          module: RawajModule.restaurant,
          padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
          child: ListView(
            children: [
              Text(
                'الطلبات المفتوحة حالياً (${ws.activeOrders.length})',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: ws.activeOrders.map((ord) {
                  final isSelected = ord.id == selectedOrder?.id;
                  return ChoiceChip(
                    selected: isSelected,
                    label: Text(
                      '${ord.orderNumber} (${ord.tableNameAr ?? ord.orderType.labelAr()}) — ${_fmtMoney(ord.netTotalMinor, ws.currencyCode)}',
                    ),
                    onSelected: (_) => controller.selectOrder(ord.id),
                  );
                }).toList(),
              ),
              const Divider(height: BizDesignTokens.spaceLg),
              const Text(
                'قائمة الأصناف (اضغط لإضافة الصنف مع الإضافات للمحدد)',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              Wrap(
                spacing: BizDesignTokens.spaceSm,
                runSpacing: BizDesignTokens.spaceSm,
                children: ws.menuProducts.map((prod) {
                  final defaultVar = prod.variants.firstOrNull;
                  if (defaultVar == null) return const SizedBox.shrink();
                  return SizedBox(
                    width: 190,
                    child: Card(
                      child: InkWell(
                        onTap: selectedOrder == null
                            ? null
                            : () => _showAddItemWithModifiersDialog(
                                  context,
                                  ws,
                                  prod.product.id,
                                  defaultVar.id,
                                  prod.product.baseUnitId,
                                  prod.product.nameAr,
                                  defaultVar.salePriceMinor,
                                ),
                        child: Padding(
                          padding: const EdgeInsets.all(BizDesignTokens.spaceSm),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                prod.product.nameAr,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _fmtMoney(
                                  defaultVar.salePriceMinor,
                                  ws.currencyCode,
                                ),
                                style: const TextStyle(
                                  color: BizDesignTokens.primaryAccent,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        );

        final ticketPane = RawajGlassCard(
          module: RawajModule.restaurant,
          padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
          child: selectedOrder == null
              ? const Center(
                  child: Text('اختر طلباً نشطاً أو افتح طلباً جديداً للبدء.'),
                )
              : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'طلب ${selectedOrder.orderNumber} — ${selectedOrder.tableNameAr ?? selectedOrder.orderType.labelAr()}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                Text(
                                  'الحالة: ${selectedOrder.status.labelAr()} | التكلفة التقديرية للمكونات: ${_fmtMoney(selectedOrder.estimatedFoodCostMinor, ws.currencyCode)}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          Wrap(
                            spacing: 6,
                            children: [
                              if (selectedOrder.status.isActive &&
                                  ws.tables.any((t) => !t.isOccupied))
                                OutlinedButton.icon(
                                  onPressed: () => _showTransferTableDialog(
                                    context,
                                    ws,
                                    selectedOrder,
                                  ),
                                  icon: const Icon(
                                    Icons.swap_horiz_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('نقل الطاولة'),
                                ),
                              if (selectedOrder.status.canMerge &&
                                  ws.activeOrders.length > 1)
                                OutlinedButton.icon(
                                  onPressed: () => _showMergeOrderDialog(
                                    context,
                                    ws,
                                    selectedOrder,
                                  ),
                                  icon: const Icon(
                                    Icons.merge_type_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('دمج طلب'),
                                ),
                              if (selectedOrder.status.isActive &&
                                  selectedOrder.paidAmountMinor == 0)
                                OutlinedButton.icon(
                                  onPressed: () => _showCancelOrderDialog(
                                    context,
                                    selectedOrder,
                                  ),
                                  icon: const Icon(
                                    Icons.cancel_outlined,
                                    size: 18,
                                    color: BizDesignTokens.dangerCrimson,
                                  ),
                                  label: const Text(
                                    'إلغاء الطلب',
                                    style: TextStyle(
                                      color: BizDesignTokens.dangerCrimson,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                      const Divider(),
                      Expanded(
                        child: selectedOrder.items.isEmpty
                            ? const Center(
                                child: Text(
                                  'الطلب فارغ حالياً — اضغط على الأصناف لإضافتها.',
                                ),
                              )
                            : ListView.separated(
                                itemCount: selectedOrder.items.length,
                                separatorBuilder: (_, __) =>
                                    const Divider(height: 1),
                                itemBuilder: (context, idx) {
                                  final item = selectedOrder.items[idx];
                                  return ListTile(
                                    dense: true,
                                    title: Text(
                                      '${item.productNameArSnapshot} × ${_fmtQty(item.quantityScaled)}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        decoration: item.isCancelled
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                    subtitle: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (item.modifiers.isNotEmpty)
                                          Text(
                                            'الإضافات: ${item.modifiers.map((m) => m.modifierNameAr).join('، ')}',
                                            style:
                                                const TextStyle(fontSize: 12),
                                          ),
                                        if (item.specialNotes != null &&
                                            item.specialNotes!.isNotEmpty)
                                          Text(
                                            'ملاحظة: ${item.specialNotes}',
                                            style:
                                                const TextStyle(fontSize: 12),
                                          ),
                                        Text(
                                          'حالة المطبخ: ${item.kitchenStatus.labelAr()} | مكونات مخصومة: ${item.ingredientsDeducted ? "نعم" : "لا"}',
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                      ],
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          _fmtMoney(
                                            item.lineNetMinor,
                                            ws.currencyCode,
                                          ),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        if (!item.isCancelled &&
                                            item.billedQuantityScaled == 0)
                                          IconButton(
                                            tooltip: 'إلغاء الصنف',
                                            icon: const Icon(
                                              Icons.delete_outline,
                                              color:
                                                  BizDesignTokens.dangerCrimson,
                                              size: 18,
                                            ),
                                            onPressed: () =>
                                                _showCancelItemDialog(
                                              context,
                                              selectedOrder.id,
                                              item,
                                            ),
                                          ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),
                      const Divider(),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'الإجمالي الصافي: ${_fmtMoney(selectedOrder.netTotalMinor, ws.currencyCode)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            'المسدد: ${_fmtMoney(selectedOrder.paidAmountMinor, ws.currencyCode)} | المتبقي: ${_fmtMoney(selectedOrder.remainingBalanceMinor, ws.currencyCode)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: BizDesignTokens.primaryAccent,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      Wrap(
                        spacing: BizDesignTokens.spaceSm,
                        runSpacing: BizDesignTokens.spaceSm,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: selectedOrder.pendingKitchenItems.isEmpty
                                ? null
                                : () => controller
                                    .fireOrderToKitchen(selectedOrder.id),
                            icon: const Icon(Icons.soup_kitchen_rounded),
                            label: Text(
                              'إرسال للمطبخ وخصم المكونات (${selectedOrder.pendingKitchenItems.length})',
                            ),
                          ),
                          FilledButton.icon(
                            onPressed: selectedOrder.unbilledItems.isEmpty
                                ? null
                                : () => _showSplitAndSettleBillDialog(
                                      context,
                                      ws,
                                      selectedOrder,
                                    ),
                            icon: const Icon(Icons.payments_rounded),
                            label: const Text(
                              'سداد الحساب / تقسيم الفاتورة (Split Bill)',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
        );

        if (isWide) {
          return Padding(
            padding: const EdgeInsets.all(BizDesignTokens.spaceSm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 5, child: menuPane),
                const SizedBox(width: BizDesignTokens.spaceSm),
                Expanded(flex: 6, child: ticketPane),
              ],
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.all(BizDesignTokens.spaceSm),
          child: Column(
            children: [
              Expanded(flex: 4, child: menuPane),
              const SizedBox(height: BizDesignTokens.spaceSm),
              Expanded(flex: 6, child: ticketPane),
            ],
          ),
        );
      },
    );
  }

  // ===========================================================================
  // TAB 3: KITCHEN DISPLAY SYSTEM (KDS)
  // ===========================================================================
  Widget _buildKitchenDisplayTab(
    BuildContext context,
    RestaurantWorkspaceState ws,
  ) {
    final controller = ref.read(restaurantControllerProvider.notifier);
    final kitchenOrders = ws.activeOrders
        .where(
          (o) => o.items.any(
            (i) =>
                !i.isCancelled &&
                i.kitchenStatus != KitchenPrepStatus.served,
          ),
        )
        .toList();

    if (kitchenOrders.isEmpty) {
      return const Center(
        child: Text('لا توجد طلبات قيد التحضير حالياً في شاشة المطبخ (KDS).'),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      children: [
        Wrap(
          spacing: BizDesignTokens.spaceMd,
          runSpacing: BizDesignTokens.spaceMd,
          children: kitchenOrders.map((ord) {
            return SizedBox(
              width: 340,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${ord.orderNumber} — ${ord.tableNameAr ?? ord.orderType.labelAr()}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                          Chip(
                            label: Text(
                              ord.status.labelAr(),
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                        ],
                      ),
                      const Divider(),
                      ...ord.items.where((i) => !i.isCancelled).map((item) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${_fmtQty(item.quantityScaled)} × ${item.productNameArSnapshot}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (item.modifiers.isNotEmpty)
                                      Text(
                                        '+ ${item.modifiers.map((m) => m.modifierNameAr).join('، ')}',
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    Text(
                                      item.kitchenStatus.labelAr(),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: BizDesignTokens.primaryAccent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (item.kitchenStatus ==
                                      KitchenPrepStatus.pending ||
                                  item.kitchenStatus ==
                                      KitchenPrepStatus.sentToKitchen)
                                FilledButton.tonal(
                                  onPressed: () =>
                                      controller.advanceKitchenItemStatus(
                                    orderId: ord.id,
                                    orderItemId: item.id,
                                    newStatus: KitchenPrepStatus.preparing,
                                  ),
                                  child: const Text('بدء التحضير'),
                                )
                              else if (item.kitchenStatus ==
                                  KitchenPrepStatus.preparing)
                                FilledButton(
                                  onPressed: () =>
                                      controller.advanceKitchenItemStatus(
                                    orderId: ord.id,
                                    orderItemId: item.id,
                                    newStatus: KitchenPrepStatus.ready,
                                  ),
                                  child: const Text('جاهز'),
                                )
                              else if (item.kitchenStatus ==
                                  KitchenPrepStatus.ready)
                                OutlinedButton(
                                  onPressed: () =>
                                      controller.advanceKitchenItemStatus(
                                    orderId: ord.id,
                                    orderItemId: item.id,
                                    newStatus: KitchenPrepStatus.served,
                                  ),
                                  child: const Text('تم التقديم'),
                                ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 4: RECIPES (BOM), INGREDIENT CONVERSIONS & KITCHEN WASTE
  // ===========================================================================
  Widget _buildRecipesAndWasteTab(
    BuildContext context,
    RestaurantWorkspaceState ws,
  ) {
    return ListView(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      children: [
        Wrap(
          spacing: BizDesignTokens.spaceMd,
          runSpacing: BizDesignTokens.spaceSm,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(
              'وصفات الأصناف (BOM) وتكلفة الأغذية المعيارية وتسجيل الهدر',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () => _showRecipeEditorDialog(context, ws),
                  icon: const Icon(Icons.menu_book_rounded),
                  label: const Text('تعريف / تعديل وصفة صنف (BOM)'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _showRecordWasteDialog(context, ws),
                  icon: const Icon(Icons.delete_sweep_rounded),
                  label: const Text('تسجيل هدر مطبخ / مكونات'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: BizDesignTokens.spaceMd),
        if (ws.recipes.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(BizDesignTokens.spaceLg),
              child: Text(
                'لم يتم تعريف وصفات بعد. تُخصم مكونات الوصفة تلقائياً عند إرسال الطلب للمطبخ مع احتساب معاملات تحويل الوحدات ونسبة الهدر المعياري.',
              ),
            ),
          )
        else
          ...ws.recipes.map((rec) {
            return Card(
              margin: const EdgeInsets.only(bottom: BizDesignTokens.spaceMd),
              child: Padding(
                padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${rec.productNameAr} (${rec.nameAr})',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          'سعر البيع: ${_fmtMoney(rec.salePriceMinor, ws.currencyCode)} | تكلفة الوصفة: ${_fmtMoney(rec.estimatedUnitFoodCostMinor, ws.currencyCode)} (${rec.foodCostPercent.toStringAsFixed(1)}%)',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: BizDesignTokens.primaryAccent,
                          ),
                        ),
                      ],
                    ),
                    const Divider(),
                    ...rec.ingredients.map(
                      (ing) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text(
                          '• ${ing.ingredientNameAr}: ${_fmtQty(ing.quantityScaled)} ${ing.ingredientUnitNameAr} (معامل التحويل: ${_fmtQty(ing.conversionFactorScaled)}) — التكلفة: ${_fmtMoney(ing.effectiveLineCostMinor, ws.currencyCode)}',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  // ===========================================================================
  // TAB 5: RESTAURANT OPERATIONAL & FOOD COST REPORTS
  // ===========================================================================
  Widget _buildRestaurantReportsTab(
    BuildContext context,
    RestaurantWorkspaceState ws,
  ) {
    final rep = ws.operationalReport;
    if (rep == null) {
      return const Center(child: Text('لا توجد بيانات تقارير متاحة.'));
    }

    return ListView(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      children: [
        Wrap(
          spacing: BizDesignTokens.spaceMd,
          runSpacing: BizDesignTokens.spaceMd,
          children: [
            _buildReportStatCard(
              'إجمالي الطلبات المكتملة',
              '${rep.completedOrdersCount} طلب',
              'محلي: ${rep.dineInOrdersCount} | سفري: ${rep.takeawayOrdersCount} | توصيل: ${rep.deliveryOrdersCount}',
            ),
            _buildReportStatCard(
              'صافي مبيعات المطعم والكافيه',
              _fmtMoney(rep.netRestaurantSalesMinor, ws.currencyCode),
              'النقدية المحصلة: ${_fmtMoney(rep.totalCollectedCashMinor, ws.currencyCode)}',
            ),
            _buildReportStatCard(
              'التكلفة المعيارية للوصفات (Food Cost)',
              _fmtMoney(rep.theoreticalRecipeFoodCostMinor, ws.currencyCode),
              'نسبة تكلفة الأغذية المعيارية: ${rep.theoreticalFoodCostPercent.toStringAsFixed(2)}%',
            ),
            _buildReportStatCard(
              'تكلفة الهدر والإتلاف المسجل',
              _fmtMoney(rep.recordedKitchenWasteCostMinor, ws.currencyCode),
              'التكلفة الفعلية شاملة الهدر: ${rep.actualFoodAndWasteCostPercent.toStringAsFixed(2)}%',
            ),
            _buildReportStatCard(
              'مجمل ربح المطبخ التقديري',
              _fmtMoney(rep.estimatedKitchenGrossProfitMinor, ws.currencyCode),
              'الطلبات الملغاة: ${rep.cancelledOrdersCount} | المدمجة: ${rep.mergedOrdersCount}',
            ),
          ],
        ),
        const SizedBox(height: BizDesignTokens.spaceLg),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'الأصناف الأكثر مبيعاً وربحية في المطعم والكافيه',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: BizDesignTokens.spaceSm),
                if (rep.topMenuItems.isEmpty)
                  const Text('لا توجد مبيعات مسجلة بعد.')
                else
                  DataTable(
                    columns: const [
                      DataColumn(label: Text('الصنف')),
                      DataColumn(label: Text('الكمية المباعة')),
                      DataColumn(label: Text('صافي الإيراد')),
                      DataColumn(label: Text('تكلفة الأغذية (Food Cost)')),
                      DataColumn(label: Text('نسبة التكلفة %')),
                      DataColumn(label: Text('هامش الربح')),
                    ],
                    rows: rep.topMenuItems
                        .map(
                          (item) => DataRow(
                            cells: [
                              DataCell(Text(item.itemNameAr)),
                              DataCell(Text(_fmtQty(item.quantitySoldScaled))),
                              DataCell(
                                Text(
                                  _fmtMoney(
                                    item.netRevenueMinor,
                                    ws.currencyCode,
                                  ),
                                ),
                              ),
                              DataCell(
                                Text(
                                  _fmtMoney(
                                    item.estimatedFoodCostMinor,
                                    ws.currencyCode,
                                  ),
                                ),
                              ),
                              DataCell(
                                Text(
                                  '${item.foodCostPercent.toStringAsFixed(1)}%',
                                ),
                              ),
                              DataCell(
                                Text(
                                  _fmtMoney(
                                    item.estimatedMarginMinor,
                                    ws.currencyCode,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                        .toList(),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildReportStatCard(String title, String value, String subtitle) {
    return SizedBox(
      width: 260,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(
                value,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 20,
                  color: BizDesignTokens.primaryAccent,
                ),
              ),
              const SizedBox(height: 4),
              Text(subtitle, style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // DIALOGS
  // ===========================================================================

  void _showAddTableDialog(BuildContext context) {
    final codeCtrl = TextEditingController(text: 'T-01');
    final nameCtrl = TextEditingController(text: 'طاولة رقم 1');
    final secCtrl = TextEditingController(text: 'الصالة الرئيسية');
    final capCtrl = TextEditingController(text: '4');

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة طاولة جديدة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: codeCtrl,
              decoration: const InputDecoration(labelText: 'رمز الطاولة (Code)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'اسم الطاولة'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: secCtrl,
              decoration: const InputDecoration(labelText: 'القسم / الصالة'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: capCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'عدد المقاعد'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              ref.read(restaurantControllerProvider.notifier).upsertTable(
                    code: codeCtrl.text,
                    nameAr: nameCtrl.text,
                    sectionNameAr: secCtrl.text,
                    capacity: int.tryParse(capCtrl.text) ?? 4,
                  );
              Navigator.of(ctx).pop();
            },
            child: const Text('حفظ الطاولة'),
          ),
        ],
      ),
    );
  }

  void _showAddItemWithModifiersDialog(
    BuildContext context,
    RestaurantWorkspaceState ws,
    String productId,
    String variantId,
    String unitId,
    String productNameAr,
    int basePriceMinor,
  ) {
    final qtyCtrl = TextEditingController(text: '1');
    final notesCtrl = TextEditingController();
    final modNameCtrl = TextEditingController();
    final modPriceCtrl = TextEditingController(text: '0');

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('إضافة: $productNameAr'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: qtyCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'الكمية'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: modNameCtrl,
              decoration: const InputDecoration(
                labelText: 'إضافة اختيارية (مثل: شوت إسبريسو إضافي / جبن إضافي)',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: modPriceCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'سعر الإضافة بالهللة / القرش (اختياري)',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: notesCtrl,
              decoration: const InputDecoration(
                labelText: 'ملاحظات التحضير للمطبخ (مثل: بدون بصل / سكر قليل)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final qty = double.tryParse(qtyCtrl.text) ?? 1.0;
              final qtyScaled =
                  (qty * AppConstants.quantityScaleFactor).round();
              final mods = <OrderItemModifierInput>[];
              if (modNameCtrl.text.trim().isNotEmpty) {
                mods.add(
                  OrderItemModifierInput(
                    modifierCode: 'MOD-CUSTOM',
                    modifierNameAr: modNameCtrl.text.trim(),
                    priceDeltaMinor: int.tryParse(modPriceCtrl.text) ?? 0,
                  ),
                );
              }

              ref
                  .read(restaurantControllerProvider.notifier)
                  .addItemToSelectedOrder(
                    productId: productId,
                    variantId: variantId,
                    unitId: unitId,
                    quantityScaled: qtyScaled,
                    specialNotes: notesCtrl.text.trim().isEmpty
                        ? null
                        : notesCtrl.text.trim(),
                    modifiers: mods,
                  );
              Navigator.of(ctx).pop();
            },
            child: const Text('إضافة للطلب'),
          ),
        ],
      ),
    );
  }

  void _showSplitAndSettleBillDialog(
    BuildContext context,
    RestaurantWorkspaceState ws,
    RestaurantOrderEntity order,
  ) {
    final unbilled = order.unbilledItems;
    final selectedMap = <String, bool>{
      for (final item in unbilled) item.id: true,
    };
    final cashCtrl = TextEditingController(
      text: (order.remainingBalanceMinor / 100.0).toStringAsFixed(2),
    );
    final labelCtrl = TextEditingController(text: 'سداد فاتورة مطعم');

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: Text('سداد / تقسيم فاتورة الطلب ${order.orderNumber}'),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: labelCtrl,
                    decoration: const InputDecoration(
                      labelText: 'بيان الفاتورة / الدفعة',
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...unbilled.map((item) {
                    return CheckboxListTile(
                      dense: true,
                      value: selectedMap[item.id] ?? false,
                      title: Text(
                        '${item.productNameArSnapshot} (المتبقي: ${_fmtQty(item.remainingUnbilledQuantityScaled)})',
                      ),
                      onChanged: (v) {
                        setDialogState(() {
                          selectedMap[item.id] = v ?? false;
                        });
                      },
                    );
                  }),
                  const SizedBox(height: 8),
                  TextField(
                    controller: cashCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'المبلغ النقدي المستلم (${ws.currencyCode})',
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
                onPressed: () {
                  final splitItems = unbilled
                      .where((i) => selectedMap[i.id] == true)
                      .map(
                        (i) => BillSplitItemInput(
                          orderItemId: i.id,
                          quantityToBillScaled:
                              i.remainingUnbilledQuantityScaled,
                        ),
                      )
                      .toList();
                  final paidMajor = double.tryParse(cashCtrl.text) ?? 0.0;
                  final paidMinor = (paidMajor * 100).round();

                  ref
                      .read(restaurantControllerProvider.notifier)
                      .settleBillSplit(
                        orderId: order.id,
                        splitLabelAr: labelCtrl.text,
                        splitItems: splitItems,
                        paidCashMinor: paidMinor,
                      );
                  Navigator.of(ctx).pop();
                },
                child: const Text('إصدار فاتورة مبيعات وتحصيل النقدية'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showMergeOrderDialog(
    BuildContext context,
    RestaurantWorkspaceState ws,
    RestaurantOrderEntity sourceOrder,
  ) {
    final candidates = ws.activeOrders
        .where((o) => o.id != sourceOrder.id && o.status.canMerge)
        .toList();
    if (candidates.isEmpty) return;
    String targetId = candidates.first.id;

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('دمج الطلب ${sourceOrder.orderNumber} في طلب آخر'),
        content: DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: targetId,
          decoration: const InputDecoration(labelText: 'الطلب الهدف للدمج'),
          items: candidates
              .map(
                (c) => DropdownMenuItem(
                  value: c.id,
                  child: Text(
                    '${c.orderNumber} (${c.tableNameAr ?? c.orderType.labelAr()})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: (v) {
            if (v != null) targetId = v;
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              ref.read(restaurantControllerProvider.notifier).mergeOrders(
                    sourceOrderId: sourceOrder.id,
                    targetOrderId: targetId,
                  );
              Navigator.of(ctx).pop();
            },
            child: const Text('تأكيد الدمج'),
          ),
        ],
      ),
    );
  }

  void _showCancelItemDialog(
    BuildContext context,
    String orderId,
    RestaurantOrderItemEntity item,
  ) {
    final reasonCtrl = TextEditingController();
    var wasWasted = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('إلغاء صنف: ${item.productNameArSnapshot}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'سبب الإلغاء (إلزامي لسجل التدقيق)',
                ),
              ),
              if (item.ingredientsDeducted)
                CheckboxListTile(
                  value: wasWasted,
                  title: const Text(
                    'تم تحضير الصنف فعلياً ويُعتبر هدراً (لا تُعاد المكونات للمخزون)',
                  ),
                  onChanged: (v) {
                    setDialogState(() {
                      wasWasted = v ?? false;
                    });
                  },
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('تراجع'),
            ),
            FilledButton(
              onPressed: () {
                ref.read(restaurantControllerProvider.notifier).cancelOrderItem(
                      orderId: orderId,
                      orderItemId: item.id,
                      reason: reasonCtrl.text,
                      wasPreparedAndWasted: wasWasted,
                    );
                Navigator.of(ctx).pop();
              },
              child: const Text('تأكيد الإلغاء المعتمد'),
            ),
          ],
        ),
      ),
    );
  }

  void _showCancelOrderDialog(
    BuildContext context,
    RestaurantOrderEntity order,
  ) {
    final reasonCtrl = TextEditingController();
    var wasWasted = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('إلغاء الطلب بالكامل: ${order.orderNumber}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'سبب إلغاء الطلب (إلزامي لسجل التدقيق)',
                ),
              ),
              CheckboxListTile(
                value: wasWasted,
                title: const Text(
                  'تم تحضير الأصناف وتُحسب هدر مطبخ (عدم استرداد المكونات للمخزون)',
                ),
                onChanged: (v) {
                  setDialogState(() {
                    wasWasted = v ?? false;
                  });
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('تراجع'),
            ),
            FilledButton(
              onPressed: () {
                ref
                    .read(restaurantControllerProvider.notifier)
                    .cancelEntireOrder(
                      orderId: order.id,
                      reason: reasonCtrl.text,
                      wasPreparedAndWasted: wasWasted,
                    );
                Navigator.of(ctx).pop();
              },
              child: const Text('تأكيد إلغاء الطلب'),
            ),
          ],
        ),
      ),
    );
  }

  void _showRecordWasteDialog(
    BuildContext context,
    RestaurantWorkspaceState ws,
  ) {
    if (ws.menuProducts.isEmpty) return;
    var selectedProd = ws.menuProducts.first;
    final qtyCtrl = TextEditingController(text: '1');
    final noteCtrl = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تسجيل هدر مطبخ أو تلف مكونات'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: selectedProd.product.id,
              decoration: const InputDecoration(labelText: 'الصنف أو المكون'),
              items: ws.menuProducts
                  .map(
                    (p) => DropdownMenuItem(
                      value: p.product.id,
                      child: Text(
                        p.product.nameAr,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (val) {
                if (val != null) {
                  selectedProd = ws.menuProducts
                      .firstWhere((p) => p.product.id == val);
                }
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: qtyCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'الكمية التالفة'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(
                labelText: 'سبب الهدر / التلف',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final defaultVar = selectedProd.variants.firstOrNull;
              if (defaultVar == null) return;
              final qty = double.tryParse(qtyCtrl.text) ?? 1.0;

              ref.read(restaurantControllerProvider.notifier).recordWaste(
                    wasteType: 'RAW_INGREDIENT',
                    productId: selectedProd.product.id,
                    variantId: defaultVar.id,
                    unitId: selectedProd.product.baseUnitId,
                    conversionFactorScaled: AppConstants.quantityScaleFactor,
                    quantityScaled:
                        (qty * AppConstants.quantityScaleFactor).round(),
                    reasonCode: 'SPOILAGE',
                    reasonNote: noteCtrl.text,
                  );
              Navigator.of(ctx).pop();
            },
            child: const Text('تسجيل الهدر وخصم المخزون'),
          ),
        ],
      ),
    );
  }

  void _showTransferTableDialog(
    BuildContext context,
    RestaurantWorkspaceState ws,
    RestaurantOrderEntity order,
  ) {
    final availableTables = ws.tables
        .where((t) => !t.isOccupied && t.id != order.tableId)
        .toList();
    if (availableTables.isEmpty) return;
    String targetTableId = availableTables.first.id;

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('نقل الطلب ${order.orderNumber} إلى طاولة أخرى'),
        content: DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: targetTableId,
          decoration: const InputDecoration(
            labelText: 'الطاولة الجديدة المتاحة',
            border: OutlineInputBorder(),
          ),
          items: availableTables
              .map(
                (t) => DropdownMenuItem(
                  value: t.id,
                  child: Text(
                    '${t.nameAr} (${t.code} - ${t.sectionNameAr})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: (v) {
            if (v != null) targetTableId = v;
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              ref
                  .read(restaurantControllerProvider.notifier)
                  .transferOrderTable(
                    orderId: order.id,
                    targetTableId: targetTableId,
                  );
              Navigator.of(ctx).pop();
            },
            child: const Text('تأكيد نقل الطاولة'),
          ),
        ],
      ),
    );
  }

  void _showRecipeEditorDialog(
    BuildContext context,
    RestaurantWorkspaceState ws,
  ) {
    if (ws.menuProducts.length < 2) return;
    var selectedMenuProd = ws.menuProducts.first;
    var selectedIngProd = ws.menuProducts.last;
    final recipeNameCtrl = TextEditingController(
      text: 'وصفة تحضير ${selectedMenuProd.product.nameAr}',
    );
    final yieldCtrl = TextEditingController(text: '1');
    final ingQtyCtrl = TextEditingController(text: '1');
    final wastagePctCtrl = TextEditingController(text: '5');
    final notesCtrl = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('تعريف / تعديل وصفة صنف (BOM)'),
            content: SizedBox(
              width: 500,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: selectedMenuProd.product.id,
                      decoration: const InputDecoration(
                        labelText: 'الصنف الرئيسي في قائمة الطعام',
                      ),
                      items: ws.menuProducts
                          .map(
                            (p) => DropdownMenuItem(
                              value: p.product.id,
                              child: Text(
                                p.product.nameAr,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() {
                            selectedMenuProd = ws.menuProducts
                                .firstWhere((p) => p.product.id == val);
                            recipeNameCtrl.text =
                                'وصفة تحضير ${selectedMenuProd.product.nameAr}';
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: recipeNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'اسم الوصفة المعيارية',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: yieldCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'كمية الإنتاج المعيارية للوصفة (Yield)',
                      ),
                    ),
                    const Divider(height: 24),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: selectedIngProd.product.id,
                      decoration: const InputDecoration(
                        labelText: 'المكون الخام الأساسي (المخصوم من المستودع)',
                      ),
                      items: ws.menuProducts
                          .map(
                            (p) => DropdownMenuItem(
                              value: p.product.id,
                              child: Text(
                                p.product.nameAr,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() {
                            selectedIngProd = ws.menuProducts
                                .firstWhere((p) => p.product.id == val);
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: ingQtyCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'كمية المكون لكل دفعة',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: wastagePctCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'نسبة الهدر المعياري (%)',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'ملاحظات التحضير (اختياري)',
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
                onPressed: () {
                  final menuVar = selectedMenuProd.variants.firstOrNull;
                  final ingVar = selectedIngProd.variants.firstOrNull;
                  if (menuVar == null || ingVar == null) return;

                  final yieldQty = double.tryParse(yieldCtrl.text) ?? 1.0;
                  final ingQty = double.tryParse(ingQtyCtrl.text) ?? 1.0;
                  final wastagePct =
                      double.tryParse(wastagePctCtrl.text) ?? 0.0;

                  ref.read(restaurantControllerProvider.notifier).saveRecipe(
                        productId: selectedMenuProd.product.id,
                        variantId: menuVar.id,
                        nameAr: recipeNameCtrl.text.trim(),
                        yieldQuantityScaled:
                            (yieldQty * AppConstants.quantityScaleFactor)
                                .round(),
                        prepNotes: notesCtrl.text.trim().isEmpty
                            ? null
                            : notesCtrl.text.trim(),
                        ingredients: [
                          RecipeIngredientInput(
                            ingredientProductId: selectedIngProd.product.id,
                            ingredientVariantId: ingVar.id,
                            ingredientUnitId:
                                selectedIngProd.product.baseUnitId,
                            conversionFactorScaled:
                                AppConstants.quantityScaleFactor,
                            quantityScaled:
                                (ingQty * AppConstants.quantityScaleFactor)
                                    .round(),
                            wastagePercentBps: (wastagePct * 100).round(),
                          ),
                        ],
                      );
                  Navigator.of(ctx).pop();
                },
                child: const Text('حفظ الوصفة واعتماد التكلفة'),
              ),
            ],
          );
        },
      ),
    );
  }
}
