import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/purchases_and_suppliers/domain/entities/purchase_entities.dart';
import 'package:bizflow/features/purchases_and_suppliers/domain/repositories/i_purchases_repository.dart';

/// Domain UseCases for Sprint 6 Purchases, Suppliers, Stock Receiving,
/// Purchase Returns, and Supplier Payments.
class ManagePurchasesUseCases {
  final IPurchasesRepository _repository;

  const ManagePurchasesUseCases(this._repository);

  Future<Either<Failure, SupplierEntity>> createSupplier({
    required AccessContext accessContext,
    required String companyId,
    required String code,
    required String nameAr,
    String? nameEn,
    String? phone,
    String? email,
    String? taxNumber,
    String? address,
    String currencyCode = 'SAR',
    int openingBalanceMinor = 0,
    String? notes,
    List<String>? branchIds,
  }) async {
    final permCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.purchasesManage,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (branchIds != null) {
      for (final bId in branchIds) {
        if (!accessContext.canAccessBranch(bId)) {
          return const Left(
            BranchAccessDeniedFailure(
              messageAr: 'لا يمكنك ربط المورد بفرع غير مصرح لك بالوصول إليه.',
              messageEn: 'Cannot assign supplier to an unauthorized branch.',
            ),
          );
        }
      }
    }

    if (code.trim().isEmpty || nameAr.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_SUPPLIER_CODE_AND_NAME_REQUIRED',
          messageAr: 'رمز المورد واسمه باللغة العربية حقول إلزامية.',
          messageEn: 'Supplier code and Arabic name are required.',
        ),
      );
    }

    return _repository.createSupplier(
      accessContext: accessContext,
      companyId: companyId,
      code: code.trim().toUpperCase(),
      nameAr: nameAr.trim(),
      nameEn: nameEn?.trim(),
      phone: phone?.trim(),
      email: email?.trim(),
      taxNumber: taxNumber?.trim(),
      address: address?.trim(),
      currencyCode: currencyCode.trim().isEmpty ? 'SAR' : currencyCode.trim(),
      openingBalanceMinor: openingBalanceMinor,
      notes: notes?.trim(),
      branchIds: branchIds,
    );
  }

  Future<Either<Failure, SupplierEntity>> setSupplierBranches({
    required AccessContext accessContext,
    required String companyId,
    required String supplierId,
    required List<String> branchIds,
  }) async {
    final permCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.purchasesManage,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }
    if (branchIds.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_SUPPLIER_BRANCH_REQUIRED',
          messageAr: 'يجب اختيار فرع واحد على الأقل لربط المورد.',
          messageEn: 'At least one branch must be assigned to the supplier.',
        ),
      );
    }
    for (final bId in branchIds) {
      if (!accessContext.canAccessBranch(bId)) {
        return const Left(BranchAccessDeniedFailure());
      }
    }
    return _repository.setSupplierBranches(
      accessContext: accessContext,
      companyId: companyId,
      supplierId: supplierId,
      branchIds: branchIds,
    );
  }

  Future<Either<Failure, PurchaseInvoiceEntity>> createPurchaseInvoice({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String supplierId,
    String? supplierReferenceNumber,
    required String currencyCode,
    required List<PurchaseLineDraft> lines,
    int invoiceDiscountMinor = 0,
    int additionalCostsMinor = 0,
    int paidAmountMinor = 0,
    SupplierPaymentMethod paymentMethod = SupplierPaymentMethod.cash,
    required bool receiveImmediately,
    required String idempotencyKey,
    String? notes,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.purchasesManage,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (lines.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_EMPTY_PURCHASE_LINES',
          messageAr: 'لا يمكن حفظ فاتورة مشتريات بدون أصناف.',
          messageEn: 'Purchase invoice must contain at least one item.',
        ),
      );
    }

    if (idempotencyKey.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_MISSING_PURCHASE_IDEMPOTENCY_KEY',
          messageAr: 'مفتاح منع تكرار الفاتورة إلزامي.',
          messageEn: 'Idempotency key is required for purchase invoice submission.',
        ),
      );
    }

    if (invoiceDiscountMinor < 0 ||
        additionalCostsMinor < 0 ||
        paidAmountMinor < 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_NEGATIVE_PURCHASE_AMOUNTS',
          messageAr: 'الخصم أو المصاريف الإضافية أو المبلغ المدفوع لا يمكن أن يكون سالباً.',
          messageEn: 'Discounts, additional costs, and paid amounts cannot be negative.',
        ),
      );
    }

    for (final line in lines) {
      if (line.quantityScaled <= 0) {
        return const Left(
          ValidationFailure(
            code: 'ERR_INVALID_PURCHASE_QTY',
            messageAr: 'كمية الشراء يجب أن تكون أكبر من الصفر.',
            messageEn: 'Purchase line quantity must be greater than zero.',
          ),
        );
      }
      if (line.unitCostMinor < 0 || line.lineDiscountMinor < 0) {
        return const Left(
          ValidationFailure(
            code: 'ERR_NEGATIVE_PURCHASE_LINE_COST',
            messageAr: 'سعر الشراء أو خصم السطر لا يمكن أن يكون سالباً.',
            messageEn: 'Purchase unit cost or line discount cannot be negative.',
          ),
        );
      }
      if (line.lineDiscountMinor > line.lineGrossMinor) {
        return Left(
          ValidationFailure(
            code: 'ERR_PURCHASE_LINE_DISCOUNT_EXCEEDS_GROSS',
            messageAr:
                'خصم السطر للصنف (${line.product.nameAr}) يتجاوز إجمالي قيمة السطر.',
            messageEn: 'Line discount exceeds line gross amount.',
          ),
        );
      }
    }

    final totals = PurchaseTotals.calculate(
      items: lines,
      invoiceDiscountMinor: invoiceDiscountMinor,
      additionalCostsMinor: additionalCostsMinor,
    );

    final maxInvoiceDisc =
        totals.subtotalMinor - totals.lineDiscountsTotalMinor;
    if (invoiceDiscountMinor > maxInvoiceDisc) {
      return const Left(
        ValidationFailure(
          code: 'ERR_PURCHASE_INVOICE_DISCOUNT_EXCEEDS_SUBTOTAL',
          messageAr: 'خصم الفاتورة الإضافي يتجاوز صافي قيمة الأصناف.',
          messageEn: 'Invoice discount exceeds subtotal after line discounts.',
        ),
      );
    }

    if (paidAmountMinor > totals.netTotalMinor) {
      return const Left(
        ValidationFailure(
          code: 'ERR_PURCHASE_PAID_EXCEEDS_NET_TOTAL',
          messageAr:
              'المبلغ المدفوع على الفاتورة لا يمكن أن يتجاوز صافي الفاتورة المستحق.',
          messageEn: 'Paid amount on purchase invoice cannot exceed net invoice total.',
        ),
      );
    }

    return _repository.createPurchaseInvoice(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      warehouseId: warehouseId,
      supplierId: supplierId,
      supplierReferenceNumber: supplierReferenceNumber?.trim(),
      currencyCode: currencyCode,
      lines: lines,
      invoiceDiscountMinor: invoiceDiscountMinor,
      additionalCostsMinor: additionalCostsMinor,
      paidAmountMinor: paidAmountMinor,
      paymentMethod: paymentMethod,
      receiveImmediately: receiveImmediately,
      idempotencyKey: idempotencyKey.trim(),
      notes: notes?.trim(),
    );
  }

  Future<Either<Failure, PurchaseInvoiceEntity>> receivePurchaseInvoice({
    required AccessContext accessContext,
    required String companyId,
    required String invoiceId,
    required String receiveIdempotencyKey,
    String? notes,
  }) async {
    if (receiveIdempotencyKey.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_MISSING_RECEIVE_IDEMPOTENCY_KEY',
          messageAr: 'مفتاح منع تكرار استلام المشتريات إلزامي.',
          messageEn: 'Receive idempotency key is required.',
        ),
      );
    }

    return _repository.receivePurchaseInvoice(
      accessContext: accessContext,
      companyId: companyId,
      invoiceId: invoiceId,
      receiveIdempotencyKey: receiveIdempotencyKey.trim(),
      notes: notes?.trim(),
    );
  }

  Future<Either<Failure, PurchaseInvoiceEntity>> createPurchaseReturn({
    required AccessContext accessContext,
    required String companyId,
    required String originalInvoiceId,
    required List<PurchaseReturnLineInput> returnLines,
    required String idempotencyKey,
    String? notes,
  }) async {
    final activeLines =
        returnLines.where((l) => l.returnQuantityScaled > 0).toList();
    if (activeLines.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_EMPTY_PURCHASE_RETURN_LINES',
          messageAr: 'يجب تحديد كمية مرتجعة أكبر من الصفر لصنف واحد على الأقل.',
          messageEn: 'Specify a positive return quantity for at least one line item.',
        ),
      );
    }

    return _repository.createPurchaseReturn(
      accessContext: accessContext,
      companyId: companyId,
      originalInvoiceId: originalInvoiceId,
      returnLines: activeLines,
      idempotencyKey: idempotencyKey.trim(),
      notes: notes?.trim(),
    );
  }

  Future<Either<Failure, SupplierPaymentEntity>> recordSupplierPayment({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String supplierId,
    String? purchaseInvoiceId,
    required int amountMinor,
    SupplierPaymentMethod paymentMethod = SupplierPaymentMethod.cash,
    String? referenceNumber,
    required String idempotencyKey,
    String? notes,
  }) async {
    if (amountMinor <= 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_SUPPLIER_PAYMENT_AMOUNT',
          messageAr: 'قيمة الدفعة للمورد يجب أن تكون أكبر من الصفر.',
          messageEn: 'Supplier payment amount must be greater than zero.',
        ),
      );
    }

    return _repository.recordSupplierPayment(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      supplierId: supplierId,
      purchaseInvoiceId: purchaseInvoiceId,
      amountMinor: amountMinor,
      paymentMethod: paymentMethod,
      referenceNumber: referenceNumber?.trim(),
      idempotencyKey: idempotencyKey.trim(),
      notes: notes?.trim(),
    );
  }
}
