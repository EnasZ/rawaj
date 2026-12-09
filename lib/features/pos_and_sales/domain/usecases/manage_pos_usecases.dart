import 'package:fpdart/fpdart.dart';

import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/error/failures.dart';
import 'package:rawaj/core/security/permission_guard.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/pos_entities.dart';
import 'package:rawaj/features/pos_and_sales/domain/repositories/i_pos_repository.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/i_receipt_printer_service.dart';

/// Outcome of a POS checkout or return operation, pairing the committed
/// `SalesInvoiceEntity` with the optional `ReceiptDocument` or non-fatal `printWarning`.
class PosCheckoutOutcome {
  final SalesInvoiceEntity invoice;
  final ReceiptDocument? receipt;
  final String? printWarningAr;

  const PosCheckoutOutcome({
    required this.invoice,
    this.receipt,
    this.printWarningAr,
  });
}

/// Domain UseCases for Sprint 5 Point of Sale (POS), Returns, Void Reversals, and Receipts.
class ManagePosUseCases {
  final IPosRepository _posRepository;
  final IReceiptPrinterService _printerService;

  const ManagePosUseCases(this._posRepository, this._printerService);

  /// Validates cart, discounts, and cash tendered, commits the sale atomically,
  /// and then triggers receipt printing (where printer failure never rolls back the sale).
  Future<Either<Failure, PosCheckoutOutcome>> checkoutCashSale({
    required AccessContext accessContext,
    required String companyId,
    required String companyNameAr,
    String? companyTaxNumber,
    required String branchId,
    required String warehouseId,
    required String cashierNameSnapshot,
    required String currencyCode,
    required List<PosCartItem> cartItems,
    required int invoiceDiscountMinor,
    required int paidCashMinor,
    required String idempotencyKey,
    String? customerId,
    PosPaymentMode paymentMode = PosPaymentMode.cash,
    int? dueDate,
    String? notes,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.posOperate,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (paymentMode != PosPaymentMode.cash) {
      final creditPermCheck = AuthorizationGuard.checkBranchPermission(
        context: accessContext,
        targetCompanyId: companyId,
        targetBranchId: branchId,
        requiredPermission: PermissionKeys.posCreditSale,
      );
      if (creditPermCheck.isLeft()) {
        return creditPermCheck.fold(
          Left.new,
          (_) => throw StateError('Unreachable'),
        );
      }
    }

    if (cartItems.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_EMPTY_POS_CART',
          messageAr: 'سلة المبيعات فارغة. أضف صنفاً واحداً على الأقل لإتمام البيع.',
          messageEn: 'POS cart is empty. Add at least one item to checkout.',
        ),
      );
    }

    if (idempotencyKey.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_MISSING_POS_IDEMPOTENCY_KEY',
          messageAr: 'مفتاح منع تكرار الفاتورة إلزامي.',
          messageEn: 'Idempotency key is required for checkout.',
        ),
      );
    }

    if (invoiceDiscountMinor < 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_NEGATIVE_INVOICE_DISCOUNT',
          messageAr: 'خصم الفاتورة لا يمكن أن يكون قيمة سالبة.',
          messageEn: 'Invoice discount cannot be negative.',
        ),
      );
    }

    for (final item in cartItems) {
      if (item.quantityScaled <= 0) {
        return const Left(
          ValidationFailure(
            code: 'ERR_INVALID_CART_QTY',
            messageAr: 'كمية الصنف في السلة يجب أن تكون أكبر من الصفر.',
            messageEn: 'Cart item quantity must be greater than zero.',
          ),
        );
      }
      if (item.unitPriceMinor < 0 || item.lineDiscountMinor < 0) {
        return const Left(
          ValidationFailure(
            code: 'ERR_NEGATIVE_CART_PRICE_OR_DISCOUNT',
            messageAr: 'سعر الوحدة أو خصم السطر لا يمكن أن يكون سالباً.',
            messageEn: 'Unit price or line discount cannot be negative.',
          ),
        );
      }
      if (item.lineDiscountMinor > item.lineGrossMinor) {
        return Left(
          ValidationFailure(
            code: 'ERR_LINE_DISCOUNT_EXCEEDS_LINE_TOTAL',
            messageAr:
                'خصم السطر للصنف (${item.product.nameAr}) يتجاوز إجمالي قيمة السطر.',
            messageEn:
                'Line discount for (${item.product.sku}) exceeds line gross amount.',
          ),
        );
      }
    }

    final totals = PosCartTotals.calculate(
      items: cartItems,
      invoiceDiscountMinor: invoiceDiscountMinor,
    );

    final maxInvoiceDiscount =
        totals.subtotalMinor - totals.lineDiscountsTotalMinor;
    if (invoiceDiscountMinor > maxInvoiceDiscount) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVOICE_DISCOUNT_EXCEEDS_SUBTOTAL',
          messageAr: 'خصم الفاتورة الإضافي لا يمكن أن يتجاوز صافي قيمة الأصناف.',
          messageEn: 'Invoice-level discount cannot exceed subtotal after line discounts.',
        ),
      );
    }

    if (paymentMode == PosPaymentMode.cash) {
      if (paidCashMinor < totals.netTotalMinor) {
        return Left(
          ValidationFailure(
            code: 'ERR_INSUFFICIENT_CASH_TENDERED',
            messageAr:
                'المبلغ المدفوع نقداً (${(paidCashMinor / 100).toStringAsFixed(2)}) أقل من إجمالي الفاتورة المستحق (${(totals.netTotalMinor / 100).toStringAsFixed(2)}).',
            messageEn:
                'Cash tendered is less than the net invoice total.',
          ),
        );
      }
    } else if (paymentMode == PosPaymentMode.credit) {
      if (customerId == null || customerId.trim().isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_CUSTOMER_REQUIRED_FOR_CREDIT',
            messageAr: 'يجب اختيار عميل مسجل لإتمام عملية البيع الآجل.',
            messageEn: 'A customer must be selected for credit sales.',
          ),
        );
      }
    } else if (paymentMode == PosPaymentMode.partial) {
      if (customerId == null || customerId.trim().isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_CUSTOMER_REQUIRED_FOR_PARTIAL',
            messageAr: 'يجب اختيار عميل مسجل لإتمام عملية الدفع الجزئي.',
            messageEn: 'A customer must be selected for partial payment sales.',
          ),
        );
      }
      if (paidCashMinor <= 0 || paidCashMinor >= totals.netTotalMinor) {
        return const Left(
          ValidationFailure(
            code: 'ERR_INVALID_PARTIAL_PAYMENT_AMOUNT',
            messageAr:
                'مبلغ الدفعة الجزئية يجب أن يكون أكبر من الصفر وأقل من إجمالي الفاتورة.',
            messageEn:
                'Partial payment amount must be greater than zero and less than invoice total.',
          ),
        );
      }
    }

    // 1. Commit the sale atomically in SQLite
    final saleResult = await _posRepository.createCashSale(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      warehouseId: warehouseId,
      cashierNameSnapshot: cashierNameSnapshot,
      currencyCode: currencyCode,
      cartItems: cartItems,
      invoiceDiscountMinor: invoiceDiscountMinor,
      paidCashMinor: paymentMode == PosPaymentMode.credit ? 0 : paidCashMinor,
      idempotencyKey: idempotencyKey.trim(),
      customerId: customerId?.trim(),
      paymentMode: paymentMode,
      dueDate: dueDate,
      notes: notes?.trim(),
    );

    if (saleResult.isLeft()) {
      return saleResult.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    final savedInvoice = saleResult.getRight().toNullable()!;

    // 2. Print receipt AFTER transaction commit (printing failure never deletes or rolls back the sale)
    final printRes = await _printerService.printReceipt(
      invoice: savedInvoice,
      companyNameAr: companyNameAr,
      taxNumber: companyTaxNumber,
      isReprint: false,
      paymentMode: paymentMode,
    );

    return printRes.fold(
      (printFailure) => Right(
        PosCheckoutOutcome(
          invoice: savedInvoice,
          receipt: null,
          printWarningAr: printFailure.messageAr,
        ),
      ),
      (receiptDoc) => Right(
        PosCheckoutOutcome(
          invoice: savedInvoice,
          receipt: receiptDoc,
        ),
      ),
    );
  }

  /// Processes a validated sales return referencing an original invoice.
  Future<Either<Failure, PosCheckoutOutcome>> processSalesReturn({
    required AccessContext accessContext,
    required String companyId,
    required String companyNameAr,
    String? companyTaxNumber,
    required String originalInvoiceId,
    required String cashierNameSnapshot,
    required List<ReturnLineInput> returnLines,
    required String idempotencyKey,
    String? notes,
  }) async {
    final activeLines =
        returnLines.where((l) => l.returnQuantityScaled > 0).toList();
    if (activeLines.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_EMPTY_RETURN_LINES',
          messageAr: 'يرجى تحديد كمية مرتجعة أكبر من الصفر لصنف واحد على الأقل.',
          messageEn: 'Specify a positive return quantity for at least one line item.',
        ),
      );
    }

    final returnResult = await _posRepository.createSalesReturn(
      accessContext: accessContext,
      companyId: companyId,
      originalInvoiceId: originalInvoiceId,
      cashierNameSnapshot: cashierNameSnapshot,
      returnLines: activeLines,
      idempotencyKey: idempotencyKey.trim(),
      notes: notes?.trim(),
    );

    if (returnResult.isLeft()) {
      return returnResult.fold(
        Left.new,
        (_) => throw StateError('Unreachable'),
      );
    }

    final returnInvoice = returnResult.getRight().toNullable()!;
    final printRes = await _printerService.printReceipt(
      invoice: returnInvoice,
      companyNameAr: companyNameAr,
      taxNumber: companyTaxNumber,
      isReprint: false,
      // A refund hands cash back, so the drawer opens for it too.
      paymentMode: PosPaymentMode.cash,
    );

    return printRes.fold(
      (printFailure) => Right(
        PosCheckoutOutcome(
          invoice: returnInvoice,
          receipt: null,
          printWarningAr: printFailure.messageAr,
        ),
      ),
      (receiptDoc) => Right(
        PosCheckoutOutcome(
          invoice: returnInvoice,
          receipt: receiptDoc,
        ),
      ),
    );
  }

  /// Authorized cancellation/voiding of a completed sale invoice.
  Future<Either<Failure, SalesInvoiceEntity>> voidSalesInvoice({
    required AccessContext accessContext,
    required String companyId,
    required String invoiceId,
    required String voidReason,
    required String idempotencyKey,
  }) async {
    if (voidReason.trim().length < 3) {
      return const Left(
        ValidationFailure(
          code: 'ERR_VOID_REASON_REQUIRED',
          messageAr: 'يجب كتابة سبب واضح لإلغاء الفاتورة لأغراض التدقيق المالي.',
          messageEn: 'A clear reason is required to void a sales invoice.',
        ),
      );
    }

    return _posRepository.voidSalesInvoice(
      accessContext: accessContext,
      companyId: companyId,
      invoiceId: invoiceId,
      voidReason: voidReason.trim(),
      idempotencyKey: idempotencyKey.trim(),
    );
  }

  /// Reprints a receipt for any historical sale or return invoice.
  Future<Either<Failure, ReceiptDocument>> reprintReceipt({
    required SalesInvoiceEntity invoice,
    required String companyNameAr,
    String? companyTaxNumber,
  }) {
    return _printerService.printReceipt(
      invoice: invoice,
      companyNameAr: companyNameAr,
      taxNumber: companyTaxNumber,
      isReprint: true,
    );
  }
}
