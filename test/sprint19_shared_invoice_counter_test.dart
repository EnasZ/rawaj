import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/database/invoice_number_allocator.dart';
import 'package:bizflow/core/security/password_hasher.dart';
import 'package:bizflow/features/company_and_branches/data/repositories/company_repository_impl.dart';
import 'package:bizflow/features/company_and_branches/domain/usecases/create_initial_company_usecase.dart';

/// Proves the offline invoice counter is one series per device, shared by every
/// numbered document: the same allocator instance is what both the POS
/// repository and the purchases repository call.
void main() {
  late AppDatabase db;
  late String companyId;
  late String branchId;
  late int now;

  setUp(() async {
    db = AppDatabase.forTesting();
    const hasher = PasswordHasher();
    final setup = CreateInitialCompanyUseCase(CompanyRepositoryImpl(db), hasher);
    final bundle = (await setup.execute(
      companyCode: 'COMP-NUM-A',
      companyNameAr: 'شركة الترقيم',
      baseCurrency: 'EGP',
      allowNegativeStock: true,
      mainBranchNameAr: 'الفرع الرئيسي',
      invoicePrefix: 'RYD',
      defaultWarehouseNameAr: 'المخزن الرئيسي',
      adminUsername: 'owner_num_a',
      adminFullName: 'مدير الترقيم',
      adminPassword: 'Password123!',
    ))
        .getRight()
        .toNullable()!;
    companyId = bundle.company.id;
    branchId = bundle.mainBranch.id;
    now = DateTime.now().millisecondsSinceEpoch;
  });

  tearDown(() async {
    await db.close();
  });

  test('consecutive documents draw from one advancing counter', () async {
    final allocator = DeviceInvoiceNumberAllocator(db);

    final first = await allocator.nextNumber(
      companyId: companyId,
      branchId: branchId,
      branchPrefix: 'RYD',
      timestamp: now,
    );
    final second = await allocator.nextNumber(
      companyId: companyId,
      branchId: branchId,
      branchPrefix: 'RYD',
      timestamp: now,
    );
    final third = await allocator.nextNumber(
      companyId: companyId,
      branchId: branchId,
      branchPrefix: 'RYD',
      timestamp: now,
    );

    expect(first, 'RYD-000001');
    expect(second, 'RYD-000002');
    expect(third, 'RYD-000003');

    final rows = await db.customSelect(
      'SELECT device_id, last_number FROM device_invoice_sequences WHERE company_id = ?;',
      variables: [Variable.withString(companyId)],
    ).get();
    expect(rows.length, 1, reason: 'one counter per device, not per document type');
    expect(rows.first.read<int>('last_number'), 3);
    // No registered device in this test, so the local counter key is used.
    expect(rows.first.read<String>('device_id'), 'LOCAL');
  });

  test('a registered device prefix is used and the counter keeps advancing',
      () async {
    await db.customStatement(
      '''
      INSERT INTO registered_devices (
        device_id, company_id, branch_id, device_name, platform, app_version,
        server_base_url, invoice_prefix, status, registered_by_user_id,
        last_pull_sequence, created_at, updated_at
      ) VALUES ('dev-9', ?, ?, 'كاشير 1', 'WINDOWS', ?, 'https://sync.example', 'DEV9', 'ACTIVE', 'usr-1', 0, ?, ?);
      ''',
      [companyId, branchId, AppConstants.appVersion, now, now],
    );

    final allocator = DeviceInvoiceNumberAllocator(db);
    final first = await allocator.nextNumber(
      companyId: companyId,
      branchId: branchId,
      branchPrefix: 'RYD',
      timestamp: now,
    );
    final second = await allocator.nextNumber(
      companyId: companyId,
      branchId: branchId,
      branchPrefix: 'RYD',
      timestamp: now,
    );

    expect(first, 'DEV9-000001');
    expect(second, 'DEV9-000002');

    final rows = await db.customSelect(
      'SELECT device_id FROM device_invoice_sequences WHERE company_id = ?;',
      variables: [Variable.withString(companyId)],
    ).get();
    expect(rows.length, 1);
    expect(rows.first.read<String>('device_id'), 'dev-9');
  });
}
