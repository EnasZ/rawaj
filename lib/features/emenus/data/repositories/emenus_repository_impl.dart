import 'package:drift/drift.dart' show QueryRow, Variable;
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/exceptions.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/emenus/domain/entities/emenus_entities.dart';
import 'package:bizflow/features/emenus/domain/repositories/i_emenus_repository.dart';
import 'package:bizflow/features/emenus/domain/services/emenus_slug_policy.dart';

/// SQLite implementation of the electronic menu module.
///
/// Money is integer minor units throughout. Menu prices are snapshotted onto
/// the order line when the order is ingested, so a later price change never
/// rewrites the value of an order that was already placed.
class EMenusRepositoryImpl implements IEMenusRepository {
  final AppDatabase _db;

  const EMenusRepositoryImpl(this._db);

  static const int _scale = AppConstants.quantityScaleFactor;

  // ------------------------------------------------------------------- menus

  @override
  Future<Either<Failure, List<EMenuEntity>>> getMenus({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.emenuManage,
      );
      if (accessContext.actorCompanyId != companyId) {
        return const Left(TenantIsolationFailure());
      }
      final rows = await _db.customSelect(
        '''
        SELECT * FROM emenus
        WHERE company_id = ? AND deleted_at IS NULL
          ${branchId != null ? 'AND branch_id = ?' : ''}
        ORDER BY created_at DESC;
        ''',
        variables: [
          Variable.withString(companyId),
          if (branchId != null) Variable.withString(branchId),
        ],
      ).get();
      return Right(rows.map(_menuFromRow).toList());
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.emenuManage,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_EMENU_LOAD', e));
    }
  }

  @override
  Future<Either<Failure, EMenuEntity>> createMenu({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String slug,
    required String nameAr,
    String? descriptionAr,
    int taxBps = 0,
    int serviceFeeBps = 0,
    bool requiresTableNumber = false,
    String? whatsappPhone,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.emenuManage,
      );
      final slugCheck = EMenuSlugPolicy.validate(slug);
      final cleanSlug = slugCheck.normalized;
      final cleanName = nameAr.trim();
      if (!slugCheck.isValid) {
        return Left(
          ValidationFailure(
            code: slugCheck.code ?? 'ERR_EMENU_REQUIRED_FIELDS',
            messageAr: slugCheck.messageAr ?? 'الرابط المختصر غير صالح.',
            messageEn: slugCheck.messageEn ?? 'The menu slug is invalid.',
          ),
        );
      }
      if (cleanName.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_EMENU_REQUIRED_FIELDS',
            messageAr: 'اسم المنيو مطلوب.',
            messageEn: 'Menu name is required.',
          ),
        );
      }
      if (taxBps < 0 || taxBps > 10000 || serviceFeeBps < 0 || serviceFeeBps > 10000) {
        return const Left(
          ValidationFailure(
            code: 'ERR_EMENU_INVALID_RATES',
            messageAr: 'نسبة الضريبة أو الخدمة غير صحيحة.',
            messageEn: 'Tax or service fee rate is out of range.',
          ),
        );
      }
      // Slugs are globally unique across companies on the server, so the local
      // pre-check is deliberately not filtered by company: a slug used by
      // another tenant will be rejected by the server, and catching it here
      // gives the user a clear message before publishing.
      final duplicate = await _db.customSelect(
        'SELECT id, company_id FROM emenus WHERE slug = ? AND deleted_at IS NULL LIMIT 1;',
        variables: [Variable.withString(cleanSlug)],
      ).get();
      if (duplicate.isNotEmpty) {
        return const Left(
          ConflictFailure(
            code: 'ERR_EMENU_DUPLICATE_SLUG',
            messageAr: EMenuSlugPolicy.takenMessageAr,
            messageEn: EMenuSlugPolicy.takenMessageEn,
          ),
        );
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      final id = IdGenerator.newUuidV7();
      await _db.customStatement(
        '''
        INSERT INTO emenus (
          id, company_id, branch_id, slug, name_ar, description_ar,
          currency_code, is_published, accepts_orders, requires_table_number,
          whatsapp_phone, tax_bps, service_fee_bps, min_order_minor,
          created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, 0, 1, ?, ?, ?, ?, 0, ?, ?);
        ''',
        [
          id,
          companyId,
          branchId,
          cleanSlug,
          cleanName,
          descriptionAr,
          AppConstants.defaultCurrency,
          requiresTableNumber ? 1 : 0,
          whatsappPhone,
          taxBps,
          serviceFeeBps,
          now,
          now,
        ],
      );
      final created = await _db.customSelect(
        'SELECT * FROM emenus WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(id),
        ],
      ).get();
      return Right(_menuFromRow(created.first));
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.emenuManage,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_EMENU_CREATE', e));
    }
  }

  @override
  Future<Either<Failure, EMenuEntity>> updateMenuSettings({
    required AccessContext accessContext,
    required String companyId,
    required String menuId,
    String? nameAr,
    String? descriptionAr,
    bool? isPublished,
    bool? acceptsOrders,
    bool? requiresTableNumber,
    String? whatsappPhone,
    int? taxBps,
    int? serviceFeeBps,
    int? minOrderMinor,
    String? publicUrl,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.emenuManage,
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      final sets = <String>[];
      final args = <Object?>[];
      void set(String column, Object? value) {
        sets.add('$column = ?');
        args.add(value);
      }

      if (nameAr != null) set('name_ar', nameAr.trim());
      if (descriptionAr != null) set('description_ar', descriptionAr);
      if (isPublished != null) set('is_published', isPublished ? 1 : 0);
      if (acceptsOrders != null) set('accepts_orders', acceptsOrders ? 1 : 0);
      if (requiresTableNumber != null) {
        set('requires_table_number', requiresTableNumber ? 1 : 0);
      }
      if (whatsappPhone != null) set('whatsapp_phone', whatsappPhone);
      if (taxBps != null) set('tax_bps', taxBps);
      if (serviceFeeBps != null) set('service_fee_bps', serviceFeeBps);
      if (minOrderMinor != null) set('min_order_minor', minOrderMinor);
      if (publicUrl != null) set('public_url', publicUrl.trim());

      if (sets.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_EMENU_NOTHING_TO_UPDATE',
            messageAr: 'لا يوجد تغيير للحفظ.',
            messageEn: 'Nothing to update.',
          ),
        );
      }
      set('updated_at', now);
      args.addAll([companyId, menuId]);
      await _db.customStatement(
        'UPDATE emenus SET ${sets.join(', ')}, sync_version = sync_version + 1 '
        'WHERE company_id = ? AND id = ?;',
        args,
      );
      final rows = await _db.customSelect(
        'SELECT * FROM emenus WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(menuId),
        ],
      ).get();
      if (rows.isEmpty) {
        return const Left(
          DatabaseFailure(
            code: 'ERR_EMENU_NOT_FOUND',
            messageAr: 'المنيو غير موجود.',
            messageEn: 'Menu not found.',
          ),
        );
      }
      return Right(_menuFromRow(rows.first));
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.emenuManage,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_EMENU_UPDATE', e));
    }
  }

  // ---------------------------------------------------------------- sections

  @override
  Future<Either<Failure, List<EMenuSectionEntity>>> getMenuSections({
    required AccessContext accessContext,
    required String companyId,
    required String menuId,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.emenuManage,
      );
      final sectionRows = await _db.customSelect(
        '''
        SELECT * FROM emenus_sections
        WHERE company_id = ? AND emenu_id = ? AND deleted_at IS NULL
        ORDER BY sort_order ASC, name_ar ASC;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(menuId),
        ],
      ).get();
      final itemRows = await _db.customSelect(
        '''
        SELECT * FROM emenus_items
        WHERE company_id = ? AND emenu_id = ? AND deleted_at IS NULL
        ORDER BY sort_order ASC, name_ar ASC;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(menuId),
        ],
      ).get();
      final itemsBySection = <String?, List<EMenuItemEntity>>{};
      for (final row in itemRows) {
        final item = _itemFromRow(row);
        itemsBySection.putIfAbsent(item.sectionId, () => []).add(item);
      }
      return Right([
        for (final row in sectionRows)
          EMenuSectionEntity(
            id: row.read<String>('id'),
            emenuId: row.read<String>('emenu_id'),
            nameAr: row.read<String>('name_ar'),
            nameEn: row.read<String?>('name_en'),
            sortOrder: row.read<int>('sort_order'),
            isVisible: row.read<int>('is_visible') == 1,
            items: itemsBySection[row.read<String>('id')] ?? const [],
          ),
        // Items that are not attached to a section stay visible under a virtual
        // section so nothing silently disappears from the builder.
        if ((itemsBySection[null] ?? const []).isNotEmpty)
          EMenuSectionEntity(
            id: '',
            emenuId: menuId,
            nameAr: 'بدون قسم',
            items: itemsBySection[null]!,
          ),
      ]);
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.emenuManage,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_EMENU_SECTIONS_LOAD', e));
    }
  }

  @override
  Future<Either<Failure, EMenuSectionEntity>> createSection({
    required AccessContext accessContext,
    required String companyId,
    required String menuId,
    required String nameAr,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.emenuManage,
      );
      final cleanName = nameAr.trim();
      if (cleanName.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_EMENU_SECTION_NAME_REQUIRED',
            messageAr: 'اسم القسم مطلوب.',
            messageEn: 'Section name is required.',
          ),
        );
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final id = IdGenerator.newUuidV7();
      final orderRows = await _db.customSelect(
        'SELECT COALESCE(MAX(sort_order), 0) AS m FROM emenus_sections WHERE company_id = ? AND emenu_id = ?;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(menuId),
        ],
      ).get();
      final nextOrder = (orderRows.first.read<int>('m')) + 1;
      await _db.customStatement(
        '''
        INSERT INTO emenus_sections (
          id, company_id, emenu_id, name_ar, sort_order, is_visible, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, 1, ?, ?);
        ''',
        [id, companyId, menuId, cleanName, nextOrder, now, now],
      );
      return Right(
        EMenuSectionEntity(
          id: id,
          emenuId: menuId,
          nameAr: cleanName,
          sortOrder: nextOrder,
        ),
      );
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.emenuManage,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_EMENU_SECTION_CREATE', e));
    }
  }

  // ------------------------------------------------------------------- items

  @override
  Future<Either<Failure, EMenuItemEntity>> addItem({
    required AccessContext accessContext,
    required String companyId,
    required String menuId,
    String? sectionId,
    String? productId,
    required String nameAr,
    String? descriptionAr,
    required int priceMinor,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.emenuManage,
      );
      var resolvedName = nameAr.trim();
      var resolvedPrice = priceMinor;

      // Pull the name and default sale price from the catalog when the item is
      // linked to a product and no explicit values were supplied.
      if (productId != null && (resolvedName.isEmpty || resolvedPrice <= 0)) {
        final productRows = await _db.customSelect(
          '''
          SELECT p.name_ar, v.sale_price_minor
          FROM products p
          LEFT JOIN product_variants v
            ON v.company_id = p.company_id AND v.product_id = p.id AND v.is_active = 1
          WHERE p.company_id = ? AND p.id = ?
          ORDER BY v.variant_code = 'DEFAULT' DESC
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(productId),
          ],
        ).get();
        if (productRows.isNotEmpty) {
          if (resolvedName.isEmpty) {
            resolvedName = productRows.first.read<String>('name_ar');
          }
          if (resolvedPrice <= 0) {
            resolvedPrice =
                productRows.first.read<int?>('sale_price_minor') ?? 0;
          }
        }
      }

      if (resolvedName.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_EMENU_ITEM_NAME_REQUIRED',
            messageAr: 'اسم الصنف في المنيو مطلوب.',
            messageEn: 'Menu item name is required.',
          ),
        );
      }
      if (resolvedPrice < 0) {
        return const Left(
          ValidationFailure(
            code: 'ERR_EMENU_ITEM_INVALID_PRICE',
            messageAr: 'سعر الصنف غير صحيح.',
            messageEn: 'Item price is invalid.',
          ),
        );
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      final id = IdGenerator.newUuidV7();
      final orderRows = await _db.customSelect(
        'SELECT COALESCE(MAX(sort_order), 0) AS m FROM emenus_items WHERE company_id = ? AND emenu_id = ?;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(menuId),
        ],
      ).get();
      final nextOrder = orderRows.first.read<int>('m') + 1;
      await _db.customStatement(
        '''
        INSERT INTO emenus_items (
          id, company_id, emenu_id, section_id, product_id, name_ar,
          description_ar, price_minor, is_available, sort_order, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?);
        ''',
        [
          id,
          companyId,
          menuId,
          sectionId,
          productId,
          resolvedName,
          descriptionAr,
          resolvedPrice,
          nextOrder,
          now,
          now,
        ],
      );
      return Right(
        EMenuItemEntity(
          id: id,
          emenuId: menuId,
          sectionId: sectionId,
          productId: productId,
          nameAr: resolvedName,
          descriptionAr: descriptionAr,
          priceMinor: resolvedPrice,
          sortOrder: nextOrder,
        ),
      );
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.emenuManage,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_EMENU_ITEM_CREATE', e));
    }
  }

  @override
  Future<Either<Failure, Unit>> setItemAvailability({
    required AccessContext accessContext,
    required String companyId,
    required String itemId,
    required bool isAvailable,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.emenuManage,
      );
      await _db.customStatement(
        'UPDATE emenus_items SET is_available = ?, updated_at = ?, sync_version = sync_version + 1 '
        'WHERE company_id = ? AND id = ?;',
        [
          isAvailable ? 1 : 0,
          DateTime.now().millisecondsSinceEpoch,
          companyId,
          itemId,
        ],
      );
      return const Right(unit);
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.emenuManage,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_EMENU_ITEM_UPDATE', e));
    }
  }

  @override
  Future<Either<Failure, Unit>> deleteItem({
    required AccessContext accessContext,
    required String companyId,
    required String itemId,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.emenuManage,
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.customStatement(
        'UPDATE emenus_items SET deleted_at = ?, updated_at = ?, sync_version = sync_version + 1 '
        'WHERE company_id = ? AND id = ?;',
        [now, now, companyId, itemId],
      );
      return const Right(unit);
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.emenuManage,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_EMENU_ITEM_DELETE', e));
    }
  }

  // ------------------------------------------------------------------ orders

  @override
  Future<Either<Failure, List<EMenuOrderEntity>>> getOrders({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    List<EMenuOrderStatus>? statuses,
    int limit = 100,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.emenuOrdersOperate,
      );
      final statusClause = (statuses == null || statuses.isEmpty)
          ? ''
          : 'AND status IN (${List.filled(statuses.length, '?').join(', ')})';
      final rows = await _db.customSelect(
        '''
        SELECT * FROM emenus_orders
        WHERE company_id = ? AND deleted_at IS NULL
          ${branchId != null ? 'AND branch_id = ?' : ''}
          $statusClause
        ORDER BY created_at DESC
        LIMIT ?;
        ''',
        variables: [
          Variable.withString(companyId),
          if (branchId != null) Variable.withString(branchId),
          if (statuses != null)
            for (final s in statuses) Variable.withString(s.code),
          Variable.withInt(limit.clamp(1, 500)),
        ],
      ).get();

      final orders = <EMenuOrderEntity>[];
      for (final row in rows) {
        final orderId = row.read<String>('id');
        final lines = await _linesFor(companyId, orderId);
        orders.add(_orderFromRow(row, lines: lines));
      }
      return Right(orders);
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.emenuOrdersOperate,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_EMENU_ORDERS_LOAD', e));
    }
  }

  @override
  Future<Either<Failure, EMenuOrderEntity>> getOrderById({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.emenuOrdersOperate,
      );
      final rows = await _db.customSelect(
        'SELECT * FROM emenus_orders WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(orderId),
        ],
      ).get();
      if (rows.isEmpty) {
        return const Left(
          DatabaseFailure(
            code: 'ERR_EMENU_ORDER_NOT_FOUND',
            messageAr: 'الطلب غير موجود.',
            messageEn: 'Order not found.',
          ),
        );
      }
      final lines = await _linesFor(companyId, orderId);
      final eventRows = await _db.customSelect(
        '''
        SELECT * FROM emenus_order_events
        WHERE company_id = ? AND order_id = ?
        ORDER BY created_at ASC;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(orderId),
        ],
      ).get();
      final events = [
        for (final e in eventRows)
          EMenuOrderEventEntity(
            id: e.read<String>('id'),
            fromStatus: e.read<String?>('from_status'),
            toStatus: e.read<String>('to_status'),
            actorName: e.read<String?>('actor_name_snapshot'),
            note: e.read<String?>('note'),
            createdAt: e.read<int>('created_at'),
          ),
      ];
      return Right(_orderFromRow(rows.first, lines: lines, events: events));
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.emenuOrdersOperate,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_EMENU_ORDER_LOAD', e));
    }
  }

  @override
  Future<Either<Failure, EMenuOrdersSummary>> getOrdersSummary({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.emenuOrdersOperate,
      );
      final now = DateTime.now();
      final startOfDay =
          DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;
      final rows = await _db.customSelect(
        '''
        SELECT
          SUM(CASE WHEN status = 'NEW' THEN 1 ELSE 0 END) AS new_count,
          SUM(CASE WHEN status IN ('ACCEPTED','PREPARING') THEN 1 ELSE 0 END) AS preparing_count,
          SUM(CASE WHEN status = 'READY' THEN 1 ELSE 0 END) AS ready_count,
          SUM(CASE WHEN status = 'FULFILLED' AND fulfilled_at >= ? THEN 1 ELSE 0 END) AS fulfilled_today,
          SUM(CASE WHEN status = 'FULFILLED' AND fulfilled_at >= ? THEN total_minor ELSE 0 END) AS revenue_today
        FROM emenus_orders
        WHERE company_id = ? AND deleted_at IS NULL
          ${branchId != null ? 'AND branch_id = ?' : ''};
        ''',
        variables: [
          Variable.withInt(startOfDay),
          Variable.withInt(startOfDay),
          Variable.withString(companyId),
          if (branchId != null) Variable.withString(branchId),
        ],
      ).get();
      if (rows.isEmpty) return const Right(EMenuOrdersSummary());
      final r = rows.first;
      return Right(
        EMenuOrdersSummary(
          newCount: r.read<int?>('new_count') ?? 0,
          preparingCount: r.read<int?>('preparing_count') ?? 0,
          readyCount: r.read<int?>('ready_count') ?? 0,
          fulfilledTodayCount: r.read<int?>('fulfilled_today') ?? 0,
          revenueTodayMinor: r.read<int?>('revenue_today') ?? 0,
        ),
      );
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.emenuOrdersOperate,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_EMENU_ORDERS_SUMMARY', e));
    }
  }

  @override
  Future<Either<Failure, EMenuOrderEntity>> ingestExternalOrder({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required EMenuOrderPayload payload,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.emenuOrdersOperate,
      );
      final externalRef = payload.externalRef.trim();
      if (externalRef.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_EMENU_ORDER_EXTERNAL_REF_REQUIRED',
            messageAr: 'مرجع الطلب الخارجي مطلوب لمنع التكرار.',
            messageEn: 'An external reference is required to deduplicate orders.',
          ),
        );
      }
      if (payload.lines.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_EMENU_ORDER_EMPTY',
            messageAr: 'الطلب لا يحتوي على أي أصناف.',
            messageEn: 'The order has no lines.',
          ),
        );
      }

      // Idempotency: the same external reference never creates a second order.
      final existing = await _db.customSelect(
        'SELECT id FROM emenus_orders WHERE company_id = ? AND external_ref = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(externalRef),
        ],
      ).get();
      if (existing.isNotEmpty) {
        return await getOrderById(
          accessContext: accessContext,
          companyId: companyId,
          orderId: existing.first.read<String>('id'),
        );
      }

      String? menuId;
      var taxBps = 0;
      var serviceFeeBps = 0;
      var minOrderMinor = 0;
      if (payload.emenuSlug != null && payload.emenuSlug!.isNotEmpty) {
        final menuRows = await _db.customSelect(
          '''
          SELECT id, tax_bps, service_fee_bps, min_order_minor, accepts_orders
          FROM emenus
          WHERE company_id = ? AND slug = ? AND deleted_at IS NULL LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(payload.emenuSlug!),
          ],
        ).get();
        if (menuRows.isEmpty) {
          return const Left(
            ValidationFailure(
              code: 'ERR_EMENU_NOT_FOUND',
              messageAr: 'المنيو المطلوب غير موجود.',
              messageEn: 'The referenced menu does not exist.',
            ),
          );
        }
        final menu = menuRows.first;
        if (menu.read<int>('accepts_orders') != 1) {
          return const Left(
            ConflictFailure(
              code: 'ERR_EMENU_ORDERS_DISABLED',
              messageAr: 'استقبال الطلبات متوقف على هذا المنيو.',
              messageEn: 'Order intake is disabled for this menu.',
            ),
          );
        }
        menuId = menu.read<String>('id');
        taxBps = menu.read<int>('tax_bps');
        serviceFeeBps = menu.read<int>('service_fee_bps');
        minOrderMinor = menu.read<int>('min_order_minor');
      }

      var subtotal = 0;
      for (final line in payload.lines) {
        if (line.quantityScaled <= 0 || line.unitPriceMinor < 0) {
          return const Left(
            ValidationFailure(
              code: 'ERR_EMENU_ORDER_INVALID_LINE',
              messageAr: 'كمية أو سعر أحد الأصناف غير صحيح.',
              messageEn: 'One of the order lines has an invalid quantity or price.',
            ),
          );
        }
        subtotal += (line.quantityScaled * line.unitPriceMinor) ~/ _scale;
      }
      if (minOrderMinor > 0 && subtotal < minOrderMinor) {
        return Left(
          ValidationFailure(
            code: 'ERR_EMENU_ORDER_BELOW_MINIMUM',
            messageAr:
                'قيمة الطلب أقل من الحد الأدنى (${(minOrderMinor / 100).toStringAsFixed(2)}).',
            messageEn: 'Order total is below the menu minimum.',
          ),
        );
      }

      final taxMinor = (subtotal * taxBps) ~/ 10000;
      final serviceMinor = (subtotal * serviceFeeBps) ~/ 10000;
      final deliveryMinor = payload.deliveryFeeMinor ?? 0;
      final total = subtotal + taxMinor + serviceMinor + deliveryMinor;

      final now = DateTime.now().millisecondsSinceEpoch;
      final createdAt = payload.createdAtMs ?? now;
      final orderId = IdGenerator.newUuidV7();
      final orderNumber = await _nextOrderNumber(companyId, now);

      await _db.transaction(() async {
        await _db.customStatement(
          '''
          INSERT INTO emenus_orders (
            id, company_id, branch_id, emenu_id, order_number, channel, order_type,
            customer_name, customer_phone, table_number, delivery_address,
            status, payment_status, subtotal_minor, tax_minor, service_fee_minor,
            delivery_fee_minor, discount_minor, total_minor, notes, source,
            external_ref, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, 'EMENU', ?, ?, ?, ?, ?, 'NEW', 'UNPAID',
            ?, ?, ?, ?, 0, ?, ?, 'QR', ?, ?, ?);
          ''',
          [
            orderId,
            companyId,
            branchId,
            menuId,
            orderNumber,
            payload.orderType,
            payload.customerName,
            payload.customerPhone,
            payload.tableNumber,
            payload.deliveryAddress,
            subtotal,
            taxMinor,
            serviceMinor,
            deliveryMinor,
            total,
            payload.notes,
            externalRef,
            createdAt,
            now,
          ],
        );
        for (final line in payload.lines) {
          await _db.customStatement(
            '''
            INSERT INTO emenus_order_lines (
              id, company_id, order_id, product_id, item_name_snapshot,
              quantity_scaled, unit_price_minor, line_total_minor, notes, created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            ''',
            [
              IdGenerator.newUuidV7(),
              companyId,
              orderId,
              line.productId,
              line.itemName,
              line.quantityScaled,
              line.unitPriceMinor,
              (line.quantityScaled * line.unitPriceMinor) ~/ _scale,
              line.notes,
              now,
            ],
          );
        }
        await _db.customStatement(
          '''
          INSERT INTO emenus_order_events (
            id, company_id, order_id, from_status, to_status,
            actor_user_id, actor_name_snapshot, note, created_at
          ) VALUES (?, ?, ?, NULL, 'NEW', NULL, ?, ?, ?);
          ''',
          [
            IdGenerator.newUuidV7(),
            companyId,
            orderId,
            'MENU',
            'الطلب وصل من المنيو الإلكتروني',
            now,
          ],
        );
      });

      return await getOrderById(
        accessContext: accessContext,
        companyId: companyId,
        orderId: orderId,
      );
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.emenuOrdersOperate,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_EMENU_ORDER_INGEST', e));
    }
  }

  @override
  Future<Either<Failure, EMenuOrderEntity>> changeOrderStatus({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required EMenuOrderStatus toStatus,
    String? note,
    String actorName = '',
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.emenuOrdersOperate,
      );
      final currentRes = await getOrderById(
        accessContext: accessContext,
        companyId: companyId,
        orderId: orderId,
      );
      final order = currentRes.fold<EMenuOrderEntity?>((_) => null, (o) => o);
      if (order == null) {
        return const Left(
          DatabaseFailure(
            code: 'ERR_EMENU_ORDER_NOT_FOUND',
            messageAr: 'الطلب غير موجود.',
            messageEn: 'Order not found.',
          ),
        );
      }
      if (order.status == toStatus) return Right(order);
      if (!order.status.allowedNext.contains(toStatus)) {
        return Left(
          ConflictFailure(
            code: 'ERR_EMENU_ORDER_INVALID_TRANSITION',
            messageAr:
                'لا يمكن نقل الطلب من "${order.status.labelAr()}" إلى "${toStatus.labelAr()}".',
            messageEn:
                'Invalid order transition from ${order.status.code} to ${toStatus.code}.',
          ),
        );
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          UPDATE emenus_orders
          SET status = ?,
              accepted_at = CASE WHEN ? = 'ACCEPTED' THEN ? ELSE accepted_at END,
              ready_at = CASE WHEN ? = 'READY' THEN ? ELSE ready_at END,
              fulfilled_at = CASE WHEN ? = 'FULFILLED' THEN ? ELSE fulfilled_at END,
              cancelled_at = CASE WHEN ? IN ('CANCELLED','REJECTED') THEN ? ELSE cancelled_at END,
              rejection_reason = CASE WHEN ? = 'REJECTED' THEN ? ELSE rejection_reason END,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            toStatus.code,
            toStatus.code,
            now,
            toStatus.code,
            now,
            toStatus.code,
            now,
            toStatus.code,
            now,
            toStatus.code,
            note,
            now,
            companyId,
            orderId,
          ],
        );
        await _db.customStatement(
          '''
          INSERT INTO emenus_order_events (
            id, company_id, order_id, from_status, to_status,
            actor_user_id, actor_name_snapshot, note, created_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            IdGenerator.newUuidV7(),
            companyId,
            orderId,
            order.status.code,
            toStatus.code,
            accessContext.actorUserId,
            actorName,
            note,
            now,
          ],
        );
      });

      return await getOrderById(
        accessContext: accessContext,
        companyId: companyId,
        orderId: orderId,
      );
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.emenuOrdersOperate,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_EMENU_ORDER_STATUS', e));
    }
  }

  // ----------------------------------------------------------------- helpers

  Future<List<EMenuOrderLineEntity>> _linesFor(
    String companyId,
    String orderId,
  ) async {
    final rows = await _db.customSelect(
      '''
      SELECT * FROM emenus_order_lines
      WHERE company_id = ? AND order_id = ?
      ORDER BY created_at ASC;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(orderId),
      ],
    ).get();
    return [
      for (final r in rows)
        EMenuOrderLineEntity(
          id: r.read<String>('id'),
          productId: r.read<String?>('product_id'),
          itemNameSnapshot: r.read<String>('item_name_snapshot'),
          quantityScaled: r.read<int>('quantity_scaled'),
          unitPriceMinor: r.read<int>('unit_price_minor'),
          lineTotalMinor: r.read<int>('line_total_minor'),
          notes: r.read<String?>('notes'),
        ),
    ];
  }

  Future<String> _nextOrderNumber(String companyId, int nowMs) async {
    final d = DateTime.fromMillisecondsSinceEpoch(nowMs);
    final stamp =
        '${d.year % 100}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';
    final rows = await _db.customSelect(
      'SELECT COUNT(*) AS c FROM emenus_orders WHERE company_id = ? AND order_number LIKE ?;',
      variables: [
        Variable.withString(companyId),
        Variable.withString('EMN-$stamp-%'),
      ],
    ).get();
    final count = rows.isEmpty ? 0 : rows.first.read<int>('c');
    return 'EMN-$stamp-${(count + 1).toString().padLeft(3, '0')}';
  }

  EMenuEntity _menuFromRow(QueryRow row) {
    return EMenuEntity(
      id: row.read<String>('id'),
      companyId: row.read<String>('company_id'),
      branchId: row.read<String>('branch_id'),
      slug: row.read<String>('slug'),
      nameAr: row.read<String>('name_ar'),
      nameEn: row.read<String?>('name_en'),
      descriptionAr: row.read<String?>('description_ar'),
      currencyCode: row.read<String>('currency_code'),
      isPublished: row.read<int>('is_published') == 1,
      acceptsOrders: row.read<int>('accepts_orders') == 1,
      requiresTableNumber: row.read<int>('requires_table_number') == 1,
      whatsappPhone: row.read<String?>('whatsapp_phone'),
      taxBps: row.read<int>('tax_bps'),
      serviceFeeBps: row.read<int>('service_fee_bps'),
      minOrderMinor: row.read<int>('min_order_minor'),
      publicUrl: row.read<String?>('public_url'),
    );
  }

  EMenuItemEntity _itemFromRow(QueryRow row) {
    return EMenuItemEntity(
      id: row.read<String>('id'),
      emenuId: row.read<String>('emenu_id'),
      sectionId: row.read<String?>('section_id'),
      productId: row.read<String?>('product_id'),
      nameAr: row.read<String>('name_ar'),
      nameEn: row.read<String?>('name_en'),
      descriptionAr: row.read<String?>('description_ar'),
      priceMinor: row.read<int>('price_minor'),
      isAvailable: row.read<int>('is_available') == 1,
      sortOrder: row.read<int>('sort_order'),
    );
  }

  EMenuOrderEntity _orderFromRow(
    QueryRow row, {
    List<EMenuOrderLineEntity> lines = const [],
    List<EMenuOrderEventEntity> events = const [],
  }) {
    return EMenuOrderEntity(
      id: row.read<String>('id'),
      companyId: row.read<String>('company_id'),
      branchId: row.read<String>('branch_id'),
      emenuId: row.read<String?>('emenu_id'),
      orderNumber: row.read<String>('order_number'),
      channel: row.read<String>('channel'),
      orderType: EMenuOrderType.fromCode(row.read<String>('order_type')),
      customerName: row.read<String?>('customer_name'),
      customerPhone: row.read<String?>('customer_phone'),
      tableNumber: row.read<String?>('table_number'),
      deliveryAddress: row.read<String?>('delivery_address'),
      status: EMenuOrderStatus.fromCode(row.read<String>('status')),
      paymentStatus: row.read<String>('payment_status'),
      subtotalMinor: row.read<int>('subtotal_minor'),
      taxMinor: row.read<int>('tax_minor'),
      serviceFeeMinor: row.read<int>('service_fee_minor'),
      deliveryFeeMinor: row.read<int>('delivery_fee_minor'),
      discountMinor: row.read<int>('discount_minor'),
      totalMinor: row.read<int>('total_minor'),
      notes: row.read<String?>('notes'),
      rejectionReason: row.read<String?>('rejection_reason'),
      source: row.read<String>('source'),
      externalRef: row.read<String?>('external_ref'),
      createdAt: row.read<int>('created_at'),
      updatedAt: row.read<int>('updated_at'),
      lines: lines,
      events: events,
    );
  }

  DatabaseFailure _dbFailure(String code, Object error) {
    return DatabaseFailure(
      code: code,
      messageAr: 'تعذر تنفيذ العملية على قاعدة البيانات المحلية.',
      messageEn: 'Local database operation failed: $error',
    );
  }
}
