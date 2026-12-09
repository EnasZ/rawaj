import 'dart:io';
import 'dart:typed_data';

import 'package:fpdart/fpdart.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:rawaj/core/error/failures.dart';
import 'package:rawaj/features/delivery_orders/data/services/simple_pdf_writer.dart';
import 'package:rawaj/features/pos_and_sales/data/services/receipt_bitmap_renderer.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/printer_settings_entity.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/receipt_layout.dart';

/// The two files written for one order: the PDF to forward on WhatsApp or
/// email, and the plain text for a chat that would rather have text.
class SavedDeliveryReceipt {
  const SavedDeliveryReceipt({
    required this.documentName,
    required this.pdfPath,
    required this.textPath,
    required this.directoryPath,
  });

  /// The order number, or the manifest label, this document belongs to.
  final String documentName;
  final String pdfPath;
  final String textPath;

  /// The folder both files are in, so the screen can offer to open it.
  final String directoryPath;
}

/// Saves the delivery receipt as a PDF and as plain text, in the app's own
/// folder, from the same [ReceiptLayout] the thermal printer prints.
///
/// The PDF page is the receipt drawn by Flutter at the printer's dot width, so
/// Arabic comes out exactly as it does on paper. Re-saving the same order
/// overwrites its two files instead of piling up copies.
class DeliveryReceiptDocumentService {
  DeliveryReceiptDocumentService({
    Future<Directory> Function()? documentsDirectoryProvider,
    ReceiptBitmapRenderer renderer = const ReceiptBitmapRenderer(),
  })  : _documentsDirectoryProvider =
            documentsDirectoryProvider ?? getApplicationDocumentsDirectory,
        _renderer = renderer;

  final Future<Directory> Function() _documentsDirectoryProvider;
  final ReceiptBitmapRenderer _renderer;

  /// Folder under the app's documents directory.
  static const String folderName = 'delivery_receipts';

  Future<Either<Failure, SavedDeliveryReceipt>> saveReceipt({
    required ReceiptLayout layout,
    required String documentName,
    required PrinterSettingsEntity settings,
  }) async {
    try {
      final directory = await _receiptDirectory();
      final baseName = _safeFileName(documentName);
      final pdfFile = File(p.join(directory.path, '$baseName.pdf'));
      final textFile = File(p.join(directory.path, '$baseName.txt'));

      final text = layout.toPlainText(
        width: settings.paperSize.charactersPerLine,
      );
      await textFile.writeAsString(text, flush: true);

      final bitmap = await _renderer.render(layout: layout, settings: settings);
      final pdfBytes = SimplePdfWriter.fromMonochromeBitmap(bitmap: bitmap);
      await pdfFile.writeAsBytes(pdfBytes, flush: true);

      return Right(
        SavedDeliveryReceipt(
          documentName: documentName,
          pdfPath: pdfFile.path,
          textPath: textFile.path,
          directoryPath: directory.path,
        ),
      );
    } catch (e) {
      return Left(
        ValidationFailure(
          code: 'ERR_DELIVERY_RECEIPT_SAVE',
          messageAr: 'تعذر حفظ إيصال شركة الشحن: $e',
          messageEn: 'Could not save the shipping-company receipt: $e',
        ),
      );
    }
  }

  /// The plain-text form alone, for previewing without touching the disk.
  String renderText({
    required ReceiptLayout layout,
    required PrinterSettingsEntity settings,
  }) {
    return layout.toPlainText(width: settings.paperSize.charactersPerLine);
  }

  /// The PDF bytes alone, for previewing or for a test without the disk.
  Future<Uint8List> renderPdf({
    required ReceiptLayout layout,
    required PrinterSettingsEntity settings,
  }) async {
    final bitmap = await _renderer.render(layout: layout, settings: settings);
    return SimplePdfWriter.fromMonochromeBitmap(bitmap: bitmap);
  }

  Future<Directory> _receiptDirectory() async {
    Directory base;
    try {
      base = await _documentsDirectoryProvider();
    } catch (_) {
      final fallback = Platform.environment['APPDATA'] ??
          Platform.environment['LOCALAPPDATA'] ??
          Directory.current.path;
      base = Directory(p.join(fallback, 'RAWAJ'));
    }
    final directory = Directory(p.join(base.path, folderName));
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  /// Keeps letters, digits, dash and underscore, so an order number such as
  /// `DO-HQ-000012` stays readable as a file name on Windows.
  static String _safeFileName(String raw) {
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9\-_]'), '-')
        .replaceAll(RegExp(r'-{2,}'), '-');
    final trimmed = cleaned.replaceAll(RegExp(r'^-+|-+$'), '');
    return trimmed.isEmpty ? 'delivery-receipt' : trimmed;
  }
}
