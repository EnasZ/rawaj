import 'dart:typed_data';

import 'package:fpdart/fpdart.dart';

import 'package:rawaj/core/error/failures.dart';
import 'package:rawaj/features/pos_and_sales/data/services/i_receipt_transport.dart';
import 'package:rawaj/features/pos_and_sales/data/services/receipt_bitmap_renderer.dart';
import 'package:rawaj/features/pos_and_sales/data/services/unsupported_receipt_transport.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/pos_entities.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/printer_settings_entity.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/esc_pos_command_builder.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/receipt_bitmap.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/receipt_layout.dart';

/// Formatted receipt document ready for thermal printing, PDF preview, or reprinting.
class ReceiptDocument {
  final String invoiceId;
  final String invoiceNumber;
  final String companyNameAr;
  final String branchNameAr;
  final String cashierName;
  final String formattedText;
  final bool isReprint;
  final int generatedAt;

  /// True when the bytes were handed to the printer spooler for this document.
  final bool sentToPrinter;

  const ReceiptDocument({
    required this.invoiceId,
    required this.invoiceNumber,
    required this.companyNameAr,
    required this.branchNameAr,
    required this.cashierName,
    required this.formattedText,
    required this.isReprint,
    required this.generatedAt,
    this.sentToPrinter = false,
  });
}

/// Receipt printing abstraction decoupling POS persistence from hardware printer drivers.
/// CRITICAL RULE: Printing happens AFTER the database transaction commits.
/// A printer hardware/connection failure must NEVER delete, roll back, or duplicate a sale.
abstract interface class IReceiptPrinterService {
  Future<Either<Failure, ReceiptDocument>> printReceipt({
    required SalesInvoiceEntity invoice,
    required String companyNameAr,
    String? taxNumber,
    bool isReprint = false,
    PosPaymentMode? paymentMode,
  });
}

/// Thermal receipt formatter and printer.
///
/// The receipt body is always built by [buildReceiptLayout] from the committed
/// invoice, then sent to the configured Windows printer queue as ESC/POS:
///
/// * [ReceiptArabicMode.image] (default) draws the whole receipt to a 1-bit
///   bitmap and sends it with `GS v 0`, so Arabic is shaped by Flutter and not
///   by the printer firmware.
/// * [ReceiptArabicMode.text] sends ESC/POS text in the CP1256 Arabic code page
///   for printers that render Arabic themselves.
///
/// When no printer is configured, or the platform has no spooler, the document
/// is still formatted and queued in memory, exactly as before: a sale never
/// fails because of the printer.
class LocalThermalReceiptPrinterService implements IReceiptPrinterService {
  LocalThermalReceiptPrinterService({
    this.simulateHardwareFailure = false,
    IReceiptTransport? transport,
    Future<PrinterSettingsEntity> Function()? settingsLoader,
    ReceiptBitmapRenderer renderer = const ReceiptBitmapRenderer(),
  })  : _transport = transport ?? const UnsupportedReceiptTransport(),
        _settingsLoader = settingsLoader ?? _defaultSettings,
        _renderer = renderer;

  /// Kept for deterministic testing of the rule:
  /// "Printing failure must not delete or duplicate a sale."
  bool simulateHardwareFailure;

  final List<ReceiptDocument> printedQueue = [];

  final IReceiptTransport _transport;
  final Future<PrinterSettingsEntity> Function() _settingsLoader;
  final ReceiptBitmapRenderer _renderer;

  static Future<PrinterSettingsEntity> _defaultSettings() async =>
      const PrinterSettingsEntity();

  /// The transport this service sends bytes through.
  IReceiptTransport get transport => _transport;

  @override
  Future<Either<Failure, ReceiptDocument>> printReceipt({
    required SalesInvoiceEntity invoice,
    required String companyNameAr,
    String? taxNumber,
    bool isReprint = false,
    PosPaymentMode? paymentMode,
  }) async {
    if (simulateHardwareFailure) {
      return const Left(
        ValidationFailure(
          code: 'ERR_PRINTER_OFFLINE',
          messageAr:
              'تعذر الاتصال بطابعة الإيصالات الحرارية. تم حفظ الفاتورة بنجاح في قاعدة البيانات ويمكن إعادة طباعتها لاحقاً.',
          messageEn:
              'Thermal receipt printer is offline. The sale has been safely saved and can be reprinted anytime.',
        ),
      );
    }

    final settings = await _loadSettings();
    final layout = buildReceiptLayout(
      invoice: invoice,
      companyNameAr: companyNameAr,
      taxNumber: taxNumber,
      isReprint: isReprint,
      showTaxBreakdown: settings.showTaxBreakdownOnReceipt,
      footerNoteAr: settings.footerNoteAr,
    );

    // A reprint is always an explicit request from the cashier; automatic
    // printing only happens when the owner left it switched on.
    final shouldSend = settings.hasPrinter &&
        _transport.isSupported &&
        (isReprint || settings.autoPrintOnCheckout);

    if (shouldSend) {
      try {
        final bytes = await buildEscPosBytes(layout: layout, settings: settings);
        await _transport.sendRawBytes(
          printerName: settings.printerName,
          bytes: bytes,
          documentName: 'RAWAJ ${invoice.invoiceNumber}',
        );
      } on ReceiptTransportException catch (e) {
        return Left(_offlineFailure(e.messageAr));
      } on Object catch (e) {
        return Left(_offlineFailure('$e'));
      }

      // The drawer rides on the printer's 24V cashbox port, so it is kicked
      // only after a completed cash sale, and never on a reprint.
      final isCashSale = paymentMode == PosPaymentMode.cash;
      if (!isReprint && settings.drawerKickEnabled && isCashSale) {
        await _tryOpenDrawer(settings);
      }
    }

    final doc = ReceiptDocument(
      invoiceId: invoice.id,
      invoiceNumber: invoice.invoiceNumber,
      companyNameAr: companyNameAr,
      branchNameAr: invoice.branchNameAr,
      cashierName: invoice.cashierNameSnapshot,
      formattedText: layout.toPlainText(),
      isReprint: isReprint,
      generatedAt: DateTime.now().millisecondsSinceEpoch,
      sentToPrinter: shouldSend,
    );

    printedQueue.add(doc);
    return Right(doc);
  }

  /// Builds the exact bytes a receipt is printed from. Exposed so the byte
  /// layout can be verified without a printer.
  Future<Uint8List> buildEscPosBytes({
    required ReceiptLayout layout,
    required PrinterSettingsEntity settings,
  }) async {
    final builder = EscPosCommandBuilder();
    builder.initialize();

    if (settings.arabicMode == ReceiptArabicMode.image) {
      final bitmap = await renderReceiptBitmap(
        layout: layout,
        settings: settings,
      );
      builder.rasterImage(bitmap);
    } else {
      _appendTextMode(builder, layout, settings);
    }

    builder.feed(4);
    builder.cut();
    return builder.build();
  }

  /// Renders the receipt as a 1-bit bitmap at the width of the chosen paper.
  Future<MonochromeBitmap> renderReceiptBitmap({
    required ReceiptLayout layout,
    required PrinterSettingsEntity settings,
  }) {
    return _renderer.render(layout: layout, settings: settings);
  }

  /// Prints a diagnostic page: logo, Arabic sample, rules and totals.
  ///
  /// Used by the test button in the printer settings screen so the owner can
  /// check the hardware without ringing up a real sale.
  Future<Either<Failure, Unit>> printTestPage({
    required PrinterSettingsEntity settings,
    String companyNameAr = 'RAWAJ',
  }) async {
    if (!settings.hasPrinter) {
      return const Left(
        ValidationFailure(
          code: 'ERR_PRINTER_NOT_SET',
          messageAr: 'اختر طابعة أولاً ثم أعد المحاولة.',
          messageEn: 'Choose a printer before running a test print.',
        ),
      );
    }
    if (!_transport.isSupported) {
      return Left(
        ValidationFailure(
          code: 'ERR_PRINTER_UNSUPPORTED_PLATFORM',
          messageAr: _transport.unsupportedReasonAr,
          messageEn: 'Receipt printing is only available on Windows.',
        ),
      );
    }
    final layout = buildPrinterTestLayout(
      companyNameAr: companyNameAr,
      printerName: settings.printerName,
      paperLabelAr: settings.paperSize.labelAr,
      arabicModeLabelAr: settings.arabicMode.labelAr,
      footerNoteAr: settings.footerNoteAr,
    );
    try {
      final bytes = await buildEscPosBytes(layout: layout, settings: settings);
      await _transport.sendRawBytes(
        printerName: settings.printerName,
        bytes: bytes,
        documentName: 'RAWAJ Test Print',
      );
      return const Right(unit);
    } on ReceiptTransportException catch (e) {
      return Left(_offlineFailure(e.messageAr));
    } on Object catch (e) {
      return Left(_offlineFailure('$e'));
    }
  }

  /// Prints any [ReceiptLayout] through the configured printer.
  ///
  /// This is the same pipeline the sales receipt uses: the same settings, the
  /// same Arabic image/text mode and the same transport. It exists so another
  /// document (a shipping label, a carrier manifest, a delivery receipt) can be
  /// printed without duplicating any ESC/POS code.
  Future<Either<Failure, Unit>> printLayout({
    required ReceiptLayout layout,
    String documentName = 'RAWAJ Document',
    PrinterSettingsEntity? settingsOverride,
  }) async {
    final settings = settingsOverride ?? await _loadSettings();
    if (!settings.hasPrinter) {
      return const Left(
        ValidationFailure(
          code: 'ERR_PRINTER_NOT_SET',
          messageAr: 'اختر طابعة أولاً من شاشة إعدادات الطابعة ثم أعد المحاولة.',
          messageEn: 'Choose a printer in the printer settings and try again.',
        ),
      );
    }
    if (!_transport.isSupported) {
      return Left(
        ValidationFailure(
          code: 'ERR_PRINTER_UNSUPPORTED_PLATFORM',
          messageAr: _transport.unsupportedReasonAr,
          messageEn: 'Receipt printing is only available on Windows.',
        ),
      );
    }
    try {
      final bytes = await buildEscPosBytes(layout: layout, settings: settings);
      await _transport.sendRawBytes(
        printerName: settings.printerName,
        bytes: bytes,
        documentName: documentName,
      );
      return const Right(unit);
    } on ReceiptTransportException catch (e) {
      return Left(
        ValidationFailure(
          code: 'ERR_PRINTER_OFFLINE',
          messageAr: 'تعذرت الطباعة على الطابعة الحرارية: ${e.messageAr}',
          messageEn: 'Thermal printing failed: ${e.messageAr}',
        ),
      );
    } on Object catch (e) {
      return Left(
        ValidationFailure(
          code: 'ERR_PRINTER_OFFLINE',
          messageAr: 'تعذرت الطباعة على الطابعة الحرارية: $e',
          messageEn: 'Thermal printing failed: $e',
        ),
      );
    }
  }

  /// Sends only the drawer pulse, for the "test drawer" button.
  Future<Either<Failure, Unit>> openCashDrawer({
    required PrinterSettingsEntity settings,
  }) async {
    if (!settings.hasPrinter) {
      return const Left(
        ValidationFailure(
          code: 'ERR_PRINTER_NOT_SET',
          messageAr: 'اختر طابعة أولاً: درج النقدية بيتوصل بالطابعة.',
          messageEn: 'Choose a printer first: the drawer is wired to it.',
        ),
      );
    }
    if (!_transport.isSupported) {
      return Left(
        ValidationFailure(
          code: 'ERR_PRINTER_UNSUPPORTED_PLATFORM',
          messageAr: _transport.unsupportedReasonAr,
          messageEn: 'Receipt printing is only available on Windows.',
        ),
      );
    }
    try {
      await _transport.sendRawBytes(
        printerName: settings.printerName,
        bytes: Uint8List.fromList(EscPosCommandBuilder.cashDrawerKickCommand),
        documentName: 'RAWAJ Drawer',
      );
      return const Right(unit);
    } on ReceiptTransportException catch (e) {
      return Left(_offlineFailure(e.messageAr));
    } on Object catch (e) {
      return Left(_offlineFailure('$e'));
    }
  }

  Future<void> _tryOpenDrawer(PrinterSettingsEntity settings) async {
    try {
      await _transport.sendRawBytes(
        printerName: settings.printerName,
        bytes: Uint8List.fromList(EscPosCommandBuilder.cashDrawerKickCommand),
        documentName: 'RAWAJ Drawer',
      );
    } on Object {
      // The sale is already printed and saved; a stuck drawer must not turn
      // into a second error on the till.
    }
  }

  Future<PrinterSettingsEntity> _loadSettings() async {
    try {
      return await _settingsLoader();
    } on Object {
      return const PrinterSettingsEntity();
    }
  }

  ValidationFailure _offlineFailure(String detail) {
    return ValidationFailure(
      code: 'ERR_PRINTER_OFFLINE',
      messageAr:
          'تعذرت الطباعة على الطابعة الحرارية: $detail '
          'تم حفظ الفاتورة بنجاح ويمكن إعادة طباعتها لاحقاً.',
      messageEn:
          'Thermal receipt printing failed: $detail The sale has been saved '
          'and can be reprinted anytime.',
    );
  }

  void _appendTextMode(
    EscPosCommandBuilder builder,
    ReceiptLayout layout,
    PrinterSettingsEntity settings,
  ) {
    for (final line in layout.lines) {
      if (line.isRule) {
        builder
          ..setBold(false)
          ..setCharacterSize()
          ..setAlignment(EscPosAlignment.left)
          ..addLine('-' * settings.paperSize.charactersPerLine);
        continue;
      }
      if (line.text.trim().isEmpty) {
        builder.addLine('');
        continue;
      }
      final isEmphasised = line.style == ReceiptLineStyle.title ||
          line.style == ReceiptLineStyle.total ||
          line.style == ReceiptLineStyle.itemName;
      builder
        ..setBold(isEmphasised)
        ..setCharacterSize(
          widthMultiplier: line.style == ReceiptLineStyle.title ? 2 : 1,
        )
        ..setAlignment(
          switch (line.style) {
            ReceiptLineStyle.title ||
            ReceiptLineStyle.subtitle =>
              EscPosAlignment.center,
            _ => EscPosAlignment.right,
          },
        )
        ..addLine(line.text);
    }
    builder
      ..setBold(false)
      ..setCharacterSize()
      ..setAlignment(EscPosAlignment.left);
  }
}
