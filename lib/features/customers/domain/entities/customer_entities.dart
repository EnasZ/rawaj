/// Domain entities for Customers, Credit Limits, Customer Receipts (سندات قبض),
/// and Customer Account Statement Ledger Entries (`customer_ledger_entries`).
class CustomerEntity {
  final String id;
  final String companyId;
  final String? branchId;
  final String code;
  final String nameAr;
  final String? nameEn;
  final String? phone;
  final String? email;
  final String? taxNumber;
  final String? nationalAddress;
  final String currencyCode;
  final int creditLimitMinor;
  final int openingBalanceMinor;
  final int totalInvoicedMinor;
  final int totalReturnedMinor;
  final int totalPaidMinor;
  final int currentBalanceMinor;
  final int paymentTermsDays;
  final String? notes;
  final bool isActive;
  final int createdAt;
  final int updatedAt;

  const CustomerEntity({
    required this.id,
    required this.companyId,
    this.branchId,
    required this.code,
    required this.nameAr,
    this.nameEn,
    this.phone,
    this.email,
    this.taxNumber,
    this.nationalAddress,
    this.currencyCode = 'SAR',
    this.creditLimitMinor = 0,
    this.openingBalanceMinor = 0,
    this.totalInvoicedMinor = 0,
    this.totalReturnedMinor = 0,
    this.totalPaidMinor = 0,
    this.currentBalanceMinor = 0,
    this.paymentTermsDays = 30,
    this.notes,
    this.isActive = true,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Remaining credit headroom before hitting [creditLimitMinor].
  /// When [creditLimitMinor] == 0, credit sales require an explicit credit limit > 0.
  int get availableCreditMinor {
    if (creditLimitMinor <= 0) return 0;
    final rem = creditLimitMinor - currentBalanceMinor;
    return rem > 0 ? rem : 0;
  }

  bool canAcceptAdditionalCredit(int additionalReceivableMinor) {
    if (additionalReceivableMinor <= 0) return true;
    if (creditLimitMinor <= 0) return false;
    return (currentBalanceMinor + additionalReceivableMinor) <= creditLimitMinor;
  }
}

class CustomerReceiptEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String? shiftId;
  final String customerId;
  final String customerNameAr;
  final String? salesInvoiceId;
  final String? salesInvoiceNumber;
  final String? cashMovementId;
  final String receiptNumber;
  final int amountMinor;
  final String currencyCode;
  final String paymentMethod;
  final String? referenceNumber;
  final String recordedByUserId;
  final String idempotencyKey;
  final String? notes;
  final bool isReversed;
  final String? reversedByUserId;
  final String? reversalReason;
  final int? reversedAt;
  final int createdAt;

  const CustomerReceiptEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    this.shiftId,
    required this.customerId,
    required this.customerNameAr,
    this.salesInvoiceId,
    this.salesInvoiceNumber,
    this.cashMovementId,
    required this.receiptNumber,
    required this.amountMinor,
    this.currencyCode = 'SAR',
    this.paymentMethod = 'CASH',
    this.referenceNumber,
    required this.recordedByUserId,
    required this.idempotencyKey,
    this.notes,
    this.isReversed = false,
    this.reversedByUserId,
    this.reversalReason,
    this.reversedAt,
    required this.createdAt,
  });
}

class CustomerLedgerEntryEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String customerId;
  final String entryType;
  final String referenceType;
  final String referenceId;
  final String referenceNumber;
  final int debitMinor;
  final int creditMinor;
  final int balanceBeforeMinor;
  final int balanceAfterMinor;
  final String currencyCode;
  final String actorUserId;
  final String idempotencyKey;
  final String? notes;
  final int createdAt;

  const CustomerLedgerEntryEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.customerId,
    required this.entryType,
    required this.referenceType,
    required this.referenceId,
    required this.referenceNumber,
    required this.debitMinor,
    required this.creditMinor,
    required this.balanceBeforeMinor,
    required this.balanceAfterMinor,
    this.currencyCode = 'SAR',
    required this.actorUserId,
    required this.idempotencyKey,
    this.notes,
    required this.createdAt,
  });
}

class CustomerAccountStatement {
  final CustomerEntity customer;
  final List<CustomerLedgerEntryEntity> entries;
  final List<CustomerReceiptEntity> receipts;

  const CustomerAccountStatement({
    required this.customer,
    required this.entries,
    required this.receipts,
  });
}
