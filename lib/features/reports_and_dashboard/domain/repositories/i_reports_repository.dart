import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/entities/report_entities.dart';

/// Repository contract for Sprint 8 Business Reports & Dashboard.
abstract class IReportsRepository {
  /// Generates the complete, reconciled 12-report bundle for the requested filter.
  ///
  /// Enforces:
  /// - Company isolation (`accessContext.actorCompanyId == filter.companyId`)
  /// - Branch authorization (`accessContext.canAccessBranch(filter.branchId)`)
  /// - Role permission check (`PermissionKeys.accountingViewReports`)
  Future<Either<Failure, ComprehensiveBusinessReportBundle>>
      generateComprehensiveReportBundle({
    required AccessContext accessContext,
    required ReportFilterQuery filter,
  });

  /// Returns the documented costing method metadata used across inventory & profit reports.
  CostingMethodDocumentation getCostingMethodDocumentation();
}
