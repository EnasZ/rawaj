import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/features/delivery_orders/domain/entities/delivery_order_entities.dart';

/// All delivery-order arithmetic in one place.
///
/// The screen, the repository that saves the order, the thermal receipt, the
/// PDF and the plain-text file all call these functions, so the total shown
/// while typing, the total stored in the database and the total printed on
/// every copy are the same number.
abstract final class DeliveryOrderCalculator {
  /// Quantity x unit price, rounded half-up to the nearest minor unit.
  ///
  /// Both values are integers: the price in minor units (1250 = 12.50) and the
  /// quantity scaled by 10000 (25000 = 2.5). A negative input is treated as
  /// zero here; [validateLine] rejects it before anything is saved.
  static int lineTotalMinor({
    required int unitPriceMinor,
    required int quantityScaled,
  }) {
    if (unitPriceMinor <= 0 || quantityScaled <= 0) return 0;
    final product = unitPriceMinor * quantityScaled;
    const scale = AppConstants.quantityScaleFactor;
    return (product + scale ~/ 2) ~/ scale;
  }

  /// Sum of the line totals: the product value before shipping.
  static int subtotalMinorOf(Iterable<DeliveryOrderLineEntity> lines) {
    var total = 0;
    for (final line in lines) {
      total += line.lineTotalMinor;
    }
    return total;
  }

  /// The one rule the whole module relies on: total = products + shipping.
  static int totalMinor({
    required int subtotalMinor,
    required int shippingMinor,
  }) {
    return subtotalMinor + shippingMinor;
  }

  /// The transitions an order may take. Anything else is refused, so an order
  /// cannot jump from cancelled back to delivered or be cancelled twice.
  static bool canTransition(
    DeliveryOrderStatus from,
    DeliveryOrderStatus to,
  ) {
    if (from == to) return false;
    switch (from) {
      case DeliveryOrderStatus.created:
        return to == DeliveryOrderStatus.handedToShipper ||
            to == DeliveryOrderStatus.cancelled ||
            to == DeliveryOrderStatus.delivered;
      case DeliveryOrderStatus.handedToShipper:
        return to == DeliveryOrderStatus.delivered ||
            to == DeliveryOrderStatus.returned ||
            to == DeliveryOrderStatus.cancelled;
      case DeliveryOrderStatus.delivered:
        return to == DeliveryOrderStatus.returned;
      case DeliveryOrderStatus.returned:
      case DeliveryOrderStatus.cancelled:
        return false;
    }
  }

  /// Arabic reason a move was refused, or null when it is allowed.
  static String? transitionErrorAr(
    DeliveryOrderStatus from,
    DeliveryOrderStatus to,
  ) {
    if (from == to) {
      return 'الطلب ${from.labelAr} بالفعل.';
    }
    if (from == DeliveryOrderStatus.cancelled) {
      return 'الطلب ملغي، ولا يمكن تغيير حالته بعد الإلغاء.';
    }
    if (from == DeliveryOrderStatus.returned) {
      return 'الطلب مرتجع، ولا يمكن تغيير حالته بعد الإرجاع.';
    }
    if (from == DeliveryOrderStatus.delivered &&
        to == DeliveryOrderStatus.cancelled) {
      return 'الطلب تم تسليمه بالفعل؛ سجّله كمرتجع بدلاً من إلغائه.';
    }
    return 'لا يمكن نقل الطلب من "${from.labelAr}" إلى "${to.labelAr}".';
  }

  /// Refuses an order that cannot be printed or handed over as it stands.
  /// Returns null when the order is usable.
  static String? validate({
    required String customerName,
    required String customerPhone,
    required String deliveryAddress,
    required List<DeliveryOrderLineEntity> lines,
    required int shippingMinor,
  }) {
    if (customerName.trim().isEmpty) {
      return 'اسم العميل مطلوب.';
    }
    if (customerPhone.trim().isEmpty) {
      return 'رقم هاتف العميل مطلوب: شركة الشحن تحتاجه للتسليم.';
    }
    if (deliveryAddress.trim().isEmpty) {
      return 'عنوان التوصيل مطلوب.';
    }
    if (lines.isEmpty) {
      return 'أضف صنفاً واحداً على الأقل للطلب.';
    }
    for (final line in lines) {
      final lineError = validateLine(line);
      if (lineError != null) return lineError;
    }
    if (shippingMinor < 0) {
      return 'قيمة الشحن لا يمكن أن تكون بالسالب.';
    }
    return null;
  }

  /// Refuses a line whose name, price or quantity cannot produce a total.
  static String? validateLine(DeliveryOrderLineEntity line) {
    if (line.productName.trim().isEmpty) {
      return 'اسم الصنف مطلوب.';
    }
    if (line.unitPriceMinor <= 0) {
      return 'سعر الصنف يجب أن يكون أكبر من صفر.';
    }
    if (line.quantityScaled <= 0) {
      return 'كمية الصنف يجب أن تكون أكبر من صفر.';
    }
    return null;
  }

  /// `12.50` from 1250 minor units.
  static String formatMoney(int minor) => (minor / 100).toStringAsFixed(2);

  /// `2.5` from 25000 scaled, `3` from 30000 scaled.
  static String formatQuantity(int scaled) {
    final value = scaled / AppConstants.quantityScaleFactor;
    if (scaled % AppConstants.quantityScaleFactor == 0) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(2);
  }

  /// Parses a typed price such as `12.5` or `12,50` into minor units.
  static int? parseMoney(String raw) {
    final cleaned = raw.trim().replaceAll(',', '.');
    if (cleaned.isEmpty) return null;
    final value = double.tryParse(cleaned);
    if (value == null || value.isNaN || value.isInfinite) return null;
    return (value * 100).round();
  }

  /// Parses a typed quantity such as `2.5` into scaled units.
  static int? parseQuantity(String raw) {
    final cleaned = raw.trim().replaceAll(',', '.');
    if (cleaned.isEmpty) return null;
    final value = double.tryParse(cleaned);
    if (value == null || value.isNaN || value.isInfinite) return null;
    return (value * AppConstants.quantityScaleFactor).round();
  }

  /// `2026-12-08 21:30` for a stored epoch millisecond.
  static String formatDateTime(int epochMs) {
    final when = DateTime.fromMillisecondsSinceEpoch(epochMs);
    String two(int value) => value.toString().padLeft(2, '0');
    return '${when.year}-${two(when.month)}-${two(when.day)} '
        '${two(when.hour)}:${two(when.minute)}';
  }

  /// `2026-12-08` for a stored epoch millisecond.
  static String formatDate(int epochMs) {
    final when = DateTime.fromMillisecondsSinceEpoch(epochMs);
    String two(int value) => value.toString().padLeft(2, '0');
    return '${when.year}-${two(when.month)}-${two(when.day)}';
  }

  /// First and last millisecond of the local day that [epochMs] falls in.
  static (int startMs, int endMs) dayBounds(int epochMs) {
    final when = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final start = DateTime(when.year, when.month, when.day);
    final end = start.add(const Duration(days: 1));
    return (
      start.millisecondsSinceEpoch,
      end.millisecondsSinceEpoch - 1,
    );
  }
}
