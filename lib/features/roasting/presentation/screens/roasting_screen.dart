import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/localization/app_localizations.dart';
import 'package:rawaj/core/theme/rawaj_design_system.dart';
import 'package:rawaj/core/widgets/biz_state_views.dart';
import 'package:rawaj/core/widgets/biz_text_field.dart';
import 'package:rawaj/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:rawaj/features/roasting/domain/entities/roast_entities.dart';
import 'package:rawaj/features/roasting/presentation/controllers/roasting_controller.dart';

/// صفحة التحميص — coffee roasting.
///
/// Flow: create a DRAFT batch with the green-bean weight and an optional roast
/// profile, start it, move it to cooling, then complete it by entering the
/// roasted output weight. Completion posts the two inventory movements
/// (green beans out, roasted beans in) and records the actual yield against the
/// profile target, so the loss percentage is measured, not estimated.
class RoastingScreen extends ConsumerWidget {
  const RoastingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = BizStrings.of(context);
    final isAr = strings.isAr;
    final stateAsync = ref.watch(roastingControllerProvider);
    final workspace = ref.watch(companyControllerProvider).valueOrNull;
    final currency = workspace?.activeCompany?.baseCurrency ?? 'SAR';

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          RawajAppBar(
            title: isAr ? 'التحميص' : 'Coffee Roasting',
            icon: Icons.local_fire_department_rounded,
          ),
          Expanded(
            child: stateAsync.when(
              loading: () => const BizLoadingView(),
              error: (err, _) => BizErrorView(
                message: isAr ? 'تعذر تحميل بيانات التحميص.' : 'Failed to load.',
                onRetry: () =>
                    ref.read(roastingControllerProvider.notifier).refresh(),
              ),
              data: (state) => _RoastingBody(state: state, currency: currency),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoastingBody extends ConsumerWidget {
  final RoastingState state;
  final String currency;

  const _RoastingBody({required this.state, required this.currency});

  String _money(int minor) => '${(minor / 100).toStringAsFixed(2)} $currency';
  String _kg(int scaled) =>
      (scaled / AppConstants.quantityScaleFactor).toStringAsFixed(2);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = BizStrings.of(context);
    final isAr = strings.isAr;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary =
        isDark ? RawajColors.darkPrimaryText : RawajColors.lightPrimaryText;
    final textSecondary =
        isDark ? RawajColors.darkSecondaryText : RawajColors.lightSecondaryText;
    final controller = ref.read(roastingControllerProvider.notifier);

    if (state.errorMessageAr != null && state.batches.isEmpty) {
      return BizErrorView(
        message: state.errorMessageAr!,
        onRetry: controller.refresh,
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(RawajSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SummaryStrip(
            summary: state.summary,
            currency: currency,
            money: _money,
          ),
          const SizedBox(height: RawajSpacing.md),
          Row(
            children: [
              RawajPrimaryButton(
                label: isAr ? 'دفعة تحميص جديدة' : 'New roast batch',
                icon: Icons.add_rounded,
                onPressed: state.products.isEmpty
                    ? null
                    : () => _showCreateBatchDialog(context, ref),
              ),
              const SizedBox(width: RawajSpacing.sm),
              RawajSecondaryButton(
                label: isAr ? 'وصفة جديدة' : 'New profile',
                icon: Icons.receipt_long_rounded,
                onPressed: () => _showCreateProfileDialog(context, ref),
              ),
              const Spacer(),
              RawajSecondaryButton(
                label: isAr ? 'تحديث' : 'Refresh',
                icon: Icons.refresh_rounded,
                onPressed: controller.refresh,
              ),
            ],
          ),
          if (state.products.isEmpty) ...[
            const SizedBox(height: RawajSpacing.sm),
            Text(
              isAr
                  ? 'مفيش منتجات متاحة في المستودع. أضيفي البن الأخضر والبن المحمص في الأصناف الأول.'
                  : 'No products in this warehouse. Add green and roasted products in the catalog first.',
              style: const TextStyle(color: RawajColors.warning, fontSize: 13),
            ),
          ],
          const SizedBox(height: RawajSpacing.md),
          Wrap(
            spacing: RawajSpacing.xs,
            runSpacing: RawajSpacing.xs,
            children: [
              _FilterPill(
                label: isAr ? 'الكل' : 'All',
                selected: state.statusFilter == null,
                onTap: () => controller.setStatusFilter(null),
              ),
              for (final status in RoastBatchStatus.values)
                _FilterPill(
                  label: status.labelAr(),
                  selected: state.statusFilter == status,
                  onTap: () => controller.setStatusFilter(status),
                ),
            ],
          ),
          const SizedBox(height: RawajSpacing.md),
          if (state.visibleBatches.isEmpty)
            RawajGlassCard(
              child: Padding(
                padding: const EdgeInsets.all(RawajSpacing.lg),
                child: Text(
                  isAr
                      ? 'مفيش دفعات تحميص مسجلة لسه.'
                      : 'No roast batches recorded yet.',
                  style: TextStyle(color: textSecondary),
                ),
              ),
            )
          else
            for (final batch in state.visibleBatches) ...[
              _BatchCard(
                batch: batch,
                money: _money,
                kg: _kg,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                onStart: () => controller.startBatch(batch.id),
                onCooling: () => controller.markCooling(batch.id),
                onComplete: () => _showCompleteDialog(context, ref, batch),
                onCancel: () => _showCancelDialog(context, ref, batch),
              ),
              const SizedBox(height: RawajSpacing.sm),
            ],
        ],
      ),
    );
  }

  Future<void> _showCreateBatchDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final greenCtrl = TextEditingController();
    final chargeCtrl = TextEditingController();
    final machineCtrl = TextEditingController();
    String? greenProductId;
    String? roastedProductId;
    String? profileId;
    final messenger = ScaffoldMessenger.of(context);

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('دفعة تحميص جديدة'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RawajDropdown<String>(
                    label: 'البن الأخضر',
                    value: greenProductId,
                    items: [
                      for (final p in state.products)
                        DropdownMenuItem(
                          value: p.productId,
                          child: Text(
                            '${p.nameAr} (${p.availableKg.toStringAsFixed(2)} كجم متاح)',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => greenProductId = v),
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  RawajDropdown<String>(
                    label: 'المنتج الناتج (البن المحمص) — اختياري الآن',
                    value: roastedProductId,
                    items: [
                      for (final p in state.products)
                        DropdownMenuItem(
                          value: p.productId,
                          child: Text(p.nameAr, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() => roastedProductId = v),
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  RawajDropdown<String>(
                    label: 'وصفة التحميص',
                    value: profileId,
                    items: [
                      for (final p in state.profiles)
                        DropdownMenuItem(
                          value: p.id,
                          child: Text(
                            '${p.nameAr} — فقد ${p.targetLossLabel}%',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => profileId = v),
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  BizTextField(
                    controller: greenCtrl,
                    label: 'وزن البن الأخضر (كجم)',
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    prefixIcon: Icons.scale_rounded,
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  BizTextField(
                    controller: chargeCtrl,
                    label: 'حرارة الشحن °م — اختياري',
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    prefixIcon: Icons.thermostat_rounded,
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  BizTextField(
                    controller: machineCtrl,
                    label: 'رقم/كود الماكينة — اختياري',
                    prefixIcon: Icons.precision_manufacturing_rounded,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('إلغاء'),
            ),
            RawajPrimaryButton(
              label: 'إنشاء',
              onPressed: () async {
                final kg = double.tryParse(greenCtrl.text.trim()) ?? 0;
                final grams = (kg * AppConstants.quantityScaleFactor).round();
                if (greenProductId == null || grams <= 0) {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('اختاري البن الأخضر وأدخلي وزناً أكبر من صفر.'),
                    ),
                  );
                  return;
                }
                final tempC = double.tryParse(chargeCtrl.text.trim());
                final ok =
                    await ref
                        .read(roastingControllerProvider.notifier)
                        .createBatch(
                          greenProductId: greenProductId!,
                          roastedProductId: roastedProductId,
                          profileId: profileId,
                          greenWeightScaled: grams,
                          chargeTempCMilli:
                              tempC == null ? null : (tempC * 1000).round(),
                          machineCode: machineCtrl.text.trim().isEmpty
                              ? null
                              : machineCtrl.text.trim(),
                        );
                if (ok && ctx.mounted) Navigator.of(ctx).pop(true);
              },
            ),
          ],
        ),
      ),
    );
    if (created == true) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تم إنشاء الدفعة كمسودة.')),
      );
    }
    greenCtrl.dispose();
    chargeCtrl.dispose();
    machineCtrl.dispose();
  }

  Future<void> _showCompleteDialog(
    BuildContext context,
    WidgetRef ref,
    RoastBatchEntity batch,
  ) async {
    final roastedCtrl = TextEditingController(
      text: (batch.greenWeightKg * 0.85).toStringAsFixed(2),
    );
    final dropCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    final cuppingCtrl = TextEditingController();
    String? outputProductId = batch.roastedProductId;
    final messenger = ScaffoldMessenger.of(context);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text('إكمال الدفعة ${batch.batchNumber}'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'الوزن الأخضر: ${(batch.greenWeightKg).toStringAsFixed(2)} كجم'
                    '${batch.profileNameAr != null ? ' — الوصفة: ${batch.profileNameAr}' : ''}',
                    style: const TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  RawajDropdown<String>(
                    label: 'المنتج الناتج',
                    value: outputProductId,
                    items: [
                      for (final p in state.products)
                        DropdownMenuItem(
                          value: p.productId,
                          child: Text(p.nameAr, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() => outputProductId = v),
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  BizTextField(
                    controller: roastedCtrl,
                    label: 'الوزن المحمص الناتج (كجم)',
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    prefixIcon: Icons.scale_rounded,
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  BizTextField(
                    controller: dropCtrl,
                    label: 'حرارة السحب °م — اختياري',
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    prefixIcon: Icons.thermostat_rounded,
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  BizTextField(
                    controller: cuppingCtrl,
                    label: 'تقييم الكوب (من 100) — اختياري',
                    keyboardType: TextInputType.number,
                    prefixIcon: Icons.coffee_rounded,
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  BizTextField(
                    controller: notesCtrl,
                    label: 'ملاحظات التحميص',
                    maxLines: 2,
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
            RawajPrimaryButton(
              label: 'إكمال وتحديث المخزون',
              onPressed: () async {
                final kg = double.tryParse(roastedCtrl.text.trim()) ?? 0;
                final roastedScaled =
                    (kg * AppConstants.quantityScaleFactor).round();
                if (roastedScaled <= 0) {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('أدخلي وزن البن المحمص الناتج.'),
                    ),
                  );
                  return;
                }
                final tempC = double.tryParse(dropCtrl.text.trim());
                final cupping = double.tryParse(cuppingCtrl.text.trim());
                final ok = await ref
                    .read(roastingControllerProvider.notifier)
                    .completeBatch(
                      batchId: batch.id,
                      roastedWeightScaled: roastedScaled,
                      roastedProductId: outputProductId,
                      dropTempCMilli:
                          tempC == null ? null : (tempC * 1000).round(),
                      roastNotes: notesCtrl.text.trim().isEmpty
                          ? null
                          : notesCtrl.text.trim(),
                      cuppingScoreBps:
                          cupping == null ? null : (cupping * 100).round(),
                    );
                if (ok && ctx.mounted) Navigator.of(ctx).pop();
              },
            ),
          ],
        ),
      ),
    );
    roastedCtrl.dispose();
    dropCtrl.dispose();
    notesCtrl.dispose();
    cuppingCtrl.dispose();
  }

  Future<void> _showCreateProfileDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final chargeCtrl = TextEditingController(text: '200');
    final dropCtrl = TextEditingController(text: '210');
    final minutesCtrl = TextEditingController(text: '12');
    final lossCtrl = TextEditingController(text: '15');
    RoastLevel level = RoastLevel.medium;
    final messenger = ScaffoldMessenger.of(context);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('وصفة تحميص جديدة'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BizTextField(
                    controller: codeCtrl,
                    label: 'كود الوصفة',
                    prefixIcon: Icons.qr_code_rounded,
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  BizTextField(
                    controller: nameCtrl,
                    label: 'اسم الوصفة',
                    prefixIcon: Icons.local_fire_department_rounded,
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  RawajDropdown<RoastLevel>(
                    label: 'درجة التحميص',
                    value: level,
                    items: [
                      for (final l in RoastLevel.values)
                        DropdownMenuItem(value: l, child: Text(l.labelAr())),
                    ],
                    onChanged: (v) =>
                        setState(() => level = v ?? RoastLevel.medium),
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  Row(
                    children: [
                      Expanded(
                        child: BizTextField(
                          controller: chargeCtrl,
                          label: 'حرارة الشحن °م',
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: RawajSpacing.sm),
                      Expanded(
                        child: BizTextField(
                          controller: dropCtrl,
                          label: 'حرارة السحب °م',
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  Row(
                    children: [
                      Expanded(
                        child: BizTextField(
                          controller: minutesCtrl,
                          label: 'المدة المستهدفة (دقائق)',
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: RawajSpacing.sm),
                      Expanded(
                        child: BizTextField(
                          controller: lossCtrl,
                          label: 'الفقد المستهدف %',
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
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
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            RawajPrimaryButton(
              label: 'حفظ',
              onPressed: () async {
                final charge = double.tryParse(chargeCtrl.text.trim());
                final drop = double.tryParse(dropCtrl.text.trim());
                final minutes = int.tryParse(minutesCtrl.text.trim());
                final loss = double.tryParse(lossCtrl.text.trim());
                if (codeCtrl.text.trim().isEmpty ||
                    nameCtrl.text.trim().isEmpty ||
                    charge == null ||
                    drop == null ||
                    minutes == null ||
                    loss == null) {
                  messenger.showSnackBar(
                    const SnackBar(content: Text('املئي كل الحقول بقيم صحيحة.')),
                  );
                  return;
                }
                final ok = await ref
                    .read(roastingControllerProvider.notifier)
                    .createProfile(
                      code: codeCtrl.text.trim(),
                      nameAr: nameCtrl.text.trim(),
                      roastLevel: level,
                      chargeTempCMilli: (charge * 1000).round(),
                      targetDropTempCMilli: (drop * 1000).round(),
                      targetDurationSeconds: minutes * 60,
                      targetWeightLossBps: (loss * 100).round(),
                    );
                if (ok && ctx.mounted) Navigator.of(ctx).pop();
              },
            ),
          ],
        ),
      ),
    );
    codeCtrl.dispose();
    nameCtrl.dispose();
    chargeCtrl.dispose();
    dropCtrl.dispose();
    minutesCtrl.dispose();
    lossCtrl.dispose();
  }

  Future<void> _showCancelDialog(
    BuildContext context,
    WidgetRef ref,
    RoastBatchEntity batch,
  ) async {
    final reasonCtrl = TextEditingController();
    final messenger = ScaffoldMessenger.of(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('إلغاء الدفعة ${batch.batchNumber}'),
        content: BizTextField(
          controller: reasonCtrl,
          label: 'سبب الإلغاء',
          maxLines: 2,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('رجوع'),
          ),
          RawajPrimaryButton(
            label: 'تأكيد الإلغاء',
            backgroundColor: RawajColors.danger,
            onPressed: () async {
              if (reasonCtrl.text.trim().isEmpty) {
                messenger.showSnackBar(
                  const SnackBar(content: Text('اكتبي سبب الإلغاء.')),
                );
                return;
              }
              final ok = await ref
                  .read(roastingControllerProvider.notifier)
                  .cancelBatch(batch.id, reasonCtrl.text.trim());
              if (ok && ctx.mounted) Navigator.of(ctx).pop();
            },
          ),
        ],
      ),
    );
    reasonCtrl.dispose();
  }
}

class _SummaryStrip extends StatelessWidget {
  final RoastSummaryEntity summary;
  final String currency;
  final String Function(int) money;

  const _SummaryStrip({
    required this.summary,
    required this.currency,
    required this.money,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary =
        isDark ? RawajColors.darkPrimaryText : RawajColors.lightPrimaryText;
    final textSecondary =
        isDark ? RawajColors.darkSecondaryText : RawajColors.lightSecondaryText;

    // Each card is placed inside a SizedBox(width: 260) inside the Wrap below, so
    // it must not add its own Expanded: a ParentDataWidget whose parent is a
    // SizedBox throws "Incorrect use of ParentDataWidget". The SizedBox already
    // fixes the width, and the card fills it.
    Widget card(String title, String value, IconData icon, Color color) {
      return RawajGlassCard(
        child: Row(
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(width: RawajSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(fontSize: 11.5, color: textSecondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Wrap(
      spacing: RawajSpacing.sm,
      runSpacing: RawajSpacing.sm,
      children: [
        SizedBox(
          width: 260,
          child: card(
            'دفعات الشهر',
            '${summary.batchesThisMonth}',
            Icons.local_fire_department_rounded,
            RawajColors.warning,
          ),
        ),
        SizedBox(
          width: 260,
          child: card(
            'متوسط الناتج',
            '${summary.averageYieldPercent.toStringAsFixed(1)}%',
            Icons.percent_rounded,
            RawajColors.success,
          ),
        ),
        SizedBox(
          width: 260,
          child: card(
            'بن أخضر هذا الشهر',
            '${summary.greenWeightKgThisMonth.toStringAsFixed(1)} كجم',
            Icons.grain_rounded,
            RawajColors.cyan,
          ),
        ),
        SizedBox(
          width: 260,
          child: card(
            'تكلفة التحميص',
            money(summary.totalCostMinorThisMonth),
            Icons.payments_rounded,
            RawajColors.blue,
          ),
        ),
        SizedBox(
          width: 260,
          child: card(
            'دفعات مفتوحة',
            '${summary.openBatches}',
            Icons.pending_actions_rounded,
            RawajColors.info,
          ),
        ),
        SizedBox(
          width: 260,
          child: card(
            'خارج الهدف (±2%)',
            '${summary.outOfTargetBatches}',
            Icons.warning_amber_rounded,
            summary.outOfTargetBatches > 0
                ? RawajColors.danger
                : RawajColors.success,
          ),
        ),
      ],
    );
  }
}

class _BatchCard extends StatelessWidget {
  final RoastBatchEntity batch;
  final String Function(int) money;
  final String Function(int) kg;
  final Color textPrimary;
  final Color textSecondary;
  final VoidCallback onStart;
  final VoidCallback onCooling;
  final VoidCallback onComplete;
  final VoidCallback onCancel;

  const _BatchCard({
    required this.batch,
    required this.money,
    required this.kg,
    required this.textPrimary,
    required this.textSecondary,
    required this.onStart,
    required this.onCooling,
    required this.onComplete,
    required this.onCancel,
  });

  Color get _statusColor {
    switch (batch.status) {
      case RoastBatchStatus.draft:
        return RawajColors.info;
      case RoastBatchStatus.roasting:
        return RawajColors.warning;
      case RoastBatchStatus.cooling:
        return RawajColors.cyan;
      case RoastBatchStatus.completed:
        return RawajColors.success;
      case RoastBatchStatus.cancelled:
        return RawajColors.danger;
    }
  }

  @override
  Widget build(BuildContext context) {
    return RawajGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                batch.batchNumber,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  color: textPrimary,
                ),
              ),
              const SizedBox(width: RawajSpacing.xs),
              RawajStatusBadge(
                label: batch.status.labelAr(),
                color: _statusColor,
              ),
              const Spacer(),
              Text(
                batch.greenProductNameAr,
                style: TextStyle(fontSize: 12.5, color: textSecondary),
              ),
            ],
          ),
          const SizedBox(height: RawajSpacing.xs),
          Wrap(
            spacing: RawajSpacing.md,
            runSpacing: RawajSpacing.xxs,
            children: [
              Text(
                'أخضر: ${kg(batch.greenWeightScaled)} كجم',
                style: TextStyle(fontSize: 12, color: textSecondary),
              ),
              if (batch.roastedWeightScaled > 0)
                Text(
                  'محمص: ${kg(batch.roastedWeightScaled)} كجم',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
              if (batch.status == RoastBatchStatus.completed)
                Text(
                  'الفقد: ${batch.weightLossPercent.toStringAsFixed(2)}%'
                  ' (${batch.weightLossKg.toStringAsFixed(2)} كجم)',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
              if (batch.status == RoastBatchStatus.completed &&
                  batch.plannedYieldBps > 0)
                Text(
                  'الناتج: ${batch.yieldPercent.toStringAsFixed(2)}%'
                  ' مقابل ${batch.plannedYieldPercent.toStringAsFixed(2)}%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: batch.yieldVarianceBps.abs() > 200
                        ? RawajColors.warning
                        : RawajColors.success,
                  ),
                ),
              if (batch.costPerKgMinor > 0)
                Text(
                  'تكلفة الكيلو: ${money(batch.costPerKgMinor)}',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
              if ((batch.profileNameAr ?? '').isNotEmpty)
                Text(
                  'الوصفة: ${batch.profileNameAr}',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
            ],
          ),
          if (batch.status.isOpen) ...[
            const SizedBox(height: RawajSpacing.sm),
            Wrap(
              spacing: RawajSpacing.xs,
              children: [
                if (batch.status == RoastBatchStatus.draft)
                  RawajSecondaryButton(
                    label: 'بدء التحميص',
                    icon: Icons.play_arrow_rounded,
                    onPressed: onStart,
                  ),
                if (batch.status == RoastBatchStatus.roasting)
                  RawajSecondaryButton(
                    label: 'تبريد',
                    icon: Icons.ac_unit_rounded,
                    onPressed: onCooling,
                  ),
                RawajPrimaryButton(
                  label: 'إكمال',
                  icon: Icons.check_rounded,
                  onPressed: onComplete,
                ),
                TextButton.icon(
                  onPressed: onCancel,
                  icon: const Icon(Icons.close_rounded, size: 16),
                  label: const Text('إلغاء'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return RawajCategoryPill(
      label: label,
      isSelected: selected,
      onTap: onTap,
    );
  }
}

/// Helper used by dialogs to keep numeric input to digits and one decimal mark.
class NumericInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (text.isEmpty) return newValue;
    if (!RegExp(r'^\d*\.?\d*$').hasMatch(text)) return oldValue;
    return newValue;
  }
}
