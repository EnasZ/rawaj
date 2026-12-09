import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/pos_entities.dart';

/// Visual role of one receipt line, shared by the plain-text preview, the
/// ESC/POS text mode and the bitmap renderer.
enum ReceiptLineStyle {
  /// Shop name and branch: centred and emphasised.
  title,

  /// Centred, normal weight.
  subtitle,

  /// Ordinary detail line such as the invoice number.
  meta,

  /// Product name of an invoice line.
  itemName,

  /// Quantity, price and line discount of an invoice line.
  itemDetail,

  /// Totals block lines.
  summary,

  /// The amount the customer actually pays.
  total,

  /// Single horizontal rule.
  divider,

  /// Heavy horizontal rule closing a block.
  heavyDivider,
}

/// One line of a receipt, before any device-specific rendering.
class ReceiptLine {
  const ReceiptLine(this.text, this.style);

  final String text;
  final ReceiptLineStyle style;

  bool get isRule =>
      style == ReceiptLineStyle.divider || style == ReceiptLineStyle.heavyDivider;
}

/// Device-independent receipt document.
///
/// Built once from the committed invoice and then rendered either as text
/// (`toPlainText`) or as a monochrome bitmap for the printer, so the preview and
/// the paper always come from the same data.
class ReceiptLayout {
  const ReceiptLayout(this.lines);

  final List<ReceiptLine> lines;

  /// Legacy indent of the shop name and branch in the on-screen preview. Kept
  /// so the text preview of an existing invoice does not change.
  static const String titleIndent = '         ';

  /// Legacy indent of the quantity/price line under each item.
  static const String detailIndent = '  ';

  /// Renders the plain-text form used by the POS receipt preview.
  ///
  /// [width] is the rule width in characters. The default 40 reproduces the
  /// format the POS screen has always shown.
  String toPlainText({int width = 40}) {
    final buffer = StringBuffer();
    for (final line in lines) {
      switch (line.style) {
        case ReceiptLineStyle.divider:
          buffer.writeln('-' * width);
        case ReceiptLineStyle.heavyDivider:
          buffer.writeln('=' * width);
        case ReceiptLineStyle.title:
          buffer.writeln('$titleIndent${line.text}');
        case ReceiptLineStyle.itemDetail:
          buffer.writeln('$detailIndent${line.text}');
        default:
          buffer.writeln(line.text);
      }
    }
    return buffer.toString();
  }
}

/// Arabic label of how the customer paid, from the invoice payment status.
String receiptPaymentMethodLabelAr(SalesInvoiceEntity invoice) {
  switch (invoice.paymentStatus.toUpperCase()) {
    case 'UNPAID':
      return 'آجل (غير مدفوع)';
    case 'PARTIALLY_PAID':
      return 'دفعة جزئية (باقي آجل)';
    default:
      return 'نقدي';
  }
}

/// Builds the receipt document for a committed invoice.
///
/// This is the single source of truth for the receipt body: the POS preview,
/// text-mode printing and bitmap printing all render this list.
ReceiptLayout buildReceiptLayout({
  required SalesInvoiceEntity invoice,
  required String companyNameAr,
  String? taxNumber,
  bool isReprint = false,
  bool showTaxBreakdown = true,
  String? footerNoteAr,
}) {
  String money(int minor) => (minor / 100.0).toStringAsFixed(2);

  String quantity(int scaled) {
    final value = scaled / AppConstants.quantityScaleFactor;
    if (scaled % AppConstants.quantityScaleFactor == 0) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(2);
  }

  final lines = <ReceiptLine>[
    const ReceiptLine('', ReceiptLineStyle.heavyDivider),
    ReceiptLine(companyNameAr, ReceiptLineStyle.title),
    ReceiptLine(invoice.branchNameAr, ReceiptLineStyle.title),
  ];

  if (taxNumber != null && taxNumber.trim().isNotEmpty) {
    lines.add(ReceiptLine('الرقم الضريبي: $taxNumber', ReceiptLineStyle.meta));
  }
  if (isReprint) {
    lines.add(
      const ReceiptLine(
        '*** نسخة معاد طباعتها (REPRINT) ***',
        ReceiptLineStyle.meta,
      ),
    );
  }

  lines
    ..add(const ReceiptLine('', ReceiptLineStyle.divider))
    ..add(
      ReceiptLine(
        'نوع المستند: ${invoice.invoiceType.labelAr()} '
        '(${invoice.status.labelAr()})',
        ReceiptLineStyle.meta,
      ),
    )
    ..add(ReceiptLine('رقم الفاتورة: ${invoice.invoiceNumber}', ReceiptLineStyle.meta))
    ..add(
      ReceiptLine(
        'الكاشير: ${invoice.cashierNameSnapshot}',
        ReceiptLineStyle.meta,
      ),
    )
    ..add(
      ReceiptLine(
        'طريقة الدفع: ${receiptPaymentMethodLabelAr(invoice)}',
        ReceiptLineStyle.meta,
      ),
    )
    ..add(const ReceiptLine('', ReceiptLineStyle.divider));

  for (final line in invoice.lines) {
    lines.add(
      ReceiptLine(
        '${line.productNameArSnapshot} (${line.unitNameArSnapshot})',
        ReceiptLineStyle.itemName,
      ),
    );
    // The line total is quantity x unit price (the line gross). Discounts and
    // tax are itemised in the totals block below, so this line always
    // multiplies out; printing the taxed net here made the arithmetic look
    // wrong on paper.
    lines.add(
      ReceiptLine(
        '${quantity(line.quantityScaled)} × ${money(line.unitPriceMinor)} '
        '= ${money(line.lineGrossMinor)} ${invoice.currencyCode}',
        ReceiptLineStyle.itemDetail,
      ),
    );
    // Only the line's own discount goes under the item, so the itemised
    // discounts add up exactly to the خصومات الأصناف total below. The invoice
    // level discount is allocated across lines for tax, but printing that share
    // here too made the item line disagree with the summary.
    if (line.lineDiscountMinor > 0) {
      lines.add(
        ReceiptLine(
          'خصم السطر: -${money(line.lineDiscountMinor)}',
          ReceiptLineStyle.itemDetail,
        ),
      );
    }
  }

  lines.add(const ReceiptLine('', ReceiptLineStyle.divider));
  lines.add(
    ReceiptLine(
      'المجموع قبل الخصم: ${money(invoice.subtotalMinor)} '
      '${invoice.currencyCode}',
      ReceiptLineStyle.summary,
    ),
  );
  if (invoice.lineDiscountsTotalMinor > 0) {
    lines.add(
      ReceiptLine(
        'خصومات الأصناف: -${money(invoice.lineDiscountsTotalMinor)} '
        '${invoice.currencyCode}',
        ReceiptLineStyle.summary,
      ),
    );
  }
  if (invoice.invoiceDiscountMinor > 0) {
    lines.add(
      ReceiptLine(
        'خصم الفاتورة الإضافي: -${money(invoice.invoiceDiscountMinor)} '
        '${invoice.currencyCode}',
        ReceiptLineStyle.summary,
      ),
    );
  }
  if (showTaxBreakdown) {
    lines.add(
      ReceiptLine(
        'الضريبة المضمنة/المضافة: ${money(invoice.taxTotalMinor)} '
        '${invoice.currencyCode}',
        ReceiptLineStyle.summary,
      ),
    );
  }
  lines
    ..add(
      ReceiptLine(
        'الإجمالي الصافي: ${money(invoice.netTotalMinor)} '
        '${invoice.currencyCode}',
        ReceiptLineStyle.total,
      ),
    )
    ..add(
      ReceiptLine(
        'المدفوع نقداً: ${money(invoice.paidCashMinor)} '
        '${invoice.currencyCode}',
        ReceiptLineStyle.summary,
      ),
    )
    ..add(
      ReceiptLine(
        'الباقي للعميل: ${money(invoice.changeDueMinor)} '
        '${invoice.currencyCode}',
        ReceiptLineStyle.summary,
      ),
    )
    ..add(const ReceiptLine('', ReceiptLineStyle.heavyDivider));

  if (footerNoteAr != null && footerNoteAr.trim().isNotEmpty) {
    lines.add(ReceiptLine(footerNoteAr.trim(), ReceiptLineStyle.subtitle));
  }

  return ReceiptLayout(lines);
}

/// Small self-test receipt used by the "test print" button: it exercises the
/// shop logo, Arabic shaping, the rule lines and the totals block.
ReceiptLayout buildPrinterTestLayout({
  required String companyNameAr,
  required String printerName,
  required String paperLabelAr,
  required String arabicModeLabelAr,
  String? footerNoteAr,
}) {
  final stamp = DateTime.now();
  String two(int value) => value.toString().padLeft(2, '0');
  final when = '${stamp.year}-${two(stamp.month)}-${two(stamp.day)} '
      '${two(stamp.hour)}:${two(stamp.minute)}';

  return ReceiptLayout(<ReceiptLine>[
    const ReceiptLine('', ReceiptLineStyle.heavyDivider),
    ReceiptLine(companyNameAr, ReceiptLineStyle.title),
    const ReceiptLine('صفحة تجريبية للطابعة', ReceiptLineStyle.subtitle),
    const ReceiptLine('', ReceiptLineStyle.divider),
    ReceiptLine('الطابعة: $printerName', ReceiptLineStyle.meta),
    ReceiptLine('المقاس: $paperLabelAr', ReceiptLineStyle.meta),
    ReceiptLine('طريقة الطباعة: $arabicModeLabelAr', ReceiptLineStyle.meta),
    ReceiptLine('الوقت: $when', ReceiptLineStyle.meta),
    const ReceiptLine('', ReceiptLineStyle.divider),
    const ReceiptLine('تجربة العربي: أبجد هوز حطي كلمن', ReceiptLineStyle.itemName),
    const ReceiptLine('سعر 12.50 × 3 = 37.50', ReceiptLineStyle.itemDetail),
    const ReceiptLine('الإجمالي الصافي: 37.50', ReceiptLineStyle.total),
    const ReceiptLine('', ReceiptLineStyle.heavyDivider),
    if (footerNoteAr != null && footerNoteAr.trim().isNotEmpty)
      ReceiptLine(footerNoteAr.trim(), ReceiptLineStyle.subtitle),
  ]);
}
