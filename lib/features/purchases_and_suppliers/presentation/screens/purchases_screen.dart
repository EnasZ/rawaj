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
import 'package:bizflow/core/widgets/biz_state_views.dart';
import 'package:bizflow/features/purchases_and_suppliers/domain/entities/purchase_entities.dart';
import 'package:bizflow/features/purchases_and_suppliers/presentation/controllers/purchases_controller.dart';

/// Sprint 6 Responsive Purchases, Suppliers, Stock Receiving, Returns & Supplier Balances Screen.
class PurchasesScreen extends ConsumerStatefulWidget {
  const PurchasesScreen({super.key});

  @override
  ConsumerState<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends ConsumerState<PurchasesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _productSearchCtrl = TextEditingController();
  final _supplierRefCtrl = TextEditingController();
  final _invoiceDiscountCtrl = TextEditingController(text: '0');
  final _additionalCostsCtrl = TextEditingController(text: '0');
  final _paidAmountCtrl = TextEditingController(text: '0');
  final _historySearchCtrl = TextEditingController();
  String _productSearchQuery = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _productSearchCtrl.dispose();
    _supplierRefCtrl.dispose();
    _invoiceDiscountCtrl.dispose();
    _additionalCostsCtrl.dispose();
    _paidAmountCtrl.dispose();
    _historySearchCtrl.dispose();
    super.dispose();
  }

  String _formatMoney(int minor) => (minor / 100.0).toStringAsFixed(2);

  int _parseMajorToMinor(String text) {
    final val = double.tryParse(text.trim()) ?? 0.0;
    return (val * 100).round();
  }

  String _formatQty(int scaled) {
    final val = scaled / AppConstants.quantityScaleFactor;
    if (scaled % AppConstants.quantityScaleFactor == 0) {
      return val.toInt().toString();
    }
    return val.toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    final strings = BizStrings.of(context);
    final purchasesAsync = ref.watch(purchasesControllerProvider);

    return purchasesAsync.when(
      loading: () => const BizLoadingView(
        message: 'جاري تحميل بيانات الموردين وفواتير المشتريات والأرصدة...',
      ),
      error: (err, _) => BizErrorView(
        title: strings.purchasesTitle,
        message: err.toString(),
        onRetry: () => ref.invalidate(purchasesControllerProvider),
      ),
      data: (state) {
        return Padding(
          padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(context, strings, state),
              const SizedBox(height: BizDesignTokens.spaceSm),
              if (state.errorMessage != null)
                Container(
                  margin:
                      const EdgeInsets.only(bottom: BizDesignTokens.spaceSm),
                  padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius:
                        BorderRadius.circular(BizDesignTokens.radiusMd),
                    border: Border.all(color: Colors.red.shade300),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, color: Colors.red),
                      const SizedBox(width: BizDesignTokens.spaceSm),
                      Expanded(child: Text(state.errorMessage!)),
                    ],
                  ),
                ),
              if (state.successMessage != null)
                Container(
                  margin:
                      const EdgeInsets.only(bottom: BizDesignTokens.spaceSm),
                  padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius:
                        BorderRadius.circular(BizDesignTokens.radiusMd),
                    border: Border.all(color: Colors.green.shade300),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.check_circle_outline,
                        color: Colors.green,
                      ),
                      const SizedBox(width: BizDesignTokens.spaceSm),
                      Expanded(child: Text(state.successMessage!)),
                    ],
                  ),
                ),
              TabBar(
                controller: _tabController,
                isScrollable: true,
                tabs: [
                  Tab(
                    icon: const Icon(Icons.people_alt_outlined),
                    text:
                        'الموردون وكشف الأرصدة (${state.suppliers.length})',
                  ),
                  const Tab(
                    icon: Icon(Icons.add_business_outlined),
                    text: 'محرر فاتورة المشتريات والتكاليف',
                  ),
                  Tab(
                    icon: const Icon(Icons.local_shipping_outlined),
                    text:
                        'سجل المشتريات والاستلام والمرتجعات (${state.purchaseHistory.length})',
                  ),
                ],
              ),
              const SizedBox(height: BizDesignTokens.spaceMd),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildSuppliersAndBalancesTab(context, state),
                    _buildPurchaseEditorTab(context, state),
                    _buildPurchaseHistoryAndReceivingTab(context, state),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeader(
    BuildContext context,
    BizStrings strings,
    PurchasesState state,
  ) {
    final activeBranchName = state.branches
            .where((b) => b.id == state.selectedBranchId)
            .firstOrNull
            ?.nameAr ??
        '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RawajAppBar(
          title: strings.purchasesTitle,
          icon: Icons.shopping_cart_checkout_rounded,
          module: RawajModule.purchases,
          onHomeTap: () => context.go(RouteNames.dashboard),
          onRefreshWithOutcome: () => ref
              .read(refreshConnectivityHelperProvider)
              .runCheckedRefresh(
                localReload: ref
                    .read(purchasesControllerProvider.notifier)
                    .refreshWorkspace,
              ),
          actions: [
            BizButton(
              label: 'إضافة مورد جديد',
              icon: Icons.person_add_alt_1_outlined,
              onPressed: () => _showAddSupplierDialog(context, state),
            ),
          ],
        ),
        const SizedBox(height: BizDesignTokens.spaceSm),
        RawajGlassCard(
          module: RawajModule.suppliers,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: BizDesignTokens.spaceMd,
            runSpacing: BizDesignTokens.spaceSm,
            children: [
              if (state.branches.isNotEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 160, maxWidth: 250),
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: state.selectedBranchId,
                    decoration: const InputDecoration(
                      labelText: 'الفرع النشط للمشتريات والموردين',
                      prefixIcon: Icon(Icons.store_mall_directory_outlined),
                      isDense: true,
                    ),
                    items: state.branches
                        .map(
                          (b) => DropdownMenuItem(
                            value: b.id,
                            child: Text(
                              b.nameAr,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (branchId) {
                      if (branchId != null) {
                        ref
                            .read(purchasesControllerProvider.notifier)
                            .selectBranch(branchId);
                      }
                    },
                  ),
                ),
              Text(
                'رصيد الموردين (${activeBranchName.isNotEmpty ? activeBranchName : "الفرع"}): ${_formatMoney(state.branchSuppliersOutstandingMinor)} ${state.currencyCode} | '
                'إجمالي الشركة: ${_formatMoney(state.totalSuppliersOutstandingMinor)} ${state.currencyCode} | '
                'بانتظار الاستلام: ${state.pendingDraftInvoicesCount}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 1: SUPPLIERS & BALANCE OVERVIEW
  // ===========================================================================

  Widget _buildSuppliersAndBalancesTab(
    BuildContext context,
    PurchasesState state,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 860;
        final suppliersCard = RawajGlassCard(
          module: RawajModule.suppliers,
          padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'موردو الفرع وأرصدتهم المالية (${state.suppliers.length})',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const Divider(),
              Expanded(
                child: state.suppliers.isEmpty
                    ? const Center(
                        child: Text(
                          'لا يوجد موردون مرتبطون بهذا الفرع بعد. أضف مورداً أو اربط مورداً حالياً بالفرع.',
                        ),
                      )
                    : ListView.separated(
                        itemCount: state.suppliers.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, idx) {
                          final sup = state.suppliers[idx];
                          final branchNames = sup.assignedBranchIds
                              .map((bid) => state.branches
                                  .where((b) => b.id == bid)
                                  .firstOrNull
                                  ?.nameAr)
                              .whereType<String>()
                              .toList();
                          return ListTile(
                            leading: CircleAvatar(
                              child: Text(sup.code),
                            ),
                            title: Text(
                              '${sup.nameAr} (${sup.code})',
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            subtitle: Text(
                              'فروع المورد: ${branchNames.isEmpty ? "الكل (${sup.assignedBranchIds.length})" : branchNames.join("، ")}\n'
                              'رصيد الفرع: ${_formatMoney(sup.branchBalanceMinor)} ${sup.currencyCode} (مشتريات: ${_formatMoney(sup.branchInvoicedMinor)} | مدفوع: ${_formatMoney(sup.branchPaidMinor)}) | إجمالي الشركة: ${_formatMoney(sup.currentBalanceMinor)}',
                            ),
                            trailing: Wrap(
                              spacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                IconButton(
                                  tooltip: 'تحديد فروع المورد',
                                  icon: const Icon(
                                    Icons.account_tree_outlined,
                                    color: RawajColors.navy,
                                  ),
                                  onPressed: () =>
                                      _showManageSupplierBranchesDialog(
                                    context,
                                    state,
                                    sup,
                                  ),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => _showSupplierPaymentDialog(
                                      context, sup),
                                  icon: const Icon(Icons.payments_outlined,
                                      size: 16),
                                  label: const Text('سداد دفعة'),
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

        final paymentsCard = RawajGlassCard(
          module: RawajModule.suppliers,
          padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'سجل سندات الصرف للموردين (${state.supplierPayments.length})',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const Divider(),
              Expanded(
                child: state.supplierPayments.isEmpty
                    ? const Center(
                        child: Text('لا توجد سندات صرف مسجلة للموردين.'),
                      )
                    : ListView.separated(
                        itemCount: state.supplierPayments.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, idx) {
                          final pay = state.supplierPayments[idx];
                          return ListTile(
                            dense: true,
                            leading: const Icon(
                              Icons.outbound_outlined,
                              color: Colors.blue,
                            ),
                            title: Text(
                              '${pay.paymentNumber} — ${_formatMoney(pay.amountMinor)} ${pay.currencyCode}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            subtitle: Text(
                              'المورد: ${pay.supplierNameAr} | الطريقة: ${pay.paymentMethod.labelAr()}',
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
              Expanded(flex: 7, child: suppliersCard),
              const SizedBox(width: BizDesignTokens.spaceMd),
              Expanded(flex: 4, child: paymentsCard),
            ],
          );
        }

        return Column(
          children: [
            Expanded(flex: 6, child: suppliersCard),
            const SizedBox(height: BizDesignTokens.spaceSm),
            Expanded(flex: 4, child: paymentsCard),
          ],
        );
      },
    );
  }

  // ===========================================================================
  // TAB 2: PURCHASE INVOICE EDITOR
  // ===========================================================================

  Widget _buildPurchaseEditorTab(
    BuildContext context,
    PurchasesState state,
  ) {
    final filteredProducts = state.products.where((agg) {
      if (_productSearchQuery.trim().isEmpty) return true;
      final q = _productSearchQuery.trim().toLowerCase();
      return agg.product.nameAr.toLowerCase().contains(q) ||
          agg.product.sku.toLowerCase().contains(q);
    }).toList();

    final totals = state.draftTotals;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 860;
        final productsPane = RawajGlassCard(
          module: RawajModule.purchases,
          padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
          child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _productSearchCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ابحث عن صنف لإضافته لفاتورة المشتريات...',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => setState(() => _productSearchQuery = v),
                  ),
                  const SizedBox(height: BizDesignTokens.spaceMd),
                  Expanded(
                    child: filteredProducts.isEmpty
                        ? const Center(
                            child: Text('لا توجد أصناف مطابقة.'),
                          )
                        : ListView.separated(
                            itemCount: filteredProducts.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1),
                            itemBuilder: (context, idx) {
                              final agg = filteredProducts[idx];
                              final v = agg.variants.first;
                              return ListTile(
                                dense: true,
                                title: Text(
                                  agg.product.nameAr,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                ),
                                subtitle: Text(
                                  'SKU: ${agg.product.sku} | آخر تكلفة شراء: ${_formatMoney(v.purchasePriceMinor)}',
                                ),
                                trailing: IconButton(
                                  icon: const Icon(Icons.add_circle_outline),
                                  onPressed: () => ref
                                      .read(
                                          purchasesControllerProvider.notifier)
                                      .addProductToDraft(agg, variant: v),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
        );

        final invoiceEditorPane = RawajGlassCard(
          module: RawajModule.purchases,
          padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
          child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: state.selectedSupplierId,
                          decoration: const InputDecoration(
                            labelText: 'المورد',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: state.suppliers
                              .where((s) => s.isActive)
                              .map(
                                (s) => DropdownMenuItem(
                                  value: s.id,
                                  child: Text(
                                    '${s.nameAr} (${s.code})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (id) {
                            if (id != null) {
                              ref
                                  .read(purchasesControllerProvider.notifier)
                                  .selectSupplierForDraft(id);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: BizDesignTokens.spaceSm),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: state.selectedWarehouseId,
                          decoration: const InputDecoration(
                            labelText: 'مستودع الاستلام',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: state.warehouses
                              .map(
                                (w) => DropdownMenuItem(
                                  value: w.id,
                                  child: Text(
                                    '${w.nameAr} (${w.code})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (whId) {
                            if (whId != null) {
                              ref
                                  .read(purchasesControllerProvider.notifier)
                                  .selectReceivingWarehouse(whId);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: BizDesignTokens.spaceSm),
                      Expanded(
                        child: TextField(
                          controller: _supplierRefCtrl,
                          decoration: const InputDecoration(
                            labelText: 'رقم فاتورة المورد الورقية (اختياري)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(),
                  Expanded(
                    child: state.draftLines.isEmpty
                        ? const Center(
                            child: Text(
                              'أضف أصنافاً من القائمة الجانبية لبناء فاتورة المشتريات.',
                            ),
                          )
                        : ListView.separated(
                            itemCount: state.draftLines.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1),
                            itemBuilder: (context, idx) {
                              final item = state.draftLines[idx];
                              final calc = totals.calculatedLines[idx];
                              return ListTile(
                                dense: true,
                                title: Text(
                                  '${item.product.nameAr} (${item.unit.nameAr})',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600),
                                ),
                                subtitle: Text(
                                  'سعر الشراء: ${_formatMoney(item.unitCostMinor)} | التكلفة الفعلية للوحدة شاملة المصاريف: ${_formatMoney(calc.effectiveBaseUnitCostMinor)} | الصافي: ${_formatMoney(calc.lineNetMinor)}',
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.edit_outlined,
                                          size: 18),
                                      tooltip: 'تعديل تكلفة الشراء وخصم السطر',
                                      onPressed: () =>
                                          _showEditDraftLineDialog(
                                              context, item),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                          Icons.remove_circle_outline),
                                      onPressed: () => ref
                                          .read(purchasesControllerProvider
                                              .notifier)
                                          .updateDraftLineQuantityScaled(
                                            item.draftLineKey,
                                            item.quantityScaled -
                                                AppConstants
                                                    .quantityScaleFactor,
                                          ),
                                    ),
                                    Text(
                                      _formatQty(item.quantityScaled),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold),
                                    ),
                                    IconButton(
                                      icon:
                                          const Icon(Icons.add_circle_outline),
                                      onPressed: () => ref
                                          .read(purchasesControllerProvider
                                              .notifier)
                                          .updateDraftLineQuantityScaled(
                                            item.draftLineKey,
                                            item.quantityScaled +
                                                AppConstants
                                                    .quantityScaleFactor,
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
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _invoiceDiscountCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'خصم الفاتورة الإضافي',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (v) => ref
                              .read(purchasesControllerProvider.notifier)
                              .setDraftAdjustments(
                                invoiceDiscountMinor: _parseMajorToMinor(v),
                              ),
                        ),
                      ),
                      const SizedBox(width: BizDesignTokens.spaceSm),
                      Expanded(
                        child: TextField(
                          controller: _additionalCostsCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'مصاريف الشحن والتوريد الموزعة',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (v) => ref
                              .read(purchasesControllerProvider.notifier)
                              .setDraftAdjustments(
                                additionalCostsMinor: _parseMajorToMinor(v),
                              ),
                        ),
                      ),
                      const SizedBox(width: BizDesignTokens.spaceSm),
                      Expanded(
                        child: TextField(
                          controller: _paidAmountCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'المدفوع للمورد الآن',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: BizDesignTokens.spaceSm),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'الإجمالي قبل الخصم: ${_formatMoney(totals.subtotalMinor)} | الضريبة: ${_formatMoney(totals.taxTotalMinor)} | المصاريف: ${_formatMoney(totals.additionalCostsMinor)}',
                      ),
                      Text(
                        'صافي الفاتورة: ${_formatMoney(totals.netTotalMinor)} ${state.currencyCode}',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                      ),
                    ],
                  ),
                  const SizedBox(height: BizDesignTokens.spaceSm),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: state.draftLines.isEmpty ||
                                  state.isSubmitting
                              ? null
                              : () {
                                  ref
                                      .read(
                                          purchasesControllerProvider.notifier)
                                      .submitPurchaseInvoice(
                                        receiveImmediately: false,
                                        paidAmountMinor: 0,
                                        supplierReferenceNumber:
                                            _supplierRefCtrl.text.trim().isEmpty
                                                ? null
                                                : _supplierRefCtrl.text.trim(),
                                      );
                                },
                          icon: const Icon(Icons.save_outlined),
                          label: const Text('حفظ كمسودة (بانتظار الاستلام)'),
                        ),
                      ),
                      const SizedBox(width: BizDesignTokens.spaceSm),
                      Expanded(
                        child: BizButton(
                          label: 'حفظ واستلام البضاعة بالمستودع فوراً',
                          icon: Icons.inventory_outlined,
                          isLoading: state.isSubmitting,
                          onPressed:
                              state.draftLines.isEmpty || state.isSubmitting
                                  ? null
                                  : () {
                                      ref
                                          .read(purchasesControllerProvider
                                              .notifier)
                                          .submitPurchaseInvoice(
                                            receiveImmediately: true,
                                            paidAmountMinor: _parseMajorToMinor(
                                                _paidAmountCtrl.text),
                                            supplierReferenceNumber:
                                                _supplierRefCtrl.text
                                                        .trim()
                                                        .isEmpty
                                                    ? null
                                                    : _supplierRefCtrl.text
                                                        .trim(),
                                          );
                                      _paidAmountCtrl.text = '0';
                                      _invoiceDiscountCtrl.text = '0';
                                      _additionalCostsCtrl.text = '0';
                                      _supplierRefCtrl.clear();
                                    },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
        );

        if (isWide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 5, child: productsPane),
              const SizedBox(width: BizDesignTokens.spaceMd),
              Expanded(flex: 7, child: invoiceEditorPane),
            ],
          );
        }

        return Column(
          children: [
            Expanded(flex: 4, child: productsPane),
            const SizedBox(height: BizDesignTokens.spaceSm),
            Expanded(flex: 6, child: invoiceEditorPane),
          ],
        );
      },
    );
  }

  // ===========================================================================
  // TAB 3: PURCHASE HISTORY, RECEIVING WORKFLOW & PURCHASE RETURNS
  // ===========================================================================

  Widget _buildPurchaseHistoryAndReceivingTab(
    BuildContext context,
    PurchasesState state,
  ) {
    final notifier = ref.read(purchasesControllerProvider.notifier);
    return RawajGlassCard(
      module: RawajModule.purchases,
      padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: BizDesignTokens.spaceSm,
            runSpacing: BizDesignTokens.spaceSm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 260,
                child: TextField(
                  controller: _historySearchCtrl,
                  decoration: const InputDecoration(
                    labelText:
                        'بحث برقم الفاتورة، المورد، أو المرجع...',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => notifier.updateHistoryFilter(
                    PurchaseFilterQuery(
                      branchId: state.historyFilter.branchId,
                      supplierId: state.historyFilter.supplierId,
                      warehouseId: state.historyFilter.warehouseId,
                      status: state.historyFilter.status,
                      searchQuery: v,
                    ),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 150, maxWidth: 215),
                child: DropdownButtonFormField<String?>(
                  isExpanded: true,
                  initialValue: state.historyFilter.branchId,
                  decoration: const InputDecoration(
                    labelText: 'تصفية حسب الفرع',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text(
                        'جميع الفروع',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...state.branches.map(
                      (b) => DropdownMenuItem(
                        value: b.id,
                        child: Text(
                          b.nameAr,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: (bId) => notifier.updateHistoryFilter(
                    PurchaseFilterQuery(
                      branchId: bId,
                      supplierId: state.historyFilter.supplierId,
                      warehouseId: state.historyFilter.warehouseId,
                      status: state.historyFilter.status,
                      searchQuery: _historySearchCtrl.text,
                    ),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 150, maxWidth: 215),
                child: DropdownButtonFormField<String?>(
                  isExpanded: true,
                  initialValue: state.historyFilter.supplierId,
                  decoration: const InputDecoration(
                    labelText: 'تصفية حسب المورد',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text(
                        'جميع الموردين',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...state.allAccessibleSuppliers.map(
                      (s) => DropdownMenuItem(
                        value: s.id,
                        child: Text(
                          '${s.nameAr} (${s.code})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: (supId) => notifier.updateHistoryFilter(
                    PurchaseFilterQuery(
                      branchId: state.historyFilter.branchId,
                      supplierId: supId,
                      warehouseId: state.historyFilter.warehouseId,
                      status: state.historyFilter.status,
                      searchQuery: _historySearchCtrl.text,
                    ),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 150, maxWidth: 210),
                child: DropdownButtonFormField<PurchaseInvoiceStatus?>(
                  isExpanded: true,
                  initialValue: state.historyFilter.status,
                  decoration: const InputDecoration(
                    labelText: 'تصفية حسب الحالة',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text(
                        'جميع الحالات',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...PurchaseInvoiceStatus.values.map(
                      (s) => DropdownMenuItem(
                        value: s,
                        child: Text(
                          s.labelAr(),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: (st) => notifier.updateHistoryFilter(
                    PurchaseFilterQuery(
                      branchId: state.historyFilter.branchId,
                      supplierId: state.historyFilter.supplierId,
                      warehouseId: state.historyFilter.warehouseId,
                      status: st,
                      searchQuery: _historySearchCtrl.text,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const Divider(),
            Expanded(
              child: state.purchaseHistory.isEmpty
                  ? const Center(
                      child: Text('لا توجد فواتير مشتريات مطابقة للبحث.'),
                    )
                  : ListView.separated(
                      itemCount: state.purchaseHistory.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, idx) {
                        final inv = state.purchaseHistory[idx];
                        final isReturn = inv.invoiceType ==
                            PurchaseInvoiceType.purchaseReturn;
                        return ListTile(
                          leading: Icon(
                            isReturn
                                ? Icons.assignment_return_outlined
                                : Icons.shopping_bag_outlined,
                            color: isReturn
                                ? Colors.orange
                                : (inv.status == PurchaseInvoiceStatus.draft
                                    ? Colors.blueGrey
                                    : Colors.green),
                          ),
                          title: Text(
                            '${inv.invoiceNumber} — ${inv.supplierNameSnapshot} (${_formatMoney(inv.netTotalMinor)} ${inv.currencyCode})',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            'المستودع: ${inv.warehouseNameAr} | الحالة: ${inv.status.labelAr()} | المدفوع: ${_formatMoney(inv.paidAmountMinor)} | المتبقي: ${_formatMoney(inv.outstandingAmountMinor)}',
                          ),
                          trailing: Wrap(
                            spacing: 6,
                            children: [
                              if (inv.canReceive)
                                ElevatedButton.icon(
                                  onPressed: () => ref
                                      .read(
                                          purchasesControllerProvider.notifier)
                                      .receiveDraftInvoice(inv.id),
                                  icon: const Icon(
                                      Icons.download_done_outlined,
                                      size: 16),
                                  label: const Text('استلام بالمستودع'),
                                ),
                              if (inv.canReturn)
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      _showPurchaseReturnDialog(context, inv),
                                  icon: const Icon(
                                      Icons.keyboard_return_outlined,
                                      size: 16),
                                  label: const Text('مرتجع مشتريات'),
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

  void _showAddSupplierDialog(BuildContext context, PurchasesState state) {
    final codeCtrl = TextEditingController();
    final nameArCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final taxCtrl = TextEditingController();
    final openingCtrl = TextEditingController(text: '0');
    final selectedBranches = <String>{
      if (state.selectedBranchId != null)
        state.selectedBranchId!
      else if (state.branches.isNotEmpty)
        state.branches.first.id,
    };

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('إضافة مورد جديد'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: codeCtrl,
                    decoration: const InputDecoration(
                        labelText: 'رمز المورد (مثل SUP-01)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: nameArCtrl,
                    decoration: const InputDecoration(
                        labelText: 'اسم المورد (بالعربية)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: phoneCtrl,
                    decoration: const InputDecoration(
                        labelText: 'رقم الهاتف (اختياري)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: taxCtrl,
                    decoration: const InputDecoration(
                        labelText: 'الرقم الضريبي (اختياري)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: openingCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'الرصيد الافتتاحي المستحق'),
                  ),
                  if (state.branches.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'الفروع المرتبط بها المورد:',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    for (final b in state.branches)
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(b.nameAr),
                        value: selectedBranches.contains(b.id),
                        onChanged: (checked) {
                          setDialogState(() {
                            if (checked == true) {
                              selectedBranches.add(b.id);
                            } else if (selectedBranches.length > 1) {
                              selectedBranches.remove(b.id);
                            }
                          });
                        },
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () {
                ref.read(purchasesControllerProvider.notifier).createSupplier(
                      code: codeCtrl.text,
                      nameAr: nameArCtrl.text,
                      phone: phoneCtrl.text,
                      taxNumber: taxCtrl.text,
                      openingBalanceMinor: _parseMajorToMinor(openingCtrl.text),
                      branchIds: selectedBranches.toList(),
                    );
                Navigator.pop(ctx);
              },
              child: const Text('حفظ المورد'),
            ),
          ],
        ),
      ),
    );
  }

  void _showManageSupplierBranchesDialog(
    BuildContext context,
    PurchasesState state,
    SupplierEntity supplier,
  ) {
    final selected = supplier.assignedBranchIds.toSet();
    if (selected.isEmpty && state.selectedBranchId != null) {
      selected.add(state.selectedBranchId!);
    }

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('تحديد فروع المورد: ${supplier.nameAr}'),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final b in state.branches)
                    CheckboxListTile(
                      dense: true,
                      title: Text('${b.nameAr} (${b.code})'),
                      value: selected.contains(b.id),
                      onChanged: (checked) {
                        setDialogState(() {
                          if (checked == true) {
                            selected.add(b.id);
                          } else {
                            selected.remove(b.id);
                          }
                        });
                      },
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () {
                      ref
                          .read(purchasesControllerProvider.notifier)
                          .setSupplierBranches(
                            supplierId: supplier.id,
                            branchIds: selected.toList(),
                          );
                      Navigator.pop(ctx);
                    },
              child: const Text('حفظ الفروع'),
            ),
          ],
        ),
      ),
    );
  }

  void _showEditDraftLineDialog(BuildContext context, PurchaseLineDraft line) {
    final costCtrl =
        TextEditingController(text: _formatMoney(line.unitCostMinor));
    final discCtrl =
        TextEditingController(text: _formatMoney(line.lineDiscountMinor));

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تعديل سعر الشراء والخصم: ${line.product.nameAr}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: costCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration:
                  const InputDecoration(labelText: 'سعر شراء الوحدة'),
            ),
            TextField(
              controller: discCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration:
                  const InputDecoration(labelText: 'خصم السطر'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () {
              ref
                  .read(purchasesControllerProvider.notifier)
                  .updateDraftLineCostAndDiscount(
                    draftLineKey: line.draftLineKey,
                    unitCostMinor: _parseMajorToMinor(costCtrl.text),
                    lineDiscountMinor: _parseMajorToMinor(discCtrl.text),
                  );
              Navigator.pop(ctx);
            },
            child: const Text('تطبيق'),
          ),
        ],
      ),
    );
  }

  void _showSupplierPaymentDialog(
    BuildContext context,
    SupplierEntity supplier,
  ) {
    final amountCtrl = TextEditingController(
      text: supplier.currentBalanceMinor > 0
          ? _formatMoney(supplier.currentBalanceMinor)
          : '',
    );
    final refCtrl = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('سداد دفعة للمورد: ${supplier.nameAr}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'الرصيد الحالي المستحق: ${_formatMoney(supplier.currentBalanceMinor)} ${supplier.currencyCode}',
            ),
            const SizedBox(height: BizDesignTokens.spaceSm),
            TextField(
              controller: amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'مبلغ الدفعة'),
            ),
            TextField(
              controller: refCtrl,
              decoration: const InputDecoration(
                labelText: 'رقم الحوالة / المرجع (اختياري)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () {
              ref
                  .read(purchasesControllerProvider.notifier)
                  .recordSupplierPayment(
                    supplierId: supplier.id,
                    amountMinor: _parseMajorToMinor(amountCtrl.text),
                    paymentMethod: SupplierPaymentMethod.cash,
                    referenceNumber: refCtrl.text.trim().isEmpty
                        ? null
                        : refCtrl.text.trim(),
                  );
              Navigator.pop(ctx);
            },
            child: const Text('تأكيد السداد'),
          ),
        ],
      ),
    );
  }

  void _showPurchaseReturnDialog(
    BuildContext context,
    PurchaseInvoiceEntity invoice,
  ) {
    final reasonCtrl =
        TextEditingController(text: 'مرتجع مشتريات للمورد بموجب الفاتورة الأصلية');
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('مرتجع مشتريات للفاتورة ${invoice.invoiceNumber}'),
        content: TextField(
          controller: reasonCtrl,
          decoration: const InputDecoration(labelText: 'سبب الإرجاع للمورد'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('تراجع'),
          ),
          ElevatedButton(
            onPressed: () {
              final retLines = invoice.lines
                  .where((l) => l.remainingReturnableQtyScaled > 0)
                  .map(
                    (l) => PurchaseReturnLineInput(
                      originalLineId: l.id,
                      returnQuantityScaled: l.remainingReturnableQtyScaled,
                    ),
                  )
                  .toList();
              ref
                  .read(purchasesControllerProvider.notifier)
                  .createPurchaseReturn(
                    originalInvoiceId: invoice.id,
                    returnLines: retLines,
                    reason: reasonCtrl.text.trim(),
                  );
              Navigator.pop(ctx);
            },
            child: const Text('تأكيد المرتجع وخصم المخزون'),
          ),
        ],
      ),
    );
  }
}
