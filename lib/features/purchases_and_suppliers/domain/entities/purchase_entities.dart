import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';

/// Purchase document types.
enum PurchaseInvoiceType {
  purchase('PURCHASE'),
  purchaseReturn('PURCHASE_RETURN');

  final String code;
  const PurchaseInvoiceType(this.code);

  static PurchaseInvoiceType fromCode(String raw) {
    return PurchaseInvoiceType.values.firstWhere(
      (e) => e.code == raw,
      orElse: () => PurchaseInvoiceType.purchase,
    );
  }

  String labelAr() =>
      this == PurchaseInvoiceType.purchase ? 'فاتورة مشتريات' : 'مرتجع مشتريات';
}

/// Lifecycle statuses for a Purchase Invoice.
enum PurchaseInvoiceStatus {
  draft('DRAFT'),
  received('RECEIVED'),
  partiallyReturned('PARTIALLY_RETURNED'),
  returned('RETURNED');

  final String code;
  const PurchaseInvoiceStatus(this.code);

  static PurchaseInvoiceStatus fromCode(String raw) {
    return PurchaseInvoiceStatus.values.firstWhere(
      (e) => e.code == raw,
      orElse: () => PurchaseInvoiceStatus.draft,
    );
  }

  String labelAr() {
    switch (this) {
      case PurchaseInvoiceStatus.draft:
        return 'مسودة (بانتظار الاستلام)';
      case PurchaseInvoiceStatus.received:
        return 'تم استلام البضاعة بالمستودع';
      case PurchaseInvoiceStatus.partiallyReturned:
        return 'مستلمة (مرتجع جزئي)';
      case PurchaseInvoiceStatus.returned:
        return 'مرتجعة بالكامل للمورد';
    }
  }
}

/// Payment methods supported for supplier settlements.
enum SupplierPaymentMethod {
  cash('CASH'),
  bankTransfer('BANK_TRANSFER'),
  check('CHECK');

  final String code;
  const SupplierPaymentMethod(this.code);

  static SupplierPaymentMethod fromCode(String raw) {
    return SupplierPaymentMethod.values.firstWhere(
      (e) => e.code == raw,
      orElse: () => SupplierPaymentMethod.cash,
    );
  }

  String labelAr() {
    switch (this) {
      case SupplierPaymentMethod.cash:
        return 'نقدي (Cash)';
      case SupplierPaymentMethod.bankTransfer:
        return 'تحويل بنكي (Bank Transfer)';
      case SupplierPaymentMethod.check:
        return 'شيك (Check)';
    }
  }
}

/// Supplier Entity scoped to a Company with deterministic balance tracking.
/// Financial Balance Rule:
/// `currentBalanceMinor == openingBalanceMinor + totalInvoicedMinor - totalReturnedMinor - totalPaidMinor`
class SupplierEntity {
  final String id;
  final String companyId;
  final String code;
  final String nameAr;
  final String? nameEn;
  final String? phone;
  final String? email;
  final String? taxNumber;
  final String? address;
  final String currencyCode;
  final int openingBalanceMinor;
  final int totalInvoicedMinor;
  final int totalReturnedMinor;
  final int totalPaidMinor;
  final int currentBalanceMinor;
  final String? notes;
  final bool isActive;
  final int createdAt;
  final List<String> assignedBranchIds;
  final int branchInvoicedMinor;
  final int branchPaidMinor;
  final int branchBalanceMinor;

  const SupplierEntity({
    required this.id,
    required this.companyId,
    required this.code,
    required this.nameAr,
    this.nameEn,
    this.phone,
    this.email,
    this.taxNumber,
    this.address,
    this.currencyCode = 'SAR',
    this.openingBalanceMinor = 0,
    this.totalInvoicedMinor = 0,
    this.totalReturnedMinor = 0,
    this.totalPaidMinor = 0,
    this.currentBalanceMinor = 0,
    this.notes,
    this.isActive = true,
    required this.createdAt,
    this.assignedBranchIds = const [],
    this.branchInvoicedMinor = 0,
    this.branchPaidMinor = 0,
    this.branchBalanceMinor = 0,
  });

  /// Verifies that the stored balance matches the mathematical sum of all components.
  int get expectedBalanceMinor =>
      openingBalanceMinor +
      totalInvoicedMinor -
      totalReturnedMinor -
      totalPaidMinor;

  bool get isBalanceConsistent => currentBalanceMinor == expectedBalanceMinor;
}

/// Draft line item in the Purchase Invoice Editor before saving.
class PurchaseLineDraft {
  final String draftLineKey;
  final ProductEntity product;
  final ProductVariantEntity variant;
  final UnitOfMeasureEntity unit;
  final int conversionFactorScaled; // 10000 = 1.0000 base unit
  final int quantityScaled; // scaled * 10000 in [unit]
  final int unitCostMinor; // purchase price per 1.0000 [unit] in minor units
  final int lineDiscountMinor; // discount on this line in minor units
  final int taxRateBps; // e.g., 1500 = 15.00%
  final bool isTaxInclusive;

  const PurchaseLineDraft({
    required this.draftLineKey,
    required this.product,
    required this.variant,
    required this.unit,
    this.conversionFactorScaled = AppConstants.quantityScaleFactor,
    required this.quantityScaled,
    required this.unitCostMinor,
    this.lineDiscountMinor = 0,
    this.taxRateBps = 1500,
    this.isTaxInclusive = false,
  });

  int get baseQuantityScaled => UnitConversionCalculator.toBaseQuantityScaled(
        unitQuantityScaled: quantityScaled,
        conversionFactorScaled: conversionFactorScaled,
      );

  int get lineGrossMinor =>
      ((quantityScaled * unitCostMinor) +
          (AppConstants.quantityScaleFactor ~/ 2)) ~/
      AppConstants.quantityScaleFactor;

  PurchaseLineDraft copyWith({
    int? quantityScaled,
    int? unitCostMinor,
    int? lineDiscountMinor,
    int? conversionFactorScaled,
    UnitOfMeasureEntity? unit,
  }) {
    return PurchaseLineDraft(
      draftLineKey: draftLineKey,
      product: product,
      variant: variant,
      unit: unit ?? this.unit,
      conversionFactorScaled:
          conversionFactorScaled ?? this.conversionFactorScaled,
      quantityScaled: quantityScaled ?? this.quantityScaled,
      unitCostMinor: unitCostMinor ?? this.unitCostMinor,
      lineDiscountMinor: lineDiscountMinor ?? this.lineDiscountMinor,
      taxRateBps: taxRateBps,
      isTaxInclusive: isTaxInclusive,
    );
  }
}

/// Calculated purchase line breakdown including allocated invoice discount,
/// allocated landed/additional costs, effective base unit cost, and tax.
class CalculatedPurchaseLine {
  final PurchaseLineDraft item;
  final int lineGrossMinor;
  final int lineDiscountMinor;
  final int allocatedInvoiceDiscountMinor;
  final int allocatedLandedCostMinor;
  final int effectiveBaseUnitCostMinor;
  final int lineTaxMinor;
  final int lineNetMinor;

  const CalculatedPurchaseLine({
    required this.item,
    required this.lineGrossMinor,
    required this.lineDiscountMinor,
    required this.allocatedInvoiceDiscountMinor,
    required this.allocatedLandedCostMinor,
    required this.effectiveBaseUnitCostMinor,
    required this.lineTaxMinor,
    required this.lineNetMinor,
  });
}

/// Deterministic Purchase Totals & Landed Cost Calculator.
/// Allocates invoice-level discounts and additional purchase costs (shipping/customs/handling)
/// pro-rata across lines so inventory valuation receives the exact historical landed cost.
class PurchaseTotals {
  final List<CalculatedPurchaseLine> calculatedLines;
  final int subtotalMinor;
  final int lineDiscountsTotalMinor;
  final int invoiceDiscountMinor;
  final int additionalCostsMinor;
  final int taxTotalMinor;
  final int netTotalMinor;

  const PurchaseTotals({
    required this.calculatedLines,
    required this.subtotalMinor,
    required this.lineDiscountsTotalMinor,
    required this.invoiceDiscountMinor,
    required this.additionalCostsMinor,
    required this.taxTotalMinor,
    required this.netTotalMinor,
  });

  int get totalDiscountsMinor =>
      lineDiscountsTotalMinor + invoiceDiscountMinor;

  static PurchaseTotals calculate({
    required List<PurchaseLineDraft> items,
    int invoiceDiscountMinor = 0,
    int additionalCostsMinor = 0,
  }) {
    if (items.isEmpty) {
      return const PurchaseTotals(
        calculatedLines: [],
        subtotalMinor: 0,
        lineDiscountsTotalMinor: 0,
        invoiceDiscountMinor: 0,
        additionalCostsMinor: 0,
        taxTotalMinor: 0,
        netTotalMinor: 0,
      );
    }

    int subtotal = 0;
    int lineDiscountsTotal = 0;
    int totalAfterLineDiscounts = 0;

    for (final item in items) {
      final gross = item.lineGrossMinor;
      final clampedDisc = item.lineDiscountMinor.clamp(0, gross);
      subtotal += gross;
      lineDiscountsTotal += clampedDisc;
      totalAfterLineDiscounts += (gross - clampedDisc);
    }

    final effectiveInvDiscount =
        invoiceDiscountMinor.clamp(0, totalAfterLineDiscounts);
    final effectiveAdditionalCosts =
        additionalCostsMinor < 0 ? 0 : additionalCostsMinor;

    int remainingInvDiscount = effectiveInvDiscount;
    int remainingLandedCosts = effectiveAdditionalCosts;
    int taxTotal = 0;
    int netTotal = 0;
    final lines = <CalculatedPurchaseLine>[];

    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final gross = item.lineGrossMinor;
      final lineDisc = item.lineDiscountMinor.clamp(0, gross);
      final afterLineDisc = gross - lineDisc;

      int allocatedInvDisc = 0;
      if (effectiveInvDiscount > 0 && totalAfterLineDiscounts > 0) {
        if (i == items.length - 1) {
          allocatedInvDisc = remainingInvDiscount.clamp(0, afterLineDisc);
        } else {
          allocatedInvDisc =
              ((afterLineDisc * effectiveInvDiscount) ~/
                      totalAfterLineDiscounts)
                  .clamp(0, afterLineDisc);
          remainingInvDiscount -= allocatedInvDisc;
        }
      }

      int allocatedLanded = 0;
      if (effectiveAdditionalCosts > 0) {
        if (i == items.length - 1) {
          allocatedLanded = remainingLandedCosts;
        } else if (totalAfterLineDiscounts > 0) {
          allocatedLanded =
              (afterLineDisc * effectiveAdditionalCosts) ~/
                  totalAfterLineDiscounts;
          remainingLandedCosts -= allocatedLanded;
        } else {
          allocatedLanded = effectiveAdditionalCosts ~/ items.length;
          remainingLandedCosts -= allocatedLanded;
        }
      }

      final taxableMerchandiseAmount = afterLineDisc - allocatedInvDisc;
      final rateBps = item.taxRateBps;
      int lineTax = 0;
      int lineMerchandiseNet = taxableMerchandiseAmount;

      if (rateBps > 0 && taxableMerchandiseAmount > 0) {
        if (item.isTaxInclusive) {
          lineTax =
              (taxableMerchandiseAmount * rateBps) ~/ (10000 + rateBps);
          lineMerchandiseNet = taxableMerchandiseAmount;
        } else {
          lineTax = (taxableMerchandiseAmount * rateBps) ~/ 10000;
          lineMerchandiseNet = taxableMerchandiseAmount + lineTax;
        }
      }

      final lineNet = lineMerchandiseNet + allocatedLanded;

      // Effective cost per 1.0000 base unit (before recoverable VAT, including landed cost)
      final totalInventoryCostForLine =
          (taxableMerchandiseAmount - (item.isTaxInclusive ? lineTax : 0)) +
              allocatedLanded;
      final baseQtyScaled = item.baseQuantityScaled;
      final effectiveBaseUnitCostMinor = baseQtyScaled > 0
          ? ((totalInventoryCostForLine * AppConstants.quantityScaleFactor) +
                  (baseQtyScaled ~/ 2)) ~/
              baseQtyScaled
          : item.unitCostMinor;

      taxTotal += lineTax;
      netTotal += lineNet;

      lines.add(
        CalculatedPurchaseLine(
          item: item,
          lineGrossMinor: gross,
          lineDiscountMinor: lineDisc,
          allocatedInvoiceDiscountMinor: allocatedInvDisc,
          allocatedLandedCostMinor: allocatedLanded,
          effectiveBaseUnitCostMinor: effectiveBaseUnitCostMinor,
          lineTaxMinor: lineTax,
          lineNetMinor: lineNet,
        ),
      );
    }

    return PurchaseTotals(
      calculatedLines: lines,
      subtotalMinor: subtotal,
      lineDiscountsTotalMinor: lineDiscountsTotal,
      invoiceDiscountMinor: effectiveInvDiscount,
      additionalCostsMinor: effectiveAdditionalCosts,
      taxTotalMinor: taxTotal,
      netTotalMinor: netTotal,
    );
  }
}

/// Persisted Purchase Invoice or Purchase Return Entity.
class PurchaseInvoiceEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String branchNameAr;
  final String warehouseId;
  final String warehouseNameAr;
  final String supplierId;
  final String supplierNameSnapshot;
  final String invoiceNumber;
  final String? supplierReferenceNumber;
  final PurchaseInvoiceType invoiceType;
  final PurchaseInvoiceStatus status;
  final String? originalInvoiceId;
  final String currencyCode;
  final int subtotalMinor;
  final int lineDiscountsTotalMinor;
  final int invoiceDiscountMinor;
  final int additionalCostsMinor;
  final int taxTotalMinor;
  final int netTotalMinor;
  final int paidAmountMinor;
  final String idempotencyKey;
  final String? receiveIdempotencyKey;
  final String createdByUserId;
  final String? receivedByUserId;
  final String? notes;
  final int createdAt;
  final int? receivedAt;
  final List<PurchaseInvoiceLineEntity> lines;

  const PurchaseInvoiceEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.branchNameAr,
    required this.warehouseId,
    required this.warehouseNameAr,
    required this.supplierId,
    required this.supplierNameSnapshot,
    required this.invoiceNumber,
    this.supplierReferenceNumber,
    required this.invoiceType,
    required this.status,
    this.originalInvoiceId,
    required this.currencyCode,
    required this.subtotalMinor,
    required this.lineDiscountsTotalMinor,
    required this.invoiceDiscountMinor,
    required this.additionalCostsMinor,
    required this.taxTotalMinor,
    required this.netTotalMinor,
    required this.paidAmountMinor,
    required this.idempotencyKey,
    this.receiveIdempotencyKey,
    required this.createdByUserId,
    this.receivedByUserId,
    this.notes,
    required this.createdAt,
    this.receivedAt,
    this.lines = const [],
  });

  PurchaseInvoiceEntity get invoice => this;

  int get outstandingAmountMinor {
    final rem = netTotalMinor - paidAmountMinor;
    return rem < 0 ? 0 : rem;
  }

  bool get canReceive =>
      invoiceType == PurchaseInvoiceType.purchase &&
      status == PurchaseInvoiceStatus.draft;

  bool get canReturn =>
      invoiceType == PurchaseInvoiceType.purchase &&
      (status == PurchaseInvoiceStatus.received ||
          status == PurchaseInvoiceStatus.partiallyReturned) &&
      lines.any((l) => l.remainingReturnableQtyScaled > 0);
}

/// Persisted Historical Purchase Invoice Line Entity.
class PurchaseInvoiceLineEntity {
  final String id;
  final String companyId;
  final String invoiceId;
  final String? originalLineId;
  final String productId;
  final String variantId;
  final String unitId;
  final String productSkuSnapshot;
  final String productNameArSnapshot;
  final String variantNameArSnapshot;
  final String unitNameArSnapshot;
  final int conversionFactorScaled;
  final int quantityScaled;
  final int baseQuantityScaled;
  final int returnedQuantityScaled;
  final int unitCostMinor;
  final int lineGrossMinor;
  final int lineDiscountMinor;
  final int allocatedInvoiceDiscountMinor;
  final int allocatedLandedCostMinor;
  final int effectiveBaseUnitCostMinor;
  final int taxRateBpsSnapshot;
  final bool isTaxInclusiveSnapshot;
  final int lineTaxMinor;
  final int lineNetMinor;

  const PurchaseInvoiceLineEntity({
    required this.id,
    required this.companyId,
    required this.invoiceId,
    this.originalLineId,
    required this.productId,
    required this.variantId,
    required this.unitId,
    required this.productSkuSnapshot,
    required this.productNameArSnapshot,
    required this.variantNameArSnapshot,
    required this.unitNameArSnapshot,
    required this.conversionFactorScaled,
    required this.quantityScaled,
    required this.baseQuantityScaled,
    required this.returnedQuantityScaled,
    required this.unitCostMinor,
    required this.lineGrossMinor,
    required this.lineDiscountMinor,
    required this.allocatedInvoiceDiscountMinor,
    required this.allocatedLandedCostMinor,
    required this.effectiveBaseUnitCostMinor,
    required this.taxRateBpsSnapshot,
    required this.isTaxInclusiveSnapshot,
    required this.lineTaxMinor,
    required this.lineNetMinor,
  });

  int get remainingReturnableQtyScaled {
    final rem = quantityScaled - returnedQuantityScaled;
    return rem < 0 ? 0 : rem;
  }
}

/// Input specification for returning a line item from a received purchase invoice.
class PurchaseReturnLineInput {
  final String originalLineId;
  final int returnQuantityScaled;

  const PurchaseReturnLineInput({
    required this.originalLineId,
    required this.returnQuantityScaled,
  });
}

/// Persisted Supplier Payment Entity.
class SupplierPaymentEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String supplierId;
  final String supplierNameAr;
  final String? purchaseInvoiceId;
  final String paymentNumber;
  final int amountMinor;
  final String currencyCode;
  final SupplierPaymentMethod paymentMethod;
  final String? referenceNumber;
  final String idempotencyKey;
  final String recordedByUserId;
  final String? notes;
  final int createdAt;

  const SupplierPaymentEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.supplierId,
    required this.supplierNameAr,
    this.purchaseInvoiceId,
    required this.paymentNumber,
    required this.amountMinor,
    required this.currencyCode,
    required this.paymentMethod,
    this.referenceNumber,
    required this.idempotencyKey,
    required this.recordedByUserId,
    this.notes,
    required this.createdAt,
  });
}

/// Filter query for Purchase History.
class PurchaseFilterQuery {
  final String? branchId;
  final String? supplierId;
  final String? warehouseId;
  final PurchaseInvoiceStatus? status;
  final PurchaseInvoiceType? invoiceType;
  final String searchQuery;

  const PurchaseFilterQuery({
    this.branchId,
    this.supplierId,
    this.warehouseId,
    this.status,
    this.invoiceType,
    this.searchQuery = '',
  });
}

class CreatePurchaseLineInput {
  final String productId;
  final String variantId;
  final String unitId;
  final int conversionFactorScaled;
  final int quantityScaled;
  final int unitCostMinor;
  final int lineDiscountMinor;
  final int taxRateBps;
  final bool isTaxInclusive;

  const CreatePurchaseLineInput({
    required this.productId,
    required this.variantId,
    required this.unitId,
    this.conversionFactorScaled = AppConstants.quantityScaleFactor,
    required this.quantityScaled,
    required this.unitCostMinor,
    this.lineDiscountMinor = 0,
    this.taxRateBps = 1500,
    this.isTaxInclusive = false,
  });

  PurchaseLineDraft toDraft() {
    return PurchaseLineDraft(
      draftLineKey: '${variantId}_$unitId',
      product: ProductEntity(
        id: productId,
        companyId: '',
        baseUnitId: unitId,
        sku: '',
        nameAr: '',
        taxRateBps: taxRateBps,
        isTaxInclusive: isTaxInclusive,
        createdAt: 0,
      ),
      variant: ProductVariantEntity(
        id: variantId,
        companyId: '',
        productId: productId,
        variantCode: '',
        nameAr: '',
        purchasePriceMinor: unitCostMinor,
        salePriceMinor: unitCostMinor,
      ),
      unit: UnitOfMeasureEntity(
        id: unitId,
        companyId: '',
        code: '',
        nameAr: '',
      ),
      conversionFactorScaled: conversionFactorScaled,
      quantityScaled: quantityScaled,
      unitCostMinor: unitCostMinor,
      lineDiscountMinor: lineDiscountMinor,
      taxRateBps: taxRateBps,
      isTaxInclusive: isTaxInclusive,
    );
  }
}

class CreatePurchaseInvoiceInput {
  final String companyId;
  final String branchId;
  final String warehouseId;
  final String supplierId;
  final String? supplierReferenceNumber;
  final String currencyCode;
  final List<CreatePurchaseLineInput> lines;
  final int invoiceDiscountMinor;
  final int additionalCostsMinor;
  final int paidAmountMinor;
  final SupplierPaymentMethod paymentMethod;
  final String idempotencyKey;
  final String? notes;

  const CreatePurchaseInvoiceInput({
    required this.companyId,
    required this.branchId,
    required this.warehouseId,
    required this.supplierId,
    this.supplierReferenceNumber,
    this.currencyCode = 'SAR',
    required this.lines,
    this.invoiceDiscountMinor = 0,
    this.additionalCostsMinor = 0,
    this.paidAmountMinor = 0,
    this.paymentMethod = SupplierPaymentMethod.cash,
    required this.idempotencyKey,
    this.notes,
  });
}

class SubmitPurchaseReturnInput {
  final String companyId;
  final String originalInvoiceId;
  final List<PurchaseReturnLineInput> lines;
  final String idempotencyKey;
  final String? notes;

  const SubmitPurchaseReturnInput({
    required this.companyId,
    required this.originalInvoiceId,
    required this.lines,
    required this.idempotencyKey,
    this.notes,
  });
}
