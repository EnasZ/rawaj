import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import 'package:rawaj/features/pos_and_sales/data/services/i_receipt_transport.dart';

/// Sends raw ESC/POS bytes to a Windows print queue through the spooler.
///
/// The job is submitted with the `RAW` datatype, so the printer driver copies
/// the bytes to the device without interpreting them: ESC/POS control codes and
/// `GS v 0` rasters arrive intact. Only documented spooler entry points are used
/// (OpenPrinter / StartDocPrinter / StartPagePrinter / WritePrinter /
/// EndPagePrinter / EndDocPrinter / ClosePrinter), so no plugin and no C++
/// changes in `windows/` are needed.
class WindowsRawPrinterTransport implements IReceiptTransport {
  const WindowsRawPrinterTransport();

  /// `PRINTER_ENUM_LOCAL | PRINTER_ENUM_CONNECTIONS`.
  static const int _enumFlags = PRINTER_ENUM_LOCAL | PRINTER_ENUM_CONNECTIONS;

  @override
  bool get isSupported => true;

  @override
  String get unsupportedReasonAr => '';

  @override
  Future<List<String>> listInstalledPrinters() async {
    final names = <String>[];
    final needed = calloc<Uint32>();
    final returned = calloc<Uint32>();
    try {
      // First call only asks for the buffer size; ERROR_INSUFFICIENT_BUFFER is
      // the expected result here.
      EnumPrinters(_enumFlags, nullptr, 4, nullptr, 0, needed, returned);
      if (needed.value == 0) return names;

      final buffer = calloc<Uint8>(needed.value);
      try {
        final ok = EnumPrinters(
          _enumFlags,
          nullptr,
          4,
          buffer,
          needed.value,
          needed,
          returned,
        );
        if (ok == 0) {
          throw ReceiptTransportException(
            'تعذر قراءة قائمة الطابعات المثبتة من ويندوز '
            '(كود ${GetLastError()}).',
            code: 'ERR_PRINTER_ENUM',
          );
        }
        final printers = buffer.cast<PRINTER_INFO_4>();
        for (var i = 0; i < returned.value; i++) {
          final namePointer = printers[i].pPrinterName;
          if (namePointer != nullptr) {
            final name = namePointer.toDartString();
            if (name.isNotEmpty) names.add(name);
          }
        }
      } finally {
        calloc.free(buffer);
      }
    } finally {
      calloc.free(needed);
      calloc.free(returned);
    }
    names.sort();
    return names;
  }

  @override
  Future<void> sendRawBytes({
    required String printerName,
    required Uint8List bytes,
    String documentName = 'RAWAJ Receipt',
  }) async {
    final queue = printerName.trim();
    if (queue.isEmpty) {
      throw const ReceiptTransportException(
        'لم يتم اختيار طابعة للإيصالات.',
        code: 'ERR_PRINTER_NOT_SET',
      );
    }
    if (bytes.isEmpty) {
      throw const ReceiptTransportException(
        'لا توجد بيانات للطباعة.',
        code: 'ERR_PRINT_EMPTY',
      );
    }

    final printerNamePointer = queue.toNativeUtf16();
    final docNamePointer = documentName.toNativeUtf16();
    final dataTypePointer = 'RAW'.toNativeUtf16();
    final printerHandle = calloc<IntPtr>();
    final docInfo = calloc<DOC_INFO_1>();
    final written = calloc<Uint32>();
    Pointer<Uint8> data = nullptr;
    var handle = 0;
    var docStarted = false;
    var pageStarted = false;
    try {
      if (OpenPrinter(printerNamePointer, printerHandle, nullptr) == 0) {
        throw ReceiptTransportException(
          'تعذر فتح الطابعة "$queue". تأكد إنها مثبتة ومتوصلة '
          '(كود ${GetLastError()}).',
          code: 'ERR_PRINTER_OPEN',
        );
      }
      handle = printerHandle.value;

      docInfo.ref
        ..pDocName = docNamePointer
        ..pOutputFile = nullptr
        ..pDatatype = dataTypePointer;

      if (StartDocPrinter(handle, 1, docInfo) == 0) {
        throw ReceiptTransportException(
          'رفض ويندوز بدء مهمة الطباعة على "$queue" '
          '(كود ${GetLastError()}).',
          code: 'ERR_PRINTER_START_DOC',
        );
      }
      docStarted = true;

      if (StartPagePrinter(handle) == 0) {
        throw ReceiptTransportException(
          'رفض ويندوز بدء صفحة الطباعة على "$queue" '
          '(كود ${GetLastError()}).',
          code: 'ERR_PRINTER_START_PAGE',
        );
      }
      pageStarted = true;

      data = calloc<Uint8>(bytes.length);
      data.asTypedList(bytes.length).setAll(0, bytes);
      if (WritePrinter(handle, data, bytes.length, written) == 0) {
        throw ReceiptTransportException(
          'تعذر إرسال بيانات الإيصال إلى "$queue" '
          '(كود ${GetLastError()}).',
          code: 'ERR_PRINTER_WRITE',
        );
      }
      if (written.value != bytes.length) {
        throw ReceiptTransportException(
          'الطابعة استلمت ${written.value} بايت من أصل ${bytes.length}، '
          'والإيصال قد يكون ناقصاً.',
          code: 'ERR_PRINTER_SHORT_WRITE',
        );
      }
    } finally {
      if (pageStarted) EndPagePrinter(handle);
      if (docStarted) EndDocPrinter(handle);
      if (handle != 0) ClosePrinter(handle);
      if (data != nullptr) calloc.free(data);
      calloc.free(written);
      calloc.free(docInfo);
      calloc.free(printerHandle);
      calloc.free(dataTypePointer);
      calloc.free(docNamePointer);
      calloc.free(printerNamePointer);
    }
  }
}
