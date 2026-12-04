import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/services/refresh_connectivity_helper.dart';
import 'package:bizflow/core/theme/design_tokens.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_button.dart';
import 'package:bizflow/features/electronic_scale/application/scale_service.dart';
import 'package:bizflow/features/electronic_scale/domain/entities/scale_entities.dart';

/// Complete Electronic Weighing Scale Configuration, Live Weight Preview, Zero/Tare Calibration,
/// Protocol Verification, and Troubleshooting Screen.
class ScaleSettingsScreen extends ConsumerStatefulWidget {
  const ScaleSettingsScreen({super.key});

  @override
  ConsumerState<ScaleSettingsScreen> createState() =>
      _ScaleSettingsScreenState();
}

class _ScaleSettingsScreenState extends ConsumerState<ScaleSettingsScreen> {
  late TextEditingController _comPortController;
  late TextEditingController _tcpHostController;
  late TextEditingController _tcpPortController;
  late TextEditingController _btAddressController;

  @override
  void initState() {
    super.initState();
    final initial = ref.read(scaleControllerProvider).settings;
    _comPortController = TextEditingController(text: initial.serialPortName);
    _tcpHostController = TextEditingController(text: initial.tcpHost);
    _tcpPortController = TextEditingController(text: '${initial.tcpPort}');
    _btAddressController =
        TextEditingController(text: initial.bluetoothDeviceAddress);
  }

  @override
  void dispose() {
    _comPortController.dispose();
    _tcpHostController.dispose();
    _tcpPortController.dispose();
    _btAddressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scaleState = ref.watch(scaleControllerProvider);
    final controller = ref.read(scaleControllerProvider.notifier);
    final settings = scaleState.settings;
    final reading = scaleState.latestReading;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              RawajAppBar(
                title: 'إعدادات الميزان الإلكتروني والربط مع نقطة البيع',
                icon: Icons.scale_rounded,
                module: RawajModule.settings,
                onHomeTap: () => context.go(RouteNames.dashboard),
                onRefreshWithOutcome: () => ref
                    .read(refreshConnectivityHelperProvider)
                    .runCheckedRefresh(
                      localReload: () async {
                        ref.invalidate(scaleControllerProvider);
                      },
                    ),
                actions: [
                  BizButton(
                    label: 'الانتقال إلى نقطة البيع (POS)',
                    icon: Icons.point_of_sale_rounded,
                    onPressed: () => context.go(RouteNames.pos),
                  ),
                ],
              ),
              const SizedBox(height: BizDesignTokens.spaceLg),

              // Live Weight LCD Display & Zero/Tare Bar
              RawajGlassCard(
                module: RawajModule.settings,
                padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(
                                scaleState.isConnected
                                    ? Icons.sensors_rounded
                                    : Icons.sensors_off_rounded,
                                color: scaleState.isConnected
                                    ? BizDesignTokens.successGreen
                                    : BizDesignTokens.dangerCrimson,
                              ),
                              const SizedBox(width: BizDesignTokens.spaceSm),
                              Text(
                                scaleState.isConnected
                                    ? 'حالة الميزان: متصل (${settings.protocol.labelAr})'
                                    : 'حالة الميزان: غير متصل',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                            ],
                          ),
                          if (scaleState.isMockMode)
                            Chip(
                              backgroundColor: BizDesignTokens.warningAmber
                                  .withValues(alpha: 0.16),
                              avatar: const Icon(
                                Icons.science_rounded,
                                size: 16,
                                color: BizDesignTokens.warningAmber,
                              ),
                              label: const Text(
                                'وضع محاكاة العتاد (Mock Hardware Simulation)',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: BizDesignTokens.spaceMd),

                      // Digital Weight Display Panel
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: BizDesignTokens.spaceXl,
                          vertical: BizDesignTokens.spaceLg,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A141E),
                          borderRadius:
                              BorderRadius.circular(BizDesignTokens.radiusMd),
                          border: Border.all(
                            color: (reading?.isValidForSale() ?? false)
                                ? BizDesignTokens.successGreen
                                : BizDesignTokens.warningAmber,
                            width: 1.5,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  reading?.status.labelAr ?? 'في انتظار الإشارة',
                                  style: TextStyle(
                                    color: (reading?.isValidForSale() ?? false)
                                        ? BizDesignTokens.successGreen
                                        : BizDesignTokens.warningAmber,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'الإطار الخام (Raw Frame): ${reading?.rawFrame ?? "---"}',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                                if (scaleState.tareWeightGrams > 0)
                                  Text(
                                    'وزن الفارغ المطبق (Tare): ${scaleState.tareWeightGrams} g',
                                    style: const TextStyle(
                                      color: Colors.cyanAccent,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                              ],
                            ),
                            Text(
                              reading?.formattedDisplayWeight ?? '0.000 kg',
                              style: const TextStyle(
                                color: Color(0xFF22D3EE),
                                fontSize: 38,
                                fontWeight: FontWeight.w900,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (scaleState.activeErrorAr != null) ...[
                        const SizedBox(height: BizDesignTokens.spaceSm),
                        Container(
                          padding: const EdgeInsets.all(BizDesignTokens.spaceSm),
                          decoration: BoxDecoration(
                            color: BizDesignTokens.dangerCrimson
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(
                              BizDesignTokens.radiusSm,
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.warning_amber_rounded,
                                color: BizDesignTokens.dangerCrimson,
                              ),
                              const SizedBox(width: BizDesignTokens.spaceSm),
                              Expanded(
                                child: Text(
                                  scaleState.activeErrorAr!,
                                  style: const TextStyle(
                                    color: BizDesignTokens.dangerCrimson,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: BizDesignTokens.spaceMd),

                      // Zero / Tare / Test Connection / Simulation Buttons
                      Wrap(
                        spacing: BizDesignTokens.spaceSm,
                        runSpacing: BizDesignTokens.spaceSm,
                        children: [
                          FilledButton.icon(
                            onPressed: () =>
                                controller.connectScale(forceMockForTesting: true),
                            icon: const Icon(Icons.cable_rounded, size: 18),
                            label: const Text('اختبار الاتصال (Test Connection)'),
                          ),
                          OutlinedButton.icon(
                            onPressed: scaleState.isConnected
                                ? () => controller.zeroScale()
                                : null,
                            icon: const Icon(
                              Icons.exposure_zero_rounded,
                              size: 18,
                            ),
                            label: const Text('تصفير الميزان (Zero)'),
                          ),
                          OutlinedButton.icon(
                            onPressed: scaleState.isConnected
                                ? () => controller.applyCurrentWeightAsTare()
                                : null,
                            icon: const Icon(
                              Icons.layers_clear_rounded,
                              size: 18,
                            ),
                            label: const Text('خصم وزن العبوة (Tare)'),
                          ),
                          if (scaleState.tareWeightGrams > 0)
                            TextButton(
                              onPressed: controller.clearTare,
                              child: const Text('إلغاء وزن الفارغ'),
                            ),
                          TextButton.icon(
                            onPressed: scaleState.isConnected
                                ? controller.disconnectScale
                                : null,
                            icon: const Icon(Icons.link_off_rounded, size: 18),
                            label: const Text('فصل الاتصال'),
                          ),
                        ],
                      ),
                      const Divider(height: BizDesignTokens.spaceLg),
                      const Text(
                        'محاكاة سيناريوهات الفحص الهندسي (Hardware Frame Simulation Scenarios):',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: BizDesignTokens.spaceXs),
                      Wrap(
                        spacing: BizDesignTokens.spaceXs,
                        runSpacing: BizDesignTokens.spaceXs,
                        children: [
                          ActionChip(
                            label: const Text('مستقر: 2.450 كجم (أرز بسمتي)'),
                            onPressed: () => controller
                                .ingestRawScaleFrame('ST,GS,+  2.450kg'),
                          ),
                          ActionChip(
                            label: const Text('مستقر: 0.750 كجم (750 جرام)'),
                            onPressed: () => controller
                                .ingestRawScaleFrame('ST,GS,+  0.750kg'),
                          ),
                          ActionChip(
                            label: const Text('غير مستقر (Unstable Motion)'),
                            onPressed: () => controller
                                .ingestRawScaleFrame('US,GS,+  1.320kg'),
                          ),
                          ActionChip(
                            label: const Text('وزن سالب (Negative -0.050kg)'),
                            onPressed: () => controller
                                .ingestRawScaleFrame('ST,GS,-  0.050kg'),
                          ),
                          ActionChip(
                            label: const Text('حمولة زائدة (Overload)'),
                            onPressed: () => controller
                                .ingestRawScaleFrame('OL,GS,+ 99.999kg'),
                          ),
                        ],
                      ),
                    ],
                  ),
              ),
              const SizedBox(height: BizDesignTokens.spaceLg),

              // Hardware Configuration Form Card
              RawajGlassCard(
                module: RawajModule.settings,
                padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'إعدادات الاتصال والبروتوكول وقواعد نقطة البيع',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: settings.isEnabled,
                        onChanged: (val) => controller
                            .updateSettingsAndReconnect(
                              settings.copyWith(isEnabled: val),
                            ),
                        title: const Text(
                          'تفعيل الميزان الإلكتروني في شاشة نقطة البيع (POS)',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: const Text(
                          'عند اختيار أي صنف يباع بالوزن في نقطة البيع، يتم جلب الوزن الحي تلقائياً واحتساب السعر.',
                        ),
                      ),
                      const Divider(),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<ScaleConnectionType>(
                              isExpanded: true,
                              initialValue: settings.connectionType,
                              decoration: const InputDecoration(
                                labelText: 'نوع توصيل الميزان (Connection Type)',
                              ),
                              items: ScaleConnectionType.values
                                  .map(
                                    (t) => DropdownMenuItem(
                                      value: t,
                                      child: Text(
                                        t.labelAr,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  controller.updateSettingsAndReconnect(
                                    settings.copyWith(connectionType: val),
                                  );
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: BizDesignTokens.spaceMd),
                          Expanded(
                            child: DropdownButtonFormField<ScaleProtocolType>(
                              isExpanded: true,
                              initialValue: settings.protocol,
                              decoration: const InputDecoration(
                                labelText: 'بروتوكول الميزان (Scale Protocol)',
                              ),
                              items: ScaleProtocolType.values
                                  .map(
                                    (p) => DropdownMenuItem(
                                      value: p,
                                      child: Text(
                                        p.labelAr,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  controller.updateSettingsAndReconnect(
                                    settings.copyWith(protocol: val),
                                  );
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: BizDesignTokens.spaceMd),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _comPortController,
                              decoration: const InputDecoration(
                                labelText: 'منفذ السيريال (Windows COM Port)',
                                hintText: 'COM1 .. COM12',
                              ),
                            ),
                          ),
                          const SizedBox(width: BizDesignTokens.spaceMd),
                          Expanded(
                            child: DropdownButtonFormField<int>(
                              isExpanded: true,
                              initialValue: settings.baudRate,
                              decoration: const InputDecoration(
                                labelText: 'سرعة النقل (Baud Rate)',
                              ),
                              items: const [2400, 4800, 9600, 19200, 38400, 115200]
                                  .map(
                                    (b) => DropdownMenuItem(
                                      value: b,
                                      child: Text(
                                        '$b bps',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  controller.updateSettingsAndReconnect(
                                    settings.copyWith(baudRate: val),
                                  );
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: BizDesignTokens.spaceMd),
                          Expanded(
                            child: DropdownButtonFormField<ScaleMeasurementUnit>(
                              isExpanded: true,
                              initialValue: settings.defaultUnit,
                              decoration: const InputDecoration(
                                labelText: 'وحدة الوزن الافتراضية',
                              ),
                              items: ScaleMeasurementUnit.values
                                  .map(
                                    (u) => DropdownMenuItem(
                                      value: u,
                                      child: Text(
                                        u.labelAr,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  controller.updateSettingsAndReconnect(
                                    settings.copyWith(defaultUnit: val),
                                  );
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: BizDesignTokens.spaceMd),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _tcpHostController,
                              decoration: const InputDecoration(
                                labelText: 'عنوان الميزان الشبكي (TCP/IP Host)',
                              ),
                            ),
                          ),
                          const SizedBox(width: BizDesignTokens.spaceMd),
                          Expanded(
                            child: TextField(
                              controller: _tcpPortController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'منفذ الشبكة (TCP Port)',
                              ),
                            ),
                          ),
                          const SizedBox(width: BizDesignTokens.spaceMd),
                          Expanded(
                            child: TextField(
                              controller: _btAddressController,
                              decoration: const InputDecoration(
                                labelText: 'عنوان البلوتوث (Android MAC)',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: BizDesignTokens.spaceMd),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: settings.requireStableReadingForSale,
                        onChanged: (val) => controller
                            .updateSettingsAndReconnect(
                              settings.copyWith(
                                requireStableReadingForSale: val,
                              ),
                            ),
                        title: const Text(
                          'إلزام ثبات القراءة (Stable Reading Only) ومنع تمرير أي وزن غير مستقر أو سالب',
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: settings.allowAuthorizedManualWeightEntry,
                        onChanged: (val) => controller
                            .updateSettingsAndReconnect(
                              settings.copyWith(
                                allowAuthorizedManualWeightEntry: val,
                              ),
                            ),
                        title: const Text(
                          'السماح بالإدخال اليدوي المصرح به (بصلاحية المدير/المالك) عند تعطل الميزان مع تسجيل المصدر',
                        ),
                      ),
                      const SizedBox(height: BizDesignTokens.spaceMd),
                      BizButton(
                        label: 'حفظ الإعدادات وإعادة الاتصال بالميزان',
                        icon: Icons.save_rounded,
                        onPressed: () {
                          final portNum =
                              int.tryParse(_tcpPortController.text.trim()) ??
                                  4001;
                          controller.updateSettingsAndReconnect(
                            settings.copyWith(
                              serialPortName: _comPortController.text.trim(),
                              tcpHost: _tcpHostController.text.trim(),
                              tcpPort: portNum,
                              bluetoothDeviceAddress:
                                  _btAddressController.text.trim(),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
              ),
              const SizedBox(height: BizDesignTokens.spaceLg),

              // Troubleshooting & Hardware Compatibility Guide Card
              RawajGlassCard(
                module: RawajModule.settings,
                padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'دليل التوافق واستكشاف أعطال الميزان الإلكتروني (Troubleshooting & Logs)',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      const Text(
                        '• Windows Desktop: يدعم منافذ USB-Serial (FTDI / Prolific / CH340) ومنافذ RS232 المباشرة (COM1..COM12) بالإضافة إلى محولات الشبكة TCP/IP.',
                      ),
                      const Text(
                        '• Android Tablet & Phone: يدعم موازين الشبكة TCP/IP (Wi-Fi/Ethernet) وموازين Bluetooth SPP وباركود الموازين المضمن بالوزن EAN-13 (البادئة 20-29).',
                      ),
                      const Text(
                        '• مثال الحساب الدقيق (Minor Units Fixed-Point): صنف أرز بسعر 40.00 للكيلو × قراءة ميزان 2.450 كجم = 98.00 بالضبط دون أي خطأ تقريب عشري.',
                      ),
                      const Divider(height: BizDesignTokens.spaceLg),
                      ...scaleState.connectionLogs.take(6).map(
                            (log) => Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                log,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                    ],
                  ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
