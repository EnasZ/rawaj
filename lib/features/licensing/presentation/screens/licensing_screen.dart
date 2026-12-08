import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/localization/app_localizations.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_state_views.dart';
import 'package:bizflow/core/widgets/biz_text_field.dart';
import 'package:bizflow/features/licensing/domain/entities/license_entities.dart';
import 'package:bizflow/features/licensing/presentation/controllers/licensing_controller.dart';

/// الترخيص والأجهزة — activation, seat count and the activated device list.
class LicensingScreen extends ConsumerWidget {
  const LicensingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = BizStrings.of(context);
    final isAr = strings.isAr;
    final stateAsync = ref.watch(licensingControllerProvider);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          RawajAppBar(
            title: isAr ? 'الترخيص والأجهزة' : 'License & Devices',
            icon: Icons.verified_user_rounded,
          ),
          Expanded(
            child: stateAsync.when(
              loading: () => const BizLoadingView(),
              error: (err, _) => BizErrorView(
                message: isAr ? 'تعذر تحميل حالة الترخيص.' : 'Failed to load.',
                onRetry: () =>
                    ref.read(licensingControllerProvider.notifier).refresh(),
              ),
              data: (state) => _LicensingBody(state: state, isAr: isAr),
            ),
          ),
        ],
      ),
    );
  }
}

class _LicensingBody extends ConsumerStatefulWidget {
  final LicensingState state;
  final bool isAr;

  const _LicensingBody({required this.state, required this.isAr});

  @override
  ConsumerState<_LicensingBody> createState() => _LicensingBodyState();
}

class _LicensingBodyState extends ConsumerState<_LicensingBody> {
  late final TextEditingController _keyCtrl;
  late final TextEditingController _deviceNameCtrl;
  late final TextEditingController _serverCtrl;

  @override
  void initState() {
    super.initState();
    _keyCtrl = TextEditingController(text: widget.state.license.licenseKey ?? '');
    _deviceNameCtrl = TextEditingController(
      text: widget.state.license.deviceName ?? '',
    );
    _serverCtrl = TextEditingController(text: widget.state.serverBaseUrl);
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
    _deviceNameCtrl.dispose();
    _serverCtrl.dispose();
    super.dispose();
  }

  Color _statusColor(LicenseStatus status) {
    switch (status) {
      case LicenseStatus.active:
        return RawajColors.success;
      case LicenseStatus.grace:
        return RawajColors.warning;
      case LicenseStatus.expired:
      case LicenseStatus.revoked:
        return RawajColors.danger;
      case LicenseStatus.unactivated:
        return RawajColors.silverBlue;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final isAr = widget.isAr;
    final status = state.effectiveStatus;
    final controller = ref.read(licensingControllerProvider.notifier);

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
                    Icon(
                      Icons.verified_user_rounded,
                      color: _statusColor(status),
                    ),
                    const SizedBox(width: RawajSpacing.xs),
                    Text(
                      status.labelAr(),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Spacer(),
                    RawajStatusBadge(
                      label: state.license.serverVerified
                          ? (isAr ? 'موثّق من السيرفر' : 'Server verified')
                          : (isAr ? 'محلي' : 'Local only'),
                      color: state.license.serverVerified
                          ? RawajColors.success
                          : RawajColors.warning,
                    ),
                  ],
                ),
                const SizedBox(height: RawajSpacing.xs),
                Text(
                  isAr
                      ? 'بصمة الجهاز: ${state.shortFingerprint}…  •  المقاعد: ${state.license.seatsUsed}/${state.license.seatsTotal}'
                      : 'Device ${state.shortFingerprint}…  •  seats ${state.license.seatsUsed}/${state.license.seatsTotal}',
                  style: const TextStyle(fontSize: 12),
                ),
                if (state.license.activatedAt != null)
                  Text(
                    isAr
                        ? 'آخر تحقق: ${_fmt(state.license.lastCheckInAt ?? state.license.activatedAt!)} — باقي ${state.daysLeft} يوم قبل الإيقاف'
                        : 'Last check-in ${_fmt(state.license.lastCheckInAt ?? state.license.activatedAt!)} — ${state.daysLeft} day(s) left',
                    style: const TextStyle(fontSize: 12),
                  ),
                if (status == LicenseStatus.grace ||
                    status == LicenseStatus.expired)
                  Padding(
                    padding: const EdgeInsets.only(top: RawajSpacing.xs),
                    child: Text(
                      status == LicenseStatus.expired
                          ? (isAr
                              ? 'انتهت فترة السماح. التطبيق في وضع القراءة فقط لحد ما يتصل بالسيرفر.'
                              : 'Grace period ended. The app is read-only until it reaches the server.')
                          : (isAr
                              ? 'التطبيق أوفلاين من فترة. وصّلي النت قبل ما فترة السماح تخلص.'
                              : 'Offline for a while. Reconnect before the grace window closes.'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: status == LicenseStatus.expired
                            ? RawajColors.danger
                            : RawajColors.warning,
                      ),
                    ),
                  ),
                if (state.license.lastError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: RawajSpacing.xs),
                    child: Text(
                      state.license.lastError!,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: RawajColors.warning,
                      ),
                    ),
                  ),
                const SizedBox(height: RawajSpacing.sm),
                Wrap(
                  spacing: RawajSpacing.xs,
                  children: [
                    RawajSecondaryButton(
                      label: isAr ? 'تحقق الآن' : 'Check in now',
                      icon: Icons.sync_rounded,
                      isLoading: state.isBusy,
                      onPressed: controller.checkIn,
                    ),
                    RawajSecondaryButton(
                      label: isAr ? 'تحديث' : 'Refresh',
                      icon: Icons.refresh_rounded,
                      onPressed: controller.refresh,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: RawajSpacing.md),
          RawajGlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isAr ? 'تفعيل هذا الجهاز' : 'Activate this device',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: RawajSpacing.xs),
                Text(
                  isAr
                      ? 'لو عندك سيرفر ترخيص، اكتبي رابطه هنا وهيتحقق من المقاعد ويسجّل الجهاز. لو مفيش سيرفر، التفعيل بيتسجل محلياً على الجهاز ده بس.'
                      : 'With a licensing server the seats and the device registry are enforced server-side. Without one the activation is recorded locally.',
                  style: const TextStyle(fontSize: 11.5),
                ),
                const SizedBox(height: RawajSpacing.sm),
                BizTextField(
                  controller: _keyCtrl,
                  label: isAr ? 'كود الترخيص' : 'License key',
                  prefixIcon: Icons.key_rounded,
                ),
                const SizedBox(height: RawajSpacing.sm),
                BizTextField(
                  controller: _deviceNameCtrl,
                  label: isAr ? 'اسم الجهاز (مثلاً: كاشير الفرع الرئيسي)' : 'Device name',
                  prefixIcon: Icons.computer_rounded,
                ),
                const SizedBox(height: RawajSpacing.sm),
                BizTextField(
                  controller: _serverCtrl,
                  label: isAr
                      ? 'رابط سيرفر الترخيص (اختياري)'
                      : 'Licensing server URL (optional)',
                  hintText: 'https://sync.example.com',
                  prefixIcon: Icons.dns_rounded,
                  onChanged: controller.setServerBaseUrl,
                ),
                const SizedBox(height: RawajSpacing.md),
                RawajPrimaryButton(
                  label: isAr ? 'تفعيل' : 'Activate',
                  icon: Icons.verified_rounded,
                  isLoading: state.isBusy,
                  onPressed: () async {
                    await controller.activate(
                      licenseKey: _keyCtrl.text,
                      deviceName: _deviceNameCtrl.text.trim().isEmpty
                          ? 'جهاز غير مسمى'
                          : _deviceNameCtrl.text.trim(),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: RawajSpacing.md),
          RawajGlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isAr ? 'الأجهزة المفعّلة' : 'Activated devices',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: RawajSpacing.xs),
                if (state.devices.isEmpty)
                  Text(
                    isAr
                        ? 'مفيش أجهزة مسجلة بعد.'
                        : 'No devices registered yet.',
                    style: const TextStyle(fontSize: 12),
                  )
                else
                  for (final device in state.devices)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Icon(
                            device.isActive
                                ? Icons.desktop_windows_rounded
                                : Icons.block_rounded,
                            size: 17,
                            color: device.isActive
                                ? RawajColors.success
                                : RawajColors.danger,
                          ),
                          const SizedBox(width: RawajSpacing.xs),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  device.deviceName.isEmpty
                                      ? device.deviceFingerprint
                                          .substring(
                                            0,
                                            device.deviceFingerprint.length > 12
                                                ? 12
                                                : device.deviceFingerprint
                                                    .length,
                                          )
                                      : device.deviceName,
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                                Text(
                                  '${device.platform} • ${device.lastSeenAt == null ? (isAr ? "لم يتصل بعد" : "never seen") : _fmt(device.lastSeenAt!)}',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          if (device.isActive &&
                              device.deviceFingerprint !=
                                  state.license.deviceFingerprint)
                            TextButton.icon(
                              onPressed: () =>
                                  controller.revokeDevice(device.deviceFingerprint),
                              icon: const Icon(Icons.block_rounded, size: 16),
                              label: Text(isAr ? 'إلغاء' : 'Revoke'),
                            ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _fmt(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
}
