import 'package:fpdart/fpdart.dart';

import 'package:rawaj/core/error/failures.dart';
import 'package:rawaj/core/security/permission_guard.dart';
import 'package:rawaj/features/restaurant_and_cafe/domain/entities/restaurant_entities.dart';

/// Repository contract for Sprint 12 Restaurant & Cafe Operations.
/// Preserves Clean Architecture and integrates directly with the shared
/// Product Catalog, Inventory Ledger, and POS Sales Invoice modules.
abstract interface class IRestaurantRepository {
  // 1. Dining Table Management
  Future<Either<Failure, List<DiningTableEntity>>> getDiningTables({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
  });

  Future<Either<Failure, DiningTableEntity>> upsertDiningTable({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    String? tableId,
    required String code,
    required String nameAr,
    required String sectionNameAr,
    required int capacity,
  });

  // 2. Recipe & Ingredient Management (BOM & Food Cost Estimation)
  Future<Either<Failure, List<ProductRecipeEntity>>> getRecipes({
    required AccessContext accessContext,
    required String companyId,
    String? warehouseIdForCosting,
  });

  Future<Either<Failure, ProductRecipeEntity>> saveProductRecipe({
    required AccessContext accessContext,
    required String companyId,
    required String productId,
    required String variantId,
    required String nameAr,
    required int yieldQuantityScaled,
    String? prepNotes,
    required List<RecipeIngredientInput> ingredients,
    String? warehouseIdForCosting,
  });

  /// Soft-deletes the recipe of a menu variant. After this the variant goes
  /// back to deducting itself from stock (or nothing, if it does not track
  /// inventory) exactly as it did before a recipe existed.
  Future<Either<Failure, Unit>> deleteProductRecipe({
    required AccessContext accessContext,
    required String companyId,
    required String recipeId,
  });

  // 3. Open Orders & Order Item / Modifier Management
  Future<Either<Failure, List<RestaurantOrderEntity>>> getOrders({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    bool onlyActive = false,
  });

  Future<Either<Failure, RestaurantOrderEntity>> getOrderById({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
  });

  Future<Either<Failure, RestaurantOrderEntity>> openOrder({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required RestaurantOrderType orderType,
    String? tableId,
    int guestCount = 1,
    String? customerName,
    String? customerPhone,
    required String waiterNameSnapshot,
    required String currencyCode,
    required String idempotencyKey,
    String? notes,
  });

  Future<Either<Failure, RestaurantOrderEntity>> addOrderItem({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String productId,
    required String variantId,
    required String unitId,
    required int quantityScaled,
    int lineDiscountMinor = 0,
    String kitchenStation = 'MAIN_KITCHEN',
    String? specialNotes,
    List<OrderItemModifierInput> modifiers = const [],
  });

  Future<Either<Failure, RestaurantOrderEntity>> updateOrderItemQuantity({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String orderItemId,
    required int newQuantityScaled,
    int? newLineDiscountMinor,
    String? specialNotes,
  });

  // 4. Kitchen Order Display (KDS), Preparation Lifecycle & Ingredient Stock Deduction
  /// Fires all `PENDING` items on [orderId] to the kitchen (`SENT_TO_KITCHEN`)
  /// and atomically deducts recipe ingredients (or direct item stock) exactly once
  /// using deterministic idempotency keys.
  Future<Either<Failure, RestaurantOrderEntity>> fireOrderToKitchen({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String idempotencyKey,
  });

  /// Advances or updates the kitchen preparation status (`PREPARING`, `READY`, `SERVED`)
  /// of an order item on the Kitchen Display System (KDS).
  Future<Either<Failure, RestaurantOrderEntity>> updateKitchenItemStatus({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String orderItemId,
    required KitchenPrepStatus newStatus,
  });

  // 5. Bill Splitting & POS Sales Invoice Settlement
  /// Splits or settles all/selected items on [orderId], generating a real
  /// `COMPLETED` POS `sales_invoices` record, cash movement in `cash_movements`,
  /// ensuring any undeducted ingredients are deducted once, and releasing the
  /// dining table when the order is fully paid.
  Future<Either<Failure, RestaurantOrderEntity>> settleOrderBillSplit({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String cashierNameSnapshot,
    required String splitLabelAr,
    required List<BillSplitItemInput> splitItems,
    int additionalDiscountMinor = 0,
    required int paidCashMinor,
    required String idempotencyKey,
  });

  // 6. Merging Open Orders
  /// Merges [sourceOrderId] into [targetOrderId] when both are active and unbilled,
  /// preserving preparation history and `ingredients_deducted` flags so stock is
  /// never double-deducted, and freeing the source dining table.
  Future<Either<Failure, RestaurantOrderEntity>> mergeOrders({
    required AccessContext accessContext,
    required String companyId,
    required String sourceOrderId,
    required String targetOrderId,
    required String idempotencyKey,
  });

  /// Moves an active order [orderId] to a different available dining table [targetTableId]
  /// within the same branch, releasing its previous table if any.
  Future<Either<Failure, RestaurantOrderEntity>> transferOrderTable({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String targetTableId,
  });

  // 7. Authorized Order & Line Cancellation (with Safe Reversal vs Waste Handling)
  Future<Either<Failure, RestaurantOrderEntity>> cancelOrderItem({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String orderItemId,
    required String cancellationReason,
    required bool wasPreparedAndWasted,
    required String idempotencyKey,
  });

  Future<Either<Failure, RestaurantOrderEntity>> cancelEntireOrder({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String cancellationReason,
    required bool wasPreparedAndWasted,
    required String idempotencyKey,
  });

  // 8. Standalone Kitchen Waste Recording
  Future<Either<Failure, KitchenWasteRecordEntity>> recordKitchenWaste({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String wasteType,
    required String productId,
    required String variantId,
    required String unitId,
    required int conversionFactorScaled,
    required int quantityScaled,
    required String reasonCode,
    String? reasonNote,
    required String idempotencyKey,
  });

  // 9. Restaurant-Specific Operational & Food Cost Reports
  Future<Either<Failure, RestaurantOperationalReportEntity>> getRestaurantReport({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    int? fromEpochMs,
    int? toEpochMs,
  });
}
