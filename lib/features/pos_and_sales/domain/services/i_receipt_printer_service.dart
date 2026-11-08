import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/features/pos_and_sales/domain/entities/pos_entities.dart';

/// Formatted receipt document ready for thermal printing, PDF preview, or reprinting.
class ReceiptDocument {
  final String invoiceId;
  final String invoiceNumber;
  final String companyNameAr;
  final String branchNameAr;
  final String cashierName;
  final String formattedText;
  final bool isReprint;
  final int generatedAt;

  const ReceiptDocument({
    required this.invoiceId,
    required this.invoiceNumber,
    required this.companyNameAr,
    required this.branchNameAr,
    required this.cashierName,
    required this.formattedText,
    required this.isReprint,
    required this.generatedAt,
  });
}

/// Receipt printing abstraction decoupling POS persistence from hardware printer drivers.
/// CRITICAL RULE: Printing happens AFTER the database transaction commits.
/// A printer hardware/connection failure must NEVER delete, roll back, or duplicate a sale.
abstract interface class IReceiptPrinterService {
  Future<Either<Failure, ReceiptDocument>> printReceipt({
    required SalesInvoiceEntity invoice,
    required String companyNameAr,
    String? taxNumber,
    bool isReprint = false,
  });
}

/// Default local thermal receipt formatter & printer abstraction.
/// Supports a configurable `simulateHardwareFailure` flag for deterministic testing
/// of the rule: "Printing failure must not delete or duplicate a sale."
class LocalThermalReceiptPrinterService implements IReceiptPrinterService {
  bool simulateHardwareFailure;
  final List<ReceiptDocument> printedQueue = [];

  LocalThermalReceiptPrinterService({this.simulateHardwareFailure = false});

  String _formatMinor(int minor) => (minor / 100.0).toStringAsFixed(2);

  String _formatQty(int scaled) {
    final v = scaled / AppConstants.quantityScaleFactor;
    if (scaled % AppConstants.quantityScaleFactor == 0) {
      return v.toInt().toString();
    }
    return v.toStringAsFixed(2);
  }

  @override
  Future<Either<Failure, ReceiptDocument>> printReceipt({
    required SalesInvoiceEntity invoice,
    required String companyNameAr,
    String? taxNumber,
    bool isReprint = false,
  }) async {
    if (simulateHardwareFailure) {
      return const Left(
        ValidationFailure(
          code: 'ERR_PRINTER_OFFLINE',
          messageAr:
              'تعذر الاتصال بطابعة الإيصالات الحرارية. تم حفظ الفاتورة بنجاح في قاعدة البيانات ويمكن إعادة طباعتها لاحقاً.',
          messageEn:
              'Thermal receipt printer is offline. The sale has been safely saved and can be reprinted anytime.',
        ),
      );
    }

    final buffer = StringBuffer();
    buffer.writeln('========================================');
    buffer.writeln('         $companyNameAr');
    buffer.writeln('         ${invoice.branchNameAr}');
    if (taxNumber != null && taxNumber.trim().isNotEmpty) {
      buffer.writeln('الرقم الضريبي: $taxNumber');
    }
    if (isReprint) {
      buffer.writeln('*** نسخة معاد طباعتها (REPRINT) ***');
    }
    buffer.writeln('----------------------------------------');
    buffer.writeln(
      'نوع المستند: ${invoice.invoiceType.labelAr()} (${invoice.status.labelAr()})',
    );
    buffer.writeln('رقم الفاتورة: ${invoice.invoiceNumber}');
    buffer.writeln('الكاشير: ${invoice.cashierNameSnapshot}');
    buffer.writeln('----------------------------------------');
    for (final line in invoice.lines) {
      buffer.writeln(
        '${line.productNameArSnapshot} (${line.unitNameArSnapshot})',
      );
      buffer.writeln(
        '  ${_formatQty(line.quantityScaled)} × ${_formatMinor(line.unitPriceMinor)} = ${_formatMinor(line.lineNetMinor)} ${invoice.currencyCode}',
      );
      if (line.lineDiscountMinor > 0 ||
          line.allocatedInvoiceDiscountMinor > 0) {
        final totalLineDisc =
            line.lineDiscountMinor + line.allocatedInvoiceDiscountMinor;
        buffer.writeln('  خصم السطر: -${_formatMinor(totalLineDisc)}');
      }
    }
    buffer.writeln('----------------------------------------');
    buffer.writeln(
      'المجموع قبل الخصم: ${_formatMinor(invoice.subtotalMinor)} ${invoice.currencyCode}',
    );
    if (invoice.lineDiscountsTotalMinor > 0) {
      buffer.writeln(
        'خصومات الأصناف: -${_formatMinor(invoice.lineDiscountsTotalMinor)} ${invoice.currencyCode}',
      );
    }
    if (invoice.invoiceDiscountMinor > 0) {
      buffer.writeln(
        'خصم الفاتورة الإضافي: -${_formatMinor(invoice.invoiceDiscountMinor)} ${invoice.currencyCode}',
      );
    }
    buffer.writeln(
      'الضريبة المضمنة/المضافة: ${_formatMinor(invoice.taxTotalMinor)} ${invoice.currencyCode}',
    );
    buffer.writeln(
      'الإجمالي الصافي: ${_formatMinor(invoice.netTotalMinor)} ${invoice.currencyCode}',
    );
    buffer.writeln(
      'المدفوع نقداً: ${_formatMinor(invoice.paidCashMinor)} ${invoice.currencyCode}',
    );
    buffer.writeln(
      'الباقي للعميل: ${_formatMinor(invoice.changeDueMinor)} ${invoice.currencyCode}',
    );
    buffer.writeln('========================================');

    final doc = ReceiptDocument(
      invoiceId: invoice.id,
      invoiceNumber: invoice.invoiceNumber,
      companyNameAr: companyNameAr,
      branchNameAr: invoice.branchNameAr,
      cashierName: invoice.cashierNameSnapshot,
      formattedText: buffer.toString(),
      isReprint: isReprint,
      generatedAt: DateTime.now().millisecondsSinceEpoch,
    );

    printedQueue.add(doc);
    return Right(doc);
  }
}
