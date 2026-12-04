import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/customers/domain/entities/customer_entities.dart';
import 'package:bizflow/features/customers/domain/repositories/i_customers_repository.dart';

class ManageCustomersUseCases {
  final ICustomersRepository _repository;

  const ManageCustomersUseCases(this._repository);

  Future<Either<Failure, List<CustomerEntity>>> listCustomers({
    required AccessContext accessContext,
    required String companyId,
    String? searchQuery,
    bool includeInactive = false,
  }) {
    return _repository.listCustomers(
      accessContext: accessContext,
      companyId: companyId,
      searchQuery: searchQuery,
      includeInactive: includeInactive,
    );
  }

  Future<Either<Failure, CustomerEntity>> createCustomer({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    required String code,
    required String nameAr,
    String? nameEn,
    String? phone,
    String? email,
    String? taxNumber,
    String? nationalAddress,
    String currencyCode = 'SAR',
    required int creditLimitMinor,
    int openingBalanceMinor = 0,
    int paymentTermsDays = 30,
    String? notes,
  }) {
    return _repository.createCustomer(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      code: code,
      nameAr: nameAr,
      nameEn: nameEn,
      phone: phone,
      email: email,
      taxNumber: taxNumber,
      nationalAddress: nationalAddress,
      currencyCode: currencyCode,
      creditLimitMinor: creditLimitMinor,
      openingBalanceMinor: openingBalanceMinor,
      paymentTermsDays: paymentTermsDays,
      notes: notes,
    );
  }

  Future<Either<Failure, CustomerEntity>> updateCustomer({
    required AccessContext accessContext,
    required String companyId,
    required String customerId,
    String? branchId,
    required String nameAr,
    String? nameEn,
    String? phone,
    String? email,
    String? taxNumber,
    String? nationalAddress,
    required int creditLimitMinor,
    int paymentTermsDays = 30,
    String? notes,
    required bool isActive,
  }) {
    return _repository.updateCustomer(
      accessContext: accessContext,
      companyId: companyId,
      customerId: customerId,
      branchId: branchId,
      nameAr: nameAr,
      nameEn: nameEn,
      phone: phone,
      email: email,
      taxNumber: taxNumber,
      nationalAddress: nationalAddress,
      creditLimitMinor: creditLimitMinor,
      paymentTermsDays: paymentTermsDays,
      notes: notes,
      isActive: isActive,
    );
  }

  Future<Either<Failure, CustomerReceiptEntity>> recordCustomerReceipt({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    String? shiftId,
    required String customerId,
    String? salesInvoiceId,
    required int amountMinor,
    String currencyCode = 'SAR',
    String paymentMethod = 'CASH',
    String? referenceNumber,
    required String idempotencyKey,
    String? notes,
  }) {
    return _repository.recordCustomerReceipt(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      shiftId: shiftId,
      customerId: customerId,
      salesInvoiceId: salesInvoiceId,
      amountMinor: amountMinor,
      currencyCode: currencyCode,
      paymentMethod: paymentMethod,
      referenceNumber: referenceNumber,
      idempotencyKey: idempotencyKey,
      notes: notes,
    );
  }

  Future<Either<Failure, CustomerReceiptEntity>> reverseCustomerReceipt({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    String? shiftId,
    required String receiptId,
    required String reversalReason,
    required String idempotencyKey,
  }) {
    return _repository.reverseCustomerReceipt(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      shiftId: shiftId,
      receiptId: receiptId,
      reversalReason: reversalReason,
      idempotencyKey: idempotencyKey,
    );
  }

  Future<Either<Failure, CustomerAccountStatement>> getCustomerStatement({
    required AccessContext accessContext,
    required String companyId,
    required String customerId,
    int? fromTimestampMs,
    int? toTimestampMs,
  }) {
    return _repository.getCustomerStatement(
      accessContext: accessContext,
      companyId: companyId,
      customerId: customerId,
      fromTimestampMs: fromTimestampMs,
      toTimestampMs: toTimestampMs,
    );
  }

  Future<Either<Failure, List<CustomerReceiptEntity>>> listCustomerReceipts({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? customerId,
  }) {
    return _repository.listCustomerReceipts(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      customerId: customerId,
    );
  }

  Future<Either<Failure, List<CustomerCreditInvoiceEntity>>> listCreditInvoices({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? customerId,
    bool openOnly = true,
    bool overdueOnly = false,
  }) {
    return _repository.listCreditInvoices(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      customerId: customerId,
      openOnly: openOnly,
      overdueOnly: overdueOnly,
    );
  }

  Future<Either<Failure, List<CustomerBranchCreditLimitEntity>>>
      getCustomerBranchCreditLimits({
    required AccessContext accessContext,
    required String companyId,
    required String customerId,
  }) {
    return _repository.getCustomerBranchCreditLimits(
      accessContext: accessContext,
      companyId: companyId,
      customerId: customerId,
    );
  }

  Future<Either<Failure, CustomerBranchCreditLimitEntity>>
      upsertCustomerBranchCreditLimit({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String customerId,
    required bool isCreditAllowed,
    required int creditLimitMinor,
    required int paymentTermsDays,
  }) {
    return _repository.upsertCustomerBranchCreditLimit(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      customerId: customerId,
      isCreditAllowed: isCreditAllowed,
      creditLimitMinor: creditLimitMinor,
      paymentTermsDays: paymentTermsDays,
    );
  }

  Future<Either<Failure, OwnerConsolidatedReceivablesSummaryEntity>>
      getConsolidatedReceivablesSummary({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
  }) {
    return _repository.getConsolidatedReceivablesSummary(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
    );
  }
}

