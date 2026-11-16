import 'dart:convert';
import 'package:bizflow/features/reports_and_dashboard/domain/entities/report_entities.dart';

/// Represents a printable/exportable Arabic RTL report document.
class PrintableReportDocument {
  final String titleAr;
  final String subtitleAr;
  final int generatedAtEpochMs;
  final Map<String, String> metadataLabelsAr;
  final List<PrintableReportSection> sections;
  final String costingMethodNoteAr;

  const PrintableReportDocument({
    required this.titleAr,
    required this.subtitleAr,
    required this.generatedAtEpochMs,
    required this.metadataLabelsAr,
    required this.sections,
    required this.costingMethodNoteAr,
  });
}

class PrintableReportSection {
  final String sectionTitleAr;
  final List<String> headersAr;
  final List<List<String>> rows;
  final Map<String, String> summaryTotalsAr;

  const PrintableReportSection({
    required this.sectionTitleAr,
    required this.headersAr,
    required this.rows,
    this.summaryTotalsAr = const {},
  });
}

/// Abstraction for exporting and printing business reports on Windows & Android.
abstract class IReportExportService {
  /// Builds a structured printable document from the comprehensive report bundle.
  PrintableReportDocument buildPrintableReportDocument(
    ComprehensiveBusinessReportBundle bundle, {
    String currencyCode = 'ر.س',
  });

  /// Exports the comprehensive report bundle into UTF-8 CSV text (with BOM for Excel Arabic support).
  String exportBundleToCsv(
    ComprehensiveBusinessReportBundle bundle, {
    String currencyCode = 'SAR',
  });

  /// Exports the comprehensive report bundle into formatted JSON for archival or external BI tools.
  String exportBundleToJson(ComprehensiveBusinessReportBundle bundle);
}

/// Default offline-capable implementation of [IReportExportService].
class ReportExportServiceImpl implements IReportExportService {
  const ReportExportServiceImpl();

  static String formatMinorCurrency(int minor, [String symbol = 'ر.س']) {
    final isNeg = minor < 0;
    final absMinor = minor.abs();
    final major = absMinor ~/ 100;
    final rem = absMinor % 100;
    final sign = isNeg ? '-' : '';
    return '$sign$major.${rem.toString().padLeft(2, '0')} $symbol';
  }

  static String formatScaledQty(int scaled) {
    final val = scaled / 10000.0;
    if (scaled % 10000 == 0) {
      return val.toInt().toString();
    }
    return val.toStringAsFixed(2);
  }

  @override
  PrintableReportDocument buildPrintableReportDocument(
    ComprehensiveBusinessReportBundle bundle, {
    String currencyCode = 'ر.س',
  }) {
    final p = bundle.estimatedProfitReport;
    final inv = bundle.inventoryStockReport;
    final pur = bundle.purchasesReport;
    final exp = bundle.expensesReport;
    final sh = bundle.shiftsReport;
    final tr = bundle.transfersReport;
    final ret = bundle.returnsReport;

    return PrintableReportDocument(
      titleAr: 'التقرير المالي والتشغيلي الشامل - BizFlow ERP',
      subtitleAr:
          'الشركة: ${bundle.appliedFilter.companyId} | الفرع: ${bundle.appliedFilter.branchId ?? "جميع الفروع المصرح بها"}',
      generatedAtEpochMs: bundle.generatedAtEpochMs,
      metadataLabelsAr: {
        'من تاريخ': bundle.appliedFilter.fromEpochMs != null
            ? DateTime.fromMillisecondsSinceEpoch(
                bundle.appliedFilter.fromEpochMs!,
              ).toIso8601String()
            : 'البداية',
        'إلى تاريخ': bundle.appliedFilter.toEpochMs != null
            ? DateTime.fromMillisecondsSinceEpoch(
                bundle.appliedFilter.toEpochMs!,
              ).toIso8601String()
            : 'الآن',
        'حالة المطابقة المحاسبية':
            bundle.reconciliationCheck.isFullyReconciled
                ? 'متطابق 100% مع السجلات المصدرية'
                : 'يتطلب مراجعة',
      },
      costingMethodNoteAr:
          '${p.costingDocumentation.titleAr}: ${p.costingDocumentation.grossProfitFormulaAr} — ${p.costingDocumentation.operatingProfitSeparationRuleAr}',
      sections: [
        PrintableReportSection(
          sectionTitleAr: '1. ملخص مجمل الربح التقديري والأرباح التشغيلية',
          headersAr: const ['البند المالي', 'القيمة'],
          rows: [
            [
              'إجمالي المبيعات (قبل الخصم والمرتجعات)',
              formatMinorCurrency(p.grossSalesSubtotalMinor, currencyCode),
            ],
            [
              'إجمالي الخصومات (خصم الأصناف + خصم الفاتورة)',
              formatMinorCurrency(p.totalSalesDiscountsMinor, currencyCode),
            ],
            [
              'مرتجعات المبيعات (صافي بدون الضريبة)',
              formatMinorCurrency(p.salesReturnsNetExclTaxMinor, currencyCode),
            ],
            [
              'صافي ضريبة القيمة المضافة المحصلة',
              formatMinorCurrency(p.netTaxPayableOnSalesMinor, currencyCode),
            ],
            [
              'صافي إيرادات المبيعات (بدون الضريبة)',
              formatMinorCurrency(p.netSalesRevenueExclTaxMinor, currencyCode),
            ],
            [
              'صافي تكلفة البضاعة المباعة (Net COGS)',
              formatMinorCurrency(p.netCogsMinor, currencyCode),
            ],
            [
              'مجمل الربح التقديري (Estimated Gross Profit)',
              formatMinorCurrency(p.estimatedGrossProfitMinor, currencyCode),
            ],
            [
              'نسبة هامش مجمل الربح',
              '${p.grossMarginPercent.toStringAsFixed(2)}%',
            ],
            [
              'المصروفات النقدية التشغيلية المعتمدة',
              formatMinorCurrency(p.operatingCashExpensesMinor, currencyCode),
            ],
            [
              'صافي الربح التشغيلي التقديري (Estimated Operating Profit)',
              formatMinorCurrency(
                p.estimatedOperatingProfitMinor,
                currencyCode,
              ),
            ],
          ],
        ),
        PrintableReportSection(
          sectionTitleAr: '2. المبيعات حسب الفروع',
          headersAr: const [
            'الفرع',
            'عدد الفواتير',
            'إجمالي المبيعات',
            'الخصومات',
            'المرتجعات',
            'صافي المبيعات (بدون ضريبة)',
            'مجمل الربح التقديري',
          ],
          rows: bundle.salesByBranch
              .map(
                (b) => [
                  b.branchNameAr,
                  b.salesCount.toString(),
                  formatMinorCurrency(b.grossSalesMinor, currencyCode),
                  formatMinorCurrency(b.discountsMinor, currencyCode),
                  formatMinorCurrency(b.returnsNetMinor, currencyCode),
                  formatMinorCurrency(b.netSalesExclTaxMinor, currencyCode),
                  formatMinorCurrency(
                    b.estimatedGrossProfitMinor,
                    currencyCode,
                  ),
                ],
              )
              .toList(),
        ),
        PrintableReportSection(
          sectionTitleAr: '3. الأصناف الأكثر مبيعاً',
          headersAr: const [
            'رمز الصنف',
            'اسم الصنف',
            'الكمية الصافية المباعة',
            'صافي الإيراد (بدون ضريبة)',
            'التكلفة (COGS)',
            'مجمل الربح',
          ],
          rows: bundle.bestSellingProducts
              .map(
                (item) => [
                  item.sku,
                  '${item.productNameAr} (${item.variantNameAr})',
                  '${formatScaledQty(item.netSoldBaseQtyScaled)} ${item.baseUnitNameAr}',
                  formatMinorCurrency(item.netRevenueExclTaxMinor, currencyCode),
                  formatMinorCurrency(item.netCogsMinor, currencyCode),
                  formatMinorCurrency(
                    item.estimatedGrossProfitMinor,
                    currencyCode,
                  ),
                ],
              )
              .toList(),
        ),
        PrintableReportSection(
          sectionTitleAr: '4. ملخص المخزون، المشتريات، الورديات، والتحويلات',
          headersAr: const ['المؤشر التشغيلي', 'القيمة / العدد'],
          rows: [
            [
              'إجمالي تقييم المخزون الحالي (بالمتوسط المرجح)',
              formatMinorCurrency(
                inv.totalInventoryValuationMinor,
                currencyCode,
              ),
            ],
            [
              'عدد الأصناف منخفضة المخزون (تحت حد الطلب)',
              inv.lowStockItemsCount.toString(),
            ],
            [
              'صافي المشتريات المستلمة (شامل الضريبة)',
              formatMinorCurrency(pur.netPurchasesInclTaxMinor, currencyCode),
            ],
            [
              'إجمالي المصروفات النقدية المعتمدة',
              formatMinorCurrency(exp.totalActiveExpensesMinor, currencyCode),
            ],
            [
              'إجمالي الورديات (مفتوحة / مغلقة)',
              '${sh.totalShiftsCount} (${sh.openShiftsCount} مفتوحة / ${sh.closedShiftsCount} مغلقة)',
            ],
            [
              'صافي فروقات الصندوق في الورديات المغلقة',
              formatMinorCurrency(sh.netDiscrepancyMinor, currencyCode),
            ],
            [
              'التحويلات المخزنية المكتملة',
              '${tr.receivedCompletedCount} من أصل ${tr.totalTransfersCount}',
            ],
            [
              'إجمالي مرتجعات المبيعات / مرتجعات المشتريات',
              '${ret.salesReturnsCount} مبيعات / ${ret.purchaseReturnsCount} مشتريات',
            ],
            [
              'إجمالي ذمم العملاء الآجلة القائمة',
              formatMinorCurrency(
                bundle.customersReport.totalOutstandingReceivablesMinor,
                currencyCode,
              ),
            ],
            [
              'إجمالي الرواتب المصروفة / السلف القائمة للموظفين',
              '${formatMinorCurrency(bundle.employeesReport.totalSalariesPaidMinor, currencyCode)} / ${formatMinorCurrency(bundle.employeesReport.totalOutstandingAdvancesMinor, currencyCode)}',
            ],
          ],
        ),
        PrintableReportSection(
          sectionTitleAr: '5. تقرير العملاء والذمم الآجلة وسندات القبض',
          headersAr: const [
            'كود العميل',
            'اسم العميل',
            'فواتير الآجل',
            'إجمالي المبيعات الآجلة',
            'سندات القبض المحصلة',
            'الرصيد القائم حالياً',
            'الحد الائتماني',
          ],
          rows: bundle.customersReport.customerBreakdowns
              .map(
                (c) => [
                  c.customerCode,
                  c.nameAr,
                  c.creditInvoicesCount.toString(),
                  formatMinorCurrency(c.creditSalesNetMinor, currencyCode),
                  formatMinorCurrency(c.receiptsCollectedMinor, currencyCode),
                  formatMinorCurrency(c.currentBalanceMinor, currencyCode),
                  formatMinorCurrency(c.creditLimitMinor, currencyCode),
                ],
              )
              .toList(),
        ),
        PrintableReportSection(
          sectionTitleAr: '6. تقرير الموظفين والحضور والرواتب والسلفيات',
          headersAr: const [
            'كود الموظف',
            'اسم الموظف',
            'المسمى الوظيفي',
            'الراتب الأساسي',
            'أيام الحضور',
            'السلف المصروفة',
            'المكافآت / الخصومات',
            'الرواتب المسددة',
            'رصيد السلف القائم',
          ],
          rows: bundle.employeesReport.employeeBreakdowns
              .map(
                (e) => [
                  e.employeeCode,
                  e.fullName,
                  e.jobTitle,
                  formatMinorCurrency(e.salaryAmountMinor, currencyCode),
                  e.presentDaysCount.toString(),
                  formatMinorCurrency(e.advancesIssuedMinor, currencyCode),
                  '${formatMinorCurrency(e.bonusesPaidMinor, currencyCode)} / ${formatMinorCurrency(e.deductionsMinor, currencyCode)}',
                  formatMinorCurrency(e.salariesPaidMinor, currencyCode),
                  formatMinorCurrency(
                    e.currentAdvanceBalanceMinor,
                    currencyCode,
                  ),
                ],
              )
              .toList(),
        ),
      ],
    );
  }

  @override
  String exportBundleToCsv(
    ComprehensiveBusinessReportBundle bundle, {
    String currencyCode = 'SAR',
  }) {
    final buffer = StringBuffer('\uFEFF'); // UTF-8 BOM for Arabic Excel support
    final p = bundle.estimatedProfitReport;

    buffer.writeln('القسم,البند,القيمة ($currencyCode)');
    buffer.writeln(
      'ملخص الأرباح,إجمالي المبيعات قبل الخصم,${(p.grossSalesSubtotalMinor / 100.0).toStringAsFixed(2)}',
    );
    buffer.writeln(
      'ملخص الأرباح,إجمالي الخصومات,${(p.totalSalesDiscountsMinor / 100.0).toStringAsFixed(2)}',
    );
    buffer.writeln(
      'ملخص الأرباح,مرتجعات المبيعات بدون ضريبة,${(p.salesReturnsNetExclTaxMinor / 100.0).toStringAsFixed(2)}',
    );
    buffer.writeln(
      'ملخص الأرباح,صافي إيرادات المبيعات بدون ضريبة,${(p.netSalesRevenueExclTaxMinor / 100.0).toStringAsFixed(2)}',
    );
    buffer.writeln(
      'ملخص الأرباح,صافي تكلفة البضاعة المباعة (COGS),${(p.netCogsMinor / 100.0).toStringAsFixed(2)}',
    );
    buffer.writeln(
      'ملخص الأرباح,مجمل الربح التقديري,${(p.estimatedGrossProfitMinor / 100.0).toStringAsFixed(2)}',
    );
    buffer.writeln(
      'ملخص الأرباح,المصروفات النقدية التشغيلية,${(p.operatingCashExpensesMinor / 100.0).toStringAsFixed(2)}',
    );
    buffer.writeln(
      'ملخص الأرباح,الربح التشغيلي التقديري,${(p.estimatedOperatingProfitMinor / 100.0).toStringAsFixed(2)}',
    );

    for (final b in bundle.salesByBranch) {
      buffer.writeln(
        'مبيعات الفروع,${b.branchNameAr},${(b.netSalesExclTaxMinor / 100.0).toStringAsFixed(2)}',
      );
    }

    for (final item in bundle.bestSellingProducts) {
      buffer.writeln(
        'الأصناف الأكثر مبيعاً,${item.sku} - ${item.productNameAr},${(item.netRevenueExclTaxMinor / 100.0).toStringAsFixed(2)}',
      );
    }

    for (final c in bundle.customersReport.customerBreakdowns) {
      buffer.writeln(
        'ذمم العملاء,${c.customerCode} - ${c.nameAr},${(c.currentBalanceMinor / 100.0).toStringAsFixed(2)}',
      );
    }

    for (final e in bundle.employeesReport.employeeBreakdowns) {
      buffer.writeln(
        'رواتب وسلف الموظفين,${e.employeeCode} - ${e.fullName},${(e.salariesPaidMinor / 100.0).toStringAsFixed(2)}',
      );
    }

    return buffer.toString();
  }

  @override
  String exportBundleToJson(ComprehensiveBusinessReportBundle bundle) {
    final p = bundle.estimatedProfitReport;
    final map = <String, Object?>{
      'companyId': bundle.appliedFilter.companyId,
      'branchId': bundle.appliedFilter.branchId,
      'fromEpochMs': bundle.appliedFilter.fromEpochMs,
      'toEpochMs': bundle.appliedFilter.toEpochMs,
      'generatedAtEpochMs': bundle.generatedAtEpochMs,
      'costingMethod': {
        'code': p.costingDocumentation.methodCode,
        'titleAr': p.costingDocumentation.titleAr,
        'inventoryValuationFormulaAr':
            p.costingDocumentation.inventoryValuationFormulaAr,
        'cogsRecognitionFormulaAr':
            p.costingDocumentation.cogsRecognitionFormulaAr,
        'grossProfitFormulaAr': p.costingDocumentation.grossProfitFormulaAr,
      },
      'reconciliation': {
        'isFullyReconciled': bundle.reconciliationCheck.isFullyReconciled,
        'salesDailyReconciled':
            bundle.reconciliationCheck.isSalesDailyReconciledWithProfitReport,
        'salesBranchReconciled':
            bundle.reconciliationCheck.isSalesBranchReconciledWithProfitReport,
        'salesCashierReconciled':
            bundle.reconciliationCheck.isSalesCashierReconciledWithProfitReport,
        'returnsReconciled':
            bundle.reconciliationCheck.isReturnsReportReconciledWithProfitReport,
        'expensesReconciled':
            bundle.reconciliationCheck.isExpensesReportReconciledWithProfitReport,
      },
      'estimatedProfit': {
        'grossSalesSubtotalMinor': p.grossSalesSubtotalMinor,
        'totalSalesDiscountsMinor': p.totalSalesDiscountsMinor,
        'salesReturnsNetExclTaxMinor': p.salesReturnsNetExclTaxMinor,
        'netTaxPayableOnSalesMinor': p.netTaxPayableOnSalesMinor,
        'netSalesRevenueExclTaxMinor': p.netSalesRevenueExclTaxMinor,
        'grossCogsMinor': p.grossCogsMinor,
        'returnedMerchandiseCogsMinor': p.returnedMerchandiseCogsMinor,
        'netCogsMinor': p.netCogsMinor,
        'estimatedGrossProfitMinor': p.estimatedGrossProfitMinor,
        'grossMarginBps': p.grossMarginBps,
        'operatingCashExpensesMinor': p.operatingCashExpensesMinor,
        'estimatedOperatingProfitMinor': p.estimatedOperatingProfitMinor,
      },
      'customersSummary': {
        'totalActiveCustomersCount':
            bundle.customersReport.totalActiveCustomersCount,
        'customersWithBalanceCount':
            bundle.customersReport.customersWithBalanceCount,
        'totalCreditAndPartialSalesMinor':
            bundle.customersReport.totalCreditAndPartialSalesMinor,
        'totalReceiptsCollectedMinor':
            bundle.customersReport.totalReceiptsCollectedMinor,
        'totalOutstandingReceivablesMinor':
            bundle.customersReport.totalOutstandingReceivablesMinor,
      },
      'employeesSummary': {
        'totalActiveEmployeesCount':
            bundle.employeesReport.totalActiveEmployeesCount,
        'totalPresentRecordsCount':
            bundle.employeesReport.totalPresentRecordsCount,
        'totalAdvancesIssuedMinor':
            bundle.employeesReport.totalAdvancesIssuedMinor,
        'totalSalariesPaidMinor': bundle.employeesReport.totalSalariesPaidMinor,
        'totalOutstandingAdvancesMinor':
            bundle.employeesReport.totalOutstandingAdvancesMinor,
      },
      'counts': {
        'dailyBuckets': bundle.dailySales.length,
        'monthlyBuckets': bundle.monthlySales.length,
        'branches': bundle.salesByBranch.length,
        'cashiers': bundle.salesByCashier.length,
        'bestSellingProducts': bundle.bestSellingProducts.length,
        'currentStockItems':
            bundle.inventoryStockReport.currentStockItems.length,
        'lowStockItems': bundle.inventoryStockReport.lowStockItems.length,
        'shifts': bundle.shiftsReport.totalShiftsCount,
        'transfers': bundle.transfersReport.totalTransfersCount,
        'customers': bundle.customersReport.customerBreakdowns.length,
        'employees': bundle.employeesReport.employeeBreakdowns.length,
      },
    };
    return const JsonEncoder.withIndent('  ').convert(map);
  }
}

