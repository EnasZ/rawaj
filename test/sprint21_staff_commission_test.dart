import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/features/employees/domain/services/commission_calculator.dart';

void main() {
  group('EmployeeCommissionRule.validate', () {
    test('no commission needs no settings', () {
      expect(EmployeeCommissionRule.none.validate(), isNull);
    });

    test('a percentage must sit between 0.01% and 100%', () {
      expect(
        const EmployeeCommissionRule(
          type: EmployeeCommissionType.percentOfSales,
          rateBps: 0,
        ).validate(),
        isNotNull,
      );
      expect(
        const EmployeeCommissionRule(
          type: EmployeeCommissionType.percentOfSales,
          rateBps: 250,
        ).validate(),
        isNull,
      );
      expect(
        const EmployeeCommissionRule(
          type: EmployeeCommissionType.percentOfSales,
          rateBps: 10001,
        ).validate(),
        isNotNull,
      );
    });

    test('a fixed amount must be positive', () {
      expect(
        const EmployeeCommissionRule(
          type: EmployeeCommissionType.fixedPerInvoice,
        ).validate(),
        isNotNull,
      );
      expect(
        const EmployeeCommissionRule(
          type: EmployeeCommissionType.fixedPerItem,
          fixedMinor: 500,
        ).validate(),
        isNull,
      );
    });
  });

  group('CommissionCalculator.compute', () {
    test('no rule pays nothing even on a large sale', () {
      final result = CommissionCalculator.compute(
        rule: EmployeeCommissionRule.none,
        netTotalMinor: 1000000,
        itemCount: 10,
      );
      expect(result.commissionMinor, 0);
    });

    test('2.5% of 1,234.50 is 30.86, rounded half up', () {
      final result = CommissionCalculator.compute(
        rule: const EmployeeCommissionRule(
          type: EmployeeCommissionType.percentOfSales,
          rateBps: 250,
        ),
        netTotalMinor: 123450,
        itemCount: 3,
      );
      // 123450 * 250 = 30,862,500 / 10000 = 3086.25 -> 3086
      expect(result.commissionMinor, 3086);
      expect(result.baseMinor, 123450);
      expect(result.itemCount, 3);
    });

    test('a half minor unit rounds up, never down', () {
      final result = CommissionCalculator.compute(
        rule: const EmployeeCommissionRule(
          type: EmployeeCommissionType.percentOfSales,
          rateBps: 5000,
        ),
        netTotalMinor: 1,
        itemCount: 1,
      );
      // 1 * 5000 = 5000 / 10000 = 0.5 -> 1
      expect(result.commissionMinor, 1);
    });

    test('fixed per invoice pays once whatever the basket', () {
      final rule = const EmployeeCommissionRule(
        type: EmployeeCommissionType.fixedPerInvoice,
        fixedMinor: 1000,
      );
      expect(
        CommissionCalculator.compute(
          rule: rule,
          netTotalMinor: 500,
          itemCount: 1,
        ).commissionMinor,
        1000,
      );
      expect(
        CommissionCalculator.compute(
          rule: rule,
          netTotalMinor: 90000,
          itemCount: 12,
        ).commissionMinor,
        1000,
      );
    });

    test('fixed per item multiplies by the line count', () {
      final result = CommissionCalculator.compute(
        rule: const EmployeeCommissionRule(
          type: EmployeeCommissionType.fixedPerItem,
          fixedMinor: 250,
        ),
        netTotalMinor: 40000,
        itemCount: 7,
      );
      expect(result.commissionMinor, 1750);
    });

    test('a negative net total can never produce a payout', () {
      final result = CommissionCalculator.compute(
        rule: const EmployeeCommissionRule(
          type: EmployeeCommissionType.percentOfSales,
          rateBps: 1000,
        ),
        netTotalMinor: -5000,
        itemCount: 2,
      );
      expect(result.commissionMinor, 0);
      expect(result.baseMinor, 0);
    });

    test('an empty basket pays nothing for per item', () {
      final result = CommissionCalculator.compute(
        rule: const EmployeeCommissionRule(
          type: EmployeeCommissionType.fixedPerItem,
          fixedMinor: 250,
        ),
        netTotalMinor: 0,
        itemCount: 0,
      );
      expect(result.commissionMinor, 0);
    });
  });

  group('CommissionCalculator.describe', () {
    test('describes each rule in Arabic', () {
      expect(
        CommissionCalculator.describe(EmployeeCommissionRule.none),
        'بدون عمولة',
      );
      expect(
        CommissionCalculator.describe(
          const EmployeeCommissionRule(
            type: EmployeeCommissionType.percentOfSales,
            rateBps: 250,
          ),
        ),
        '2.50% من صافي المبيعات',
      );
      expect(
        CommissionCalculator.describe(
          const EmployeeCommissionRule(
            type: EmployeeCommissionType.fixedPerInvoice,
            fixedMinor: 1500,
          ),
        ),
        contains('15.00'),
      );
    });
  });

  group('EmployeeCommissionType.fromCode', () {
    test('round trips every code and defaults to none', () {
      for (final type in EmployeeCommissionType.values) {
        expect(EmployeeCommissionType.fromCode(type.code), type);
      }
      expect(EmployeeCommissionType.fromCode(null), EmployeeCommissionType.none);
      expect(
        EmployeeCommissionType.fromCode('SOMETHING_ELSE'),
        EmployeeCommissionType.none,
      );
    });
  });
}
