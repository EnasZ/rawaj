/// Sprint 8 Domain Entities for Business Reports & Executive Dashboard.
///
/// All monetary figures are stored in integer minor currency units (Halalas/Fils,
/// 100 minor units = 1.00 major currency unit).
/// All quantities and conversion factors are scaled by `10,000` (`1.0000` = `10000`).
library;

/// Documents the exact accounting and inventory costing method used across
/// BizFlow for Inventory Valuation, Cost of Goods Sold (COGS), and Estimated Profit.
class CostingMethodDocumentation {
  final String methodCode;
  final String titleAr;
  final String titleEn;
  final String inventoryValuationFormulaAr;
  final String cogsRecognitionFormulaAr;
  final String grossProfitFormulaAr;
  final String operatingProfitSeparationRuleAr;

  const CostingMethodDocumentation({
    this.methodCode = 'MOVING_WEIGHTED_AVERAGE_WITH_HISTORICAL_SALE_SNAPSHOT',
    this.titleAr =
        'طريقة المتوسط المرجح المتحرك للمخزون والتكلفة التاريخية المثبتة عند البيع',
    this.titleEn =
        'Moving Weighted Average Inventory Costing with Historical Sale Line Snapshot',
    this.inventoryValuationFormulaAr =
        'تقييم المخزون الحالي = مجموع ((الكمية المتاحة بالوحدة الأساسية × المتوسط المرجح للتكلفة بالوحدة الأساسية) ÷ 10,000) لكل مستودع وصنف.',
    this.cogsRecognitionFormulaAr =
        'تكلفة البضاعة المباعة (COGS) = تثبيت تكلفة الوحدة الأساسية (unit_cost_minor_snapshot) لحظة إصدار فاتورة البيع × الكمية المباعة بالوحدة الأساسية، مطروحاً منها تكلفة البضاعة المرتجعة في مرتجعات المبيعات.',
    this.grossProfitFormulaAr =
        'مجمل الربح التقديري = صافي إيرادات المبيعات (بعد الخصومات والمرتجعات وبدون ضريبة القيمة المضافة) − صافي تكلفة البضاعة المباعة (Net COGS).',
    this.operatingProfitSeparationRuleAr =
        'لا يتم احتساب صافي الربح بطرح المصروفات النقدية من إجمالي المبيعات مباشرة؛ بل يُحتسب مجمل الربح أولاً بعد خصم تكلفة البضاعة المباعة والمرتجعات والخصومات والضرائب، ثم تُعرض المصروفات التشغيلية النقدية بشكل مستقل للوصول إلى الربح التشغيلي التقديري.',
  });
}

/// Filter parameters for querying Sprint 8 reports.
class ReportFilterQuery {
  final String companyId;
  final String? branchId;
  final String? warehouseId;
  final String? cashierUserId;
  final String? supplierId;
  final int? fromEpochMs;
  final int? toEpochMs;
  final int topProductsLimit;

  const ReportFilterQuery({
    required this.companyId,
    this.branchId,
    this.warehouseId,
    this.cashierUserId,
    this.supplierId,
    this.fromEpochMs,
    this.toEpochMs,
    this.topProductsLimit = 20,
  });

  ReportFilterQuery copyWith({
    String? companyId,
    String? branchId,
    bool clearBranchId = false,
    String? warehouseId,
    bool clearWarehouseId = false,
    String? cashierUserId,
    bool clearCashierUserId = false,
    String? supplierId,
    bool clearSupplierId = false,
    int? fromEpochMs,
    bool clearFromEpochMs = false,
    int? toEpochMs,
    bool clearToEpochMs = false,
    int? topProductsLimit,
  }) {
    return ReportFilterQuery(
      companyId: companyId ?? this.companyId,
      branchId: clearBranchId ? null : (branchId ?? this.branchId),
      warehouseId: clearWarehouseId ? null : (warehouseId ?? this.warehouseId),
      cashierUserId:
          clearCashierUserId ? null : (cashierUserId ?? this.cashierUserId),
      supplierId: clearSupplierId ? null : (supplierId ?? this.supplierId),
      fromEpochMs: clearFromEpochMs ? null : (fromEpochMs ?? this.fromEpochMs),
      toEpochMs: clearToEpochMs ? null : (toEpochMs ?? this.toEpochMs),
      topProductsLimit: topProductsLimit ?? this.topProductsLimit,
    );
  }
}

/// 1. Daily or Monthly Sales Bucket (`YYYY-MM-DD` or `YYYY-MM`).
class PeriodSalesBucketEntity {
  final String periodKey; // e.g. '2026-10-25' or '2026-10'
  final int salesInvoicesCount;
  final int returnInvoicesCount;
  final int voidedInvoicesCount;
  final int grossSalesMinor;
  final int discountsTotalMinor;
  final int salesReturnsGrossMinor;
  final int salesReturnsNetMinor;
  final int salesTaxMinor;
  final int returnsTaxMinor;
  final int netSalesInclTaxMinor;
  final int netSalesExclTaxMinor;
  final int netCogsMinor;
  final int estimatedGrossProfitMinor;

  const PeriodSalesBucketEntity({
    required this.periodKey,
    required this.salesInvoicesCount,
    required this.returnInvoicesCount,
    required this.voidedInvoicesCount,
    required this.grossSalesMinor,
    required this.discountsTotalMinor,
    required this.salesReturnsGrossMinor,
    required this.salesReturnsNetMinor,
    required this.salesTaxMinor,
    required this.returnsTaxMinor,
    required this.netSalesInclTaxMinor,
    required this.netSalesExclTaxMinor,
    required this.netCogsMinor,
    required this.estimatedGrossProfitMinor,
  });
}

/// 2. Sales by Branch Report Item.
class BranchSalesReportItem {
  final String branchId;
  final String branchCode;
  final String branchNameAr;
  final int salesCount;
  final int returnsCount;
  final int grossSalesMinor;
  final int discountsMinor;
  final int returnsNetMinor;
  final int netTaxMinor;
  final int netSalesInclTaxMinor;
  final int netSalesExclTaxMinor;
  final int netCogsMinor;
  final int estimatedGrossProfitMinor;

  const BranchSalesReportItem({
    required this.branchId,
    required this.branchCode,
    required this.branchNameAr,
    required this.salesCount,
    required this.returnsCount,
    required this.grossSalesMinor,
    required this.discountsMinor,
    required this.returnsNetMinor,
    required this.netTaxMinor,
    required this.netSalesInclTaxMinor,
    required this.netSalesExclTaxMinor,
    required this.netCogsMinor,
    required this.estimatedGrossProfitMinor,
  });
}

/// 3. Sales by Cashier Report Item.
class CashierSalesReportItem {
  final String cashierUserId;
  final String cashierNameAr;
  final int salesCount;
  final int returnsCount;
  final int voidedCount;
  final int grossSalesMinor;
  final int discountsMinor;
  final int returnsNetMinor;
  final int netSalesInclTaxMinor;
  final int netSalesExclTaxMinor;

  const CashierSalesReportItem({
    required this.cashierUserId,
    required this.cashierNameAr,
    required this.salesCount,
    required this.returnsCount,
    required this.voidedCount,
    required this.grossSalesMinor,
    required this.discountsMinor,
    required this.returnsNetMinor,
    required this.netSalesInclTaxMinor,
    required this.netSalesExclTaxMinor,
  });
}

/// 4. Best-Selling Products Report Item.
class BestSellingProductReportItem {
  final String productId;
  final String variantId;
  final String sku;
  final String productNameAr;
  final String variantNameAr;
  final String baseUnitNameAr;
  final int grossSoldBaseQtyScaled;
  final int returnedBaseQtyScaled;
  final int netSoldBaseQtyScaled;
  final int grossRevenueMinor;
  final int totalDiscountsMinor;
  final int netRevenueExclTaxMinor;
  final int netRevenueInclTaxMinor;
  final int netCogsMinor;
  final int estimatedGrossProfitMinor;

  const BestSellingProductReportItem({
    required this.productId,
    required this.variantId,
    required this.sku,
    required this.productNameAr,
    required this.variantNameAr,
    required this.baseUnitNameAr,
    required this.grossSoldBaseQtyScaled,
    required this.returnedBaseQtyScaled,
    required this.netSoldBaseQtyScaled,
    required this.grossRevenueMinor,
    required this.totalDiscountsMinor,
    required this.netRevenueExclTaxMinor,
    required this.netRevenueInclTaxMinor,
    required this.netCogsMinor,
    required this.estimatedGrossProfitMinor,
  });

  double get netSoldBaseQuantity => netSoldBaseQtyScaled / 10000.0;
}

/// 5 & 6. Current Stock and Low-Stock Item Row.
class StockReportItemEntity {
  final String branchId;
  final String branchNameAr;
  final String warehouseId;
  final String warehouseNameAr;
  final String productId;
  final String variantId;
  final String sku;
  final String productNameAr;
  final String variantNameAr;
  final String unitNameAr;
  final int quantityOnHandScaled;
  final int reservedQuantityScaled;
  final int availableQuantityScaled;
  final int reorderLevelScaled;
  final int weightedAvgCostScaled;
  final int inventoryValueMinor;
  final bool isBelowReorderLevel;

  const StockReportItemEntity({
    required this.branchId,
    required this.branchNameAr,
    required this.warehouseId,
    required this.warehouseNameAr,
    required this.productId,
    required this.variantId,
    required this.sku,
    required this.productNameAr,
    required this.variantNameAr,
    required this.unitNameAr,
    required this.quantityOnHandScaled,
    required this.reservedQuantityScaled,
    required this.availableQuantityScaled,
    required this.reorderLevelScaled,
    required this.weightedAvgCostScaled,
    required this.inventoryValueMinor,
    required this.isBelowReorderLevel,
  });

  double get quantityOnHand => quantityOnHandScaled / 10000.0;
  double get reorderLevel => reorderLevelScaled / 10000.0;
  int get deficitScaled => isBelowReorderLevel
      ? (reorderLevelScaled - quantityOnHandScaled)
      : 0;
}

/// Aggregated Inventory Valuation & Stock Summary (Reports 5 & 6).
class InventoryStockReportSummaryEntity {
  final int totalSkuVariantsTracked;
  final int lowStockItemsCount;
  final int outOfStockItemsCount;
  final int totalInventoryValuationMinor;
  final List<StockReportItemEntity> currentStockItems;
  final List<StockReportItemEntity> lowStockItems;

  const InventoryStockReportSummaryEntity({
    required this.totalSkuVariantsTracked,
    required this.lowStockItemsCount,
    required this.outOfStockItemsCount,
    required this.totalInventoryValuationMinor,
    required this.currentStockItems,
    required this.lowStockItems,
  });
}

/// 7. Purchases Report Summary & Supplier Breakdown.
class SupplierPurchaseBreakdownItem {
  final String supplierId;
  final String supplierNameAr;
  final int receivedInvoicesCount;
  final int returnInvoicesCount;
  final int grossPurchasesMinor;
  final int purchaseReturnsMinor;
  final int netPurchasesMinor;
  final int paidAmountMinor;
  final int currentBalanceMinor;

  const SupplierPurchaseBreakdownItem({
    required this.supplierId,
    required this.supplierNameAr,
    required this.receivedInvoicesCount,
    required this.returnInvoicesCount,
    required this.grossPurchasesMinor,
    required this.purchaseReturnsMinor,
    required this.netPurchasesMinor,
    required this.paidAmountMinor,
    required this.currentBalanceMinor,
  });
}

class PurchasesReportSummaryEntity {
  final int draftPurchaseInvoicesCount;
  final int receivedPurchaseInvoicesCount;
  final int purchaseReturnInvoicesCount;
  final int grossReceivedSubtotalMinor;
  final int totalPurchaseDiscountsMinor;
  final int totalAdditionalLandedCostsMinor;
  final int totalPurchaseTaxMinor;
  final int grossReceivedNetTotalMinor;
  final int purchaseReturnsNetTotalMinor;
  final int netPurchasesInclTaxMinor;
  final int netPurchasesExclTaxMinor;
  final int totalPaidOnInvoicesMinor;
  final List<SupplierPurchaseBreakdownItem> supplierBreakdowns;

  const PurchasesReportSummaryEntity({
    required this.draftPurchaseInvoicesCount,
    required this.receivedPurchaseInvoicesCount,
    required this.purchaseReturnInvoicesCount,
    required this.grossReceivedSubtotalMinor,
    required this.totalPurchaseDiscountsMinor,
    required this.totalAdditionalLandedCostsMinor,
    required this.totalPurchaseTaxMinor,
    required this.grossReceivedNetTotalMinor,
    required this.purchaseReturnsNetTotalMinor,
    required this.netPurchasesInclTaxMinor,
    required this.netPurchasesExclTaxMinor,
    required this.totalPaidOnInvoicesMinor,
    required this.supplierBreakdowns,
  });
}

/// 8. Expenses Report Summary & Category Breakdown.
class ExpenseCategoryBreakdownItem {
  final String categoryId;
  final String categoryNameAr;
  final int activeExpensesCount;
  final int reversedExpensesCount;
  final int activeAmountMinor;
  final int reversedAmountMinor;

  const ExpenseCategoryBreakdownItem({
    required this.categoryId,
    required this.categoryNameAr,
    required this.activeExpensesCount,
    required this.reversedExpensesCount,
    required this.activeAmountMinor,
    required this.reversedAmountMinor,
  });
}

class ExpensesReportSummaryEntity {
  final int activeExpensesCount;
  final int reversedExpensesCount;
  final int totalActiveExpensesMinor;
  final int totalReversedExpensesMinor;
  final List<ExpenseCategoryBreakdownItem> categoryBreakdowns;

  const ExpensesReportSummaryEntity({
    required this.activeExpensesCount,
    required this.reversedExpensesCount,
    required this.totalActiveExpensesMinor,
    required this.totalReversedExpensesMinor,
    required this.categoryBreakdowns,
  });
}

/// 9. Shift Summaries Report.
class ShiftReportRowEntity {
  final String shiftId;
  final String shiftNumber;
  final String branchId;
  final String branchNameAr;
  final String cashierUserId;
  final String cashierNameAr;
  final String status; // 'OPEN' | 'CLOSED'
  final int openingCashMinor;
  final int expectedCashMinor;
  final int? countedCashMinor;
  final int? discrepancyMinor;
  final String discrepancyStatus; // 'NONE' | 'SHORTAGE' | 'OVERAGE' | 'REVIEWED'
  final int openedAtEpochMs;
  final int? closedAtEpochMs;

  const ShiftReportRowEntity({
    required this.shiftId,
    required this.shiftNumber,
    required this.branchId,
    required this.branchNameAr,
    required this.cashierUserId,
    required this.cashierNameAr,
    required this.status,
    required this.openingCashMinor,
    required this.expectedCashMinor,
    this.countedCashMinor,
    this.discrepancyMinor,
    required this.discrepancyStatus,
    required this.openedAtEpochMs,
    this.closedAtEpochMs,
  });
}

class ShiftsReportSummaryEntity {
  final int totalShiftsCount;
  final int openShiftsCount;
  final int closedShiftsCount;
  final int totalOpeningCashMinor;
  final int totalExpectedCashMinor;
  final int totalCountedCashMinor;
  final int totalShortageMinor; // negative sum or absolute shortage
  final int totalOverageMinor;
  final int netDiscrepancyMinor;
  final List<ShiftReportRowEntity> shifts;

  const ShiftsReportSummaryEntity({
    required this.totalShiftsCount,
    required this.openShiftsCount,
    required this.closedShiftsCount,
    required this.totalOpeningCashMinor,
    required this.totalExpectedCashMinor,
    required this.totalCountedCashMinor,
    required this.totalShortageMinor,
    required this.totalOverageMinor,
    required this.netDiscrepancyMinor,
    required this.shifts,
  });
}

/// 10. Inventory Transfers Report.
class TransferReportRowEntity {
  final String transferId;
  final String transferNumber;
  final String sourceBranchId;
  final String sourceBranchNameAr;
  final String sourceWarehouseId;
  final String sourceWarehouseNameAr;
  final String destinationBranchId;
  final String destinationBranchNameAr;
  final String destinationWarehouseId;
  final String destinationWarehouseNameAr;
  final String status; // 'DRAFT' | 'DISPATCHED' | 'RECEIVED' | 'CANCELLED'
  final int lineItemsCount;
  final int totalBaseQuantityScaled;
  final int totalTransferCostMinor;
  final int createdAtEpochMs;
  final int? dispatchedAtEpochMs;
  final int? receivedAtEpochMs;

  const TransferReportRowEntity({
    required this.transferId,
    required this.transferNumber,
    required this.sourceBranchId,
    required this.sourceBranchNameAr,
    required this.sourceWarehouseId,
    required this.sourceWarehouseNameAr,
    required this.destinationBranchId,
    required this.destinationBranchNameAr,
    required this.destinationWarehouseId,
    required this.destinationWarehouseNameAr,
    required this.status,
    required this.lineItemsCount,
    required this.totalBaseQuantityScaled,
    required this.totalTransferCostMinor,
    required this.createdAtEpochMs,
    this.dispatchedAtEpochMs,
    this.receivedAtEpochMs,
  });
}

class InventoryTransfersReportSummaryEntity {
  final int totalTransfersCount;
  final int draftCount;
  final int dispatchedInTransitCount;
  final int receivedCompletedCount;
  final int cancelledCount;
  final int totalTransferredValueMinor;
  final List<TransferReportRowEntity> transfers;

  const InventoryTransfersReportSummaryEntity({
    required this.totalTransfersCount,
    required this.draftCount,
    required this.dispatchedInTransitCount,
    required this.receivedCompletedCount,
    required this.cancelledCount,
    required this.totalTransferredValueMinor,
    required this.transfers,
  });
}

/// 11. Returns Report (POS Sales Returns & Supplier Purchase Returns).
class ReturnTransactionRowEntity {
  final String id;
  final String documentNumber;
  final String returnType; // 'SALES_RETURN' | 'PURCHASE_RETURN'
  final String? originalInvoiceId;
  final String branchId;
  final String branchNameAr;
  final String actorNameAr;
  final int subtotalMinor;
  final int discountMinor;
  final int taxMinor;
  final int netTotalMinor;
  final int costImpactMinor;
  final int createdAtEpochMs;

  const ReturnTransactionRowEntity({
    required this.id,
    required this.documentNumber,
    required this.returnType,
    this.originalInvoiceId,
    required this.branchId,
    required this.branchNameAr,
    required this.actorNameAr,
    required this.subtotalMinor,
    required this.discountMinor,
    required this.taxMinor,
    required this.netTotalMinor,
    required this.costImpactMinor,
    required this.createdAtEpochMs,
  });
}

class ReturnsReportSummaryEntity {
  final int salesReturnsCount;
  final int salesReturnsGrossMinor;
  final int salesReturnsTaxMinor;
  final int salesReturnsNetInclTaxMinor;
  final int salesReturnsNetExclTaxMinor;
  final int salesReturnsCogsRecoveredMinor;
  final int purchaseReturnsCount;
  final int purchaseReturnsGrossMinor;
  final int purchaseReturnsTaxMinor;
  final int purchaseReturnsNetInclTaxMinor;
  final int purchaseReturnsNetExclTaxMinor;
  final List<ReturnTransactionRowEntity> returnTransactions;

  const ReturnsReportSummaryEntity({
    required this.salesReturnsCount,
    required this.salesReturnsGrossMinor,
    required this.salesReturnsTaxMinor,
    required this.salesReturnsNetInclTaxMinor,
    required this.salesReturnsNetExclTaxMinor,
    required this.salesReturnsCogsRecoveredMinor,
    required this.purchaseReturnsCount,
    required this.purchaseReturnsGrossMinor,
    required this.purchaseReturnsTaxMinor,
    required this.purchaseReturnsNetInclTaxMinor,
    required this.purchaseReturnsNetExclTaxMinor,
    required this.returnTransactions,
  });
}

/// 12. Estimated Gross Profit & Operating Profit Report.
///
/// Explicitly separates:
/// 1) Gross Sales (before discounts & returns)
/// 2) Line & Invoice Discounts
/// 3) Sales Returns
/// 4) Output VAT / Sales Tax
/// 5) Net Sales Revenue (Excl. Tax)
/// 6) Gross COGS (from historical unit_cost_minor_snapshot on sale lines)
/// 7) Returned COGS (from return lines)
/// 8) Net Cost of Goods Sold (Net COGS)
/// 9) Estimated Gross Profit = Net Sales Revenue (Excl. Tax) - Net COGS
/// 10) Operating Cash Expenses (active, non-reversed cash_expenses)
/// 11) Estimated Operating Profit = Estimated Gross Profit - Operating Cash Expenses
/// Estimated profit for one product category over the report period.
///
/// Revenue and cost use the same line-level snapshot cost as the overall profit
/// report, so the categories add up to it: a sale line adds, a return line
/// subtracts.
class CategoryProfitReportItem {
  final String categoryId;
  final String categoryNameAr;
  final int netRevenueInclTaxMinor;
  final int netRevenueExclTaxMinor;
  final int netCogsMinor;
  final int estimatedGrossProfitMinor;
  final int marginBps;
  final int soldBaseQtyScaled;
  final int lineCount;

  const CategoryProfitReportItem({
    required this.categoryId,
    required this.categoryNameAr,
    required this.netRevenueInclTaxMinor,
    required this.netRevenueExclTaxMinor,
    required this.netCogsMinor,
    required this.estimatedGrossProfitMinor,
    required this.marginBps,
    required this.soldBaseQtyScaled,
    required this.lineCount,
  });

  /// Builds a row from raw totals: profit and margin are derived here only, so
  /// the report and any future caller cannot disagree on the arithmetic.
  factory CategoryProfitReportItem.fromTotals({
    required String categoryId,
    required String categoryNameAr,
    required int netRevenueInclTaxMinor,
    required int netRevenueExclTaxMinor,
    required int netCogsMinor,
    required int soldBaseQtyScaled,
    required int lineCount,
  }) {
    final profit = netRevenueExclTaxMinor - netCogsMinor;
    return CategoryProfitReportItem(
      categoryId: categoryId,
      categoryNameAr: categoryNameAr,
      netRevenueInclTaxMinor: netRevenueInclTaxMinor,
      netRevenueExclTaxMinor: netRevenueExclTaxMinor,
      netCogsMinor: netCogsMinor,
      estimatedGrossProfitMinor: profit,
      marginBps: netRevenueExclTaxMinor > 0
          ? (profit * 10000) ~/ netRevenueExclTaxMinor
          : 0,
      soldBaseQtyScaled: soldBaseQtyScaled,
      lineCount: lineCount,
    );
  }

  double get marginPercent => marginBps / 100.0;

  /// Quantity in whole base units, for display.
  String get quantityLabel => (soldBaseQtyScaled / 10000).toStringAsFixed(3);
}

class EstimatedProfitReportEntity {
  final CostingMethodDocumentation costingDocumentation;
  final int grossSalesSubtotalMinor;
  final int salesLineDiscountsMinor;
  final int salesInvoiceDiscountsMinor;
  final int totalSalesDiscountsMinor;
  final int salesTaxCollectedMinor;
  final int grossSalesNetInclTaxMinor;
  final int grossSalesNetExclTaxMinor;

  final int salesReturnsSubtotalMinor;
  final int salesReturnsDiscountsMinor;
  final int salesReturnsTaxRefundedMinor;
  final int salesReturnsNetInclTaxMinor;
  final int salesReturnsNetExclTaxMinor;

  final int netSalesRevenueInclTaxMinor;
  final int netTaxPayableOnSalesMinor;
  final int netSalesRevenueExclTaxMinor;

  final int grossCogsMinor;
  final int returnedMerchandiseCogsMinor;
  final int netCogsMinor;

  final int estimatedGrossProfitMinor;
  final int grossMarginBps; // Basis points (e.g., 2500 = 25.00%)

  final int operatingCashExpensesMinor;
  final int estimatedOperatingProfitMinor;
  final int operatingMarginBps;

  /// Profit split by product category, biggest profit first.
  final List<CategoryProfitReportItem> profitByCategory;

  const EstimatedProfitReportEntity({
    this.costingDocumentation = const CostingMethodDocumentation(),
    required this.grossSalesSubtotalMinor,
    required this.salesLineDiscountsMinor,
    required this.salesInvoiceDiscountsMinor,
    required this.totalSalesDiscountsMinor,
    required this.salesTaxCollectedMinor,
    required this.grossSalesNetInclTaxMinor,
    required this.grossSalesNetExclTaxMinor,
    required this.salesReturnsSubtotalMinor,
    required this.salesReturnsDiscountsMinor,
    required this.salesReturnsTaxRefundedMinor,
    required this.salesReturnsNetInclTaxMinor,
    required this.salesReturnsNetExclTaxMinor,
    required this.netSalesRevenueInclTaxMinor,
    required this.netTaxPayableOnSalesMinor,
    required this.netSalesRevenueExclTaxMinor,
    required this.grossCogsMinor,
    required this.returnedMerchandiseCogsMinor,
    required this.netCogsMinor,
    required this.estimatedGrossProfitMinor,
    required this.grossMarginBps,
    required this.operatingCashExpensesMinor,
    required this.estimatedOperatingProfitMinor,
    required this.operatingMarginBps,
    this.profitByCategory = const [],
  });

  double get grossMarginPercent => grossMarginBps / 100.0;
  double get operatingMarginPercent => operatingMarginBps / 100.0;
}

/// Reconciliation Verification Status across all reports in the bundle.
class ReportReconciliationCheckEntity {
  final bool isSalesDailyReconciledWithProfitReport;
  final bool isSalesBranchReconciledWithProfitReport;
  final bool isSalesCashierReconciledWithProfitReport;
  final bool isReturnsReportReconciledWithProfitReport;
  final bool isExpensesReportReconciledWithProfitReport;

  const ReportReconciliationCheckEntity({
    required this.isSalesDailyReconciledWithProfitReport,
    required this.isSalesBranchReconciledWithProfitReport,
    required this.isSalesCashierReconciledWithProfitReport,
    required this.isReturnsReportReconciledWithProfitReport,
    required this.isExpensesReportReconciledWithProfitReport,
  });

  bool get isFullyReconciled =>
      isSalesDailyReconciledWithProfitReport &&
      isSalesBranchReconciledWithProfitReport &&
      isSalesCashierReconciledWithProfitReport &&
      isReturnsReportReconciledWithProfitReport &&
      isExpensesReportReconciledWithProfitReport;
}

/// ============================================================================
/// REPORT 13: CUSTOMERS, CREDIT SALES & RECEIVABLES SUMMARY
/// ============================================================================
class CustomerReceivableReportRow {
  final String customerId;
  final String customerCode;
  final String nameAr;
  final int creditInvoicesCount;
  final int creditSalesNetMinor;
  final int receiptsCount;
  final int receiptsCollectedMinor;
  final int currentBalanceMinor;
  final int creditLimitMinor;

  const CustomerReceivableReportRow({
    required this.customerId,
    required this.customerCode,
    required this.nameAr,
    required this.creditInvoicesCount,
    required this.creditSalesNetMinor,
    required this.receiptsCount,
    required this.receiptsCollectedMinor,
    required this.currentBalanceMinor,
    required this.creditLimitMinor,
  });

  bool get isOverCreditLimit =>
      creditLimitMinor > 0 && currentBalanceMinor > creditLimitMinor;
}

class CustomersReportSummaryEntity {
  final int totalActiveCustomersCount;
  final int customersWithBalanceCount;
  final int overCreditLimitCount;
  final int creditInvoicesCount;
  final int partialPaymentInvoicesCount;
  final int overdueInvoicesCount;
  final int overdueAmountMinor;
  final int dueTodayInvoicesCount;
  final int totalCreditAndPartialSalesMinor;
  final int totalInitialPaidOnPartialMinor;
  final int totalReceiptsCollectedMinor;
  final int totalOutstandingReceivablesMinor;
  final List<CustomerReceivableReportRow> customerBreakdowns;

  const CustomersReportSummaryEntity({
    required this.totalActiveCustomersCount,
    required this.customersWithBalanceCount,
    required this.overCreditLimitCount,
    required this.creditInvoicesCount,
    required this.partialPaymentInvoicesCount,
    this.overdueInvoicesCount = 0,
    this.overdueAmountMinor = 0,
    this.dueTodayInvoicesCount = 0,
    required this.totalCreditAndPartialSalesMinor,
    required this.totalInitialPaidOnPartialMinor,
    required this.totalReceiptsCollectedMinor,
    required this.totalOutstandingReceivablesMinor,
    required this.customerBreakdowns,
  });

  const CustomersReportSummaryEntity.empty()
      : totalActiveCustomersCount = 0,
        customersWithBalanceCount = 0,
        overCreditLimitCount = 0,
        creditInvoicesCount = 0,
        partialPaymentInvoicesCount = 0,
        overdueInvoicesCount = 0,
        overdueAmountMinor = 0,
        dueTodayInvoicesCount = 0,
        totalCreditAndPartialSalesMinor = 0,
        totalInitialPaidOnPartialMinor = 0,
        totalReceiptsCollectedMinor = 0,
        totalOutstandingReceivablesMinor = 0,
        customerBreakdowns = const [];
}

/// ============================================================================
/// REPORT 14: EMPLOYEES, ATTENDANCE, ADVANCES & PAYROLL SUMMARY
/// ============================================================================
class EmployeePayrollReportRow {
  final String employeeId;
  final String employeeCode;
  final String fullName;
  final String jobTitle;
  final int salaryAmountMinor;
  final int presentDaysCount;
  final int absentDaysCount;
  final int totalWorkedMinutes;
  final int advancesIssuedMinor;
  final int bonusesPaidMinor;
  final int deductionsMinor;
  final int salariesPaidMinor;
  final int currentAdvanceBalanceMinor;
  final int commissionEarnedMinor;

  const EmployeePayrollReportRow({
    required this.employeeId,
    required this.employeeCode,
    required this.fullName,
    required this.jobTitle,
    required this.salaryAmountMinor,
    required this.presentDaysCount,
    required this.absentDaysCount,
    required this.totalWorkedMinutes,
    required this.advancesIssuedMinor,
    required this.bonusesPaidMinor,
    required this.deductionsMinor,
    required this.salariesPaidMinor,
    required this.currentAdvanceBalanceMinor,
    this.commissionEarnedMinor = 0,
  });

  /// Salary + commission - advances - deductions + bonuses: what the employee
  /// is actually owed for the period.
  int get netPayableMinor =>
      salaryAmountMinor +
      commissionEarnedMinor +
      bonusesPaidMinor -
      advancesIssuedMinor -
      deductionsMinor;
}

class EmployeesReportSummaryEntity {
  final int totalActiveEmployeesCount;
  final int totalPresentRecordsCount;
  final int totalAbsentRecordsCount;
  final int totalAdvancesIssuedMinor;
  final int totalBonusesPaidMinor;
  final int totalDeductionsMinor;
  final int totalSalariesPaidMinor;
  final int totalOutstandingAdvancesMinor;
  final int totalCommissionEarnedMinor;
  final List<EmployeePayrollReportRow> employeeBreakdowns;

  const EmployeesReportSummaryEntity({
    required this.totalActiveEmployeesCount,
    required this.totalPresentRecordsCount,
    required this.totalAbsentRecordsCount,
    required this.totalAdvancesIssuedMinor,
    required this.totalBonusesPaidMinor,
    required this.totalDeductionsMinor,
    required this.totalSalariesPaidMinor,
    required this.totalOutstandingAdvancesMinor,
    this.totalCommissionEarnedMinor = 0,
    required this.employeeBreakdowns,
  });

  const EmployeesReportSummaryEntity.empty()
      : totalActiveEmployeesCount = 0,
        totalPresentRecordsCount = 0,
        totalAbsentRecordsCount = 0,
        totalAdvancesIssuedMinor = 0,
        totalBonusesPaidMinor = 0,
        totalDeductionsMinor = 0,
        totalSalariesPaidMinor = 0,
        totalOutstandingAdvancesMinor = 0,
        totalCommissionEarnedMinor = 0,
        employeeBreakdowns = const [];
}

/// Master Bundle containing all 14 RAWAJ Reports + Reconciliation Verification.
class ComprehensiveBusinessReportBundle {
  final ReportFilterQuery appliedFilter;
  final int generatedAtEpochMs;
  final List<PeriodSalesBucketEntity> dailySales;
  final List<PeriodSalesBucketEntity> monthlySales;
  final List<BranchSalesReportItem> salesByBranch;
  final List<CashierSalesReportItem> salesByCashier;
  final List<BestSellingProductReportItem> bestSellingProducts;
  final InventoryStockReportSummaryEntity inventoryStockReport;
  final PurchasesReportSummaryEntity purchasesReport;
  final ExpensesReportSummaryEntity expensesReport;
  final ShiftsReportSummaryEntity shiftsReport;
  final InventoryTransfersReportSummaryEntity transfersReport;
  final ReturnsReportSummaryEntity returnsReport;
  final EstimatedProfitReportEntity estimatedProfitReport;
  final CustomersReportSummaryEntity customersReport;
  final EmployeesReportSummaryEntity employeesReport;
  final ReportReconciliationCheckEntity reconciliationCheck;

  const ComprehensiveBusinessReportBundle({
    required this.appliedFilter,
    required this.generatedAtEpochMs,
    required this.dailySales,
    required this.monthlySales,
    required this.salesByBranch,
    required this.salesByCashier,
    required this.bestSellingProducts,
    required this.inventoryStockReport,
    required this.purchasesReport,
    required this.expensesReport,
    required this.shiftsReport,
    required this.transfersReport,
    required this.returnsReport,
    required this.estimatedProfitReport,
    this.customersReport = const CustomersReportSummaryEntity.empty(),
    this.employeesReport = const EmployeesReportSummaryEntity.empty(),
    required this.reconciliationCheck,
  });
}

