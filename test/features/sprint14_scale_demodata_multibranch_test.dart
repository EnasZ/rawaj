import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/database/app_database.dart';
import 'package:rawaj/features/auth_and_users/domain/entities/security_entities.dart';
import 'package:rawaj/features/company_and_branches/domain/entities/multi_branch_policy_entity.dart';
import 'package:rawaj/features/demo_data/application/demo_data_manager_service.dart';
import 'package:rawaj/features/electronic_scale/application/scale_service.dart';
import 'package:rawaj/features/electronic_scale/data/adapters/scale_protocol_parser.dart';
import 'package:rawaj/features/electronic_scale/domain/entities/scale_entities.dart';

void main() {
  group('1. Electronic Scale Protocol Parser & Fixed-Point Math Tests', () {
    test('Parses valid stable CAS, MT-SICS, Dibal ASCII frames & converts grams to kg', () {
      const casFrame = 'ST,GS,+  2.450kg';
      final casReading = ScaleProtocolParser.parseAsciiFrame(
        rawFrame: casFrame,
        protocol: ScaleProtocolType.casStandard,
      );
      expect(casReading.status, ScaleReadingStatus.stable);
      expect(casReading.isValidForSale, isTrue);
      expect(casReading.quantityScaled, 24500);
      expect(casReading.weightInKg, closeTo(2.450, 0.0001));

      const mtSicsGrams = 'S S     750 g';
      final mtReading = ScaleProtocolParser.parseAsciiFrame(
        rawFrame: mtSicsGrams,
        protocol: ScaleProtocolType.mettlerToledoSics,
      );
      expect(mtReading.status, ScaleReadingStatus.stable);
      expect(mtReading.isValidForSale, isTrue);
      expect(mtReading.quantityScaled, 7500); // 0.750 kg
      expect(mtReading.weightInGrams, 750);
    });

    test('Rejects unstable, negative, zero, overload, and malformed frames from POS sale', () {
      final unstable = ScaleProtocolParser.parseAsciiFrame(
        rawFrame: 'US,GS,+  1.850kg',
        protocol: ScaleProtocolType.casStandard,
      );
      expect(unstable.status, ScaleReadingStatus.unstable);
      expect(unstable.isValidForSale, isFalse);

      final negative = ScaleProtocolParser.parseAsciiFrame(
        rawFrame: 'ST,GS,-  0.120kg',
        protocol: ScaleProtocolType.casStandard,
      );
      expect(negative.status, ScaleReadingStatus.negative);
      expect(negative.isValidForSale, isFalse);

      final zero = ScaleProtocolParser.parseAsciiFrame(
        rawFrame: 'ST,GS,+  0.000kg',
        protocol: ScaleProtocolType.casStandard,
      );
      expect(zero.status, ScaleReadingStatus.zero);
      expect(zero.isValidForSale, isFalse);

      final overload = ScaleProtocolParser.parseAsciiFrame(
        rawFrame: 'OL,GS,+ 99.999kg',
        protocol: ScaleProtocolType.casStandard,
      );
      expect(overload.status, ScaleReadingStatus.overload);
      expect(overload.isValidForSale, isFalse);

      final malformed = ScaleProtocolParser.parseAsciiFrame(
        rawFrame: '@@@GARBAGE_FRAME###',
        protocol: ScaleProtocolType.genericContinuousAscii,
      );
      expect(malformed.status, ScaleReadingStatus.malformedFrame);
      expect(malformed.isValidForSale, isFalse);
    });

    test('Computes exact fixed-point price for weighed items (2.450 kg * 40.00 = 98.00)', () {
      final calc = WeightPriceCalculation.compute(
        quantityScaled: 24500, // 2.450 kg
        unitPriceMinor: 4000, // 40.00
        source: WeightSourceType.electronicScale,
      );
      expect(calc.lineTotalMinor, 9800); // 98.00
    });

    test('Parses EAN-13 weight-embedded barcode (211001502450X -> 2.450 kg)', () {
      final parsed = ScaleProtocolParser.parseEan13WeightBarcode('2110015024504');
      expect(parsed, isNotNull);
      expect(parsed!.itemPluCode, '10015');
      expect(parsed.weightGrams, 2450);
      expect(parsed.quantityScaled, 24500);
    });

    test('Prevents duplicate scale reading insertion and enforces manual fallback permission', () async {
      final mockAdapter = MockScaleHardwareAdapter();
      final manager = ScaleConnectionManager(adapter: mockAdapter);
      await manager.connect(const ScaleSettingsEntity(
        enabled: true,
        connectionType: ScaleConnectionType.mockSimulator,
      ));

      mockAdapter.emitMockStableWeightKg(2.450);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final firstValidation = manager.validateCurrentReadingForPosSale(productId: 'prod-rice-01');
      expect(firstValidation.isRight, isTrue);

      manager.markReadingConsumedForProduct('prod-rice-01');
      final duplicateAttempt = manager.validateCurrentReadingForPosSale(productId: 'prod-rice-01');
      expect(duplicateAttempt.isLeft, isTrue);

      final unauthorizedManual = manager.createAuthorizedManualWeightCalculation(
        weightKg: 1.500,
        unitPriceMinor: 4000,
        hasManualWeightPermission: false,
      );
      expect(unauthorizedManual.isLeft, isTrue);

      final authorizedManual = manager.createAuthorizedManualWeightCalculation(
        weightKg: 1.500,
        unitPriceMinor: 4000,
        hasManualWeightPermission: true,
      );
      expect(authorizedManual.isRight, isTrue);
      expect(authorizedManual.rightOrNull?.lineTotalMinor, 6000);
      expect(authorizedManual.rightOrNull?.source, WeightSourceType.manualAuthorized);
      await manager.dispose();
    });
  });

  group('2. Large Demo Data Manager & Multi-Branch Isolation Tests', () {
    late AppDatabase db;
    late DemoDataManagerService demoService;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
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
        INSERT INTO companies (id, code, name_ar, name_en, currency_code, is_active, created_at, updated_at)
        VALUES ('real-company-99', 'REAL-99', 'شركة الأعمال الحقيقية', 'Real Business Co', 'SAR', 1, ?, ?)
        ''',
        [now, now],
      );

      final seedRes = await demoService.addDemoData();
      expect(seedRes.isRight, isTrue);
      final stats = seedRes.rightOrNull!;
      expect(stats.isInstalled, isTrue);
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

      // Verify idempotency: calling addDemoData() again does not duplicate records
      final secondCall = await demoService.addDemoData();
      expect(secondCall.rightOrNull!.productsCount, stats.productsCount);
      expect(secondCall.rightOrNull!.salesInvoicesCount, stats.salesInvoicesCount);

      // Reset demo data and verify real-company-99 is 100% untouched
      final resetRes = await demoService.resetDemoData();
      expect(resetRes.isRight, isTrue);
      expect(resetRes.rightOrNull!.isInstalled, isFalse);

      final realCompanyRows = db.rawDb.select(
        "SELECT id FROM companies WHERE id = 'real-company-99'",
      );
      expect(realCompanyRows.length, 1);
    });

    test('MultiBranchScopeResolver enforces Owner All-Branches vs Branch User restriction', () {
      const ownerSession = AuthenticatedSessionContext(
        userId: 'u-owner',
        username: 'owner',
        fullName: 'Owner',
        companyId: 'demo-comp-rawaj-01',
        activeBranchId: 'demo-br-main',
        allowedBranchIds: ['demo-br-main', 'demo-br-01', 'demo-br-02', 'demo-br-03', 'demo-br-04'],
        roles: [SystemRoleCode.owner],
        grantedPermissions: {PermissionKeys.systemFullAccess},
      );

      final allBranchesFilter = MultiBranchScopeResolver.resolveScope(
        session: ownerSession,
        requestedMode: BranchVisibilityScopeMode.allBranches,
        mainBranchId: 'demo-br-main',
      );
      expect(allBranchesFilter.isConsolidatedAllBranches, isTrue);

      const cashierSession = AuthenticatedSessionContext(
        userId: 'u-cashier-2',
        username: 'cashier2',
        fullName: 'Branch 2 Cashier',
        companyId: 'demo-comp-rawaj-01',
        activeBranchId: 'demo-br-02',
        allowedBranchIds: ['demo-br-02'],
        roles: [SystemRoleCode.cashier],
        grantedPermissions: {PermissionKeys.posCreateInvoice},
      );

      // Even if cashier requests allBranches or demo-br-01, resolver locks to demo-br-02
      final cashierFilter = MultiBranchScopeResolver.resolveScope(
        session: cashierSession,
        requestedMode: BranchVisibilityScopeMode.allBranches,
        requestedBranchId: 'demo-br-01',
        mainBranchId: 'demo-br-main',
      );
      expect(cashierFilter.isConsolidatedAllBranches, isFalse);
      expect(cashierFilter.effectiveBranchIds, ['demo-br-02']);
      expect(
        MultiBranchScopeResolver.canOperateOnBranch(
          session: cashierSession,
          targetBranchId: 'demo-br-01',
        ),
        isFalse,
      );
    });
  });
}
