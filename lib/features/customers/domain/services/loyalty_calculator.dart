/// Loyalty points for customers.
///
/// The shop decides how many points a sale earns and what a point is worth. The
/// app only ever moves whole points, and every move is written to a ledger, so a
/// customer's balance can always be explained and a replayed sale cannot pay the
/// same points twice.
library;

/// What caused a change to a customer's balance.
enum LoyaltyTransactionType {
  earn('EARN', 'كسب من فاتورة'),
  redeem('REDEEM', 'استبدال عند البيع'),
  adjust('ADJUST', 'تعديل يدوي');

  const LoyaltyTransactionType(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static LoyaltyTransactionType fromCode(String? raw) {
    if (raw == null) return LoyaltyTransactionType.adjust;
    for (final type in LoyaltyTransactionType.values) {
      if (type.code == raw) return type;
    }
    return LoyaltyTransactionType.adjust;
  }
}

/// The shop's loyalty settings.
class LoyaltyRule {
  /// Net total (excluding tax) that earns one point. 1000 = one point per 10.00.
  final int earnThresholdMinor;

  /// What one point is worth when redeemed. 5 = 0.05 per point.
  final int pointValueMinor;

  const LoyaltyRule({
    this.earnThresholdMinor = 1000,
    this.pointValueMinor = 5,
  });

  static const LoyaltyRule standard = LoyaltyRule();

  bool get isUsable => earnThresholdMinor > 0 && pointValueMinor > 0;

  String? validate() {
    if (earnThresholdMinor <= 0) {
      return 'قيمة الفاتورة التي تمنح نقطة يجب أن تكون أكبر من صفر.';
    }
    if (pointValueMinor <= 0) {
      return 'قيمة النقطة عند الاستبدال يجب أن تكون أكبر من صفر.';
    }
    return null;
  }

  String get describeAr {
    final threshold = (earnThresholdMinor / 100).toStringAsFixed(2);
    final value = (pointValueMinor / 100).toStringAsFixed(2);
    return 'نقطة واحدة لكل $threshold ر.س، وقيمة النقطة $value ر.س عند الاستبدال.';
  }
}

abstract final class LoyaltyCalculator {
  /// Points a sale earns. Only whole thresholds count, and a sale below the
  /// threshold earns nothing rather than a fraction.
  static int pointsEarned({
    required int netTotalMinor,
    LoyaltyRule rule = LoyaltyRule.standard,
  }) {
    if (!rule.isUsable || netTotalMinor <= 0) return 0;
    return netTotalMinor ~/ rule.earnThresholdMinor;
  }

  /// Cash value of a number of points.
  static int pointsValueMinor({
    required int points,
    LoyaltyRule rule = LoyaltyRule.standard,
  }) {
    if (!rule.isUsable || points <= 0) return 0;
    return points * rule.pointValueMinor;
  }

  /// The most points a customer may spend on this invoice: never more than they
  /// hold, and never more than the invoice is worth.
  static int maxRedeemablePoints({
    required int balance,
    required int netTotalMinor,
    LoyaltyRule rule = LoyaltyRule.standard,
  }) {
    if (!rule.isUsable || balance <= 0 || netTotalMinor <= 0) return 0;
    final affordable = netTotalMinor ~/ rule.pointValueMinor;
    return balance < affordable ? balance : affordable;
  }
}
