import 'package:drift/drift.dart';
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/entities/report_entities.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/repositories/i_reports_repository.dart';

class ReportsRepositoryImpl implements IReportsRepository {
  final AppDatabase _db;

  const ReportsRepositoryImpl(this._db);

  @override
  CostingMethodDocumentation getCostingMethodDocumentation() {
    return const CostingMethodDocumentation();
  }

  /// Builds a SQL clause and binds parameters to enforce branch-level access control.
  ({String sqlClause, List<Variable<Object>> vars}) _buildBranchFilter({
    required String columnExpression,
    required AccessContext accessContext,
    required String? requestedBranchId,
  }) {
    if (requestedBranchId != null && requestedBranchId.trim().isNotEmpty) {
      return (
        sqlClause: ' AND $columnExpression = ? ',
        vars: [Variable<String>(requestedBranchId.trim())],
      );
    }
    if (accessContext.isOwner) {
      return (sqlClause: '', vars: const []);
    }
    final branches = accessContext.permittedBranchIds.toList();
    final placeholders = List.filled(branches.length, '?').join(', ');
    return (
      sqlClause: ' AND $columnExpression IN ($placeholders) ',
      vars: branches.map((b) => Variable<String>(b)).toList(),
    );
  }

  String _formatDayKey(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _formatMonthKey(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    return '$y-$m';
  }

  @override
  Future<Either<Failure, ComprehensiveBusinessReportBundle>>
      generateComprehensiveReportBundle({
    required AccessContext accessContext,
    required ReportFilterQuery filter,
  }) async {
    try {
      // 1. Enforce Company & Branch Authorization + Report Permission
      final Either<Failure, Unit> authCheck;
      if (filter.branchId != null && filter.branchId!.trim().isNotEmpty) {
        authCheck = AuthorizationGuard.checkBranchPermission(
          context: accessContext,
          targetCompanyId: filter.companyId,
          targetBranchId: filter.branchId!.trim(),
          requiredPermission: PermissionKeys.accountingViewReports,
        );
      } else {
        authCheck = AuthorizationGuard.checkCompanyPermission(
          context: accessContext,
          targetCompanyId: filter.companyId,
          requiredPermission: PermissionKeys.accountingViewReports,
        );
      }
      if (authCheck.isLeft()) {
        return Left(authCheck.getLeft().toNullable()!);
      }

      if (!accessContext.isOwner && accessContext.permittedBranchIds.isEmpty) {
        return const Left(
          TenantIsolationFailure(
            messageAr: 'لا توجد فروع مخصصة للمستخدم لعرض التقارير.',
            messageEn: 'User has no permitted branches to view reports.',
          ),
        );
      }

      if (filter.fromEpochMs != null &&
          filter.toEpochMs != null &&
          filter.fromEpochMs! > filter.toEpochMs!) {
        return const Left(
          ValidationFailure(
            code: 'ERR_INVALID_DATE_RANGE',
            messageAr: 'تاريخ البداية يجب أن يكون قبل أو مساوياً لتاريخ النهاية.',
            messageEn: 'Start date must be before or equal to end date.',
          ),
        );
      }

      final companyId = filter.companyId;

      // =======================================================================
      // SECTION A: SALES INVOICES & LINES (Reports 1, 2, 3, 4, 11-Sales, 12)
      // =======================================================================
      final salesBranchFilter = _buildBranchFilter(
        columnExpression: 'i.branch_id',
        accessContext: accessContext,
        requestedBranchId: filter.branchId,
      );

      final salesWhereBuffer = StringBuffer(
        ' WHERE i.company_id = ? ${salesBranchFilter.sqlClause} ',
      );
      final salesVars = <Variable<Object>>[
        Variable<String>(companyId),
        ...salesBranchFilter.vars,
      ];

      if (filter.warehouseId != null && filter.warehouseId!.trim().isNotEmpty) {
        salesWhereBuffer.write(' AND i.warehouse_id = ? ');
        salesVars.add(Variable<String>(filter.warehouseId!.trim()));
      }
      if (filter.cashierUserId != null &&
          filter.cashierUserId!.trim().isNotEmpty) {
        salesWhereBuffer.write(' AND i.cashier_user_id = ? ');
        salesVars.add(Variable<String>(filter.cashierUserId!.trim()));
      }
      if (filter.fromEpochMs != null) {
        salesWhereBuffer.write(' AND i.created_at >= ? ');
        salesVars.add(Variable<int>(filter.fromEpochMs!));
      }
      if (filter.toEpochMs != null) {
        salesWhereBuffer.write(' AND i.created_at <= ? ');
        salesVars.add(Variable<int>(filter.toEpochMs!));
      }

      final invoicesRows = await _db.customSelect(
        '''
        SELECT
          i.id,
          i.branch_id,
          b.code AS branch_code,
          b.name_ar AS branch_name_ar,
          i.warehouse_id,
          i.invoice_number,
          i.invoice_type,
          i.status,
          i.original_invoice_id,
          i.cashier_user_id,
          i.cashier_name_snapshot,
          i.subtotal_minor,
          i.line_discounts_total_minor,
          i.invoice_discount_minor,
          i.tax_total_minor,
          i.net_total_minor,
          i.created_at
        FROM sales_invoices i
        INNER JOIN branches b
          ON b.company_id = i.company_id AND b.id = i.branch_id
        ${salesWhereBuffer.toString()}
        ORDER BY i.created_at ASC
        ''',
        variables: salesVars,
      ).get();

      final linesRows = await _db.customSelect(
        '''
        SELECT
          l.id,
          l.invoice_id,
          l.product_id,
          l.variant_id,
          l.product_sku_snapshot,
          l.product_name_ar_snapshot,
          l.variant_name_ar_snapshot,
          l.base_quantity_scaled,
          l.unit_cost_minor_snapshot,
          l.line_gross_minor,
          l.line_discount_minor,
          l.allocated_invoice_discount_minor,
          l.line_tax_minor,
          l.line_net_minor,
          i.invoice_type,
          i.status,
          p.category_id,
          IFNULL(c.name_ar, 'بدون تصنيف') AS category_name_ar,
          IFNULL(u.name_ar, l.unit_name_ar_snapshot) AS base_unit_name_ar
        FROM sales_invoice_lines l
        INNER JOIN sales_invoices i
          ON i.company_id = l.company_id AND i.id = l.invoice_id
        LEFT JOIN products p
          ON p.company_id = l.company_id AND p.id = l.product_id
        LEFT JOIN categories c
          ON c.company_id = p.company_id AND c.id = p.category_id
        LEFT JOIN units_of_measure u
          ON u.company_id = p.company_id AND u.id = p.base_unit_id
        ${salesWhereBuffer.toString()}
        ''',
        variables: salesVars,
      ).get();

      // Pre-compute line COGS per invoiceId, and aggregate product performance
      final invoiceCogsMap = <String, int>{};
      final productAggMap = <String, _ProductSalesAccumulator>{};
      final categoryAggMap = <String, _CategoryProfitAccumulator>{};

      for (final row in linesRows) {
        final status = row.read<String>('status');
        if (status == 'VOIDED') {
          continue;
        }
        final invoiceId = row.read<String>('invoice_id');
        final invoiceType = row.read<String>('invoice_type');
        final baseQtyScaled = row.read<int>('base_quantity_scaled');
        final unitCostSnapshot = row.read<int>('unit_cost_minor_snapshot');
        final lineCogsMinor =
            ((baseQtyScaled * unitCostSnapshot) + 5000) ~/ 10000;

        invoiceCogsMap[invoiceId] =
            (invoiceCogsMap[invoiceId] ?? 0) + lineCogsMinor;

        final variantId = row.read<String>('variant_id');
        final acc = productAggMap.putIfAbsent(
          variantId,
          () => _ProductSalesAccumulator(
            productId: row.read<String>('product_id'),
            variantId: variantId,
            sku: row.read<String>('product_sku_snapshot'),
            productNameAr: row.read<String>('product_name_ar_snapshot'),
            variantNameAr: row.read<String>('variant_name_ar_snapshot'),
            baseUnitNameAr: row.read<String>('base_unit_name_ar'),
          ),
        );

        final lineGross = row.read<int>('line_gross_minor');
        final lineDisc = row.read<int>('line_discount_minor') +
            row.read<int>('allocated_invoice_discount_minor');
        final lineTax = row.read<int>('line_tax_minor');
        final lineNetInclTax = row.read<int>('line_net_minor');
        final lineNetExclTax = lineNetInclTax - lineTax;

        if (invoiceType == 'SALE') {
          acc.grossSoldBaseQtyScaled += baseQtyScaled;
          acc.grossRevenueMinor += lineGross;
          acc.totalDiscountsMinor += lineDisc;
          acc.netRevenueInclTaxMinor += lineNetInclTax;
          acc.netRevenueExclTaxMinor += lineNetExclTax;
          acc.netCogsMinor += lineCogsMinor;
        } else if (invoiceType == 'RETURN') {
          acc.returnedBaseQtyScaled += baseQtyScaled;
          acc.netRevenueInclTaxMinor -= lineNetInclTax;
          acc.netRevenueExclTaxMinor -= lineNetExclTax;
          acc.netCogsMinor -= lineCogsMinor;
        }

        final categoryId = row.readNullable<String>('category_id') ?? '';
        final categoryNameAr =
            row.readNullable<String>('category_name_ar') ?? 'بدون تصنيف';
        final catAcc = categoryAggMap.putIfAbsent(
          categoryId,
          () => _CategoryProfitAccumulator(
            categoryId: categoryId,
            categoryNameAr: categoryNameAr,
          ),
        );
        catAcc.lineCount += 1;
        if (invoiceType == 'SALE') {
          catAcc.soldBaseQtyScaled += baseQtyScaled;
          catAcc.netRevenueInclTaxMinor += lineNetInclTax;
          catAcc.netRevenueExclTaxMinor += lineNetExclTax;
          catAcc.netCogsMinor += lineCogsMinor;
        } else if (invoiceType == 'RETURN') {
          catAcc.soldBaseQtyScaled -= baseQtyScaled;
          catAcc.netRevenueInclTaxMinor -= lineNetInclTax;
          catAcc.netRevenueExclTaxMinor -= lineNetExclTax;
          catAcc.netCogsMinor -= lineCogsMinor;
        }
      }

      final categoryProfitItems = categoryAggMap.values
          .map(
            (a) => CategoryProfitReportItem.fromTotals(
              categoryId: a.categoryId,
              categoryNameAr: a.categoryNameAr,
              netRevenueInclTaxMinor: a.netRevenueInclTaxMinor,
              netRevenueExclTaxMinor: a.netRevenueExclTaxMinor,
              netCogsMinor: a.netCogsMinor,
              soldBaseQtyScaled: a.soldBaseQtyScaled,
              lineCount: a.lineCount,
            ),
          )
          .toList()
        ..sort(
          (a, b) =>
              b.estimatedGrossProfitMinor.compareTo(a.estimatedGrossProfitMinor),
        );

      // Accumulators for Daily, Monthly, Branch, Cashier, Sales Returns, and Profit
      final dailyBucketsMap = <String, _PeriodSalesAccumulator>{};
      final monthlyBucketsMap = <String, _PeriodSalesAccumulator>{};
      final branchBucketsMap = <String, _BranchSalesAccumulator>{};
      final cashierBucketsMap = <String, _CashierSalesAccumulator>{};
      final returnTransactions = <ReturnTransactionRowEntity>[];

      int grossSalesSubtotalMinor = 0;
      int salesLineDiscountsMinor = 0;
      int salesInvoiceDiscountsMinor = 0;
      int salesTaxCollectedMinor = 0;
      int grossSalesNetInclTaxMinor = 0;
      int grossCogsMinor = 0;

      int salesReturnsCount = 0;
      int salesReturnsSubtotalMinor = 0;
      int salesReturnsDiscountsMinor = 0;
      int salesReturnsTaxRefundedMinor = 0;
      int salesReturnsNetInclTaxMinor = 0;
      int returnedMerchandiseCogsMinor = 0;

      for (final row in invoicesRows) {
        final invoiceId = row.read<String>('id');
        final invoiceNumber = row.read<String>('invoice_number');
        final invoiceType = row.read<String>('invoice_type');
        final status = row.read<String>('status');
        final branchId = row.read<String>('branch_id');
        final branchCode = row.read<String>('branch_code');
        final branchNameAr = row.read<String>('branch_name_ar');
        final cashierUserId = row.read<String>('cashier_user_id');
        final cashierNameAr = row.read<String>('cashier_name_snapshot');
        final subtotalMinor = row.read<int>('subtotal_minor');
        final lineDiscMinor = row.read<int>('line_discounts_total_minor');
        final invDiscMinor = row.read<int>('invoice_discount_minor');
        final totalDiscMinor = lineDiscMinor + invDiscMinor;
        final taxMinor = row.read<int>('tax_total_minor');
        final netInclTaxMinor = row.read<int>('net_total_minor');
        final createdAt = row.read<int>('created_at');

        final dayKey = _formatDayKey(createdAt);
        final monthKey = _formatMonthKey(createdAt);

        final dayAcc = dailyBucketsMap.putIfAbsent(
          dayKey,
          () => _PeriodSalesAccumulator(dayKey),
        );
        final monthAcc = monthlyBucketsMap.putIfAbsent(
          monthKey,
          () => _PeriodSalesAccumulator(monthKey),
        );
        final branchAcc = branchBucketsMap.putIfAbsent(
          branchId,
          () => _BranchSalesAccumulator(
            branchId: branchId,
            branchCode: branchCode,
            branchNameAr: branchNameAr,
          ),
        );
        final cashierAcc = cashierBucketsMap.putIfAbsent(
          cashierUserId,
          () => _CashierSalesAccumulator(
            cashierUserId: cashierUserId,
            cashierNameAr: cashierNameAr,
          ),
        );

        if (status == 'VOIDED') {
          dayAcc.voidedInvoicesCount++;
          monthAcc.voidedInvoicesCount++;
          cashierAcc.voidedCount++;
          continue;
        }

        final invoiceCogs = invoiceCogsMap[invoiceId] ?? 0;

        if (invoiceType == 'SALE') {
          grossSalesSubtotalMinor += subtotalMinor;
          salesLineDiscountsMinor += lineDiscMinor;
          salesInvoiceDiscountsMinor += invDiscMinor;
          salesTaxCollectedMinor += taxMinor;
          grossSalesNetInclTaxMinor += netInclTaxMinor;
          grossCogsMinor += invoiceCogs;

          dayAcc.recordSale(
            subtotalMinor: subtotalMinor,
            discountMinor: totalDiscMinor,
            taxMinor: taxMinor,
            netInclTaxMinor: netInclTaxMinor,
            cogsMinor: invoiceCogs,
          );
          monthAcc.recordSale(
            subtotalMinor: subtotalMinor,
            discountMinor: totalDiscMinor,
            taxMinor: taxMinor,
            netInclTaxMinor: netInclTaxMinor,
            cogsMinor: invoiceCogs,
          );
          branchAcc.recordSale(
            subtotalMinor: subtotalMinor,
            discountMinor: totalDiscMinor,
            taxMinor: taxMinor,
            netInclTaxMinor: netInclTaxMinor,
            cogsMinor: invoiceCogs,
          );
          cashierAcc.recordSale(
            subtotalMinor: subtotalMinor,
            discountMinor: totalDiscMinor,
            taxMinor: taxMinor,
            netInclTaxMinor: netInclTaxMinor,
          );
        } else if (invoiceType == 'RETURN') {
          salesReturnsCount++;
          salesReturnsSubtotalMinor += subtotalMinor;
          salesReturnsDiscountsMinor += totalDiscMinor;
          salesReturnsTaxRefundedMinor += taxMinor;
          salesReturnsNetInclTaxMinor += netInclTaxMinor;
          returnedMerchandiseCogsMinor += invoiceCogs;

          dayAcc.recordReturn(
            subtotalMinor: subtotalMinor,
            taxMinor: taxMinor,
            netInclTaxMinor: netInclTaxMinor,
            cogsMinor: invoiceCogs,
          );
          monthAcc.recordReturn(
            subtotalMinor: subtotalMinor,
            taxMinor: taxMinor,
            netInclTaxMinor: netInclTaxMinor,
            cogsMinor: invoiceCogs,
          );
          branchAcc.recordReturn(
            taxMinor: taxMinor,
            netInclTaxMinor: netInclTaxMinor,
            cogsMinor: invoiceCogs,
          );
          cashierAcc.recordReturn(
            taxMinor: taxMinor,
            netInclTaxMinor: netInclTaxMinor,
          );

          returnTransactions.add(
            ReturnTransactionRowEntity(
              id: invoiceId,
              documentNumber: invoiceNumber,
              returnType: 'SALES_RETURN',
              originalInvoiceId: row.readNullable<String>('original_invoice_id'),
              branchId: branchId,
              branchNameAr: branchNameAr,
              actorNameAr: cashierNameAr,
              subtotalMinor: subtotalMinor,
              discountMinor: totalDiscMinor,
              taxMinor: taxMinor,
              netTotalMinor: netInclTaxMinor,
              costImpactMinor: invoiceCogs,
              createdAtEpochMs: createdAt,
            ),
          );
        }
      }

      final dailySales = dailyBucketsMap.values
          .map((e) => e.toEntity())
          .toList()
        ..sort((a, b) => b.periodKey.compareTo(a.periodKey));

      final monthlySales = monthlyBucketsMap.values
          .map((e) => e.toEntity())
          .toList()
        ..sort((a, b) => b.periodKey.compareTo(a.periodKey));

      final salesByBranch = branchBucketsMap.values
          .map((e) => e.toEntity())
          .toList()
        ..sort(
          (a, b) => b.netSalesExclTaxMinor.compareTo(a.netSalesExclTaxMinor),
        );

      final salesByCashier = cashierBucketsMap.values
          .map((e) => e.toEntity())
          .toList()
        ..sort(
          (a, b) => b.netSalesExclTaxMinor.compareTo(a.netSalesExclTaxMinor),
        );

      final allProductItems = productAggMap.values
          .map((e) => e.toEntity())
          .toList()
        ..sort((a, b) {
          final cmp = b.netSoldBaseQtyScaled.compareTo(a.netSoldBaseQtyScaled);
          if (cmp != 0) return cmp;
          return b.netRevenueExclTaxMinor.compareTo(a.netRevenueExclTaxMinor);
        });

      final bestSellingProducts = allProductItems
          .take(filter.topProductsLimit > 0 ? filter.topProductsLimit : 20)
          .toList();

      // =======================================================================
      // SECTION B: CURRENT STOCK & LOW STOCK (Reports 5 & 6)
      // =======================================================================
      final stockBranchFilter = _buildBranchFilter(
        columnExpression: 'sb.branch_id',
        accessContext: accessContext,
        requestedBranchId: filter.branchId,
      );
      final stockVars = <Variable<Object>>[
        Variable<String>(companyId),
        ...stockBranchFilter.vars,
      ];
      var stockWarehouseSql = '';
      if (filter.warehouseId != null && filter.warehouseId!.trim().isNotEmpty) {
        stockWarehouseSql = ' AND sb.warehouse_id = ? ';
        stockVars.add(Variable<String>(filter.warehouseId!.trim()));
      }

      final stockRows = await _db.customSelect(
        '''
        SELECT
          sb.branch_id,
          b.name_ar AS branch_name_ar,
          sb.warehouse_id,
          w.name_ar AS warehouse_name_ar,
          sb.product_id,
          sb.variant_id,
          p.sku,
          p.name_ar AS product_name_ar,
          pv.name_ar AS variant_name_ar,
          u.name_ar AS unit_name_ar,
          sb.quantity_on_hand_scaled,
          sb.reserved_quantity_scaled,
          sb.weighted_avg_cost_scaled,
          CASE
            WHEN pv.reorder_level_scaled > 0 THEN pv.reorder_level_scaled
            ELSE p.reorder_level_scaled
          END AS effective_reorder_level_scaled
        FROM stock_balances sb
        INNER JOIN branches b
          ON b.company_id = sb.company_id AND b.id = sb.branch_id
        INNER JOIN warehouses w
          ON w.company_id = sb.company_id AND w.id = sb.warehouse_id
        INNER JOIN products p
          ON p.company_id = sb.company_id AND p.id = sb.product_id
        INNER JOIN product_variants pv
          ON pv.company_id = sb.company_id AND pv.id = sb.variant_id
        INNER JOIN units_of_measure u
          ON u.company_id = p.company_id AND u.id = p.base_unit_id
        WHERE sb.company_id = ?
          AND p.deleted_at IS NULL
          AND pv.deleted_at IS NULL
          ${stockBranchFilter.sqlClause}
          $stockWarehouseSql
        ORDER BY p.name_ar ASC, pv.name_ar ASC
        ''',
        variables: stockVars,
      ).get();

      final currentStockItems = <StockReportItemEntity>[];
      final lowStockItems = <StockReportItemEntity>[];
      int totalInventoryValuationMinor = 0;
      int outOfStockItemsCount = 0;

      for (final row in stockRows) {
        final onHandScaled = row.read<int>('quantity_on_hand_scaled');
        final reservedScaled = row.read<int>('reserved_quantity_scaled');
        final availableScaled = onHandScaled - reservedScaled;
        final reorderScaled = row.read<int>('effective_reorder_level_scaled');
        final wacScaled = row.read<int>('weighted_avg_cost_scaled');
        final valuationMinor = onHandScaled > 0
            ? (((onHandScaled * wacScaled) + 5000) ~/ 10000)
            : 0;
        final isLow = reorderScaled > 0 && onHandScaled <= reorderScaled;

        if (onHandScaled <= 0) {
          outOfStockItemsCount++;
        }
        totalInventoryValuationMinor += valuationMinor;

        final item = StockReportItemEntity(
          branchId: row.read<String>('branch_id'),
          branchNameAr: row.read<String>('branch_name_ar'),
          warehouseId: row.read<String>('warehouse_id'),
          warehouseNameAr: row.read<String>('warehouse_name_ar'),
          productId: row.read<String>('product_id'),
          variantId: row.read<String>('variant_id'),
          sku: row.read<String>('sku'),
          productNameAr: row.read<String>('product_name_ar'),
          variantNameAr: row.read<String>('variant_name_ar'),
          unitNameAr: row.read<String>('unit_name_ar'),
          quantityOnHandScaled: onHandScaled,
          reservedQuantityScaled: reservedScaled,
          availableQuantityScaled: availableScaled,
          reorderLevelScaled: reorderScaled,
          weightedAvgCostScaled: wacScaled,
          inventoryValueMinor: valuationMinor,
          isBelowReorderLevel: isLow,
        );

        currentStockItems.add(item);
        if (isLow) {
          lowStockItems.add(item);
        }
      }

      lowStockItems.sort((a, b) => b.deficitScaled.compareTo(a.deficitScaled));

      final inventoryStockReport = InventoryStockReportSummaryEntity(
        totalSkuVariantsTracked: currentStockItems.length,
        lowStockItemsCount: lowStockItems.length,
        outOfStockItemsCount: outOfStockItemsCount,
        totalInventoryValuationMinor: totalInventoryValuationMinor,
        currentStockItems: currentStockItems,
        lowStockItems: lowStockItems,
      );

      // =======================================================================
      // SECTION C: PURCHASES & PURCHASE RETURNS (Reports 7 & 11-PurchaseReturns)
      // =======================================================================
      final purchaseBranchFilter = _buildBranchFilter(
        columnExpression: 'pi.branch_id',
        accessContext: accessContext,
        requestedBranchId: filter.branchId,
      );
      final purchaseWhere = StringBuffer(
        ' WHERE pi.company_id = ? ${purchaseBranchFilter.sqlClause} ',
      );
      final purchaseVars = <Variable<Object>>[
        Variable<String>(companyId),
        ...purchaseBranchFilter.vars,
      ];
      if (filter.warehouseId != null && filter.warehouseId!.trim().isNotEmpty) {
        purchaseWhere.write(' AND pi.warehouse_id = ? ');
        purchaseVars.add(Variable<String>(filter.warehouseId!.trim()));
      }
      if (filter.supplierId != null && filter.supplierId!.trim().isNotEmpty) {
        purchaseWhere.write(' AND pi.supplier_id = ? ');
        purchaseVars.add(Variable<String>(filter.supplierId!.trim()));
      }
      if (filter.fromEpochMs != null) {
        purchaseWhere.write(' AND pi.created_at >= ? ');
        purchaseVars.add(Variable<int>(filter.fromEpochMs!));
      }
      if (filter.toEpochMs != null) {
        purchaseWhere.write(' AND pi.created_at <= ? ');
        purchaseVars.add(Variable<int>(filter.toEpochMs!));
      }

      final purchaseRows = await _db.customSelect(
        '''
        SELECT
          pi.id,
          pi.branch_id,
          b.name_ar AS branch_name_ar,
          pi.supplier_id,
          pi.supplier_name_snapshot,
          pi.invoice_number,
          pi.invoice_type,
          pi.status,
          pi.original_invoice_id,
          pi.subtotal_minor,
          pi.line_discounts_total_minor,
          pi.invoice_discount_minor,
          pi.additional_costs_minor,
          pi.tax_total_minor,
          pi.net_total_minor,
          pi.paid_amount_minor,
          pi.created_at,
          s.current_balance_minor AS supplier_current_balance_minor
        FROM purchase_invoices pi
        INNER JOIN branches b
          ON b.company_id = pi.company_id AND b.id = pi.branch_id
        INNER JOIN suppliers s
          ON s.company_id = pi.company_id AND s.id = pi.supplier_id
        ${purchaseWhere.toString()}
        ORDER BY pi.created_at DESC
        ''',
        variables: purchaseVars,
      ).get();

      int draftPurchaseInvoicesCount = 0;
      int receivedPurchaseInvoicesCount = 0;
      int purchaseReturnInvoicesCount = 0;
      int grossReceivedSubtotalMinor = 0;
      int totalPurchaseDiscountsMinor = 0;
      int totalAdditionalLandedCostsMinor = 0;
      int totalPurchaseTaxMinor = 0;
      int grossReceivedNetTotalMinor = 0;
      int purchaseReturnsGrossMinor = 0;
      int purchaseReturnsTaxMinor = 0;
      int purchaseReturnsNetTotalMinor = 0;
      int totalPaidOnInvoicesMinor = 0;

      final supplierAggMap = <String, _SupplierPurchasesAccumulator>{};

      for (final row in purchaseRows) {
        final status = row.read<String>('status');
        final invoiceType = row.read<String>('invoice_type');

        if (status == 'DRAFT') {
          draftPurchaseInvoicesCount++;
          continue;
        }

        final supplierId = row.read<String>('supplier_id');
        final supplierNameAr = row.read<String>('supplier_name_snapshot');
        final supplierBalance = row.read<int>('supplier_current_balance_minor');
        final subtotalMinor = row.read<int>('subtotal_minor');
        final discMinor = row.read<int>('line_discounts_total_minor') +
            row.read<int>('invoice_discount_minor');
        final addCostsMinor = row.read<int>('additional_costs_minor');
        final taxMinor = row.read<int>('tax_total_minor');
        final netTotalMinor = row.read<int>('net_total_minor');
        final paidMinor = row.read<int>('paid_amount_minor');

        final supAcc = supplierAggMap.putIfAbsent(
          supplierId,
          () => _SupplierPurchasesAccumulator(
            supplierId: supplierId,
            supplierNameAr: supplierNameAr,
            currentBalanceMinor: supplierBalance,
          ),
        );

        if (invoiceType == 'PURCHASE') {
          receivedPurchaseInvoicesCount++;
          grossReceivedSubtotalMinor += subtotalMinor;
          totalPurchaseDiscountsMinor += discMinor;
          totalAdditionalLandedCostsMinor += addCostsMinor;
          totalPurchaseTaxMinor += taxMinor;
          grossReceivedNetTotalMinor += netTotalMinor;
          totalPaidOnInvoicesMinor += paidMinor;

          supAcc.receivedInvoicesCount++;
          supAcc.grossPurchasesMinor += netTotalMinor;
          supAcc.paidAmountMinor += paidMinor;
        } else if (invoiceType == 'PURCHASE_RETURN') {
          purchaseReturnInvoicesCount++;
          purchaseReturnsGrossMinor += subtotalMinor;
          purchaseReturnsTaxMinor += taxMinor;
          purchaseReturnsNetTotalMinor += netTotalMinor;

          supAcc.returnInvoicesCount++;
          supAcc.purchaseReturnsMinor += netTotalMinor;

          returnTransactions.add(
            ReturnTransactionRowEntity(
              id: row.read<String>('id'),
              documentNumber: row.read<String>('invoice_number'),
              returnType: 'PURCHASE_RETURN',
              originalInvoiceId: row.readNullable<String>('original_invoice_id'),
              branchId: row.read<String>('branch_id'),
              branchNameAr: row.read<String>('branch_name_ar'),
              actorNameAr: supplierNameAr,
              subtotalMinor: subtotalMinor,
              discountMinor: discMinor,
              taxMinor: taxMinor,
              netTotalMinor: netTotalMinor,
              costImpactMinor: netTotalMinor - taxMinor,
              createdAtEpochMs: row.read<int>('created_at'),
            ),
          );
        }
      }

      final netPurchasesInclTaxMinor =
          grossReceivedNetTotalMinor - purchaseReturnsNetTotalMinor;
      final netPurchasesExclTaxMinor =
          (grossReceivedNetTotalMinor - totalPurchaseTaxMinor) -
              (purchaseReturnsNetTotalMinor - purchaseReturnsTaxMinor);

      final purchasesReport = PurchasesReportSummaryEntity(
        draftPurchaseInvoicesCount: draftPurchaseInvoicesCount,
        receivedPurchaseInvoicesCount: receivedPurchaseInvoicesCount,
        purchaseReturnInvoicesCount: purchaseReturnInvoicesCount,
        grossReceivedSubtotalMinor: grossReceivedSubtotalMinor,
        totalPurchaseDiscountsMinor: totalPurchaseDiscountsMinor,
        totalAdditionalLandedCostsMinor: totalAdditionalLandedCostsMinor,
        totalPurchaseTaxMinor: totalPurchaseTaxMinor,
        grossReceivedNetTotalMinor: grossReceivedNetTotalMinor,
        purchaseReturnsNetTotalMinor: purchaseReturnsNetTotalMinor,
        netPurchasesInclTaxMinor: netPurchasesInclTaxMinor,
        netPurchasesExclTaxMinor: netPurchasesExclTaxMinor,
        totalPaidOnInvoicesMinor: totalPaidOnInvoicesMinor,
        supplierBreakdowns: supplierAggMap.values
            .map((e) => e.toEntity())
            .toList()
          ..sort((a, b) => b.netPurchasesMinor.compareTo(a.netPurchasesMinor)),
      );

      // =======================================================================
      // SECTION D: CASH EXPENSES REPORT (Report 8)
      // =======================================================================
      final expensesBranchFilter = _buildBranchFilter(
        columnExpression: 'ce.branch_id',
        accessContext: accessContext,
        requestedBranchId: filter.branchId,
      );
      final expensesWhere = StringBuffer(
        ' WHERE ce.company_id = ? ${expensesBranchFilter.sqlClause} ',
      );
      final expensesVars = <Variable<Object>>[
        Variable<String>(companyId),
        ...expensesBranchFilter.vars,
      ];
      if (filter.fromEpochMs != null) {
        expensesWhere.write(' AND ce.created_at >= ? ');
        expensesVars.add(Variable<int>(filter.fromEpochMs!));
      }
      if (filter.toEpochMs != null) {
        expensesWhere.write(' AND ce.created_at <= ? ');
        expensesVars.add(Variable<int>(filter.toEpochMs!));
      }

      final expenseRows = await _db.customSelect(
        '''
        SELECT
          ce.category_id,
          ce.category_name_ar_snapshot,
          ce.amount_minor,
          ce.is_reversed
        FROM cash_expenses ce
        ${expensesWhere.toString()}
        ''',
        variables: expensesVars,
      ).get();

      int activeExpensesCount = 0;
      int reversedExpensesCount = 0;
      int totalActiveExpensesMinor = 0;
      int totalReversedExpensesMinor = 0;
      final expenseCategoryMap = <String, _ExpenseCategoryAccumulator>{};

      for (final row in expenseRows) {
        final catId = row.read<String>('category_id');
        final catName = row.read<String>('category_name_ar_snapshot');
        final amountMinor = row.read<int>('amount_minor');
        final isReversed = row.read<int>('is_reversed') == 1;

        final catAcc = expenseCategoryMap.putIfAbsent(
          catId,
          () => _ExpenseCategoryAccumulator(
            categoryId: catId,
            categoryNameAr: catName,
          ),
        );

        if (isReversed) {
          reversedExpensesCount++;
          totalReversedExpensesMinor += amountMinor;
          catAcc.reversedExpensesCount++;
          catAcc.reversedAmountMinor += amountMinor;
        } else {
          activeExpensesCount++;
          totalActiveExpensesMinor += amountMinor;
          catAcc.activeExpensesCount++;
          catAcc.activeAmountMinor += amountMinor;
        }
      }

      final expensesReport = ExpensesReportSummaryEntity(
        activeExpensesCount: activeExpensesCount,
        reversedExpensesCount: reversedExpensesCount,
        totalActiveExpensesMinor: totalActiveExpensesMinor,
        totalReversedExpensesMinor: totalReversedExpensesMinor,
        categoryBreakdowns: expenseCategoryMap.values
            .map((e) => e.toEntity())
            .toList()
          ..sort((a, b) => b.activeAmountMinor.compareTo(a.activeAmountMinor)),
      );

      // =======================================================================
      // SECTION E: SHIFT SUMMARIES REPORT (Report 9)
      // =======================================================================
      final shiftsBranchFilter = _buildBranchFilter(
        columnExpression: 'cs.branch_id',
        accessContext: accessContext,
        requestedBranchId: filter.branchId,
      );
      final shiftsWhere = StringBuffer(
        ' WHERE cs.company_id = ? ${shiftsBranchFilter.sqlClause} ',
      );
      final shiftsVars = <Variable<Object>>[
        Variable<String>(companyId),
        ...shiftsBranchFilter.vars,
      ];
      if (filter.cashierUserId != null &&
          filter.cashierUserId!.trim().isNotEmpty) {
        shiftsWhere.write(' AND cs.cashier_user_id = ? ');
        shiftsVars.add(Variable<String>(filter.cashierUserId!.trim()));
      }
      if (filter.fromEpochMs != null) {
        shiftsWhere.write(' AND cs.opened_at >= ? ');
        shiftsVars.add(Variable<int>(filter.fromEpochMs!));
      }
      if (filter.toEpochMs != null) {
        shiftsWhere.write(' AND cs.opened_at <= ? ');
        shiftsVars.add(Variable<int>(filter.toEpochMs!));
      }

      final shiftRows = await _db.customSelect(
        '''
        SELECT
          cs.id,
          cs.shift_number,
          cs.branch_id,
          b.name_ar AS branch_name_ar,
          cs.cashier_user_id,
          cs.cashier_name_snapshot,
          cs.status,
          cs.opening_cash_minor,
          cs.expected_cash_minor,
          cs.counted_cash_minor,
          cs.discrepancy_minor,
          cs.discrepancy_status,
          cs.opened_at,
          cs.closed_at
        FROM cash_shifts cs
        INNER JOIN branches b
          ON b.company_id = cs.company_id AND b.id = cs.branch_id
        ${shiftsWhere.toString()}
        ORDER BY cs.opened_at DESC
        ''',
        variables: shiftsVars,
      ).get();

      int openShiftsCount = 0;
      int closedShiftsCount = 0;
      int totalOpeningCashMinor = 0;
      int totalExpectedCashMinor = 0;
      int totalCountedCashMinor = 0;
      int totalShortageMinor = 0;
      int totalOverageMinor = 0;
      int netDiscrepancyMinor = 0;
      final shiftEntities = <ShiftReportRowEntity>[];

      for (final row in shiftRows) {
        final status = row.read<String>('status');
        final openingMinor = row.read<int>('opening_cash_minor');
        final expectedMinor = row.read<int>('expected_cash_minor');
        final countedMinor = row.readNullable<int>('counted_cash_minor');
        final discrepancyMinor = row.readNullable<int>('discrepancy_minor');

        totalOpeningCashMinor += openingMinor;
        totalExpectedCashMinor += expectedMinor;

        if (status == 'OPEN') {
          openShiftsCount++;
        } else {
          closedShiftsCount++;
          totalCountedCashMinor += (countedMinor ?? 0);
          final disc = discrepancyMinor ?? 0;
          netDiscrepancyMinor += disc;
          if (disc < 0) {
            totalShortageMinor += disc.abs();
          } else if (disc > 0) {
            totalOverageMinor += disc;
          }
        }

        shiftEntities.add(
          ShiftReportRowEntity(
            shiftId: row.read<String>('id'),
            shiftNumber: row.read<String>('shift_number'),
            branchId: row.read<String>('branch_id'),
            branchNameAr: row.read<String>('branch_name_ar'),
            cashierUserId: row.read<String>('cashier_user_id'),
            cashierNameAr: row.read<String>('cashier_name_snapshot'),
            status: status,
            openingCashMinor: openingMinor,
            expectedCashMinor: expectedMinor,
            countedCashMinor: countedMinor,
            discrepancyMinor: discrepancyMinor,
            discrepancyStatus: row.read<String>('discrepancy_status'),
            openedAtEpochMs: row.read<int>('opened_at'),
            closedAtEpochMs: row.readNullable<int>('closed_at'),
          ),
        );
      }

      final shiftsReport = ShiftsReportSummaryEntity(
        totalShiftsCount: shiftEntities.length,
        openShiftsCount: openShiftsCount,
        closedShiftsCount: closedShiftsCount,
        totalOpeningCashMinor: totalOpeningCashMinor,
        totalExpectedCashMinor: totalExpectedCashMinor,
        totalCountedCashMinor: totalCountedCashMinor,
        totalShortageMinor: totalShortageMinor,
        totalOverageMinor: totalOverageMinor,
        netDiscrepancyMinor: netDiscrepancyMinor,
        shifts: shiftEntities,
      );

      // =======================================================================
      // SECTION F: INVENTORY TRANSFERS REPORT (Report 10)
      // =======================================================================
      final transfersWhere = StringBuffer(' WHERE st.company_id = ? ');
      final transfersVars = <Variable<Object>>[Variable<String>(companyId)];

      if (filter.branchId != null && filter.branchId!.trim().isNotEmpty) {
        final bId = filter.branchId!.trim();
        transfersWhere.write(
          ' AND (st.source_branch_id = ? OR st.destination_branch_id = ?) ',
        );
        transfersVars.add(Variable<String>(bId));
        transfersVars.add(Variable<String>(bId));
      } else if (!accessContext.isOwner) {
        final branches = accessContext.permittedBranchIds.toList();
        final placeholders = List.filled(branches.length, '?').join(', ');
        transfersWhere.write(
          ' AND (st.source_branch_id IN ($placeholders) OR st.destination_branch_id IN ($placeholders)) ',
        );
        for (final b in branches) {
          transfersVars.add(Variable<String>(b));
        }
        for (final b in branches) {
          transfersVars.add(Variable<String>(b));
        }
      }

      if (filter.fromEpochMs != null) {
        transfersWhere.write(' AND st.created_at >= ? ');
        transfersVars.add(Variable<int>(filter.fromEpochMs!));
      }
      if (filter.toEpochMs != null) {
        transfersWhere.write(' AND st.created_at <= ? ');
        transfersVars.add(Variable<int>(filter.toEpochMs!));
      }

      final transferRows = await _db.customSelect(
        '''
        SELECT
          st.id,
          st.transfer_number,
          st.source_branch_id,
          sb.name_ar AS source_branch_name_ar,
          st.source_warehouse_id,
          sw.name_ar AS source_warehouse_name_ar,
          st.destination_branch_id,
          db.name_ar AS destination_branch_name_ar,
          st.destination_warehouse_id,
          dw.name_ar AS destination_warehouse_name_ar,
          st.status,
          st.created_at,
          st.dispatched_at,
          st.received_at,
          COUNT(sti.id) AS line_items_count,
          IFNULL(SUM(sti.base_quantity_scaled), 0) AS total_base_qty_scaled,
          IFNULL(SUM(((sti.unit_quantity_scaled * sti.unit_cost_minor) + 5000) / 10000), 0) AS total_transfer_cost_minor
        FROM stock_transfers st
        INNER JOIN branches sb
          ON sb.company_id = st.company_id AND sb.id = st.source_branch_id
        INNER JOIN warehouses sw
          ON sw.company_id = st.company_id AND sw.id = st.source_warehouse_id
        INNER JOIN branches db
          ON db.company_id = st.company_id AND db.id = st.destination_branch_id
        INNER JOIN warehouses dw
          ON dw.company_id = st.company_id AND dw.id = st.destination_warehouse_id
        LEFT JOIN stock_transfer_items sti
          ON sti.company_id = st.company_id AND sti.transfer_id = st.id
        ${transfersWhere.toString()}
        GROUP BY st.id
        ORDER BY st.created_at DESC
        ''',
        variables: transfersVars,
      ).get();

      int trDraftCount = 0;
      int trDispatchedCount = 0;
      int trReceivedCount = 0;
      int trCancelledCount = 0;
      int totalTransferredValueMinor = 0;
      final transferEntities = <TransferReportRowEntity>[];

      for (final row in transferRows) {
        final status = row.read<String>('status');
        final costMinor = row.read<int>('total_transfer_cost_minor');
        if (status == 'DRAFT') {
          trDraftCount++;
        } else if (status == 'DISPATCHED') {
          trDispatchedCount++;
        } else if (status == 'RECEIVED') {
          trReceivedCount++;
          totalTransferredValueMinor += costMinor;
        } else if (status == 'CANCELLED') {
          trCancelledCount++;
        }

        transferEntities.add(
          TransferReportRowEntity(
            transferId: row.read<String>('id'),
            transferNumber: row.read<String>('transfer_number'),
            sourceBranchId: row.read<String>('source_branch_id'),
            sourceBranchNameAr: row.read<String>('source_branch_name_ar'),
            sourceWarehouseId: row.read<String>('source_warehouse_id'),
            sourceWarehouseNameAr: row.read<String>('source_warehouse_name_ar'),
            destinationBranchId: row.read<String>('destination_branch_id'),
            destinationBranchNameAr:
                row.read<String>('destination_branch_name_ar'),
            destinationWarehouseId: row.read<String>('destination_warehouse_id'),
            destinationWarehouseNameAr:
                row.read<String>('destination_warehouse_name_ar'),
            status: status,
            lineItemsCount: row.read<int>('line_items_count'),
            totalBaseQuantityScaled: row.read<int>('total_base_qty_scaled'),
            totalTransferCostMinor: costMinor,
            createdAtEpochMs: row.read<int>('created_at'),
            dispatchedAtEpochMs: row.readNullable<int>('dispatched_at'),
            receivedAtEpochMs: row.readNullable<int>('received_at'),
          ),
        );
      }

      final transfersReport = InventoryTransfersReportSummaryEntity(
        totalTransfersCount: transferEntities.length,
        draftCount: trDraftCount,
        dispatchedInTransitCount: trDispatchedCount,
        receivedCompletedCount: trReceivedCount,
        cancelledCount: trCancelledCount,
        totalTransferredValueMinor: totalTransferredValueMinor,
        transfers: transferEntities,
      );

      // =======================================================================
      // SECTION G: RETURNS REPORT (Report 11) & ESTIMATED PROFIT (Report 12)
      // =======================================================================
      returnTransactions.sort(
        (a, b) => b.createdAtEpochMs.compareTo(a.createdAtEpochMs),
      );

      final salesReturnsNetExclTaxMinor =
          salesReturnsNetInclTaxMinor - salesReturnsTaxRefundedMinor;
      final purchaseReturnsNetExclTaxMinor =
          purchaseReturnsNetTotalMinor - purchaseReturnsTaxMinor;

      final returnsReport = ReturnsReportSummaryEntity(
        salesReturnsCount: salesReturnsCount,
        salesReturnsGrossMinor: salesReturnsSubtotalMinor,
        salesReturnsTaxMinor: salesReturnsTaxRefundedMinor,
        salesReturnsNetInclTaxMinor: salesReturnsNetInclTaxMinor,
        salesReturnsNetExclTaxMinor: salesReturnsNetExclTaxMinor,
        salesReturnsCogsRecoveredMinor: returnedMerchandiseCogsMinor,
        purchaseReturnsCount: purchaseReturnInvoicesCount,
        purchaseReturnsGrossMinor: purchaseReturnsGrossMinor,
        purchaseReturnsTaxMinor: purchaseReturnsTaxMinor,
        purchaseReturnsNetInclTaxMinor: purchaseReturnsNetTotalMinor,
        purchaseReturnsNetExclTaxMinor: purchaseReturnsNetExclTaxMinor,
        returnTransactions: returnTransactions,
      );

      final totalSalesDiscountsMinor =
          salesLineDiscountsMinor + salesInvoiceDiscountsMinor;
      final grossSalesNetExclTaxMinor =
          grossSalesNetInclTaxMinor - salesTaxCollectedMinor;

      final netSalesRevenueInclTaxMinor =
          grossSalesNetInclTaxMinor - salesReturnsNetInclTaxMinor;
      final netTaxPayableOnSalesMinor =
          salesTaxCollectedMinor - salesReturnsTaxRefundedMinor;
      final netSalesRevenueExclTaxMinor =
          grossSalesNetExclTaxMinor - salesReturnsNetExclTaxMinor;

      final netCogsMinor = grossCogsMinor - returnedMerchandiseCogsMinor;
      final estimatedGrossProfitMinor =
          netSalesRevenueExclTaxMinor - netCogsMinor;

      final grossMarginBps = netSalesRevenueExclTaxMinor > 0
          ? ((estimatedGrossProfitMinor * 10000) ~/ netSalesRevenueExclTaxMinor)
          : 0;

      final operatingCashExpensesMinor = totalActiveExpensesMinor;
      final estimatedOperatingProfitMinor =
          estimatedGrossProfitMinor - operatingCashExpensesMinor;

      final operatingMarginBps = netSalesRevenueExclTaxMinor > 0
          ? ((estimatedOperatingProfitMinor * 10000) ~/
              netSalesRevenueExclTaxMinor)
          : 0;

      final estimatedProfitReport = EstimatedProfitReportEntity(
        profitByCategory: categoryProfitItems,
        grossSalesSubtotalMinor: grossSalesSubtotalMinor,
        salesLineDiscountsMinor: salesLineDiscountsMinor,
        salesInvoiceDiscountsMinor: salesInvoiceDiscountsMinor,
        totalSalesDiscountsMinor: totalSalesDiscountsMinor,
        salesTaxCollectedMinor: salesTaxCollectedMinor,
        grossSalesNetInclTaxMinor: grossSalesNetInclTaxMinor,
        grossSalesNetExclTaxMinor: grossSalesNetExclTaxMinor,
        salesReturnsSubtotalMinor: salesReturnsSubtotalMinor,
        salesReturnsDiscountsMinor: salesReturnsDiscountsMinor,
        salesReturnsTaxRefundedMinor: salesReturnsTaxRefundedMinor,
        salesReturnsNetInclTaxMinor: salesReturnsNetInclTaxMinor,
        salesReturnsNetExclTaxMinor: salesReturnsNetExclTaxMinor,
        netSalesRevenueInclTaxMinor: netSalesRevenueInclTaxMinor,
        netTaxPayableOnSalesMinor: netTaxPayableOnSalesMinor,
        netSalesRevenueExclTaxMinor: netSalesRevenueExclTaxMinor,
        grossCogsMinor: grossCogsMinor,
        returnedMerchandiseCogsMinor: returnedMerchandiseCogsMinor,
        netCogsMinor: netCogsMinor,
        estimatedGrossProfitMinor: estimatedGrossProfitMinor,
        grossMarginBps: grossMarginBps,
        operatingCashExpensesMinor: operatingCashExpensesMinor,
        estimatedOperatingProfitMinor: estimatedOperatingProfitMinor,
        operatingMarginBps: operatingMarginBps,
      );

      // =======================================================================
      // SECTION H: RECONCILIATION VERIFICATION
      // =======================================================================
      final sumDailyNetExclTax = dailySales.fold<int>(
        0,
        (sum, item) => sum + item.netSalesExclTaxMinor,
      );
      final sumDailyGrossProfit = dailySales.fold<int>(
        0,
        (sum, item) => sum + item.estimatedGrossProfitMinor,
      );
      final sumBranchNetExclTax = salesByBranch.fold<int>(
        0,
        (sum, item) => sum + item.netSalesExclTaxMinor,
      );
      final sumBranchGrossProfit = salesByBranch.fold<int>(
        0,
        (sum, item) => sum + item.estimatedGrossProfitMinor,
      );
      final sumCashierNetExclTax = salesByCashier.fold<int>(
        0,
        (sum, item) => sum + item.netSalesExclTaxMinor,
      );

      final reconciliationCheck = ReportReconciliationCheckEntity(
        isSalesDailyReconciledWithProfitReport:
            sumDailyNetExclTax == netSalesRevenueExclTaxMinor &&
                sumDailyGrossProfit == estimatedGrossProfitMinor,
        isSalesBranchReconciledWithProfitReport:
            sumBranchNetExclTax == netSalesRevenueExclTaxMinor &&
                sumBranchGrossProfit == estimatedGrossProfitMinor,
        isSalesCashierReconciledWithProfitReport:
            sumCashierNetExclTax == netSalesRevenueExclTaxMinor,
        isReturnsReportReconciledWithProfitReport:
            returnsReport.salesReturnsNetExclTaxMinor ==
                    estimatedProfitReport.salesReturnsNetExclTaxMinor &&
                returnsReport.salesReturnsCogsRecoveredMinor ==
                    estimatedProfitReport.returnedMerchandiseCogsMinor,
        isExpensesReportReconciledWithProfitReport:
            expensesReport.totalActiveExpensesMinor ==
                estimatedProfitReport.operatingCashExpensesMinor,
      );

      // =======================================================================
      // SECTION I: CUSTOMERS, CREDIT SALES & RECEIVABLES (REPORT 13)
      // =======================================================================
      final genericBranchFilter = _buildBranchFilter(
        columnExpression: 'branch_id',
        accessContext: accessContext,
        requestedBranchId: filter.branchId,
      );
      final fromMs = filter.fromEpochMs;
      final toMs = filter.toEpochMs;

      final customerRowsDb = await _db.customSelect(
        '''
        SELECT id, code, name_ar, credit_limit_minor, current_balance_minor, is_active
        FROM customers
        WHERE company_id = ? AND deleted_at IS NULL
        ORDER BY current_balance_minor DESC, name_ar ASC
        ''',
        variables: [Variable.withString(companyId)],
      ).get();

      final creditInvoiceStatsRows = await _db.customSelect(
        '''
        SELECT
          customer_id,
          payment_status,
          COUNT(*) AS inv_count,
          COALESCE(SUM(net_total_minor), 0) AS net_sum,
          COALESCE(SUM(paid_amount_minor), 0) AS paid_sum
        FROM sales_invoices
        WHERE company_id = ?
          ${genericBranchFilter.sqlClause}
          AND status = 'COMPLETED'
          AND invoice_type = 'SALE'
          AND payment_status IN ('UNPAID', 'PARTIALLY_PAID')
          ${fromMs != null ? 'AND created_at >= ?' : ''}
          ${toMs != null ? 'AND created_at <= ?' : ''}
        GROUP BY customer_id, payment_status
        ''',
        variables: [
          Variable.withString(companyId),
          ...genericBranchFilter.vars,
          if (fromMs != null) Variable.withInt(fromMs),
          if (toMs != null) Variable.withInt(toMs),
        ],
      ).get();

      final customerReceiptStatsRows = await _db.customSelect(
        '''
        SELECT
          customer_id,
          COUNT(*) AS rec_count,
          COALESCE(SUM(amount_minor), 0) AS rec_sum
        FROM customer_receipts
        WHERE company_id = ?
          ${genericBranchFilter.sqlClause}
          AND is_reversed = 0
          ${fromMs != null ? 'AND created_at >= ?' : ''}
          ${toMs != null ? 'AND created_at <= ?' : ''}
        GROUP BY customer_id
        ''',
        variables: [
          Variable.withString(companyId),
          ...genericBranchFilter.vars,
          if (fromMs != null) Variable.withInt(fromMs),
          if (toMs != null) Variable.withInt(toMs),
        ],
      ).get();

      int creditInvoicesCount = 0;
      int partialPaymentInvoicesCount = 0;
      int totalCreditAndPartialSalesMinor = 0;
      int totalInitialPaidOnPartialMinor = 0;
      final custInvCountMap = <String, int>{};
      final custInvNetMap = <String, int>{};

      for (final r in creditInvoiceStatsRows) {
        final cid = r.readNullable<String>('customer_id') ?? '';
        final pStatus = r.read<String>('payment_status');
        final cnt = r.read<int>('inv_count');
        final netSum = r.read<int>('net_sum');
        final paidSum = r.read<int>('paid_sum');

        if (pStatus == 'UNPAID') {
          creditInvoicesCount += cnt;
        } else if (pStatus == 'PARTIALLY_PAID') {
          partialPaymentInvoicesCount += cnt;
          totalInitialPaidOnPartialMinor += paidSum;
        }
        totalCreditAndPartialSalesMinor += netSum;
        if (cid.isNotEmpty) {
          custInvCountMap[cid] = (custInvCountMap[cid] ?? 0) + cnt;
          custInvNetMap[cid] = (custInvNetMap[cid] ?? 0) + netSum;
        }
      }

      int totalReceiptsCollectedMinor = 0;
      final custRecCountMap = <String, int>{};
      final custRecSumMap = <String, int>{};
      for (final r in customerReceiptStatsRows) {
        final cid = r.read<String>('customer_id');
        final cnt = r.read<int>('rec_count');
        final sum = r.read<int>('rec_sum');
        totalReceiptsCollectedMinor += sum;
        custRecCountMap[cid] = cnt;
        custRecSumMap[cid] = sum;
      }

      int activeCustomersCount = 0;
      int customersWithBalanceCount = 0;
      int overCreditLimitCount = 0;
      int totalOutstandingReceivablesMinor = 0;
      final customerBreakdowns = <CustomerReceivableReportRow>[];

      for (final c in customerRowsDb) {
        final cid = c.read<String>('id');
        final isActive = c.read<int>('is_active') == 1;
        final bal = c.read<int>('current_balance_minor');
        final limit = c.read<int>('credit_limit_minor');
        if (isActive) activeCustomersCount++;
        if (bal > 0) {
          customersWithBalanceCount++;
          totalOutstandingReceivablesMinor += bal;
        }
        if (limit > 0 && bal > limit) {
          overCreditLimitCount++;
        }
        customerBreakdowns.add(
          CustomerReceivableReportRow(
            customerId: cid,
            customerCode: c.read<String>('code'),
            nameAr: c.read<String>('name_ar'),
            creditInvoicesCount: custInvCountMap[cid] ?? 0,
            creditSalesNetMinor: custInvNetMap[cid] ?? 0,
            receiptsCount: custRecCountMap[cid] ?? 0,
            receiptsCollectedMinor: custRecSumMap[cid] ?? 0,
            currentBalanceMinor: bal,
            creditLimitMinor: limit,
          ),
        );
      }

      final nowDt = DateTime.now();
      final todayStartMs =
          DateTime(nowDt.year, nowDt.month, nowDt.day).millisecondsSinceEpoch;
      final todayEndMs = DateTime(nowDt.year, nowDt.month, nowDt.day, 23, 59, 59, 999)
          .millisecondsSinceEpoch;

      final dueRows = await _db.customSelect(
        '''
        SELECT
          COUNT(CASE WHEN due_date IS NOT NULL AND due_date < ? THEN 1 END) AS overdue_cnt,
          COALESCE(SUM(CASE WHEN due_date IS NOT NULL AND due_date < ? THEN remaining_amount_minor ELSE 0 END), 0) AS overdue_amt,
          COUNT(CASE WHEN due_date IS NOT NULL AND due_date >= ? AND due_date <= ? THEN 1 END) AS due_today_cnt
        FROM sales_invoices
        WHERE company_id = ?
          ${genericBranchFilter.sqlClause}
          AND status != 'VOIDED'
          AND invoice_type = 'SALE'
          AND remaining_amount_minor > 0
        ''',
        variables: [
          Variable.withInt(todayStartMs),
          Variable.withInt(todayStartMs),
          Variable.withInt(todayStartMs),
          Variable.withInt(todayEndMs),
          Variable.withString(companyId),
          ...genericBranchFilter.vars,
        ],
      ).getSingle();

      final customersReport = CustomersReportSummaryEntity(
        totalActiveCustomersCount: activeCustomersCount,
        customersWithBalanceCount: customersWithBalanceCount,
        overCreditLimitCount: overCreditLimitCount,
        creditInvoicesCount: creditInvoicesCount,
        partialPaymentInvoicesCount: partialPaymentInvoicesCount,
        overdueInvoicesCount: dueRows.read<int>('overdue_cnt'),
        overdueAmountMinor: dueRows.read<int>('overdue_amt'),
        dueTodayInvoicesCount: dueRows.read<int>('due_today_cnt'),
        totalCreditAndPartialSalesMinor: totalCreditAndPartialSalesMinor,
        totalInitialPaidOnPartialMinor: totalInitialPaidOnPartialMinor,
        totalReceiptsCollectedMinor: totalReceiptsCollectedMinor,
        totalOutstandingReceivablesMinor: totalOutstandingReceivablesMinor,
        customerBreakdowns: customerBreakdowns,
      );

      // =======================================================================
      // SECTION J: EMPLOYEES, ATTENDANCE, ADVANCES & PAYROLL (REPORT 14)
      // =======================================================================
      final employeeRowsDb = await _db.customSelect(
        '''
        SELECT id, code, full_name_ar, job_title_ar, base_salary_minor, outstanding_advances_minor, is_active
        FROM employees
        WHERE company_id = ? AND deleted_at IS NULL
        ORDER BY full_name_ar ASC
        ''',
        variables: [Variable.withString(companyId)],
      ).get();

      final attendanceRowsDb = await _db.customSelect(
        '''
        SELECT
          employee_id,
          status,
          COUNT(*) AS att_count,
          COALESCE(SUM(worked_minutes + overtime_minutes), 0) AS worked_mins
        FROM employee_attendance
        WHERE company_id = ?
          ${genericBranchFilter.sqlClause}
          ${fromMs != null ? 'AND created_at >= ?' : ''}
          ${toMs != null ? 'AND created_at <= ?' : ''}
        GROUP BY employee_id, status
        ''',
        variables: [
          Variable.withString(companyId),
          ...genericBranchFilter.vars,
          if (fromMs != null) Variable.withInt(fromMs),
          if (toMs != null) Variable.withInt(toMs),
        ],
      ).get();

      final empFinRowsDb = await _db.customSelect(
        '''
        SELECT
          employee_id,
          transaction_type,
          COALESCE(SUM(amount_minor), 0) AS tx_sum
        FROM employee_financial_transactions
        WHERE company_id = ?
          ${genericBranchFilter.sqlClause}
          AND is_reversed = 0
          ${fromMs != null ? 'AND created_at >= ?' : ''}
          ${toMs != null ? 'AND created_at <= ?' : ''}
        GROUP BY employee_id, transaction_type
        ''',
        variables: [
          Variable.withString(companyId),
          ...genericBranchFilter.vars,
          if (fromMs != null) Variable.withInt(fromMs),
          if (toMs != null) Variable.withInt(toMs),
        ],
      ).get();

      final empPresentMap = <String, int>{};
      final empAbsentMap = <String, int>{};
      final empWorkedMinsMap = <String, int>{};
      int totalPresentRecordsCount = 0;
      int totalAbsentRecordsCount = 0;

      for (final r in attendanceRowsDb) {
        final eid = r.read<String>('employee_id');
        final st = r.read<String>('status');
        final cnt = r.read<int>('att_count');
        final mins = r.read<int>('worked_mins');
        empWorkedMinsMap[eid] = (empWorkedMinsMap[eid] ?? 0) + mins;
        if (st == 'PRESENT' || st == 'LATE') {
          empPresentMap[eid] = (empPresentMap[eid] ?? 0) + cnt;
          totalPresentRecordsCount += cnt;
        } else if (st == 'ABSENT') {
          empAbsentMap[eid] = (empAbsentMap[eid] ?? 0) + cnt;
          totalAbsentRecordsCount += cnt;
        }
      }

      final empAdvancesMap = <String, int>{};
      final empBonusesMap = <String, int>{};
      final empDeductionsMap = <String, int>{};
      final empSalariesMap = <String, int>{};
      int totalAdvancesIssuedMinor = 0;
      int totalBonusesPaidMinor = 0;
      int totalDeductionsMinor = 0;
      int totalSalariesPaidMinor = 0;

      for (final r in empFinRowsDb) {
        final eid = r.read<String>('employee_id');
        final txType = r.read<String>('transaction_type');
        final sum = r.read<int>('tx_sum');
        if (txType == 'ADVANCE') {
          empAdvancesMap[eid] = (empAdvancesMap[eid] ?? 0) + sum;
          totalAdvancesIssuedMinor += sum;
        } else if (txType == 'BONUS') {
          empBonusesMap[eid] = (empBonusesMap[eid] ?? 0) + sum;
          totalBonusesPaidMinor += sum;
        } else if (txType == 'DEDUCTION') {
          empDeductionsMap[eid] = (empDeductionsMap[eid] ?? 0) + sum;
          totalDeductionsMinor += sum;
        } else if (txType == 'SALARY') {
          empSalariesMap[eid] = (empSalariesMap[eid] ?? 0) + sum;
          totalSalariesPaidMinor += sum;
        }
      }

      int totalActiveEmployeesCount = 0;
      int totalOutstandingAdvancesMinor = 0;
      int totalCommissionEarnedMinor = 0;
      final employeeBreakdowns = <EmployeePayrollReportRow>[];

      // Commission earned in the same period as the payroll report. A missing
      // table on an old install must not break the whole report.
      final empCommissionMap = <String, int>{};
      try {
        final commissionRows = await _db.customSelect(
          '''
          SELECT employee_id, SUM(commission_minor) AS total_minor
          FROM employee_commissions
          WHERE company_id = ?
            AND computed_at >= ?
            AND computed_at <= ?
          GROUP BY employee_id;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withInt(filter.fromEpochMs ??
                DateTime(2000).millisecondsSinceEpoch),
            Variable.withInt(filter.toEpochMs ??
                DateTime.now().millisecondsSinceEpoch),
          ],
        ).get();
        for (final row in commissionRows) {
          final total = row.read<int>('total_minor');
          empCommissionMap[row.read<String>('employee_id')] = total;
          totalCommissionEarnedMinor += total;
        }
      } catch (_) {}

      for (final e in employeeRowsDb) {
        final eid = e.read<String>('id');
        final isActive = e.read<int>('is_active') == 1;
        final advBal = e.read<int>('outstanding_advances_minor');
        if (isActive) totalActiveEmployeesCount++;
        if (advBal > 0) totalOutstandingAdvancesMinor += advBal;
        employeeBreakdowns.add(
          EmployeePayrollReportRow(
            employeeId: eid,
            employeeCode: e.read<String>('code'),
            fullName: e.read<String>('full_name_ar'),
            jobTitle: e.read<String>('job_title_ar'),
            salaryAmountMinor: e.read<int>('base_salary_minor'),
            presentDaysCount: empPresentMap[eid] ?? 0,
            absentDaysCount: empAbsentMap[eid] ?? 0,
            totalWorkedMinutes: empWorkedMinsMap[eid] ?? 0,
            advancesIssuedMinor: empAdvancesMap[eid] ?? 0,
            bonusesPaidMinor: empBonusesMap[eid] ?? 0,
            deductionsMinor: empDeductionsMap[eid] ?? 0,
            salariesPaidMinor: empSalariesMap[eid] ?? 0,
            currentAdvanceBalanceMinor: advBal,
            commissionEarnedMinor: empCommissionMap[eid] ?? 0,
          ),
        );
      }

      final employeesReport = EmployeesReportSummaryEntity(
        totalActiveEmployeesCount: totalActiveEmployeesCount,
        totalPresentRecordsCount: totalPresentRecordsCount,
        totalAbsentRecordsCount: totalAbsentRecordsCount,
        totalAdvancesIssuedMinor: totalAdvancesIssuedMinor,
        totalBonusesPaidMinor: totalBonusesPaidMinor,
        totalDeductionsMinor: totalDeductionsMinor,
        totalSalariesPaidMinor: totalSalariesPaidMinor,
        totalOutstandingAdvancesMinor: totalOutstandingAdvancesMinor,
        totalCommissionEarnedMinor: totalCommissionEarnedMinor,
        employeeBreakdowns: employeeBreakdowns,
      );

      return Right(
        ComprehensiveBusinessReportBundle(
          appliedFilter: filter,
          generatedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
          dailySales: dailySales,
          monthlySales: monthlySales,
          salesByBranch: salesByBranch,
          salesByCashier: salesByCashier,
          bestSellingProducts: bestSellingProducts,
          inventoryStockReport: inventoryStockReport,
          purchasesReport: purchasesReport,
          expensesReport: expensesReport,
          shiftsReport: shiftsReport,
          transfersReport: transfersReport,
          returnsReport: returnsReport,
          estimatedProfitReport: estimatedProfitReport,
          customersReport: customersReport,
          employeesReport: employeesReport,
          reconciliationCheck: reconciliationCheck,
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_REPORTS_GENERATION_FAILED',
          messageAr: 'تعذر إنشاء التقارير المالية والتشغيلية: $e',
          messageEn: 'Failed to generate business reports: $e',
        ),
      );
    }
  }
}

class _PeriodSalesAccumulator {
  final String periodKey;
  int salesInvoicesCount = 0;
  int returnInvoicesCount = 0;
  int voidedInvoicesCount = 0;
  int grossSalesMinor = 0;
  int discountsTotalMinor = 0;
  int salesReturnsGrossMinor = 0;
  int salesReturnsNetMinor = 0;
  int salesTaxMinor = 0;
  int returnsTaxMinor = 0;
  int salesNetInclTaxMinor = 0;
  int grossCogsMinor = 0;
  int returnsCogsMinor = 0;

  _PeriodSalesAccumulator(this.periodKey);

  void recordSale({
    required int subtotalMinor,
    required int discountMinor,
    required int taxMinor,
    required int netInclTaxMinor,
    required int cogsMinor,
  }) {
    salesInvoicesCount++;
    grossSalesMinor += subtotalMinor;
    discountsTotalMinor += discountMinor;
    salesTaxMinor += taxMinor;
    salesNetInclTaxMinor += netInclTaxMinor;
    grossCogsMinor += cogsMinor;
  }

  void recordReturn({
    required int subtotalMinor,
    required int taxMinor,
    required int netInclTaxMinor,
    required int cogsMinor,
  }) {
    returnInvoicesCount++;
    salesReturnsGrossMinor += subtotalMinor;
    salesReturnsNetMinor += netInclTaxMinor;
    returnsTaxMinor += taxMinor;
    returnsCogsMinor += cogsMinor;
  }

  PeriodSalesBucketEntity toEntity() {
    final netSalesInclTax = salesNetInclTaxMinor - salesReturnsNetMinor;
    final netSalesExclTax = (salesNetInclTaxMinor - salesTaxMinor) -
        (salesReturnsNetMinor - returnsTaxMinor);
    final netCogs = grossCogsMinor - returnsCogsMinor;
    return PeriodSalesBucketEntity(
      periodKey: periodKey,
      salesInvoicesCount: salesInvoicesCount,
      returnInvoicesCount: returnInvoicesCount,
      voidedInvoicesCount: voidedInvoicesCount,
      grossSalesMinor: grossSalesMinor,
      discountsTotalMinor: discountsTotalMinor,
      salesReturnsGrossMinor: salesReturnsGrossMinor,
      salesReturnsNetMinor: salesReturnsNetMinor,
      salesTaxMinor: salesTaxMinor,
      returnsTaxMinor: returnsTaxMinor,
      netSalesInclTaxMinor: netSalesInclTax,
      netSalesExclTaxMinor: netSalesExclTax,
      netCogsMinor: netCogs,
      estimatedGrossProfitMinor: netSalesExclTax - netCogs,
    );
  }
}

class _BranchSalesAccumulator {
  final String branchId;
  final String branchCode;
  final String branchNameAr;
  int salesCount = 0;
  int returnsCount = 0;
  int grossSalesMinor = 0;
  int discountsMinor = 0;
  int returnsNetMinor = 0;
  int salesTaxMinor = 0;
  int returnsTaxMinor = 0;
  int salesNetInclTaxMinor = 0;
  int grossCogsMinor = 0;
  int returnsCogsMinor = 0;

  _BranchSalesAccumulator({
    required this.branchId,
    required this.branchCode,
    required this.branchNameAr,
  });

  void recordSale({
    required int subtotalMinor,
    required int discountMinor,
    required int taxMinor,
    required int netInclTaxMinor,
    required int cogsMinor,
  }) {
    salesCount++;
    grossSalesMinor += subtotalMinor;
    discountsMinor += discountMinor;
    salesTaxMinor += taxMinor;
    salesNetInclTaxMinor += netInclTaxMinor;
    grossCogsMinor += cogsMinor;
  }

  void recordReturn({
    required int taxMinor,
    required int netInclTaxMinor,
    required int cogsMinor,
  }) {
    returnsCount++;
    returnsNetMinor += netInclTaxMinor;
    returnsTaxMinor += taxMinor;
    returnsCogsMinor += cogsMinor;
  }

  BranchSalesReportItem toEntity() {
    final netInclTax = salesNetInclTaxMinor - returnsNetMinor;
    final netExclTax = (salesNetInclTaxMinor - salesTaxMinor) -
        (returnsNetMinor - returnsTaxMinor);
    final netCogs = grossCogsMinor - returnsCogsMinor;
    return BranchSalesReportItem(
      branchId: branchId,
      branchCode: branchCode,
      branchNameAr: branchNameAr,
      salesCount: salesCount,
      returnsCount: returnsCount,
      grossSalesMinor: grossSalesMinor,
      discountsMinor: discountsMinor,
      returnsNetMinor: returnsNetMinor,
      netTaxMinor: salesTaxMinor - returnsTaxMinor,
      netSalesInclTaxMinor: netInclTax,
      netSalesExclTaxMinor: netExclTax,
      netCogsMinor: netCogs,
      estimatedGrossProfitMinor: netExclTax - netCogs,
    );
  }
}

class _CashierSalesAccumulator {
  final String cashierUserId;
  final String cashierNameAr;
  int salesCount = 0;
  int returnsCount = 0;
  int voidedCount = 0;
  int grossSalesMinor = 0;
  int discountsMinor = 0;
  int returnsNetMinor = 0;
  int salesTaxMinor = 0;
  int returnsTaxMinor = 0;
  int salesNetInclTaxMinor = 0;

  _CashierSalesAccumulator({
    required this.cashierUserId,
    required this.cashierNameAr,
  });

  void recordSale({
    required int subtotalMinor,
    required int discountMinor,
    required int taxMinor,
    required int netInclTaxMinor,
  }) {
    salesCount++;
    grossSalesMinor += subtotalMinor;
    discountsMinor += discountMinor;
    salesTaxMinor += taxMinor;
    salesNetInclTaxMinor += netInclTaxMinor;
  }

  void recordReturn({
    required int taxMinor,
    required int netInclTaxMinor,
  }) {
    returnsCount++;
    returnsNetMinor += netInclTaxMinor;
    returnsTaxMinor += taxMinor;
  }

  CashierSalesReportItem toEntity() {
    final netInclTax = salesNetInclTaxMinor - returnsNetMinor;
    final netExclTax = (salesNetInclTaxMinor - salesTaxMinor) -
        (returnsNetMinor - returnsTaxMinor);
    return CashierSalesReportItem(
      cashierUserId: cashierUserId,
      cashierNameAr: cashierNameAr,
      salesCount: salesCount,
      returnsCount: returnsCount,
      voidedCount: voidedCount,
      grossSalesMinor: grossSalesMinor,
      discountsMinor: discountsMinor,
      returnsNetMinor: returnsNetMinor,
      netSalesInclTaxMinor: netInclTax,
      netSalesExclTaxMinor: netExclTax,
    );
  }
}

class _CategoryProfitAccumulator {
  final String categoryId;
  final String categoryNameAr;
  int netRevenueInclTaxMinor = 0;
  int netRevenueExclTaxMinor = 0;
  int netCogsMinor = 0;
  int soldBaseQtyScaled = 0;
  int lineCount = 0;

  _CategoryProfitAccumulator({
    required this.categoryId,
    required this.categoryNameAr,
  });
}

class _ProductSalesAccumulator {
  final String productId;
  final String variantId;
  final String sku;
  final String productNameAr;
  final String variantNameAr;
  final String baseUnitNameAr;
  int grossSoldBaseQtyScaled = 0;
  int returnedBaseQtyScaled = 0;
  int grossRevenueMinor = 0;
  int totalDiscountsMinor = 0;
  int netRevenueExclTaxMinor = 0;
  int netRevenueInclTaxMinor = 0;
  int netCogsMinor = 0;

  _ProductSalesAccumulator({
    required this.productId,
    required this.variantId,
    required this.sku,
    required this.productNameAr,
    required this.variantNameAr,
    required this.baseUnitNameAr,
  });

  BestSellingProductReportItem toEntity() {
    return BestSellingProductReportItem(
      productId: productId,
      variantId: variantId,
      sku: sku,
      productNameAr: productNameAr,
      variantNameAr: variantNameAr,
      baseUnitNameAr: baseUnitNameAr,
      grossSoldBaseQtyScaled: grossSoldBaseQtyScaled,
      returnedBaseQtyScaled: returnedBaseQtyScaled,
      netSoldBaseQtyScaled: grossSoldBaseQtyScaled - returnedBaseQtyScaled,
      grossRevenueMinor: grossRevenueMinor,
      totalDiscountsMinor: totalDiscountsMinor,
      netRevenueExclTaxMinor: netRevenueExclTaxMinor,
      netRevenueInclTaxMinor: netRevenueInclTaxMinor,
      netCogsMinor: netCogsMinor,
      estimatedGrossProfitMinor: netRevenueExclTaxMinor - netCogsMinor,
    );
  }
}

class _SupplierPurchasesAccumulator {
  final String supplierId;
  final String supplierNameAr;
  final int currentBalanceMinor;
  int receivedInvoicesCount = 0;
  int returnInvoicesCount = 0;
  int grossPurchasesMinor = 0;
  int purchaseReturnsMinor = 0;
  int paidAmountMinor = 0;

  _SupplierPurchasesAccumulator({
    required this.supplierId,
    required this.supplierNameAr,
    required this.currentBalanceMinor,
  });

  SupplierPurchaseBreakdownItem toEntity() {
    return SupplierPurchaseBreakdownItem(
      supplierId: supplierId,
      supplierNameAr: supplierNameAr,
      receivedInvoicesCount: receivedInvoicesCount,
      returnInvoicesCount: returnInvoicesCount,
      grossPurchasesMinor: grossPurchasesMinor,
      purchaseReturnsMinor: purchaseReturnsMinor,
      netPurchasesMinor: grossPurchasesMinor - purchaseReturnsMinor,
      paidAmountMinor: paidAmountMinor,
      currentBalanceMinor: currentBalanceMinor,
    );
  }
}

class _ExpenseCategoryAccumulator {
  final String categoryId;
  final String categoryNameAr;
  int activeExpensesCount = 0;
  int reversedExpensesCount = 0;
  int activeAmountMinor = 0;
  int reversedAmountMinor = 0;

  _ExpenseCategoryAccumulator({
    required this.categoryId,
    required this.categoryNameAr,
  });

  ExpenseCategoryBreakdownItem toEntity() {
    return ExpenseCategoryBreakdownItem(
      categoryId: categoryId,
      categoryNameAr: categoryNameAr,
      activeExpensesCount: activeExpensesCount,
      reversedExpensesCount: reversedExpensesCount,
      activeAmountMinor: activeAmountMinor,
      reversedAmountMinor: reversedAmountMinor,
    );
  }
}
