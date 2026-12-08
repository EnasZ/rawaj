import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:bizflow/features/customer_messaging/domain/services/customer_messaging.dart';

/// Opens a deep link in the device's own app.
typedef ExternalUriLauncher = Future<bool> Function(Uri uri);

Future<bool> _launchExternally(Uri uri) {
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Turns a channel, a phone number and a message into an app launch.
///
/// The launcher is injected so the widget can be tested without a device, and
/// so a future platform can swap the mechanism without touching the screens.
class MessageLauncher {
  final ExternalUriLauncher _launch;

  const MessageLauncher(this._launch);

  /// Returns false when the phone number cannot be used or the app refused to
  /// open the link, so the caller can tell the user instead of failing quietly.
  Future<bool> open(
    CustomerMessageChannel channel, {
    required String? phone,
    required String text,
  }) async {
    final uri = CustomerMessaging.uriFor(channel, phone, text);
    if (uri == null) return false;
    try {
      return await _launch(uri);
    } catch (_) {
      return false;
    }
  }

  static Uri? previewUri(
    CustomerMessageChannel channel,
    String? phone,
    String text,
  ) =>
      CustomerMessaging.uriFor(channel, phone, text);
}

final messageLauncherProvider = Provider<MessageLauncher>(
  (ref) => const MessageLauncher(_launchExternally),
);

/// The shop name printed at the top of every message: the active company's
/// Arabic name, with a neutral fallback so a message is never sent unsigned.
final messagingShopNameProvider = Provider<String>((ref) {
  final workspace = ref.watch(companyControllerProvider).valueOrNull;
  final name = workspace?.activeCompany?.nameAr.trim();
  return (name == null || name.isEmpty) ? 'متجرنا' : name;
});
