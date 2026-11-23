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

  /// Default weight in grams when tapping a coffee/weighed item (`0` = ask in dialog, or `100`, `125`, `250`, `500`, `1000`).
  int _selectedCoffeeQuickGrams = 250;
  bool _askGramsOnCoffeeTap = false;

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
    if (scaled % 10 == 0) {
      return val.toStringAsFixed(3).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    }
    return val.toStringAsFixed(2);
  }

  bool _isCoffeeOrGramProduct(ProductAggregate agg, List<CategoryEntity> categories) {
    final name = agg.product.nameAr;
    if (name.contains('بن') ||
        name.contains('قهوة') ||
        name.contains('الزهراني') ||
        name.contains('كولومبي') ||
        name.contains('حبشي') ||
        name.contains('هرري') ||
        name.contains('برازيلي') ||
        name.contains('يمني') ||
        name.contains('خولاني') ||
        name.contains('محوج') ||
        name.contains('إسبريسو') ||
        name.contains('حبهان') ||
        name.contains('قرنفل') ||
        name.contains('مستكة') ||
        name.contains('جوزة الطيب') ||
        name.contains('قرفة') ||
        name.contains('زنجبيل') ||
        name.contains('كاكاو') ||
        name.contains('سحلب') ||
        name.contains('لوز') ||
        name.contains('فستق') ||
        name.contains('كاجو') ||
        name.contains('بندق') ||
        name.contains('عين جمل')) {
      return true;
    }
    final cat = categories.where((c) => c.id == agg.product.categoryId).firstOrNull;
    if (cat != null &&
        (cat.nameAr.contains('بن') ||
            cat.nameAr.contains('تحميص') ||
            cat.nameAr.contains('توابل') ||
            cat.nameAr.contains('عطارة') ||
            cat.nameAr.contains('مكسرات'))) {
      return true;
    }
    return false;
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
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'المبيعات ونقطة البيع (POS)',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    Text(
                      'الكاشير: ${state.cashierName} | العملة: ${state.currencyCode} | بيع البن بالجرامات مفعل',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                icon: const Icon(Icons.add_box_outlined, size: 18),
                label: const Text('إضافة صنف + السعر'),
                onPressed: () => _showQuickAddProductInPosDialog(context, state),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.coffee_outlined, size: 18),
                label: const Text('ديمو البن الكبير (30 لكل صنف)'),
                onPressed: () {
                  ref.read(posControllerProvider.notifier).seedLargeCoffeeDemoInPos();
                },
              ),
              SizedBox(
                width: 230,
                child: DropdownButtonFormField<String>(
                  initialValue: state.selectedWarehouseId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'مستودع الصرف لنقطة البيع',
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
                          .read(posControllerProvider.notifier)
                          .selectWarehouse(whId);
                    }
                  },
                ),
              ),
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
              Wrap(
                spacing: BizDesignTokens.spaceSm,
                runSpacing: BizDesignTokens.spaceXs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: constraints.maxWidth > 680 ? 280 : constraints.maxWidth,
                    child: RawajSearchField(
                      controller: _searchController,
                      hintText: 'البحث عن منتج بالاسم أو الكود (SKU)...',
                      onChanged: (v) => setState(() => _searchQuery = v),
                    ),
                  ),
                  SizedBox(
                    width: 195,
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
              const SizedBox(height: 8),
              // Quick Gram Selector Bar for Coffee Roastery & Spices
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: RawajColors.royalBlue.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: RawajColors.royalBlue.withValues(alpha: 0.2),
                  ),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      const Icon(
                        Icons.scale_outlined,
                        size: 17,
                        color: RawajColors.royalBlue,
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        'وزن البن عند الضغط:',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                          color: RawajColors.deepNavy,
                        ),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('كتابة الجرامات يدوياً', style: TextStyle(fontSize: 11.5)),
                        selected: _askGramsOnCoffeeTap,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() => _askGramsOnCoffeeTap = true),
                      ),
                      const SizedBox(width: 6),
                      ...[
                        (50, '50 جم'),
                        (100, '100 جم'),
                        (125, '125 جم (ثمن)'),
                        (250, '250 جم (ربع)'),
                        (500, '500 جم (نصف)'),
                        (1000, '1000 جم (كيلو)'),
                      ].map(
                        (preset) => Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(
                            label: Text(
                              preset.$2,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            selected: !_askGramsOnCoffeeTap &&
                                _selectedCoffeeQuickGrams == preset.$1,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() {
                              _askGramsOnCoffeeTap = false;
                              _selectedCoffeeQuickGrams = preset.$1;
                            }),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // Horizontal Category Filter Pills matching RAWAJ POS design
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: RawajCategoryPill(
                        label: 'كل الأصناف (${state.products.length})',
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
              const SizedBox(height: BizDesignTokens.spaceSm),
              Expanded(
                child: filteredProducts.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('لا توجد أصناف مطابقة للتصنيف أو البحث.'),
                            const SizedBox(height: 8),
                            FilledButton.tonalIcon(
                              icon: const Icon(Icons.coffee_outlined),
                              label: const Text('تحميل ديمو البن والأصناف (30 لكل صنف)'),
                              onPressed: () {
                                setState(() {
                                  _selectedCategoryId = null;
                                  _searchQuery = '';
                                  _searchController.clear();
                                });
                                ref
                                    .read(posControllerProvider.notifier)
                                    .seedLargeCoffeeDemoInPos();
                              },
                            ),
                          ],
                        ),
                      )
                    : GridView.builder(
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 205,
                          mainAxisSpacing: BizDesignTokens.spaceSm,
                          crossAxisSpacing: BizDesignTokens.spaceSm,
                          mainAxisExtent: 148,
                        ),
                        itemCount: filteredProducts.length,
                        itemBuilder: (context, idx) => _buildProductTile(
                          context,
                          filteredProducts[idx],
                          state,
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
    PosState state,
  ) {
    final variant = agg.variants.isNotEmpty ? agg.variants.first : null;
    final priceMinor = variant?.salePriceMinor ?? 0;
    final isCoffee = _isCoffeeOrGramProduct(agg, state.categories);

    return RawajGlassCard(
      padding: const EdgeInsets.all(10),
      borderRadius: RawajRadius.radiusLg,
      onTap: () {
        if (isCoffee && _askGramsOnCoffeeTap) {
          _showAddCoffeeWithGramsDialog(context, agg, variant, state.currencyCode);
          return;
        }
        final customQtyScaled = isCoffee
            ? (_selectedCoffeeQuickGrams * 10)
            : AppConstants.quantityScaleFactor;
        ref.read(posControllerProvider.notifier).addProductAggregateToCart(
              agg,
              variant: variant,
              customQuantityScaled: customQtyScaled,
            );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      RawajColors.royalBlue.withValues(alpha: 0.15),
                      RawajColors.cyanGlow.withValues(alpha: 0.22),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  isCoffee ? Icons.coffee_outlined : Icons.inventory_2_outlined,
                  color: RawajColors.deepNavy,
                  size: 20,
                ),
              ),
              if (isCoffee)
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _showAddCoffeeWithGramsDialog(
                    context,
                    agg,
                    variant,
                    state.currencyCode,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    decoration: BoxDecoration(
                      color: RawajColors.royalBlue.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.scale, size: 12, color: RawajColors.royalBlue),
                        SizedBox(width: 3),
                        Text(
                          'بالجرام',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: RawajColors.royalBlue,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          Text(
            agg.product.nameAr,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
          ),
          Column(
            children: [
              Text(
                '${_formatMoney(priceMinor)} ${state.currencyCode}${isCoffee ? ' / كجم' : ''}',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12.5,
                  color: RawajColors.royalBlue,
                ),
              ),
              if (isCoffee)
                Text(
                  'ربع ك (250 جم): ${_formatMoney((priceMinor * 250) ~/ 1000)} ${state.currencyCode}',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: RawajColors.deepNavy.withValues(alpha: 0.7),
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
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
            Flexible(
              child: Text(
                'الطلب الحالي (${state.cartItems.length})',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                overflow: TextOverflow.ellipsis,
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
                    final isGramItem = item.isCoffeeOrWeighedItem ||
                        (item.quantityScaled % AppConstants.quantityScaleFactor != 0);
                    final grams = item.weightInGrams;
                    final stepScaled = isGramItem ? 500 : AppConstants.quantityScaleFactor; // 50g step for coffee/weighed items, 1 unit for regular

                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.product.nameAr,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      isGramItem
                                          ? 'الوزن: $grams جرام (${_formatQty(item.quantityScaled)} كجم) × ${_formatMoney(item.unitPriceMinor)} = ${_formatMoney(calc.lineNetMinor)} ${state.currencyCode}'
                                          : '${_formatQty(item.quantityScaled)} × ${_formatMoney(item.unitPriceMinor)} = ${_formatMoney(calc.lineNetMinor)} ${state.currencyCode}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: RawajColors.deepNavy.withValues(alpha: 0.8),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(Icons.scale_outlined, size: 18, color: RawajColors.royalBlue),
                                    tooltip: 'كتابة عدد الجرامات أو المبلغ أو تعديل السعر',
                                    onPressed: () => _showGramAndPriceEditorDialog(
                                      context,
                                      item,
                                      state.currencyCode,
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(Icons.discount_outlined, size: 17),
                                    tooltip: 'خصم السطر',
                                    onPressed: () =>
                                        _showLineDiscountDialog(context, item),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(
                                      Icons.remove_circle_outline,
                                      size: 20,
                                    ),
                                    onPressed: () => ref
                                        .read(posControllerProvider.notifier)
                                        .updateLineQuantityScaled(
                                          item.cartLineKey,
                                          item.quantityScaled - stepScaled,
                                        ),
                                  ),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => _showGramAndPriceEditorDialog(
                                      context,
                                      item,
                                      state.currencyCode,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: RawajColors.royalBlue.withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: RawajColors.royalBlue.withValues(alpha: 0.3),
                                        ),
                                      ),
                                      child: Text(
                                        isGramItem ? '$grams جم' : _formatQty(item.quantityScaled),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12,
                                          color: RawajColors.royalBlue,
                                        ),
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(
                                      Icons.add_circle_outline,
                                      size: 20,
                                    ),
                                    onPressed: () => ref
                                        .read(posControllerProvider.notifier)
                                        .updateLineQuantityScaled(
                                          item.cartLineKey,
                                          item.quantityScaled + stepScaled,
                                        ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          // Quick Gram Action Chips right inside the cart line
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                ActionChip(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  avatar: const Icon(Icons.edit_outlined, size: 13),
                                  label: const Text(
                                    'اكتب الجرامات / السعر',
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                  ),
                                  onPressed: () => _showGramAndPriceEditorDialog(
                                    context,
                                    item,
                                    state.currencyCode,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                ...[50, 100, 125, 250, 500, 1000].map(
                                  (g) => Padding(
                                    padding: const EdgeInsetsDirectional.only(end: 4),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: () => ref
                                          .read(posControllerProvider.notifier)
                                          .setLineWeightInGrams(
                                            item.cartLineKey,
                                            g.toDouble(),
                                          ),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: grams == g
                                              ? RawajColors.royalBlue
                                              : RawajColors.royalBlue.withValues(alpha: 0.08),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          g == 1000 ? '1 كجم' : '$g جم',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: grams == g
                                                ? Colors.white
                                                : RawajColors.deepNavy,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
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

  /// Dialog to add a coffee/weighed product by specifying the exact number of grams
  /// or target money amount, with live proportional calculation from the per-KG price.
  void _showAddCoffeeWithGramsDialog(
    BuildContext context,
    ProductAggregate agg,
    ProductVariantEntity? variant,
    String currencyCode,
  ) {
    final pricePerKgMinor = variant?.salePriceMinor ?? 0;
    final gramsCtrl = TextEditingController(
      text: _selectedCoffeeQuickGrams.toString(),
    );
    final amountCtrl = TextEditingController(
      text: _formatMoney((pricePerKgMinor * _selectedCoffeeQuickGrams) ~/ 1000),
    );

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final currentGrams = double.tryParse(gramsCtrl.text.trim()) ?? 0.0;
          final computedMinor = ((currentGrams / 1000.0) * pricePerKgMinor).round();

          return AlertDialog(
            title: Text('تحديد وزن البن بالجرام: ${agg.product.nameAr}'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: RawajColors.royalBlue.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'سعر الكيلو (1000 جرام): ${_formatMoney(pricePerKgMinor)} $currencyCode',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            'المطلوب: ${_formatMoney(computedMinor)} $currencyCode',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: RawajColors.royalBlue,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        (50, '50 جم'),
                        (100, '100 جم'),
                        (125, '125 جم (ثمن)'),
                        (200, '200 جم'),
                        (250, '250 جم (ربع ك)'),
                        (500, '500 جم (نصف ك)'),
                        (1000, '1000 جم (1 كجم)'),
                      ].map((preset) {
                        return ActionChip(
                          label: Text(preset.$2),
                          onPressed: () {
                            setDialogState(() {
                              gramsCtrl.text = preset.$1.toString();
                              final m = ((preset.$1 / 1000.0) * pricePerKgMinor).round();
                              amountCtrl.text = _formatMoney(m);
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: gramsCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'عدد الجرامات (اكتب أي وزن بالجرام مثل 125 أو 250 أو 350)',
                        suffixText: 'جرام',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          final g = double.tryParse(val.trim()) ?? 0.0;
                          final m = ((g / 1000.0) * pricePerKgMinor).round();
                          amountCtrl.text = _formatMoney(m);
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: amountCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'أو اكتب المبلغ المطلوب (مثلاً: بن بـ 100 $currencyCode)',
                        suffixText: currencyCode,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (val) {
                        if (pricePerKgMinor <= 0) return;
                        setDialogState(() {
                          final targetMinor = _parseMajorToMinor(val);
                          final g = ((targetMinor * 1000.0) / pricePerKgMinor).round();
                          gramsCtrl.text = g.toString();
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
              FilledButton.icon(
                icon: const Icon(Icons.add_shopping_cart),
                label: Text(
                  'إضافة للسلة (${currentGrams.toInt()} جرام = ${_formatMoney(computedMinor)} $currencyCode)',
                ),
                onPressed: () {
                  final g = double.tryParse(gramsCtrl.text.trim()) ?? 250.0;
                  final qtyScaled = (g * 10).round().clamp(10, 100000000);
                  ref
                      .read(posControllerProvider.notifier)
                      .addProductAggregateToCart(
                        agg,
                        variant: variant,
                        customQuantityScaled: qtyScaled,
                      );
                  Navigator.pop(ctx);
                },
              ),
            ],
          );
        },
      ),
    );
  }

  /// Dialog to edit a cart line's weight in Grams, target Money Amount, or Unit Price per KG/Unit.
  void _showGramAndPriceEditorDialog(
    BuildContext context,
    PosCartItem item,
    String currencyCode,
  ) {
    final initialGrams = item.weightInGrams;
    final gramsCtrl = TextEditingController(text: initialGrams.toString());
    final priceCtrl = TextEditingController(
      text: _formatMoney(item.unitPriceMinor),
    );
    final initialAmountMinor =
        ((item.quantityScaled * item.unitPriceMinor) + 5000) ~/
            AppConstants.quantityScaleFactor;
    final amountCtrl = TextEditingController(
      text: _formatMoney(initialAmountMinor),
    );

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final currentPriceMinor = _parseMajorToMinor(priceCtrl.text);
          final currentGrams = double.tryParse(gramsCtrl.text.trim()) ?? 0.0;
          final computedMinor =
              ((currentGrams / 1000.0) * currentPriceMinor).round();

          return AlertDialog(
            title: Text('تعديل الجرامات والسعر: ${item.product.nameAr}'),
            content: SizedBox(
              width: 450,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: RawajColors.royalBlue.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'الوزن: ${currentGrams.toInt()} جرام (${(currentGrams / 1000.0).toStringAsFixed(3)} كجم) × ${_formatMoney(currentPriceMinor)} = ${_formatMoney(computedMinor)} $currencyCode',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: RawajColors.deepNavy,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        (50, '50 جم'),
                        (100, '100 جم'),
                        (125, '125 جم (ثمن)'),
                        (200, '200 جم'),
                        (250, '250 جم (ربع)'),
                        (500, '500 جم (نصف)'),
                        (1000, '1000 جم (كيلو)'),
                      ].map((preset) {
                        return ActionChip(
                          label: Text(preset.$2),
                          onPressed: () {
                            setDialogState(() {
                              gramsCtrl.text = preset.$1.toString();
                              final m =
                                  ((preset.$1 / 1000.0) * currentPriceMinor)
                                      .round();
                              amountCtrl.text = _formatMoney(m);
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: gramsCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'عدد الجرامات (مثلاً 100 أو 125 أو 250 أو 500 جرام)',
                        suffixText: 'جرام',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          final g = double.tryParse(val.trim()) ?? 0.0;
                          final m = ((g / 1000.0) * currentPriceMinor).round();
                          amountCtrl.text = _formatMoney(m);
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: amountCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'أو اكتب المبلغ المطلوب بالعملة ($currencyCode)',
                        suffixText: currencyCode,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (val) {
                        if (currentPriceMinor <= 0) return;
                        setDialogState(() {
                          final targetMinor = _parseMajorToMinor(val);
                          final g =
                              ((targetMinor * 1000.0) / currentPriceMinor)
                                  .round();
                          gramsCtrl.text = g.toString();
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: priceCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'سعر الكيلو (1000 جرام) أو سعر الوحدة ($currencyCode)',
                        suffixText: currencyCode,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          final p = _parseMajorToMinor(val);
                          final g =
                              double.tryParse(gramsCtrl.text.trim()) ?? 0.0;
                          final m = ((g / 1000.0) * p).round();
                          amountCtrl.text = _formatMoney(m);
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
                onPressed: () {
                  final newPriceMinor = _parseMajorToMinor(priceCtrl.text);
                  if (newPriceMinor > 0 &&
                      newPriceMinor != item.unitPriceMinor) {
                    ref
                        .read(posControllerProvider.notifier)
                        .updateLineUnitPriceMinor(
                          item.cartLineKey,
                          newPriceMinor,
                        );
                  }
                  final grams =
                      double.tryParse(gramsCtrl.text.trim()) ?? 250.0;
                  ref
                      .read(posControllerProvider.notifier)
                      .setLineWeightInGrams(item.cartLineKey, grams);
                  Navigator.pop(ctx);
                },
                child: const Text('حفظ الوزن والسعر'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Quick dialog to create a new product directly from POS with its Sale Price
  /// (per Kilogram for coffee/spices or per piece) and 30 initial stock.
  void _showQuickAddProductInPosDialog(BuildContext context, PosState state) {
    final nameCtrl = TextEditingController();
    final salePriceCtrl = TextEditingController(text: '800');
    final costPriceCtrl = TextEditingController(text: '600');
    final stockCtrl = TextEditingController(text: '30');
    String? selectedCatId =
        state.categories.isNotEmpty ? state.categories.first.id : null;
    bool isSoldByGram = true;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('إضافة صنف جديد مع السعر والرصيد (30)'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'اسم الصنف (مثلاً: بن الزهراني غامق / بن يمني)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'يباع بالجرام والكيلو (بن / تحميص / عطارة)',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                      ),
                      subtitle: const Text(
                        'اكتب سعر الكيلو (1000 جرام)، وعند البيع اكتب أي عدد جرامات (مثلاً 250 جم)',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      value: isSoldByGram,
                      onChanged: (v) => setDialogState(() => isSoldByGram = v),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: salePriceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: isSoldByGram
                                  ? 'سعر بيع الكيلو (1000 جم) *'
                                  : 'سعر البيع للوحدة *',
                              suffixText: state.currencyCode,
                              border: const OutlineInputBorder(),
                            ),
                            onChanged: (val) {
                              final sale = double.tryParse(val.trim()) ?? 0;
                              if (sale > 0) {
                                costPriceCtrl.text =
                                    (sale * 0.75).toStringAsFixed(0);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: costPriceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: 'سعر التكلفة',
                              suffixText: state.currencyCode,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (state.categories.isNotEmpty)
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: selectedCatId,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'التصنيف',
                                border: OutlineInputBorder(),
                              ),
                              items: state.categories
                                  .map(
                                    (c) => DropdownMenuItem(
                                      value: c.id,
                                      child: Text(
                                        c.nameAr,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) =>
                                  setDialogState(() => selectedCatId = v),
                            ),
                          ),
                        if (state.categories.isNotEmpty)
                          const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: stockCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: isSoldByGram
                                  ? 'الرصيد الافتتاحي (كجم)'
                                  : 'الرصيد الافتتاحي',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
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
              FilledButton.icon(
                icon: const Icon(Icons.check),
                label: const Text('حفظ الصنف مع السعر'),
                onPressed: () {
                  final name = nameCtrl.text.trim();
                  final saleMinor = _parseMajorToMinor(salePriceCtrl.text);
                  final costMinor = _parseMajorToMinor(costPriceCtrl.text);
                  final stockCount =
                      int.tryParse(stockCtrl.text.trim()) ?? 30;
                  if (name.isEmpty || saleMinor <= 0) return;

                  ref.read(posControllerProvider.notifier).quickCreateProductInPos(
                        nameAr: name,
                        salePriceMinor: saleMinor,
                        purchasePriceMinor:
                            costMinor > 0 ? costMinor : (saleMinor * 70) ~/ 100,
                        categoryId: selectedCatId,
                        isSoldByWeightOrGrams: isSoldByGram,
                        initialStockCount: stockCount > 0 ? stockCount : 30,
                      );
                  Navigator.pop(ctx);
                },
              ),
            ],
          );
        },
      ),
    );
  }
}
