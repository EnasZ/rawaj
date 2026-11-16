import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';

/// Dining Table Occupancy & Status Lifecycle.
enum DiningTableStatus {
  available('AVAILABLE'),
  occupied('OCCUPIED'),
  billPrinted('BILL_PRINTED'),
  reserved('RESERVED');

  final String code;
  const DiningTableStatus(this.code);

  static DiningTableStatus fromCode(String raw) {
    return DiningTableStatus.values.firstWhere(
      (e) => e.code == raw,
      orElse: () => DiningTableStatus.available,
    );
  }

  String labelAr() {
    switch (this) {
      case DiningTableStatus.available:
        return 'متاحة (Available)';
      case DiningTableStatus.occupied:
        return 'مشغولة بطلب نشط (Occupied)';
      case DiningTableStatus.billPrinted:
        return 'بانتظار السداد (Bill Printed)';
      case DiningTableStatus.reserved:
        return 'محجوزة (Reserved)';
    }
  }
}

/// Restaurant & Cafe Service Modes.
enum RestaurantOrderType {
  dineIn('DINE_IN'),
  takeaway('TAKEAWAY'),
  delivery('DELIVERY');

  final String code;
  const RestaurantOrderType(this.code);

  static RestaurantOrderType fromCode(String raw) {
    return RestaurantOrderType.values.firstWhere(
      (e) => e.code == raw,
      orElse: () => RestaurantOrderType.dineIn,
    );
  }

  String labelAr() {
    switch (this) {
      case RestaurantOrderType.dineIn:
        return 'محلي / طاولات (Dine-In)';
      case RestaurantOrderType.takeaway:
        return 'سفري / استلام (Takeaway)';
      case RestaurantOrderType.delivery:
        return 'توصيل طلبات (Delivery)';
    }
  }
}

/// Restaurant Order Header Lifecycle Status.
enum RestaurantOrderStatus {
  open('OPEN'),
  inKitchen('IN_KITCHEN'),
  ready('READY'),
  served('SERVED'),
  partiallyPaid('PARTIALLY_PAID'),
  completed('COMPLETED'),
  cancelled('CANCELLED'),
  merged('MERGED');

  final String code;
  const RestaurantOrderStatus(this.code);

  static RestaurantOrderStatus fromCode(String raw) {
    return RestaurantOrderStatus.values.firstWhere(
      (e) => e.code == raw,
      orElse: () => RestaurantOrderStatus.open,
    );
  }

  bool get isActive =>
      this == RestaurantOrderStatus.open ||
      this == RestaurantOrderStatus.inKitchen ||
      this == RestaurantOrderStatus.ready ||
      this == RestaurantOrderStatus.served ||
      this == RestaurantOrderStatus.partiallyPaid;

  bool get canMerge =>
      this == RestaurantOrderStatus.open ||
      this == RestaurantOrderStatus.inKitchen ||
      this == RestaurantOrderStatus.ready ||
      this == RestaurantOrderStatus.served;

  String labelAr() {
    switch (this) {
      case RestaurantOrderStatus.open:
        return 'طلب مفتوح (Open)';
      case RestaurantOrderStatus.inKitchen:
        return 'قيد التحضير بالمطبخ (In Kitchen)';
      case RestaurantOrderStatus.ready:
        return 'جاهز للتقديم (Ready)';
      case RestaurantOrderStatus.served:
        return 'تم التقديم للطاولة (Served)';
      case RestaurantOrderStatus.partiallyPaid:
        return 'مسدد جزئياً / تقسيم فاتورة (Partially Paid)';
      case RestaurantOrderStatus.completed:
        return 'مكتمل ومسدد (Completed)';
      case RestaurantOrderStatus.cancelled:
        return 'ملغى معتمد (Cancelled)';
      case RestaurantOrderStatus.merged:
        return 'مدمج في طلب آخر (Merged)';
    }
  }
}

/// Kitchen Display System (KDS) Line Preparation Status.
///
/// STOCK DEDUCTION RULE:
/// Ingredients (or tracked non-recipe items) are deducted from the branch warehouse
/// exactly once when an item transitions from [pending] to [sentToKitchen]
/// (or upon settlement if settled directly without prior kitchen firing).
/// Each item stores `ingredients_deducted = 1` and a deterministic idempotency key
/// so retries, status updates, splits, or merges never duplicate stock deductions.
enum KitchenPrepStatus {
  pending('PENDING'),
  sentToKitchen('SENT_TO_KITCHEN'),
  preparing('PREPARING'),
  ready('READY'),
  served('SERVED'),
  cancelled('CANCELLED');

  final String code;
  const KitchenPrepStatus(this.code);

  static KitchenPrepStatus fromCode(String raw) {
    return KitchenPrepStatus.values.firstWhere(
      (e) => e.code == raw,
      orElse: () => KitchenPrepStatus.pending,
    );
  }

  String labelAr() {
    switch (this) {
      case KitchenPrepStatus.pending:
        return 'بانتظار الإرسال للمطبخ';
      case KitchenPrepStatus.sentToKitchen:
        return 'مرسل للمطبخ / البار';
      case KitchenPrepStatus.preparing:
        return 'جاري التحضير الآن';
      case KitchenPrepStatus.ready:
        return 'جاهز للاستلام / التقديم';
      case KitchenPrepStatus.served:
        return 'تم التقديم للعميل';
      case KitchenPrepStatus.cancelled:
        return 'ملغى';
    }
  }
}

/// Dining Table Entity.
class DiningTableEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String code;
  final String nameAr;
  final String sectionNameAr;
  final int capacity;
  final DiningTableStatus status;
  final String? activeOrderId;
  final String? activeOrderNumber;
  final int? activeOrderNetMinor;
  final bool isActive;
  final int createdAt;
  final int updatedAt;

  const DiningTableEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.code,
    required this.nameAr,
    required this.sectionNameAr,
    required this.capacity,
    required this.status,
    this.activeOrderId,
    this.activeOrderNumber,
    this.activeOrderNetMinor,
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isOccupied =>
      status == DiningTableStatus.occupied ||
      status == DiningTableStatus.billPrinted;
}

/// Recipe / Bill of Materials (BOM) for a Menu Product Variant.
class ProductRecipeEntity {
  final String id;
  final String companyId;
  final String productId;
  final String productSku;
  final String productNameAr;
  final String variantId;
  final String variantCode;
  final String variantNameAr;
  final int salePriceMinor;
  final String nameAr;
  final int yieldQuantityScaled;
  final String? prepNotes;
  final bool isActive;
  final List<RecipeIngredientEntity> ingredients;
  final int createdAt;
  final int updatedAt;

  const ProductRecipeEntity({
    required this.id,
    required this.companyId,
    required this.productId,
    required this.productSku,
    required this.productNameAr,
    required this.variantId,
    required this.variantCode,
    required this.variantNameAr,
    required this.salePriceMinor,
    required this.nameAr,
    required this.yieldQuantityScaled,
    this.prepNotes,
    required this.isActive,
    required this.ingredients,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Total estimated food cost for the full recipe yield in minor currency units.
  int get totalBatchFoodCostMinor =>
      ingredients.fold(0, (sum, ing) => sum + ing.effectiveLineCostMinor);

  /// Estimated food cost per 1 base unit (`10000` scaled) of the menu item.
  int get estimatedUnitFoodCostMinor {
    if (yieldQuantityScaled <= 0) return totalBatchFoodCostMinor;
    return ((totalBatchFoodCostMinor * AppConstants.quantityScaleFactor) /
            yieldQuantityScaled)
        .round();
  }

  /// Theoretical Food Cost Percentage against selling price.
  double get foodCostPercent {
    if (salePriceMinor <= 0) return 0.0;
    return (estimatedUnitFoodCostMinor / salePriceMinor) * 100.0;
  }
}

/// Individual Ingredient inside a [ProductRecipeEntity].
class RecipeIngredientEntity {
  final String id;
  final String companyId;
  final String recipeId;
  final String ingredientProductId;
  final String ingredientSku;
  final String ingredientNameAr;
  final String ingredientVariantId;
  final String ingredientVariantCode;
  final String ingredientVariantNameAr;
  final String ingredientUnitId;
  final String ingredientUnitCode;
  final String ingredientUnitNameAr;
  final int conversionFactorScaled;
  final int quantityScaled;
  final int wastagePercentBps;
  final int baseUnitAvgCostMinor;
  final String? notes;

  const RecipeIngredientEntity({
    required this.id,
    required this.companyId,
    required this.recipeId,
    required this.ingredientProductId,
    required this.ingredientSku,
    required this.ingredientNameAr,
    required this.ingredientVariantId,
    required this.ingredientVariantCode,
    required this.ingredientVariantNameAr,
    required this.ingredientUnitId,
    required this.ingredientUnitCode,
    required this.ingredientUnitNameAr,
    required this.conversionFactorScaled,
    required this.quantityScaled,
    required this.wastagePercentBps,
    required this.baseUnitAvgCostMinor,
    this.notes,
  });

  /// Gross recipe unit quantity including preparation trim/wastage (`wastagePercentBps`, where 500 bps = 5%).
  int get grossRecipeUnitQuantityScaled {
    if (wastagePercentBps <= 0) return quantityScaled;
    return ((quantityScaled * (10000 + wastagePercentBps)) / 10000).round();
  }

  /// Equivalent base-unit quantity (`quantity_scaled * conversion_factor / 10000`) deducted per recipe batch.
  int get baseQuantityWithWastageScaled {
    return UnitConversionCalculator.toBaseQuantityScaled(
      enteredQuantityScaled: grossRecipeUnitQuantityScaled,
      conversionFactorScaled: conversionFactorScaled,
    );
  }

  /// Estimated cost of this ingredient in the recipe batch.
  int get effectiveLineCostMinor {
    return ((baseQuantityWithWastageScaled * baseUnitAvgCostMinor) /
            AppConstants.quantityScaleFactor)
        .round();
  }
}

/// Input DTO when defining or updating a recipe ingredient.
class RecipeIngredientInput {
  final String ingredientProductId;
  final String ingredientVariantId;
  final String ingredientUnitId;
  final int conversionFactorScaled;
  final int quantityScaled;
  final int wastagePercentBps;
  final String? notes;

  const RecipeIngredientInput({
    required this.ingredientProductId,
    required this.ingredientVariantId,
    required this.ingredientUnitId,
    this.conversionFactorScaled = AppConstants.quantityScaleFactor,
    required this.quantityScaled,
    this.wastagePercentBps = 0,
    this.notes,
  });
}

/// Order Item Modifier (e.g., Extra Shot, Oat Milk, Extra Cheese, No Onions).
class OrderItemModifierEntity {
  final String id;
  final String companyId;
  final String orderId;
  final String orderItemId;
  final String modifierCode;
  final String modifierNameAr;
  final int priceDeltaMinor;
  final String? ingredientProductId;
  final String? ingredientVariantId;
  final String? ingredientUnitId;
  final int ingredientConversionFactorScaled;
  final int ingredientQuantityScaled;
  final int estimatedModifierCostMinor;

  const OrderItemModifierEntity({
    required this.id,
    required this.companyId,
    required this.orderId,
    required this.orderItemId,
    required this.modifierCode,
    required this.modifierNameAr,
    required this.priceDeltaMinor,
    this.ingredientProductId,
    this.ingredientVariantId,
    this.ingredientUnitId,
    this.ingredientConversionFactorScaled = AppConstants.quantityScaleFactor,
    this.ingredientQuantityScaled = 0,
    this.estimatedModifierCostMinor = 0,
  });
}

/// Input DTO for adding a modifier to an order item.
class OrderItemModifierInput {
  final String modifierCode;
  final String modifierNameAr;
  final int priceDeltaMinor;
  final String? ingredientProductId;
  final String? ingredientVariantId;
  final String? ingredientUnitId;
  final int ingredientConversionFactorScaled;
  final int ingredientQuantityScaled;

  const OrderItemModifierInput({
    required this.modifierCode,
    required this.modifierNameAr,
    this.priceDeltaMinor = 0,
    this.ingredientProductId,
    this.ingredientVariantId,
    this.ingredientUnitId,
    this.ingredientConversionFactorScaled = AppConstants.quantityScaleFactor,
    this.ingredientQuantityScaled = 0,
  });
}

/// Restaurant Order Line Item with Modifiers & Kitchen Status.
class RestaurantOrderItemEntity {
  final String id;
  final String companyId;
  final String orderId;
  final String productId;
  final String variantId;
  final String unitId;
  final String productSkuSnapshot;
  final String productNameArSnapshot;
  final String variantNameArSnapshot;
  final String unitNameArSnapshot;
  final int conversionFactorScaled;
  final int quantityScaled;
  final int billedQuantityScaled;
  final int unitPriceMinor;
  final int modifiersUnitPriceMinor;
  final int lineDiscountMinor;
  final int taxRateBpsSnapshot;
  final bool isTaxInclusiveSnapshot;
  final int lineTaxMinor;
  final int lineNetMinor;
  final int estimatedUnitFoodCostMinor;
  final int estimatedLineFoodCostMinor;
  final KitchenPrepStatus kitchenStatus;
  final String kitchenStation;
  final String? specialNotes;
  final bool ingredientsDeducted;
  final String? deductionIdempotencyKey;
  final int? sentToKitchenAt;
  final int? preparingStartedAt;
  final int? readyAt;
  final int? servedAt;
  final int? cancelledAt;
  final String? cancelledByUserId;
  final String? cancellationReason;
  final bool wasWastedOnCancel;
  final List<OrderItemModifierEntity> modifiers;
  final int createdAt;
  final int updatedAt;

  const RestaurantOrderItemEntity({
    required this.id,
    required this.companyId,
    required this.orderId,
    required this.productId,
    required this.variantId,
    required this.unitId,
    required this.productSkuSnapshot,
    required this.productNameArSnapshot,
    required this.variantNameArSnapshot,
    required this.unitNameArSnapshot,
    required this.conversionFactorScaled,
    required this.quantityScaled,
    required this.billedQuantityScaled,
    required this.unitPriceMinor,
    required this.modifiersUnitPriceMinor,
    required this.lineDiscountMinor,
    required this.taxRateBpsSnapshot,
    required this.isTaxInclusiveSnapshot,
    required this.lineTaxMinor,
    required this.lineNetMinor,
    required this.estimatedUnitFoodCostMinor,
    required this.estimatedLineFoodCostMinor,
    required this.kitchenStatus,
    required this.kitchenStation,
    this.specialNotes,
    required this.ingredientsDeducted,
    this.deductionIdempotencyKey,
    this.sentToKitchenAt,
    this.preparingStartedAt,
    this.readyAt,
    this.servedAt,
    this.cancelledAt,
    this.cancelledByUserId,
    this.cancellationReason,
    required this.wasWastedOnCancel,
    required this.modifiers,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isCancelled => kitchenStatus == KitchenPrepStatus.cancelled;

  int get remainingUnbilledQuantityScaled =>
      isCancelled ? 0 : (quantityScaled - billedQuantityScaled).clamp(0, quantityScaled);

  bool get isFullyBilled => remainingUnbilledQuantityScaled == 0;

  double get quantityDouble =>
      quantityScaled / AppConstants.quantityScaleFactor;

  double get remainingUnbilledDouble =>
      remainingUnbilledQuantityScaled / AppConstants.quantityScaleFactor;
}

/// Bill Split Record linking a partial or full restaurant bill to a POS [SalesInvoiceEntity].
class RestaurantBillSplitEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String orderId;
  final String salesInvoiceId;
  final String splitNumber;
  final String splitLabelAr;
  final int subtotalMinor;
  final int discountMinor;
  final int taxTotalMinor;
  final int netTotalMinor;
  final int paidCashMinor;
  final int changeDueMinor;
  final String cashierUserId;
  final String idempotencyKey;
  final int createdAt;

  const RestaurantBillSplitEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.orderId,
    required this.salesInvoiceId,
    required this.splitNumber,
    required this.splitLabelAr,
    required this.subtotalMinor,
    required this.discountMinor,
    required this.taxTotalMinor,
    required this.netTotalMinor,
    required this.paidCashMinor,
    required this.changeDueMinor,
    required this.cashierUserId,
    required this.idempotencyKey,
    required this.createdAt,
  });
}

/// Input item selection when splitting a restaurant bill.
class BillSplitItemInput {
  final String orderItemId;
  final int quantityToBillScaled;

  const BillSplitItemInput({
    required this.orderItemId,
    required this.quantityToBillScaled,
  });
}

/// Restaurant Order Aggregate.
class RestaurantOrderEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String warehouseId;
  final String? tableId;
  final String? tableCode;
  final String? tableNameAr;
  final String orderNumber;
  final RestaurantOrderType orderType;
  final RestaurantOrderStatus status;
  final int guestCount;
  final String? customerName;
  final String? customerPhone;
  final String waiterUserId;
  final String waiterNameSnapshot;
  final String currencyCode;
  final int subtotalMinor;
  final int modifiersTotalMinor;
  final int discountMinor;
  final int taxTotalMinor;
  final int netTotalMinor;
  final int paidAmountMinor;
  final int estimatedFoodCostMinor;
  final String? mergedIntoOrderId;
  final String? cancelledByUserId;
  final String? cancellationReason;
  final String idempotencyKey;
  final String? notes;
  final int openedAt;
  final int? completedAt;
  final int? cancelledAt;
  final int updatedAt;
  final List<RestaurantOrderItemEntity> items;
  final List<RestaurantBillSplitEntity> billSplits;

  const RestaurantOrderEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.warehouseId,
    this.tableId,
    this.tableCode,
    this.tableNameAr,
    required this.orderNumber,
    required this.orderType,
    required this.status,
    required this.guestCount,
    this.customerName,
    this.customerPhone,
    required this.waiterUserId,
    required this.waiterNameSnapshot,
    required this.currencyCode,
    required this.subtotalMinor,
    required this.modifiersTotalMinor,
    required this.discountMinor,
    required this.taxTotalMinor,
    required this.netTotalMinor,
    required this.paidAmountMinor,
    required this.estimatedFoodCostMinor,
    this.mergedIntoOrderId,
    this.cancelledByUserId,
    this.cancellationReason,
    required this.idempotencyKey,
    this.notes,
    required this.openedAt,
    this.completedAt,
    this.cancelledAt,
    required this.updatedAt,
    required this.items,
    required this.billSplits,
  });

  int get remainingBalanceMinor =>
      (netTotalMinor - paidAmountMinor).clamp(0, netTotalMinor);

  List<RestaurantOrderItemEntity> get activeItems =>
      items.where((i) => !i.isCancelled).toList();

  List<RestaurantOrderItemEntity> get pendingKitchenItems => items
      .where((i) => i.kitchenStatus == KitchenPrepStatus.pending)
      .toList();

  List<RestaurantOrderItemEntity> get unbilledItems =>
      activeItems.where((i) => i.remainingUnbilledQuantityScaled > 0).toList();
}

/// Kitchen Waste Record Entity.
class KitchenWasteRecordEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String warehouseId;
  final String wasteNumber;
  final String wasteType;
  final String? orderId;
  final String? orderItemId;
  final String productId;
  final String variantId;
  final String unitId;
  final String productNameArSnapshot;
  final int conversionFactorScaled;
  final int quantityScaled;
  final int totalCostMinor;
  final String reasonCode;
  final String? reasonNote;
  final String recordedByUserId;
  final String? authorizedByUserId;
  final String idempotencyKey;
  final int createdAt;

  const KitchenWasteRecordEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.warehouseId,
    required this.wasteNumber,
    required this.wasteType,
    this.orderId,
    this.orderItemId,
    required this.productId,
    required this.variantId,
    required this.unitId,
    required this.productNameArSnapshot,
    required this.conversionFactorScaled,
    required this.quantityScaled,
    required this.totalCostMinor,
    required this.reasonCode,
    this.reasonNote,
    required this.recordedByUserId,
    this.authorizedByUserId,
    required this.idempotencyKey,
    required this.createdAt,
  });
}

/// Comprehensive Restaurant & Cafe Operational Report Summary.
class RestaurantOperationalReportEntity {
  final String companyId;
  final String? branchId;
  final int totalOrdersCount;
  final int completedOrdersCount;
  final int activeOpenOrdersCount;
  final int cancelledOrdersCount;
  final int mergedOrdersCount;
  final int dineInOrdersCount;
  final int takeawayOrdersCount;
  final int deliveryOrdersCount;
  final int grossRestaurantSalesMinor;
  final int netRestaurantSalesMinor;
  final int totalCollectedCashMinor;
  final int theoreticalRecipeFoodCostMinor;
  final int recordedKitchenWasteCostMinor;
  final int totalKitchenFoodAndWasteCostMinor;
  final int estimatedKitchenGrossProfitMinor;
  final double theoreticalFoodCostPercent;
  final double actualFoodAndWasteCostPercent;
  final int pendingKitchenItemsCount;
  final int preparingKitchenItemsCount;
  final int readyKitchenItemsCount;
  final int servedKitchenItemsCount;
  final List<TopRestaurantMenuItemStat> topMenuItems;
  final List<KitchenWasteRecordEntity> recentWasteRecords;

  const RestaurantOperationalReportEntity({
    required this.companyId,
    this.branchId,
    required this.totalOrdersCount,
    required this.completedOrdersCount,
    required this.activeOpenOrdersCount,
    required this.cancelledOrdersCount,
    required this.mergedOrdersCount,
    required this.dineInOrdersCount,
    required this.takeawayOrdersCount,
    required this.deliveryOrdersCount,
    required this.grossRestaurantSalesMinor,
    required this.netRestaurantSalesMinor,
    required this.totalCollectedCashMinor,
    required this.theoreticalRecipeFoodCostMinor,
    required this.recordedKitchenWasteCostMinor,
    required this.totalKitchenFoodAndWasteCostMinor,
    required this.estimatedKitchenGrossProfitMinor,
    required this.theoreticalFoodCostPercent,
    required this.actualFoodAndWasteCostPercent,
    required this.pendingKitchenItemsCount,
    required this.preparingKitchenItemsCount,
    required this.readyKitchenItemsCount,
    required this.servedKitchenItemsCount,
    required this.topMenuItems,
    required this.recentWasteRecords,
  });
}

class TopRestaurantMenuItemStat {
  final String productId;
  final String variantId;
  final String itemNameAr;
  final int quantitySoldScaled;
  final int netRevenueMinor;
  final int estimatedFoodCostMinor;

  const TopRestaurantMenuItemStat({
    required this.productId,
    required this.variantId,
    required this.itemNameAr,
    required this.quantitySoldScaled,
    required this.netRevenueMinor,
    required this.estimatedFoodCostMinor,
  });

  int get estimatedMarginMinor => netRevenueMinor - estimatedFoodCostMinor;

  double get foodCostPercent =>
      netRevenueMinor <= 0 ? 0.0 : (estimatedFoodCostMinor / netRevenueMinor) * 100.0;
}
