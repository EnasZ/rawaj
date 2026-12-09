import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/database/database_provider.dart';
import 'package:rawaj/features/customer_messaging/domain/services/customer_messaging.dart';
import 'package:rawaj/features/customer_messaging/presentation/widgets/customer_message_button.dart';
import 'package:rawaj/core/localization/app_localizations.dart';
import 'package:rawaj/core/router/route_names.dart';
import 'package:rawaj/core/services/product_image_storage_service.dart';
import 'package:rawaj/core/services/refresh_connectivity_helper.dart';
import 'package:rawaj/core/theme/design_tokens.dart';
import 'package:rawaj/core/theme/rawaj_design_system.dart';
import 'package:rawaj/core/widgets/biz_state_views.dart';
import 'package:rawaj/core/widgets/biz_text_field.dart';
import 'package:rawaj/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:rawaj/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/pos_entities.dart';
import 'package:rawaj/features/pos_and_sales/presentation/controllers/pos_controller.dart';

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

  String _formatDate(int epochMs) {
    final d = DateTime.fromMillisecondsSinceEpoch(epochMs);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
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
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildTopHeader(context, strings, posState),
              const SizedBox(height: 6),
              if (posState.errorMessage != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          posState.errorMessage!,
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              if (posState.successMessage != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          posState.successMessage!,
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              SizedBox(
                height: 38,
                child: TabBar(
                  controller: _tabController,
                  tabs: const [
                    Tab(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.point_of_sale_outlined, size: 17),
                          SizedBox(width: 6),
                          Text('نقطة البيع (POS)'),
                        ],
                      ),
                    ),
                    Tab(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.receipt_long_outlined, size: 17),
                          SizedBox(width: 6),
                          Text('سجل الفواتير والمرتجعات'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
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
    final activeBranchName = state.branches
            .where((b) => b.id == state.selectedBranchId)
            .map((b) => b.nameAr)
            .firstOrNull ??
        state.companyNameAr;
    final palette = RawajModulePalette.of(
      RawajModule.sales,
      isDark: Theme.of(context).brightness == Brightness.dark,
    );

    return RawajGlassCard(
      module: RawajModule.sales,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 860;
          final isVeryCompact = constraints.maxWidth < 460;
          return Row(
            children: [
              InkWell(
                onTap: () => context.go(RouteNames.dashboardPath),
                borderRadius: RawajRadius.circularSm,
                child: const RawajLogo(size: 30, showWordmark: false),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'نقطة البيع (POS)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            fontSize: isVeryCompact ? 13.5 : null,
                          ),
                    ),
                    Text(
                      '$activeBranchName · ${state.currencyCode}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontSize: 11,
                          ),
                    ),
                  ],
                ),
              ),
              if (!isCompact) ...[
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  icon: const Icon(Icons.add_box_outlined, size: 16),
                  label: const Text('صنف سريع', style: TextStyle(fontSize: 12)),
                  onPressed: () => _showQuickAddProductInPosDialog(context, state),
                ),
                const SizedBox(width: 6),
              ] else
                PopupMenuButton<String>(
                  tooltip: 'إجراءات نقطة البيع',
                  icon: Icon(Icons.more_vert_rounded, color: palette.accent, size: 20),
                  onSelected: (v) {
                    if (v == 'quick_add') {
                      _showQuickAddProductInPosDialog(context, state);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'quick_add',
                      child: Row(
                        children: [
                          Icon(Icons.add_box_outlined, size: 18),
                          SizedBox(width: 8),
                          Text('إضافة صنف + السعر'),
                        ],
                      ),
                    ),
                  ],
                ),
              SizedBox(
                width: isVeryCompact ? 115 : (isCompact ? 165 : 235),
                child: DropdownButtonFormField<String>(
                  initialValue: state.selectedWarehouseId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'المستودع',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    border: OutlineInputBorder(),
                  ),
                  items: state.warehouses.map((w) {
                    final branchName = state.branches
                            .where((b) => b.id == w.branchId)
                            .map((b) => b.nameAr)
                            .firstOrNull ??
                        '';
                    return DropdownMenuItem(
                      value: w.id,
                      child: Text(
                        branchName.isEmpty ? w.nameAr : '${w.nameAr} · $branchName',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    );
                  }).toList(),
                  onChanged: (whId) {
                    if (whId != null) {
                      ref.read(posControllerProvider.notifier).selectWarehouse(whId);
                    }
                  },
                ),
              ),
              const SizedBox(width: 4),
              RawajRefreshButton(
                compact: true,
                accentColor: palette.accent,
                tooltip: 'تحديث بيانات نقطة البيع مع الحفاظ على السلة',
                onRefreshWithOutcome: () => ref
                    .read(refreshConnectivityHelperProvider)
                    .runCheckedRefresh(
                      localReload: () => ref
                          .read(posControllerProvider.notifier)
                          .refreshWorkspacePreservingCart(),
                    ),
              ),
              IconButton(
                tooltip: 'العودة للرئيسية',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.home_outlined, color: palette.accent),
                onPressed: () => context.go(RouteNames.dashboardPath),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTerminalTab(BuildContext context, PosState state) {
    final effectiveCategoryId = (_selectedCategoryId != null &&
            state.categories.any((c) => c.id == _selectedCategoryId))
        ? _selectedCategoryId
        : null;
    final filteredProducts = state.products.where((agg) {
      if (effectiveCategoryId != null &&
          agg.product.categoryId != effectiveCategoryId) {
        return false;
      }
      if (_searchQuery.trim().isEmpty) return true;
      final q = _searchQuery.trim().toLowerCase();
      return agg.product.nameAr.toLowerCase().contains(q) ||
          agg.product.sku.toLowerCase().contains(q) ||
          agg.barcodes.any((b) => b.barcode.toLowerCase().contains(q));
    }).toList();

    final selectedWarehouseName = state.warehouses
            .where((w) => w.id == state.selectedWarehouseId)
            .map((w) => w.nameAr)
            .firstOrNull ??
        'هذا المستودع';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= AppConstants.tabletBreakpoint;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final catalogPane = RawajGlassCard(
          module: RawajModule.sales,
          padding: const EdgeInsets.all(10),
          child: LayoutBuilder(
            builder: (paneCtx, paneConstraints) {
              final narrowPane = paneConstraints.maxWidth < 430;
              final searchField = RawajSearchField(
                controller: _searchController,
                hintText: 'بحث بالاسم أو SKU...',
                onChanged: (v) => setState(() => _searchQuery = v),
              );
              final barcodeControls = Row(
                children: [
                  Expanded(
                    child: BizTextField(
                      controller: _barcodeController,
                      label: 'باركود',
                      hint: 'امسح...',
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
                  const SizedBox(width: 4),
                  IconButton.filledTonal(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'إضافة بالباركود',
                    icon: const Icon(Icons.add_shopping_cart, size: 18),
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
                      size: 20,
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
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (narrowPane) ...[
                    searchField,
                    const SizedBox(height: 6),
                    barcodeControls,
                  ] else
                    Row(
                      children: [
                        Expanded(flex: 3, child: searchField),
                        const SizedBox(width: 6),
                        Expanded(flex: 3, child: barcodeControls),
                      ],
                    ),
                  const SizedBox(height: 6),
              // Compact Single-Line Quick Gram Selector Bar
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: RawajColors.royalBlue.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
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
                        size: 15,
                        color: RawajColors.royalBlue,
                      ),
                      const SizedBox(width: 5),
                      const Text(
                        'وزن البن:',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 11.5,
                          color: RawajColors.deepNavy,
                        ),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('يدوي', style: TextStyle(fontSize: 11)),
                        selected: _askGramsOnCoffeeTap,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) => setState(() => _askGramsOnCoffeeTap = true),
                      ),
                      const SizedBox(width: 4),
                      ...[
                        (50, '50 جم'),
                        (100, '100 جم'),
                        (125, '125 جم'),
                        (250, '250 جم'),
                        (500, '500 جم'),
                        (1000, '1 كجم'),
                      ].map(
                        (preset) => Padding(
                          padding: const EdgeInsetsDirectional.only(end: 4),
                          child: ChoiceChip(
                            label: Text(
                              preset.$2,
                              style: const TextStyle(fontSize: 11),
                            ),
                            selected: !_askGramsOnCoffeeTap &&
                                _selectedCoffeeQuickGrams == preset.$1,
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
              const SizedBox(height: 6),
              // Compact Category Filter Pills with distinct category accent colors
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: RawajCategoryPill(
                        label: 'الكل (${state.products.length})',
                        selected: effectiveCategoryId == null,
                        onTap: () => setState(() => _selectedCategoryId = null),
                      ),
                    ),
                    ...state.categories.map((cat) {
                      final catVisual = RawajCategoryPalette.forCategory(
                        categoryId: cat.id,
                        categoryName: cat.nameAr,
                        isDark: isDark,
                      );
                      return Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: RawajCategoryPill(
                          label: cat.nameAr,
                          icon: catVisual.icon,
                          accentColor: catVisual.accent,
                          selected: effectiveCategoryId == cat.id,
                          onTap: () =>
                              setState(() => _selectedCategoryId = cat.id),
                        ),
                      );
                    }),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(
                    Icons.inventory_2_outlined,
                    size: 14,
                    color: RawajColors.royalBlue,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '${filteredProducts.length} صنف في $selectedWarehouseName',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: RawajColors.deepNavy,
                      ),
                    ),
                  ),
                  FilterChip(
                    label: const Text(
                      'عرض غير المخزّن',
                      style: TextStyle(fontSize: 11),
                    ),
                    selected: state.showUnstockedProducts,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onSelected: (value) => ref
                        .read(posControllerProvider.notifier)
                        .setShowUnstockedProducts(value),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Expanded(
                child: filteredProducts.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'لا توجد أصناف مخزّنة في $selectedWarehouseName أو مطابقة للبحث.',
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  FilledButton.tonalIcon(
                                    icon: const Icon(Icons.add_box_outlined),
                                    label: const Text('إضافة صنف جديد لهذا المستودع'),
                                    onPressed: () =>
                                        _showQuickAddProductInPosDialog(context, state),
                                  ),
                                  if (!state.showUnstockedProducts)
                                    OutlinedButton.icon(
                                      icon: const Icon(
                                        Icons.inventory_2_outlined,
                                        size: 16,
                                      ),
                                      label: const Text('عرض كل الأصناف'),
                                      onPressed: () => ref
                                          .read(posControllerProvider.notifier)
                                          .setShowUnstockedProducts(true),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      )
                    : GridView.builder(
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 140,
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                          mainAxisExtent: 168,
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
          );
            },
          ),
        );

        final cartPane = RawajGlassCard(
          module: RawajModule.sales,
          padding: const EdgeInsets.all(10),
          child: _buildCartAndCheckoutPane(context, state),
        );

        if (isWide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 64, child: catalogPane),
              const SizedBox(width: 10),
              Expanded(flex: 36, child: cartPane),
            ],
          );
        }
        return Column(
          children: [
            Expanded(flex: 5, child: catalogPane),
            const SizedBox(height: 8),
            Expanded(flex: 6, child: cartPane),
          ],
        );
      },
    );
  }

  Future<void> _pickAndSaveProductPhotoFromCard(
    BuildContext context,
    ProductAggregate agg,
  ) async {
    try {
      final saved = await ref
          .read(productImageStorageServiceProvider)
          .pickAndSaveProductImage(
            productHintId: agg.product.sku.isEmpty ? agg.product.id : agg.product.sku,
            previousImagePath: agg.product.imagePath,
          );
      if (saved == null) return;
      await ref.read(posControllerProvider.notifier).updateProductImageInPos(
            product: agg.product,
            imagePath: saved,
          );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            backgroundColor: RawajColors.danger,
            content: Text('تعذر اختيار الصورة من الجهاز: $e'),
          ),
        );
    }
  }

  Widget _buildProductTile(
    BuildContext context,
    ProductAggregate agg,
    PosState state,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final variant = agg.variants.isNotEmpty ? agg.variants.first : null;
    final priceMinor = variant?.salePriceMinor ?? 0;
    final isCoffee = _isCoffeeOrGramProduct(agg, state.categories);
    final imagePath = agg.product.imagePath;
    final hasValidImage = ProductImageStorageService.fileExistsSync(imagePath);

    final category = state.categories
        .where((c) => c.id == agg.product.categoryId)
        .firstOrNull;
    final catVisual = RawajCategoryPalette.forCategory(
      categoryId: category?.id ?? agg.product.categoryId,
      categoryName: category?.nameAr ?? agg.product.nameAr,
      isDark: isDark,
    );

    return RawajGlassCard(
      accentColor: catVisual.accent,
      borderColor: catVisual.border,
      borderWidth: 2.0,
      padding: const EdgeInsets.all(7),
      borderRadius: RawajRadius.md,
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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Large product visual banner occupying ~42% of card height (~1/3+ of square)
          Expanded(
            flex: 5,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasValidImage)
                    Image.file(
                      File(imagePath!),
                      width: double.infinity,
                      height: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          _buildLargeProductFallbackBanner(catVisual, isCoffee),
                    )
                  else
                    _buildLargeProductFallbackBanner(catVisual, isCoffee),
                  if (isCoffee)
                    PositionedDirectional(
                      top: 4,
                      start: 4,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _showAddCoffeeWithGramsDialog(
                          context,
                          agg,
                          variant,
                          state.currencyCode,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: (isDark ? Colors.black : Colors.white)
                                .withValues(alpha: 0.88),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: catVisual.accent.withValues(alpha: 0.6),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.scale, size: 11, color: catVisual.accent),
                              const SizedBox(width: 2),
                              Text(
                                'بالجرام',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: catVisual.accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  PositionedDirectional(
                    top: 4,
                    end: 4,
                    child: Tooltip(
                      message: 'اختيار / تغيير صورة الصنف من الجهاز',
                      child: Material(
                        color: (isDark ? Colors.black : Colors.white)
                            .withValues(alpha: 0.84),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () =>
                              _pickAndSaveProductPhotoFromCard(context, agg),
                          child: Padding(
                            padding: const EdgeInsets.all(5),
                            child: Icon(
                              hasValidImage
                                  ? Icons.photo_camera_outlined
                                  : Icons.add_a_photo_outlined,
                              size: 14,
                              color: catVisual.accent,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            flex: 3,
            child: Center(
              child: Text(
                agg.product.nameAr,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12.5,
                  height: 1.2,
                ),
              ),
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${_formatMoney(priceMinor)} ${state.currencyCode}${isCoffee ? ' / كجم' : ''}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                    color: catVisual.accent,
                  ),
                ),
                if (isCoffee)
                  Text(
                    '250 جم: ${_formatMoney((priceMinor * 250) ~/ 1000)} ${state.currencyCode}',
                    style: TextStyle(
                      fontSize: 10,
                      color: (isDark
                              ? RawajColors.darkSecondaryText
                              : RawajColors.deepNavy)
                          .withValues(alpha: 0.8),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                Text(
                  'الرصيد بالمستودع: ${_formatQty(state.warehouseStockByProductId[agg.product.id] ?? 0)}',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: (state.warehouseStockByProductId[agg.product.id] ?? 0) > 0
                        ? RawajColors.successEmerald
                        : RawajColors.warningAmber,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLargeProductFallbackBanner(
    ({Color accent, Color border, Color tint, IconData icon}) catVisual,
    bool isCoffee,
  ) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            catVisual.accent.withValues(alpha: 0.14),
            catVisual.accent.withValues(alpha: 0.28),
          ],
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        isCoffee ? Icons.coffee_rounded : catVisual.icon,
        color: catVisual.accent,
        size: 36,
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
                          LayoutBuilder(
                            builder: (context, lineConstraints) {
                              final infoColumn = Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.product.nameAr,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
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
                              );

                              final controls = Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 2,
                                children: [
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                    padding: EdgeInsets.zero,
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
                                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                    padding: EdgeInsets.zero,
                                    icon: const Icon(Icons.discount_outlined, size: 17),
                                    tooltip: 'خصم السطر',
                                    onPressed: () =>
                                        _showLineDiscountDialog(context, item),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                    padding: EdgeInsets.zero,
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
                                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                    padding: EdgeInsets.zero,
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
                              );

                              if (lineConstraints.maxWidth < 340) {
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    infoColumn,
                                    const SizedBox(height: 4),
                                    Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: controls,
                                    ),
                                  ],
                                );
                              }

                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: infoColumn),
                                  const SizedBox(width: 4),
                                  controls,
                                ],
                              );
                            },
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
        const Divider(height: 10),
        Flexible(
          flex: 0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 330),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Flexible(
                        child: Text(
                          'الإجمالي قبل الخصم:',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                      Text(
                        '${_formatMoney(totals.subtotalMinor)} ${state.currencyCode}',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ],
                  ),
                  if (totals.totalDiscountsMinor > 0)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Flexible(
                          child: Text(
                            'إجمالي الخصومات:',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5),
                          ),
                        ),
                        Text(
                          '- ${_formatMoney(totals.totalDiscountsMinor)} ${state.currencyCode}',
                          style: const TextStyle(
                            color: RawajColors.errorCrimson,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Flexible(
                        child: Text(
                          'الضريبة المحتسبة:',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                      Text(
                        '${_formatMoney(totals.taxTotalMinor)} ${state.currencyCode}',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          'المجموع النهائي:',
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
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
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String?>(
                    initialValue: state.selectedCustomerId,
                    isExpanded: true,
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
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                    onChanged: (custId) {
                      ref.read(posControllerProvider.notifier).selectCustomer(custId);
                    },
                  ),
                  const SizedBox(height: 6),
                  SegmentedButton<PosPaymentMode>(
                    segments: [
                      const ButtonSegment(
                        value: PosPaymentMode.cash,
                        label: Text('نقدي', style: TextStyle(fontSize: 12)),
                        icon: Icon(Icons.payments_outlined, size: 15),
                      ),
                      ButtonSegment(
                        value: PosPaymentMode.credit,
                        enabled: state.canSellCredit,
                        label: const Text('بيع آجل', style: TextStyle(fontSize: 12)),
                        icon: const Icon(Icons.credit_score_outlined, size: 15),
                      ),
                      ButtonSegment(
                        value: PosPaymentMode.partial,
                        enabled: state.canSellCredit,
                        label: const Text('دفع جزئي', style: TextStyle(fontSize: 12)),
                        icon: const Icon(Icons.pie_chart_outline, size: 15),
                      ),
                    ],
                    selected: {state.paymentMode},
                    onSelectionChanged: (sel) {
                      final next = sel.first;
                      if (next != PosPaymentMode.cash && !state.canSellCredit) {
                        return;
                      }
                      ref.read(posControllerProvider.notifier).setPaymentMode(next);
                    },
                  ),
                  if (!state.canSellCredit) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: RawajColors.warningSoft,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: RawajColors.warning.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.lock_outline_rounded,
                            size: 15,
                            color: RawajColors.warning,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              !state.isBranchCreditEnabled
                                  ? 'البيع الآجل معطّل في إعدادات هذا الفرع حالياً.'
                                  : 'لا تملك صلاحية البيع الآجل (pos.credit_sale).',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: RawajColors.warning,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (state.paymentMode != PosPaymentMode.cash) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: RawajColors.infoSoft.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: RawajColors.blue.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.event_available_rounded,
                                size: 17,
                                color: RawajColors.navy,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  state.selectedDueDate != null
                                      ? 'تاريخ الاستحقاق: ${_formatDate(state.selectedDueDate!)}'
                                      : 'حدد تاريخ استحقاق الفاتورة الآجلة',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: RawajColors.navy,
                                  ),
                                ),
                              ),
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                ),
                                icon: const Icon(Icons.calendar_month_rounded, size: 16),
                                label: const Text('تغيير', style: TextStyle(fontSize: 12)),
                                onPressed: () async {
                                  final now = DateTime.now();
                                  final initial = state.selectedDueDate != null
                                      ? DateTime.fromMillisecondsSinceEpoch(
                                          state.selectedDueDate!,
                                        )
                                      : now.add(
                                          Duration(
                                            days: state.branchCreditSettings
                                                    ?.defaultDueDays ??
                                                30,
                                          ),
                                        );
                                  final picked = await showDatePicker(
                                    context: context,
                                    initialDate: initial.isBefore(now) ? now : initial,
                                    firstDate: DateTime(now.year, now.month, now.day),
                                    lastDate: now.add(const Duration(days: 730)),
                                  );
                                  if (picked != null) {
                                    ref
                                        .read(posControllerProvider.notifier)
                                        .setDueDate(
                                          DateTime(
                                            picked.year,
                                            picked.month,
                                            picked.day,
                                            23,
                                            59,
                                            59,
                                          ).millisecondsSinceEpoch,
                                        );
                                  }
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [7, 15, 30, 45].map((days) {
                              return InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () {
                                  final target = DateTime.now().add(Duration(days: days));
                                  ref.read(posControllerProvider.notifier).setDueDate(
                                        DateTime(
                                          target.year,
                                          target.month,
                                          target.day,
                                          23,
                                          59,
                                          59,
                                        ).millisecondsSinceEpoch,
                                      );
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: RawajColors.blue.withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Text(
                                    '+$days يوم',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: RawajColors.navy,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _invoiceDiscountController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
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
                      const SizedBox(width: 8),
                      if (state.paymentMode != PosPaymentMode.credit)
                        Expanded(
                          child: TextField(
                            controller: _paidCashController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: state.paymentMode == PosPaymentMode.partial
                                  ? 'الدفعة المقدمة'
                                  : 'النقد المدفوع (${_formatMoney(totals.netTotalMinor)})',
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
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
                            final paidMinor =
                                state.paymentMode == PosPaymentMode.credit
                                    ? 0
                                    : (_paidCashController.text.trim().isEmpty
                                        ? (state.paymentMode == PosPaymentMode.cash
                                            ? totals.netTotalMinor
                                            : 0)
                                        : _parseMajorToMinor(
                                            _paidCashController.text,
                                          ));
                            ref
                                .read(posControllerProvider.notifier)
                                .completeCashCheckout(paidCashMinor: paidMinor);
                            _paidCashController.clear();
                            _invoiceDiscountController.text = '0';
                          },
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSalesHistoryTab(
    BuildContext context,
    PosState state,
    bool canCancelOrReturn,
  ) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final todayStart = DateTime(
      DateTime.now().year,
      DateTime.now().month,
      DateTime.now().day,
    ).millisecondsSinceEpoch;
    final todayEnd = todayStart + const Duration(days: 1).inMilliseconds - 1;

    return LayoutBuilder(
      builder: (context, historyConstraints) {
        final isWideHistory = historyConstraints.maxWidth >= 820;
        final historyListCard = RawajGlassCard(
          module: RawajModule.sales,
          padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'سجل فواتير المبيعات والمرتجعات (${state.salesHistory.length})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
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
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, idx) {
                          final inv = state.salesHistory[idx];
                          final isReturn =
                              inv.invoiceType == SalesInvoiceType.salesReturn;
                          final isVoided =
                              inv.status == SalesInvoiceStatus.voided;
                          final isOverdue = inv.dueDate != null &&
                              inv.remainingAmountMinor > 0 &&
                              inv.dueDate! < todayStart;
                          final isDueToday = inv.dueDate != null &&
                              inv.remainingAmountMinor > 0 &&
                              inv.dueDate! >= todayStart &&
                              inv.dueDate! <= todayEnd;

                          final paymentLabel = switch (inv.paymentStatus) {
                            'UNPAID' => 'آجلة (غير مدفوعة)',
                            'PARTIALLY_PAID' => 'دفع جزئي',
                            _ => 'مدفوعة',
                          };

                          return ListTile(
                            onTap: () => _showInvoiceDetailsDialog(context, inv),
                            leading: Icon(
                              isReturn
                                  ? Icons.assignment_return_outlined
                                  : Icons.receipt_outlined,
                              color: isVoided
                                  ? Colors.grey
                                  : (isOverdue
                                      ? RawajColors.danger
                                      : (isReturn || inv.remainingAmountMinor > 0
                                          ? RawajColors.warningAmber
                                          : RawajColors.successEmerald)),
                            ),
                            title: Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '${inv.invoiceNumber} — ${_formatMoney(inv.netTotalMinor)} ${inv.currencyCode}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    decoration: isVoided
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                                if (isOverdue)
                                  const RawajStatusBadge(
                                    label: 'متأخرة',
                                    color: RawajColors.danger,
                                    icon: Icons.warning_amber_rounded,
                                  )
                                else if (isDueToday)
                                  const RawajStatusBadge(
                                    label: 'تستحق اليوم',
                                    color: RawajColors.warning,
                                    icon: Icons.schedule_rounded,
                                  ),
                              ],
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${inv.customerNameSnapshot ?? 'عميل نقدي'} | $paymentLabel | ${inv.status.labelAr()} | الأصناف: ${inv.lines.length}',
                                ),
                                if (inv.dueDate != null ||
                                    inv.remainingAmountMinor > 0)
                                  Text(
                                    [
                                      if (inv.dueDate != null)
                                        'تاريخ الاستحقاق: ${_formatDate(inv.dueDate!)}',
                                      if (inv.remainingAmountMinor > 0)
                                        'المتبقي: ${_formatMoney(inv.remainingAmountMinor)} ${inv.currencyCode}',
                                      if (nowMs > 0 &&
                                          inv.paidAmountMinor > 0 &&
                                          inv.remainingAmountMinor > 0)
                                        'المدفوع: ${_formatMoney(inv.paidAmountMinor)}',
                                    ].join(' · '),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: isOverdue
                                          ? RawajColors.danger
                                          : RawajColors.navy,
                                    ),
                                  ),
                              ],
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.visibility_outlined),
                                  tooltip: 'تفاصيل الفاتورة وتاريخ الاستحقاق',
                                  onPressed: () =>
                                      _showInvoiceDetailsDialog(context, inv),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.print_outlined),
                                  tooltip: 'إعادة طباعة الإيصال',
                                  onPressed: () => ref
                                      .read(posControllerProvider.notifier)
                                      .reprintReceipt(inv),
                                ),
                                if (canCancelOrReturn && inv.canReturn)
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(
                                      Icons.assignment_return_outlined,
                                    ),
                                    tooltip: 'مرتجع',
                                    onPressed: () =>
                                        _showSalesReturnDialog(context, inv),
                                  ),
                                if (canCancelOrReturn && inv.canVoid)
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(
                                      Icons.cancel_outlined,
                                      color: RawajColors.danger,
                                    ),
                                    tooltip: 'إلغاء الفاتورة',
                                    onPressed: () =>
                                        _showVoidInvoiceDialog(context, inv),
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

        final receiptCard = RawajGlassCard(
          padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'معاينة الإيصال الحراري (Thermal Receipt)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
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
        );

        if (isWideHistory) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 7, child: historyListCard),
              const SizedBox(width: BizDesignTokens.spaceMd),
              Expanded(flex: 4, child: receiptCard),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 6, child: historyListCard),
            const SizedBox(height: BizDesignTokens.spaceSm),
            Expanded(flex: 4, child: receiptCard),
          ],
        );
      },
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

  /// The customer's phone for a message: the invoice stores only the customer id
  /// and a name snapshot, so the number is read when the user actually sends.
  Future<String?> _customerPhone(String? customerId) async {
    if (customerId == null) return null;
    final rows = await ref.read(appDatabaseProvider).customSelect(
          'SELECT phone FROM customers WHERE id = ? LIMIT 1;',
          variables: [Variable.withString(customerId)],
        ).get();
    if (rows.isEmpty) return null;
    return rows.first.readNullable<String>('phone');
  }

  void _showInvoiceDetailsDialog(
    BuildContext context,
    SalesInvoiceEntity inv,
  ) {
    final paymentStatusAr = switch (inv.paymentStatus) {
      'UNPAID' => 'آجل بالكامل (غير مدفوع)',
      'PARTIALLY_PAID' => 'مدفوع جزئياً',
      _ => 'مدفوع بالكامل',
    };
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تفاصيل الفاتورة ${inv.invoiceNumber}'),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('الفرع: ${inv.branchNameAr} · المستودع: ${inv.warehouseNameAr}'),
                Text('العميل: ${inv.customerNameSnapshot ?? 'عميل نقدي مباشر'}'),
                Text('تاريخ الإنشاء: ${_formatDate(inv.createdAt)}'),
                Text(
                  'حالة السداد: $paymentStatusAr',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (inv.dueDate != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'تاريخ الاستحقاق (Due Date): ${_formatDate(inv.dueDate!)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: RawajColors.navy,
                      ),
                    ),
                  ),
                const Divider(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('إجمالي الفاتورة:'),
                    Text(
                      '${_formatMoney(inv.netTotalMinor)} ${inv.currencyCode}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('المسدد حتى الآن:'),
                    Text(
                      '${_formatMoney(inv.paidAmountMinor)} ${inv.currencyCode}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: RawajColors.success,
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('الرصيد المتبقي:'),
                    Text(
                      '${_formatMoney(inv.remainingAmountMinor)} ${inv.currencyCode}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: inv.remainingAmountMinor > 0
                            ? RawajColors.danger
                            : RawajColors.success,
                      ),
                    ),
                  ],
                ),
                const Divider(),
                const Text(
                  'بنود الفاتورة:',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                for (final line in inv.lines)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${line.productNameArSnapshot} (${_formatQty(line.quantityScaled)} ${line.unitNameArSnapshot})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          '${_formatMoney(line.lineNetMinor)} ${inv.currencyCode}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          CustomerMessageButton(
            resolvePhone: () => _customerPhone(inv.customerId),
            template: CustomerMessageTemplate.invoice,
            iconSize: 22,
            buildMessage: (shopName) => CustomerMessaging.invoiceMessage(
              shopName: shopName,
              invoiceNumber: inv.invoiceNumber,
              netTotalMinor: inv.netTotalMinor,
              currency: inv.currencyCode,
              remainingMinor: inv.remainingAmountMinor,
              dueDateLabel:
                  inv.dueDate == null ? null : _formatDate(inv.dueDate!),
              lines: [
                for (final line in inv.lines)
                  CustomerMessageLine(
                    name: line.productNameArSnapshot,
                    quantity: line.quantityScaled /
                        AppConstants.quantityScaleFactor,
                    lineTotalMinor: line.lineNetMinor,
                  ),
              ],
            ),
          ),
          if (inv.remainingAmountMinor > 0 && inv.customerId != null)
            TextButton.icon(
              icon: const Icon(Icons.payments_outlined),
              label: const Text('متابعة السداد في العملاء'),
              onPressed: () {
                Navigator.pop(ctx);
                context.go(RouteNames.customers);
              },
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  /// Quick dialog to create a new product directly from POS for the selected warehouse.
  void _showQuickAddProductInPosDialog(BuildContext context, PosState state) {
    final nameCtrl = TextEditingController();
    final salePriceCtrl = TextEditingController(text: '');
    final costPriceCtrl = TextEditingController(text: '');
    final stockCtrl = TextEditingController(text: '0');
    String? selectedCatId =
        state.categories.isNotEmpty ? state.categories.first.id : null;
    bool isSoldByGram = true;
    String? pickedImagePath;
    bool isPickingImage = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('إضافة صنف جديد للمستودع المحدد'),
            content: SizedBox(
              width: 450,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 86,
                          height: 86,
                          decoration: BoxDecoration(
                            color: RawajColors.iceWhite,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: RawajColors.lightBorder),
                          ),
                          child: ProductImageStorageService.fileExistsSync(
                            pickedImagePath,
                          )
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(11),
                                  child: Image.file(
                                    File(pickedImagePath!),
                                    fit: BoxFit.cover,
                                  ),
                                )
                              : const Icon(
                                  Icons.add_photo_alternate_outlined,
                                  color: RawajColors.navy,
                                  size: 36,
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              OutlinedButton.icon(
                                icon: isPickingImage
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.photo_library_outlined, size: 17),
                                label: Text(
                                  pickedImagePath == null
                                      ? 'اختيار صورة من الجهاز'
                                      : 'تغيير الصورة',
                                ),
                                onPressed: isPickingImage
                                    ? null
                                    : () async {
                                        setDialogState(() => isPickingImage = true);
                                        try {
                                          final saved = await ref
                                              .read(productImageStorageServiceProvider)
                                              .pickAndSaveProductImage(
                                                productHintId:
                                                    'pos_${DateTime.now().millisecondsSinceEpoch}',
                                                previousImagePath: pickedImagePath,
                                              );
                                          if (ctx.mounted) {
                                            setDialogState(() {
                                              if (saved != null) {
                                                pickedImagePath = saved;
                                              }
                                            });
                                          }
                                        } catch (e) {
                                          if (ctx.mounted) {
                                            ScaffoldMessenger.of(ctx).showSnackBar(
                                              SnackBar(
                                                backgroundColor: RawajColors.danger,
                                                content: Text('تعذر اختيار الصورة: $e'),
                                              ),
                                            );
                                          }
                                        } finally {
                                          if (ctx.mounted) {
                                            setDialogState(() => isPickingImage = false);
                                          }
                                        }
                                      },
                              ),
                              if (pickedImagePath != null)
                                IconButton(
                                  tooltip: 'حذف الصورة',
                                  onPressed: () {
                                    ref
                                        .read(productImageStorageServiceProvider)
                                        .deleteManagedImage(pickedImagePath);
                                    setDialogState(() => pickedImagePath = null);
                                  },
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    color: RawajColors.danger,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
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
                      int.tryParse(stockCtrl.text.trim()) ?? 0;
                  if (name.isEmpty || saleMinor <= 0) return;

                  ref.read(posControllerProvider.notifier).quickCreateProductInPos(
                        nameAr: name,
                        salePriceMinor: saleMinor,
                        purchasePriceMinor:
                            costMinor > 0 ? costMinor : (saleMinor * 70) ~/ 100,
                        categoryId: selectedCatId,
                        imagePath: pickedImagePath,
                        isSoldByWeightOrGrams: isSoldByGram,
                        initialStockCount: stockCount > 0 ? stockCount : 0,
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
