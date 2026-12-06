import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/localization/app_localizations.dart';
import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/services/product_image_storage_service.dart';
import 'package:bizflow/core/services/refresh_connectivity_helper.dart';
import 'package:bizflow/core/theme/design_tokens.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_button.dart';
import 'package:bizflow/core/widgets/biz_dialogs.dart';
import 'package:bizflow/core/widgets/biz_state_views.dart';
import 'package:bizflow/core/widgets/biz_text_field.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/catalog_and_products/presentation/controllers/catalog_controller.dart';

/// Responsive Sprint 3 Product Catalog & Barcode Management Screen.
class CatalogScreen extends ConsumerStatefulWidget {
  const CatalogScreen({super.key});

  @override
  ConsumerState<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends ConsumerState<CatalogScreen> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _barcodeScanController = TextEditingController();
  String? _selectedProductId;

  @override
  void dispose() {
    _searchController.dispose();
    _barcodeScanController.dispose();
    super.dispose();
  }

  String _formatMinorMoney(int minorUnits) {
    final value = minorUnits / 100.0;
    return value.toStringAsFixed(2);
  }

  int _parseMajorMoneyToMinor(String text) {
    final parsed = double.tryParse(text.trim()) ?? -1;
    if (parsed < 0) return -1;
    return (parsed * 100).round();
  }

  int _parseDecimalToScaled(String text) {
    final parsed = double.tryParse(text.trim()) ?? -1;
    if (parsed < 0) return -1;
    return (parsed * AppConstants.quantityScaleFactor).round();
  }

  double _scaledToDouble(int scaled) {
    return scaled / AppConstants.quantityScaleFactor;
  }

  @override
  Widget build(BuildContext context) {
    final strings = BizStrings.of(context);
    final catalogAsync = ref.watch(catalogControllerProvider);

    return catalogAsync.when(
      loading: () => const BizLoadingView(
        message: 'جاري تحميل دليل الأصناف والباركود...',
      ),
      error: (err, _) => BizErrorView(
        title: strings.catalogTitle,
        message: err.toString(),
        onRetry: () => ref.invalidate(catalogControllerProvider),
      ),
      data: (catalogState) {
        final selectedAggregate = catalogState.products
                .where((p) => p.product.id == _selectedProductId)
                .firstOrNull ??
            catalogState.products.firstOrNull;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop =
                constraints.maxWidth >= AppConstants.desktopBreakpoint;
            final isNarrow = constraints.maxWidth < 600;

            return Padding(
              padding: EdgeInsets.all(
                isNarrow ? BizDesignTokens.spaceSm : BizDesignTokens.spaceLg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeaderToolbar(context, strings, catalogState),
                  const SizedBox(height: BizDesignTokens.spaceMd),
                  _buildSearchAndFilterBar(context, strings, catalogState),
                  const SizedBox(height: BizDesignTokens.spaceMd),
                  if (catalogState.lastResolvedBarcode != null) ...[
                    _buildResolvedBarcodeBanner(
                      context,
                      catalogState.lastResolvedBarcode!,
                    ),
                    const SizedBox(height: BizDesignTokens.spaceMd),
                  ],
                  Expanded(
                    child: catalogState.products.isEmpty
                        ? BizEmptyView(
                            title: strings.noProductsFound,
                            subtitle: strings.noProductsFoundHint,
                            icon: Icons.inventory_2_outlined,
                          )
                        : isDesktop
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: _buildProductListCard(
                                      context,
                                      strings,
                                      catalogState,
                                      selectedAggregate?.product.id,
                                    ),
                                  ),
                                  const SizedBox(
                                    width: BizDesignTokens.spaceLg,
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: selectedAggregate == null
                                        ? const SizedBox.shrink()
                                        : _buildProductDetailPanel(
                                            context,
                                            strings,
                                            catalogState,
                                            selectedAggregate,
                                          ),
                                  ),
                                ],
                              )
                            : _buildProductListCard(
                                context,
                                strings,
                                catalogState,
                                selectedAggregate?.product.id,
                                showInlineDetails: true,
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

  Widget _buildHeaderToolbar(
    BuildContext context,
    BizStrings strings,
    CatalogState state,
  ) {
    return RawajAppBar(
      title:
          '${strings.catalogTitle} (${state.products.length} • ${state.categories.length} تصنيف)',
      icon: Icons.inventory_2_rounded,
      module: RawajModule.inventory,
      onHomeTap: () => context.go(RouteNames.dashboard),
      onRefreshWithOutcome: () => ref
          .read(refreshConnectivityHelperProvider)
          .runCheckedRefresh(
            localReload:
                ref.read(catalogControllerProvider.notifier).refreshCatalog,
          ),
      actions: [
        BizButton(
          label: strings.manageCategoriesButton,
          icon: Icons.category_outlined,
          variant: BizButtonVariant.secondary,
          onPressed: () => _showCategoriesDialog(context, strings, state),
        ),
        const SizedBox(width: 6),
        BizButton(
          label: strings.exportCatalogButton,
          icon: Icons.download_outlined,
          variant: BizButtonVariant.secondary,
          onPressed: () async {
            final jsonPayload = await ref
                .read(catalogControllerProvider.notifier)
                .exportCatalogJson();
            if (!context.mounted) return;
            await Clipboard.setData(ClipboardData(text: jsonPayload));
            if (!context.mounted) return;
            await BizDialogs.showInfo(
              context: context,
              title: strings.exportCatalogButton,
              message:
                  'تم نسخ بيانات الكتالوج بصيغة JSON القياسية إلى الحافظة (${jsonPayload.length} حرف).',
            );
          },
        ),
        const SizedBox(width: 6),
        BizButton(
          label: strings.addProductButton,
          icon: Icons.add_box_outlined,
          onPressed: () => _showProductEditorDialog(context, strings, state),
        ),
      ],
    );
  }

  Widget _buildSearchAndFilterBar(
    BuildContext context,
    BizStrings strings,
    CatalogState state,
  ) {
    return RawajGlassCard(
      module: RawajModule.inventory,
      padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
      child: Wrap(
          spacing: BizDesignTokens.spaceMd,
          runSpacing: BizDesignTokens.spaceMd,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 160, maxWidth: 270),
              child: BizTextField(
                controller: _searchController,
                label: strings.searchProductsHint,
                prefixIcon: Icons.search,
                onChanged: (val) {
                  ref.read(catalogControllerProvider.notifier).updateFilter(
                        ProductFilterQuery(
                          searchQuery: val,
                          categoryId: state.filterQuery.categoryId,
                          warehouseId: state.filterQuery.warehouseId,
                          activeOnly: state.filterQuery.activeOnly,
                        ),
                      );
                },
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 160, maxWidth: 240),
              child: DropdownButtonFormField<String?>(
                isExpanded: true,
                initialValue: state.warehouses
                        .any((w) => w.id == state.filterQuery.warehouseId)
                    ? state.filterQuery.warehouseId
                    : null,
                decoration: const InputDecoration(
                  labelText: 'تصفية حسب المستودع',
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text(
                      'كل المستودعات',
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
                onChanged: (warehouseId) {
                  ref.read(catalogControllerProvider.notifier).updateFilter(
                        ProductFilterQuery(
                          searchQuery: state.filterQuery.searchQuery,
                          categoryId: state.filterQuery.categoryId,
                          warehouseId: warehouseId,
                          activeOnly: state.filterQuery.activeOnly,
                        ),
                      );
                },
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 150, maxWidth: 230),
              child: DropdownButtonFormField<String?>(
                isExpanded: true,
                initialValue: state.filterQuery.categoryId,
                decoration: InputDecoration(
                  labelText: strings.categoryFilterLabel,
                ),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(
                      strings.allCategoriesLabel,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ...state.categories.map(
                    (c) => DropdownMenuItem<String?>(
                      value: c.id,
                      child: Text(
                        c.nameAr,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (categoryId) {
                  ref.read(catalogControllerProvider.notifier).updateFilter(
                        ProductFilterQuery(
                          searchQuery: state.filterQuery.searchQuery,
                          categoryId: categoryId,
                          warehouseId: state.filterQuery.warehouseId,
                          activeOnly: state.filterQuery.activeOnly,
                        ),
                      );
                },
              ),
            ),
            FilterChip(
              label: Text(strings.onlyActiveFilterLabel),
              selected: state.filterQuery.activeOnly,
              onSelected: (selected) {
                ref.read(catalogControllerProvider.notifier).updateFilter(
                      ProductFilterQuery(
                        searchQuery: state.filterQuery.searchQuery,
                        categoryId: state.filterQuery.categoryId,
                        warehouseId: state.filterQuery.warehouseId,
                        activeOnly: selected,
                      ),
                    );
              },
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 160, maxWidth: 260),
              child: Row(
                children: [
                  Expanded(
                    child: BizTextField(
                      controller: _barcodeScanController,
                      label: strings.barcodeTestLookupHint,
                      prefixIcon: Icons.qr_code_scanner,
                    ),
                  ),
                  const SizedBox(width: BizDesignTokens.spaceXs),
                  IconButton.filledTonal(
                    tooltip: strings.barcodeLookupAction,
                    icon: const Icon(Icons.check),
                    onPressed: () async {
                      final code = _barcodeScanController.text.trim();
                      if (code.isEmpty) return;
                      final result = await ref
                          .read(catalogControllerProvider.notifier)
                          .resolveBarcode(code);
                      if (!context.mounted) return;
                      if (result == null) {
                        await BizDialogs.showInfo(
                          context: context,
                          title: strings.barcodeLookupAction,
                          message:
                              'لم يتم العثور على صنف نشط مرتبط بالباركود: $code',
                        );
                      } else {
                        setState(() {
                          _selectedProductId = result.product.id;
                        });
                      }
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
    );
  }

  Widget _buildResolvedBarcodeBanner(
    BuildContext context,
    BarcodeResolutionResult resolved,
  ) {
    final factorDouble =
        _scaledToDouble(resolved.barcodeEntry.conversionFactorScaled);
    return Container(
      padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
      decoration: BoxDecoration(
        color: BizDesignTokens.emeraldGreen.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(BizDesignTokens.radiusMd),
        border: Border.all(color: BizDesignTokens.emeraldGreen),
      ),
      child: Row(
        children: [
          const Icon(Icons.qr_code_2, color: BizDesignTokens.emeraldGreen),
          const SizedBox(width: BizDesignTokens.spaceMd),
          Expanded(
            child: Text(
              'تم التعرف على الباركود [${resolved.barcodeEntry.barcode}]: '
              '${resolved.product.nameAr} (${resolved.variant.nameAr}) • '
              'الوحدة: ${resolved.unit.nameAr} (معامل التحويل: ×$factorDouble) • '
              'سعر البيع: ${_formatMinorMoney(resolved.barcodeEntry.unitSalePriceMinor)}',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProductThumbnail(
    BuildContext context,
    ProductEntity p, {
    double size = 60,
    String? categoryName,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final catVisual = RawajCategoryPalette.forCategory(
      categoryName: categoryName ?? p.nameAr,
      categoryId: p.categoryId,
      isDark: isDark,
    );
    final hasFile = ProductImageStorageService.fileExistsSync(p.imagePath);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: catVisual.border,
          width: 2,
        ),
        color: catVisual.tint,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: hasFile
            ? Image.file(
                File(p.imagePath!),
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    _buildPlaceholderAvatar(p, size: size, catVisual: catVisual),
              )
            : _buildPlaceholderAvatar(p, size: size, catVisual: catVisual),
      ),
    );
  }

  Widget _buildPlaceholderAvatar(
    ProductEntity p, {
    double size = 60,
    ({Color accent, Color border, Color tint, IconData icon})? catVisual,
  }) {
    final accent = catVisual?.accent ??
        (p.isActive ? BizDesignTokens.primaryBlue : BizDesignTokens.slate500);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.14),
            accent.withValues(alpha: 0.26),
          ],
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        catVisual?.icon ??
            (p.hasVariants ? Icons.style : Icons.inventory_2_outlined),
        size: size * 0.54,
        color: p.isActive ? accent : BizDesignTokens.slate500,
      ),
    );
  }

  Widget _buildProductListCard(
    BuildContext context,
    BizStrings strings,
    CatalogState state,
    String? selectedProductId, {
    bool showInlineDetails = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return RawajGlassCard(
      module: RawajModule.inventory,
      padding: EdgeInsets.zero,
      child: ListView.separated(
        padding: const EdgeInsets.all(BizDesignTokens.spaceSm),
        itemCount: state.products.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final item = state.products[index];
          final p = item.product;
          final defaultVariant = item.variants.firstOrNull;
          final baseUnit = state.units
              .where((u) => u.id == p.baseUnitId)
              .firstOrNull;
          final category = state.categories
              .where((c) => c.id == p.categoryId)
              .firstOrNull;
          final isSelected = p.id == selectedProductId;
          final catVisual = RawajCategoryPalette.forCategory(
            categoryName: category?.nameAr ?? p.nameAr,
            categoryId: p.categoryId,
            isDark: isDark,
          );

          return Column(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: isSelected
                      ? catVisual.tint
                      : Theme.of(context).colorScheme.surface.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isSelected ? catVisual.accent : catVisual.border,
                    width: isSelected ? 2.2 : 1.5,
                  ),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    selected: isSelected,
                    leading: _buildProductThumbnail(
                      context,
                      p,
                      size: 58,
                      categoryName: category?.nameAr,
                    ),
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            p.nameAr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: p.isActive
                                ? BizDesignTokens.emeraldGreen
                                    .withValues(alpha: 0.15)
                                : BizDesignTokens.crimsonRed
                                    .withValues(alpha: 0.15),
                            borderRadius:
                                BorderRadius.circular(BizDesignTokens.radiusSm),
                          ),
                          child: Text(
                            p.isActive
                                ? strings.activeStatusLabel
                                : strings.disabledStatusLabel,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: p.isActive
                                  ? BizDesignTokens.emeraldGreen
                                  : BizDesignTokens.crimsonRed,
                            ),
                          ),
                        ),
                      ],
                    ),
                    subtitle: Text(
                      'SKU: ${p.sku} • ${category?.nameAr ?? strings.uncategorizedLabel} • '
                      'البيع: ${_formatMinorMoney(defaultVariant?.salePriceMinor ?? 0)} (${baseUnit?.nameAr ?? ""}) • '
                      'الباركودات: ${item.barcodes.length} • المتغيرات: ${item.variants.length}',
                    ),
                    onTap: () {
                      setState(() {
                        _selectedProductId = p.id;
                      });
                    },
                    trailing: IconButton(
                      tooltip: strings.editProductButton,
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _showProductEditorDialog(
                        context,
                        strings,
                        state,
                        existing: item,
                      ),
                    ),
                  ),
                ),
              ),
              if (showInlineDetails && isSelected)
                Padding(
                  padding: const EdgeInsets.all(BizDesignTokens.spaceSm),
                  child: _buildProductDetailPanel(
                    context,
                    strings,
                    state,
                    item,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildProductDetailPanel(
    BuildContext context,
    BizStrings strings,
    CatalogState state,
    ProductAggregate aggregate,
  ) {
    final p = aggregate.product;
    final defaultVariant = aggregate.variants.firstOrNull;
    final baseUnit = state.units.where((u) => u.id == p.baseUnitId).firstOrNull;
    final category = state.categories
        .where((c) => c.id == p.categoryId)
        .firstOrNull;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final catVisual = RawajCategoryPalette.forCategory(
      categoryName: category?.nameAr ?? p.nameAr,
      categoryId: p.categoryId,
      isDark: isDark,
    );

    return RawajGlassCard(
      module: RawajModule.inventory,
      accentColor: catVisual.accent,
      padding: EdgeInsets.zero,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildProductThumbnail(
                  context,
                  p,
                  size: 76,
                  categoryName: category?.nameAr,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.nameAr,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        'SKU: ${p.sku} • الوحدة الأساسية: ${baseUnit?.nameAr ?? ""} (${baseUnit?.code ?? ""})',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: p.isActive,
                  onChanged: (val) {
                    ref
                        .read(catalogControllerProvider.notifier)
                        .setProductActiveState(
                          productId: p.id,
                          isActive: val,
                        );
                  },
                ),
              ],
            ),
            const Divider(height: BizDesignTokens.spaceLg),
            Wrap(
              spacing: BizDesignTokens.spaceLg,
              runSpacing: BizDesignTokens.spaceSm,
              children: [
                _buildMetricTile(
                  context,
                  strings.purchasePriceLabel,
                  _formatMinorMoney(defaultVariant?.purchasePriceMinor ?? 0),
                ),
                _buildMetricTile(
                  context,
                  strings.salePriceLabel,
                  _formatMinorMoney(defaultVariant?.salePriceMinor ?? 0),
                ),
                _buildMetricTile(
                  context,
                  strings.minSalePriceLabel,
                  _formatMinorMoney(defaultVariant?.minSalePriceMinor ?? 0),
                ),
                _buildMetricTile(
                  context,
                  strings.reorderThresholdLabel,
                  _scaledToDouble(p.reorderLevelScaled).toStringAsFixed(2),
                ),
              ],
            ),
            const SizedBox(height: BizDesignTokens.spaceLg),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text(
                  '${strings.barcodesSectionTitle} (${aggregate.barcodes.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                BizButton(
                  label: strings.addBarcodeButton,
                  icon: Icons.qr_code,
                  variant: BizButtonVariant.secondary,
                  onPressed: () => _showAddBarcodeDialog(
                    context,
                    strings,
                    state,
                    aggregate,
                  ),
                ),
              ],
            ),
            const SizedBox(height: BizDesignTokens.spaceSm),
            if (aggregate.barcodes.isEmpty)
              Text(
                'لا توجد باركودات مسجلة لهذا الصنف بعد.',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              ...aggregate.barcodes.map((b) {
                final unit =
                    state.units.where((u) => u.id == b.unitId).firstOrNull;
                final variant = aggregate.variants
                    .where((v) => v.id == b.variantId)
                    .firstOrNull;
                final factor = _scaledToDouble(b.conversionFactorScaled);
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.qr_code_2, size: 20),
                  title: Text(
                    '${b.barcode}${b.isPrimary ? " (رئيسي)" : ""}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'الوحدة: ${unit?.nameAr ?? b.unitId} (×$factor من الأساس)'
                    '${variant != null ? " • متغير: ${variant.nameAr}" : ""}'
                    ' • سعر البيع: ${_formatMinorMoney(b.unitSalePriceMinor)}',
                  ),
                );
              }),
            const Divider(height: BizDesignTokens.spaceLg),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text(
                  '${strings.variantsSectionTitle} (${aggregate.variants.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                BizButton(
                  label: strings.addVariantButton,
                  icon: Icons.style_outlined,
                  variant: BizButtonVariant.secondary,
                  onPressed: () => _showAddVariantDialog(
                    context,
                    strings,
                    aggregate,
                  ),
                ),
              ],
            ),
            const SizedBox(height: BizDesignTokens.spaceSm),
            ...aggregate.variants.map(
              (v) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.checkroom_outlined, size: 20),
                title: Text(
                  '${v.nameAr} (${v.variantCode})',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  [
                    if (v.sizeLabel != null && v.sizeLabel!.isNotEmpty)
                      'المقاس: ${v.sizeLabel}',
                    if (v.colorLabel != null && v.colorLabel!.isNotEmpty)
                      'اللون: ${v.colorLabel}',
                    'الشراء: ${_formatMinorMoney(v.purchasePriceMinor)}',
                    'البيع: ${_formatMinorMoney(v.salePriceMinor)}',
                  ].join(' • '),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricTile(BuildContext context, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: BizDesignTokens.spaceMd,
        vertical: BizDesignTokens.spaceSm,
      ),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(BizDesignTokens.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 2),
          Text(
            value,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }

  Future<void> _showCategoriesDialog(
    BuildContext context,
    BizStrings strings,
    CatalogState state,
  ) async {
    final codeCtrl = TextEditingController();
    final nameArCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          title: Text(strings.manageCategoriesButton),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                BizTextField(
                  controller: codeCtrl,
                  label: 'رمز التصنيف (مثال: CAT-FOOD)',
                ),
                const SizedBox(height: BizDesignTokens.spaceSm),
                BizTextField(
                  controller: nameArCtrl,
                  label: 'اسم التصنيف بالعربية',
                ),
                const SizedBox(height: BizDesignTokens.spaceMd),
                SizedBox(
                  height: 200,
                  child: ListView.builder(
                    itemCount: state.categories.length,
                    itemBuilder: (_, idx) {
                      final cat = state.categories[idx];
                      return ListTile(
                        dense: true,
                        title: Text('${cat.nameAr} (${cat.code})'),
                        trailing: Icon(
                          cat.isActive ? Icons.check_circle : Icons.cancel,
                          color: cat.isActive
                              ? BizDesignTokens.emeraldGreen
                              : BizDesignTokens.crimsonRed,
                          size: 18,
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('إغلاق'),
            ),
            BizButton(
              label: 'حفظ التصنيف',
              onPressed: () async {
                try {
                  await ref
                      .read(catalogControllerProvider.notifier)
                      .createCategory(
                        code: codeCtrl.text,
                        nameAr: nameArCtrl.text,
                      );
                  if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                } catch (e) {
                  if (!dialogCtx.mounted) return;
                  await BizDialogs.showInfo(
                    context: dialogCtx,
                    title: 'خطأ في التحقق',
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

  Future<void> _showProductEditorDialog(
    BuildContext context,
    BizStrings strings,
    CatalogState state, {
    ProductAggregate? existing,
  }) async {
    final p = existing?.product;
    final defaultVariant = existing?.variants.firstOrNull;
    final autoSku =
        'RWJ-${(DateTime.now().millisecondsSinceEpoch % 1000000).toString().padLeft(6, '0')}';
    final skuCtrl = TextEditingController(text: p?.sku ?? autoSku);
    final nameArCtrl = TextEditingController(text: p?.nameAr ?? '');
    final nameEnCtrl = TextEditingController(text: p?.nameEn ?? '');
    final saleCtrl = TextEditingController(
      text: defaultVariant != null
          ? _formatMinorMoney(defaultVariant.salePriceMinor)
          : '',
    );
    final purchaseCtrl = TextEditingController(
      text: defaultVariant != null
          ? _formatMinorMoney(defaultVariant.purchasePriceMinor)
          : '',
    );
    final minSaleCtrl = TextEditingController(
      text: defaultVariant != null
          ? _formatMinorMoney(defaultVariant.minSalePriceMinor)
          : '0.00',
    );
    final initialStockCtrl = TextEditingController(text: '0');
    final reorderCtrl = TextEditingController(
      text: p != null
          ? _scaledToDouble(p.reorderLevelScaled).toStringAsFixed(2)
          : '5',
    );
    final barcodeCtrl = TextEditingController();

    String? selectedCategoryId = p?.categoryId;
    String? selectedWarehouseId = state.filterQuery.warehouseId ??
        (state.warehouses.isNotEmpty ? state.warehouses.first.id : null);
    // Default unit to KG if available so coffee/weighed items work by grams immediately
    final kgUnit =
        state.units.where((u) => u.code == 'KG').firstOrNull ??
        state.units.where((u) => u.code == 'GRM').firstOrNull;
    String selectedUnitId = p?.baseUnitId ??
        (kgUnit?.id ?? (state.units.isNotEmpty ? state.units.first.id : ''));
    bool trackInventory = p?.trackInventory ?? true;
    bool hasVariants = p?.hasVariants ?? false;
    String? selectedImagePath = p?.imagePath;
    bool clearImage = false;
    bool isPickingImage = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final hasLocalFile =
                ProductImageStorageService.fileExistsSync(selectedImagePath);
            return AlertDialog(
              title: Text(
                existing == null
                    ? '${strings.addProductButton} (مع السعر والرصيد والصورة)'
                    : '${strings.editProductButton} والسعر والصورة',
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: SizedBox(
                  width: double.maxFinite,
                  child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: RawajColors.infoSoft,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: RawajColors.blue.withValues(alpha: 0.3),
                          ),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.coffee_rounded,
                              color: RawajColors.navy,
                              size: 20,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'للبن والأصناف الموزونة: اكتب سعر الكيلو في خانة سعر البيع (مثلاً: 800)، وعند البيع في الكاشير يمكنك كتابة عدد الجرامات (مثلاً 125 أو 250 جرام) وسيحسب السعر تلقائياً.',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: RawajColors.navy,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Device Image Picker (Gallery on Android / File Picker on Windows)
                      Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: Theme.of(ctx).colorScheme.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Theme.of(ctx).dividerColor,
                          ),
                        ),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                width: 86,
                                height: 86,
                                color: RawajColors.infoSoft,
                                alignment: Alignment.center,
                                child: hasLocalFile
                                    ? Image.file(
                                        File(selectedImagePath!),
                                        width: 86,
                                        height: 86,
                                        fit: BoxFit.cover,
                                      )
                                    : const Icon(
                                        Icons.image_outlined,
                                        size: 36,
                                        color: RawajColors.navy,
                                      ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'صورة المنتج (تُحفظ مضغوطة محلياً)',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      OutlinedButton.icon(
                                        onPressed: isPickingImage
                                            ? null
                                            : () async {
                                                setDialogState(
                                                    () => isPickingImage = true);
                                                try {
                                                  final picked = await ref
                                                      .read(
                                                        productImageStorageServiceProvider,
                                                      )
                                                      .pickAndSaveProductImage(
                                                        productHintId: skuCtrl
                                                                .text
                                                                .trim()
                                                                .isEmpty
                                                            ? 'prod'
                                                            : skuCtrl.text
                                                                .trim(),
                                                        previousImagePath:
                                                            selectedImagePath,
                                                      );
                                                  if (picked != null &&
                                                      ctx.mounted) {
                                                    setDialogState(() {
                                                      selectedImagePath =
                                                          picked;
                                                      clearImage = false;
                                                    });
                                                  }
                                                } catch (e) {
                                                  if (context.mounted) {
                                                    ScaffoldMessenger.of(context)
                                                        .showSnackBar(
                                                      SnackBar(
                                                        content: Text(
                                                          'تعذر اختيار الصورة من الجهاز: $e',
                                                        ),
                                                        backgroundColor:
                                                            RawajColors
                                                                .errorCrimson,
                                                      ),
                                                    );
                                                  }
                                                } finally {
                                                  if (ctx.mounted) {
                                                    setDialogState(() =>
                                                        isPickingImage = false);
                                                  }
                                                }
                                              },
                                        icon: isPickingImage
                                            ? const SizedBox(
                                                width: 14,
                                                height: 14,
                                                child:
                                                    CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                ),
                                              )
                                            : const Icon(
                                                Icons.photo_library_outlined,
                                                size: 16,
                                              ),
                                        label: Text(hasLocalFile
                                            ? 'تغيير الصورة'
                                            : 'اختيار من الجهاز'),
                                      ),
                                      if (selectedImagePath != null)
                                        TextButton.icon(
                                          onPressed: () {
                                            setDialogState(() {
                                              selectedImagePath = null;
                                              clearImage = true;
                                            });
                                          },
                                          icon: const Icon(
                                            Icons.delete_outline,
                                            size: 16,
                                            color: RawajColors.danger,
                                          ),
                                          label: const Text(
                                            'إزالة',
                                            style: TextStyle(
                                              color: RawajColors.danger,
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
                      BizTextField(
                        controller: nameArCtrl,
                        label: '${strings.productNameArLabel} (مثال: بن الزهراني غامق)',
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: BizTextField(
                              controller: saleCtrl,
                              label: 'سعر البيع (سعر الكيلو للبن أو سعر القطعة) *',
                              keyboardType: const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: BizDesignTokens.spaceSm),
                          Expanded(
                            flex: 2,
                            child: BizTextField(
                              controller: purchaseCtrl,
                              label: 'سعر التكلفة (اختياري)',
                              keyboardType: const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String?>(
                              isExpanded: true,
                              initialValue: selectedCategoryId,
                              decoration: InputDecoration(
                                labelText: strings.categoryFilterLabel,
                              ),
                              items: [
                                DropdownMenuItem<String?>(
                                  value: null,
                                  child: Text(
                                    strings.uncategorizedLabel,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                ...state.categories.map(
                                  (c) => DropdownMenuItem<String?>(
                                    value: c.id,
                                    child: Text(
                                      c.nameAr,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ],
                              onChanged: (val) =>
                                  setDialogState(() => selectedCategoryId = val),
                            ),
                          ),
                          if (existing == null) ...[
                            const SizedBox(width: BizDesignTokens.spaceSm),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                isExpanded: true,
                                initialValue: selectedUnitId,
                                decoration: const InputDecoration(
                                  labelText: 'طريقة البيع / الوحدة',
                                ),
                                items: state.units
                                    .map(
                                      (u) => DropdownMenuItem<String>(
                                        value: u.id,
                                        child: Text(
                                          u.code == 'KG' || u.code == 'GRM'
                                              ? '${u.nameAr} — يباع بالجرام والكيلو'
                                              : '${u.nameAr} (${u.code})',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    setDialogState(() => selectedUnitId = val);
                                  }
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      Row(
                        children: [
                          Expanded(
                            child: BizTextField(
                              controller: skuCtrl,
                              label: '${strings.productSkuLabel} (تلقائي)',
                            ),
                          ),
                          const SizedBox(width: BizDesignTokens.spaceSm),
                          if (existing == null)
                            Expanded(
                              child: BizTextField(
                                controller: initialStockCtrl,
                                label: 'الرصيد الافتتاحي بالمستودع (اختياري)',
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                              ),
                            )
                          else
                            Expanded(
                              child: BizTextField(
                                controller: nameEnCtrl,
                                label: strings.productNameEnLabel,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      if (existing == null && state.warehouses.isNotEmpty) ...[
                        DropdownButtonFormField<String?>(
                          isExpanded: true,
                          initialValue: state.warehouses
                                  .any((w) => w.id == selectedWarehouseId)
                              ? selectedWarehouseId
                              : state.warehouses.first.id,
                          decoration: const InputDecoration(
                            labelText: 'المستودع المسجل به الصنف',
                          ),
                          items: state.warehouses
                              .map(
                                (w) => DropdownMenuItem<String?>(
                                  value: w.id,
                                  child: Text(
                                    '${w.nameAr} (${w.code})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (val) =>
                              setDialogState(() => selectedWarehouseId = val),
                        ),
                        const SizedBox(height: BizDesignTokens.spaceSm),
                      ],
                      if (existing == null) ...[
                        BizTextField(
                          controller: barcodeCtrl,
                          label: 'الباركود الأساسي (اختياري)',
                        ),
                        const SizedBox(height: BizDesignTokens.spaceSm),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: BizTextField(
                              controller: minSaleCtrl,
                              label: strings.minSalePriceLabel,
                              keyboardType: TextInputType.number,
                            ),
                          ),
                          const SizedBox(width: BizDesignTokens.spaceSm),
                          Expanded(
                            child: BizTextField(
                              controller: reorderCtrl,
                              label: strings.reorderThresholdLabel,
                              keyboardType: TextInputType.number,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      SwitchListTile(
                        title: const Text('تتبع المخزون آلياً لهذا الصنف'),
                        value: trackInventory,
                        onChanged: (v) =>
                            setDialogState(() => trackInventory = v),
                      ),
                      if (existing == null)
                        SwitchListTile(
                          title: const Text('يدعم متغيرات (مقاسات / ألوان)'),
                          value: hasVariants,
                          onChanged: (v) =>
                              setDialogState(() => hasVariants = v),
                        ),
                    ],
                  ),
                ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('إلغاء'),
                ),
                BizButton(
                  label: 'حفظ الصنف والسعر',
                  onPressed: () async {
                    final saleMinor = _parseMajorMoneyToMinor(saleCtrl.text);
                    final rawPurchaseMinor =
                        _parseMajorMoneyToMinor(purchaseCtrl.text);
                    final purchaseMinor =
                        (rawPurchaseMinor <= 0 && saleMinor > 0)
                            ? ((saleMinor * 70) ~/ 100)
                            : rawPurchaseMinor;
                    final rawMinSaleMinor =
                        _parseMajorMoneyToMinor(minSaleCtrl.text);
                    final minSaleMinor =
                        rawMinSaleMinor > saleMinor ? saleMinor : rawMinSaleMinor;
                    final reorderScaled =
                        _parseDecimalToScaled(reorderCtrl.text);
                    final initialStockScaled =
                        _parseDecimalToScaled(initialStockCtrl.text);
                    final baseUnit = state.units
                        .where((u) => u.id == selectedUnitId)
                        .firstOrNull;

                    try {
                      if (existing == null) {
                        await ref
                            .read(catalogControllerProvider.notifier)
                            .createProduct(
                              categoryId: selectedCategoryId,
                              baseUnitId: selectedUnitId,
                              baseUnitAllowsDecimals:
                                  baseUnit?.allowDecimalQty ?? true,
                              sku: skuCtrl.text,
                              nameAr: nameArCtrl.text,
                              nameEn: nameEnCtrl.text,
                              purchasePriceMinor: purchaseMinor,
                              salePriceMinor: saleMinor,
                              minSalePriceMinor: minSaleMinor,
                              reorderLevelScaled: reorderScaled,
                              trackInventory: trackInventory,
                              hasVariants: hasVariants,
                              primaryBarcode: barcodeCtrl.text,
                              imagePath: selectedImagePath,
                              targetWarehouseId: selectedWarehouseId,
                              initialStockScaled: initialStockScaled > 0
                                  ? initialStockScaled
                                  : 0,
                            );
                      } else {
                        await ref
                            .read(catalogControllerProvider.notifier)
                            .updateProductMetadata(
                              existing.product.copyWith(
                                categoryId: selectedCategoryId,
                                sku: skuCtrl.text,
                                nameAr: nameArCtrl.text,
                                nameEn: nameEnCtrl.text,
                                imagePath: selectedImagePath,
                                clearImagePath: clearImage,
                                reorderLevelScaled: reorderScaled,
                                trackInventory: trackInventory,
                              ),
                              salePriceMinor: saleMinor,
                              purchasePriceMinor: purchaseMinor,
                              minSalePriceMinor: minSaleMinor,
                            );
                      }
                      if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                    } catch (e) {
                      if (!dialogCtx.mounted) return;
                      await BizDialogs.showInfo(
                        context: dialogCtx,
                        title: 'تعذر حفظ الصنف',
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

  Future<void> _showAddBarcodeDialog(
    BuildContext context,
    BizStrings strings,
    CatalogState state,
    ProductAggregate aggregate,
  ) async {
    final barcodeCtrl = TextEditingController();
    final factorCtrl = TextEditingController(text: '1');
    final purchasePriceCtrl = TextEditingController(
      text: _formatMinorMoney(
        aggregate.variants.firstOrNull?.purchasePriceMinor ?? 0,
      ),
    );
    final salePriceCtrl = TextEditingController(
      text: _formatMinorMoney(
        aggregate.variants.firstOrNull?.salePriceMinor ?? 0,
      ),
    );
    String selectedUnitId = aggregate.product.baseUnitId;
    String selectedVariantId = aggregate.variants.first.id;
    bool isPrimary = aggregate.barcodes.isEmpty;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text(strings.addBarcodeButton),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: SizedBox(
                  width: double.maxFinite,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        BizTextField(
                          controller: barcodeCtrl,
                          label: 'رقم الباركود (EAN / UPC / كود داخلي)',
                        ),
                        const SizedBox(height: BizDesignTokens.spaceSm),
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: selectedUnitId,
                          decoration: const InputDecoration(
                            labelText: 'الوحدة المرتبطة بهذا الباركود',
                          ),
                          items: state.units
                              .map(
                                (u) => DropdownMenuItem<String>(
                                  value: u.id,
                                  child: Text(
                                    '${u.nameAr} (${u.code})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setDialogState(() => selectedUnitId = val);
                            }
                          },
                        ),
                        const SizedBox(height: BizDesignTokens.spaceSm),
                        BizTextField(
                          controller: factorCtrl,
                          label:
                              'معامل التحويل إلى الوحدة الأساسية (مثال: 12 للكرتون)',
                          keyboardType: TextInputType.number,
                        ),
                        const SizedBox(height: BizDesignTokens.spaceSm),
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: selectedVariantId,
                          decoration: const InputDecoration(
                            labelText: 'المتغير المرتبط',
                          ),
                          items: aggregate.variants
                              .map(
                                (v) => DropdownMenuItem<String>(
                                  value: v.id,
                                  child: Text(
                                    '${v.nameAr} (${v.variantCode})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setDialogState(() => selectedVariantId = val);
                            }
                          },
                        ),
                    const SizedBox(height: BizDesignTokens.spaceSm),
                    Row(
                      children: [
                        Expanded(
                          child: BizTextField(
                            controller: purchasePriceCtrl,
                            label: 'سعر شراء العبوة',
                            keyboardType: TextInputType.number,
                          ),
                        ),
                        const SizedBox(width: BizDesignTokens.spaceSm),
                        Expanded(
                          child: BizTextField(
                            controller: salePriceCtrl,
                            label: 'سعر بيع العبوة',
                            keyboardType: TextInputType.number,
                          ),
                        ),
                      ],
                    ),
                    SwitchListTile(
                      title: const Text('تعيين كباركود رئيسي'),
                      value: isPrimary,
                      onChanged: (v) => setDialogState(() => isPrimary = v),
                    ),
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('إلغاء'),
                ),
                BizButton(
                  label: 'إضافة الباركود',
                  onPressed: () async {
                    final factorScaled =
                        _parseDecimalToScaled(factorCtrl.text);
                    final baseUnit = state.units
                        .where((u) => u.id == aggregate.product.baseUnitId)
                        .firstOrNull;

                    try {
                      await ref
                          .read(catalogControllerProvider.notifier)
                          .addBarcode(
                            productId: aggregate.product.id,
                            variantId: selectedVariantId,
                            unitId: selectedUnitId,
                            baseUnitAllowsDecimals:
                                baseUnit?.allowDecimalQty ?? false,
                            rawBarcode: barcodeCtrl.text,
                            conversionFactorScaled: factorScaled,
                            unitPurchasePriceMinor:
                                _parseMajorMoneyToMinor(purchasePriceCtrl.text),
                            unitSalePriceMinor:
                                _parseMajorMoneyToMinor(salePriceCtrl.text),
                            isPrimary: isPrimary,
                          );
                      if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                    } catch (e) {
                      if (!dialogCtx.mounted) return;
                      await BizDialogs.showInfo(
                        context: dialogCtx,
                        title: 'خطأ في إضافة الباركود',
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

  Future<void> _showAddVariantDialog(
    BuildContext context,
    BizStrings strings,
    ProductAggregate aggregate,
  ) async {
    final codeCtrl = TextEditingController();
    final nameArCtrl = TextEditingController();
    final sizeCtrl = TextEditingController();
    final colorCtrl = TextEditingController();
    final purchaseCtrl = TextEditingController(
      text: _formatMinorMoney(
        aggregate.variants.firstOrNull?.purchasePriceMinor ?? 0,
      ),
    );
    final saleCtrl = TextEditingController(
      text: _formatMinorMoney(
        aggregate.variants.firstOrNull?.salePriceMinor ?? 0,
      ),
    );

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          title: Text(strings.addVariantButton),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BizTextField(
                    controller: codeCtrl,
                    label: 'رمز المتغير الفرعي (مثال: XL-BLK)',
                  ),
                  const SizedBox(height: BizDesignTokens.spaceSm),
                  BizTextField(
                    controller: nameArCtrl,
                    label: 'اسم المتغير (مثال: مقاس XL - أسود)',
                  ),
                  const SizedBox(height: BizDesignTokens.spaceSm),
                  Row(
                    children: [
                      Expanded(
                        child: BizTextField(
                          controller: sizeCtrl,
                          label: 'المقاس (اختياري)',
                        ),
                      ),
                      const SizedBox(width: BizDesignTokens.spaceSm),
                      Expanded(
                        child: BizTextField(
                          controller: colorCtrl,
                          label: 'اللون (اختياري)',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: BizDesignTokens.spaceSm),
                  Row(
                    children: [
                      Expanded(
                        child: BizTextField(
                          controller: purchaseCtrl,
                          label: strings.purchasePriceLabel,
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: BizDesignTokens.spaceSm),
                      Expanded(
                        child: BizTextField(
                          controller: saleCtrl,
                          label: strings.salePriceLabel,
                          keyboardType: TextInputType.number,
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
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('إلغاء'),
            ),
            BizButton(
              label: 'حفظ المتغير',
              onPressed: () async {
                try {
                  await ref
                      .read(catalogControllerProvider.notifier)
                      .createVariant(
                        productId: aggregate.product.id,
                        variantCode: codeCtrl.text,
                        nameAr: nameArCtrl.text,
                        sizeLabel: sizeCtrl.text,
                        colorLabel: colorCtrl.text,
                        purchasePriceMinor:
                            _parseMajorMoneyToMinor(purchaseCtrl.text),
                        salePriceMinor: _parseMajorMoneyToMinor(saleCtrl.text),
                      );
                  if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                } catch (e) {
                  if (!dialogCtx.mounted) return;
                  await BizDialogs.showInfo(
                    context: dialogCtx,
                    title: 'خطأ في حفظ المتغير',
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
