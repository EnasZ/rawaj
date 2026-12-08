import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/localization/app_localizations.dart';
import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_state_views.dart';
import 'package:bizflow/core/widgets/biz_text_field.dart';
import 'package:bizflow/features/emenus/domain/entities/emenus_entities.dart';
import 'package:bizflow/features/emenus/presentation/controllers/emenus_controller.dart';
import 'package:bizflow/features/roasting/presentation/controllers/roasting_controller.dart';

/// صفحة المنيو الإلكتروني — build the menu, publish it, and share its link.
class EMenuScreen extends ConsumerWidget {
  const EMenuScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = BizStrings.of(context);
    final isAr = strings.isAr;
    final stateAsync = ref.watch(emenuBuilderControllerProvider);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          RawajAppBar(
            title: isAr ? 'المنيو الإلكتروني' : 'Electronic Menu',
            icon: Icons.qr_code_2_rounded,
            actions: [
              RawajSecondaryButton(
                label: isAr ? 'طلبات المنيو' : 'Menu orders',
                icon: Icons.receipt_long_rounded,
                onPressed: () => context.go(RouteNames.emenusOrders),
              ),
            ],
          ),
          Expanded(
            child: stateAsync.when(
              loading: () => const BizLoadingView(),
              error: (err, _) => BizErrorView(
                message: isAr ? 'تعذر تحميل المنيو.' : 'Failed to load the menu.',
                onRetry: () =>
                    ref.read(emenuBuilderControllerProvider.notifier).refresh(),
              ),
              data: (state) => state.selectedMenu == null
                  ? _CreateMenuForm(isAr: isAr)
                  : _MenuEditor(state: state, isAr: isAr),
            ),
          ),
        ],
      ),
    );
  }
}

class _CreateMenuForm extends ConsumerStatefulWidget {
  final bool isAr;
  const _CreateMenuForm({required this.isAr});

  @override
  ConsumerState<_CreateMenuForm> createState() => _CreateMenuFormState();
}

class _CreateMenuFormState extends ConsumerState<_CreateMenuForm> {
  final _slugCtrl = TextEditingController(text: 'main');
  final _nameCtrl = TextEditingController();
  final _taxCtrl = TextEditingController(text: '15');
  final _serviceCtrl = TextEditingController(text: '0');

  @override
  void dispose() {
    _slugCtrl.dispose();
    _nameCtrl.dispose();
    _taxCtrl.dispose();
    _serviceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.isAr;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(RawajSpacing.md),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: RawajGlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isAr ? 'أنشئي المنيو الإلكتروني' : 'Create the electronic menu',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: RawajSpacing.xs),
                Text(
                  isAr
                      ? 'المنيو بيتولد من أصنافك. بعد الإنشاء تقدري تضيفي الأقسام والأصناف وتنشري الرابط أو تكود الـ QR.'
                      : 'The menu is built from your catalog items. After creating it you can add sections, items and publish the link.',
                  style: const TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: RawajSpacing.md),
                BizTextField(
                  controller: _nameCtrl,
                  label: isAr ? 'اسم المنيو' : 'Menu name',
                  prefixIcon: Icons.restaurant_menu_rounded,
                ),
                const SizedBox(height: RawajSpacing.sm),
                BizTextField(
                  controller: _slugCtrl,
                  label: isAr ? 'الرابط المختصر (slug)' : 'Slug',
                  prefixIcon: Icons.link_rounded,
                ),
                const SizedBox(height: RawajSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: BizTextField(
                        controller: _taxCtrl,
                        label: isAr ? 'ضريبة %' : 'Tax %',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: RawajSpacing.sm),
                    Expanded(
                      child: BizTextField(
                        controller: _serviceCtrl,
                        label: isAr ? 'خدمة %' : 'Service %',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: RawajSpacing.md),
                RawajPrimaryButton(
                  label: isAr ? 'إنشاء المنيو' : 'Create menu',
                  icon: Icons.add_rounded,
                  onPressed: () async {
                    final tax = double.tryParse(_taxCtrl.text.trim()) ?? 0;
                    final service =
                        double.tryParse(_serviceCtrl.text.trim()) ?? 0;
                    await ref
                        .read(emenuBuilderControllerProvider.notifier)
                        .createMenu(
                          slug: _slugCtrl.text,
                          nameAr: _nameCtrl.text,
                          taxBps: (tax * 100).round(),
                          serviceFeeBps: (service * 100).round(),
                        );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuEditor extends ConsumerWidget {
  final EMenuBuilderState state;
  final bool isAr;

  const _MenuEditor({required this.state, required this.isAr});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menu = state.selectedMenu!;
    final controller = ref.read(emenuBuilderControllerProvider.notifier);
    final products =
        ref.watch(roastingControllerProvider).valueOrNull?.products ?? const [];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(RawajSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RawajGlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      menu.nameAr,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: RawajSpacing.xs),
                    RawajStatusBadge(
                      label: menu.isPublished
                          ? (isAr ? 'منشور' : 'Published')
                          : (isAr ? 'غير منشور' : 'Draft'),
                      color: menu.isPublished
                          ? RawajColors.success
                          : RawajColors.warning,
                    ),
                    const Spacer(),
                    RawajSecondaryButton(
                      label: menu.isPublished
                          ? (isAr ? 'إلغاء النشر' : 'Unpublish')
                          : (isAr ? 'نشر المنيو' : 'Publish'),
                      icon: menu.isPublished
                          ? Icons.unpublished_rounded
                          : Icons.publish_rounded,
                      onPressed: () => controller.updateSettings(
                        isPublished: !menu.isPublished,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: RawajSpacing.xs),
                Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        menu.shareableUrl,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                    IconButton(
                      tooltip: isAr ? 'نسخ الرابط' : 'Copy link',
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: menu.shareableUrl),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                isAr
                                    ? 'تم نسخ رابط المنيو.'
                                    : 'Menu link copied.',
                              ),
                            ),
                          );
                        }
                      },
                    ),
                    IconButton(
                      tooltip: isAr ? 'تعديل الرابط العام' : 'Edit public URL',
                      icon: const Icon(Icons.edit_rounded, size: 18),
                      onPressed: () => _showLinkDialog(context, ref, menu),
                    ),
                  ],
                ),
                Text(
                  isAr
                      ? 'ضريبة ${(menu.taxBps / 100).toStringAsFixed(2)}% — خدمة ${(menu.serviceFeeBps / 100).toStringAsFixed(2)}% — استقبال الطلبات ${menu.acceptsOrders ? "مفعّل" : "موقوف"}'
                      : 'Tax ${(menu.taxBps / 100).toStringAsFixed(2)}% — service ${(menu.serviceFeeBps / 100).toStringAsFixed(2)}%',
                  style: const TextStyle(fontSize: 11.5),
                ),
                const SizedBox(height: RawajSpacing.sm),
                Wrap(
                  spacing: RawajSpacing.xs,
                  runSpacing: RawajSpacing.xs,
                  children: [
                    RawajSecondaryButton(
                      label: isAr ? 'إضافة قسم' : 'Add section',
                      icon: Icons.playlist_add_rounded,
                      onPressed: () => _showSectionDialog(context, ref),
                    ),
                    RawajPrimaryButton(
                      label: isAr ? 'إضافة صنف' : 'Add item',
                      icon: Icons.add_rounded,
                      onPressed: () => _showItemDialog(
                        context,
                        ref,
                        products,
                      ),
                    ),
                    RawajSecondaryButton(
                      label: isAr ? 'تحديث' : 'Refresh',
                      icon: Icons.refresh_rounded,
                      onPressed: controller.refresh,
                    ),
                  ],
                ),
                const SizedBox(height: RawajSpacing.xs),
                Text(
                  isAr
                      ? '${state.availableItems} صنف ظاهر من ${state.totalItems}'
                      : '${state.availableItems} of ${state.totalItems} items visible',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(height: RawajSpacing.md),
          if (state.sections.isEmpty)
            RawajGlassCard(
              child: Padding(
                padding: const EdgeInsets.all(RawajSpacing.lg),
                child: Text(
                  isAr
                      ? 'ابدئي بإضافة قسم (مثلاً: قهوة ساخنة، مشروبات باردة) وبعدها أضيفي الأصناف.'
                      : 'Start by adding a section, then add items to it.',
                ),
              ),
            )
          else
            for (final section in state.sections) ...[
              RawajGlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          section.nameAr,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: RawajSpacing.xs),
                        Text(
                          '(${section.items.length})',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                    const SizedBox(height: RawajSpacing.xs),
                    if (section.items.isEmpty)
                      Text(
                        isAr ? 'مفيش أصناف في القسم ده.' : 'No items yet.',
                        style: const TextStyle(fontSize: 12),
                      )
                    else
                      for (final item in section.items)
                        _ItemRow(item: item, isAr: isAr),
                  ],
                ),
              ),
              const SizedBox(height: RawajSpacing.sm),
            ],
        ],
      ),
    );
  }

  Future<void> _showLinkDialog(
    BuildContext context,
    WidgetRef ref,
    EMenuEntity menu,
  ) async {
    final ctrl = TextEditingController(text: menu.publicUrl ?? '');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'الرابط العام للمنيو' : 'Public menu URL'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BizTextField(
                controller: ctrl,
                label: isAr
                    ? 'الرابط الكامل الذي يفتحه العميل'
                    : 'Full URL customers open',
                prefixIcon: Icons.link_rounded,
              ),
              const SizedBox(height: RawajSpacing.xs),
              Text(
                isAr
                    ? 'لو المنيو على دومين خاص بيكي اكتبي الرابط الكامل هنا. لو سيبتي الحقل فاضي، التطبيق هيبني رابط حقيقي من إعدادات النشر (PUBLIC_MENU_BASE_URL) + الكود المختصر، والرابط ده بيفتح في أي متصفح.'
                    : 'If the menu is hosted, put the full URL here.',
                style: const TextStyle(fontSize: 11.5),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          RawajPrimaryButton(
            label: isAr ? 'حفظ' : 'Save',
            onPressed: () async {
              await ref
                  .read(emenuBuilderControllerProvider.notifier)
                  .updateSettings(publicUrl: ctrl.text.trim());
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _showSectionDialog(BuildContext context, WidgetRef ref) async {
    final ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'قسم جديد' : 'New section'),
        content: SizedBox(
          width: 360,
          child: BizTextField(
            controller: ctrl,
            label: isAr ? 'اسم القسم' : 'Section name',
            prefixIcon: Icons.playlist_add_rounded,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          RawajPrimaryButton(
            label: isAr ? 'إضافة' : 'Add',
            onPressed: () async {
              if (ctrl.text.trim().isEmpty) return;
              final ok = await ref
                  .read(emenuBuilderControllerProvider.notifier)
                  .createSection(ctrl.text.trim());
              if (ok && ctx.mounted) Navigator.of(ctx).pop();
            },
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _showItemDialog(
    BuildContext context,
    WidgetRef ref,
    List<dynamic> products,
  ) async {
    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    String? sectionId = state.sections
        .where((s) => s.id.isNotEmpty)
        .firstOrNull
        ?.id;
    String? productId;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(isAr ? 'صنف جديد في المنيو' : 'New menu item'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (state.sections.where((s) => s.id.isNotEmpty).isNotEmpty)
                    RawajDropdown<String>(
                      label: isAr ? 'القسم' : 'Section',
                      value: sectionId,
                      items: [
                        for (final s in state.sections)
                          if (s.id.isNotEmpty)
                            DropdownMenuItem(
                              value: s.id,
                              child: Text(s.nameAr),
                            ),
                      ],
                      onChanged: (v) => setState(() => sectionId = v),
                    ),
                  if (products.isNotEmpty) ...[
                    const SizedBox(height: RawajSpacing.sm),
                    RawajDropdown<String>(
                      label: isAr
                          ? 'ربط بصنف من المخزون (يملأ الاسم والسعر)'
                          : 'Link to a catalog product',
                      value: productId,
                      items: [
                        for (final p in products)
                          DropdownMenuItem(
                            value: p.productId as String,
                            child: Text(
                              p.nameAr as String,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        setState(() {
                          productId = v;
                          final match = products
                              .where((p) => p.productId == v)
                              .firstOrNull;
                          if (match != null) {
                            nameCtrl.text = match.nameAr as String;
                          }
                        });
                      },
                    ),
                  ],
                  const SizedBox(height: RawajSpacing.sm),
                  BizTextField(
                    controller: nameCtrl,
                    label: isAr ? 'اسم الصنف في المنيو' : 'Item name',
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  BizTextField(
                    controller: priceCtrl,
                    label: isAr ? 'السعر' : 'Price',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    prefixIcon: Icons.payments_rounded,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(isAr ? 'إلغاء' : 'Cancel'),
            ),
            RawajPrimaryButton(
              label: isAr ? 'إضافة' : 'Add',
              onPressed: () async {
                final price = double.tryParse(priceCtrl.text.trim()) ?? 0;
                final ok =
                    await ref.read(emenuBuilderControllerProvider.notifier).addItem(
                          sectionId: sectionId,
                          productId: productId,
                          nameAr: nameCtrl.text.trim(),
                          priceMinor: (price * 100).round(),
                        );
                if (ok && ctx.mounted) Navigator.of(ctx).pop();
              },
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    priceCtrl.dispose();
  }
}

class _ItemRow extends ConsumerWidget {
  final EMenuItemEntity item;
  final bool isAr;

  const _ItemRow({required this.item, required this.isAr});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(emenuBuilderControllerProvider.notifier);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            item.isAvailable
                ? Icons.check_circle_rounded
                : Icons.remove_circle_outline_rounded,
            size: 16,
            color: item.isAvailable ? RawajColors.success : RawajColors.warning,
          ),
          const SizedBox(width: RawajSpacing.xs),
          Expanded(
            child: Text(
              item.nameAr,
              style: const TextStyle(fontSize: 13),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            (item.priceMinor / 100).toStringAsFixed(2),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: RawajSpacing.xs),
          IconButton(
            tooltip: item.isAvailable
                ? (isAr ? 'إخفاء' : 'Hide')
                : (isAr ? 'إظهار' : 'Show'),
            icon: Icon(
              item.isAvailable
                  ? Icons.visibility_off_rounded
                  : Icons.visibility_rounded,
              size: 17,
            ),
            onPressed: () => controller.toggleItem(item),
          ),
          IconButton(
            tooltip: isAr ? 'حذف' : 'Delete',
            icon: const Icon(Icons.delete_outline_rounded, size: 17),
            onPressed: () => controller.deleteItem(item),
          ),
        ],
      ),
    );
  }
}
