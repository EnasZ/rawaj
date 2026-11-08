import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/password_hasher.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/catalog_and_products/data/repositories/catalog_repository_impl.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/catalog_and_products/domain/usecases/manage_catalog_usecases.dart';
import 'package:bizflow/features/company_and_branches/data/repositories/company_repository_impl.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/domain/usecases/create_initial_company_usecase.dart';
import 'package:bizflow/features/inventory/data/repositories/inventory_repository_impl.dart';
import 'package:bizflow/features/inventory/domain/entities/inventory_entities.dart';
import 'package:bizflow/features/inventory/domain/usecases/manage_inventory_usecases.dart';

void main() {
  late AppDatabase db;
  late CompanyRepositoryImpl companyRepo;
  late CatalogRepositoryImpl catalogRepo;
  late ManageCatalogUseCases catalogUseCases;
  late InventoryRepositoryImpl inventoryRepo;
  late ManageInventoryUseCases inventoryUseCases;

  late CompanyEntity companyA;
  late String branchA1Id;
  late String warehouseA1Id;
  late String branchA2Id;
  late String warehouseA2Id;
  late AccessContext ownerAContext;

  late UnitOfMeasureEntity pcsUnitA;
  late UnitOfMeasureEntity boxUnitA;
  late ProductAggregate product1A;
  late ProductAggregate product2A;

  late String companyBId;
  late String branchBId;
  late String warehouseBId;
  late AccessContext ownerBContext;

  setUp(() async {
    db = AppDatabase.forTesting();
    companyRepo = CompanyRepositoryImpl(db);
    catalogRepo = CatalogRepositoryImpl(db);
    catalogUseCases = ManageCatalogUseCases(catalogRepo);
    inventoryRepo = InventoryRepositoryImpl(db);
    inventoryUseCases = ManageInventoryUseCases(inventoryRepo);
    const hasher = PasswordHasher();

    final setupUseCase = CreateInitialCompanyUseCase(companyRepo, hasher);

    // Company A: strict negative stock prevention (allowNegativeStock: false)
    final bundleA = (await setupUseCase.execute(
      companyCode: 'COMP-INV-A',
      companyNameAr: 'شركة الإمداد المتقدم',
      baseCurrency: 'SAR',
      allowNegativeStock: false,
      mainBranchNameAr: 'فرع الرياض الرئيسي',
      invoicePrefix: 'RYD',
      defaultWarehouseNameAr: 'مستودع الرياض المركزي',
      adminUsername: 'owner_a',
      adminFullName: 'مالك شركة الإمداد',
      adminPassword: 'Password123!',
    ))
        .getRight()
        .toNullable()!;

    companyA = bundleA.company;
    branchA1Id = bundleA.mainBranch.id;
    warehouseA1Id = bundleA.defaultWarehouse.id;

    ownerAContext = AccessContext(
      actorUserId: 'user_owner_a',
      actorCompanyId: companyA.id,
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: PermissionKeys.allPermissions.toSet(),
      permittedBranchIds: {branchA1Id},
    );

    // Create a second branch & warehouse in Company A for inter-branch transfers
    final branchA2 = BranchEntity(
      id: IdGenerator.newUuidV7(),
      companyId: companyA.id,
      code: 'BR-DMM',
      nameAr: 'فرع الدمام',
      invoicePrefix: 'DMM',
      isMainBranch: false,
      isActive: true,
    );
    await companyRepo.createBranch(
      accessContext: ownerAContext,
      branch: branchA2,
    );
    branchA2Id = branchA2.id;

    ownerAContext = AccessContext(
      actorUserId: 'user_owner_a',
      actorCompanyId: companyA.id,
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: PermissionKeys.allPermissions.toSet(),
      permittedBranchIds: {branchA1Id, branchA2Id},
    );

    final whA2 = WarehouseEntity(
      id: IdGenerator.newUuidV7(),
      companyId: companyA.id,
      branchId: branchA2Id,
      code: 'WH-DMM-01',
      nameAr: 'مستودع الدمام',
      isDefaultPosWarehouse: true,
      isActive: true,
    );
    await companyRepo.createWarehouse(
      accessContext: ownerAContext,
      warehouse: whA2,
    );
    warehouseA2Id = whA2.id;

    final unitsA = (await catalogRepo.getUnits(
      accessContext: ownerAContext,
      companyId: companyA.id,
    ))
        .getRight()
        .toNullable()!;
    pcsUnitA = unitsA.firstWhere((u) => u.code == 'PCS');
    boxUnitA = unitsA.firstWhere((u) => u.code == 'BOX');

    product1A = (await catalogUseCases.createProduct(
      accessContext: ownerAContext,
      companyId: companyA.id,
      baseUnitId: pcsUnitA.id,
      baseUnitAllowsDecimals: pcsUnitA.allowDecimalQty,
      sku: 'OIL-1L',
      nameAr: 'زيت طبخ نقي 1 لتر',
      purchasePriceMinor: 800,
      salePriceMinor: 1100,
      reorderLevelScaled: 10 * AppConstants.quantityScaleFactor, // 10 PCS
    ))
        .getRight()
        .toNullable()!;

    product2A = (await catalogUseCases.createProduct(
      accessContext: ownerAContext,
      companyId: companyA.id,
      baseUnitId: pcsUnitA.id,
      baseUnitAllowsDecimals: pcsUnitA.allowDecimalQty,
      sku: 'RICE-5KG',
      nameAr: 'أرز بسمتي 5 كجم',
      purchasePriceMinor: 3200,
      salePriceMinor: 4200,
      reorderLevelScaled: 5 * AppConstants.quantityScaleFactor, // 5 PCS
    ))
        .getRight()
        .toNullable()!;

    // Company B for isolation tests
    final bundleB = (await setupUseCase.execute(
      companyCode: 'COMP-INV-B',
      companyNameAr: 'شركة الجزيرة',
      baseCurrency: 'SAR',
      allowNegativeStock: false,
      mainBranchNameAr: 'فرع مكة',
      invoicePrefix: 'MKH',
      defaultWarehouseNameAr: 'مستودع مكة',
      adminUsername: 'owner_b',
      adminFullName: 'مالك الجزيرة',
      adminPassword: 'Password123!',
    ))
        .getRight()
        .toNullable()!;

    companyBId = bundleB.company.id;
    branchBId = bundleB.mainBranch.id;
    warehouseBId = bundleB.defaultWarehouse.id;
    ownerBContext = AccessContext(
      actorUserId: 'user_owner_b',
      actorCompanyId: companyBId,
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: PermissionKeys.allPermissions.toSet(),
      permittedBranchIds: {branchBId},
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('Sprint 4 — Inventory, Movements, Stocktaking & Transfers', () {
    test(
      '1. Repeated/retried stock updates with same idempotencyKey do not duplicate stock changes, and sequential updates maintain exact balances across units',
      () async {
        // Receive 5 Boxes (each Box = 12 PCS => 60 PCS total) with idempotency key 'idem-rx-001'
        final firstCall = await inventoryUseCases.recordReceiptOrIssue(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchA1Id,
          warehouseId: warehouseA1Id,
          productId: product1A.product.id,
          variantId: product1A.variants.first.id,
          unitId: boxUnitA.id,
          isReceipt: true,
          conversionFactorScaled: 12 * AppConstants.quantityScaleFactor,
          enteredQuantityScaled: 5 * AppConstants.quantityScaleFactor,
          unitCostMinor: 800,
          idempotencyKey: 'idem-rx-001',
        );
        expect(firstCall.isRight(), isTrue);

        // Retry the exact same request with 'idem-rx-001'
        final retryCall = await inventoryUseCases.recordReceiptOrIssue(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchA1Id,
          warehouseId: warehouseA1Id,
          productId: product1A.product.id,
          variantId: product1A.variants.first.id,
          unitId: boxUnitA.id,
          isReceipt: true,
          conversionFactorScaled: 12 * AppConstants.quantityScaleFactor,
          enteredQuantityScaled: 5 * AppConstants.quantityScaleFactor,
          unitCostMinor: 800,
          idempotencyKey: 'idem-rx-001',
        );
        expect(retryCall.isRight(), isTrue);
        expect(
          retryCall.getRight().toNullable()!.id,
          equals(firstCall.getRight().toNullable()!.id),
        );

        // Issue 15 PCS
        final issueCall = await inventoryUseCases.recordReceiptOrIssue(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchA1Id,
          warehouseId: warehouseA1Id,
          productId: product1A.product.id,
          variantId: product1A.variants.first.id,
          unitId: pcsUnitA.id,
          isReceipt: false,
          conversionFactorScaled: AppConstants.quantityScaleFactor,
          enteredQuantityScaled: 15 * AppConstants.quantityScaleFactor,
          idempotencyKey: 'idem-iss-001',
        );
        expect(issueCall.isRight(), isTrue);

        // Expected balance: 60 - 15 = 45 PCS (450,000 scaled)
        final balances = (await inventoryRepo.getStockBalances(
          accessContext: ownerAContext,
          companyId: companyA.id,
          warehouseId: warehouseA1Id,
        ))
            .getRight()
            .toNullable()!;

        final p1Bal = balances.firstWhere(
          (b) => b.productId == product1A.product.id,
        );
        expect(
          p1Bal.quantityOnHandScaled,
          45 * AppConstants.quantityScaleFactor,
        );
      },
    );

    test(
      '2. Completed stock movements are protected by SQLite immutability triggers against DELETE and UPDATE',
      () async {
        final rx = (await inventoryUseCases.recordReceiptOrIssue(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchA1Id,
          warehouseId: warehouseA1Id,
          productId: product1A.product.id,
          variantId: product1A.variants.first.id,
          unitId: pcsUnitA.id,
          isReceipt: true,
          enteredQuantityScaled: 20 * AppConstants.quantityScaleFactor,
          idempotencyKey: 'idem-immutable-test',
        ))
            .getRight()
            .toNullable()!;

        // Attempting to DELETE a completed movement must throw
        expect(
          () => db.customStatement(
            'DELETE FROM stock_movements WHERE id = ?;',
            [rx.id],
          ),
          throwsA(anything),
        );

        // Attempting to UPDATE a completed movement must throw
        expect(
          () => db.customStatement(
            'UPDATE stock_movements SET quantity_delta_scaled = 0 WHERE id = ?;',
            [rx.id],
          ),
          throwsA(anything),
        );
      },
    );

    test(
      '3. Transfer lifecycle: duplicate submission protection, no destination stock before receipt, receipt confirmation, and cancellation rules',
      () async {
        // Seed 50 PCS of product1A in Source Warehouse A1
        await inventoryUseCases.recordReceiptOrIssue(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchA1Id,
          warehouseId: warehouseA1Id,
          productId: product1A.product.id,
          variantId: product1A.variants.first.id,
          unitId: pcsUnitA.id,
          isReceipt: true,
          enteredQuantityScaled: 50 * AppConstants.quantityScaleFactor,
          idempotencyKey: 'seed-wh1-50',
        );

        // Create Transfer Draft (20 PCS from Warehouse A1 -> Warehouse A2)
        final draft1 = (await inventoryUseCases.createTransferDraft(
          accessContext: ownerAContext,
          companyId: companyA.id,
          transferNumber: 'TR-1001',
          sourceBranchId: branchA1Id,
          sourceWarehouseId: warehouseA1Id,
          destinationBranchId: branchA2Id,
          destinationWarehouseId: warehouseA2Id,
          items: [
            StockTransferDraftItemInput(
              productId: product1A.product.id,
              variantId: product1A.variants.first.id,
              unitId: pcsUnitA.id,
              unitQuantityScaled: 20 * AppConstants.quantityScaleFactor,
            ),
          ],
          idempotencyKey: 'idem-tr-1001',
        ))
            .getRight()
            .toNullable()!;

        // Duplicate transfer submission with same idempotencyKey returns existing draft
        final dupDraft = (await inventoryUseCases.createTransferDraft(
          accessContext: ownerAContext,
          companyId: companyA.id,
          transferNumber: 'TR-1001',
          sourceBranchId: branchA1Id,
          sourceWarehouseId: warehouseA1Id,
          destinationBranchId: branchA2Id,
          destinationWarehouseId: warehouseA2Id,
          items: [
            StockTransferDraftItemInput(
              productId: product1A.product.id,
              variantId: product1A.variants.first.id,
              unitId: pcsUnitA.id,
              unitQuantityScaled: 20 * AppConstants.quantityScaleFactor,
            ),
          ],
          idempotencyKey: 'idem-tr-1001',
        ))
            .getRight()
            .toNullable()!;
        expect(dupDraft.id, equals(draft1.id));

        // Dispatch Transfer (DRAFT -> DISPATCHED)
        final dispatched = (await inventoryUseCases.dispatchTransfer(
          accessContext: ownerAContext,
          companyId: companyA.id,
          transferId: draft1.id,
          idempotencyKey: 'idem-dispatch-1001',
        ))
            .getRight()
            .toNullable()!;
        expect(dispatched.status, StockTransferStatus.dispatched);

        // CRITICAL VERIFICATION:
        // Source warehouse A1 is now 30 PCS (50 - 20),
        // Destination warehouse A2 MUST still be 0 PCS before receipt is confirmed!
        final balancesAfterDispatch = (await inventoryRepo.getStockBalances(
          accessContext: ownerAContext,
          companyId: companyA.id,
        ))
            .getRight()
            .toNullable()!;

        final srcBalAfterDispatch = balancesAfterDispatch.firstWhere(
          (b) =>
              b.warehouseId == warehouseA1Id &&
              b.productId == product1A.product.id,
        );
        final dstBalAfterDispatch = balancesAfterDispatch.firstWhere(
          (b) =>
              b.warehouseId == warehouseA2Id &&
              b.productId == product1A.product.id,
        );
        expect(
          srcBalAfterDispatch.quantityOnHandScaled,
          30 * AppConstants.quantityScaleFactor,
        );
        expect(dstBalAfterDispatch.quantityOnHandScaled, 0);

        // Confirm Receipt (DISPATCHED -> RECEIVED)
        final received = (await inventoryUseCases.confirmTransferReceipt(
          accessContext: ownerAContext,
          companyId: companyA.id,
          transferId: draft1.id,
          idempotencyKey: 'idem-receive-1001',
        ))
            .getRight()
            .toNullable()!;
        expect(received.status, StockTransferStatus.received);

        // Destination warehouse A2 now has 20 PCS
        final dstBalAfterReceipt = (await inventoryRepo.getStockBalances(
          accessContext: ownerAContext,
          companyId: companyA.id,
          warehouseId: warehouseA2Id,
        ))
            .getRight()
            .toNullable()!
            .firstWhere((b) => b.productId == product1A.product.id);
        expect(
          dstBalAfterReceipt.quantityOnHandScaled,
          20 * AppConstants.quantityScaleFactor,
        );

        // Cannot cancel an already RECEIVED transfer
        final cancelReceivedAttempt = await inventoryUseCases.cancelTransfer(
          accessContext: ownerAContext,
          companyId: companyA.id,
          transferId: draft1.id,
          reasonNote: 'محاولة إلغاء بعد الاستلام',
          idempotencyKey: 'idem-cancel-1001',
        );
        expect(cancelReceivedAttempt.isLeft(), isTrue);

        // Now test cancelling a DISPATCHED transfer restores source stock
        final draft2 = (await inventoryUseCases.createTransferDraft(
          accessContext: ownerAContext,
          companyId: companyA.id,
          transferNumber: 'TR-1002',
          sourceBranchId: branchA1Id,
          sourceWarehouseId: warehouseA1Id,
          destinationBranchId: branchA2Id,
          destinationWarehouseId: warehouseA2Id,
          items: [
            StockTransferDraftItemInput(
              productId: product1A.product.id,
              variantId: product1A.variants.first.id,
              unitId: pcsUnitA.id,
              unitQuantityScaled: 10 * AppConstants.quantityScaleFactor,
            ),
          ],
          idempotencyKey: 'idem-tr-1002',
        ))
            .getRight()
            .toNullable()!;

        await inventoryUseCases.dispatchTransfer(
          accessContext: ownerAContext,
          companyId: companyA.id,
          transferId: draft2.id,
          idempotencyKey: 'idem-dispatch-1002',
        );

        // Cancel the DISPATCHED transfer -> should restore 10 PCS back to source warehouse A1 (back to 30 PCS)
        final cancelled2 = (await inventoryUseCases.cancelTransfer(
          accessContext: ownerAContext,
          companyId: companyA.id,
          transferId: draft2.id,
          reasonNote: 'تعطل المركبة الناقلة',
          idempotencyKey: 'idem-cancel-1002',
        ))
            .getRight()
            .toNullable()!;
        expect(cancelled2.status, StockTransferStatus.cancelled);

        final srcBalAfterCancel = (await inventoryRepo.getStockBalances(
          accessContext: ownerAContext,
          companyId: companyA.id,
          warehouseId: warehouseA1Id,
        ))
            .getRight()
            .toNullable()!
            .firstWhere((b) => b.productId == product1A.product.id);
        expect(
          srcBalAfterCancel.quantityOnHandScaled,
          30 * AppConstants.quantityScaleFactor,
        );
      },
    );

    test(
      '4. Partial failure rollback: multi-item transfer dispatch rolls back completely if second item has insufficient stock',
      () async {
        // Seed 25 PCS of product1A, but 0 PCS of product2A in Warehouse A1
        await inventoryUseCases.recordReceiptOrIssue(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchA1Id,
          warehouseId: warehouseA1Id,
          productId: product1A.product.id,
          variantId: product1A.variants.first.id,
          unitId: pcsUnitA.id,
          isReceipt: true,
          enteredQuantityScaled: 25 * AppConstants.quantityScaleFactor,
          idempotencyKey: 'seed-partial-test',
        );

        // Create transfer with 10 PCS of product1A (available) AND 5 PCS of product2A (insufficient!)
        final draft = (await inventoryUseCases.createTransferDraft(
          accessContext: ownerAContext,
          companyId: companyA.id,
          transferNumber: 'TR-PARTIAL-FAIL',
          sourceBranchId: branchA1Id,
          sourceWarehouseId: warehouseA1Id,
          destinationBranchId: branchA2Id,
          destinationWarehouseId: warehouseA2Id,
          items: [
            StockTransferDraftItemInput(
              productId: product1A.product.id,
              variantId: product1A.variants.first.id,
              unitId: pcsUnitA.id,
              unitQuantityScaled: 10 * AppConstants.quantityScaleFactor,
            ),
            StockTransferDraftItemInput(
              productId: product2A.product.id,
              variantId: product2A.variants.first.id,
              unitId: pcsUnitA.id,
              unitQuantityScaled: 5 * AppConstants.quantityScaleFactor,
            ),
          ],
          idempotencyKey: 'idem-tr-partial',
        ))
            .getRight()
            .toNullable()!;

        final dispatchResult = await inventoryUseCases.dispatchTransfer(
          accessContext: ownerAContext,
          companyId: companyA.id,
          transferId: draft.id,
          idempotencyKey: 'idem-dispatch-partial',
        );
        expect(dispatchResult.isLeft(), isTrue);
        expect(
          dispatchResult.swap().getRight().toNullable(),
          isA<InsufficientStockFailure>(),
        );

        // Verify product1A was NOT deducted (still 25 PCS) due to transaction rollback!
        final balances = (await inventoryRepo.getStockBalances(
          accessContext: ownerAContext,
          companyId: companyA.id,
          warehouseId: warehouseA1Id,
        ))
            .getRight()
            .toNullable()!;
        final p1Bal = balances.firstWhere(
          (b) => b.productId == product1A.product.id,
        );
        expect(
          p1Bal.quantityOnHandScaled,
          25 * AppConstants.quantityScaleFactor,
        );
      },
    );

    test(
      '5. Stocktaking session workflow & warehouse stock balance reconciliation',
      () async {
        // Seed 12 PCS of product1A
        await inventoryUseCases.recordReceiptOrIssue(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchA1Id,
          warehouseId: warehouseA1Id,
          productId: product1A.product.id,
          variantId: product1A.variants.first.id,
          unitId: pcsUnitA.id,
          isReceipt: true,
          enteredQuantityScaled: 12 * AppConstants.quantityScaleFactor,
          idempotencyKey: 'seed-st-12',
        );

        final session = (await inventoryUseCases.startStocktakingSession(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchA1Id,
          warehouseId: warehouseA1Id,
          sessionNumber: 'ST-2026-01',
        ))
            .getRight()
            .toNullable()!;

        // Record physical count of 9 PCS for product1A (shortage of -3 PCS)
        final updatedSession = (await inventoryUseCases.recordStocktakingCount(
          accessContext: ownerAContext,
          companyId: companyA.id,
          sessionId: session.id,
          variantId: product1A.variants.first.id,
          countedQtyScaled: 9 * AppConstants.quantityScaleFactor,
          reasonNote: 'تلف 3 عبوات أثناء التخزين',
        ))
            .getRight()
            .toNullable()!;

        final p1Line = updatedSession.lines.firstWhere(
          (l) => l.productId == product1A.product.id,
        );
        expect(
          p1Line.discrepancyQtyScaled,
          -3 * AppConstants.quantityScaleFactor,
        );
        expect(p1Line.isShortage, isTrue);

        // Finalize stocktaking session
        final finalized = (await inventoryUseCases.finalizeStocktakingSession(
          accessContext: ownerAContext,
          companyId: companyA.id,
          sessionId: session.id,
          idempotencyKey: 'idem-st-finalize-01',
        ))
            .getRight()
            .toNullable()!;
        expect(finalized.status, StocktakingStatus.completed);

        // Balance is now 9 PCS (below reorder threshold of 10 PCS -> triggers reorder alert!)
        final lowStockBalances = (await inventoryRepo.getStockBalances(
          accessContext: ownerAContext,
          companyId: companyA.id,
          warehouseId: warehouseA1Id,
          onlyLowStock: true,
        ))
            .getRight()
            .toNullable()!;
        expect(
          lowStockBalances.any((b) => b.productId == product1A.product.id),
          isTrue,
        );

        // Reconcile warehouse balances against immutable movement ledger
        final reconciliation =
            (await inventoryRepo.reconcileWarehouseStockBalances(
          accessContext: ownerAContext,
          companyId: companyA.id,
          warehouseId: warehouseA1Id,
        ))
                .getRight()
                .toNullable()!;
        expect(reconciliation.isConsistent, isTrue);
        expect(reconciliation.mismatchedVariantIds, isEmpty);
      },
    );

    test(
      '6. Company isolation prevents cross-company stock queries, movements, or transfers',
      () async {
        // Owner A cannot query Company B balances
        final crossBalances = await inventoryRepo.getStockBalances(
          accessContext: ownerAContext,
          companyId: companyBId,
        );
        expect(crossBalances.isLeft(), isTrue);

        // Owner B cannot record stock movements into Company A's warehouse
        final crossMovement = await inventoryUseCases.recordReceiptOrIssue(
          accessContext: ownerBContext,
          companyId: companyA.id,
          branchId: branchA1Id,
          warehouseId: warehouseA1Id,
          productId: product1A.product.id,
          variantId: product1A.variants.first.id,
          unitId: pcsUnitA.id,
          isReceipt: true,
          enteredQuantityScaled: 10 * AppConstants.quantityScaleFactor,
          idempotencyKey: 'idem-cross-company-hack',
        );
        expect(crossMovement.isLeft(), isTrue);

        // Cannot create a transfer from Company A warehouse to Company B warehouse
        final crossWarehouseTransfer =
            await inventoryUseCases.createTransferDraft(
          accessContext: ownerAContext,
          companyId: companyA.id,
          transferNumber: 'TR-CROSS-TENANT',
          sourceBranchId: branchA1Id,
          sourceWarehouseId: warehouseA1Id,
          destinationBranchId: branchBId,
          destinationWarehouseId: warehouseBId,
          items: [
            StockTransferDraftItemInput(
              productId: product1A.product.id,
              variantId: product1A.variants.first.id,
              unitId: pcsUnitA.id,
              unitQuantityScaled: 5 * AppConstants.quantityScaleFactor,
            ),
          ],
          idempotencyKey: 'idem-cross-transfer',
        );
        expect(crossWarehouseTransfer.isLeft(), isTrue);
      },
    );
  });
}
