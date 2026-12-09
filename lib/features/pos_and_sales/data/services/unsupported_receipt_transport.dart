import 'dart:typed_data';

import 'package:rawaj/features/pos_and_sales/data/services/i_receipt_transport.dart';

/// Used on Android and anywhere the Windows spooler is not available.
///
/// Receipts are still formatted and kept in the app; only the hardware step is
/// skipped, and the settings screen says so instead of pretending to print.
class UnsupportedReceiptTransport implements IReceiptTransport {
  const UnsupportedReceiptTransport();

  @override
  bool get isSupported => false;

  @override
  String get unsupportedReasonAr =>
      'الطباعة المباشرة على الطابعة الحرارية متاحة على نسخة ويندوز فقط. '
      'الإيصال يظل محفوظاً ويمكن عرضه أو إعادة طباعته من جهاز ويندوز.';

  @override
  Future<List<String>> listInstalledPrinters() async => const <String>[];

  @override
  Future<void> sendRawBytes({
    required String printerName,
    required Uint8List bytes,
    String documentName = 'RAWAJ Receipt',
  }) async {
    throw ReceiptTransportException(
      unsupportedReasonAr,
      code: 'ERR_PRINTER_UNSUPPORTED_PLATFORM',
    );
  }
}
