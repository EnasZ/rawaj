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

  /// Loyalty points this customer currently holds.
  final int loyaltyPoints;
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
    this.loyaltyPoints = 0,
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

class CustomerCreditInvoiceEntity {
  final String invoiceId;
  final String invoiceNumber;
  final String companyId;
  final String branchId;
  final String branchNameAr;
  final String customerId;
  final String customerNameAr;
  final String currencyCode;
  final int netTotalMinor;
  final int paidAmountMinor;
  final int remainingAmountMinor;
  final String paymentStatus;
  final int? dueDate;
  final int createdAt;
  final String? notes;

  const CustomerCreditInvoiceEntity({
    required this.invoiceId,
    required this.invoiceNumber,
    required this.companyId,
    required this.branchId,
    required this.branchNameAr,
    required this.customerId,
    required this.customerNameAr,
    this.currencyCode = 'SAR',
    required this.netTotalMinor,
    required this.paidAmountMinor,
    required this.remainingAmountMinor,
    required this.paymentStatus,
    this.dueDate,
    required this.createdAt,
    this.notes,
  });

  bool get isPaid => paymentStatus == 'PAID' || remainingAmountMinor <= 0;

  bool get isOverdue {
    if (isPaid || dueDate == null) return false;
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final dueDt = DateTime.fromMillisecondsSinceEpoch(dueDate!);
    final dueDay = DateTime(dueDt.year, dueDt.month, dueDt.day);
    return dueDay.isBefore(todayStart);
  }

  bool get isDueToday {
    if (isPaid || dueDate == null) return false;
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final dueDt = DateTime.fromMillisecondsSinceEpoch(dueDate!);
    final dueDay = DateTime(dueDt.year, dueDt.month, dueDt.day);
    return dueDay == todayStart;
  }

  int get daysOverdue {
    if (!isOverdue || dueDate == null) return 0;
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final dueDt = DateTime.fromMillisecondsSinceEpoch(dueDate!);
    final dueDay = DateTime(dueDt.year, dueDt.month, dueDt.day);
    return todayStart.difference(dueDay).inDays;
  }

  int get daysUntilDue {
    if (isPaid || dueDate == null) return 0;
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final dueDt = DateTime.fromMillisecondsSinceEpoch(dueDate!);
    final dueDay = DateTime(dueDt.year, dueDt.month, dueDt.day);
    return dueDay.difference(todayStart).inDays;
  }
}

class CustomerBranchCreditLimitEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String branchNameAr;
  final String customerId;
  final bool isCreditAllowed;
  final int creditLimitMinor;
  final int paymentTermsDays;
  final int updatedAt;

  const CustomerBranchCreditLimitEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.branchNameAr,
    required this.customerId,
    this.isCreditAllowed = true,
    this.creditLimitMinor = 0,
    this.paymentTermsDays = 30,
    required this.updatedAt,
  });
}

class BranchReceivablesBreakdownEntity {
  final String branchId;
  final String branchNameAr;
  final int openInvoicesCount;
  final int remainingMinor;
  final int overdueCount;
  final int overdueMinor;
  final int dueTodayCount;

  const BranchReceivablesBreakdownEntity({
    required this.branchId,
    required this.branchNameAr,
    this.openInvoicesCount = 0,
    this.remainingMinor = 0,
    this.overdueCount = 0,
    this.overdueMinor = 0,
    this.dueTodayCount = 0,
  });
}

class OwnerConsolidatedReceivablesSummaryEntity {
  final int totalOpenMinor;
  final int openCreditInvoicesCount;
  final int overdueInvoicesCount;
  final int overdueAmountMinor;
  final int dueTodayInvoicesCount;
  final int dueTodayAmountMinor;
  final List<BranchReceivablesBreakdownEntity> byBranch;

  const OwnerConsolidatedReceivablesSummaryEntity({
    this.totalOpenMinor = 0,
    this.openCreditInvoicesCount = 0,
    this.overdueInvoicesCount = 0,
    this.overdueAmountMinor = 0,
    this.dueTodayInvoicesCount = 0,
    this.dueTodayAmountMinor = 0,
    this.byBranch = const [],
  });
}

