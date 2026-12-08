/// Reconciliation of a locally stored sale invoice against the totals the
/// hardened backend recomputes from the invoice lines.
///
/// The backend now validates every sale invoice against its own lines and
/// rejects the operation with `ERR_SALE_TOTALS_MISMATCH` when the header
/// disagrees by more than one minor unit per line. Both tax shapes are accepted
/// server side (tax exclusive and tax inclusive), so the guard accepts both.
///
/// The guard never rewrites money. When the stored header and the stored lines
/// disagree, [SaleSyncTotals.isConsistent] is false, the caller records the
/// discrepancy locally, and the values are sent exactly as stored so the
/// rejection comes back from the server with its own code instead of the app
/// silently shipping a different total than the one printed on the receipt.
class SaleSyncTotals {
  const SaleSyncTotals({
    required this.lineCount,
    required this.netFromLinesMinor,
    required this.subtotalMinor,
    required this.lineDiscountsTotalMinor,
    required this.invoiceDiscountMinor,
    required this.taxTotalMinor,
    required this.netTotalMinor,
    required this.paidAmountMinor,
    required this.toleranceMinor,
    required this.linesMatchHeader,
    required this.totalsShapeValid,
    required this.taxInclusive,
  });

  final int lineCount;
  final int netFromLinesMinor;
  final int subtotalMinor;
  final int lineDiscountsTotalMinor;
  final int invoiceDiscountMinor;
  final int taxTotalMinor;
  final int netTotalMinor;
  final int paidAmountMinor;

  /// One minor unit of slack per line, mirroring the server tolerance.
  final int toleranceMinor;

  /// True when the sum of the invoice lines matches the stored net total.
  final bool linesMatchHeader;

  /// True when the stored header is arithmetically coherent in either the tax
  /// exclusive or the tax inclusive shape.
  final bool totalsShapeValid;

  /// Which shape the stored header uses. Only meaningful when
  /// [totalsShapeValid] is true.
  final bool taxInclusive;

  int get discountTotalMinor => lineDiscountsTotalMinor + invoiceDiscountMinor;

  int get deviationMinor => (netFromLinesMinor - netTotalMinor).abs();

  /// True when the invoice can be pushed without the server rejecting it for a
  /// totals mismatch.
  bool get isConsistent => linesMatchHeader && totalsShapeValid;

  /// Remaining amount for local display only: the server derives it itself and
  /// ignores whatever the device sends.
  int get localRemainingAmountMinor {
    final remaining = netTotalMinor - paidAmountMinor;
    return remaining > 0 ? remaining : 0;
  }

  /// Local payment status for display only, same reason as
  /// [localRemainingAmountMinor].
  String get localPaymentStatus {
    if (paidAmountMinor <= 0) return 'UNPAID';
    if (paidAmountMinor >= netTotalMinor) return 'PAID';
    return 'PARTIALLY_PAID';
  }

  String? get problemAr {
    if (isConsistent) return null;
    if (!linesMatchHeader) {
      return 'إجمالي الفاتورة لا يطابق مجموع بنودها بفارق '
          '${(deviationMinor / 100).toStringAsFixed(2)}.';
    }
    return 'إجمالي الفاتورة غير متسق حسابيًا مع مجموع البنود والخصم والضريبة.';
  }

  /// The fields the device is allowed to send. `payment_status` and
  /// `remaining_amount_minor` are deliberately absent: the backend derives them
  /// and ignores device values.
  Map<String, dynamic> toPayloadTotals() => <String, dynamic>{
        'subtotal_minor': subtotalMinor,
        'discount_total_minor': discountTotalMinor,
        'tax_total_minor': taxTotalMinor,
        'net_total_minor': netTotalMinor,
        'paid_amount_minor': paidAmountMinor,
      };
}

abstract final class SaleSyncTotalsGuard {
  /// Reconciles a stored invoice header against the stored invoice lines.
  ///
  /// [lineNetMinor] must contain one entry per line, in any order.
  static SaleSyncTotals reconcile({
    required List<int> lineNetMinor,
    required int subtotalMinor,
    required int lineDiscountsTotalMinor,
    required int invoiceDiscountMinor,
    required int taxTotalMinor,
    required int netTotalMinor,
    required int paidAmountMinor,
  }) {
    final lineCount = lineNetMinor.length;
    final tolerance = lineCount < 1 ? 1 : lineCount;
    final netFromLines = lineNetMinor.fold<int>(0, (sum, v) => sum + v);

    // Lines may or may not already carry the invoice-level discount allocation,
    // depending on the screen that produced them. Both readings are accepted.
    final candidates = <int>[netFromLines, netFromLines - invoiceDiscountMinor];
    final linesMatchHeader =
        candidates.any((c) => (c - netTotalMinor).abs() <= tolerance);

    final discountTotal = lineDiscountsTotalMinor + invoiceDiscountMinor;
    final taxExclusiveOk =
        (subtotalMinor - discountTotal + taxTotalMinor - netTotalMinor).abs() <=
            tolerance;
    final taxInclusiveOk =
        (subtotalMinor - discountTotal - netTotalMinor).abs() <= tolerance;

    return SaleSyncTotals(
      lineCount: lineCount,
      netFromLinesMinor: netFromLines,
      subtotalMinor: subtotalMinor,
      lineDiscountsTotalMinor: lineDiscountsTotalMinor,
      invoiceDiscountMinor: invoiceDiscountMinor,
      taxTotalMinor: taxTotalMinor,
      netTotalMinor: netTotalMinor,
      paidAmountMinor: paidAmountMinor,
      toleranceMinor: tolerance,
      linesMatchHeader: linesMatchHeader,
      totalsShapeValid: taxExclusiveOk || taxInclusiveOk,
      taxInclusive: taxInclusiveOk && !taxExclusiveOk,
    );
  }

  /// Server rule: stock deduction may only be skipped for a restaurant split
  /// sale, and only for an actor holding `restaurant.operate` or
  /// `pos.cancel_or_return`. A return never skips stock deduction.
  static bool canSkipStockDeduction({
    required bool isRestaurantSplitSale,
    required String invoiceType,
    required bool hasRestaurantOperate,
    required bool hasPosCancelOrReturn,
  }) {
    if (!isRestaurantSplitSale) return false;
    if (invoiceType == 'RETURN') return false;
    return hasRestaurantOperate || hasPosCancelOrReturn;
  }
}
