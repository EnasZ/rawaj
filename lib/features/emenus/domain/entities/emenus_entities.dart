import 'package:bizflow/core/config/app_constants.dart';

/// Lifecycle of an order that arrived from the electronic menu.
///
/// NEW -> ACCEPTED -> PREPARING -> READY -> (OUT_FOR_DELIVERY) -> FULFILLED
/// NEW -> REJECTED, and ACCEPTED/PREPARING/READY -> CANCELLED.
/// FULFILLED, REJECTED and CANCELLED are terminal.
enum EMenuOrderStatus {
  newOrder('NEW'),
  accepted('ACCEPTED'),
  preparing('PREPARING'),
  ready('READY'),
  outForDelivery('OUT_FOR_DELIVERY'),
  fulfilled('FULFILLED'),
  rejected('REJECTED'),
  cancelled('CANCELLED');

  final String code;
  const EMenuOrderStatus(this.code);

  static EMenuOrderStatus fromCode(String code) {
    return EMenuOrderStatus.values.firstWhere(
      (s) => s.code == code,
      orElse: () => EMenuOrderStatus.newOrder,
    );
  }

  bool get isTerminal =>
      this == EMenuOrderStatus.fulfilled ||
      this == EMenuOrderStatus.rejected ||
      this == EMenuOrderStatus.cancelled;

  /// Statuses this order may move to. Empty means the order is closed.
  List<EMenuOrderStatus> get allowedNext {
    switch (this) {
      case EMenuOrderStatus.newOrder:
        return const [EMenuOrderStatus.accepted, EMenuOrderStatus.rejected];
      case EMenuOrderStatus.accepted:
        return const [
          EMenuOrderStatus.preparing,
          EMenuOrderStatus.cancelled,
        ];
      case EMenuOrderStatus.preparing:
        return const [
          EMenuOrderStatus.ready,
          EMenuOrderStatus.cancelled,
        ];
      case EMenuOrderStatus.ready:
        return const [
          EMenuOrderStatus.outForDelivery,
          EMenuOrderStatus.fulfilled,
          EMenuOrderStatus.cancelled,
        ];
      case EMenuOrderStatus.outForDelivery:
        return const [
          EMenuOrderStatus.fulfilled,
          EMenuOrderStatus.cancelled,
        ];
      case EMenuOrderStatus.fulfilled:
      case EMenuOrderStatus.rejected:
      case EMenuOrderStatus.cancelled:
        return const [];
    }
  }

  String labelAr() {
    switch (this) {
      case EMenuOrderStatus.newOrder:
        return 'جديد';
      case EMenuOrderStatus.accepted:
        return 'تم القبول';
      case EMenuOrderStatus.preparing:
        return 'قيد التحضير';
      case EMenuOrderStatus.ready:
        return 'جاهز';
      case EMenuOrderStatus.outForDelivery:
        return 'مع المندوب';
      case EMenuOrderStatus.fulfilled:
        return 'تم التسليم';
      case EMenuOrderStatus.rejected:
        return 'مرفوض';
      case EMenuOrderStatus.cancelled:
        return 'ملغي';
    }
  }
}

/// How the customer receives the order.
enum EMenuOrderType {
  dineIn('DINE_IN'),
  takeaway('TAKEAWAY'),
  delivery('DELIVERY');

  final String code;
  const EMenuOrderType(this.code);

  static EMenuOrderType fromCode(String code) {
    return EMenuOrderType.values.firstWhere(
      (t) => t.code == code,
      orElse: () => EMenuOrderType.takeaway,
    );
  }

  String labelAr() {
    switch (this) {
      case EMenuOrderType.dineIn:
        return 'داخل الفرع';
      case EMenuOrderType.takeaway:
        return 'استلام';
      case EMenuOrderType.delivery:
        return 'توصيل';
    }
  }
}

/// The published electronic menu of one branch.
class EMenuEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String slug;
  final String nameAr;
  final String? nameEn;
  final String? descriptionAr;
  final String currencyCode;
  final bool isPublished;
  final bool acceptsOrders;
  final bool requiresTableNumber;
  final String? whatsappPhone;
  final int taxBps;
  final int serviceFeeBps;
  final int minOrderMinor;
  final String? publicUrl;

  const EMenuEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.slug,
    required this.nameAr,
    this.nameEn,
    this.descriptionAr,
    this.currencyCode = AppConstants.defaultCurrency,
    this.isPublished = false,
    this.acceptsOrders = true,
    this.requiresTableNumber = false,
    this.whatsappPhone,
    this.taxBps = 0,
    this.serviceFeeBps = 0,
    this.minOrderMinor = 0,
    this.publicUrl,
  });

  /// The link the customer opens.
  ///
  /// If the shop set its own address in the menu settings that wins. Otherwise
  /// this is the configured public menu page plus the slug: a real https URL
  /// that opens in a browser. The app never hands out a custom scheme for
  /// something a customer is meant to open, because `rawaj-menu://...` does
  /// nothing outside the app.
  String get shareableUrl {
    final override = publicUrl?.trim() ?? '';
    if (override.isNotEmpty) return override;
    return '${AppConstants.publicMenuBaseUrl}$slug';
  }
}

class EMenuSectionEntity {
  final String id;
  final String emenuId;
  final String nameAr;
  final String? nameEn;
  final int sortOrder;
  final bool isVisible;
  final List<EMenuItemEntity> items;

  const EMenuSectionEntity({
    required this.id,
    required this.emenuId,
    required this.nameAr,
    this.nameEn,
    this.sortOrder = 0,
    this.isVisible = true,
    this.items = const [],
  });

  int get visibleItemsCount => items.where((i) => i.isAvailable).length;
}

class EMenuItemEntity {
  final String id;
  final String emenuId;
  final String? sectionId;
  final String? productId;
  final String nameAr;
  final String? nameEn;
  final String? descriptionAr;
  final int priceMinor;
  final bool isAvailable;
  final int sortOrder;

  const EMenuItemEntity({
    required this.id,
    required this.emenuId,
    this.sectionId,
    this.productId,
    required this.nameAr,
    this.nameEn,
    this.descriptionAr,
    required this.priceMinor,
    this.isAvailable = true,
    this.sortOrder = 0,
  });
}

class EMenuOrderLineEntity {
  final String id;
  final String? productId;
  final String itemNameSnapshot;
  final int quantityScaled;
  final int unitPriceMinor;
  final int lineTotalMinor;
  final String? notes;

  const EMenuOrderLineEntity({
    required this.id,
    this.productId,
    required this.itemNameSnapshot,
    required this.quantityScaled,
    required this.unitPriceMinor,
    required this.lineTotalMinor,
    this.notes,
  });

  double get quantity => quantityScaled / AppConstants.quantityScaleFactor;
}

class EMenuOrderEventEntity {
  final String id;
  final String? fromStatus;
  final String toStatus;
  final String? actorName;
  final String? note;
  final int createdAt;

  const EMenuOrderEventEntity({
    required this.id,
    this.fromStatus,
    required this.toStatus,
    this.actorName,
    this.note,
    required this.createdAt,
  });
}

class EMenuOrderEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String? emenuId;
  final String orderNumber;
  final String channel;
  final EMenuOrderType orderType;
  final String? customerName;
  final String? customerPhone;
  final String? tableNumber;
  final String? deliveryAddress;
  final EMenuOrderStatus status;
  final String paymentStatus;
  final int subtotalMinor;
  final int taxMinor;
  final int serviceFeeMinor;
  final int deliveryFeeMinor;
  final int discountMinor;
  final int totalMinor;
  final String? notes;
  final String? rejectionReason;
  final String source;
  final String? externalRef;
  final int createdAt;
  final int updatedAt;
  final List<EMenuOrderLineEntity> lines;
  final List<EMenuOrderEventEntity> events;

  const EMenuOrderEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    this.emenuId,
    required this.orderNumber,
    this.channel = 'EMENU',
    required this.orderType,
    this.customerName,
    this.customerPhone,
    this.tableNumber,
    this.deliveryAddress,
    required this.status,
    this.paymentStatus = 'UNPAID',
    this.subtotalMinor = 0,
    this.taxMinor = 0,
    this.serviceFeeMinor = 0,
    this.deliveryFeeMinor = 0,
    this.discountMinor = 0,
    this.totalMinor = 0,
    this.notes,
    this.rejectionReason,
    this.source = 'APP',
    this.externalRef,
    required this.createdAt,
    required this.updatedAt,
    this.lines = const [],
    this.events = const [],
  });

  int get itemsCount =>
      lines.fold<int>(0, (sum, l) => sum + l.quantityScaled) ~/
      AppConstants.quantityScaleFactor;

  /// Minutes the order has been open, for the "waiting" indicator on the board.
  int waitingMinutes(int nowMs) {
    if (status.isTerminal) return 0;
    final delta = nowMs - createdAt;
    return delta <= 0 ? 0 : delta ~/ 60000;
  }
}

/// Aggregated counters for the orders board header.
class EMenuOrdersSummary {
  final int newCount;
  final int preparingCount;
  final int readyCount;
  final int fulfilledTodayCount;
  final int revenueTodayMinor;

  const EMenuOrdersSummary({
    this.newCount = 0,
    this.preparingCount = 0,
    this.readyCount = 0,
    this.fulfilledTodayCount = 0,
    this.revenueTodayMinor = 0,
  });
}

/// A line sent by the customer (or the QR page) when placing an order.
class EMenuOrderLineInput {
  final String? productId;
  final String itemName;
  final int quantityScaled;
  final int unitPriceMinor;
  final String? notes;

  const EMenuOrderLineInput({
    this.productId,
    required this.itemName,
    required this.quantityScaled,
    required this.unitPriceMinor,
    this.notes,
  });
}

/// Payload accepted by [IEMenusRepository.ingestExternalOrder]. The backend
/// public order endpoint and the QR page both post this shape.
class EMenuOrderPayload {
  final String externalRef;
  final String? emenuSlug;
  final String orderType;
  final String? customerName;
  final String? customerPhone;
  final String? tableNumber;
  final String? deliveryAddress;
  final String? notes;
  final int? deliveryFeeMinor;
  final List<EMenuOrderLineInput> lines;
  final int? createdAtMs;

  const EMenuOrderPayload({
    required this.externalRef,
    this.emenuSlug,
    this.orderType = 'TAKEAWAY',
    this.customerName,
    this.customerPhone,
    this.tableNumber,
    this.deliveryAddress,
    this.notes,
    this.deliveryFeeMinor,
    required this.lines,
    this.createdAtMs,
  });
}
