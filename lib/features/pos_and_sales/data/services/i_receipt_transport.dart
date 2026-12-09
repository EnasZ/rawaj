import 'dart:typed_data';

/// Failure while talking to the printer, carrying an Arabic message the POS can
/// show to the cashier.
class ReceiptTransportException implements Exception {
  const ReceiptTransportException(this.messageAr, {this.code});

  final String messageAr;
  final String? code;

  @override
  String toString() => 'ReceiptTransportException(${code ?? '-'}): $messageAr';
}

/// Sends raw ESC/POS bytes to a receipt printer.
///
/// The Windows implementation writes to the installed print queue through the
/// spooler with the RAW datatype, so the driver passes the bytes through
/// untouched. Other platforms get [UnsupportedReceiptTransport].
abstract interface class IReceiptTransport {
  /// False when this platform cannot print receipts directly.
  bool get isSupported;

  /// Arabic explanation shown when [isSupported] is false.
  String get unsupportedReasonAr;

  /// Names of the installed printer queues, ready to show in a dropdown.
  Future<List<String>> listInstalledPrinters();

  /// Sends [bytes] to the queue named [printerName] as one RAW print job.
  ///
  /// Throws [ReceiptTransportException] when the queue cannot be opened or the
  /// spooler refuses the job.
  Future<void> sendRawBytes({
    required String printerName,
    required Uint8List bytes,
    String documentName = 'RAWAJ Receipt',
  });
}
