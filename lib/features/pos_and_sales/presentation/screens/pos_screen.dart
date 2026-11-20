import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/localization/app_localizations.dart';
import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/theme/design_tokens.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_state_views.dart';
import 'package:bizflow/core/widgets/biz_text_field.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/pos_and_sales/domain/entities/pos_entities.dart';
import 'package:bizflow/features/pos_and_sales/presentation/controllers/pos_controller.dart';

/// RAWAJ Responsive Point of Sale (POS), Sales History, Partial/Full Returns, and Receipts Screen.
class PosScreen extends ConsumerStatefulWidget {
  const PosScreen({super.key});

  @override
  ConsumerState<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends ConsumerState<PosScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _barcodeController = TextEditingController();
  final _searchController = TextEditingController();
  final _invoiceDiscountController = TextEditingController(text: '0');
  final _paidCashController = TextEditingController();
  String _searchQuery = '';
  String? _selectedCategoryId;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _barcodeController.dispose();
    _searchController.dispose();
    _invoiceDiscountController.dispose();
    _paidCashController.dispose();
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
    final posAsync = ref.watch(posControllerProvider);
    final user = ref.watch(authControllerProvider).valueOrNull;
    final canCancelOrReturn = user != null &&
        user.toAccessContext().hasPermission(PermissionKeys.posCancelOrReturn);

    return posAsync.when(
      loading: () => const BizLoadingView(
        message: 'جاري تجهيز نقطة البيع وتحميل الأصناف والفواتير...',
      ),
      error: (err, _) => BizErrorView(
        title: strings.posTitle,
        message: err.toString(),
        onRetry: () => ref.invalidate(posControllerProvider),
      ),
      data: (posState) {
        return Padding(
          padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildTopHeader(context, strings, posState),
              const SizedBox(height: BizDesignTokens.spaceSm),
              if (posState.errorMessage != null)
                Container(
                  margin: const EdgeInsets.only(bottom: BizDesignTokens.spaceSm),
                  padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
                  decoration: BoxDecoration(
                    color: RawajColors.errorCrimson.withValues(alpha: 0.1),
                    borderRadius:
                        BorderRadius.circular(BizDesignTokens.radiusMd),
                    border: Border.all(
                      color: RawajColors.errorCrimson.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.error_outline,
                        color: RawajColors.errorCrimson,
                      ),
                      const SizedBox(width: BizDesignTokens.spaceSm),
                      Expanded(child: Text(posState.errorMessage!)),
                    ],
                  ),
                ),
              if (posState.successMessage != null)
                Container(
                  margin: const EdgeInsets.only(bottom: BizDesignTokens.spaceSm),
                  padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
                  decoration: BoxDecoration(
                    color: RawajColors.successEmerald.withValues(alpha: 0.1),
                    borderRadius:
                        BorderRadius.circular(BizDesignTokens.radiusMd),
                    border: Border.all(
                      color: RawajColors.successEmerald.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.check_circle_outline,
                        color: RawajColors.successEmerald,
                      ),
                      const SizedBox(width: BizDesignTokens.spaceSm),
                      Expanded(child: Text(posState.successMessage!)),
                    ],
                  ),
                ),
              TabBar(
                controller: _tabController,
                tabs: const [
                  Tab(
                    icon: Icon(Icons.point_of_sale_outlined),
                    text: 'شاشة المبيعات ونقطة البيع (POS)',
                  ),
                  Tab(
                    icon: Icon(Icons.receipt_long_outlined),
                    text: 'سجل الفواتير والمرتجعات والإيصالات',
                  ),
                ],
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildTerminalTab(context, posState),
                    _buildSalesHistoryTab(
                      context,
                      posState,
                      canCancelOrReturn,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTopHeader(
    BuildContext context,
    BizStrings strings,
    PosState state,
  ) {
    return RawajGlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: BizDesignTokens.spaceMd,
        runSpacing: BizDesignTokens.spaceSm,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const RawajLogo(size: 38, showTagline: false, horizontal: true),
              const SizedBox(width: 16),
              const Icon(
                Icons.shopping_cart_outlined,
                color: RawajColors.royalBlue,
                size: 26,
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'المبيعات ونقطة البيع (POS)',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  Text(
                    'الكاشير: ${state.cashierName} | العملة: ${state.currencyCode}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 260,
                child: DropdownButtonFormField<String>(
                  initialValue: state.selectedWarehouseId,
                  decoration: const InputDecoration(
                    labelText: 'مستودع الصرف لنقطة البيع',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: state.warehouses
                      .map(
                        (w) => DropdownMenuItem(
                          value: w.id,
                          child: Text('${w.nameAr} (${w.code})'),
                        ),
                      )
                      .toList(),
                  onChanged: (whId) {
                    if (whId != null) {
                      ref
                          .read(posControllerProvider.notifier)
                          .selectWarehouse(whId);
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'العودة للرئيسية',
                icon: const Icon(Icons.home_outlined),
                onPressed: () => context.go(RouteNames.dashboardPath),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTerminalTab(BuildContext context, PosState state) {
    final filteredProducts = state.products.where((agg) {
      if (_selectedCategoryId != null &&
          agg.product.categoryId != _selectedCategoryId) {
        return false;
      }
      if (_searchQuery.trim().isEmpty) return true;
      final q = _searchQuery.trim().toLowerCase();
      return agg.product.nameAr.toLowerCase().contains(q) ||
          agg.product.sku.toLowerCase().contains(q) ||
          agg.barcodes.any((b) => b.barcode.toLowerCase().contains(q));
    }).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= AppConstants.tabletBreakpoint;
        final catalogPane = RawajGlassCard(
          padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: RawajSearchField(
                      controller: _searchController,
                      hintText: 'البحث عن منتج بالاسم أو الكود (SKU)...',
                      onChanged: (v) => setState(() => _searchQuery = v),
                    ),
                  ),
                  const SizedBox(width: BizDesignTokens.spaceSm),
                  SizedBox(
                    width: 220,
                    child: BizTextField(
                      controller: _barcodeController,
                      label: 'باركود سريع',
                      hint: 'امسح الباركود...',
                      prefixIcon: Icons.qr_code_scanner,
                      onSubmitted: (code) {
                        final trimmed = code.trim();
                        if (trimmed.isNotEmpty) {
                          ref
                              .read(posControllerProvider.notifier)
                              .scanBarcodeToCart(trimmed);
                          _barcodeController.clear();
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: BizDesignTokens.spaceXs),
                  IconButton.filledTonal(
                    tooltip: 'إضافة بالباركود',
                    icon: const Icon(Icons.add_shopping_cart),
                    onPressed: () {
                      final code = _barcodeController.text.trim();
                      if (code.isNotEmpty) {
                        ref
                            .read(posControllerProvider.notifier)
                            .scanBarcodeToCart(code);
                        _barcodeController.clear();
                      }
                    },
                  ),
                  const SizedBox(width: BizDesignTokens.spaceXs),
                  PopupMenuButton<String>(
                    tooltip: 'محاكاة قارئ الباركود (Barcode Scanner Simulator)',
                    icon: const Icon(
                      Icons.qr_code_2_rounded,
                      color: RawajColors.royalBlue,
                    ),
                    onSelected: (simulatedCode) {
                      _barcodeController.text = simulatedCode;
                      ref
                          .read(posControllerProvider.notifier)
                          .scanBarcodeToCart(simulatedCode);
                      _barcodeController.clear();
                    },
                    itemBuilder: (ctx) {
                      final items = <PopupMenuEntry<String>>[];
                      for (final agg in state.products) {
                        for (final b in agg.barcodes) {
                          if (b.isActive) {
                            items.add(
                              PopupMenuItem<String>(
                                value: b.barcode,
                                child: Text(
                                  'مسح: ${agg.product.nameAr} [${b.barcode}]',
                                ),
                              ),
                            );
                          }
                        }
                      }
                      if (items.isEmpty) {
                        items.add(
                          const PopupMenuItem<String>(
                            value: '0000999900',
                            child: Text('محاكاة باركود غير مسجل [0000999900]'),
                          ),
                        );
                      } else {
                        items.add(const PopupMenuDivider());
                        items.add(
                          const PopupMenuItem<String>(
                            value: '0000999900',
                            child: Text('تجربة باركود غير مسجل [0000999900]'),
                          ),
                        );
                      }
                      return items;
                    },
                  ),
                ],
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              // Horizontal Category Filter Pills matching RAWAJ POS design
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: RawajCategoryPill(
                        label: 'كل الأصناف',
                        selected: _selectedCategoryId == null,
                        onTap: () => setState(() => _selectedCategoryId = null),
                      ),
                    ),
                    ...state.categories.map(
                      (cat) => Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: RawajCategoryPill(
                          label: cat.nameAr,
                          selected: _selectedCategoryId == cat.id,
                          onTap: () =>
                              setState(() => _selectedCategoryId = cat.id),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: BizDesignTokens.spaceMd),
              Expanded(
                child: filteredProducts.isEmpty
                    ? const Center(
                        child: Text('لا توجد أصناف مطابقة للتصنيف أو البحث.'),
                      )
                    : GridView.builder(
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 200,
                          mainAxisSpacing: BizDesignTokens.spaceSm,
                          crossAxisSpacing: BizDesignTokens.spaceSm,
                          childAspectRatio: 1.15,
                        ),
                        itemCount: filteredProducts.length,
                        itemBuilder: (context, idx) => _buildProductTile(
                          context,
                          filteredProducts[idx],
                          state.currencyCode,
                        ),
                      ),
              ),
            ],
          ),
        );

        final cartPane = RawajGlassCard(
          padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
          child: _buildCartAndCheckoutPane(context, state),
        );

        if (isWide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 6, child: catalogPane),
              const SizedBox(width: BizDesignTokens.spaceMd),
              Expanded(flex: 4, child: cartPane),
            ],
          );
        }
        return Column(
          children: [
            Expanded(flex: 5, child: catalogPane),
            const SizedBox(height: BizDesignTokens.spaceSm),
            Expanded(flex: 6, child: cartPane),
          ],
        );
      },
    );
  }

  Widget _buildProductTile(
    BuildContext context,
    ProductAggregate agg,
    String currencyCode,
  ) {
    final variant = agg.variants.isNotEmpty ? agg.variants.first : null;
    final priceMinor = variant?.salePriceMinor ?? 0;

    return RawajGlassCard(
      padding: const EdgeInsets.all(12),
      borderRadius: RawajRadius.radiusLg,
      onTap: () => ref
          .read(posControllerProvider.notifier)
          .addProductAggregateToCart(agg, variant: variant),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  RawajColors.royalBlue.withValues(alpha: 0.15),
                  RawajColors.cyanGlow.withValues(alpha: 0.22),
                ],
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.inventory_2_outlined,
              color: RawajColors.deepNavy,
              size: 24,
            ),
          ),
          Text(
            agg.product.nameAr,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
          ),
          Text(
            '${_formatMoney(priceMinor)} $currencyCode',
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13,
              color: RawajColors.royalBlue,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCartAndCheckoutPane(BuildContext context, PosState state) {
    final totals = state.totals;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'الطلب الحالي (${state.cartItems.length})',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            if (state.cartItems.isNotEmpty)
              IconButton(
                tooltip: 'إفراغ السلة',
                onPressed: () {
                  ref.read(posControllerProvider.notifier).clearCart();
                  _invoiceDiscountController.text = '0';
                  _paidCashController.clear();
                },
                icon: const Icon(
                  Icons.delete_outline,
                  color: RawajColors.errorCrimson,
                ),
              ),
          ],
        ),
        const Divider(),
        Expanded(
          child: state.cartItems.isEmpty
              ? const Center(
                  child: Text('السلة فارغة. امسح باركود أو اختر صنفاً للبدء.'),
                )
              : ListView.separated(
                  itemCount: state.cartItems.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, idx) {
                    final item = state.cartItems[idx];
                    final calc = totals.calculatedLines[idx];
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${item.product.nameAr} (${item.unit.nameAr})',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${_formatQty(item.quantityScaled)} × ${_formatMoney(item.unitPriceMinor)} = ${_formatMoney(calc.lineNetMinor)}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon:
                                const Icon(Icons.discount_outlined, size: 18),
                            tooltip: 'خصم السطر',
                            onPressed: () =>
                                _showLineDiscountDialog(context, item),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.remove_circle_outline,
                              size: 20,
                            ),
                            onPressed: () => ref
                                .read(posControllerProvider.notifier)
                                .updateLineQuantityScaled(
                                  item.cartLineKey,
                                  item.quantityScaled -
                                      AppConstants.quantityScaleFactor,
                                ),
                          ),
                          Text(
                            _formatQty(item.quantityScaled),
                            style:
                                const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.add_circle_outline,
                              size: 20,
                            ),
                            onPressed: () => ref
                                .read(posControllerProvider.notifier)
                                .updateLineQuantityScaled(
                                  item.cartLineKey,
                                  item.quantityScaled +
                                      AppConstants.quantityScaleFactor,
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
            const Text('الإجمالي قبل الخصم:'),
            Text('${_formatMoney(totals.subtotalMinor)} ${state.currencyCode}'),
          ],
        ),
        if (totals.totalDiscountsMinor > 0)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('إجمالي الخصومات:'),
              Text(
                '- ${_formatMoney(totals.totalDiscountsMinor)} ${state.currencyCode}',
                style: const TextStyle(color: RawajColors.errorCrimson),
              ),
            ],
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('الضريبة المحتسبة:'),
            Text('${_formatMoney(totals.taxTotalMinor)} ${state.currencyCode}'),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'المجموع النهائي:',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            Text(
              '${_formatMoney(totals.netTotalMinor)} ${state.currencyCode}',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: RawajColors.royalBlue,
                  ),
            ),
          ],
        ),
        const SizedBox(height: BizDesignTokens.spaceSm),
        // Customer & Payment Mode Selector (Cash / Credit / Partial)
        DropdownButtonFormField<String?>(
          initialValue: state.selectedCustomerId,
          decoration: const InputDecoration(
            labelText: 'العميل (اختياري للنقدي / إلزامي للآجل والجزئي)',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('عميل نقدي مباشر (Walk-in)'),
            ),
            ...state.customers.map(
              (c) => DropdownMenuItem<String?>(
                value: c.id,
                child: Text(
                  '${c.nameAr} — متبقي ائتمان: ${_formatMoney(c.availableCreditMinor)}',
                ),
              ),
            ),
          ],
          onChanged: (custId) {
            ref.read(posControllerProvider.notifier).selectCustomer(custId);
          },
        ),
        const SizedBox(height: 8),
        SegmentedButton<PosPaymentMode>(
          segments: const [
            ButtonSegment(
              value: PosPaymentMode.cash,
              label: Text('نقدي'),
              icon: Icon(Icons.payments_outlined, size: 16),
            ),
            ButtonSegment(
              value: PosPaymentMode.credit,
              label: Text('بيع آجل'),
              icon: Icon(Icons.credit_score_outlined, size: 16),
            ),
            ButtonSegment(
              value: PosPaymentMode.partial,
              label: Text('دفع جزئي'),
              icon: Icon(Icons.pie_chart_outline, size: 16),
            ),
          ],
          selected: {state.paymentMode},
          onSelectionChanged: (sel) {
            ref
                .read(posControllerProvider.notifier)
                .setPaymentMode(sel.first);
          },
        ),
        const SizedBox(height: BizDesignTokens.spaceSm),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _invoiceDiscountController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'خصم الفاتورة',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) {
                  ref
                      .read(posControllerProvider.notifier)
                      .setInvoiceDiscountMinor(_parseMajorToMinor(v));
                },
              ),
            ),
            const SizedBox(width: BizDesignTokens.spaceSm),
            if (state.paymentMode != PosPaymentMode.credit)
              Expanded(
                child: TextField(
                  controller: _paidCashController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: state.paymentMode == PosPaymentMode.partial
                        ? 'الدفعة النقدية المقدمة'
                        : 'النقد المدفوع (${_formatMoney(totals.netTotalMinor)})',
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: BizDesignTokens.spaceSm),
        RawajPrimaryButton(
          label: state.isCheckingOut
              ? 'جاري حفظ الطلب...'
              : (state.paymentMode == PosPaymentMode.credit
                  ? 'اعتماد فاتورة آجلة'
                  : (state.paymentMode == PosPaymentMode.partial
                      ? 'اعتماد فاتورة بدفعة جزئية'
                      : 'إتمام الطلب')),
          icon: Icons.check_rounded,
          isLoading: state.isCheckingOut,
          onPressed: state.cartItems.isEmpty || state.isCheckingOut
              ? null
              : () {
                  final paidMinor = state.paymentMode == PosPaymentMode.credit
                      ? 0
                      : (_paidCashController.text.trim().isEmpty
                          ? (state.paymentMode == PosPaymentMode.cash
                              ? totals.netTotalMinor
                              : 0)
                          : _parseMajorToMinor(_paidCashController.text));
                  ref
                      .read(posControllerProvider.notifier)
                      .completeCashCheckout(paidCashMinor: paidMinor);
                  _paidCashController.clear();
                  _invoiceDiscountController.text = '0';
                },
        ),
      ],
    );
  }

  Widget _buildSalesHistoryTab(
    BuildContext context,
    PosState state,
    bool canCancelOrReturn,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 7,
          child: RawajGlassCard(
            padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'سجل فواتير المبيعات والمرتجعات (${state.salesHistory.length})',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Divider(),
                Expanded(
                  child: state.salesHistory.isEmpty
                      ? const Center(
                          child: Text('لا توجد فواتير مسجلة حتى الآن.'),
                        )
                      : ListView.separated(
                          itemCount: state.salesHistory.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1),
                          itemBuilder: (context, idx) {
                            final inv = state.salesHistory[idx];
                            final isReturn = inv.invoiceType ==
                                SalesInvoiceType.salesReturn;
                            final isVoided =
                                inv.status == SalesInvoiceStatus.voided;
                            return ListTile(
                              leading: Icon(
                                isReturn
                                    ? Icons.assignment_return_outlined
                                    : Icons.receipt_outlined,
                                color: isVoided
                                    ? Colors.grey
                                    : (isReturn
                                        ? RawajColors.warningAmber
                                        : RawajColors.successEmerald),
                              ),
                              title: Text(
                                '${inv.invoiceNumber} — ${_formatMoney(inv.netTotalMinor)} ${inv.currencyCode}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  decoration: isVoided
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              subtitle: Text(
                                'الكاشير: ${inv.cashierNameSnapshot} | الحالة: ${inv.status.labelAr()} | الأصناف: ${inv.lines.length}',
                              ),
                              trailing: Wrap(
                                spacing: 6,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.print_outlined),
                                    tooltip: 'إعادة طباعة الإيصال',
                                    onPressed: () => ref
                                        .read(posControllerProvider.notifier)
                                        .reprintReceipt(inv),
                                  ),
                                  if (canCancelOrReturn && inv.canReturn)
                                    OutlinedButton.icon(
                                      icon: const Icon(
                                        Icons.assignment_return_outlined,
                                        size: 16,
                                      ),
                                      onPressed: () =>
                                          _showSalesReturnDialog(
                                              context, inv),
                                      label: const Text('مرتجع جزئي / كلي'),
                                    ),
                                  if (canCancelOrReturn && inv.canVoid)
                                    OutlinedButton(
                                      onPressed: () =>
                                          _showVoidInvoiceDialog(
                                              context, inv),
                                      child: const Text('إلغاء'),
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
        const SizedBox(width: BizDesignTokens.spaceMd),
        Expanded(
          flex: 4,
          child: RawajGlassCard(
            padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'معاينة الإيصال الحراري (Thermal Receipt)',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Divider(),
                Expanded(
                  child: state.lastPrintedReceipt == null
                      ? const Center(
                          child: Text(
                            'اختر أي فاتورة أو أتمم عملية بيع لعرض الإيصال.',
                          ),
                        )
                      : SingleChildScrollView(
                          child: Container(
                            padding:
                                const EdgeInsets.all(BizDesignTokens.spaceMd),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              state.lastPrintedReceipt!.formattedText,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 13,
                                color: Colors.black87,
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _showLineDiscountDialog(BuildContext context, PosCartItem item) {
    final ctrl =
        TextEditingController(text: _formatMoney(item.lineDiscountMinor));
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('خصم السطر: ${item.product.nameAr}'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'قيمة الخصم على السطر'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () {
              ref.read(posControllerProvider.notifier).updateLineDiscountMinor(
                    item.cartLineKey,
                    _parseMajorToMinor(ctrl.text),
                  );
              Navigator.pop(ctx);
            },
            child: const Text('تطبيق'),
          ),
        ],
      ),
    );
  }

  /// Item-Level Partial or Full Sales Return Dialog with per-line quantity steppers.
  void _showSalesReturnDialog(
    BuildContext context,
    SalesInvoiceEntity invoice,
  ) {
    final returnableLines = invoice.lines
        .where((l) => l.remainingReturnableQtyScaled > 0)
        .toList();
    final selectedQuantities = <String, int>{
      for (final line in returnableLines)
        line.id: line.remainingReturnableQtyScaled,
    };
    final reasonCtrl =
        TextEditingController(text: 'مرتجع عميل بموجب أصل الفاتورة');

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final hasValidSelection =
              selectedQuantities.values.any((qty) => qty > 0);

          return AlertDialog(
            title: Text(
              'إصدار مرتجع للفاتورة ${invoice.invoiceNumber} (جزئي أو كلي)',
            ),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'حدد الكميات المراد إرجاعها لكل صنف:',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextButton(
                          onPressed: () {
                            setDialogState(() {
                              for (final l in returnableLines) {
                                selectedQuantities[l.id] =
                                    l.remainingReturnableQtyScaled;
                              }
                            });
                          },
                          child: const Text('تحديد كامل المتبقي'),
                        ),
                      ],
                    ),
                    const Divider(),
                    ...returnableLines.map((line) {
                      final maxQty = line.remainingReturnableQtyScaled;
                      final currentQty = selectedQuantities[line.id] ?? 0;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${line.productNameArSnapshot} (${line.unitNameArSnapshot})',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    'المتاح للإرجاع: ${_formatQty(maxQty)} | سعر الوحدة: ${_formatMoney(line.unitPriceMinor)}',
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'إنقاص الكمية',
                              icon: const Icon(Icons.remove_circle_outline),
                              onPressed: currentQty <= 0
                                  ? null
                                  : () {
                                      setDialogState(() {
                                        final next = currentQty -
                                            AppConstants.quantityScaleFactor;
                                        selectedQuantities[line.id] =
                                            next < 0 ? 0 : next;
                                      });
                                    },
                            ),
                            SizedBox(
                              width: 52,
                              child: Text(
                                _formatQty(currentQty),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'زيادة الكمية',
                              icon: const Icon(Icons.add_circle_outline),
                              onPressed: currentQty >= maxQty
                                  ? null
                                  : () {
                                      setDialogState(() {
                                        final next = currentQty +
                                            AppConstants.quantityScaleFactor;
                                        selectedQuantities[line.id] =
                                            next > maxQty ? maxQty : next;
                                      });
                                    },
                            ),
                          ],
                        ),
                      );
                    }),
                    const Divider(),
                    const SizedBox(height: 8),
                    TextField(
                      controller: reasonCtrl,
                      decoration: const InputDecoration(
                        labelText: 'سبب الإرجاع والتدقيق (إلزامي)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('تراجع'),
              ),
              ElevatedButton(
                onPressed: !hasValidSelection
                    ? null
                    : () {
                        final returnLines = selectedQuantities.entries
                            .where((e) => e.value > 0)
                            .map(
                              (e) => ReturnLineInput(
                                originalLineId: e.key,
                                returnQuantityScaled: e.value,
                              ),
                            )
                            .toList();
                        ref.read(posControllerProvider.notifier).createReturn(
                              originalInvoiceId: invoice.id,
                              returnLines: returnLines,
                              reason: reasonCtrl.text.trim(),
                            );
                        Navigator.pop(ctx);
                      },
                child: const Text('تأكيد المرتجع وإعادة المخزون'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showVoidInvoiceDialog(
    BuildContext context,
    SalesInvoiceEntity invoice,
  ) {
    final reasonCtrl = TextEditingController(
      text: 'إلغاء فاتورة خطأ كاشير بموافقة المدير',
    );
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('إلغاء الفاتورة ${invoice.invoiceNumber}'),
        content: TextField(
          controller: reasonCtrl,
          decoration:
              const InputDecoration(labelText: 'سبب الإلغاء والتدقيق (إلزامي)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('تراجع'),
          ),
          ElevatedButton(
            onPressed: () {
              ref.read(posControllerProvider.notifier).voidInvoice(
                    invoiceId: invoice.id,
                    reason: reasonCtrl.text.trim(),
                  );
              Navigator.pop(ctx);
            },
            child: const Text('تأكيد الإلغاء وعكس الأرصدة'),
          ),
        ],
      ),
    );
  }
}
