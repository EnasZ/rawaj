import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/licensing/domain/entities/license_entities.dart';

/// Domain contract for license activation and device binding.
///
/// The license is verified against the owner's own backend. When the device is
/// offline the app keeps working inside a bounded grace window
/// ([LicenseStateEntity.graceDays]); after that the app drops to read-only.
abstract interface class ILicensingRepository {
  Future<Either<Failure, LicenseStateEntity>> loadState({
    required AccessContext accessContext,
    required String companyId,
  });

  /// Activates this machine. When [serverBaseUrl] is empty the activation is
  /// recorded locally as self-hosted, which keeps single-machine installs
  /// usable without a server; the state is then flagged `serverVerified: false`.
  Future<Either<Failure, LicenseStateEntity>> activate({
    required AccessContext accessContext,
    required String companyId,
    required String licenseKey,
    required String deviceName,
    String? serverBaseUrl,
    int seats = 1,
  });

  /// Asks the server whether this device may keep running, and refreshes the
  /// seat count and the device list. A network failure does not throw: it
  /// returns the current local state with `lastError` set, so the grace window
  /// keeps being evaluated against the last successful check-in.
  Future<Either<Failure, LicenseStateEntity>> checkIn({
    required AccessContext accessContext,
    required String companyId,
    String? serverBaseUrl,
  });

  Future<Either<Failure, List<LicenseDeviceEntity>>> listDevices({
    required AccessContext accessContext,
    required String companyId,
  });

  Future<Either<Failure, Unit>> revokeDevice({
    required AccessContext accessContext,
    required String companyId,
    required String deviceFingerprint,
    String? serverBaseUrl,
    String? reason,
  });
}
