import 'dart:io';

import 'package:rawaj/features/pos_and_sales/data/services/i_receipt_transport.dart';
import 'package:rawaj/features/pos_and_sales/data/services/unsupported_receipt_transport.dart';
import 'package:rawaj/features/pos_and_sales/data/services/windows_raw_printer_transport.dart';

/// The transport for the platform this build runs on.
///
/// Windows gets the spooler transport; every other platform gets one that
/// reports the feature as unavailable instead of throwing at the till.
IReceiptTransport createDefaultReceiptTransport() {
  if (Platform.isWindows) return const WindowsRawPrinterTransport();
  return const UnsupportedReceiptTransport();
}
