import 'package:drift/drift.dart';
import 'package:fpdart/fpdart.dart';

import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/database/app_database.dart';
import 'package:rawaj/core/error/failures.dart';
import 'package:rawaj/core/security/permission_guard.dart';
import 'package:rawaj/core/utils/id_generator.dart';
import 'package:rawaj/features/delivery_orders/domain/entities/delivery_order_entities.dart';
import 'package:rawaj/features/delivery_orders/domain/repositories/i_delivery_orders_repository.dart';
import 'package:rawaj/features/delivery_orders/domain/services/delivery_order_calculator.dart';

/// SQLite implementation of [IDeliveryOrdersRepository].
///
/// Follows the same shape as the rest of the app: raw SQL through Drift's
/// `customSelect`/`customStatement`, money in integer minor units, a soft
/// delete column, sync bookkeeping columns, and every permission enforced here
/// rather than only in the screen.
///
/// Permissions: running orders (create, assign, change status) needs
/// `pos.operate`, the same key the POS and the delivery-reps screen use.
/// Managing the shipping companies themselves is master data and needs
/// `employees.manage`, the same key the delivery reps are managed with.
class DeliveryOrdersRepositoryImpl implements IDeliveryOrdersRepository {
  const DeliveryOrdersRepositoryImpl(this._db);

  final AppDatabase _db;

  /// The document type this module allocates order numbers under, in the
  /// existing per-branch counter table.
  static const String orderDocType = 'DELIVERY_ORDER';

  bool _canOperate(AccessContext ctx) =>
      ctx.hasPermission(PermissionKeys.posOperate);

  bool _canManageCompanies(AccessContext ctx) =>
      ctx.hasPermission(PermissionKeys.employeesManage);

  @override
  Future<Either<Failure, List<ShippingCompanyEntity>>>
      listShippingCompanies({
    required AccessContext accessContext,
    required String companyId,
    bool includeInactive = false,
  }) async {
    if (!_canOperate(accessContext) && !_canManageCompanies(accessContext)) {
      return const Left(
        AuthorizationFailure(requiredPermission: PermissionKeys.posOperate),
      );
    }
    try {
      final rows = await _db.customSelect(
        '''
        SELECT * FROM shipping_companies
        WHERE company_id = ?
          AND deleted_at IS NULL
          AND (? = 1 OR is_active = 1)
        ORDER BY is_active DESC, name_ar ASC;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withInt(includeInactive ? 1 : 0),
        ],
      ).get();
      return Right(rows.map(_mapShippingCompany).toList(growable: false));
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_SHIPPING_COMPANIES_LIST',
          messageAr: 'تعذر تحميل شركات الشحن: $e',
          messageEn: 'Failed to load the shipping companies: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, ShippingCompanyEntity>> saveShippingCompany({
    required AccessContext accessContext,
    required String companyId,
    String? id,
    required String nameAr,
    String? phone,
    String? notes,
    String? trackingPrefix,
    bool isActive = true,
  }) async {
    if (!_canManageCompanies(accessContext)) {
      return const Left(
        AuthorizationFailure(requiredPermission: PermissionKeys.employeesManage),
      );
    }
    final name = nameAr.trim();
    if (name.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_SHIPPING_COMPANY_NAME',
          messageAr: 'اسم شركة الشحن مطلوب.',
          messageEn: 'The shipping company name is required.',
        ),
      );
    }
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final companyRowId = (id == null || id.trim().isEmpty)
          ? IdGenerator.newUuidV7()
          : id.trim();
      final duplicate = await _db.customSelect(
        '''
        SELECT id FROM shipping_companies
        WHERE company_id = ? AND name_ar = ? AND id <> ? AND deleted_at IS NULL
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(name),
          Variable.withString(companyRowId),
        ],
      ).get();
      if (duplicate.isNotEmpty) {
        return const Left(
          ConflictFailure(
            code: 'ERR_SHIPPING_COMPANY_EXISTS',
            messageAr: 'توجد شركة شحن بنفس الاسم بالفعل.',
            messageEn: 'A shipping company with this name already exists.',
          ),
        );
      }
      final existing = await _db.customSelect(
        'SELECT id FROM shipping_companies WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(companyRowId),
        ],
      ).get();
      if (existing.isEmpty) {
        await _db.customStatement(
          '''
          INSERT INTO shipping_companies (
            id, company_id, name_ar, phone, notes, tracking_prefix, is_active,
            created_at, updated_at, sync_version, sync_status
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 'LOCAL_ONLY');
          ''',
          [
            companyRowId,
            companyId,
            name,
            _clean(phone),
            _clean(notes),
            _clean(trackingPrefix),
            isActive ? 1 : 0,
            now,
            now,
          ],
        );
      } else {
        await _db.customStatement(
          '''
          UPDATE shipping_companies
          SET name_ar = ?, phone = ?, notes = ?, tracking_prefix = ?,
              is_active = ?, updated_at = ?, sync_version = sync_version + 1,
              sync_status = 'LOCAL_ONLY'
          WHERE company_id = ? AND id = ?;
          ''',
          [
            name,
            _clean(phone),
            _clean(notes),
            _clean(trackingPrefix),
            isActive ? 1 : 0,
            now,
            companyId,
            companyRowId,
          ],
        );
      }
      final row = await _db.customSelect(
        'SELECT * FROM shipping_companies WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(companyRowId),
        ],
      ).get();
      if (row.isEmpty) {
        return const Left(
          DatabaseFailure(
            code: 'ERR_SHIPPING_COMPANY_SAVE',
            messageAr: 'تعذر حفظ شركة الشحن.',
            messageEn: 'Could not save the shipping company.',
          ),
        );
      }
      return Right(_mapShippingCompany(row.first));
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_SHIPPING_COMPANY_SAVE',
          messageAr: 'تعذر حفظ شركة الشحن: $e',
          messageEn: 'Failed to save the shipping company: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<DeliveryCatalogueItem>>> listCatalogueItems({
    required AccessContext accessContext,
    required String companyId,
    String query = '',
    int limit = 100,
  }) async {
    if (!_canOperate(accessContext)) {
      return const Left(
        AuthorizationFailure(requiredPermission: PermissionKeys.posOperate),
      );
    }
    try {
      final like = '%${query.trim()}%';
      final rows = await _db.customSelect(
        '''
        SELECT p.id AS product_id, p.name_ar AS name_ar,
               p.sale_price_minor AS sale_price_minor,
               u.name_ar AS unit_name_ar
        FROM products p
        LEFT JOIN units_of_measure u
          ON u.company_id = p.company_id AND u.id = p.base_unit_id
        WHERE p.company_id = ?
          AND p.deleted_at IS NULL
          AND p.is_active = 1
          AND (? = '%%' OR p.name_ar LIKE ? OR p.sku LIKE ?)
        ORDER BY p.name_ar ASC
        LIMIT ?;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(like),
          Variable.withString(like),
          Variable.withString(like),
          Variable.withInt(limit),
        ],
      ).get();
      return Right(
        rows
            .map(
              (row) => DeliveryCatalogueItem(
                productId: row.read<String>('product_id'),
                nameAr: row.read<String>('name_ar'),
                salePriceMinor: row.read<int>('sale_price_minor'),
                unitNameAr: row.readNullable<String>('unit_name_ar'),
              ),
            )
            .toList(growable: false),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_DELIVERY_CATALOGUE',
          messageAr: 'تعذر تحميل الأصناف: $e',
          messageEn: 'Failed to load the catalogue: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, DeliveryOrderEntity>> createOrder({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String customerName,
    required String customerPhone,
    required String deliveryAddress,
    required List<DeliveryOrderLineDraft> lines,
    int shippingMinor = 0,
    DeliveryPaymentMethod paymentMethod =
        DeliveryPaymentMethod.cashOnDelivery,
    String? notes,
  }) async {
    if (!_canOperate(accessContext)) {
      return const Left(
        AuthorizationFailure(requiredPermission: PermissionKeys.posOperate),
      );
    }
    if (companyId != accessContext.actorCompanyId) {
      return const Left(TenantIsolationFailure());
    }
    if (branchId.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_DELIVERY_ORDER_BRANCH',
          messageAr: 'اختر الفرع أولاً: رقم الطلب بيتولّد على مستوى الفرع.',
          messageEn: 'Pick a branch first: the order number is allocated per '
              'branch.',
        ),
      );
    }
    if (lines.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_DELIVERY_ORDER_EMPTY',
          messageAr: 'أضف صنفاً واحداً على الأقل للطلب.',
          messageEn: 'Add at least one line to the order.',
        ),
      );
    }
    final drafts = lines;
    final subtotal = drafts.fold<int>(0, (sum, line) => sum + line.lineTotalMinor);
    final validationError = DeliveryOrderCalculator.validate(
      customerName: customerName,
      customerPhone: customerPhone,
      deliveryAddress: deliveryAddress,
      lines: drafts
          .map((draft) => draft.toEntity())
          .toList(growable: false),
      shippingMinor: shippingMinor,
    );
    if (validationError != null) {
      return Left(
        ValidationFailure(
          code: 'ERR_DELIVERY_ORDER_FIELDS',
          messageAr: validationError,
          messageEn: 'The delivery order is incomplete.',
        ),
      );
    }
    final total = DeliveryOrderCalculator.totalMinor(
      subtotalMinor: subtotal,
      shippingMinor: shippingMinor,
    );
    try {
      final branchExists = await _db.customSelect(
        'SELECT id FROM branches WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(branchId),
        ],
      ).get();
      if (branchExists.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_DELIVERY_ORDER_BRANCH_MISSING',
            messageAr: 'الفرع غير موجود، ولا يمكن توليد رقم طلب عليه.',
            messageEn: 'The branch does not exist, so no order number can be '
                'allocated for it.',
          ),
        );
      }

      final orderId = IdGenerator.newUuidV7();
      final now = DateTime.now().millisecondsSinceEpoch;
      late String orderNumber;

      await _db.transaction(() async {
        orderNumber = await _nextOrderNumber(
          companyId: companyId,
          branchId: branchId,
          timestampMs: now,
        );
        await _db.customStatement(
          '''
          INSERT INTO delivery_orders (
            id, company_id, branch_id, order_number, order_date,
            customer_name, customer_phone, delivery_address,
            subtotal_minor, shipping_minor, total_minor, payment_method,
            status, shipping_company_id, tracking_number, notes,
            handed_over_at, closed_at, idempotency_key, created_at, updated_at,
            sync_version, sync_status
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, NULL, ?, NULL, NULL, ?, ?, ?, 1, 'LOCAL_ONLY');
          ''',
          [
            orderId,
            companyId,
            branchId,
            orderNumber,
            now,
            customerName.trim(),
            customerPhone.trim(),
            deliveryAddress.trim(),
            subtotal,
            shippingMinor,
            total,
            paymentMethod.code,
            DeliveryOrderStatus.created.code,
            _clean(notes),
            'delivery-order-$orderId',
            now,
            now,
          ],
        );
        var position = 0;
        for (final draft in drafts) {
          await _db.customStatement(
            '''
            INSERT INTO delivery_order_lines (
              id, company_id, order_id, position, product_id, product_name,
              unit_price_minor, quantity_scaled, line_total_minor, note,
              created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            ''',
            [
              IdGenerator.newUuidV7(),
              companyId,
              orderId,
              position++,
              _clean(draft.productId),
              draft.productName.trim(),
              draft.unitPriceMinor,
              draft.quantityScaled,
              draft.lineTotalMinor,
              _clean(draft.note),
              now,
              now,
            ],
          );
        }
      });

      return await getOrder(
        accessContext: accessContext,
        companyId: companyId,
        orderId: orderId,
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_DELIVERY_ORDER_CREATE',
          messageAr: 'تعذر حفظ طلب التوصيل: $e',
          messageEn: 'Failed to save the delivery order: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<DeliveryOrderEntity>>> listOrders({
    required AccessContext accessContext,
    required String companyId,
    DeliveryOrderStatus? status,
    String? shippingCompanyId,
    int? dayEpochMs,
    int limit = 200,
  }) async {
    if (!_canOperate(accessContext)) {
      return const Left(
        AuthorizationFailure(requiredPermission: PermissionKeys.posOperate),
      );
    }
    try {
      final dayStart =
          dayEpochMs == null ? null : DeliveryOrderCalculator.dayBounds(dayEpochMs).$1;
      final dayEnd =
          dayEpochMs == null ? null : DeliveryOrderCalculator.dayBounds(dayEpochMs).$2;
      final rows = await _db.customSelect(
        '''
        SELECT o.*, sc.name_ar AS shipping_company_name
        FROM delivery_orders o
        LEFT JOIN shipping_companies sc
          ON sc.company_id = o.company_id AND sc.id = o.shipping_company_id
        WHERE o.company_id = ?
          AND o.deleted_at IS NULL
          AND (? IS NULL OR o.status = ?)
          AND (? IS NULL OR o.shipping_company_id = ?)
          AND (? IS NULL OR o.order_date BETWEEN ? AND ?)
        ORDER BY o.order_date DESC
        LIMIT ?;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable<String>(status?.code),
          Variable<String>(status?.code),
          Variable<String>(_clean(shippingCompanyId)),
          Variable<String>(_clean(shippingCompanyId)),
          Variable<int>(dayStart),
          Variable<int>(dayStart),
          Variable<int>(dayEnd),
          Variable.withInt(limit),
        ],
      ).get();
      final orders = await _attachLines(companyId, rows);
      return Right(orders);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_DELIVERY_ORDERS_LIST',
          messageAr: 'تعذر تحميل طلبات التوصيل: $e',
          messageEn: 'Failed to load the delivery orders: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, DeliveryOrderEntity>> getOrder({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
  }) async {
    if (!_canOperate(accessContext)) {
      return const Left(
        AuthorizationFailure(requiredPermission: PermissionKeys.posOperate),
      );
    }
    try {
      final rows = await _db.customSelect(
        '''
        SELECT o.*, sc.name_ar AS shipping_company_name
        FROM delivery_orders o
        LEFT JOIN shipping_companies sc
          ON sc.company_id = o.company_id AND sc.id = o.shipping_company_id
        WHERE o.company_id = ? AND o.id = ? AND o.deleted_at IS NULL
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(orderId),
        ],
      ).get();
      if (rows.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_DELIVERY_ORDER_NOT_FOUND',
            messageAr: 'طلب التوصيل غير موجود.',
            messageEn: 'The delivery order was not found.',
          ),
        );
      }
      final orders = await _attachLines(companyId, rows);
      return Right(orders.first);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_DELIVERY_ORDER_READ',
          messageAr: 'تعذر قراءة طلب التوصيل: $e',
          messageEn: 'Failed to read the delivery order: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, DeliveryOrderEntity>> assignToShippingCompany({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String shippingCompanyId,
    String? trackingNumber,
  }) async {
    if (!_canOperate(accessContext)) {
      return const Left(
        AuthorizationFailure(requiredPermission: PermissionKeys.posOperate),
      );
    }
    try {
      final companyRows = await _db.customSelect(
        '''
        SELECT id, is_active FROM shipping_companies
        WHERE company_id = ? AND id = ? AND deleted_at IS NULL
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(shippingCompanyId),
        ],
      ).get();
      if (companyRows.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_SHIPPING_COMPANY_NOT_FOUND',
            messageAr: 'شركة الشحن غير موجودة.',
            messageEn: 'The shipping company was not found.',
          ),
        );
      }
      if (companyRows.first.read<int>('is_active') != 1) {
        return const Left(
          ValidationFailure(
            code: 'ERR_SHIPPING_COMPANY_INACTIVE',
            messageAr: 'شركة الشحن غير نشطة. فعّلها أو اختر شركة أخرى.',
            messageEn: 'This shipping company is inactive.',
          ),
        );
      }
      final orderRows = await _db.customSelect(
        'SELECT status FROM delivery_orders WHERE company_id = ? AND id = ? AND deleted_at IS NULL LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(orderId),
        ],
      ).get();
      if (orderRows.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_DELIVERY_ORDER_NOT_FOUND',
            messageAr: 'طلب التوصيل غير موجود.',
            messageEn: 'The delivery order was not found.',
          ),
        );
      }
      final current =
          DeliveryOrderStatus.fromCode(orderRows.first.read<String>('status'));
      final now = DateTime.now().millisecondsSinceEpoch;
      // A second handover of the same order only updates the carrier and the
      // tracking number; it must not move the status backwards.
      final alreadyHanded = current == DeliveryOrderStatus.handedToShipper;
      if (!alreadyHanded &&
          !DeliveryOrderCalculator.canTransition(
            current,
            DeliveryOrderStatus.handedToShipper,
          )) {
        return Left(
          ValidationFailure(
            code: 'ERR_DELIVERY_ORDER_TRANSITION',
            messageAr:
                DeliveryOrderCalculator.transitionErrorAr(
                  current,
                  DeliveryOrderStatus.handedToShipper,
                ) ??
                'لا يمكن تسليم هذا الطلب لشركة الشحن في حالته الحالية.',
            messageEn: 'The order cannot be handed over in its current status.',
          ),
        );
      }
      await _db.customStatement(
        '''
        UPDATE delivery_orders
        SET shipping_company_id = ?, tracking_number = ?, status = ?,
            handed_over_at = COALESCE(handed_over_at, ?), updated_at = ?,
            sync_version = sync_version + 1, sync_status = 'LOCAL_ONLY'
        WHERE company_id = ? AND id = ?;
        ''',
        [
          shippingCompanyId,
          _clean(trackingNumber),
          DeliveryOrderStatus.handedToShipper.code,
          now,
          now,
          companyId,
          orderId,
        ],
      );
      return await getOrder(
        accessContext: accessContext,
        companyId: companyId,
        orderId: orderId,
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_DELIVERY_ORDER_ASSIGN',
          messageAr: 'تعذر تسليم الطلب لشركة الشحن: $e',
          messageEn: 'Failed to hand the order to the shipping company: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, DeliveryOrderEntity>> changeStatus({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required DeliveryOrderStatus status,
    String? note,
  }) async {
    if (!_canOperate(accessContext)) {
      return const Left(
        AuthorizationFailure(requiredPermission: PermissionKeys.posOperate),
      );
    }
    try {
      final orderRows = await _db.customSelect(
        'SELECT status FROM delivery_orders WHERE company_id = ? AND id = ? AND deleted_at IS NULL LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(orderId),
        ],
      ).get();
      if (orderRows.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_DELIVERY_ORDER_NOT_FOUND',
            messageAr: 'طلب التوصيل غير موجود.',
            messageEn: 'The delivery order was not found.',
          ),
        );
      }
      final current =
          DeliveryOrderStatus.fromCode(orderRows.first.read<String>('status'));
      if (!DeliveryOrderCalculator.canTransition(current, status)) {
        return Left(
          ValidationFailure(
            code: 'ERR_DELIVERY_ORDER_TRANSITION',
            messageAr: DeliveryOrderCalculator.transitionErrorAr(current, status) ??
                'لا يمكن تغيير حالة الطلب إلى ${status.labelAr}.',
            messageEn: 'That status change is not allowed.',
          ),
        );
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final closes = status == DeliveryOrderStatus.delivered ||
          status == DeliveryOrderStatus.returned ||
          status == DeliveryOrderStatus.cancelled;
      await _db.customStatement(
        '''
        UPDATE delivery_orders
        SET status = ?, closed_at = ?, notes = COALESCE(?, notes),
            updated_at = ?, sync_version = sync_version + 1,
            sync_status = 'LOCAL_ONLY'
        WHERE company_id = ? AND id = ?;
        ''',
        [
          status.code,
          closes ? now : null,
          _clean(note),
          now,
          companyId,
          orderId,
        ],
      );
      return await getOrder(
        accessContext: accessContext,
        companyId: companyId,
        orderId: orderId,
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_DELIVERY_ORDER_STATUS',
          messageAr: 'تعذر تحديث حالة الطلب: $e',
          messageEn: 'Failed to update the order status: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, DeliveryManifestEntity>> dailyManifest({
    required AccessContext accessContext,
    required String companyId,
    required String shippingCompanyId,
    required int dayEpochMs,
  }) async {
    if (!_canOperate(accessContext)) {
      return const Left(
        AuthorizationFailure(requiredPermission: PermissionKeys.posOperate),
      );
    }
    try {
      final companyRows = await _db.customSelect(
        'SELECT name_ar FROM shipping_companies WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(shippingCompanyId),
        ],
      ).get();
      if (companyRows.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_SHIPPING_COMPANY_NOT_FOUND',
            messageAr: 'شركة الشحن غير موجودة.',
            messageEn: 'The shipping company was not found.',
          ),
        );
      }
      final bounds = DeliveryOrderCalculator.dayBounds(dayEpochMs);
      final rows = await _db.customSelect(
        '''
        SELECT o.*, sc.name_ar AS shipping_company_name
        FROM delivery_orders o
        LEFT JOIN shipping_companies sc
          ON sc.company_id = o.company_id AND sc.id = o.shipping_company_id
        WHERE o.company_id = ?
          AND o.deleted_at IS NULL
          AND o.shipping_company_id = ?
          AND o.handed_over_at IS NOT NULL
          AND o.handed_over_at BETWEEN ? AND ?
        ORDER BY o.handed_over_at ASC;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(shippingCompanyId),
          Variable.withInt(bounds.$1),
          Variable.withInt(bounds.$2),
        ],
      ).get();
      final orders = await _attachLines(companyId, rows);
      return Right(
        DeliveryManifestEntity(
          shippingCompanyId: shippingCompanyId,
          shippingCompanyName: companyRows.first.read<String>('name_ar'),
          dayStartEpochMs: bounds.$1,
          orders: orders,
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_DELIVERY_MANIFEST',
          messageAr: 'تعذر تجهيز بيان التسليم: $e',
          messageEn: 'Failed to build the daily manifest: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, ({String nameAr, String? phone})>> loadShopHeader({
    required AccessContext accessContext,
    required String companyId,
  }) async {
    if (!_canOperate(accessContext)) {
      return const Left(
        AuthorizationFailure(requiredPermission: PermissionKeys.posOperate),
      );
    }
    try {
      final rows = await _db.customSelect(
        'SELECT name_ar, phone FROM companies WHERE id = ? LIMIT 1;',
        variables: [Variable.withString(companyId)],
      ).get();
      if (rows.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_COMPANY_NOT_FOUND',
            messageAr: 'بيانات المحل غير موجودة.',
            messageEn: 'The company record was not found.',
          ),
        );
      }
      return Right((
        nameAr: rows.first.read<String>('name_ar'),
        phone: rows.first.readNullable<String>('phone'),
      ));
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_COMPANY_HEADER',
          messageAr: 'تعذر قراءة بيانات المحل: $e',
          messageEn: 'Failed to read the shop details: $e',
        ),
      );
    }
  }

  /// Next order number for the branch, from the same per-branch counter the
  /// rest of the app numbers its documents with.
  Future<String> _nextOrderNumber({
    required String companyId,
    required String branchId,
    required int timestampMs,
  }) async {
    final branchRows = await _db.customSelect(
      'SELECT invoice_prefix FROM branches WHERE company_id = ? AND id = ? LIMIT 1;',
      variables: [
        Variable.withString(companyId),
        Variable.withString(branchId),
      ],
    ).get();
    final branchPrefix = branchRows.isEmpty
        ? ''
        : (branchRows.first.readNullable<String>('invoice_prefix') ?? '');
    final cleanedPrefix = branchPrefix
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9\-_]'), '');
    final prefix = cleanedPrefix.isEmpty ? 'DO' : 'DO-$cleanedPrefix';

    final row = await _db.customSelect(
      '''
      SELECT last_number FROM branch_invoice_sequences
      WHERE company_id = ? AND branch_id = ? AND doc_type = ?
      LIMIT 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(branchId),
        Variable.withString(orderDocType),
      ],
    ).getSingleOrNull();

    if (row == null) {
      await _db.customStatement(
        '''
        INSERT INTO branch_invoice_sequences (
          id, company_id, branch_id, doc_type, last_number, updated_at
        ) VALUES (?, ?, ?, ?, 1, ?);
        ''',
        [
          IdGenerator.newUuidV7(),
          companyId,
          branchId,
          orderDocType,
          timestampMs,
        ],
      );
      return '$prefix-000001';
    }

    final next = row.read<int>('last_number') + 1;
    await _db.customStatement(
      '''
      UPDATE branch_invoice_sequences
      SET last_number = ?, updated_at = ?
      WHERE company_id = ? AND branch_id = ? AND doc_type = ?;
      ''',
      [next, timestampMs, companyId, branchId, orderDocType],
    );
    return '$prefix-${next.toString().padLeft(6, '0')}';
  }

  /// Loads the lines of every order in [rows] with one query, so a list of 200
  /// orders is still two statements rather than 201.
  Future<List<DeliveryOrderEntity>> _attachLines(
    String companyId,
    List<QueryRow> rows,
  ) async {
    if (rows.isEmpty) return const [];
    final ids = rows.map((row) => row.read<String>('id')).toList();
    final placeholders = List.filled(ids.length, '?').join(', ');
    final lineRows = await _db.customSelect(
      '''
      SELECT * FROM delivery_order_lines
      WHERE company_id = ? AND order_id IN ($placeholders)
      ORDER BY position ASC;
      ''',
      variables: [
        Variable.withString(companyId),
        ...ids.map(Variable.withString),
      ],
    ).get();
    final byOrder = <String, List<DeliveryOrderLineEntity>>{};
    for (final row in lineRows) {
      final line = _mapLine(row);
      byOrder.putIfAbsent(line.orderId, () => <DeliveryOrderLineEntity>[]).add(line);
    }
    return rows
        .map(
          (row) => _mapOrder(
            row,
            byOrder[row.read<String>('id')] ?? const <DeliveryOrderLineEntity>[],
          ),
        )
        .toList(growable: false);
  }

  ShippingCompanyEntity _mapShippingCompany(QueryRow row) {
    return ShippingCompanyEntity(
      id: row.read<String>('id'),
      companyId: row.read<String>('company_id'),
      nameAr: row.read<String>('name_ar'),
      phone: row.readNullable<String>('phone'),
      notes: row.readNullable<String>('notes'),
      trackingPrefix: row.readNullable<String>('tracking_prefix'),
      isActive: row.read<int>('is_active') == 1,
    );
  }

  DeliveryOrderLineEntity _mapLine(QueryRow row) {
    return DeliveryOrderLineEntity(
      id: row.read<String>('id'),
      orderId: row.read<String>('order_id'),
      productId: row.readNullable<String>('product_id'),
      productName: row.read<String>('product_name'),
      unitPriceMinor: row.read<int>('unit_price_minor'),
      quantityScaled: row.read<int>('quantity_scaled'),
      lineTotalMinor: row.read<int>('line_total_minor'),
      note: row.readNullable<String>('note'),
      position: row.read<int>('position'),
    );
  }

  DeliveryOrderEntity _mapOrder(
    QueryRow row,
    List<DeliveryOrderLineEntity> lines,
  ) {
    return DeliveryOrderEntity(
      id: row.read<String>('id'),
      companyId: row.read<String>('company_id'),
      branchId: row.read<String>('branch_id'),
      orderNumber: row.read<String>('order_number'),
      orderDateEpochMs: row.read<int>('order_date'),
      customerName: row.read<String>('customer_name'),
      customerPhone: row.read<String>('customer_phone'),
      deliveryAddress: row.read<String>('delivery_address'),
      lines: lines,
      subtotalMinor: row.read<int>('subtotal_minor'),
      shippingMinor: row.read<int>('shipping_minor'),
      totalMinor: row.read<int>('total_minor'),
      paymentMethod:
          DeliveryPaymentMethod.fromCode(row.readNullable<String>('payment_method')),
      status: DeliveryOrderStatus.fromCode(row.readNullable<String>('status')),
      shippingCompanyId: row.readNullable<String>('shipping_company_id'),
      shippingCompanyName: row.readNullable<String>('shipping_company_name'),
      trackingNumber: row.readNullable<String>('tracking_number'),
      notes: row.readNullable<String>('notes'),
      handedOverAtEpochMs: row.readNullable<int>('handed_over_at'),
      closedAtEpochMs: row.readNullable<int>('closed_at'),
    );
  }

  /// Trims a text field and turns an empty string into null, so the database
  /// holds one representation of "nothing" instead of two.
  static String? _clean(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }
}
