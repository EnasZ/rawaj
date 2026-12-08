/// Sales commission for an employee.
///
/// The shop owner picks one rule per employee; the app computes the commission
/// on every sale that employee rings up and keeps it in a ledger, so payroll can
/// show it next to advances and net payable without recomputing history.
///
/// Money is integer minor units everywhere, and a percentage is stored in basis
/// points (250 = 2.50%) so no floating point ever touches a payout.
library;

enum EmployeeCommissionType {
  /// No commission for this employee.
  none('NONE', 'بدون عمولة'),

  /// A percentage of the invoice net total.
  percentOfSales('PERCENT_OF_SALES', 'نسبة من صافي المبيعات'),

  /// A fixed amount for every invoice, whatever its size.
  fixedPerInvoice('FIXED_PER_INVOICE', 'مبلغ ثابت لكل فاتورة'),

  /// A fixed amount per sold item line.
  fixedPerItem('FIXED_PER_ITEM', 'مبلغ ثابت لكل صنف');

  const EmployeeCommissionType(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static EmployeeCommissionType fromCode(String? raw) {
    if (raw == null) return EmployeeCommissionType.none;
    for (final type in EmployeeCommissionType.values) {
      if (type.code == raw) return type;
    }
    return EmployeeCommissionType.none;
  }
}

/// The rule stored on the employee row.
class EmployeeCommissionRule {
  final EmployeeCommissionType type;

  /// Percentage in basis points, used by [EmployeeCommissionType.percentOfSales].
  final int rateBps;

  /// Fixed amount in minor units, used by the two fixed types.
  final int fixedMinor;

  const EmployeeCommissionRule({
    this.type = EmployeeCommissionType.none,
    this.rateBps = 0,
    this.fixedMinor = 0,
  });

  static const EmployeeCommissionRule none = EmployeeCommissionRule();

  bool get isActive => type != EmployeeCommissionType.none;

  /// Rejects a rule that would pay nothing or pay nonsense, so a typo cannot
  /// silently zero an employee's commission for a month.
  String? validate() {
    switch (type) {
      case EmployeeCommissionType.none:
        return null;
      case EmployeeCommissionType.percentOfSales:
        if (rateBps <= 0 || rateBps > 10000) {
          return 'نسبة العمولة يجب أن تكون بين 0.01% و100%.';
        }
        return null;
      case EmployeeCommissionType.fixedPerInvoice:
      case EmployeeCommissionType.fixedPerItem:
        if (fixedMinor <= 0) {
          return 'المبلغ الثابت للعمولة يجب أن يكون أكبر من صفر.';
        }
        return null;
    }
  }
}

/// One computed commission, as written to the ledger.
class CommissionComputation {
  final int commissionMinor;
  final int baseMinor;
  final int itemCount;
  final EmployeeCommissionType type;
  final int rateBps;
  final int fixedMinor;

  const CommissionComputation({
    required this.commissionMinor,
    required this.baseMinor,
    required this.itemCount,
    required this.type,
    required this.rateBps,
    required this.fixedMinor,
  });
}

abstract final class CommissionCalculator {
  /// Computes the commission for one sale.
  ///
  /// [netTotalMinor] is the invoice net total the server also validates, and
  /// [itemCount] is the number of invoice lines. A percentage is rounded to the
  /// nearest minor unit, half up, so repeated sales do not drift downward.
  static CommissionComputation compute({
    required EmployeeCommissionRule rule,
    required int netTotalMinor,
    required int itemCount,
  }) {
    final safeBase = netTotalMinor < 0 ? 0 : netTotalMinor;
    final safeItems = itemCount < 0 ? 0 : itemCount;
    var commission = 0;
    switch (rule.type) {
      case EmployeeCommissionType.none:
        commission = 0;
        break;
      case EmployeeCommissionType.percentOfSales:
        if (rule.rateBps > 0 && safeBase > 0) {
          commission = (safeBase * rule.rateBps + 5000) ~/ 10000;
        }
        break;
      case EmployeeCommissionType.fixedPerInvoice:
        commission = safeBase > 0 && rule.fixedMinor > 0 ? rule.fixedMinor : 0;
        break;
      case EmployeeCommissionType.fixedPerItem:
        commission =
            rule.fixedMinor > 0 ? rule.fixedMinor * safeItems : 0;
        break;
    }
    return CommissionComputation(
      commissionMinor: commission,
      baseMinor: safeBase,
      itemCount: safeItems,
      type: rule.type,
      rateBps: rule.rateBps,
      fixedMinor: rule.fixedMinor,
    );
  }

  /// Sum of a list of commission amounts, for the payroll line.
  static int total(Iterable<int> amounts) =>
      amounts.fold<int>(0, (sum, value) => sum + value);

  /// Human readable rule, for the employee card and the payslip.
  static String describe(EmployeeCommissionRule rule) {
    switch (rule.type) {
      case EmployeeCommissionType.none:
        return 'بدون عمولة';
      case EmployeeCommissionType.percentOfSales:
        final percent = (rule.rateBps / 100).toStringAsFixed(2);
        return '$percent% من صافي المبيعات';
      case EmployeeCommissionType.fixedPerInvoice:
        return '${(rule.fixedMinor / 100).toStringAsFixed(2)} لكل فاتورة';
      case EmployeeCommissionType.fixedPerItem:
        return '${(rule.fixedMinor / 100).toStringAsFixed(2)} لكل صنف';
    }
  }
}
