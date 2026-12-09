import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:rawaj/core/database/app_database.dart';
import 'package:rawaj/core/error/failures.dart';
import 'package:rawaj/features/pos_and_sales/data/repositories/printer_settings_repository_impl.dart';
import 'package:rawaj/features/pos_and_sales/data/services/i_receipt_transport.dart';
import 'package:rawaj/features/pos_and_sales/data/services/logo_bitmap_converter.dart';
import 'package:rawaj/features/pos_and_sales/data/services/receipt_bitmap_renderer.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/pos_entities.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/printer_settings_entity.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/esc_pos_command_builder.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/i_receipt_printer_service.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/receipt_layout.dart';

// Test-only helper, not reachable through the package URI.
// ignore: always_use_package_imports
import '../helpers/receipt_test_data.dart';

/// Records what would have been written to the printer.
class FakeReceiptTransport implements IReceiptTransport {
  FakeReceiptTransport({this.printers = const <String>['Rongta RP350']});

  final List<String> printers;
  final List<Uint8List> sent = <Uint8List>[];
  final List<String> sentTo = <String>[];

  /// When set, [sendRawBytes] throws it instead of recording the job.
  Object? failWith;

  @override
  bool get isSupported => true;

  @override
  String get unsupportedReasonAr => '';

  @override
  Future<List<String>> listInstalledPrinters() async => printers;

  @override
  Future<void> sendRawBytes({
    required String printerName,
    required Uint8List bytes,
    String documentName = 'RAWAJ Receipt',
  }) async {
    final failure = failWith;
    if (failure != null) throw failure;
    sent.add(bytes);
    sentTo.add(printerName);
  }
}

bool containsRaster(Uint8List bytes) {
  for (var i = 0; i + 2 < bytes.length; i++) {
    if (bytes[i] == 0x1D && bytes[i + 1] == 0x76 && bytes[i + 2] == 0x30) {
      return true;
    }
  }
  return false;
}

bool containsDrawerKick(Uint8List bytes) {
  for (var i = 0; i + 4 < bytes.length; i++) {
    if (bytes[i] == 0x1B &&
        bytes[i + 1] == 0x70 &&
        bytes[i + 2] == 0x00 &&
        bytes[i + 3] == 0x19 &&
        bytes[i + 4] == 0xFA) {
      return true;
    }
  }
  return false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Shop logo conversion', () {
    test('a wide logo is shrunk to the paper width and reduced to dots', () {
      final image = img.Image(width: 1000, height: 200);
      img.fill(image, color: img.ColorRgb8(255, 255, 255));
      img.fillRect(
        image,
        x1: 100,
        y1: 50,
        x2: 500,
        y2: 150,
        color: img.ColorRgb8(0, 0, 0),
      );

      final bitmap = const LogoBitmapConverter().fromBytes(
        img.encodePng(image),
        maxWidthDots: 576,
      );

      expect(bitmap, isNotNull);
      expect(bitmap!.widthDots, 576);
      expect(bitmap.isBlank, isFalse);
    });

    test('a fully transparent logo prints nothing', () {
      final image = img.Image(width: 200, height: 100, numChannels: 4);
      final bitmap = const LogoBitmapConverter().fromImage(
        image,
        maxWidthDots: 576,
      );
      expect(bitmap, isNotNull);
      expect(bitmap!.isBlank, isTrue);
    });

    test('a missing file is reported as no logo instead of throwing', () {
      final bitmap = const LogoBitmapConverter().fromFile(
        'C:/does/not/exist/logo.png',
        maxWidthDots: 576,
      );
      expect(bitmap, isNull);
    });
  });

  group('Receipt raster rendering', () {
    test('renders at the exact paper width with ink on both paper sizes', () async {
      const renderer = ReceiptBitmapRenderer();
      final layout = buildReceiptLayout(
        invoice: sampleInvoice(),
        companyNameAr: 'محل رواج',
        taxNumber: '123-456-789',
        footerNoteAr: 'شكراً لزيارتكم',
      );

      for (final size in ReceiptPaperSize.values) {
        final bitmap = await renderer.render(
          layout: layout,
          settings: PrinterSettingsEntity(paperSize: size),
        );
        expect(bitmap.widthDots, size.dotsPerLine, reason: 'paper ${size.code}');
        expect(bitmap.heightDots, greaterThan(100));
        expect(bitmap.isBlank, isFalse);
      }
    });

    test('the drawn bitmap survives the ESC/POS raster split', () async {
      const renderer = ReceiptBitmapRenderer();
      final layout = buildReceiptLayout(
        invoice: sampleInvoice(),
        companyNameAr: 'محل رواج',
      );
      final bitmap = await renderer.render(
        layout: layout,
        settings: const PrinterSettingsEntity(),
      );
      final bands = bitmap.splitIntoBands();
      expect(bands.length, greaterThan(1));
      final totalRows = bands.fold<int>(0, (sum, band) => sum + band.heightDots);
      expect(totalRows, bitmap.heightDots);
    });
  });

  group('Receipt printing pipeline', () {
    LocalThermalReceiptPrinterService serviceFor(
      FakeReceiptTransport transport,
      PrinterSettingsEntity settings,
    ) {
      return LocalThermalReceiptPrinterService(
        transport: transport,
        settingsLoader: () async => settings,
      );
    }

    test('image mode sends ESC/POS with a raster to the chosen queue', () async {
      final transport = FakeReceiptTransport();
      final service = serviceFor(
        transport,
        const PrinterSettingsEntity(printerName: 'Rongta RP350'),
      );

      final result = await service.printReceipt(
        invoice: sampleInvoice(),
        companyNameAr: 'محل رواج',
        taxNumber: '123-456-789',
      );

      expect(result.isRight(), isTrue);
      final document = result.getRight().toNullable()!;
      expect(document.sentToPrinter, isTrue);
      expect(transport.sent, hasLength(1));
      expect(transport.sentTo.single, 'Rongta RP350');
      expect(transport.sent.single.sublist(0, 2), <int>[0x1B, 0x40]);
      expect(containsRaster(transport.sent.single), isTrue);
    });

    test('a cash sale kicks the drawer after the receipt', () async {
      final transport = FakeReceiptTransport();
      final service = serviceFor(
        transport,
        const PrinterSettingsEntity(printerName: 'Rongta RP350'),
      );

      await service.printReceipt(
        invoice: sampleInvoice(),
        companyNameAr: 'محل رواج',
        paymentMode: PosPaymentMode.cash,
      );

      expect(transport.sent, hasLength(2));
      expect(
        transport.sent.last,
        EscPosCommandBuilder.cashDrawerKickCommand,
      );
      expect(containsDrawerKick(transport.sent.first), isFalse);
    });

    test('a credit sale does not kick the drawer', () async {
      final transport = FakeReceiptTransport();
      final service = serviceFor(
        transport,
        const PrinterSettingsEntity(printerName: 'Rongta RP350'),
      );

      await service.printReceipt(
        invoice: sampleInvoice(),
        companyNameAr: 'محل رواج',
        paymentMode: PosPaymentMode.credit,
      );

      expect(transport.sent, hasLength(1));
    });

    test('a reprint never kicks the drawer', () async {
      final transport = FakeReceiptTransport();
      final service = serviceFor(
        transport,
        const PrinterSettingsEntity(printerName: 'Rongta RP350'),
      );

      await service.printReceipt(
        invoice: sampleInvoice(),
        companyNameAr: 'محل رواج',
        isReprint: true,
        paymentMode: PosPaymentMode.cash,
      );

      expect(transport.sent, hasLength(1));
      expect(containsRaster(transport.sent.single), isTrue);
    });

    test('the drawer kick can be switched off', () async {
      final transport = FakeReceiptTransport();
      final service = serviceFor(
        transport,
        const PrinterSettingsEntity(
          printerName: 'Rongta RP350',
          drawerKickEnabled: false,
        ),
      );

      await service.printReceipt(
        invoice: sampleInvoice(),
        companyNameAr: 'محل رواج',
        paymentMode: PosPaymentMode.cash,
      );

      expect(transport.sent, hasLength(1));
    });

    test('text mode sends code-page text instead of a raster', () async {
      final transport = FakeReceiptTransport();
      final service = serviceFor(
        transport,
        const PrinterSettingsEntity(
          printerName: 'Rongta RP350',
          arabicMode: ReceiptArabicMode.text,
        ),
      );

      final result = await service.printReceipt(
        invoice: sampleInvoice(),
        companyNameAr: 'محل رواج',
      );

      expect(result.isRight(), isTrue);
      final bytes = transport.sent.single;
      expect(containsRaster(bytes), isFalse);
      // ESC a (alignment) proves the text path ran.
      expect(bytes.contains(0x1B) && bytes.contains(0x61), isTrue);
      // CP1256 byte for the Arabic letter ا appears in the shop name.
      expect(bytes.contains(0xC7), isTrue);
    });

    test('a printer error keeps the sale and reports the reason', () async {
      final transport = FakeReceiptTransport()
        ..failWith = const ReceiptTransportException(
          'الطابعة غير متصلة',
          code: 'ERR_PRINTER_OPEN',
        );
      final service = serviceFor(
        transport,
        const PrinterSettingsEntity(printerName: 'Rongta RP350'),
      );

      final result = await service.printReceipt(
        invoice: sampleInvoice(),
        companyNameAr: 'محل رواج',
      );

      expect(result.isLeft(), isTrue);
      final failure = result.getLeft().toNullable()!;
      expect(failure, isA<ValidationFailure>());
      expect((failure as ValidationFailure).code, 'ERR_PRINTER_OFFLINE');
      expect(failure.messageAr.contains('الطابعة غير متصلة'), isTrue);
      expect(service.printedQueue, isEmpty);
    });

    test('without a printer the receipt is still produced, nothing is sent',
        () async {
      final transport = FakeReceiptTransport();
      final service = serviceFor(transport, const PrinterSettingsEntity());

      final result = await service.printReceipt(
        invoice: sampleInvoice(),
        companyNameAr: 'محل رواج',
      );

      expect(result.isRight(), isTrue);
      expect(transport.sent, isEmpty);
      final document = result.getRight().toNullable()!;
      expect(document.sentToPrinter, isFalse);
      expect(document.formattedText.contains('INV-000123'), isTrue);
      expect(service.printedQueue, hasLength(1));
    });

    test('auto printing switched off keeps the receipt but sends nothing',
        () async {
      final transport = FakeReceiptTransport();
      final service = serviceFor(
        transport,
        const PrinterSettingsEntity(
          printerName: 'Rongta RP350',
          autoPrintOnCheckout: false,
        ),
      );

      final result = await service.printReceipt(
        invoice: sampleInvoice(),
        companyNameAr: 'محل رواج',
      );

      expect(result.isRight(), isTrue);
      expect(transport.sent, isEmpty);
      expect(result.getRight().toNullable()!.sentToPrinter, isFalse);
    });

    test('the test page is sent and reports the transport error', () async {
      final transport = FakeReceiptTransport();
      final service = serviceFor(transport, const PrinterSettingsEntity());

      final ok = await service.printTestPage(
        settings: const PrinterSettingsEntity(printerName: 'Rongta RP350'),
      );
      expect(ok.isRight(), isTrue);
      expect(containsRaster(transport.sent.single), isTrue);

      transport.failWith = const ReceiptTransportException('لا يوجد ورق');
      final failed = await service.printTestPage(
        settings: const PrinterSettingsEntity(printerName: 'Rongta RP350'),
      );
      expect(failed.isLeft(), isTrue);
      expect(failed.getLeft().toNullable()!.messageAr.contains('لا يوجد ورق'),
          isTrue);
    });

    test('the drawer test button sends only the kick pulse', () async {
      final transport = FakeReceiptTransport();
      final service = serviceFor(transport, const PrinterSettingsEntity());

      final result = await service.openCashDrawer(
        settings: const PrinterSettingsEntity(printerName: 'Rongta RP350'),
      );

      expect(result.isRight(), isTrue);
      expect(transport.sent.single, EscPosCommandBuilder.cashDrawerKickCommand);
    });

    test('the hardware-failure simulation still protects the sale', () async {
      final transport = FakeReceiptTransport();
      final service = serviceFor(
        transport,
        const PrinterSettingsEntity(printerName: 'Rongta RP350'),
      )..simulateHardwareFailure = true;

      final result = await service.printReceipt(
        invoice: sampleInvoice(),
        companyNameAr: 'محل رواج',
      );

      expect(result.isLeft(), isTrue);
      expect(transport.sent, isEmpty);
    });
  });

  group('Printer settings storage', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase.forTesting();
      await db.initializeDatabase();
    });

    tearDown(() async {
      await db.close();
    });

    test('settings survive a reload from SQLite', () async {
      final repository = PrinterSettingsRepositoryImpl(db);
      const settings = PrinterSettingsEntity(
        printerName: 'Rongta RP350',
        paperSize: ReceiptPaperSize.mm58,
        arabicMode: ReceiptArabicMode.text,
        drawerKickEnabled: false,
        autoPrintOnCheckout: false,
        showTaxBreakdownOnReceipt: false,
        logoPath: 'C:/RAWAJ/receipt_logo/logo_1.png',
        footerNoteAr: 'نتشرف بزيارتكم',
      );

      final saved = await repository.savePrinterSettings(settings);
      expect(saved.isRight(), isTrue);

      final reloaded = await repository.loadPrinterSettings();
      final restored = reloaded.getRight().toNullable()!;
      expect(restored.printerName, 'Rongta RP350');
      expect(restored.paperSize, ReceiptPaperSize.mm58);
      expect(restored.arabicMode, ReceiptArabicMode.text);
      expect(restored.drawerKickEnabled, isFalse);
      expect(restored.autoPrintOnCheckout, isFalse);
      expect(restored.showTaxBreakdownOnReceipt, isFalse);
      expect(restored.logoPath, 'C:/RAWAJ/receipt_logo/logo_1.png');
      expect(restored.footerNoteAr, 'نتشرف بزيارتكم');
    });

    test('a fresh database returns the defaults', () async {
      final repository = PrinterSettingsRepositoryImpl(db);
      final loaded = await repository.loadPrinterSettings();
      final settings = loaded.getRight().toNullable()!;
      expect(settings.hasPrinter, isFalse);
      expect(settings.paperSize, ReceiptPaperSize.mm80);
      expect(settings.arabicMode, ReceiptArabicMode.image);
    });
  });
}
