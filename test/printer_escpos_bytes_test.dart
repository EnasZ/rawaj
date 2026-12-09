import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:rawaj/features/pos_and_sales/domain/entities/printer_settings_entity.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/esc_pos_command_builder.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/receipt_bitmap.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/receipt_layout.dart';

// Test-only helper, not reachable through the package URI.
// ignore: always_use_package_imports
import 'helpers/receipt_test_data.dart';

/// Parsed `GS v 0` raster command found in a byte stream.
class RasterCommand {
  RasterCommand(this.widthBytes, this.heightDots, this.data);

  final int widthBytes;
  final int heightDots;
  final Uint8List data;
}

/// Walks an ESC/POS stream and returns every `GS v 0` raster it contains.
List<RasterCommand> parseRasterCommands(Uint8List bytes) {
  final commands = <RasterCommand>[];
  var index = 0;
  while (index + 8 <= bytes.length) {
    if (bytes[index] == 0x1D &&
        bytes[index + 1] == 0x76 &&
        bytes[index + 2] == 0x30) {
      final widthBytes = bytes[index + 4] | (bytes[index + 5] << 8);
      final height = bytes[index + 6] | (bytes[index + 7] << 8);
      final start = index + 8;
      final end = start + widthBytes * height;
      commands.add(
        RasterCommand(widthBytes, height, bytes.sublist(start, end)),
      );
      index = end;
      continue;
    }
    index++;
  }
  return commands;
}

/// The receipt body the POS preview has always shown, plus the payment method
/// line and the footer this build adds.
const String expectedPlainText =     '========================================\n'
    '         محل رواج للبن\n'
    '         الفرع الرئيسي\n'
    'الرقم الضريبي: 123-456-789\n'
    '----------------------------------------\n'
    'نوع المستند: فاتورة مبيعات (مكتملة)\n'
    'رقم الفاتورة: INV-000123\n'
    'الكاشير: أحمد الكاشير\n'
    'طريقة الدفع: نقدي\n'
    '----------------------------------------\n'
    'قهوة تركي (قطعة)\n'
    '  2 × 25.00 = 50.00 EGP\n'
    '  خصم السطر: -5.00\n'
    'بن برازيلي (كيلو)\n'
    '  1.50 × 33.33 = 50.00 EGP\n'
    '----------------------------------------\n'
    'المجموع قبل الخصم: 100.00 EGP\n'
    'خصومات الأصناف: -5.00 EGP\n'
    'خصم الفاتورة الإضافي: -2.50 EGP\n'
    'الضريبة المضمنة/المضافة: 14.00 EGP\n'
    'الإجمالي الصافي: 106.50 EGP\n'
    'المدفوع نقداً: 200.00 EGP\n'
    'الباقي للعميل: 93.50 EGP\n'
    '========================================\n'
    'شكراً لزيارتكم - نتشرف بخدمتكم\n';

void main() {
  group('ESC/POS command bytes', () {
    test('initialise resets the printer', () {
      final builder = EscPosCommandBuilder()..initialize();
      expect(builder.build(), <int>[0x1B, 0x40]);
    });

    test('cash drawer pulse is ESC p 0 25 250', () {
      final builder = EscPosCommandBuilder()..kickCashDrawer();
      expect(builder.build(), <int>[0x1B, 0x70, 0x00, 0x19, 0xFA]);
      expect(
        EscPosCommandBuilder.cashDrawerKickCommand,
        <int>[0x1B, 0x70, 0x00, 0x19, 0xFA],
      );
    });

    test('cut command feeds and cuts', () {
      final builder = EscPosCommandBuilder()..cut();
      expect(builder.build(), <int>[0x1D, 0x56, 0x42, 0x00]);
    });

    test('alignment, bold and character size emit their ESC/POS codes', () {
      final builder = EscPosCommandBuilder()
        ..setAlignment(EscPosAlignment.center)
        ..setBold(true)
        ..setCharacterSize(widthMultiplier: 2, heightMultiplier: 2);
      expect(
        builder.build(),
        <int>[
          0x1B, 0x61, 0x01, // ESC a 1  (centre)
          0x1B, 0x45, 0x01, // ESC E 1  (bold on)
          0x1D, 0x21, 0x11, // GS ! 0x11 (2x wide, 2x tall)
        ],
      );
    });

    test('raster image writes the GS v 0 header for the bitmap', () {
      final bitmap = MonochromeBitmap.fromLuminance(
        width: 10,
        height: 3,
        luminance: List<int>.filled(30, 0),
      );
      final builder = EscPosCommandBuilder()..rasterImage(bitmap);
      final bytes = builder.build();

      expect(bytes.sublist(0, 8), <int>[0x1D, 0x76, 0x30, 0x00, 2, 0, 3, 0]);
      expect(bytes.length, 8 + 2 * 3);
      // 10 dots need 2 bytes; the second byte holds only the last 2 dots.
      expect(bytes.sublist(8), <int>[0xFF, 0xC0, 0xFF, 0xC0, 0xFF, 0xC0]);
    });

    test('a tall bitmap is split into bands of at most 255 rows', () {
      final bitmap = MonochromeBitmap.blank(widthDots: 16, heightDots: 600);
      final builder = EscPosCommandBuilder()..rasterImage(bitmap);
      final commands = parseRasterCommands(builder.build());

      expect(commands.map((c) => c.heightDots), <int>[255, 255, 90]);
      expect(commands.every((c) => c.widthBytes == 2), isTrue);
      expect(commands.first.data.length, 2 * 255);
    });
  });

  group('Monochrome bitmap packing', () {
    test('dots are packed most-significant-bit first with row padding', () {
      final luminance = List<int>.filled(9 * 2, 255);
      luminance[0] = 0; // (0,0)
      luminance[8] = 0; // (8,0) -> second byte, top bit
      luminance[9 + 1] = 0; // (1,1)
      final bitmap = MonochromeBitmap.fromLuminance(
        width: 9,
        height: 2,
        luminance: luminance,
      );

      expect(bitmap.bytesPerRow, 2);
      expect(bitmap.rowBytes(0), <int>[0x80, 0x80]);
      expect(bitmap.rowBytes(1), <int>[0x40, 0x00]);
      expect(bitmap.isBlack(0, 0), isTrue);
      expect(bitmap.isBlack(1, 0), isFalse);
      expect(bitmap.blackDotCount, 3);
    });

    test('a blank bitmap reports no ink', () {
      final bitmap = MonochromeBitmap.blank(widthDots: 576, heightDots: 10);
      expect(bitmap.isBlank, isTrue);
      expect(bitmap.splitIntoBands().length, 1);
    });
  });

  group('Arabic text encoding (text mode)', () {
    test('CP1256 maps the Arabic letters the receipt uses', () {
      const codec = EscPosTextCodec();
      expect(codec.encodeRune(0x0623), 0xC3); // أ
      expect(codec.encodeRune(0x0627), 0xC7); // ا
      expect(codec.encodeRune(0x0644), 0xE1); // ل
      expect(codec.encodeRune(0x060C), 0xA1); // ،
      expect(codec.encodeRune(0x061F), 0xBF); // ؟
      expect(codec.encodeRune(0x0041), 0x41); // A stays ASCII
    });

    test('characters outside CP1256 become a question mark', () {
      const codec = EscPosTextCodec();
      expect(codec.encodeRune(0x03A9), 0x3F); // Greek omega is not in CP1256
      expect(codec.encode('مقهى').length, 4);
    });

    test('addLine encodes the text and appends a line feed', () {
      final builder = EscPosCommandBuilder()..addLine('أ');
      expect(builder.build(), <int>[0xC3, 0x0A]);
    });
  });

  group('Receipt layout', () {
    test('the plain text preview keeps the POS receipt format', () {
      final layout = buildReceiptLayout(
        invoice: sampleInvoice(),
        companyNameAr: 'محل رواج للبن',
        taxNumber: '123-456-789',
        footerNoteAr: 'شكراً لزيارتكم - نتشرف بخدمتكم',
      );
      expect(layout.toPlainText(), expectedPlainText);
    });

    test('the itemised line discounts add up to the summary total', () {
      final invoice = sampleInvoice();
      final layout = buildReceiptLayout(
        invoice: invoice,
        companyNameAr: 'محل رواج للبن',
      );
      final itemised = layout.lines
          .map((line) => line.text)
          .where((line) => line.startsWith('خصم السطر: -'))
          .map((line) => line.replaceFirst('خصم السطر: -', ''))
          .toList();
      expect(itemised, isNotEmpty);
      final itemisedSum = itemised
          .map((value) => (double.parse(value) * 100).round())
          .fold<int>(0, (sum, value) => sum + value);
      expect(itemisedSum, invoice.lineDiscountsTotalMinor);
      final text = layout.toPlainText();
      expect(text.contains('خصومات الأصناف: -5.00 EGP'), isTrue);
      // gross - line discounts - invoice discount + tax = net total
      final reconciled = invoice.subtotalMinor -
          invoice.lineDiscountsTotalMinor -
          invoice.invoiceDiscountMinor +
          invoice.taxTotalMinor;
      expect(reconciled, invoice.netTotalMinor);
    });

    test('the tax line is omitted when the owner switches it off', () {
      final layout = buildReceiptLayout(
        invoice: sampleInvoice(),
        companyNameAr: 'محل رواج',
        showTaxBreakdown: false,
      );
      final text = layout.toPlainText();
      expect(text.contains('الضريبة المضمنة/المضافة'), isFalse);
      expect(text.contains('الإجمالي الصافي'), isTrue);
    });

    test('a reprint is marked on the receipt', () {
      final layout = buildReceiptLayout(
        invoice: sampleInvoice(),
        companyNameAr: 'محل رواج',
        isReprint: true,
      );
      expect(layout.toPlainText().contains('REPRINT'), isTrue);
    });

    test('the test page carries the printer name and an Arabic sample', () {
      final layout = buildPrinterTestLayout(
        companyNameAr: 'محل رواج',
        printerName: 'RP350',
        paperLabelAr: '80 مم',
        arabicModeLabelAr: 'صورة',
      );
      final text = layout.toPlainText();
      expect(text.contains('RP350'), isTrue);
      expect(text.contains('أبجد هوز'), isTrue);
      expect(layout.lines.length, greaterThan(5));
    });
  });

  group('Printer settings persistence format', () {
    test('defaults are 80mm, image mode and drawer kick on', () {
      const settings = PrinterSettingsEntity();
      expect(settings.paperSize, ReceiptPaperSize.mm80);
      expect(settings.arabicMode, ReceiptArabicMode.image);
      expect(settings.drawerKickEnabled, isTrue);
      expect(settings.hasPrinter, isFalse);
      expect(settings.printableDots, 576);
    });

    test('key/value rows round-trip every field', () {
      const original = PrinterSettingsEntity(
        printerName: 'RP350',
        paperSize: ReceiptPaperSize.mm58,
        arabicMode: ReceiptArabicMode.text,
        drawerKickEnabled: false,
        autoPrintOnCheckout: false,
        showTaxBreakdownOnReceipt: false,
        logoPath: 'C:/logo.png',
        footerNoteAr: 'شكراً',
      );
      final restored =
          PrinterSettingsEntity.fromKeyValueMap(original.toKeyValueMap());

      expect(restored.printerName, 'RP350');
      expect(restored.paperSize, ReceiptPaperSize.mm58);
      expect(restored.arabicMode, ReceiptArabicMode.text);
      expect(restored.drawerKickEnabled, isFalse);
      expect(restored.autoPrintOnCheckout, isFalse);
      expect(restored.showTaxBreakdownOnReceipt, isFalse);
      expect(restored.logoPath, 'C:/logo.png');
      expect(restored.footerNoteAr, 'شكراً');
      expect(restored.printableDots, 384);
    });

    test('an empty logo path restores as no logo', () {
      final restored = PrinterSettingsEntity.fromKeyValueMap(
        const <String, String>{PrinterSettingsEntity.keyLogoPath: ''},
      );
      expect(restored.logoPath, isNull);
    });
  });
}
