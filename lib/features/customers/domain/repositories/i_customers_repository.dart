import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/customers/domain/entities/customer_entities.dart';

abstract interface class ICustomersRepository {
  Future<Either<Failure, List<CustomerEntity>>> listCustomers({
    required AccessContext accessContext,
    required String companyId,
    String? searchQuery,
    bool includeInactive = false,
  });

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
  });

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
  });

  /// Records a Customer Receipt (`سند قبض عميل`) atomically:
  /// 1. Validates idempotency key so retries never duplicate receipts or cash movements.
  /// 2. Validates open cash shift if `paymentMethod == 'CASH'`.
  /// 3. Inserts `cash_movements` (`CUSTOMER_RECEIPT` inflow) and increments `cash_shifts.expected_cash_minor`.
  /// 4. Inserts `customer_receipts` and `customer_ledger_entries`.
  /// 5. Decrements `customers.current_balance_minor` and increments `customers.total_paid_minor`.
  /// 6. If linked to a specific `salesInvoiceId`, updates `paid_amount_minor`, `remaining_amount_minor`, and `payment_status`.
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
  });

  /// Reverses a Customer Receipt (`عكس سند قبض`) auditable without deleting history.
  Future<Either<Failure, CustomerReceiptEntity>> reverseCustomerReceipt({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    String? shiftId,
    required String receiptId,
    required String reversalReason,
    required String idempotencyKey,
  });

  Future<Either<Failure, CustomerAccountStatement>> getCustomerStatement({
    required AccessContext accessContext,
    required String companyId,
    required String customerId,
    int? fromTimestampMs,
    int? toTimestampMs,
  });

  Future<Either<Failure, List<CustomerReceiptEntity>>> listCustomerReceipts({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? customerId,
  });

  Future<Either<Failure, List<CustomerCreditInvoiceEntity>>> listCreditInvoices({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? customerId,
    bool openOnly = true,
    bool overdueOnly = false,
  });

  Future<Either<Failure, List<CustomerBranchCreditLimitEntity>>>
      getCustomerBranchCreditLimits({
    required AccessContext accessContext,
    required String companyId,
    required String customerId,
  });

  Future<Either<Failure, CustomerBranchCreditLimitEntity>>
      upsertCustomerBranchCreditLimit({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String customerId,
    required bool isCreditAllowed,
    required int creditLimitMinor,
    required int paymentTermsDays,
  });

  Future<Either<Failure, OwnerConsolidatedReceivablesSummaryEntity>>
      getConsolidatedReceivablesSummary({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
  });
}

