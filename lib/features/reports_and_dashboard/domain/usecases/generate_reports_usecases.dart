import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/entities/report_entities.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/repositories/i_reports_repository.dart';

class GenerateComprehensiveReportBundleUseCase {
  final IReportsRepository _repository;

  const GenerateComprehensiveReportBundleUseCase(this._repository);

  Future<Either<Failure, ComprehensiveBusinessReportBundle>> call({
    required AccessContext accessContext,
    required ReportFilterQuery filter,
  }) {
    return _repository.generateComprehensiveReportBundle(
      accessContext: accessContext,
      filter: filter,
    );
  }
}
