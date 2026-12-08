import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/features/customers/domain/services/loyalty_calculator.dart';

void main() {
  group('LoyaltyRule', () {
    test('the standard rule is usable and validates', () {
      expect(LoyaltyRule.standard.isUsable, isTrue);
      expect(LoyaltyRule.standard.validate(), isNull);
    });

    test('a zero threshold or zero point value is rejected', () {
      expect(const LoyaltyRule(earnThresholdMinor: 0).validate(), isNotNull);
      expect(const LoyaltyRule(pointValueMinor: 0).validate(), isNotNull);
    });

    test('describes itself in Arabic', () {
      expect(LoyaltyRule.standard.describeAr, contains('10.00'));
      expect(LoyaltyRule.standard.describeAr, contains('0.05'));
    });
  });

  group('LoyaltyCalculator.pointsEarned', () {
    test('one point per full 10.00 of net total', () {
      expect(
        LoyaltyCalculator.pointsEarned(netTotalMinor: 100000),
        100,
      );
      expect(
        LoyaltyCalculator.pointsEarned(netTotalMinor: 10500),
        10,
      );
    });

    test('a part of a threshold earns nothing extra', () {
      expect(LoyaltyCalculator.pointsEarned(netTotalMinor: 999), 0);
      expect(LoyaltyCalculator.pointsEarned(netTotalMinor: 1999), 1);
    });

    test('a zero or negative sale earns nothing', () {
      expect(LoyaltyCalculator.pointsEarned(netTotalMinor: 0), 0);
      expect(LoyaltyCalculator.pointsEarned(netTotalMinor: -50000), 0);
    });

    test('a custom rule changes the rate', () {
      expect(
        LoyaltyCalculator.pointsEarned(
          netTotalMinor: 100000,
          rule: const LoyaltyRule(earnThresholdMinor: 5000),
        ),
        20,
      );
    });
  });

  group('LoyaltyCalculator.pointsValueMinor', () {
    test('a point is worth its configured value', () {
      expect(LoyaltyCalculator.pointsValueMinor(points: 100), 500);
      expect(
        LoyaltyCalculator.pointsValueMinor(
          points: 100,
          rule: const LoyaltyRule(pointValueMinor: 10),
        ),
        1000,
      );
    });

    test('zero or negative points are worth nothing', () {
      expect(LoyaltyCalculator.pointsValueMinor(points: 0), 0);
      expect(LoyaltyCalculator.pointsValueMinor(points: -10), 0);
    });
  });

  group('LoyaltyCalculator.maxRedeemablePoints', () {
    test('never more than the balance', () {
      expect(
        LoyaltyCalculator.maxRedeemablePoints(
          balance: 20,
          netTotalMinor: 100000,
        ),
        20,
      );
    });

    test('never more than the invoice is worth', () {
      expect(
        LoyaltyCalculator.maxRedeemablePoints(
          balance: 5000,
          netTotalMinor: 1000,
        ),
        200,
      );
    });

    test('an empty balance or a free invoice redeems nothing', () {
      expect(
        LoyaltyCalculator.maxRedeemablePoints(balance: 0, netTotalMinor: 5000),
        0,
      );
      expect(
        LoyaltyCalculator.maxRedeemablePoints(balance: 50, netTotalMinor: 0),
        0,
      );
    });
  });

  group('LoyaltyTransactionType.fromCode', () {
    test('round trips and falls back to adjust', () {
      for (final type in LoyaltyTransactionType.values) {
        expect(LoyaltyTransactionType.fromCode(type.code), type);
      }
      expect(LoyaltyTransactionType.fromCode(null), LoyaltyTransactionType.adjust);
      expect(
        LoyaltyTransactionType.fromCode('WHATEVER'),
        LoyaltyTransactionType.adjust,
      );
    });
  });
}
