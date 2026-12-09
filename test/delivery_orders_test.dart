import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/database/app_database.dart';
import 'package:rawaj/core/security/permission_guard.dart';
import 'package:rawaj/features/delivery_orders/data/repositories/delivery_orders_repository_impl.dart';
import 'package:rawaj/features/delivery_orders/data/services/delivery_receipt_document_service.dart';
import 'package:rawaj/features/delivery_orders/data/services/simple_pdf_writer.dart';
import 'package:rawaj/features/delivery_orders/domain/entities/delivery_order_entities.dart';
import 'package:rawaj/features/delivery_orders/domain/services/delivery_order_calculator.dart';
import 'package:rawaj/features/delivery_orders/domain/services/delivery_receipt_layout.dart';
import 'package:rawaj/features/pos_and_sales/data/services/i_receipt_transport.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/printer_settings_entity.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/i_receipt_printer_service.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/receipt_bitmap.dart';

/// Records the bytes that would have gone to the printer.
class _RecordingTransport implements IReceiptTransport {
  final List<Uint8List> sent = <Uint8List>[];

  @override
  bool get isSupported => true;

  @override
  String get unsupportedReasonAr => '';

  @override
  Future<List<String>> listInstalledPrinters() async =>
      const <String>['Rongta RP350'];

  @override
  Future<void> sendRawBytes({
    required String printerName,
    required Uint8List bytes,
    String documentName = 'RAWAJ Receipt',
  }) async {
    sent.add(bytes);
  }
}

bool _containsRaster(Uint8List bytes) {
  for (var i = 0; i + 2 < bytes.length; i++) {
    if (bytes[i] == 0x1D && bytes[i + 1] == 0x76 && bytes[i + 2] == 0x30) {
      return true;
    }
  }
  return false;
}

const _ownerContext = AccessContext(
  actorUserId: 'user-owner',
  actorCompanyId: 'co-1',
  roleCode: RoleCodes.owner,
  isActorActive: true,
  grantedPermissions: <String>{},
  permittedBranchIds: <String>{'br-1'},
);

const _cashierContext = AccessContext(
  actorUserId: 'user-cashier',
  actorCompanyId: 'co-1',
  roleCode: RoleCodes.cashier,
  isActorActive: true,
  grantedPermissions: <String>{},
  permittedBranchIds: <String>{'br-1'},
);

DeliveryOrderEntity _sampleOrder({
  DeliveryOrderStatus status = DeliveryOrderStatus.created,
  String? trackingNumber,
  String? shippingCompanyId,
}) {
  return DeliveryOrderEntity(
    id: 'ord-1',
    companyId: 'co-1',
    branchId: 'br-1',
    orderNumber: 'DO-HQ-000001',
    orderDateEpochMs: DateTime(2026, 12, 8, 21, 30).millisecondsSinceEpoch,
    customerName: 'منى سعيد',
    customerPhone: '01012345678',
    deliveryAddress: 'شارع التحرير 12، القاهرة',
    lines: const <DeliveryOrderLineEntity>[
      DeliveryOrderLineEntity(
        id: 'line-1',
        orderId: 'ord-1',
        productName: 'بن أخضر خام',
        unitPriceMinor: 4200,
        quantityScaled: 15000,
        lineTotalMinor: 6300,
      ),
      DeliveryOrderLineEntity(
        id: 'line-2',
        orderId: 'ord-1',
        productName: 'أرز بسمتي',
        unitPriceMinor: 850,
        quantityScaled: 20000,
        lineTotalMinor: 1700,
      ),
    ],
    subtotalMinor: 8000,
    shippingMinor: 500,
    totalMinor: 8500,
    status: status,
    shippingCompanyId: shippingCompanyId,
    trackingNumber: trackingNumber,
  );
}

const _company = ShippingCompanyEntity(
  id: 'ship-1',
  companyId: 'co-1',
  nameAr: 'بوسطه',
  phone: '19999',
  trackingPrefix: 'BS-',
);

Future<AppDatabase> _seededDatabase() async {
  final db = AppDatabase.forTesting();
  await db.initializeDatabase();
  final now = DateTime.now().millisecondsSinceEpoch;
  await db.customStatement(
    '''
    INSERT INTO companies (id, code, name_ar, created_at, updated_at)
    VALUES ('co-1', 'RAW', 'رَواج', ?, ?);
    ''',
    [now, now],
  );
  await db.customStatement(
    '''
    INSERT INTO branches (
      id, company_id, code, name_ar, invoice_prefix, created_at, updated_at
    ) VALUES ('br-1', 'co-1', 'HQ', 'الفرع الرئيسي', 'HQ', ?, ?);
    ''',
    [now, now],
  );
  return db;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeliveryOrderCalculator totals', () {
    test('a line total is quantity x price, rounded half-up', () {
      expect(
        DeliveryOrderCalculator.lineTotalMinor(
          unitPriceMinor: 4200,
          quantityScaled: 15000,
        ),
        6300,
      );
      // 12.50 x 2.5 kg = 31.25 exactly.
      expect(
        DeliveryOrderCalculator.lineTotalMinor(
          unitPriceMinor: 1250,
          quantityScaled: 25000,
        ),
        3125,
      );
      // 0.05 x 1.5 = 0.075, which rounds to 0.08 rather than being dropped.
      expect(
        DeliveryOrderCalculator.lineTotalMinor(
          unitPriceMinor: 5,
          quantityScaled: 15000,
        ),
        8,
      );
      expect(
        DeliveryOrderCalculator.lineTotalMinor(
          unitPriceMinor: 0,
          quantityScaled: 10000,
        ),
        0,
      );
    });

    test('the total is always subtotal plus shipping', () {
      final subtotal = DeliveryOrderCalculator.subtotalMinorOf(
        _sampleOrder().lines,
      );
      expect(subtotal, 8000);
      expect(
        DeliveryOrderCalculator.totalMinor(
          subtotalMinor: subtotal,
          shippingMinor: 500,
        ),
        8500,
      );
      expect(_sampleOrder().totalMinor, 8500);
    });

    test('money and quantity formatting are stable', () {
      expect(DeliveryOrderCalculator.formatMoney(8500), '85.00');
      expect(DeliveryOrderCalculator.formatMoney(5), '0.05');
      expect(DeliveryOrderCalculator.formatQuantity(25000), '2.50');
      expect(DeliveryOrderCalculator.formatQuantity(30000), '3');
      expect(DeliveryOrderCalculator.parseMoney('12,5'), 1250);
      expect(DeliveryOrderCalculator.parseQuantity('2.5'), 25000);
      expect(DeliveryOrderCalculator.parseMoney('abc'), isNull);
    });

    test('an incomplete order is refused with an Arabic reason', () {
      expect(
        DeliveryOrderCalculator.validate(
          customerName: '',
          customerPhone: '0101',
          deliveryAddress: 'شارع',
          lines: _sampleOrder().lines,
          shippingMinor: 0,
        ),
        'اسم العميل مطلوب.',
      );
      expect(
        DeliveryOrderCalculator.validate(
          customerName: 'منى',
          customerPhone: '',
          deliveryAddress: 'شارع',
          lines: _sampleOrder().lines,
          shippingMinor: 0,
        ),
        contains('رقم هاتف العميل'),
      );
      expect(
        DeliveryOrderCalculator.validate(
          customerName: 'منى',
          customerPhone: '0101',
          deliveryAddress: 'شارع',
          lines: const <DeliveryOrderLineEntity>[],
          shippingMinor: 0,
        ),
        contains('صنفاً واحداً'),
      );
      expect(
        DeliveryOrderCalculator.validate(
          customerName: 'منى',
          customerPhone: '0101',
          deliveryAddress: 'شارع',
          lines: _sampleOrder().lines,
          shippingMinor: -1,
        ),
        contains('الشحن'),
      );
    });
  });

  group('DeliveryOrderCalculator status transitions', () {
    test('new can be handed over, delivered or cancelled', () {
      expect(
        DeliveryOrderCalculator.canTransition(
          DeliveryOrderStatus.created,
          DeliveryOrderStatus.handedToShipper,
        ),
        isTrue,
      );
      expect(
        DeliveryOrderCalculator.canTransition(
          DeliveryOrderStatus.created,
          DeliveryOrderStatus.delivered,
        ),
        isTrue,
      );
      expect(
        DeliveryOrderCalculator.canTransition(
          DeliveryOrderStatus.created,
          DeliveryOrderStatus.cancelled,
        ),
        isTrue,
      );
      expect(
        DeliveryOrderCalculator.canTransition(
          DeliveryOrderStatus.created,
          DeliveryOrderStatus.returned,
        ),
        isFalse,
      );
    });

    test('a handed-over order can be delivered, returned or cancelled', () {
      expect(
        DeliveryOrderCalculator.canTransition(
          DeliveryOrderStatus.handedToShipper,
          DeliveryOrderStatus.delivered,
        ),
        isTrue,
      );
      expect(
        DeliveryOrderCalculator.canTransition(
          DeliveryOrderStatus.handedToShipper,
          DeliveryOrderStatus.returned,
        ),
        isTrue,
      );
      expect(
        DeliveryOrderCalculator.canTransition(
          DeliveryOrderStatus.handedToShipper,
          DeliveryOrderStatus.created,
        ),
        isFalse,
      );
    });

    test('closed orders cannot move again', () {
      for (final from in <DeliveryOrderStatus>[
        DeliveryOrderStatus.returned,
        DeliveryOrderStatus.cancelled,
      ]) {
        for (final to in DeliveryOrderStatus.values) {
          expect(
            DeliveryOrderCalculator.canTransition(from, to),
            isFalse,
            reason: '$from -> $to must be refused',
          );
        }
      }
      expect(
        DeliveryOrderCalculator.canTransition(
          DeliveryOrderStatus.delivered,
          DeliveryOrderStatus.cancelled,
        ),
        isFalse,
      );
      expect(
        DeliveryOrderCalculator.canTransition(
          DeliveryOrderStatus.delivered,
          DeliveryOrderStatus.returned,
        ),
        isTrue,
      );
    });

    test('a refused move carries an Arabic explanation', () {
      expect(
        DeliveryOrderCalculator.transitionErrorAr(
          DeliveryOrderStatus.cancelled,
          DeliveryOrderStatus.delivered,
        ),
        contains('ملغي'),
      );
      expect(
        DeliveryOrderCalculator.transitionErrorAr(
          DeliveryOrderStatus.delivered,
          DeliveryOrderStatus.cancelled,
        ),
        contains('مرتجع'),
      );
      expect(
        DeliveryOrderCalculator.transitionErrorAr(
          DeliveryOrderStatus.created,
          DeliveryOrderStatus.created,
        ),
        contains('بالفعل'),
      );
    });
  });

  group('Schema v18 migration', () {
    test('the schema version is 18 and the tables exist on a fresh database',
        () async {
      expect(AppConstants.schemaVersion, 18);
      final db = AppDatabase.forTesting();
      await db.initializeDatabase();
      expect(db.schemaVersion, 18);
      final rows = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'table';")
          .get();
      final names = rows.map((row) => row.read<String>('name')).toSet();
      expect(names, contains('shipping_companies'));
      expect(names, contains('delivery_orders'));
      expect(names, contains('delivery_order_lines'));
      await db.close();
    });

    test('opening a version-17 database adds the tables and keeps every row',
        () async {
      final directory = await Directory.systemTemp.createTemp('rawaj_v18');
      final path = p.join(directory.path, 'app.sqlite');
      try {
        // A database from before this module existed: the tables are absent and
        // the stored schema version is 17.
        final first = AppDatabase.openFileAt(path);
        await first.initializeDatabase();
        final now = DateTime.now().millisecondsSinceEpoch;
        await first.customStatement(
          '''
          INSERT INTO companies (id, code, name_ar, created_at, updated_at)
          VALUES ('co-1', 'RAW', 'رَواج', ?, ?);
          ''',
          [now, now],
        );
        for (final table in <String>[
          'delivery_order_lines',
          'delivery_orders',
          'shipping_companies',
        ]) {
          await first.customStatement('DROP TABLE IF EXISTS $table;');
        }
        await first.customStatement('PRAGMA user_version = 17;');
        await first.close();

        final upgraded = AppDatabase.openFileAt(path);
        await upgraded.initializeDatabase();
        final rows = await upgraded
            .customSelect("SELECT name FROM sqlite_master WHERE type = 'table';")
            .get();
        final names = rows.map((row) => row.read<String>('name')).toSet();
        expect(names, contains('shipping_companies'));
        expect(names, contains('delivery_orders'));
        expect(names, contains('delivery_order_lines'));

        final companies = await upgraded
            .customSelect("SELECT name_ar FROM companies WHERE id = 'co-1';")
            .get();
        expect(companies.length, 1, reason: 'the migration must not lose rows');
        expect(companies.first.read<String>('name_ar'), 'رَواج');
        await upgraded.close();
      } finally {
        await directory.delete(recursive: true);
      }
    });
  });

  group('Delivery orders repository', () {
    late AppDatabase db;
    late DeliveryOrdersRepositoryImpl repository;

    setUp(() async {
      db = await _seededDatabase();
      repository = DeliveryOrdersRepositoryImpl(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('creating an order stores subtotal, shipping and total that add up',
        () async {
      final result = await repository.createOrder(
        accessContext: _ownerContext,
        companyId: 'co-1',
        branchId: 'br-1',
        customerName: 'منى سعيد',
        customerPhone: '01012345678',
        deliveryAddress: 'شارع التحرير 12',
        shippingMinor: 500,
        lines: const <DeliveryOrderLineDraft>[
          DeliveryOrderLineDraft(
            productName: 'بن أخضر خام',
            unitPriceMinor: 4200,
            quantityScaled: 15000,
          ),
          DeliveryOrderLineDraft(
            productName: 'أرز بسمتي',
            unitPriceMinor: 850,
            quantityScaled: 20000,
          ),
        ],
      );
      final order = result.getOrElse((failure) => throw StateError(failure.messageAr));
      expect(order.orderNumber, 'DO-HQ-000001');
      expect(order.lines.length, 2);
      expect(order.subtotalMinor, 8000);
      expect(order.shippingMinor, 500);
      expect(order.totalMinor, 8500);
      expect(
        order.totalMinor,
        order.subtotalMinor + order.shippingMinor,
        reason: 'total = subtotal + shipping, always',
      );
      expect(order.status, DeliveryOrderStatus.created);
      expect(order.paymentMethod, DeliveryPaymentMethod.cashOnDelivery);
      expect(order.cashOnDeliveryMinor, 8500);
    });

    test('order numbers come from the branch counter and never repeat',
        () async {
      Future<String> create() async {
        final result = await repository.createOrder(
          accessContext: _ownerContext,
          companyId: 'co-1',
          branchId: 'br-1',
          customerName: 'عميل',
          customerPhone: '0100',
          deliveryAddress: 'عنوان',
          lines: const <DeliveryOrderLineDraft>[
            DeliveryOrderLineDraft(
              productName: 'صنف',
              unitPriceMinor: 1000,
            ),
          ],
        );
        return result.getOrElse(
          (failure) => throw StateError(failure.messageAr),
        ).orderNumber;
      }

      expect(await create(), 'DO-HQ-000001');
      expect(await create(), 'DO-HQ-000002');
      expect(await create(), 'DO-HQ-000003');
    });

    test('handing an order to a company moves it and keeps the tracking number',
        () async {
      final saved = await repository.saveShippingCompany(
        accessContext: _ownerContext,
        companyId: 'co-1',
        nameAr: 'بوسطه',
        trackingPrefix: 'BS-',
      );
      final company = saved.getOrElse(
        (failure) => throw StateError(failure.messageAr),
      );
      final created = await repository.createOrder(
        accessContext: _ownerContext,
        companyId: 'co-1',
        branchId: 'br-1',
        customerName: 'منى',
        customerPhone: '0100',
        deliveryAddress: 'عنوان',
        shippingMinor: 500,
        lines: const <DeliveryOrderLineDraft>[
          DeliveryOrderLineDraft(productName: 'صنف', unitPriceMinor: 1000),
        ],
      );
      final order = created.getOrElse(
        (failure) => throw StateError(failure.messageAr),
      );
      final assigned = await repository.assignToShippingCompany(
        accessContext: _ownerContext,
        companyId: 'co-1',
        orderId: order.id,
        shippingCompanyId: company.id,
        trackingNumber: 'AWB-9911',
      );
      final handed = assigned.getOrElse(
        (failure) => throw StateError(failure.messageAr),
      );
      expect(handed.status, DeliveryOrderStatus.handedToShipper);
      expect(handed.trackingNumber, 'AWB-9911');
      expect(handed.shippingCompanyId, company.id);
      expect(handed.shippingCompanyName, 'بوسطه');
      expect(handed.handedOverAtEpochMs, isNotNull);
      expect(handed.totalMinor, handed.subtotalMinor + handed.shippingMinor);
    });

    test('a cancelled order cannot be delivered afterwards', () async {
      final created = await repository.createOrder(
        accessContext: _ownerContext,
        companyId: 'co-1',
        branchId: 'br-1',
        customerName: 'منى',
        customerPhone: '0100',
        deliveryAddress: 'عنوان',
        lines: const <DeliveryOrderLineDraft>[
          DeliveryOrderLineDraft(productName: 'صنف', unitPriceMinor: 1000),
        ],
      );
      final order = created.getOrElse(
        (failure) => throw StateError(failure.messageAr),
      );
      final cancelled = await repository.changeStatus(
        accessContext: _ownerContext,
        companyId: 'co-1',
        orderId: order.id,
        status: DeliveryOrderStatus.cancelled,
      );
      expect(cancelled.isRight(), isTrue);
      final refused = await repository.changeStatus(
        accessContext: _ownerContext,
        companyId: 'co-1',
        orderId: order.id,
        status: DeliveryOrderStatus.delivered,
      );
      expect(refused.isLeft(), isTrue);
      refused.fold(
        (failure) => expect(failure.messageAr, contains('ملغي')),
        (_) => fail('the transition should have been refused'),
      );
    });

    test('the daily manifest counts only that day and that company', () async {
      final savedCompany = await repository.saveShippingCompany(
        accessContext: _ownerContext,
        companyId: 'co-1',
        nameAr: 'أرامكس',
      );
      final company = savedCompany.getOrElse(
        (failure) => throw StateError(failure.messageAr),
      );
      final created = await repository.createOrder(
        accessContext: _ownerContext,
        companyId: 'co-1',
        branchId: 'br-1',
        customerName: 'منى',
        customerPhone: '0100',
        deliveryAddress: 'عنوان',
        shippingMinor: 500,
        lines: const <DeliveryOrderLineDraft>[
          DeliveryOrderLineDraft(productName: 'صنف', unitPriceMinor: 1000),
        ],
      );
      final order = created.getOrElse(
        (failure) => throw StateError(failure.messageAr),
      );
      await repository.assignToShippingCompany(
        accessContext: _ownerContext,
        companyId: 'co-1',
        orderId: order.id,
        shippingCompanyId: company.id,
        trackingNumber: 'X-1',
      );
      final manifestResult = await repository.dailyManifest(
        accessContext: _ownerContext,
        companyId: 'co-1',
        shippingCompanyId: company.id,
        dayEpochMs: DateTime.now().millisecondsSinceEpoch,
      );
      final manifest = manifestResult.getOrElse(
        (failure) => throw StateError(failure.messageAr),
      );
      expect(manifest.ordersCount, 1);
      expect(manifest.cashOnDeliveryTotalMinor, 1500);
      expect(manifest.shippingTotalMinor, 500);

      final yesterday = await repository.dailyManifest(
        accessContext: _ownerContext,
        companyId: 'co-1',
        shippingCompanyId: company.id,
        dayEpochMs: DateTime.now()
            .subtract(const Duration(days: 1))
            .millisecondsSinceEpoch,
      );
      expect(
        yesterday.getOrElse((f) => throw StateError(f.messageAr)).ordersCount,
        0,
      );
    });

    test('a cashier without pos.operate cannot create an order', () async {
      final result = await repository.createOrder(
        accessContext: _cashierContext,
        companyId: 'co-1',
        branchId: 'br-1',
        customerName: 'منى',
        customerPhone: '0100',
        deliveryAddress: 'عنوان',
        lines: const <DeliveryOrderLineDraft>[
          DeliveryOrderLineDraft(productName: 'صنف', unitPriceMinor: 1000),
        ],
      );
      expect(result.isLeft(), isTrue);
    });

    test('a shipping company name cannot be used twice in one company',
        () async {
      final first = await repository.saveShippingCompany(
        accessContext: _ownerContext,
        companyId: 'co-1',
        nameAr: 'بوسطه',
      );
      expect(first.isRight(), isTrue);
      final second = await repository.saveShippingCompany(
        accessContext: _ownerContext,
        companyId: 'co-1',
        nameAr: 'بوسطه',
      );
      expect(second.isLeft(), isTrue);
    });
  });

  group('The receipt: one layout, three outputs', () {
    const settings = PrinterSettingsEntity(printerName: 'Rongta RP350');

    test('the layout carries every field the shipping company needs', () {
      final layout = DeliveryReceiptLayoutBuilder.handoverReceipt(
        order: _sampleOrder(
          status: DeliveryOrderStatus.handedToShipper,
          shippingCompanyId: 'ship-1',
          trackingNumber: 'AWB-9911',
        ),
        shippingCompany: _company,
        shopNameAr: 'محل رَواج',
        shopPhone: '0225551234',
      );
      final text = layout.toPlainText(width: settings.paperSize.charactersPerLine);
      expect(text, contains('محل رَواج'));
      expect(text, contains('0225551234'));
      expect(text, contains('DO-HQ-000001'));
      expect(text, contains('2026-12-08'));
      expect(text, contains('منى سعيد'));
      expect(text, contains('01012345678'));
      expect(text, contains('شارع التحرير 12'));
      expect(text, contains('بن أخضر خام'));
      expect(text, contains('1.50 × 42.00 = 63.00'));
      expect(text, contains('إجمالي المنتجات: 80.00'));
      expect(text, contains('الشحن: 5.00'));
      expect(text, contains('الإجمالي: 85.00'));
      expect(text, contains('المطلوب تحصيله عند الاستلام: 85.00'));
      expect(text, contains('بوسطه'));
      expect(text, contains('BS-AWB-9911'));
    });

    test('the label carries the customer, the carrier and the cash amount', () {
      final layout = DeliveryReceiptLayoutBuilder.shippingLabel(
        order: _sampleOrder(
          status: DeliveryOrderStatus.handedToShipper,
          shippingCompanyId: 'ship-1',
          trackingNumber: 'AWB-9911',
        ),
        shippingCompany: _company,
        shopNameAr: 'محل رَواج',
      );
      final text = layout.toPlainText();
      expect(text, contains('بوليصة شحن'));
      expect(text, contains('DO-HQ-000001'));
      expect(text, contains('منى سعيد'));
      expect(text, contains('01012345678'));
      expect(text, contains('بوسطه'));
      expect(text, contains('المطلوب تحصيله: 85.00'));
    });

    test('the printed bytes, the text file and the PDF come from one layout',
        () async {
      final layout = DeliveryReceiptLayoutBuilder.handoverReceipt(
        order: _sampleOrder(
          status: DeliveryOrderStatus.handedToShipper,
          shippingCompanyId: 'ship-1',
          trackingNumber: 'AWB-9911',
        ),
        shippingCompany: _company,
        shopNameAr: 'محل رَواج',
      );
      final transport = _RecordingTransport();
      final printer = LocalThermalReceiptPrinterService(
        transport: transport,
        settingsLoader: () async => settings,
      );

      // 1. the thermal printer
      final printed = await printer.printLayout(
        layout: layout,
        documentName: 'RAWAJ DO-HQ-000001',
        settingsOverride: settings,
      );
      expect(printed.isRight(), isTrue);
      expect(transport.sent.length, 1);
      expect(_containsRaster(transport.sent.first), isTrue);

      // 2. the plain text
      final documents = DeliveryReceiptDocumentService();
      final text = documents.renderText(layout: layout, settings: settings);
      expect(text, contains('المطلوب تحصيله عند الاستلام: 85.00'));

      // 3. the PDF
      final pdf = await documents.renderPdf(layout: layout, settings: settings);
      expect(String.fromCharCodes(pdf.sublist(0, 8)), '%PDF-1.4');
      expect(String.fromCharCodes(pdf.sublist(pdf.length - 6)), '%%EOF\n');
      final body = String.fromCharCodes(pdf);
      expect(body, contains('/Subtype /Image'));
      expect(body, contains('/Width ${settings.printableDots}'));
    });

    test('saving writes a PDF and a text file she can forward', () async {
      final directory = await Directory.systemTemp.createTemp('rawaj_receipt');
      try {
        final documents = DeliveryReceiptDocumentService(
          documentsDirectoryProvider: () async => directory,
        );
        final layout = DeliveryReceiptLayoutBuilder.handoverReceipt(
          order: _sampleOrder(
            status: DeliveryOrderStatus.handedToShipper,
            shippingCompanyId: 'ship-1',
            trackingNumber: 'AWB-9911',
          ),
          shippingCompany: _company,
          shopNameAr: 'محل رَواج',
        );
        final result = await documents.saveReceipt(
          layout: layout,
          documentName: 'DO-HQ-000001',
          settings: settings,
        );
        final saved = result.getOrElse(
          (failure) => throw StateError(failure.messageAr),
        );
        expect(File(saved.pdfPath).existsSync(), isTrue);
        expect(File(saved.textPath).existsSync(), isTrue);
        expect(saved.pdfPath, endsWith('DO-HQ-000001.pdf'));
        expect(saved.textPath, endsWith('DO-HQ-000001.txt'));

        final text = File(saved.textPath).readAsStringSync();
        expect(text, contains('DO-HQ-000001'));
        expect(text, contains('المطلوب تحصيله عند الاستلام: 85.00'));

        final pdf = File(saved.pdfPath).readAsBytesSync();
        expect(String.fromCharCodes(pdf.sublist(0, 8)), '%PDF-1.4');
      } finally {
        await directory.delete(recursive: true);
      }
    });

    test('the PDF writer keeps the page size and the image dimensions', () {
      final bitmap = MonochromeBitmap.blank(widthDots: 576, heightDots: 400);
      final pdf = SimplePdfWriter.fromMonochromeBitmap(bitmap: bitmap);
      final body = String.fromCharCodes(pdf);
      expect(body, contains('/MediaBox [0 0 204.3 141.87]'));
      expect(body, contains('/Width 576 /Height 400'));
      expect(body, contains('startxref'));
      expect(body.trimRight(), endsWith('%%EOF'));
    });

    test('a prepaid order asks the carrier to collect nothing', () {
      final prepaid = _sampleOrder(
        status: DeliveryOrderStatus.handedToShipper,
        shippingCompanyId: 'ship-1',
        trackingNumber: 'AWB-9911',
      ).copyWith(paymentMethod: DeliveryPaymentMethod.prepaid);
      final layout = DeliveryReceiptLayoutBuilder.handoverReceipt(
        order: prepaid,
        shippingCompany: _company,
        shopNameAr: 'محل رَواج',
      );
      final text = layout.toPlainText();
      expect(text, contains('مدفوع مقدماً'));
      expect(text, isNot(contains('المطلوب تحصيله عند الاستلام')));
      expect(prepaid.cashOnDeliveryMinor, 0);
    });

    test('the daily manifest totals the cash for the whole batch', () {
      final order = _sampleOrder(
        status: DeliveryOrderStatus.handedToShipper,
        shippingCompanyId: 'ship-1',
        trackingNumber: 'AWB-9911',
      );
      final manifest = DeliveryManifestEntity(
        shippingCompanyId: _company.id,
        shippingCompanyName: _company.nameAr,
        dayStartEpochMs: DateTime(2026, 12, 8).millisecondsSinceEpoch,
        orders: <DeliveryOrderEntity>[order, order],
      );
      expect(manifest.ordersCount, 2);
      expect(manifest.cashOnDeliveryTotalMinor, 17000);
      final layout = DeliveryReceiptLayoutBuilder.dailyManifest(
        manifest: manifest,
        shopNameAr: 'محل رَواج',
      );
      final text = layout.toPlainText();
      expect(text, contains('بوسطه'));
      expect(text, contains('عدد الطلبات: 2'));
      expect(text, contains('إجمالي التحصيل عند الاستلام: 170.00'));
    });
  });
}
