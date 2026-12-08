import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:bizflow/features/licensing/data/repositories/licensing_repository_impl.dart';
import 'package:bizflow/features/licensing/domain/entities/license_entities.dart';
import 'package:bizflow/features/licensing/domain/repositories/i_licensing_repository.dart';

final licensingRepositoryProvider = Provider<ILicensingRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return LicensingRepositoryImpl(db);
});

/// The licensing status of this install, exposed app-wide so other screens can
/// switch to read-only mode without re-querying.
final licenseStatusProvider = Provider<LicenseStatus>((ref) {
  final state = ref.watch(licensingControllerProvider).valueOrNull;
  if (state == null) return LicenseStatus.unactivated;
  return state.license.effectiveStatus(DateTime.now().millisecondsSinceEpoch);
});

class LicensingState {
  final LicenseStateEntity license;
  final List<LicenseDeviceEntity> devices;
  final String serverBaseUrl;
  final bool isBusy;
  final String? errorMessageAr;
  final String? successMessageAr;

  const LicensingState({
    required this.license,
    this.devices = const [],
    this.serverBaseUrl = '',
    this.isBusy = false,
    this.errorMessageAr,
    this.successMessageAr,
  });

  LicenseStatus get effectiveStatus =>
      license.effectiveStatus(DateTime.now().millisecondsSinceEpoch);

  int get daysLeft => license.daysLeft(DateTime.now().millisecondsSinceEpoch);

  String get shortFingerprint => license.deviceFingerprint.length <= 12
      ? license.deviceFingerprint
      : license.deviceFingerprint.substring(0, 12);

  LicensingState copyWith({
    LicenseStateEntity? license,
    List<LicenseDeviceEntity>? devices,
    String? serverBaseUrl,
    bool? isBusy,
    String? errorMessageAr,
    String? successMessageAr,
  }) {
    return LicensingState(
      license: license ?? this.license,
      devices: devices ?? this.devices,
      serverBaseUrl: serverBaseUrl ?? this.serverBaseUrl,
      isBusy: isBusy ?? this.isBusy,
      errorMessageAr: errorMessageAr,
      successMessageAr: successMessageAr,
    );
  }
}

final licensingControllerProvider =
    AsyncNotifierProvider<LicensingController, LicensingState>(
  LicensingController.new,
);

class LicensingController extends AsyncNotifier<LicensingState> {
  String _companyId = '';

  AccessContext get _accessContext {
    final user = ref.read(authControllerProvider).valueOrNull;
    return user?.toAccessContext() ?? const AccessContext.unauthenticated();
  }

  @override
  Future<LicensingState> build() async {
    final workspace = await ref.watch(companyControllerProvider.future);
    final user = ref.watch(authControllerProvider).valueOrNull;
    final company = workspace.activeCompany;
    if (company == null || user == null) {
      return const LicensingState(
        license: LicenseStateEntity(
          companyId: '',
          deviceFingerprint: '',
        ),
      );
    }
    _companyId = company.id;
    final repo = ref.watch(licensingRepositoryProvider);
    final ctx = user.toAccessContext();
    final stateRes = await repo.loadState(
      accessContext: ctx,
      companyId: _companyId,
    );
    final devicesRes = await repo.listDevices(
      accessContext: ctx,
      companyId: _companyId,
    );
    final license = stateRes.fold(
      (_) => LicenseStateEntity(companyId: _companyId, deviceFingerprint: ''),
      (s) => s,
    );
    return LicensingState(
      license: license,
      devices: devicesRes.fold((_) => const [], (d) => d),
      serverBaseUrl: await _readServerBaseUrl(),
      errorMessageAr: stateRes.fold<Failure?>((f) => f, (_) => null)?.messageAr,
    );
  }

  Future<String> _readServerBaseUrl() async {
    try {
      final db = ref.read(appDatabaseProvider);
      final rows = await db
          .customSelect(
            'SELECT server_base_url FROM registered_devices WHERE company_id = ? LIMIT 1;',
            variables: [Variable.withString(_companyId)],
          )
          .get();
      if (rows.isEmpty) return '';
      return rows.first.read<String?>('server_base_url') ?? '';
    } catch (_) {
      return '';
    }
  }

  void setServerBaseUrl(String url) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(current.copyWith(serverBaseUrl: url));
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  Future<bool> activate({
    required String licenseKey,
    required String deviceName,
    int seats = 1,
  }) async {
    final current = state.valueOrNull;
    if (current == null) return false;
    state = AsyncData(current.copyWith(isBusy: true));
    final result = await ref.read(licensingRepositoryProvider).activate(
          accessContext: _accessContext,
          companyId: _companyId,
          licenseKey: licenseKey,
          deviceName: deviceName,
          serverBaseUrl: current.serverBaseUrl,
          seats: seats,
        );
    return _finish(result, 'تم تفعيل الترخيص على هذا الجهاز.');
  }

  Future<bool> checkIn() async {
    final current = state.valueOrNull;
    if (current == null) return false;
    state = AsyncData(current.copyWith(isBusy: true));
    final result = await ref.read(licensingRepositoryProvider).checkIn(
          accessContext: _accessContext,
          companyId: _companyId,
          serverBaseUrl: current.serverBaseUrl,
        );
    return _finish(result, 'تم التحقق من الترخيص.');
  }

  Future<bool> revokeDevice(String fingerprint) async {
    final current = state.valueOrNull;
    if (current == null) return false;
    final result = await ref.read(licensingRepositoryProvider).revokeDevice(
          accessContext: _accessContext,
          companyId: _companyId,
          deviceFingerprint: fingerprint,
          serverBaseUrl: current.serverBaseUrl,
        );
    return _finish(result, 'تم إلغاء تفعيل الجهاز.');
  }

  bool _finish(Either<Failure, Object?> result, String successAr) {
    final current = state.valueOrNull;
    if (current == null) return false;
    return result.fold(
      (failure) {
        state = AsyncData(
          current.copyWith(
            isBusy: false,
            errorMessageAr: failure.messageAr,
          ),
        );
        return false;
      },
      (_) {
        state = AsyncData(
          current.copyWith(
            isBusy: false,
            successMessageAr: successAr,
            errorMessageAr: null,
          ),
        );
        refresh();
        return true;
      },
    );
  }
}
