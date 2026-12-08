import 'package:bizflow/core/error/failures.dart';

/// Server-side rule codes the hardened central backend returns.
///
/// These strings are part of the wire contract, so they are declared once here
/// instead of being spelled out at each call site.
abstract final class BackendRuleCodes {
  /// The backend recomputes every sale invoice from its own lines and rejects
  /// the operation when the header totals disagree by more than one minor unit
  /// per line.
  static const String saleTotalsMismatch = 'ERR_SALE_TOTALS_MISMATCH';

  /// The actor's permission set on the server no longer contains the permission
  /// the operation needs. This is a normal rejection: retrying cannot succeed
  /// until an administrator grants the permission again.
  static const String permissionRevoked = 'ERR_PERMISSION_REVOKED';

  /// Generic server-side denial used when the backend does not name the
  /// missing permission.
  static const String permissionDenied = 'ERR_PERMISSION_DENIED';

  /// Menu slugs are globally unique across companies, so a slug that is free
  /// locally can still be taken by another tenant.
  static const String menuSlugTaken = 'ERR_MENU_SLUG_TAKEN';

  /// The device row was revoked on the server; the device has to register again.
  static const String deviceRevoked = 'ERR_DEVICE_REVOKED';

  /// The invoice number the device generated is already used by another device
  /// on the server. The invoice data itself is fine.
  static const String duplicateInvoiceNumber = 'ERR_DUPLICATE_INVOICE_NUMBER';
}

/// Sync cadence limits.
///
/// The backend runs on a free managed Postgres plan whose compute budget is
/// consumed by every polling cycle, so the app must never poll the sync
/// endpoint more often than once every five minutes. Five minutes is both the
/// floor and the default: a caller that asks for anything faster is clamped up
/// instead of being trusted.
abstract final class SyncCadencePolicy {
  static const int minimumAutoSyncIntervalMinutes = 5;
  static const Duration minimumAutoSyncInterval =
      Duration(minutes: minimumAutoSyncIntervalMinutes);
  static const Duration defaultAutoSyncInterval = minimumAutoSyncInterval;

  /// Returns [requested] unchanged when it is at or above the floor, and the
  /// floor otherwise.
  static Duration clamp(Duration requested) {
    if (requested <= Duration.zero) return defaultAutoSyncInterval;
    return requested < minimumAutoSyncInterval
        ? minimumAutoSyncInterval
        : requested;
  }

  /// Convenience for settings screens that store the interval as minutes.
  static Duration fromMinutes(int? minutes) =>
      clamp(Duration(minutes: minutes ?? minimumAutoSyncIntervalMinutes));

  static bool isAllowed(Duration interval) => interval >= minimumAutoSyncInterval;

  static int toMinutes(Duration interval) => clamp(interval).inMinutes;
}

/// What the sync loop should do after a failure.
enum SyncFailureAction {
  /// Transient problem (network, server 5xx): reschedule with backoff.
  retryWithBackoff,

  /// The device credentials are no longer valid. Stop polling until the device
  /// registers again; do not burn retries in the meantime.
  pauseAuthRequired,

  /// The server rejected the actor's permissions. Stop polling and surface the
  /// rejection; the operations stay pending until the permission is restored.
  pausePermissionRevoked,

  /// The operation itself is invalid and will never succeed as sent.
  rejectPermanent,
}

/// Maps a [Failure] coming out of the remote API client onto a sync action.
///
/// Before this policy existed every push failure, including 401 and 403, was
/// turned into an exponential-backoff retry for the whole batch. A revoked
/// permission therefore produced an endless retry loop that also kept the
/// server awake around the clock.
abstract final class SyncFailurePolicy {
  static SyncFailureAction classify(Failure failure) {
    if (failure is AuthenticationFailure) {
      return SyncFailureAction.pauseAuthRequired;
    }
    if (failure is AuthorizationFailure) {
      return SyncFailureAction.pausePermissionRevoked;
    }
    if (failure.code == BackendRuleCodes.permissionRevoked ||
        failure.code == BackendRuleCodes.permissionDenied) {
      return SyncFailureAction.pausePermissionRevoked;
    }
    if (failure.code == BackendRuleCodes.deviceRevoked) {
      return SyncFailureAction.pauseAuthRequired;
    }
    if (failure.code == BackendRuleCodes.saleTotalsMismatch) {
      return SyncFailureAction.rejectPermanent;
    }
    if (failure.code == BackendRuleCodes.duplicateInvoiceNumber) {
      // A duplicate invoice number is never retried automatically: the number
      // has to be changed by a person, and the sale must stay visible.
      return SyncFailureAction.rejectPermanent;
    }
    if (failure is ValidationFailure) {
      return SyncFailureAction.rejectPermanent;
    }
    if (failure is TenantIsolationFailure ||
        failure is InsufficientStockFailure) {
      return SyncFailureAction.rejectPermanent;
    }
    return SyncFailureAction.retryWithBackoff;
  }

  /// True when the sync loop must stop instead of rescheduling a retry.
  static bool pausesSync(SyncFailureAction action) =>
      action == SyncFailureAction.pauseAuthRequired ||
      action == SyncFailureAction.pausePermissionRevoked;

  /// True when the queued operations must stay pending (not rejected, not
  /// rescheduled) so they can go out once the block is cleared.
  static bool keepsOperationsPending(SyncFailureAction action) =>
      pausesSync(action);

  /// True when only a person can clear the block (sign in again, or an
  /// administrator granting the permission back).
  static bool requiresUserAction(SyncFailureAction action) => pausesSync(action);

  static String userMessageAr(SyncFailureAction action) {
    switch (action) {
      case SyncFailureAction.pauseAuthRequired:
        return 'توقفت المزامنة مؤقتًا: بيانات اعتماد الجهاز لم تعد صالحة. '
            'أعد تسجيل الجهاز ثم شغّل المزامنة مرة أخرى.';
      case SyncFailureAction.pausePermissionRevoked:
        return 'توقفت المزامنة: الخادم رفض العملية لأن صلاحية هذا المستخدم '
            'لم تعد موجودة على الخادم. العملية محفوظة ولم تُحذف، وستُرفع بعد '
            'إعادة منح الصلاحية.';
      case SyncFailureAction.rejectPermanent:
        return 'رفض الخادم العملية نهائيًا لأن بياناتها لا تطابق قواعد التحقق.';
      case SyncFailureAction.retryWithBackoff:
        return 'تعذر الوصول للخادم المركزي، وسيُعاد المحاولة تلقائيًا.';
    }
  }
}

/// Balance fields the server owns or refuses to accept from a device.
///
/// The hardened backend creates customers and employees with a zero opening
/// balance and a zero advance balance, and derives payment status and remaining
/// amount for every sale itself. Local opening balances stay local, so they are
/// stripped from inbound payloads instead of overwriting the ledger the branch
/// has been keeping.
abstract final class SyncLocalOnlyBalanceFields {
  static const Set<String> keys = <String>{
    'opening_balance_minor',
    'current_balance_minor',
    'current_advance_balance_minor',
    'outstanding_advances_minor',
    'advance_balance_minor',
  };

  static bool isLocalOnly(String key) => keys.contains(key);

  /// Returns a copy of [payload] without the local-only balance fields.
  static Map<String, dynamic> strip(Map<String, dynamic> payload) {
    if (!payload.keys.any(keys.contains)) return payload;
    return <String, dynamic>{
      for (final entry in payload.entries)
        if (!keys.contains(entry.key)) entry.key: entry.value,
    };
  }

  /// Reads a local-only balance from an inbound payload, defaulting to [fallback]
  /// when the field is absent.
  static int readLocal(
    Map<String, dynamic> payload,
    String key, {
    int fallback = 0,
  }) {
    final raw = payload[key];
    if (raw is num) return raw.toInt();
    return fallback;
  }
}
