/// Exact allocation of a line amount across partial returns.
///
/// The old code split every amount with integer truncation:
///
/// ```dart
/// final lineGross = (origLine.lineGrossMinor * retQty) ~/ origQty;
/// ```
///
/// Truncating each step loses the remainder every time. A 3-unit line worth
/// 100 minor units, returned one unit at a time, refunded 33 + 33 + 33 = 99 and
/// the customer never got the last millime. The loss grows with the number of
/// partial returns and silently makes the books short.
///
/// This allocator is cumulative: the refund for a step is the rounded amount
/// owed up to and including that step, minus the rounded amount already
/// refunded. Rounding half-up on the cumulative figure means the individual
/// steps can differ by one minor unit, but any sequence of partial returns that
/// adds up to the full quantity refunds exactly the full amount.
class ReturnAllocation {
  const ReturnAllocation._();

  /// Amount to refund now, given how much of the line was already returned and
  /// how much is coming back in this step.
  ///
  /// [totalMinor] is the line's full amount for the original quantity
  /// [originalQtyScaled]. All quantities use the app's `×1e4` scaling, but the
  /// maths only needs them to be consistent with each other.
  static int amountForStep({
    required int totalMinor,
    required int originalQtyScaled,
    required int alreadyReturnedScaled,
    required int newlyReturnedScaled,
  }) {
    if (originalQtyScaled <= 0 || newlyReturnedScaled <= 0) return 0;

    final beforeScaled = alreadyReturnedScaled.clamp(0, originalQtyScaled);
    final afterScaled =
        (alreadyReturnedScaled + newlyReturnedScaled).clamp(0, originalQtyScaled);

    final before = _roundDiv(totalMinor * beforeScaled, originalQtyScaled);
    final after = _roundDiv(totalMinor * afterScaled, originalQtyScaled);
    return after - before;
  }

  /// Half-up division that works for negative amounts too (a discount can be
  /// negative on a line, and the refund must follow it).
  static int _roundDiv(int numerator, int denominator) {
    if (denominator <= 0) return 0;
    if (numerator >= 0) {
      return (2 * numerator + denominator) ~/ (2 * denominator);
    }
    return -((-2 * numerator + denominator) ~/ (2 * denominator));
  }
}
