import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/theme/design_tokens.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:bizflow/features/demo_data/application/demo_data_manager_service.dart';
import 'package:bizflow/features/demo_data/application/device_data_tools_service.dart';

/// Reset and large-dataset tools: wipes this device's records and loads the
/// packaged demo dataset. Both actions print what they did.
class DeviceDataToolsCard extends ConsumerStatefulWidget {
  const DeviceDataToolsCard({super.key});

  @override
  ConsumerState<DeviceDataToolsCard> createState() =>
      _DeviceDataToolsCardState();
}

class _DeviceDataToolsCardState extends ConsumerState<DeviceDataToolsCard> {
  bool _fullWipe = false;

  Future<void> _run(Future<void> Function() action) async {
    await action();
    if (!mounted) {
      return;
    }
    ref.invalidate(demoDataManagerControllerProvider);
    ref.invalidate(companiesListProvider);
    ref.invalidate(authControllerProvider);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(deviceDataToolsControllerProvider);
    final controller = ref.read(deviceDataToolsControllerProvider.notifier);

    return RawajGlassCard(
      module: RawajModule.settings,
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.storage_rounded,
                color: BizDesignTokens.primaryAccent,
              ),
              const SizedBox(width: BizDesignTokens.spaceSm),
              const Expanded(
                child: Text(
                  'أدوات بيانات الجهاز (مسح كامل + بيانات تجريبية كبيرة)',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
              if (state.busy)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: BizDesignTokens.spaceSm),
          const Text(
            'المسح يحذف كل بيانات العمل على هذا الجهاز ويحتفظ بترخيص الجهاز. '
            'تحميل البيانات يعيد بناء نسخة تجريبية كاملة بفروع ومخازن وأصناف وفواتير وورديات وموظفين.',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const Divider(height: BizDesignTokens.spaceLg),
          Wrap(
            spacing: BizDesignTokens.spaceMd,
            runSpacing: BizDesignTokens.spaceSm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: BizDesignTokens.dangerCrimson,
                ),
                onPressed: state.busy
                    ? null
                    : () => _run(
                          () => controller.wipe(
                            includeLicensingState: _fullWipe,
                          ),
                        ),
                icon: const Icon(Icons.delete_forever_rounded, size: 18),
                label: const Text('مسح كل بيانات الجهاز'),
              ),
              FilledButton.icon(
                onPressed: state.busy ? null : () => _run(controller.seed),
                icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                label: const Text('تحميل البيانات التجريبية الكبيرة'),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                    value: _fullWipe,
                    onChanged: state.busy
                        ? null
                        : (value) => setState(() => _fullWipe = value ?? false),
                  ),
                  const Text('مسح كامل مع الترخيص'),
                ],
              ),
            ],
          ),
          if (_fullWipe) ...[
            const SizedBox(height: BizDesignTokens.spaceSm),
            const Text(
              'تحذير: المسح الكامل يحذف معرّف التثبيت، فيظهر هذا الجهاز للخادم كجهاز جديد '
              'ويستهلك مقعد ترخيص إضافي.',
              style: TextStyle(
                color: BizDesignTokens.dangerCrimson,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (state.report != null) ...[
            const SizedBox(height: BizDesignTokens.spaceMd),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(BizDesignTokens.radiusMd),
              ),
              child: SelectableText(
                state.report!,
                style: const TextStyle(fontWeight: FontWeight.w600, height: 1.6),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
