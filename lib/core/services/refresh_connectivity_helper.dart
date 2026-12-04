import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum RefreshConnectivityStatus {
  onlineSynced,
  onlineLocalOnly,
  offlineLocalOnly,
}

class RefreshOutcome {
  final bool localReloadSucceeded;
  final RefreshConnectivityStatus connectivityStatus;
  final String messageAr;
  final String? errorDetail;

  const RefreshOutcome({
    required this.localReloadSucceeded,
    required this.connectivityStatus,
    required this.messageAr,
    this.errorDetail,
  });

  bool get isOffline =>
      connectivityStatus == RefreshConnectivityStatus.offlineLocalOnly;
}

/// Checks real network & optional registered sync-endpoint reachability
/// so UI refresh buttons never falsely report remote sync success when offline.
class RefreshConnectivityHelper {
  RefreshConnectivityHelper({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 2),
                receiveTimeout: const Duration(seconds: 2),
              ),
            );

  final Dio _dio;

  Future<bool> hasInternetAccess() async {
    if (kIsWeb) {
      return true;
    }
    try {
      final result = await InternetAddress.lookup('dns.google')
          .timeout(const Duration(seconds: 2));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } on SocketException catch (_) {
      return false;
    } on TimeoutException catch (_) {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<RefreshConnectivityStatus> probeConnectivity({
    String? remoteSyncServerUrl,
  }) async {
    final online = await hasInternetAccess();
    if (!online) {
      return RefreshConnectivityStatus.offlineLocalOnly;
    }

    final trimmedUrl = remoteSyncServerUrl?.trim() ?? '';
    if (trimmedUrl.isNotEmpty) {
      try {
        final uri = Uri.parse(trimmedUrl);
        if (uri.hasScheme && uri.host.isNotEmpty) {
          final resp = await _dio.getUri(
            uri.resolve('/health'),
            options: Options(validateStatus: (status) => status != null),
          );
          if ((resp.statusCode ?? 500) < 500) {
            return RefreshConnectivityStatus.onlineSynced;
          }
        }
      } catch (_) {
        // Sync server unreachable while local internet may still be up
      }
    }

    return RefreshConnectivityStatus.onlineLocalOnly;
  }

  /// Runs [localReload] against SQLite/repositories and inspects real network status
  /// so the caller displays accurate online vs offline feedback.
  Future<RefreshOutcome> runCheckedRefresh({
    required Future<void> Function() localReload,
    String? remoteSyncServerUrl,
    String localSuccessAr = 'تم تحديث البيانات المحلية بنجاح.',
    String offlineSuccessAr =
        'وضع عدم الاتصال: تم تحديث البيانات من قاعدة البيانات المحلية فقط.',
    String syncedSuccessAr =
        'تم تحديث البيانات المحلية والتحقق من اتصال الخادم بنجاح.',
  }) async {
    try {
      await localReload();
      final status = await probeConnectivity(
        remoteSyncServerUrl: remoteSyncServerUrl,
      );
      switch (status) {
        case RefreshConnectivityStatus.offlineLocalOnly:
          return RefreshOutcome(
            localReloadSucceeded: true,
            connectivityStatus: status,
            messageAr: offlineSuccessAr,
          );
        case RefreshConnectivityStatus.onlineSynced:
          return RefreshOutcome(
            localReloadSucceeded: true,
            connectivityStatus: status,
            messageAr: syncedSuccessAr,
          );
        case RefreshConnectivityStatus.onlineLocalOnly:
          return RefreshOutcome(
            localReloadSucceeded: true,
            connectivityStatus: status,
            messageAr: localSuccessAr,
          );
      }
    } catch (e) {
      return RefreshOutcome(
        localReloadSucceeded: false,
        connectivityStatus: RefreshConnectivityStatus.offlineLocalOnly,
        messageAr: 'تعذر تحديث البيانات: $e',
        errorDetail: e.toString(),
      );
    }
  }
}

final refreshConnectivityHelperProvider =
    Provider<RefreshConnectivityHelper>((ref) {
  return RefreshConnectivityHelper();
});
