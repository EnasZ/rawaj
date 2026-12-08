/// Offline invoice numbering.
///
/// Decision (from the shop owner): invoice numbers are generated on the device,
/// not by the server. The device registration response carries an
/// `invoice_prefix` assigned by the server; it is stored locally so numbering
/// keeps working with no network. Numbers are `<prefix>-<sequence>` from a
/// local per-device counter that never resets and is never shared with another
/// device, so two devices can print invoices offline without colliding.
///
/// The number is written once, when the sale is created, printed on the receipt
/// from that stored value, and never renumbered afterwards, including after the
/// server acknowledges the sale.
library;

/// Error codes that mean "this invoice number already exists on the server".
abstract final class InvoiceNumberingCodes {
  /// The code the app uses when the server rejects a sale because its invoice
  /// number is already taken. It is deliberately distinct from validation
  /// failures: nothing is wrong with the invoice's data, only its number.
  static const String duplicateInvoiceNumber = 'ERR_DUPLICATE_INVOICE_NUMBER';
}

abstract final class DeviceInvoiceNumbering {
  /// Sequence width. `1` becomes `000001`.
  static const int padWidth = 6;

  /// Used when neither the device nor the branch has a usable prefix, so a
  /// sale can still be numbered instead of failing.
  static const String fallbackPrefix = 'INV';

  static const int maxPrefixLength = 24;

  /// Server codes and local codes that all mean the same thing.
  static const Set<String> duplicateNumberCodes = <String>{
    InvoiceNumberingCodes.duplicateInvoiceNumber,
    'ERR_INVOICE_NUMBER_EXISTS',
    'ERR_INVOICE_NUMBER_DUPLICATE',
    'DUPLICATE_INVOICE_NUMBER',
  };

  /// Trims, upper-cases and strips characters that would break a printed
  /// invoice number. Returns null when nothing usable is left.
  static String? normalizePrefix(String? raw) {
    if (raw == null) return null;
    var value = raw.trim().toUpperCase();
    value = value.replaceAll(RegExp(r'[^A-Z0-9\-_]'), '');
    value = value.replaceAll(RegExp(r'-{2,}'), '-');
    value = value.replaceAll(RegExp(r'^-+|-+$'), '');
    if (value.isEmpty) return null;
    if (value.length > maxPrefixLength) {
      value = value.substring(0, maxPrefixLength);
      value = value.replaceAll(RegExp(r'-+$'), '');
    }
    return value.isEmpty ? null : value;
  }

  /// The prefix to print: the device prefix assigned at registration wins,
  /// then the branch prefix, then [fallbackPrefix].
  static String resolvePrefix({String? devicePrefix, String? branchPrefix}) {
    return normalizePrefix(devicePrefix) ??
        normalizePrefix(branchPrefix) ??
        fallbackPrefix;
  }

  /// `<prefix>-<sequence>` with the sequence zero padded.
  static String format(String prefix, int sequence) {
    final safeSequence = sequence < 1 ? 1 : sequence;
    final safePrefix = normalizePrefix(prefix) ?? fallbackPrefix;
    return '$safePrefix-${safeSequence.toString().padLeft(padWidth, '0')}';
  }

  /// The counter only ever moves forward: it is never reset by a new day, a new
  /// branch, a logout, or a sync cycle.
  static int nextSequence(int lastNumber) => (lastNumber < 0 ? 0 : lastNumber) + 1;

  static bool isDuplicateInvoiceNumber(String? code) {
    if (code == null) return false;
    return duplicateNumberCodes.contains(code.trim().toUpperCase());
  }
}
