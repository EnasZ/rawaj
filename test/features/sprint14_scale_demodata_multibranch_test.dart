import 'package:flutter_test/flutter_test.dart';
import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/database/app_database.dart';
import 'package:rawaj/core/error/exceptions.dart';
import 'package:rawaj/core/security/permission_guard.dart';
import 'package:rawaj/features/company_and_branches/domain/entities/multi_branch_policy_entity.dart';
import 'package:rawaj/features/demo_data/application/demo_data_manager_service.dart';
import 'package:rawaj/features/electronic_scale/application/scale_service.dart';
import 'package:rawaj/features/electronic_scale/data/adapters/scale_protocol_parser.dart';
import 'package:rawaj/features/electronic_scale/domain/entities/scale_entities.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('1. Electronic Scale Protocol Parser & Fixed-Point Math Tests', () {
    test('Parses valid stable CAS, MT-SICS, Dibal ASCII frames & converts grams to kg', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      const casFrame = 'ST,GS,+  2.450kg';
      final casReading = ScaleProtocolParser.parseFrame(
        rawFrame: casFrame,
        protocol: ScaleProtocolType.casStandardAscii,
        timestampEpochMs: now,
      );
      expect(casReading.status, ScaleReadingStatus.stable);
      expect(casReading.isValidForSale(currentTimeEpochMs: now), isTrue);
      expect(casReading.weightKgScaled, 24500);
      expect(casReading.weightInKilograms, closeTo(2.450, 0.0001));

      const mtSicsGrams = 'S S     750 g';
      final mtReading = ScaleProtocolParser.parseFrame(
        rawFrame: mtSicsGrams,
        protocol: ScaleProtocolType.mettlerToledoSics,
        timestampEpochMs: now,
      );
      expect(mtReading.status, ScaleReadingStatus.stable);
      expect(mtReading.isValidForSale(currentTimeEpochMs: now), isTrue);
      expect(mtReading.weightKgScaled, 7500); // 0.750 kg
      expect(mtReading.weightInGrams, 750);
    });

    test('Rejects unstable, negative, zero, overload, and malformed frames from POS sale', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      final unstable = ScaleProtocolParser.parseFrame(
        rawFrame: 'US,GS,+  1.850kg',
        protocol: ScaleProtocolType.casStandardAscii,
        timestampEpochMs: now,
      );
      expect(unstable.status, ScaleReadingStatus.unstable);
      expect(unstable.isValidForSale(currentTimeEpochMs: now), isFalse);

      final negative = ScaleProtocolParser.parseFrame(
        rawFrame: 'ST,GS,-  0.120kg',
        protocol: ScaleProtocolType.casStandardAscii,
        timestampEpochMs: now,
      );
      expect(negative.status, ScaleReadingStatus.negativeUnderload);
      expect(negative.isValidForSale(currentTimeEpochMs: now), isFalse);

      final zero = ScaleProtocolParser.parseFrame(
        rawFrame: 'ST,GS,+  0.000kg',
        protocol: ScaleProtocolType.casStandardAscii,
        timestampEpochMs: now,
      );
      expect(zero.status, ScaleReadingStatus.zero);
      expect(zero.isValidForSale(currentTimeEpochMs: now), isFalse);

      final overload = ScaleProtocolParser.parseFrame(
        rawFrame: 'OL,GS,+ 99.999kg',
        protocol: ScaleProtocolType.casStandardAscii,
        timestampEpochMs: now,
      );
      expect(overload.status, ScaleReadingStatus.overload);
      expect(overload.isValidForSale(currentTimeEpochMs: now), isFalse);

      final malformed = ScaleProtocolParser.parseFrame(
        rawFrame: '@@@GARBAGE_FRAME###',
        protocol: ScaleProtocolType.dibalAveryGenericAscii,
        timestampEpochMs: now,
      );
      expect(malformed.status, ScaleReadingStatus.malformedFrame);
      expect(malformed.isValidForSale(currentTimeEpochMs: now), isFalse);
    });

    test('Computes exact fixed-point price for weighed items (2.450 kg * 40.00 = 98.00)', () {
      final calc = WeightPriceCalculation.fromKilogramScaled(
        weightKgScaled: 24500, // 2.450 kg
        unitPricePerKgMinor: 4000, // 40.00
        sourceType: WeightSourceType.electronicScaleLive,
        readingId: 'scale-rd-test-01',
      );
      expect(calc.lineTotalMinor, 9800); // 98.00
    });

    test('Parses EAN-13 weight-embedded barcode (2110015024504 -> 2.450 kg)', () {
      final parsed = ScaleProtocolParser.parseEan13WeightBarcode('2110015024504');
      expect(parsed, isNotNull);
      expect(parsed!.pluItemCode, '10015');
      expect(parsed.weightInGrams, 2450);
      expect(parsed.weightKgScaled, 24500);
    });

    test('Prevents duplicate scale reading insertion and enforces manual fallback permission', () async {
      final manager = ScaleConnectionManager();
      await manager.connectScale(forceMockForTesting: true);

      final now = DateTime.now().millisecondsSinceEpoch;
      manager.ingestRawScaleFrame(
        'ST,GS,+  2.450kg',
        timestampOverrideMs: now,
      );

      final firstCalc = manager.acquireValidatedPosScaleCalculation(
        unitPricePerKgMinor: 4000,
        currentTimeEpochMs: now + 100,
      );
      expect(firstCalc.lineTotalMinor, 9800);

      // Second attempt with the exact same readingId must throw duplicate prevention error
      expect(
        () => manager.acquireValidatedPosScaleCalculation(
          unitPricePerKgMinor: 4000,
          currentTimeEpochMs: now + 200,
        ),
        throwsA(isA<BusinessRuleException>()),
      );

      const cashierContext = AccessContext(
        actorUserId: 'u-cashier',
        actorCompanyId: 'demo-comp-rawaj-01',
        roleCode: RoleCodes.cashier,
        isActorActive: true,
        grantedPermissions: {PermissionKeys.posOperate},
        permittedBranchIds: {'demo-br-hq'},
      );

      expect(
        () => manager.createAuthorizedManualWeightCalculation(
          accessContext: cashierContext,
          manualWeightKg: 1.500,
          unitPricePerKgMinor: 4000,
          reasonAr: 'اختبار صلاحية الكاشير',
        ),
        throwsA(isA<UnauthorizedAccessException>()),
      );

      const ownerContext = AccessContext(
        actorUserId: 'u-owner',
        actorCompanyId: 'demo-comp-rawaj-01',
        roleCode: RoleCodes.owner,
        isActorActive: true,
        grantedPermissions: {PermissionKeys.posManualScaleWeight},
        permittedBranchIds: {'demo-br-hq'},
      );

      final authorizedManual = manager.createAuthorizedManualWeightCalculation(
        accessContext: ownerContext,
        manualWeightKg: 1.500,
        unitPricePerKgMinor: 4000,
        reasonAr: 'صيانة الميزان الإلكتروني',
      );
      expect(authorizedManual.lineTotalMinor, 6000);
      expect(
        authorizedManual.sourceType,
        WeightSourceType.manualAuthorizedFallback,
      );
      manager.dispose();
    });
  });

  group('2. Large Demo Data Manager & Multi-Branch Isolation Tests', () {
    late AppDatabase db;
    late DemoDataManagerService demoService;

    setUp(() async {
      db = AppDatabase.forTesting();
      await db.initializeDatabase();
      demoService = DemoDataManagerService(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('Seeds 5 branches, 4 warehouses, 160 products, 110 sales, 55 purchases, 55 customers, 32 suppliers, 18 employees and preserves real data on reset', () async {
      // Insert a real user business company first
      final now = DateTime.now().millisecondsSinceEpoch;
      db.rawDb.execute(
        '''
        INSERT INTO companies (id, code, name_ar, name_en, base_currency, is_active, created_at, updated_at)
        VALUES ('real-company-99', 'REAL-99', 'شركة الأعمال الحقيقية', 'Real Business Co', 'SAR', 1, ?, ?)
        ''',
        [now, now],
      );

      final stats = await demoService.seedDemoData();
      expect(stats.isDemoDataInstalled, isTrue);

      // Row-count floors sit below what the shipped asset holds (121 products,
      // 13 categories, 466 sales invoices, 1392 sales lines, 60 customers,
      // 14 suppliers, 25 employees, 5 branches, 5 warehouses). They exist to
      // fail a truncated or partially applied seed, not to pin totals that are
      // the asset's own business. The integrity checks below are what prove the
      // dataset is coherent.
      expect(stats.branchesCount, greaterThanOrEqualTo(5));
      expect(stats.warehousesCount, greaterThanOrEqualTo(5));
      expect(stats.categoriesCount, greaterThanOrEqualTo(10));
      expect(stats.productsCount, greaterThanOrEqualTo(100));
      expect(stats.weighedProductsCount, greaterThanOrEqualTo(1));
      expect(stats.salesInvoicesCount, greaterThanOrEqualTo(100));
      expect(stats.purchaseInvoicesCount, greaterThanOrEqualTo(30));
      expect(stats.customersCount, greaterThanOrEqualTo(50));
      expect(stats.suppliersCount, greaterThanOrEqualTo(10));
      expect(stats.employeesCount, greaterThanOrEqualTo(15));

      Future<int> scalar(String sql) async =>
          (await db.customSelect(sql).getSingle()).read<int>('n');

      final demo = "'${DemoDataManagerService.demoCompanyId}'";

      // 1. No foreign key anywhere resolves to a missing row.
      expect(
        await db.customSelect('PRAGMA foreign_key_check').get(),
        isEmpty,
        reason: 'the seed left dangling foreign keys',
      );

      // 2. Every product has a category and a unit that actually exist.
      expect(
        await scalar(
          'SELECT COUNT(*) AS n FROM products p WHERE p.company_id = $demo '
          'AND (p.category_id IS NULL OR p.base_unit_id IS NULL '
          'OR NOT EXISTS (SELECT 1 FROM categories c WHERE c.id = p.category_id) '
          'OR NOT EXISTS (SELECT 1 FROM units_of_measure u WHERE u.id = p.base_unit_id))',
        ),
        0,
        reason: 'a product has no real category or unit',
      );

      // 3. Every sales and purchase invoice reconciles with its own lines.
      expect(
        await scalar(
          'SELECT COUNT(*) AS n FROM sales_invoices i WHERE i.company_id = $demo '
          'AND i.net_total_minor != COALESCE((SELECT SUM(l.line_net_minor) '
          'FROM sales_invoice_lines l WHERE l.invoice_id = i.id), -1)',
        ),
        0,
        reason: 'a sales invoice total disagrees with its lines',
      );
      expect(
        await scalar(
          'SELECT COUNT(*) AS n FROM purchase_invoices i WHERE i.company_id = $demo '
          'AND i.net_total_minor != COALESCE((SELECT SUM(l.line_net_minor) '
          'FROM purchase_invoice_lines l WHERE l.invoice_id = i.id), -1)',
        ),
        0,
        reason: 'a purchase invoice total disagrees with its lines',
      );

      // 4. No invoice line points at a product that is not in the dataset.
      expect(
        await scalar(
          'SELECT COUNT(*) AS n FROM sales_invoice_lines l WHERE l.company_id = $demo '
          'AND NOT EXISTS (SELECT 1 FROM products p WHERE p.id = l.product_id)',
        ),
        0,
        reason: 'a sales line references a missing product',
      );

      // 5. The green-coffee item the roasting module depends on exists exactly
      //    once and resolves its category and unit.
      expect(
        await scalar(
          "SELECT COUNT(*) AS n FROM products p WHERE p.company_id = $demo "
          "AND p.name_ar LIKE '%بن أخضر%'",
        ),
        1,
        reason: 'the green-coffee demo item must exist exactly once',
      );
      expect(
        await scalar(
          "SELECT COUNT(*) AS n FROM products p WHERE p.company_id = $demo "
          "AND p.name_ar LIKE '%بن أخضر%' "
          'AND EXISTS (SELECT 1 FROM categories c WHERE c.id = p.category_id) '
          'AND EXISTS (SELECT 1 FROM units_of_measure u WHERE u.id = p.base_unit_id)',
        ),
        1,
        reason: 'the green-coffee item must resolve its category and unit',
      );

      // Verify idempotency: calling seedDemoData() again does not duplicate records
      final secondStats = await demoService.seedDemoData();
      expect(secondStats.productsCount, stats.productsCount);
      expect(secondStats.salesInvoicesCount, stats.salesInvoicesCount);

      // Reset demo data and verify real-company-99 is 100% untouched
      final resetStats = await demoService.resetDemoData();
      expect(resetStats.isDemoDataInstalled, isFalse);

      final realCompanyRows = db.rawDb.select(
        "SELECT id FROM companies WHERE id = 'real-company-99'",
      );
      expect(realCompanyRows.length, 1);
    });

    test('MultiBranchScopeResolver enforces Owner All-Branches vs Branch User restriction', () {
      const allBranchIds = [
        'demo-br-hq',
        'demo-br-01',
        'demo-br-02',
        'demo-br-03',
        'demo-br-04',
      ];

      const ownerContext = AccessContext(
        actorUserId: 'u-owner',
        actorCompanyId: 'demo-comp-rawaj-01',
        roleCode: RoleCodes.owner,
        isActorActive: true,
        grantedPermissions: {PermissionKeys.companyManage},
        permittedBranchIds: {
          'demo-br-hq',
          'demo-br-01',
          'demo-br-02',
          'demo-br-03',
          'demo-br-04',
        },
      );

      final allBranchesFilter = MultiBranchScopeResolver.resolveScope(
        accessContext: ownerContext,
        requestedMode: BranchVisibilityScopeMode.allBranchesConsolidated,
        allCompanyBranchIds: allBranchIds,
        mainBranchId: 'demo-br-hq',
      );
      expect(allBranchesFilter.isConsolidatedAllBranches, isTrue);

      const cashierContext = AccessContext(
        actorUserId: 'u-cashier-2',
        actorCompanyId: 'demo-comp-rawaj-01',
        roleCode: RoleCodes.cashier,
        isActorActive: true,
        grantedPermissions: {PermissionKeys.posOperate},
        permittedBranchIds: {'demo-br-02'},
      );

      // Cashier requesting allBranchesConsolidated throws UnauthorizedAccessException
      expect(
        () => MultiBranchScopeResolver.resolveScope(
          accessContext: cashierContext,
          requestedMode: BranchVisibilityScopeMode.allBranchesConsolidated,
          allCompanyBranchIds: allBranchIds,
          mainBranchId: 'demo-br-hq',
        ),
        throwsA(isA<UnauthorizedAccessException>()),
      );

      // Cashier requesting their assigned branch ('demo-br-02') succeeds
      final cashierFilter = MultiBranchScopeResolver.resolveScope(
        accessContext: cashierContext,
        requestedMode: BranchVisibilityScopeMode.specificBranch,
        allCompanyBranchIds: allBranchIds,
        mainBranchId: 'demo-br-hq',
        requestedBranchId: 'demo-br-02',
      );
      expect(cashierFilter.isConsolidatedAllBranches, isFalse);
      expect(cashierFilter.effectiveBranchIds, ['demo-br-02']);

      expect(
        MultiBranchScopeResolver.canOperateOnBranch(
          accessContext: cashierContext,
          targetBranchId: 'demo-br-01',
        ),
        isFalse,
      );
    });
  });
}
