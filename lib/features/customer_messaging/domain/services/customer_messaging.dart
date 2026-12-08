/// Customer messaging over the device's own apps.
///
/// There is no messaging provider account behind this feature, so nothing is
/// sent from a server. The app builds the message text and hands a deep link to
/// the device: `https://wa.me/<number>?text=...` for WhatsApp and
/// `sms:<number>?body=...` for SMS. The user sees the message in their own app
/// and presses send there, which is also why no delivery status is recorded.
library;

/// Which app the message is opened in.
enum CustomerMessageChannel {
  whatsapp('WHATSAPP', 'واتساب'),
  sms('SMS', 'رسالة SMS');

  const CustomerMessageChannel(this.code, this.labelAr);

  final String code;
  final String labelAr;
}

/// The three message shapes the app offers.
enum CustomerMessageTemplate {
  invoice('INVOICE', 'إرسال الفاتورة'),
  orderStatus('ORDER_STATUS', 'تحديث حالة الطلب'),
  paymentReminder('PAYMENT_REMINDER', 'تذكير بالسداد');

  const CustomerMessageTemplate(this.code, this.labelAr);

  final String code;
  final String labelAr;
}

abstract final class CustomerMessaging {
  /// Default country calling code used when the stored number is local.
  static const String defaultCountryCode = '20';

  /// Shortest usable national number (Egyptian mobiles are 10 digits).
  static const int minimumNationalDigits = 8;

  /// Strips spaces, dashes, brackets and a leading `+` or `00`, and expands a
  /// local Egyptian number to its international form so `wa.me` accepts it.
  ///
  /// Returns null when the result cannot be a phone number, so the caller can
  /// tell the user instead of opening an app with a broken link.
  static String? normalizePhone(
    String? raw, {
    String countryCode = defaultCountryCode,
  }) {
    if (raw == null) return null;
    var digits = raw.replaceAll(RegExp(r'[^0-9+]'), '');
    if (digits.isEmpty) return null;

    if (digits.startsWith('+')) {
      digits = digits.substring(1);
    } else if (digits.startsWith('00')) {
      digits = digits.substring(2);
    }

    // A local number written with the trunk zero, e.g. 01012345678.
    if (digits.startsWith('0')) {
      digits = countryCode + digits.substring(1);
    } else if (digits.length == 10 && digits.startsWith('1')) {
      // An Egyptian mobile written without the trunk zero: 1xxxxxxxxx.
      digits = countryCode + digits;
    } else if (digits.length == minimumNationalDigits &&
        !digits.startsWith(countryCode)) {
      // A bare national number of the minimum length.
      digits = countryCode + digits;
    }

    if (digits.length < minimumNationalDigits) return null;
    if (digits.length > 15) return null; // E.164 maximum.
    return digits;
  }

  /// WhatsApp deep link with the text prefilled.
  static Uri? whatsappUri(String? phone, String text) {
    final digits = normalizePhone(phone);
    if (digits == null) return null;
    return Uri.parse('https://wa.me/$digits?text=${Uri.encodeComponent(text)}');
  }

  /// SMS deep link with the body prefilled. `body` is read by Android and iOS.
  static Uri? smsUri(String? phone, String text) {
    final digits = normalizePhone(phone);
    if (digits == null) return null;
    return Uri.parse('sms:$digits?body=${Uri.encodeComponent(text)}');
  }

  static Uri? uriFor(
    CustomerMessageChannel channel,
    String? phone,
    String text,
  ) {
    switch (channel) {
      case CustomerMessageChannel.whatsapp:
        return whatsappUri(phone, text);
      case CustomerMessageChannel.sms:
        return smsUri(phone, text);
    }
  }

  /// `1234.50` from `123450`.
  static String formatMoney(int minor, {String? currency}) {
    final negative = minor < 0;
    final absolute = negative ? -minor : minor;
    final whole = (absolute ~/ 100).toString();
    final cents = (absolute % 100).toString().padLeft(2, '0');
    final grouped = StringBuffer();
    for (var i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) grouped.write(',');
      grouped.write(whole[i]);
    }
    final amount = '${negative ? '-' : ''}$grouped.$cents';
    return currency == null || currency.isEmpty ? amount : '$amount $currency';
  }

  /// Invoice message: number, items with quantities and line totals, total, and
  /// what is still owed when the invoice is not fully paid.
  static String invoiceMessage({
    required String shopName,
    required String invoiceNumber,
    required int netTotalMinor,
    required List<CustomerMessageLine> lines,
    String currency = '',
    int remainingMinor = 0,
    String? dueDateLabel,
  }) {
    final buffer = StringBuffer()
      ..writeln('فاتورة من $shopName')
      ..writeln('رقم الفاتورة: $invoiceNumber');
    if (lines.isNotEmpty) {
      buffer.writeln('الأصناف:');
      for (final line in lines) {
        buffer.writeln(
          '- ${line.describe()} = ${formatMoney(line.lineTotalMinor, currency: currency)}',
        );
      }
    }
    buffer.writeln('الإجمالي: ${formatMoney(netTotalMinor, currency: currency)}');
    if (remainingMinor > 0) {
      buffer.writeln(
        'المتبقي: ${formatMoney(remainingMinor, currency: currency)}',
      );
      if (dueDateLabel != null && dueDateLabel.isNotEmpty) {
        buffer.writeln('تاريخ الاستحقاق: $dueDateLabel');
      }
    }
    buffer.write('شكراً لتعاملكم معنا.');
    return buffer.toString();
  }

  static String orderStatusMessage({
    required String shopName,
    required String orderNumber,
    required String statusLabelAr,
    required int totalMinor,
    String currency = '',
  }) {
    return 'تحديث طلب $orderNumber من $shopName\n'
        'الحالة الحالية: $statusLabelAr\n'
        'الإجمالي: ${formatMoney(totalMinor, currency: currency)}\n'
        'شكراً لتعاملكم معنا.';
  }

  /// Reminder built from the customer record, where there is no single invoice
  /// in front of the user, only an outstanding balance.
  static String balanceReminderMessage({
    required String shopName,
    required String customerName,
    required int balanceMinor,
    String currency = '',
  }) {
    return 'تذكير ودّي من $shopName\n'
        'الأستاذ/ة $customerName،\n'
        'الرصيد المستحق على حسابكم: ${formatMoney(balanceMinor, currency: currency)}\n'
        'شكراً لتعاونكم.';
  }

  static String paymentReminderMessage({
    required String shopName,
    required String customerName,
    required String invoiceNumber,
    required int remainingMinor,
    String currency = '',
    String? dueDateLabel,
  }) {
    final buffer = StringBuffer()
      ..writeln('تذكير ودّي من $shopName')
      ..writeln('الأستاذ/ة $customerName،')
      ..writeln(
        'المتبقي على الفاتورة $invoiceNumber: ${formatMoney(remainingMinor, currency: currency)}',
      );
    if (dueDateLabel != null && dueDateLabel.isNotEmpty) {
      buffer.writeln('تاريخ الاستحقاق: $dueDateLabel');
    }
    buffer.write('شكراً لتعاونكم.');
    return buffer.toString();
  }
}

/// One line of an invoice inside a message.
class CustomerMessageLine {
  final String name;
  final double quantity;
  final int lineTotalMinor;

  const CustomerMessageLine({
    required this.name,
    required this.quantity,
    required this.lineTotalMinor,
  });

  String describe() {
    final qty = quantity % 1 == 0
        ? quantity.toStringAsFixed(0)
        : quantity.toStringAsFixed(2);
    return '$qty × $name';
  }
}
