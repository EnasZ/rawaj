import 'package:fpdart/fpdart.dart';

import 'package:rawaj/core/error/failures.dart';
import 'package:rawaj/core/security/permission_guard.dart';
import 'package:rawaj/features/reports_and_dashboard/domain/entities/report_entities.dart';
import 'package:rawaj/features/reports_and_dashboard/domain/repositories/i_reports_repository.dart';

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
