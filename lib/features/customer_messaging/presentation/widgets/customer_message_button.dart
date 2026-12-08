import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/features/customer_messaging/data/services/message_launcher.dart';
import 'package:bizflow/features/customer_messaging/domain/services/customer_messaging.dart';

/// A small send action that opens the customer's own WhatsApp or SMS app with
/// the message already written.
///
/// Nothing is sent by the app or by a server: the message is composed here, the
/// device app opens with it prefilled, and the user presses send there.
class CustomerMessageButton extends ConsumerWidget {
  const CustomerMessageButton({
    super.key,
    required this.resolvePhone,
    required this.template,
    required this.buildMessage,
    this.iconSize = 18,
  });

  /// Convenience for a screen that already holds the phone number.
  CustomerMessageButton.forPhone({
    super.key,
    required String? phone,
    required this.template,
    required this.buildMessage,
    this.iconSize = 18,
  }) : resolvePhone = (() async => phone);

  /// Resolved when the button is pressed, so a screen that only knows the
  /// customer id can look the number up at that moment.
  final Future<String?> Function() resolvePhone;
  final CustomerMessageTemplate template;

  /// Builds the default text when the button is pressed, so the latest totals
  /// are used rather than values captured when the row was built. The shop name
  /// is supplied by the sheet from the active company.
  final String Function(String shopName) buildMessage;

  final double iconSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      tooltip: template.labelAr,
      iconSize: iconSize,
      visualDensity: VisualDensity.compact,
      icon: const Icon(Icons.send_rounded),
      onPressed: () async {
        final phone = await resolvePhone();
        if (!context.mounted) return;
        await showCustomerMessageSheet(
          context,
          phone: phone,
          template: template,
          buildText: buildMessage,
        );
      },
    );
  }
}

Future<void> showCustomerMessageSheet(
  BuildContext context, {
  required String? phone,
  required CustomerMessageTemplate template,
  required String Function(String shopName) buildText,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _CustomerMessageSheet(
      phone: phone,
      template: template,
      buildText: buildText,
    ),
  );
}

class _CustomerMessageSheet extends ConsumerStatefulWidget {
  const _CustomerMessageSheet({
    required this.phone,
    required this.template,
    required this.buildText,
  });

  final String? phone;
  final CustomerMessageTemplate template;
  final String Function(String shopName) buildText;

  @override
  ConsumerState<_CustomerMessageSheet> createState() =>
      _CustomerMessageSheetState();
}

class _CustomerMessageSheetState extends ConsumerState<_CustomerMessageSheet> {
  late final TextEditingController _controller;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final shopName = ref.read(messagingShopNameProvider);
    _controller = TextEditingController(text: widget.buildText(shopName));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _open(CustomerMessageChannel channel) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final ok = await ref.read(messageLauncherProvider).open(
          channel,
          phone: widget.phone,
          text: _controller.text.trim(),
        );
    if (!mounted) return;
    navigator.pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'تم فتح ${channel.labelAr} والرسالة جاهزة للإرسال.'
              : 'تعذر فتح ${channel.labelAr}. تأكد من رقم الجوال ومن تثبيت التطبيق على الجهاز.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final normalized = CustomerMessaging.normalizePhone(widget.phone);
    final phoneValid = normalized != null;
    return Padding(
      padding: EdgeInsets.only(
        left: RawajSpacing.md,
        right: RawajSpacing.md,
        top: RawajSpacing.md,
        bottom: MediaQuery.of(context).viewInsets.bottom + RawajSpacing.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.template.labelAr,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: RawajSpacing.xxs),
          Text(
            phoneValid
                ? 'سيتم فتح التطبيق على الرقم: $normalized'
                : 'لا يوجد رقم جوال صالح لهذا العميل، فلا يمكن إرسال رسالة.',
            style: TextStyle(
              fontSize: 12,
              color: phoneValid ? RawajColors.silverBlue : RawajColors.danger,
            ),
          ),
          const SizedBox(height: RawajSpacing.sm),
          TextField(
            controller: _controller,
            minLines: 6,
            maxLines: 12,
            textAlignVertical: TextAlignVertical.top,
            decoration: const InputDecoration(
              labelText: 'نص الرسالة (قابل للتعديل قبل الإرسال)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: RawajSpacing.sm),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: phoneValid && !_busy
                      ? () => _open(CustomerMessageChannel.whatsapp)
                      : null,
                  icon: const Icon(Icons.chat_rounded, size: 18),
                  label: const Text('واتساب'),
                ),
              ),
              const SizedBox(width: RawajSpacing.sm),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: phoneValid && !_busy
                      ? () => _open(CustomerMessageChannel.sms)
                      : null,
                  icon: const Icon(Icons.sms_rounded, size: 18),
                  label: const Text('رسالة SMS'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
