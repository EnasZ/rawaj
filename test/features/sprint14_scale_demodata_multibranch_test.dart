import 'package:flutter_test/flutter_test.dart';
import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/exceptions.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/multi_branch_policy_entity.dart';
import 'package:bizflow/features/demo_data/application/demo_data_manager_service.dart';
import 'package:bizflow/features/electronic_scale/application/scale_service.dart';
import 'package:bizflow/features/electronic_scale/data/adapters/scale_protocol_parser.dart';
import 'package:bizflow/features/electronic_scale/domain/entities/scale_entities.dart';

void main() {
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

    test('Seeds 5 branches, 4 warehouses, 160 products, 110 sales, 55 purchases, 55 customers, 32 suppliers, 18 employees and preserves real data on reset', () {
      // Insert a real user business company first
      final now = DateTime.now().millisecondsSinceEpoch;
      db.rawDb.execute(
        '''
        INSERT INTO companies (id, code, name_ar, name_en, base_currency, is_active, created_at, updated_at)
        VALUES ('real-company-99', 'REAL-99', 'شركة الأعمال الحقيقية', 'Real Business Co', 'SAR', 1, ?, ?)
        ''',
        [now, now],
      );

      final stats = demoService.seedDemoData();
      expect(stats.isDemoDataInstalled, isTrue);
      expect(stats.branchesCount, greaterThanOrEqualTo(5));
      expect(stats.warehousesCount, greaterThanOrEqualTo(3));
      expect(stats.categoriesCount, greaterThanOrEqualTo(15));
      expect(stats.productsCount, greaterThanOrEqualTo(150));
      expect(stats.weighedProductsCount, greaterThanOrEqualTo(25));
      expect(stats.salesInvoicesCount, greaterThanOrEqualTo(100));
      expect(stats.purchaseInvoicesCount, greaterThanOrEqualTo(50));
      expect(stats.customersCount, greaterThanOrEqualTo(50));
      expect(stats.suppliersCount, greaterThanOrEqualTo(30));
      expect(stats.employeesCount, greaterThanOrEqualTo(15));

      // Verify idempotency: calling seedDemoData() again does not duplicate records
      final secondStats = demoService.seedDemoData();
      expect(secondStats.productsCount, stats.productsCount);
      expect(secondStats.salesInvoicesCount, stats.salesInvoicesCount);

      // Reset demo data and verify real-company-99 is 100% untouched
      final resetStats = demoService.resetDemoData();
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
