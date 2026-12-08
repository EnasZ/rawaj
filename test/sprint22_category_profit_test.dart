import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/features/reports_and_dashboard/domain/entities/report_entities.dart';

void main() {
  group('CategoryProfitReportItem.fromTotals', () {
    test('profit is revenue excluding tax minus cost', () {
      final item = CategoryProfitReportItem.fromTotals(
        categoryId: 'cat-1',
        categoryNameAr: 'مشروبات',
        netRevenueInclTaxMinor: 115000,
        netRevenueExclTaxMinor: 100000,
        netCogsMinor: 60000,
        soldBaseQtyScaled: 25000,
        lineCount: 4,
      );
      expect(item.estimatedGrossProfitMinor, 40000);
      expect(item.marginBps, 4000);
      expect(item.marginPercent, 40.0);
      expect(item.lineCount, 4);
    });

    test('margin is floored to whole basis points, never rounded up', () {
      final item = CategoryProfitReportItem.fromTotals(
        categoryId: 'cat-2',
        categoryNameAr: 'أخرى',
        netRevenueInclTaxMinor: 3,
        netRevenueExclTaxMinor: 3,
        netCogsMinor: 2,
        soldBaseQtyScaled: 10000,
        lineCount: 1,
      );
      expect(item.estimatedGrossProfitMinor, 1);
      // 1/3 = 3333.33 bps
      expect(item.marginBps, 3333);
    });

    test('a category sold at a loss keeps a negative profit and margin', () {
      final item = CategoryProfitReportItem.fromTotals(
        categoryId: 'cat-3',
        categoryNameAr: 'عروض',
        netRevenueInclTaxMinor: 50000,
        netRevenueExclTaxMinor: 50000,
        netCogsMinor: 80000,
        soldBaseQtyScaled: 50000,
        lineCount: 2,
      );
      expect(item.estimatedGrossProfitMinor, -30000);
      expect(item.marginBps, -6000);
    });

    test('a fully returned category shows zero revenue and no margin', () {
      final item = CategoryProfitReportItem.fromTotals(
        categoryId: 'cat-4',
        categoryNameAr: 'مرتجع بالكامل',
        netRevenueInclTaxMinor: 0,
        netRevenueExclTaxMinor: 0,
        netCogsMinor: 0,
        soldBaseQtyScaled: 0,
        lineCount: 6,
      );
      expect(item.estimatedGrossProfitMinor, 0);
      expect(item.marginBps, 0);
      expect(item.quantityLabel, '0.000');
    });

    test('quantity is shown in whole base units', () {
      final item = CategoryProfitReportItem.fromTotals(
        categoryId: 'cat-5',
        categoryNameAr: 'أرز',
        netRevenueInclTaxMinor: 1000,
        netRevenueExclTaxMinor: 1000,
        netCogsMinor: 500,
        soldBaseQtyScaled: 25000,
        lineCount: 1,
      );
      expect(item.quantityLabel, '2.500');
    });

    test('category profits add up to the overall profit they came from', () {
      final drinks = CategoryProfitReportItem.fromTotals(
        categoryId: 'cat-1',
        categoryNameAr: 'مشروبات',
        netRevenueInclTaxMinor: 115000,
        netRevenueExclTaxMinor: 100000,
        netCogsMinor: 60000,
        soldBaseQtyScaled: 25000,
        lineCount: 4,
      );
      final food = CategoryProfitReportItem.fromTotals(
        categoryId: 'cat-2',
        categoryNameAr: 'مأكولات',
        netRevenueInclTaxMinor: 57500,
        netRevenueExclTaxMinor: 50000,
        netCogsMinor: 20000,
        soldBaseQtyScaled: 10000,
        lineCount: 3,
      );
      final categories = <CategoryProfitReportItem>[drinks, food];
      final totalProfit = categories.fold<int>(
        0,
        (sum, c) => sum + c.estimatedGrossProfitMinor,
      );
      final totalRevenue = categories.fold<int>(
        0,
        (sum, c) => sum + c.netRevenueExclTaxMinor,
      );
      final totalCogs = categories.fold<int>(
        0,
        (sum, c) => sum + c.netCogsMinor,
      );
      // The overall report computes profit as net revenue minus net COGS, so the
      // categories must satisfy the same identity.
      expect(totalProfit, totalRevenue - totalCogs);
      expect(totalProfit, 70000);
    });
  });

  group('EstimatedProfitReportEntity.profitByCategory', () {
    test('defaults to an empty list so old callers still compile', () {
      const report = EstimatedProfitReportEntity(
        grossSalesSubtotalMinor: 0,
        salesLineDiscountsMinor: 0,
        salesInvoiceDiscountsMinor: 0,
        totalSalesDiscountsMinor: 0,
        salesTaxCollectedMinor: 0,
        grossSalesNetInclTaxMinor: 0,
        grossSalesNetExclTaxMinor: 0,
        salesReturnsSubtotalMinor: 0,
        salesReturnsDiscountsMinor: 0,
        salesReturnsTaxRefundedMinor: 0,
        salesReturnsNetInclTaxMinor: 0,
        salesReturnsNetExclTaxMinor: 0,
        netSalesRevenueInclTaxMinor: 0,
        netTaxPayableOnSalesMinor: 0,
        netSalesRevenueExclTaxMinor: 0,
        grossCogsMinor: 0,
        returnedMerchandiseCogsMinor: 0,
        netCogsMinor: 0,
        estimatedGrossProfitMinor: 0,
        grossMarginBps: 0,
        operatingCashExpensesMinor: 0,
        estimatedOperatingProfitMinor: 0,
        operatingMarginBps: 0,
      );
      expect(report.profitByCategory, isEmpty);
    });
  });
}
