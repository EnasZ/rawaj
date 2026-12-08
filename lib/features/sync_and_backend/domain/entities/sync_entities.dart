/// Domain entities, synchronization states, and the authoritative Conflict Resolution Policy
/// Matrix for Sprint 10: Multi-Branch Synchronization and Backend.
library;

enum SyncOutboxStatus {
  pending('PENDING'),
  inFlight('IN_FLIGHT'),
  acked('ACKED'),
  retryScheduled('RETRY_SCHEDULED'),
  conflict('CONFLICT'),
  rejectedPermanent('REJECTED_PERMANENT');

  final String code;
  const SyncOutboxStatus(this.code);

  static SyncOutboxStatus fromCode(String raw) {
    for (final s in SyncOutboxStatus.values) {
      if (s.code == raw) return s;
    }
    return SyncOutboxStatus.pending;
  }
}

enum SyncOperationType {
  productUpsert('PRODUCT_UPSERT'),
  priceUpdate('PRICE_UPDATE'),
  saleInvoice('SALE_INVOICE'),
  saleReturn('SALE_RETURN'),
  stockMovement('STOCK_MOVEMENT'),
  purchaseReceipt('PURCHASE_RECEIPT'),
  purchaseReturn('PURCHASE_RETURN'),
  transferDispatch('TRANSFER_DISPATCH'),
  transferReceive('TRANSFER_RECEIVE'),
  customerUpsert('CUSTOMER_UPSERT'),
  customerReceipt('CUSTOMER_RECEIPT'),
  employeeUpsert('EMPLOYEE_UPSERT'),
  employeeAttendance('EMPLOYEE_ATTENDANCE'),
  employeeTransaction('EMPLOYEE_TRANSACTION'),
  employeeCommissionUpsert('EMPLOYEE_COMMISSION_UPSERT'),
  loyaltyPointsUpsert('LOYALTY_POINTS_UPSERT'),
  deliveryRepUpsert('DELIVERY_REP_UPSERT'),
  deliveryAssignmentUpsert('DELIVERY_ASSIGNMENT_UPSERT');

  final String code;
  const SyncOperationType(this.code);

  static SyncOperationType fromCode(String raw) {
    for (final t in SyncOperationType.values) {
      if (t.code == raw) return t;
    }
    return SyncOperationType.productUpsert;
  }
}

enum SyncConflictResolutionStrategy {
  acceptServer('ACCEPT_SERVER'),
  applyClientOverride('APPLY_CLIENT_OVERRIDE'),
  mergedValues('MERGED_VALUES');

  final String code;
  const SyncConflictResolutionStrategy(this.code);
}

/// Defines the explicit authority, conflict detection, and resolution rules for a synchronized entity.
class EntitySyncPolicySpec {
  final String entityType;
  final String titleAr;
  final String titleEn;
  final String authorityModelAr;
  final String conflictHandlingRuleAr;
  final bool allowsBlindBalanceMerge;
  final bool allowsSilentCompletedOverwrite;

  const EntitySyncPolicySpec({
    required this.entityType,
    required this.titleAr,
    required this.titleEn,
    required this.authorityModelAr,
    required this.conflictHandlingRuleAr,
    this.allowsBlindBalanceMerge = false,
    this.allowsSilentCompletedOverwrite = false,
  });

  /// Canonical synchronization policy matrix for all BizFlow multi-branch entities.
  static const List<EntitySyncPolicySpec> canonicalPolicies = [
    EntitySyncPolicySpec(
      entityType: 'product',
      titleAr: 'المنتجات والأسعار والوحدات (Catalog & Prices)',
      titleEn: 'Products, Variants & Prices',
      authorityModelAr:
          'الخادم المركزي هو المرجع النهائي لنسخة المنتج (sync_version) على مستوى الشركة.',
      conflictHandlingRuleAr:
          'عند تعديل منتج أو سعر من فرعين مختلفين استناداً إلى نسخة قديمة (base_sync_version < server_sync_version)، يتم تسجيل تعارض (STALE_PRODUCT_VERSION_CONFLICT) دون الكتابة الصامتة، ويُحل بقرار معتمد ومُسجل في سجل التدقيق.',
    ),
    EntitySyncPolicySpec(
      entityType: 'sale',
      titleAr: 'فواتير المبيعات والمرتجعات (POS Sales & Returns)',
      titleEn: 'POS Sales & Returns',
      authorityModelAr:
          'سجل إلحاقي غير قابل للتعديل (Append-Only Ledger) مرتبط بمعرّف الجهاز المنشئ (source_device_id) ومفتاح عدم التكرار (idempotency_key).',
      conflictHandlingRuleAr:
          'يُمنع منعاً باتاً استبدال أو حذف فاتورة بيع مكتملة. أي محاولة لإرسال فاتورة بنفس المعرّف وبيانات مالية مختلفة تُرفض وتُسجل كتعارض (IMMUTABLE_COMPLETED_SALE_CONFLICT). المرتجعات تتطلب وجود الفاتورة الأصلية أولاً.',
    ),
    EntitySyncPolicySpec(
      entityType: 'stock_movement',
      titleAr: 'حركات المخزون والأرصدة (Inventory Movements)',
      titleEn: 'Inventory Movements & Stock Balances',
      authorityModelAr:
          'الأرصدة المخزنية تُشتق حصرياً من حركات المخزون الموثقة بمفاتيح عدم التكرار (Idempotent Ledger Deltas) لكل مستودع وفرع.',
      conflictHandlingRuleAr:
          'يُحظر دمج أرصدة المخزون بشكل أعمى (No Blind Stock Balance Merge). كل حركة مخزنية تُطبق مرة واحدة بالضبط عبر (company_id, idempotency_key).',
    ),
    EntitySyncPolicySpec(
      entityType: 'purchase',
      titleAr: 'فواتير المشتريات ومرتجعات الموردين (Purchases)',
      titleEn: 'Purchase Receipts & Supplier Returns',
      authorityModelAr:
          'سجل إلحاقي مرتبط بالمستودع المستلم والفرع ومفتاح عدم التكرار.',
      conflictHandlingRuleAr:
          'استلام المشتريات يولّد حركات إضافة مخزنية ذرية غير قابلة للتكرار عند إعادة المحاولة.',
    ),
    EntitySyncPolicySpec(
      entityType: 'transfer',
      titleAr: 'التحويلات المخزنية بين الفروع والمستودعات (Inter-Branch Transfers)',
      titleEn: 'Inter-Warehouse & Inter-Branch Transfers',
      authorityModelAr:
          'آلة حالة سببية من مرحلتين: إرسال من المستودع المصدّر (TRANSFER_DISPATCH) ثم تأكيد استلام في المستودع المستقبِل (TRANSFER_RECEIVE).',
      conflictHandlingRuleAr:
          'إذا وصلت عملية استلام التحويل قبل عملية الإرسال بسبب عدم انتظام الشبكة، يعيد الخادم حالة انتظار سببية قابلة لإعادة المحاولة (DEPENDENCY_MISSING_RETRYABLE) حتى يصل الإرسال أولاً.',
    ),
    EntitySyncPolicySpec(
      entityType: 'customer',
      titleAr: 'العملاء والبيع الآجل وسندات القبض (Customers & Receivables)',
      titleEn: 'Customers, Credit Sales & Receipts',
      authorityModelAr:
          'بيانات العميل الرئيسية والحد الائتماني تخضع لنسخة المزامنة (sync_version)، بينما سندات القبض وحركات الذمم إلحاقية ومحمية بمفتاح عدم التكرار.',
      conflictHandlingRuleAr:
          'لا يتم استبدال رصيد العميل بشكل أعمى؛ يُشتق الرصيد من الفواتير الآجلة وسندات القبض الموثقة بمفاتيح عدم التكرار.',
    ),
    EntitySyncPolicySpec(
      entityType: 'employee',
      titleAr: 'الموظفون والحضور والسلفيات والرواتب (Employees & Payroll)',
      titleEn: 'Employees, Attendance, Advances & Payroll',
      authorityModelAr:
          'بيانات الموظفين والحضور ومسيرات الرواتب والسلفيات مرتبطة بالشركة والفرع ومحمية بمفاتيح عدم التكرار.',
      conflictHandlingRuleAr:
          'حركات صرف الرواتب والسلف غير قابلة للتعديل أو التكرار، وتُطبق مرة واحدة بالضبط على رصيد سلفة الموظف.',
    ),
  ];
}

class RegisteredDeviceEntity {
  final String deviceId;
  final String companyId;
  final String branchId;
  final String deviceName;
  final String platform;
  final String appVersion;
  final String serverBaseUrl;
  final String status; // 'ACTIVE' or 'REVOKED'
  final String registeredByUserId;
  final String? revokedByUserId;
  final String? revocationReason;
  final int? revokedAtMs;
  final int lastPullSequence;
  final int? lastSyncAtMs;
  final int createdAtMs;
  final int updatedAtMs;

  const RegisteredDeviceEntity({
    required this.deviceId,
    required this.companyId,
    required this.branchId,
    required this.deviceName,
    required this.platform,
    required this.appVersion,
    required this.serverBaseUrl,
    required this.status,
    required this.registeredByUserId,
    this.revokedByUserId,
    this.revocationReason,
    this.revokedAtMs,
    required this.lastPullSequence,
    this.lastSyncAtMs,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  bool get isActive => status == 'ACTIVE';
  bool get isRevoked => status == 'REVOKED';
}

class SyncOutboxOperationEntity {
  final String operationId;
  final String idempotencyKey;
  final String companyId;
  final String branchId;
  final String sourceDeviceId;
  final String actorUserId;
  final String entityType;
  final String entityId;
  final SyncOperationType operationType;
  final int baseSyncVersion;
  final int? appliedSyncVersion;
  final Map<String, dynamic> payload;
  final SyncOutboxStatus status;
  final int retryCount;
  final int? nextRetryAtMs;
  final int clientCreatedAtMs;
  final int? serverReceivedAtMs;
  final int? serverSequence;
  final String? lastErrorCode;
  final String? lastErrorMessage;
  final int updatedAtMs;

  const SyncOutboxOperationEntity({
    required this.operationId,
    required this.idempotencyKey,
    required this.companyId,
    required this.branchId,
    required this.sourceDeviceId,
    required this.actorUserId,
    required this.entityType,
    required this.entityId,
    required this.operationType,
    required this.baseSyncVersion,
    this.appliedSyncVersion,
    required this.payload,
    required this.status,
    required this.retryCount,
    this.nextRetryAtMs,
    required this.clientCreatedAtMs,
    this.serverReceivedAtMs,
    this.serverSequence,
    this.lastErrorCode,
    this.lastErrorMessage,
    required this.updatedAtMs,
  });
}

class SyncConflictEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String sourceDeviceId;
  final String operationId;
  final String entityType;
  final String entityId;
  final String conflictCode;
  final int baseSyncVersion;
  final int serverSyncVersion;
  final Map<String, dynamic> clientPayload;
  final Map<String, dynamic> serverPayload;
  final String status; // 'OPEN' or 'RESOLVED'
  final String? resolutionStrategy;
  final String? resolvedByUserId;
  final String? resolutionNotes;
  final int clientCreatedAtMs;
  final int detectedAtMs;
  final int? resolvedAtMs;

  const SyncConflictEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.sourceDeviceId,
    required this.operationId,
    required this.entityType,
    required this.entityId,
    required this.conflictCode,
    required this.baseSyncVersion,
    required this.serverSyncVersion,
    required this.clientPayload,
    required this.serverPayload,
    required this.status,
    this.resolutionStrategy,
    this.resolvedByUserId,
    this.resolutionNotes,
    required this.clientCreatedAtMs,
    required this.detectedAtMs,
    this.resolvedAtMs,
  });

  bool get isOpen => status == 'OPEN';
}

class SyncCycleSummary {
  final String companyId;
  final String deviceId;
  final int recoveredInFlightCount;
  final int pushedCount;
  final int ackedCount;
  final int idempotentReplayCount;
  final int conflictCount;
  final int retryScheduledCount;
  final int rejectedPermanentCount;
  final int pulledEventsAppliedCount;
  final int newServerWatermark;
  final int completedAtMs;

  const SyncCycleSummary({
    required this.companyId,
    required this.deviceId,
    required this.recoveredInFlightCount,
    required this.pushedCount,
    required this.ackedCount,
    required this.idempotentReplayCount,
    required this.conflictCount,
    required this.retryScheduledCount,
    required this.rejectedPermanentCount,
    required this.pulledEventsAppliedCount,
    required this.newServerWatermark,
    required this.completedAtMs,
  });
}

class SyncDiagnosticsSummary {
  final String companyId;
  final RegisteredDeviceEntity? activeDevice;
  final List<RegisteredDeviceEntity> registeredDevices;
  final int pendingOutboxCount;
  final int retryScheduledCount;
  final int inFlightCount;
  final int ackedOutboxCount;
  final int openConflictsCount;
  final int rejectedPermanentCount;
  final int lastPullSequenceWatermark;
  final int? lastSuccessfulSyncAtMs;
  final List<SyncOutboxOperationEntity> recentOutboxOperations;
  final List<SyncConflictEntity> openConflicts;
  final List<EntitySyncPolicySpec> entityPolicies;

  const SyncDiagnosticsSummary({
    required this.companyId,
    this.activeDevice,
    required this.registeredDevices,
    required this.pendingOutboxCount,
    required this.retryScheduledCount,
    required this.inFlightCount,
    required this.ackedOutboxCount,
    required this.openConflictsCount,
    required this.rejectedPermanentCount,
    required this.lastPullSequenceWatermark,
    this.lastSuccessfulSyncAtMs,
    required this.recentOutboxOperations,
    required this.openConflicts,
    this.entityPolicies = EntitySyncPolicySpec.canonicalPolicies,
  });
}
