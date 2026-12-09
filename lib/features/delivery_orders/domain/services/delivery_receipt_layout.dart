import 'package:rawaj/features/delivery_orders/domain/entities/delivery_order_entities.dart';
import 'package:rawaj/features/delivery_orders/domain/services/delivery_order_calculator.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/receipt_layout.dart';

/// The printed papers of the delivery module, built as the same
/// device-independent [ReceiptLayout] the POS receipt uses.
///
/// One layout is then rendered three ways by the caller: the thermal printer
/// (ESC/POS, through the existing transport), a PDF file, and a plain-text
/// file. Because all three come from this one list of lines, the paper, the
/// PDF and the forwarded text always carry the same numbers.
abstract final class DeliveryReceiptLayoutBuilder {
  /// The full receipt the shop sends to the shipping company: the shop's
  /// details, the customer's details, every line with its price, and the
  /// amount to collect on delivery.
  static ReceiptLayout handoverReceipt({
    required DeliveryOrderEntity order,
    ShippingCompanyEntity? shippingCompany,
    required String shopNameAr,
    String? shopPhone,
    String? footerNoteAr,
  }) {
    final lines = <ReceiptLine>[
      const ReceiptLine('', ReceiptLineStyle.heavyDivider),
      ReceiptLine(shopNameAr, ReceiptLineStyle.title),
      const ReceiptLine('إيصال تسليم لشركة شحن', ReceiptLineStyle.subtitle),
    ];
    if (shopPhone != null && shopPhone.trim().isNotEmpty) {
      lines.add(ReceiptLine('هاتف المحل: ${shopPhone.trim()}', ReceiptLineStyle.meta));
    }

    lines
      ..add(const ReceiptLine('', ReceiptLineStyle.divider))
      ..add(ReceiptLine('رقم الطلب: ${order.orderNumber}', ReceiptLineStyle.meta))
      ..add(
        ReceiptLine(
          'التاريخ: ${DeliveryOrderCalculator.formatDateTime(order.orderDateEpochMs)}',
          ReceiptLineStyle.meta,
        ),
      )
      ..add(
        ReceiptLine(
          'شركة الشحن: ${_companyName(order, shippingCompany)}',
          ReceiptLineStyle.meta,
        ),
      );
    final tracking = _tracking(order, shippingCompany);
    if (tracking.isNotEmpty) {
      lines.add(
        ReceiptLine('رقم البوليصة: $tracking', ReceiptLineStyle.meta),
      );
    }
    lines.add(
      ReceiptLine(
        'الحالة: ${order.status.labelAr}',
        ReceiptLineStyle.meta,
      ),
    );

    lines
      ..add(const ReceiptLine('', ReceiptLineStyle.divider))
      ..add(ReceiptLine('العميل: ${order.customerName}', ReceiptLineStyle.itemName))
      ..add(ReceiptLine('الهاتف: ${order.customerPhone}', ReceiptLineStyle.itemDetail))
      ..add(
        ReceiptLine(
          'العنوان: ${order.deliveryAddress}',
          ReceiptLineStyle.itemDetail,
        ),
      )
      ..add(const ReceiptLine('', ReceiptLineStyle.divider));

    for (final line in order.lines) {
      lines
        ..add(ReceiptLine(line.productName, ReceiptLineStyle.itemName))
        ..add(
          ReceiptLine(
            '${DeliveryOrderCalculator.formatQuantity(line.quantityScaled)} × '
            '${DeliveryOrderCalculator.formatMoney(line.unitPriceMinor)} = '
            '${DeliveryOrderCalculator.formatMoney(line.lineTotalMinor)}',
            ReceiptLineStyle.itemDetail,
          ),
        );
    }

    lines
      ..add(const ReceiptLine('', ReceiptLineStyle.divider))
      ..add(
        ReceiptLine(
          'إجمالي المنتجات: '
          '${DeliveryOrderCalculator.formatMoney(order.subtotalMinor)}',
          ReceiptLineStyle.summary,
        ),
      )
      ..add(
        ReceiptLine(
          'الشحن: ${DeliveryOrderCalculator.formatMoney(order.shippingMinor)}',
          ReceiptLineStyle.summary,
        ),
      )
      ..add(
        ReceiptLine(
          'الإجمالي: ${DeliveryOrderCalculator.formatMoney(order.totalMinor)}',
          ReceiptLineStyle.summary,
        ),
      )
      ..add(
        ReceiptLine(
          order.paymentMethod.collectsCash
              ? 'المطلوب تحصيله عند الاستلام: '
                  '${DeliveryOrderCalculator.formatMoney(order.cashOnDeliveryMinor)}'
              : 'مدفوع مقدماً — لا يوجد مبلغ للتحصيل',
          ReceiptLineStyle.total,
        ),
      )
      ..add(
        ReceiptLine(
          'طريقة الدفع: ${order.paymentMethod.labelAr}',
          ReceiptLineStyle.summary,
        ),
      );

    if ((order.notes ?? '').trim().isNotEmpty) {
      lines
        ..add(const ReceiptLine('', ReceiptLineStyle.divider))
        ..add(ReceiptLine('ملاحظات: ${order.notes!.trim()}', ReceiptLineStyle.meta));
    }

    lines.add(const ReceiptLine('', ReceiptLineStyle.heavyDivider));
    if (footerNoteAr != null && footerNoteAr.trim().isNotEmpty) {
      lines.add(ReceiptLine(footerNoteAr.trim(), ReceiptLineStyle.subtitle));
    }
    return ReceiptLayout(lines);
  }

  /// The compact shipping label that goes on the parcel: who it is for, where
  /// it goes, which company carries it, and the cash to collect in large type.
  static ReceiptLayout shippingLabel({
    required DeliveryOrderEntity order,
    ShippingCompanyEntity? shippingCompany,
    required String shopNameAr,
  }) {
    final lines = <ReceiptLine>[
      const ReceiptLine('', ReceiptLineStyle.heavyDivider),
      const ReceiptLine('بوليصة شحن', ReceiptLineStyle.title),
      ReceiptLine(order.orderNumber, ReceiptLineStyle.title),
      const ReceiptLine('', ReceiptLineStyle.divider),
      ReceiptLine(order.customerName, ReceiptLineStyle.itemName),
      ReceiptLine('هاتف: ${order.customerPhone}', ReceiptLineStyle.itemDetail),
      ReceiptLine(order.deliveryAddress, ReceiptLineStyle.itemDetail),
      const ReceiptLine('', ReceiptLineStyle.divider),
      ReceiptLine(
        'شركة الشحن: ${_companyName(order, shippingCompany)}',
        ReceiptLineStyle.meta,
      ),
    ];
    final tracking = _tracking(order, shippingCompany);
    if (tracking.isNotEmpty) {
      lines.add(ReceiptLine('رقم البوليصة: $tracking', ReceiptLineStyle.meta));
    }
    lines
      ..add(
        ReceiptLine(
          'التاريخ: ${DeliveryOrderCalculator.formatDate(order.orderDateEpochMs)}',
          ReceiptLineStyle.meta,
        ),
      )
      ..add(const ReceiptLine('', ReceiptLineStyle.divider));
    // The cash-on-delivery amount is the one thing the carrier reads at the
    // door, so it gets the largest type the printer has.
    if (order.paymentMethod.collectsCash) {
      lines.add(
        ReceiptLine(
          'المطلوب تحصيله: '
          '${DeliveryOrderCalculator.formatMoney(order.cashOnDeliveryMinor)}',
          ReceiptLineStyle.title,
        ),
      );
    } else {
      lines.add(
        const ReceiptLine(
          'مدفوع مقدماً — لا يوجد مبلغ للتحصيل',
          ReceiptLineStyle.title,
        ),
      );
    }
    lines
      ..add(const ReceiptLine('', ReceiptLineStyle.heavyDivider))
      ..add(ReceiptLine(shopNameAr, ReceiptLineStyle.subtitle));
    return ReceiptLayout(lines);
  }

  /// The daily manifest: every order one shipping company took that day, with
  /// the cash to collect, so the carrier can sign for the whole batch.
  static ReceiptLayout dailyManifest({
    required DeliveryManifestEntity manifest,
    required String shopNameAr,
    String? footerNoteAr,
  }) {
    final lines = <ReceiptLine>[
      const ReceiptLine('', ReceiptLineStyle.heavyDivider),
      ReceiptLine(shopNameAr, ReceiptLineStyle.title),
      const ReceiptLine('بيان تسليم يومي لشركة شحن', ReceiptLineStyle.subtitle),
      const ReceiptLine('', ReceiptLineStyle.divider),
      ReceiptLine(
        'شركة الشحن: ${manifest.shippingCompanyName}',
        ReceiptLineStyle.meta,
      ),
      ReceiptLine(
        'اليوم: ${DeliveryOrderCalculator.formatDate(manifest.dayStartEpochMs)}',
        ReceiptLineStyle.meta,
      ),
      const ReceiptLine('', ReceiptLineStyle.divider),
    ];

    for (final order in manifest.orders) {
      lines
        ..add(
          ReceiptLine(
            '${order.orderNumber} — ${order.customerName}',
            ReceiptLineStyle.itemName,
          ),
        )
        ..add(
          ReceiptLine(
            '${order.customerPhone} | '
            'تحصيل: ${DeliveryOrderCalculator.formatMoney(order.cashOnDeliveryMinor)} | '
            '${order.status.labelAr}',
            ReceiptLineStyle.itemDetail,
          ),
        );
    }

    lines
      ..add(const ReceiptLine('', ReceiptLineStyle.divider))
      ..add(
        ReceiptLine(
          'عدد الطلبات: ${manifest.ordersCount}',
          ReceiptLineStyle.summary,
        ),
      )
      ..add(
        ReceiptLine(
          'إجمالي الشحن: '
          '${DeliveryOrderCalculator.formatMoney(manifest.shippingTotalMinor)}',
          ReceiptLineStyle.summary,
        ),
      )
      ..add(
        ReceiptLine(
          'إجمالي التحصيل عند الاستلام: '
          '${DeliveryOrderCalculator.formatMoney(manifest.cashOnDeliveryTotalMinor)}',
          ReceiptLineStyle.total,
        ),
      )
      ..add(const ReceiptLine('', ReceiptLineStyle.heavyDivider));

    if (footerNoteAr != null && footerNoteAr.trim().isNotEmpty) {
      lines.add(ReceiptLine(footerNoteAr.trim(), ReceiptLineStyle.subtitle));
    }
    return ReceiptLayout(lines);
  }

  static String _companyName(
    DeliveryOrderEntity order,
    ShippingCompanyEntity? shippingCompany,
  ) {
    final fromEntity = shippingCompany?.nameAr.trim() ?? '';
    if (fromEntity.isNotEmpty) return fromEntity;
    final fromOrder = order.shippingCompanyName?.trim() ?? '';
    if (fromOrder.isNotEmpty) return fromOrder;
    return 'غير محددة';
  }

  static String _tracking(
    DeliveryOrderEntity order,
    ShippingCompanyEntity? shippingCompany,
  ) {
    final raw = (order.trackingNumber ?? '').trim();
    if (raw.isEmpty) return '';
    final prefix = (shippingCompany?.trackingPrefix ?? '').trim();
    if (prefix.isEmpty) return raw;
    if (raw.toUpperCase().startsWith(prefix.toUpperCase())) return raw;
    return '$prefix$raw';
  }
}
