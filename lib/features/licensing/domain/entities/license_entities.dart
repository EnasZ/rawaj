import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Variable;

import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/utils/id_generator.dart';

/// License / device binding status as the app sees it.
enum LicenseStatus {
  unactivated('UNACTIVATED'),
  active('ACTIVE'),
  grace('GRACE'),
  expired('EXPIRED'),
  revoked('REVOKED');

  final String code;
  const LicenseStatus(this.code);

  static LicenseStatus fromCode(String code) {
    return LicenseStatus.values.firstWhere(
      (s) => s.code == code,
      orElse: () => LicenseStatus.unactivated,
    );
  }

  String labelAr() {
    switch (this) {
      case LicenseStatus.unactivated:
        return 'غير مفعّل';
      case LicenseStatus.active:
        return 'مفعّل';
      case LicenseStatus.grace:
        return 'فترة سماح';
      case LicenseStatus.expired:
        return 'منتهي';
      case LicenseStatus.revoked:
        return 'ملغي من السيرفر';
    }
  }

  /// Revoked and expired licenses put the app into read-only mode. A revoked
  /// device keeps working offline until its grace window closes, which is the
  /// documented trade-off of an offline-first POS.
  bool get isReadOnly =>
      this == LicenseStatus.expired || this == LicenseStatus.revoked;
}

class LicenseDeviceEntity {
  final String deviceFingerprint;
  final String deviceName;
  final String platform;
  final String appVersion;
  final String status;
  final int? lastSeenAt;
  final int? activatedAt;
  final int? revokedAt;
  final String? revocationReason;

  const LicenseDeviceEntity({
    required this.deviceFingerprint,
    required this.deviceName,
    required this.platform,
    required this.appVersion,
    required this.status,
    this.lastSeenAt,
    this.activatedAt,
    this.revokedAt,
    this.revocationReason,
  });

  bool get isActive => status == 'ACTIVE';
}

class LicenseStateEntity {
  final String companyId;
  final String? licenseKey;
  final String deviceFingerprint;
  final String? deviceName;
  final String? devicePlatform;
  final LicenseStatus storedStatus;
  final int seatsTotal;
  final int seatsUsed;
  final int? activatedAt;
  final int? lastCheckInAt;
  final int graceDays;
  final String? lastError;
  final bool serverVerified;

  const LicenseStateEntity({
    required this.companyId,
    this.licenseKey,
    required this.deviceFingerprint,
    this.deviceName,
    this.devicePlatform,
    this.storedStatus = LicenseStatus.unactivated,
    this.seatsTotal = 1,
    this.seatsUsed = 0,
    this.activatedAt,
    this.lastCheckInAt,
    this.graceDays = 7,
    this.lastError,
    this.serverVerified = false,
  });

  /// The status that actually governs the app right now, computed from the
  /// last successful check-in and the grace window.
  LicenseStatus effectiveStatus(int nowMs) {
    if (storedStatus == LicenseStatus.unactivated) {
      return LicenseStatus.unactivated;
    }
    if (storedStatus == LicenseStatus.revoked) return LicenseStatus.revoked;
    final last = lastCheckInAt ?? activatedAt;
    if (last == null) return storedStatus;
    final graceMs = graceDays * 24 * 60 * 60 * 1000;
    final elapsed = nowMs - last;
    if (elapsed <= 0) return LicenseStatus.active;
    if (elapsed >= graceMs) return LicenseStatus.expired;
    if (elapsed >= graceMs ~/ 2) return LicenseStatus.grace;
    return LicenseStatus.active;
  }

  /// Whole days left before the offline grace window closes.
  int daysLeft(int nowMs) {
    final last = lastCheckInAt ?? activatedAt;
    if (last == null) return graceDays;
    final graceMs = graceDays * 24 * 60 * 60 * 1000;
    final remaining = graceMs - (nowMs - last);
    if (remaining <= 0) return 0;
    return (remaining / (24 * 60 * 60 * 1000)).ceil();
  }
}

/// Builds a stable machine fingerprint.
///
/// What it uses, in order of stability:
/// 1. Windows `MachineGuid` from the registry — survives app reinstalls and
///    updates, and is the closest thing to a hardware id without a driver.
/// 2. OS name, version, hostname and processor identifier.
/// 3. A random install id persisted in `app_settings`, so the fingerprint stays
///    stable on platforms where 1 and 2 are weak (Android, Linux) and changes
///    when the app data is wiped.
///
/// A MAC address is deliberately not used on its own: it changes with VPNs,
/// docking stations and Wi-Fi adapters.
abstract final class DeviceFingerprintService {
  static const String _installIdKey = 'license_install_id';

  static Future<String> compute(AppDatabase db) async {
    final parts = <String>[
      Platform.operatingSystem,
      Platform.operatingSystemVersion,
      Platform.localHostname,
    ];
    final processor = Platform.environment['PROCESSOR_IDENTIFIER'];
    if (processor != null && processor.isNotEmpty) parts.add(processor);
    final computerName = Platform.environment['COMPUTERNAME'];
    if (computerName != null && computerName.isNotEmpty) {
      parts.add(computerName);
    }

    if (Platform.isWindows) {
      try {
        final result = await Process.run(
          'reg',
          [
            'query',
            r'HKLM\SOFTWARE\Microsoft\Cryptography',
            '/v',
            'MachineGuid',
          ],
        ).timeout(const Duration(seconds: 3));
        if (result.exitCode == 0) {
          final output = result.stdout.toString();
          final match = RegExp(
            r'MachineGuid\s+REG_SZ\s+([0-9a-fA-F\-]+)',
          ).firstMatch(output);
          if (match != null) parts.add(match.group(1)!);
        }
      } catch (_) {
        // Registry unavailable: fall through to the remaining factors.
      }
    }

    parts.add(await _installId(db));
    return sha256.convert(utf8.encode(parts.join('|'))).toString();
  }

  static Future<String> _installId(AppDatabase db) async {
    final rows = await db.customSelect(
      'SELECT value FROM app_settings WHERE key = ? LIMIT 1;',
      variables: [Variable.withString(_installIdKey)],
    ).get();
    if (rows.isNotEmpty) return rows.first.read<String>('value');
    final generated = IdGenerator.newUuidV7();
    await db.customStatement(
      'INSERT INTO app_settings (key, value, updated_at) VALUES (?, ?, ?);',
      [_installIdKey, generated, DateTime.now().millisecondsSinceEpoch],
    );
    return generated;
  }
}
