import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/theme/design_tokens.dart';
import 'package:rawaj/core/widgets/biz_button.dart';
import 'package:rawaj/core/widgets/biz_dialogs.dart';
import 'package:rawaj/core/widgets/biz_state_views.dart';
import 'package:rawaj/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:rawaj/features/restaurant_and_cafe/domain/entities/restaurant_entities.dart';
import 'package:rawaj/features/restaurant_and_cafe/presentation/controllers/recipe_controller.dart';

/// Recipes (توليفات) workspace: defines what a sold product is actually made of.
///
/// A recipe is what the POS expands when the product is sold: the ingredients,
/// with their units, wastage and cost, leave the branch warehouse instead of
/// the product itself. A product with no recipe keeps deducting itself exactly
/// as before.
class RecipesScreen extends ConsumerStatefulWidget {
  /// When set (for example from the restaurant tab's edit action), the editor
  /// opens straight away for this product.
  final String? initialProductId;

  const RecipesScreen({super.key, this.initialProductId});

  @override
  ConsumerState<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends ConsumerState<RecipesScreen> {
  bool _autoOpened = false;

  @override
  Widget build(BuildContext context) {
    final asyncState = ref.watch(recipeControllerProvider);

    return asyncState.when(
      loading: () => const BizLoadingView(
        message: 'جاري تحميل التوليفات ومكوناتها وتكلفتها...',
      ),
      error: (err, _) => BizErrorView(
        title: 'تعذر تحميل التوليفات',
        message: err.toString(),
        retryLabel: 'إعادة المحاولة',
        onRetry: () => ref.invalidate(recipeControllerProvider),
      ),
      data: (state) => _buildBody(context, state),
    );
  }

  String _money(int minor, String currency) =>
      '${(minor / 100).toStringAsFixed(2)} $currency';

  String _qty(int scaled) {
    final v = scaled / AppConstants.quantityScaleFactor;
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toStringAsFixed(3);
  }

  Widget _buildBody(BuildContext context, RecipeWorkspaceState state) {
    final requestedProductId = widget.initialProductId;
    if (!_autoOpened && requestedProductId != null && requestedProductId.isNotEmpty) {
      _autoOpened = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ProductRecipeEntity? existing;
        for (final r in state.recipes) {
          if (r.productId == requestedProductId) {
            existing = r;
            break;
          }
        }
        _openEditor(context, state, existing, productId: requestedProductId);
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(context, state),
        if (state.errorMessage != null)
          _banner(state.errorMessage!, BizDesignTokens.dangerCrimson),
        if (state.feedbackMessage != null)
          _banner(state.feedbackMessage!, BizDesignTokens.successGreen),
        Expanded(
          child: state.recipes.isEmpty
              ? const BizEmptyView(
                  title: 'لسه مفيش توليفات',
                  message:
                      'اعملي توليفة لأول مشروب: حددي المكونات وكمياتها ووحداتها ونسبة الهدر، '
                      'وبعد كده أي بيعة من الكاشير هتخصم المكونات دي من مخزن الفرع.',
                )
              : _buildList(context, state),
        ),
      ],
    );
  }

  Widget _banner(String message, Color color) {
    return Container(
      color: color.withValues(alpha: 0.12),
      padding: const EdgeInsets.symmetric(
        horizontal: BizDesignTokens.spaceLg,
        vertical: BizDesignTokens.spaceSm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 18),
            onPressed: () =>
                ref.read(recipeControllerProvider.notifier).clearMessages(),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, RecipeWorkspaceState state) {
    return Container(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      child: Wrap(
        spacing: BizDesignTokens.spaceMd,
        runSpacing: BizDesignTokens.spaceSm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'توليفات الأصناف (المكونات والتكلفة)',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              Text(
                'البيع من الكاشير بيخصم مكونات التوليفة من مخزن الفرع بدل الصنف نفسه.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(width: BizDesignTokens.spaceLg),
          if (state.branches.length > 1)
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: state.selectedBranchId.isEmpty
                    ? null
                    : state.selectedBranchId,
                decoration: const InputDecoration(labelText: 'الفرع'),
                items: state.branches
                    .map(
                      (b) => DropdownMenuItem(
                        value: b.id,
                        child: Text(b.nameAr, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    ref.read(recipeControllerProvider.notifier).selectBranch(v);
                  }
                },
              ),
            ),
          if (state.warehouses.length > 1)
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: state.selectedWarehouseId.isEmpty
                    ? null
                    : state.selectedWarehouseId,
                decoration: const InputDecoration(
                  labelText: 'المخزن المستخدم في حساب التكلفة',
                ),
                items: state.warehouses
                    .map(
                      (w) => DropdownMenuItem(
                        value: w.id,
                        child: Text(w.nameAr, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    ref
                        .read(recipeControllerProvider.notifier)
                        .selectWarehouse(v);
                  }
                },
              ),
            ),
          if (state.canManage)
            BizButton(
              label: 'توليفة جديدة',
              icon: Icons.add_rounded,
              onPressed: () => _openEditor(context, state, null),
            ),
          IconButton(
            tooltip: 'تحديث',
            onPressed: () => ref.read(recipeControllerProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
    );
  }

  Widget _buildList(BuildContext context, RecipeWorkspaceState state) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(
        BizDesignTokens.spaceLg,
        0,
        BizDesignTokens.spaceLg,
        BizDesignTokens.spaceLg,
      ),
      itemCount: state.recipes.length,
      itemBuilder: (context, index) {
        final rec = state.recipes[index];
        return Card(
          margin: const EdgeInsets.only(bottom: BizDesignTokens.spaceMd),
          child: Padding(
            padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            rec.productNameAr,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            '${rec.nameAr} • ${rec.variantNameAr} • إنتاج ${_qty(rec.yieldQuantityScaled)} وحدة أساسية',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    _stat(
                      'تكلفة الوحدة',
                      _money(rec.estimatedUnitFoodCostMinor, state.currencyCode),
                    ),
                    const SizedBox(width: BizDesignTokens.spaceMd),
                    _stat(
                      'سعر البيع',
                      _money(rec.salePriceMinor, state.currencyCode),
                    ),
                    const SizedBox(width: BizDesignTokens.spaceMd),
                    _stat(
                      'نسبة التكلفة',
                      '${rec.foodCostPercent.toStringAsFixed(1)}%',
                    ),
                    if (state.canManage) ...[
                      IconButton(
                        tooltip: 'تعديل التوليفة',
                        onPressed: () => _openEditor(context, state, rec),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      IconButton(
                        tooltip: 'حذف التوليفة',
                        onPressed: () => _confirmDelete(context, rec),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ],
                ),
                const Divider(),
                ...rec.ingredients.map(
                  (ing) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Text(
                          '${ing.ingredientNameAr} — ${_qty(ing.quantityScaled)} ${ing.ingredientUnitNameAr}'
                          '${ing.wastagePercentBps > 0 ? ' (+${(ing.wastagePercentBps / 100).toStringAsFixed(1)}% هدر)' : ''}',
                        ),
                        const SizedBox(width: 12),
                        Text(
                          _money(ing.effectiveLineCostMinor, state.currencyCode),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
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

  Widget _stat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(label, style: const TextStyle(fontSize: 11)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
      ],
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    ProductRecipeEntity recipe,
  ) async {
    final ok = await BizDialogs.showConfirmDialog(
      context: context,
      title: 'حذف التوليفة',
      message:
          'هتحذف توليفة "${recipe.nameAr}". بعد كده بيع ${recipe.productNameAr} '
          'هيرجع يخصم الصنف نفسه من المخزون زي الأول.',
      confirmLabel: 'حذف',
      cancelLabel: 'إلغاء',
      isDestructive: true,
    );
    if (!ok) return;
    await ref.read(recipeControllerProvider.notifier).deleteRecipe(recipe.id);
  }

  Future<void> _openEditor(
    BuildContext context,
    RecipeWorkspaceState state,
    ProductRecipeEntity? existing, {
    String? productId,
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RecipeEditorDialog(
        state: state,
        existing: existing,
        initialProductId: productId,
      ),
    );
  }
}

class _IngredientDraft {
  String? productId;
  String? variantId;
  String? unitId;
  final TextEditingController quantityCtrl;
  final TextEditingController wastageCtrl;
  final TextEditingController factorCtrl;

  _IngredientDraft({
    this.productId,
    this.variantId,
    this.unitId,
    String quantity = '1',
    String wastage = '0',
    String factor = '1',
  })  : quantityCtrl = TextEditingController(text: quantity),
        wastageCtrl = TextEditingController(text: wastage),
        factorCtrl = TextEditingController(text: factor);

  void dispose() {
    quantityCtrl.dispose();
    wastageCtrl.dispose();
    factorCtrl.dispose();
  }
}

class _RecipeEditorDialog extends ConsumerStatefulWidget {
  final RecipeWorkspaceState state;
  final ProductRecipeEntity? existing;
  final String? initialProductId;

  const _RecipeEditorDialog({
    required this.state,
    this.existing,
    this.initialProductId,
  });

  @override
  ConsumerState<_RecipeEditorDialog> createState() =>
      _RecipeEditorDialogState();
}

class _RecipeEditorDialogState extends ConsumerState<_RecipeEditorDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _yieldCtrl;
  late final TextEditingController _notesCtrl;
  final List<_IngredientDraft> _ingredients = [];
  String? _productId;
  String? _variantId;
  String? _formError;
  bool _saving = false;

  List<ProductAggregate> get _catalog => widget.state.catalogProducts;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final requested = widget.initialProductId;
    final requestedProduct = requested == null
        ? null
        : _catalog
            .where((p) => p.product.id == requested && p.variants.isNotEmpty)
            .firstOrNull;
    final initialProduct =
        requestedProduct ?? (_catalog.isNotEmpty ? _catalog.first : null);
    _productId = existing?.productId ?? initialProduct?.product.id;
    _variantId = existing?.variantId ?? initialProduct?.variants.firstOrNull?.id;
    _nameCtrl = TextEditingController(
      text: existing?.nameAr ??
          (initialProduct != null
              ? 'توليفة ${initialProduct.product.nameAr}'
              : 'توليفة صنف'),
    );
    _yieldCtrl = TextEditingController(
      text: existing == null
          ? '1'
          : (existing.yieldQuantityScaled / AppConstants.quantityScaleFactor)
              .toString(),
    );
    _notesCtrl = TextEditingController(text: existing?.prepNotes ?? '');

    if (existing != null) {
      for (final ing in existing.ingredients) {
        _ingredients.add(
          _IngredientDraft(
            productId: ing.ingredientProductId,
            variantId: ing.ingredientVariantId,
            unitId: ing.ingredientUnitId,
            quantity: (ing.quantityScaled / AppConstants.quantityScaleFactor)
                .toString(),
            wastage: (ing.wastagePercentBps / 100).toString(),
            factor: (ing.conversionFactorScaled /
                    AppConstants.quantityScaleFactor)
                .toString(),
          ),
        );
      }
    } else {
      _ingredients.add(_IngredientDraft());
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _yieldCtrl.dispose();
    _notesCtrl.dispose();
    for (final i in _ingredients) {
      i.dispose();
    }
    super.dispose();
  }

  ProductAggregate? _productById(String? id) {
    if (id == null) return null;
    for (final p in _catalog) {
      if (p.product.id == id) return p;
    }
    return null;
  }

  ProductVariantEntity? _variantById(String? productId, String? variantId) {
    final agg = _productById(productId);
    if (agg == null || variantId == null) return null;
    for (final v in agg.variants) {
      if (v.id == variantId) return v;
    }
    return null;
  }

  UnitOfMeasureEntity? _unitById(String? id) {
    if (id == null) return null;
    for (final u in widget.state.units) {
      if (u.id == id) return u;
    }
    return null;
  }

  int _factorScaled(_IngredientDraft d) {
    final raw = double.tryParse(d.factorCtrl.text.trim()) ?? 1;
    if (raw <= 0) return 0;
    return (raw * AppConstants.quantityScaleFactor).round();
  }

  /// Estimated cost of one ingredient line, using the variant purchase price as
  /// the base-unit cost. The saved recipe is re-costed from the warehouse
  /// weighted-average cost, so this is a preview only.
  int _lineCostMinor(_IngredientDraft d) {
    final variant = _variantById(d.productId, d.variantId);
    if (variant == null) return 0;
    final qty = double.tryParse(d.quantityCtrl.text.trim()) ?? 0;
    final wastage = double.tryParse(d.wastageCtrl.text.trim()) ?? 0;
    final factor = _factorScaled(d);
    if (qty <= 0 || factor <= 0) return 0;
    final baseQtyScaled =
        qty * AppConstants.quantityScaleFactor * factor / AppConstants.quantityScaleFactor;
    final gross = baseQtyScaled * (1 + wastage / 100);
    return ((gross * variant.purchasePriceMinor) /
            AppConstants.quantityScaleFactor)
        .round();
  }

  int get _batchCostMinor =>
      _ingredients.fold(0, (sum, d) => sum + _lineCostMinor(d));

  int get _yieldScaled {
    final y = double.tryParse(_yieldCtrl.text.trim()) ?? 0;
    if (y <= 0) return 0;
    return (y * AppConstants.quantityScaleFactor).round();
  }

  int get _unitCostMinor {
    final y = _yieldScaled;
    if (y <= 0) return 0;
    return ((_batchCostMinor * AppConstants.quantityScaleFactor) / y).round();
  }

  String? _validate() {
    if (_productId == null || _variantId == null) {
      return 'اختاري الصنف اللي عايزة تعمليلوه توليفة.';
    }
    if (_nameCtrl.text.trim().isEmpty) return 'اسم التوليفة مطلوب.';
    if (_yieldScaled <= 0) return 'كمية الإنتاج لازم تكون أكبر من صفر.';
    if (_ingredients.isEmpty) return 'التوليفة محتاجة مكون واحد على الأقل.';

    final seen = <String>{};
    for (final d in _ingredients) {
      if (d.productId == null || d.variantId == null) {
        return 'اختاري منتج لكل مكون من منتجات الشركة.';
      }
      if (d.variantId == _variantId) {
        return 'الصنف ما ينفعش يكون مكون داخل توليفته.';
      }
      if (d.unitId == null) return 'اختاري وحدة القياس لكل مكون.';
      final qty = double.tryParse(d.quantityCtrl.text.trim()) ?? 0;
      if (qty <= 0) return 'كمية كل مكون لازم تكون أكبر من صفر.';
      final wastage = double.tryParse(d.wastageCtrl.text.trim()) ?? 0;
      if (wastage < 0 || wastage > 1000) {
        return 'نسبة الهدر لازم تكون بين 0% و 1000%.';
      }
      if (_factorScaled(d) <= 0) {
        return 'معامل تحويل الوحدة لازم يكون أكبر من صفر.';
      }
      if (!seen.add(d.variantId!)) {
        return 'نفس المكون متكرر مرتين؛ اجمعي الكمية في سطر واحد.';
      }
    }
    return null;
  }

  Future<void> _save() async {
    final error = _validate();
    if (error != null) {
      setState(() => _formError = error);
      return;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });

    final inputs = _ingredients
        .map(
          (d) => RecipeIngredientInput(
            ingredientProductId: d.productId!,
            ingredientVariantId: d.variantId!,
            ingredientUnitId: d.unitId!,
            conversionFactorScaled: _factorScaled(d),
            quantityScaled:
                ((double.tryParse(d.quantityCtrl.text.trim()) ?? 0) *
                        AppConstants.quantityScaleFactor)
                    .round(),
            wastagePercentBps:
                ((double.tryParse(d.wastageCtrl.text.trim()) ?? 0) * 100)
                    .round(),
          ),
        )
        .toList();

    final ok = await ref.read(recipeControllerProvider.notifier).saveRecipe(
          productId: _productId!,
          variantId: _variantId!,
          nameAr: _nameCtrl.text.trim(),
          yieldQuantityScaled: _yieldScaled,
          prepNotes: _notesCtrl.text.trim().isEmpty
              ? null
              : _notesCtrl.text.trim(),
          ingredients: inputs,
        );

    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = widget.state.currencyCode;
    final editing = widget.existing != null;
    final selectedProduct = _productById(_productId);
    final selectedVariant = _variantById(_productId, _variantId);
    final salePrice = selectedVariant?.salePriceMinor ?? 0;
    final foodCostPct =
        salePrice > 0 ? (_unitCostMinor / salePrice) * 100 : 0.0;

    return AlertDialog(
      title: Text(editing ? 'تعديل التوليفة' : 'توليفة جديدة'),
      content: SizedBox(
        width: 720,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _productId,
                      decoration: const InputDecoration(
                        labelText: 'الصنف اللي بيتحسب بالتوليفة',
                      ),
                      items: _catalog
                          .where((p) => p.variants.isNotEmpty)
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
                      onChanged: editing
                          ? null
                          : (v) {
                              if (v == null) return;
                              setState(() {
                                _productId = v;
                                _variantId =
                                    _productById(v)?.variants.firstOrNull?.id;
                              });
                            },
                    ),
                  ),
                  if (selectedProduct != null &&
                      selectedProduct.variants.length > 1) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _variantId,
                        decoration:
                            const InputDecoration(labelText: 'الفرع/الحجم'),
                        items: selectedProduct.variants
                            .map(
                              (v) => DropdownMenuItem(
                                value: v.id,
                                child: Text(
                                  v.nameAr,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: editing
                            ? null
                            : (v) => setState(() => _variantId = v),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _nameCtrl,
                      decoration:
                          const InputDecoration(labelText: 'اسم التوليفة'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _yieldCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'كمية الإنتاج',
                        suffixText: _baseUnitName(selectedProduct),
                        helperText: 'الكمية دي بتطلع من المقادير تحت',
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 26),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'المكونات',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => setState(
                      () => _ingredients.add(_IngredientDraft()),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('إضافة مكون'),
                  ),
                ],
              ),
              ..._ingredients.asMap().entries.map(
                    (entry) => _buildIngredientRow(entry.key, entry.value),
                  ),
              const Divider(height: 26),
              Wrap(
                spacing: BizDesignTokens.spaceLg,
                runSpacing: 4,
                children: [
                  Text('تكلفة الدفعة: ${_fmt(_batchCostMinor)} $currency'),
                  Text('تكلفة الوحدة: ${_fmt(_unitCostMinor)} $currency'),
                  Text('سعر البيع: ${_fmt(salePrice)} $currency'),
                  Text('نسبة التكلفة: ${foodCostPct.toStringAsFixed(1)}%'),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'التكلفة هنا تقديرية بسعر الشراء. بعد الحفظ بتحسب من متوسط تكلفة المخزن.',
                style: TextStyle(fontSize: 11),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _notesCtrl,
                decoration: const InputDecoration(
                  labelText: 'ملاحظات التحضير (اختياري)',
                ),
              ),
              if (_formError != null) ...[
                const SizedBox(height: 10),
                Text(
                  _formError!,
                  style: const TextStyle(
                    color: BizDesignTokens.dangerCrimson,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        BizButton(
          label: 'إلغاء',
          variant: BizButtonVariant.secondary,
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
        ),
        BizButton(
          label: 'حفظ التوليفة',
          isLoading: _saving,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }

  String _baseUnitName(ProductAggregate? product) {
    if (product == null) return '';
    final unit = _unitById(product.product.baseUnitId);
    return unit?.nameAr ?? '';
  }

  String _fmt(int minor) => (minor / 100).toStringAsFixed(2);

  Widget _buildIngredientRow(int index, _IngredientDraft draft) {
    final product = _productById(draft.productId);
    final unit = _unitById(draft.unitId);
    final baseUnit = product == null ? null : _unitById(product.product.baseUnitId);
    final isBaseUnit = unit != null && baseUnit != null && unit.id == baseUnit.id;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(BizDesignTokens.radiusMd),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: draft.productId,
                  hint: const Text('اختاري المكون'),
                  decoration: const InputDecoration(labelText: 'المكون'),
                  items: _catalog
                      .where((p) => p.variants.isNotEmpty)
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
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() {
                      draft.productId = v;
                      draft.variantId =
                          _productById(v)?.variants.firstOrNull?.id;
                      final p = _productById(v);
                      draft.unitId = p?.product.baseUnitId;
                      draft.factorCtrl.text = '1';
                    });
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: draft.unitId,
                  hint: const Text('الوحدة'),
                  decoration: const InputDecoration(labelText: 'الوحدة'),
                  items: widget.state.units
                      .map(
                        (u) => DropdownMenuItem(
                          value: u.id,
                          child: Text(u.nameAr, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => draft.unitId = v),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 90,
                child: TextField(
                  controller: draft.quantityCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'الكمية'),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 90,
                child: TextField(
                  controller: draft.wastageCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'هدر %'),
                ),
              ),
              IconButton(
                tooltip: 'حذف المكون',
                onPressed: _ingredients.length == 1
                    ? null
                    : () => setState(() {
                          _ingredients.removeAt(index).dispose();
                        }),
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              if (!isBaseUnit && unit != null && baseUnit != null) ...[
                SizedBox(
                  width: 220,
                  child: TextField(
                    controller: draft.factorCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText:
                          '1 ${unit.nameAr} = كم ${baseUnit.nameAr}؟',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  'تكلفة تقديرية للسطر: ${_fmt(_lineCostMinor(draft))}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
