/// Delivery orders: a sale the shop hands to a shipping company to carry to
/// the customer, with cash collected on delivery.
///
/// This is separate from the delivery-rep screen (`features/delivery`), which
/// assigns an invoice to one of the shop's own drivers. Here the carrier is an
/// outside company and the order carries its own customer, address and prices.
///
/// Money is in integer minor units everywhere, like the rest of the app, and a
/// quantity is scaled by [AppConstants.quantityScaleFactor] so a weighed item
/// (2.5 kg) is exact. The total is always `subtotal + shipping`, computed by
/// [DeliveryOrderCalculator] and never typed in by hand.
library;

import 'package:rawaj/features/delivery_orders/domain/services/delivery_order_calculator.dart';

/// Where an order stands. The Arabic labels are what the screen and the
/// printed papers show.
enum DeliveryOrderStatus {
  /// Registered, still with the shop.
  created('NEW', 'جديد'),

  /// Handed to the shipping company with a tracking number.
  handedToShipper('HANDED_TO_SHIPPER', 'مسلّم لشركة الشحن'),

  /// The customer received it and paid the cash-on-delivery amount.
  delivered('DELIVERED', 'تم التسليم'),

  /// Came back from the customer or the carrier.
  returned('RETURNED', 'مرتجع'),

  /// Dropped before it left the shop.
  cancelled('CANCELLED', 'ملغي');

  const DeliveryOrderStatus(this.code, this.labelAr);

  /// Value stored in the database.
  final String code;

  /// Arabic label shown on screen and on the printed papers.
  final String labelAr;

  static DeliveryOrderStatus fromCode(String? raw) {
    if (raw == null) return DeliveryOrderStatus.created;
    for (final status in DeliveryOrderStatus.values) {
      if (status.code == raw) return status;
    }
    return DeliveryOrderStatus.created;
  }

  /// Still expected to move: the order can be handed over or delivered.
  bool get isOpen =>
      this == DeliveryOrderStatus.created ||
      this == DeliveryOrderStatus.handedToShipper;
}

/// How the customer pays. Delivery orders default to cash on delivery, which
/// is the amount printed on the label for the carrier to collect.
enum DeliveryPaymentMethod {
  cashOnDelivery('COD', 'الدفع عند الاستلام'),
  prepaid('PREPAID', 'مدفوع مقدماً');

  const DeliveryPaymentMethod(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static DeliveryPaymentMethod fromCode(String? raw) {
    if (raw == null) return DeliveryPaymentMethod.cashOnDelivery;
    for (final method in DeliveryPaymentMethod.values) {
      if (method.code == raw) return method;
    }
    return DeliveryPaymentMethod.cashOnDelivery;
  }

  /// True when the carrier has to collect money at the door.
  bool get collectsCash => this == DeliveryPaymentMethod.cashOnDelivery;
}

/// One line of a delivery order: a product and its price, either picked from
/// the catalogue or typed in by hand.
class DeliveryOrderLineEntity {
  const DeliveryOrderLineEntity({
    required this.id,
    required this.orderId,
    this.productId,
    required this.productName,
    required this.unitPriceMinor,
    this.quantityScaled = 10000,
    this.lineTotalMinor = 0,
    this.note,
    this.position = 0,
  });

  final String id;
  final String orderId;

  /// Catalogue product, or null when the line was typed free.
  final String? productId;

  final String productName;
  final int unitPriceMinor;

  /// Quantity scaled by 10000, so 2.5 kg is 25000.
  final int quantityScaled;

  /// Quantity x unit price, stored so a printed receipt never recomputes a
  /// different number than the one that was saved.
  final int lineTotalMinor;

  final String? note;
  final int position;

  bool get isWeighedLine => quantityScaled % 10000 != 0;

  DeliveryOrderLineEntity copyWith({
    String? productName,
    int? unitPriceMinor,
    int? quantityScaled,
    int? lineTotalMinor,
    String? note,
    int? position,
  }) {
    return DeliveryOrderLineEntity(
      id: id,
      orderId: orderId,
      productId: productId,
      productName: productName ?? this.productName,
      unitPriceMinor: unitPriceMinor ?? this.unitPriceMinor,
      quantityScaled: quantityScaled ?? this.quantityScaled,
      lineTotalMinor: lineTotalMinor ?? this.lineTotalMinor,
      note: note ?? this.note,
      position: position ?? this.position,
    );
  }
}

/// A line as the order screen holds it before the order is saved: no ids yet,
/// because the order and its lines get theirs inside the saving transaction.
class DeliveryOrderLineDraft {
  const DeliveryOrderLineDraft({
    this.productId,
    required this.productName,
    required this.unitPriceMinor,
    this.quantityScaled = 10000,
    this.note,
  });

  final String? productId;
  final String productName;
  final int unitPriceMinor;
  final int quantityScaled;
  final String? note;

  /// The line total this draft will store, from the one calculation rule.
  int get lineTotalMinor => DeliveryOrderCalculator.lineTotalMinor(
        unitPriceMinor: unitPriceMinor,
        quantityScaled: quantityScaled,
      );

  /// Builds a saved-line shape for validation before anything is written.
  DeliveryOrderLineEntity toEntity({String id = '', String orderId = ''}) {
    return DeliveryOrderLineEntity(
      id: id,
      orderId: orderId,
      productId: productId,
      productName: productName,
      unitPriceMinor: unitPriceMinor,
      quantityScaled: quantityScaled,
      lineTotalMinor: lineTotalMinor,
      note: note,
    );
  }
}

/// A shipping company the shop hands orders to.
class ShippingCompanyEntity {
  const ShippingCompanyEntity({
    required this.id,
    required this.companyId,
    required this.nameAr,
    this.phone,
    this.notes,
    this.trackingPrefix,
    this.isActive = true,
  });

  final String id;
  final String companyId;
  final String nameAr;
  final String? phone;
  final String? notes;

  /// Prefix printed in front of the tracking number, such as `BS-`.
  final String? trackingPrefix;

  final bool isActive;

  ShippingCompanyEntity copyWith({
    String? nameAr,
    String? phone,
    String? notes,
    String? trackingPrefix,
    bool? isActive,
  }) {
    return ShippingCompanyEntity(
      id: id,
      companyId: companyId,
      nameAr: nameAr ?? this.nameAr,
      phone: phone ?? this.phone,
      notes: notes ?? this.notes,
      trackingPrefix: trackingPrefix ?? this.trackingPrefix,
      isActive: isActive ?? this.isActive,
    );
  }
}

/// One delivery order with its lines and the carrier it was handed to.
class DeliveryOrderEntity {
  const DeliveryOrderEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.orderNumber,
    required this.orderDateEpochMs,
    required this.customerName,
    required this.customerPhone,
    required this.deliveryAddress,
    required this.lines,
    required this.subtotalMinor,
    required this.shippingMinor,
    required this.totalMinor,
    this.paymentMethod = DeliveryPaymentMethod.cashOnDelivery,
    this.status = DeliveryOrderStatus.created,
    this.shippingCompanyId,
    this.shippingCompanyName,
    this.trackingNumber,
    this.notes,
    this.handedOverAtEpochMs,
    this.closedAtEpochMs,
  });

  final String id;
  final String companyId;
  final String branchId;

  /// Printed on the label and the receipt; allocated once and never renumbered.
  final String orderNumber;

  final int orderDateEpochMs;
  final String customerName;
  final String customerPhone;
  final String deliveryAddress;
  final List<DeliveryOrderLineEntity> lines;

  final int subtotalMinor;
  final int shippingMinor;
  final int totalMinor;

  final DeliveryPaymentMethod paymentMethod;
  final DeliveryOrderStatus status;

  final String? shippingCompanyId;
  final String? shippingCompanyName;
  final String? trackingNumber;
  final String? notes;

  final int? handedOverAtEpochMs;

  /// When it was delivered, returned or cancelled.
  final int? closedAtEpochMs;

  /// The amount the carrier collects at the door. Zero for a prepaid order.
  int get cashOnDeliveryMinor =>
      paymentMethod.collectsCash ? totalMinor : 0;

  bool get isHandedOver => handedOverAtEpochMs != null;

  DeliveryOrderEntity copyWith({
    String? customerName,
    String? customerPhone,
    String? deliveryAddress,
    List<DeliveryOrderLineEntity>? lines,
    int? subtotalMinor,
    int? shippingMinor,
    int? totalMinor,
    DeliveryPaymentMethod? paymentMethod,
    DeliveryOrderStatus? status,
    String? shippingCompanyId,
    String? shippingCompanyName,
    String? trackingNumber,
    String? notes,
    int? handedOverAtEpochMs,
    int? closedAtEpochMs,
  }) {
    return DeliveryOrderEntity(
      id: id,
      companyId: companyId,
      branchId: branchId,
      orderNumber: orderNumber,
      orderDateEpochMs: orderDateEpochMs,
      customerName: customerName ?? this.customerName,
      customerPhone: customerPhone ?? this.customerPhone,
      deliveryAddress: deliveryAddress ?? this.deliveryAddress,
      lines: lines ?? this.lines,
      subtotalMinor: subtotalMinor ?? this.subtotalMinor,
      shippingMinor: shippingMinor ?? this.shippingMinor,
      totalMinor: totalMinor ?? this.totalMinor,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      status: status ?? this.status,
      shippingCompanyId: shippingCompanyId ?? this.shippingCompanyId,
      shippingCompanyName: shippingCompanyName ?? this.shippingCompanyName,
      trackingNumber: trackingNumber ?? this.trackingNumber,
      notes: notes ?? this.notes,
      handedOverAtEpochMs: handedOverAtEpochMs ?? this.handedOverAtEpochMs,
      closedAtEpochMs: closedAtEpochMs ?? this.closedAtEpochMs,
    );
  }
}

/// One catalogue item the order screen can add a line from.
class DeliveryCatalogueItem {
  const DeliveryCatalogueItem({
    required this.productId,
    required this.nameAr,
    required this.salePriceMinor,
    this.unitNameAr,
  });

  final String productId;
  final String nameAr;
  final int salePriceMinor;
  final String? unitNameAr;
}

/// Every order one shipping company took on one day, with the cash to collect.
class DeliveryManifestEntity {
  const DeliveryManifestEntity({
    required this.shippingCompanyId,
    required this.shippingCompanyName,
    required this.dayStartEpochMs,
    required this.orders,
  });

  final String shippingCompanyId;
  final String shippingCompanyName;
  final int dayStartEpochMs;
  final List<DeliveryOrderEntity> orders;

  int get ordersCount => orders.length;

  int get cashOnDeliveryTotalMinor => orders.fold<int>(
        0,
        (sum, order) => sum + order.cashOnDeliveryMinor,
      );

  int get shippingTotalMinor =>
      orders.fold<int>(0, (sum, order) => sum + order.shippingMinor);
}
