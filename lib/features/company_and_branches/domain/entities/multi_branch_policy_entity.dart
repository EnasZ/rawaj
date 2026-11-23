import 'package:bizflow/core/error/exceptions.dart';
import 'package:bizflow/core/security/permission_guard.dart';

/// Scope mode for viewing and operating across branches in RAWAJ.
enum BranchVisibilityScopeMode {
  allBranchesConsolidated('ALL_BRANCHES', 'جميع الفروع — عرض موحد للشركة (Consolidated)'),
  mainBranchOnly('MAIN_BRANCH', 'الفرع الرئيسي — الإدارة العامة فقط (Main HQ)'),
  specificBranch('SPECIFIC_BRANCH', 'فرع محدد (Specific Branch)');

  const BranchVisibilityScopeMode(this.code, this.labelAr);
  final String code;
  final String labelAr;
}

/// Configurable policy defining shared vs. branch-specific master data and operational rules.
class MultiBranchMasterDataPolicy {
  const MultiBranchMasterDataPolicy({
    this.shareProductCatalogAcrossBranches = true,
    this.shareCategoriesAndUnitsAcrossBranches = true,
    this.shareCustomersAcrossBranches = true,
    this.shareSuppliersAcrossBranches = true,
    this.requireApprovalForInterBranchTransfers = true,
    this.allowPartialInterBranchTransferReceipt = true,
  });

  /// Always shared across the company to guarantee unified SKU/Barcode integrity.
  final bool shareProductCatalogAcrossBranches;
  final bool shareCategoriesAndUnitsAcrossBranches;

  /// Configurable per company: whether customers and their credit limits are shared across all branches or scoped per branch.
  final bool shareCustomersAcrossBranches;

  /// Configurable per company: whether suppliers are shared across all branches.
  final bool shareSuppliersAcrossBranches;

  /// Whether inter-branch transfers require an explicit approval step before dispatch.
  final bool requireApprovalForInterBranchTransfers;

  /// Whether destination branch can record partial receipt and log discrepancy quantity.
  final bool allowPartialInterBranchTransferReceipt;

  /// Strictly branch-specific operational domains (never shared across branches).
  static const List<String> strictlyBranchSpecificEntities = [
    'stock_balances (أرصدة المخزون لكل فرع ومستودع)',
    'sales_invoices (فواتير المبيعات ونقاط البيع)',
    'purchase_invoices (فواتير المشتريات الفرعية)',
    'cash_shifts & cashboxes (الورديات والخزائن النقدية)',
    'expenses (المصروفات اليومية التشغيلة)',
    'employee_attendance (حضور وانصراف موظفي الفرع)',
  ];

  MultiBranchMasterDataPolicy copyWith({
    bool? shareCustomersAcrossBranches,
    bool? shareSuppliersAcrossBranches,
    bool? requireApprovalForInterBranchTransfers,
    bool? allowPartialInterBranchTransferReceipt,
  }) {
    return MultiBranchMasterDataPolicy(
      shareCustomersAcrossBranches:
          shareCustomersAcrossBranches ?? this.shareCustomersAcrossBranches,
      shareSuppliersAcrossBranches:
          shareSuppliersAcrossBranches ?? this.shareSuppliersAcrossBranches,
      requireApprovalForInterBranchTransfers:
          requireApprovalForInterBranchTransfers ??
              this.requireApprovalForInterBranchTransfers,
      allowPartialInterBranchTransferReceipt:
          allowPartialInterBranchTransferReceipt ??
              this.allowPartialInterBranchTransferReceipt,
    );
  }
}

/// Resolved branch filter for SQL queries and repository methods.
class ResolvedBranchFilter {
  const ResolvedBranchFilter({
    required this.scopeMode,
    required this.companyId,
    required this.effectiveBranchIds,
    this.selectedSingleBranchId,
  });

  final BranchVisibilityScopeMode scopeMode;
  final String companyId;

  /// List of branch IDs included in the current view.
  /// For Owner in `allBranchesConsolidated`, includes all company branch IDs.
  /// For a specific branch or restricted branch user, includes only authorized branch ID(s).
  final List<String> effectiveBranchIds;

  final String? selectedSingleBranchId;

  bool get isConsolidatedAllBranches =>
      scopeMode == BranchVisibilityScopeMode.allBranchesConsolidated;
}

/// Domain resolver enforcing branch visibility rules for Owner vs. Branch Manager/Cashier/Warehouse Keeper.
abstract final class MultiBranchScopeResolver {
  /// Resolves and validates a requested branch visibility scope against [accessContext].
  ///
  /// Throws [UnauthorizedAccessException] if:
  /// - A non-owner attempts to request `allBranchesConsolidated` (`ALL_BRANCHES`)
  /// - A non-owner attempts to view or operate on a branch outside `accessContext.allowedBranchIds`.
  static ResolvedBranchFilter resolveScope({
    required UserAccessContext accessContext,
    required BranchVisibilityScopeMode requestedMode,
    required List<String> allCompanyBranchIds,
    required String mainBranchId,
    String? requestedBranchId,
  }) {
    if (requestedMode == BranchVisibilityScopeMode.allBranchesConsolidated) {
      if (!accessContext.isOwner) {
        throw const UnauthorizedAccessException(
          'عرض جميع الفروع الموحد (Consolidated All-Branches) متاح للمالك فقط — صلاحيتك مقيدة بالفرع المعين لك.',
        );
      }
      return ResolvedBranchFilter(
        scopeMode: BranchVisibilityScopeMode.allBranchesConsolidated,
        companyId: accessContext.companyId,
        effectiveBranchIds: List<String>.unmodifiable(allCompanyBranchIds),
      );
    }

    if (requestedMode == BranchVisibilityScopeMode.mainBranchOnly) {
      AuthorizationGuard.enforceBranchAccess(
        accessContext,
        targetCompanyId: accessContext.companyId,
        targetBranchId: mainBranchId,
      );
      return ResolvedBranchFilter(
        scopeMode: BranchVisibilityScopeMode.mainBranchOnly,
        companyId: accessContext.companyId,
        effectiveBranchIds: [mainBranchId],
        selectedSingleBranchId: mainBranchId,
      );
    }

    final targetBranchId = requestedBranchId ?? mainBranchId;
    AuthorizationGuard.enforceBranchAccess(
      accessContext,
      targetCompanyId: accessContext.companyId,
      targetBranchId: targetBranchId,
    );
    return ResolvedBranchFilter(
      scopeMode: BranchVisibilityScopeMode.specificBranch,
      companyId: accessContext.companyId,
      effectiveBranchIds: [targetBranchId],
      selectedSingleBranchId: targetBranchId,
    );
  }

  /// Checks whether [accessContext] is authorized to operate on [targetBranchId].
  static bool canOperateOnBranch({
    required UserAccessContext accessContext,
    required String targetBranchId,
  }) {
    return accessContext.canAccessBranch(targetBranchId);
  }
}
