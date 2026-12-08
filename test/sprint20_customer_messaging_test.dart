import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/features/customer_messaging/data/services/message_launcher.dart';
import 'package:bizflow/features/customer_messaging/domain/services/customer_messaging.dart';

void main() {
  group('CustomerMessaging.normalizePhone', () {
    test('a local Egyptian number becomes international', () {
      expect(CustomerMessaging.normalizePhone('01012345678'), '201012345678');
      expect(
        CustomerMessaging.normalizePhone('0101 234 5678'),
        '201012345678',
      );
      expect(
        CustomerMessaging.normalizePhone('010-1234-5678'),
        '201012345678',
      );
    });

    test('an international number keeps its digits', () {
      expect(
        CustomerMessaging.normalizePhone('+20 101 234 5678'),
        '201012345678',
      );
      expect(
        CustomerMessaging.normalizePhone('00201012345678'),
        '201012345678',
      );
      expect(CustomerMessaging.normalizePhone('+966501234567'), '966501234567');
    });

    test('a bare national number gets the country code', () {
      expect(CustomerMessaging.normalizePhone('1012345678'), '201012345678');
    });

    test('unusable input returns null', () {
      expect(CustomerMessaging.normalizePhone(null), isNull);
      expect(CustomerMessaging.normalizePhone(''), isNull);
      expect(CustomerMessaging.normalizePhone('abc'), isNull);
      expect(CustomerMessaging.normalizePhone('12345'), isNull);
      expect(CustomerMessaging.normalizePhone('1234567890123456789'), isNull);
    });
  });

  group('deep links', () {
    test('whatsapp link carries the encoded message', () {
      final uri = CustomerMessaging.whatsappUri(
        '01012345678',
        'فاتورة رقم A-1\nالإجمالي: 100.00',
      );
      expect(uri, isNotNull);
      expect(uri!.scheme, 'https');
      expect(uri.host, 'wa.me');
      expect(uri.path, '/201012345678');
      expect(uri.queryParameters['text'], contains('فاتورة رقم A-1'));
      expect(uri.toString(), contains('%0A'));
    });

    test('sms link carries the encoded body', () {
      final uri = CustomerMessaging.smsUri('01012345678', 'مرحباً');
      expect(uri, isNotNull);
      expect(uri!.toString(), startsWith('sms:201012345678?body='));
      expect(uri.toString(), contains(Uri.encodeComponent('مرحباً')));
    });

    test('an unusable number produces no link', () {
      expect(CustomerMessaging.whatsappUri(null, 'x'), isNull);
      expect(CustomerMessaging.smsUri('12', 'x'), isNull);
      expect(
        CustomerMessaging.uriFor(CustomerMessageChannel.whatsapp, '', 'x'),
        isNull,
      );
    });

    test('uriFor switches by channel', () {
      final wa = CustomerMessaging.uriFor(
        CustomerMessageChannel.whatsapp,
        '01012345678',
        'x',
      );
      final sms = CustomerMessaging.uriFor(
        CustomerMessageChannel.sms,
        '01012345678',
        'x',
      );
      expect(wa!.scheme, 'https');
      expect(sms!.scheme, 'sms');
    });
  });

  group('money formatting', () {
    test('formats minor units with grouping', () {
      expect(CustomerMessaging.formatMoney(123450), '1,234.50');
      expect(CustomerMessaging.formatMoney(5), '0.05');
      expect(CustomerMessaging.formatMoney(0), '0.00');
      expect(CustomerMessaging.formatMoney(100000000), '1,000,000.00');
      expect(CustomerMessaging.formatMoney(-2500), '-25.00');
    });

    test('appends the currency when given', () {
      expect(CustomerMessaging.formatMoney(1500, currency: 'EGP'), '15.00 EGP');
    });
  });

  group('templates', () {
    test('invoice message carries number, items, total and remaining', () {
      final text = CustomerMessaging.invoiceMessage(
        shopName: 'مخبز رواج',
        invoiceNumber: 'DEV1-000012',
        netTotalMinor: 25000,
        currency: 'EGP',
        remainingMinor: 10000,
        dueDateLabel: '2026-12-20',
        lines: const [
          CustomerMessageLine(
            name: 'شاي',
            quantity: 2,
            lineTotalMinor: 15000,
          ),
          CustomerMessageLine(
            name: 'سكر',
            quantity: 1.5,
            lineTotalMinor: 10000,
          ),
        ],
      );
      expect(text, contains('مخبز رواج'));
      expect(text, contains('DEV1-000012'));
      expect(text, contains('2 × شاي'));
      expect(text, contains('1.50 × سكر'));
      expect(text, contains('250.00 EGP'));
      expect(text, contains('المتبقي: 100.00 EGP'));
      expect(text, contains('2026-12-20'));
    });

    test('a fully paid invoice has no remaining line', () {
      final text = CustomerMessaging.invoiceMessage(
        shopName: 'متجر',
        invoiceNumber: 'A-1',
        netTotalMinor: 5000,
        lines: const [],
      );
      expect(text, isNot(contains('المتبقي')));
    });

    test('order status message names the order and the status', () {
      final text = CustomerMessaging.orderStatusMessage(
        shopName: 'كافيه رواج',
        orderNumber: 'EM-77',
        statusLabelAr: 'جاهز للاستلام',
        totalMinor: 9000,
        currency: 'EGP',
      );
      expect(text, contains('EM-77'));
      expect(text, contains('جاهز للاستلام'));
      expect(text, contains('90.00 EGP'));
    });

    test('payment reminder names the invoice and the amount', () {
      final text = CustomerMessaging.paymentReminderMessage(
        shopName: 'متجر',
        customerName: 'إيناس',
        invoiceNumber: 'A-9',
        remainingMinor: 45000,
        currency: 'EGP',
        dueDateLabel: '2026-12-31',
      );
      expect(text, contains('إيناس'));
      expect(text, contains('A-9'));
      expect(text, contains('450.00 EGP'));
      expect(text, contains('2026-12-31'));
    });

    test('balance reminder works from the customer record', () {
      final text = CustomerMessaging.balanceReminderMessage(
        shopName: 'متجر',
        customerName: 'إيناس',
        balanceMinor: 12000,
        currency: 'EGP',
      );
      expect(text, contains('120.00 EGP'));
      expect(text, contains('إيناس'));
    });
  });

  group('MessageLauncher', () {
    test('refuses an unusable number without calling the device', () async {
      var called = false;
      final launcher = MessageLauncher((uri) async {
        called = true;
        return true;
      });
      final ok = await launcher.open(
        CustomerMessageChannel.whatsapp,
        phone: '12',
        text: 'x',
      );
      expect(ok, isFalse);
      expect(called, isFalse);
    });

    test('passes the built link to the device launcher', () async {
      Uri? received;
      final launcher = MessageLauncher((uri) async {
        received = uri;
        return true;
      });
      final ok = await launcher.open(
        CustomerMessageChannel.sms,
        phone: '01012345678',
        text: 'مرحباً',
      );
      expect(ok, isTrue);
      expect(received.toString(), startsWith('sms:201012345678?body='));
    });

    test('a launcher exception is reported as a failure, not thrown', () async {
      final launcher = MessageLauncher((uri) async => throw StateError('boom'));
      final ok = await launcher.open(
        CustomerMessageChannel.whatsapp,
        phone: '01012345678',
        text: 'x',
      );
      expect(ok, isFalse);
    });
  });
}
