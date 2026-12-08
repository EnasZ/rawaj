import 'package:drift/drift.dart';
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/delivery/domain/entities/delivery_entities.dart';
import 'package:bizflow/features/delivery/domain/repositories/i_delivery_repository.dart';
import 'package:bizflow/features/delivery/domain/services/delivery_calculator.dart';

class DeliveryRepositoryImpl implements IDeliveryRepository {
  final AppDatabase _db;

  const DeliveryRepositoryImpl(this._db);

  bool _canManageReps(AccessContext ctx) =>
      ctx.hasPermission(PermissionKeys.employeesManage);

  bool _canDeliver(AccessContext ctx) =>
      ctx.hasPermission(PermissionKeys.posOperate) ||
      ctx.hasPermission(PermissionKeys.employeesManage);

  @override
  Future<Either<Failure, List<DeliveryRepEntity>>> listReps({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    bool includeInactive = false,
  }) async {
    if (!_canDeliver(accessContext)) {
      return Left(AuthorizationFailure(
        requiredPermission: PermissionKeys.posOperate,
      ));
    }
    try {
      final rows = await _db.customSelect(
        '''
        SELECT * FROM delivery_reps
        WHERE company_id = ?
          AND deleted_at IS NULL
          AND (? IS NULL OR branch_id = ? OR branch_id IS NULL)
          AND (? = 1 OR is_active = 1)
        ORDER BY name_ar ASC;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable<String>(branchId),
          Variable<String>(branchId),
          Variable.withInt(includeInactive ? 1 : 0),
        ],
      ).get();
      return Right(rows.map(_mapRep).toList(growable: false));
    } catch (e) {
      return Left(DatabaseFailure(
        code: 'ERR_DELIVERY_REPS_LIST',
        messageAr: 'تعذر تحميل مندوبي التوصيل: $e',
        messageEn: 'Failed to load delivery reps: $e',
      ));
    }
  }

  @override
  Future<Either<Failure, DeliveryRepEntity>> saveRep({
    required AccessContext accessContext,
    required String companyId,
    String? id,
    required String code,
    required String nameAr,
    String? branchId,
    String? phone,
    String? vehicleType,
    int feePerDeliveryMinor = 0,
    bool isActive = true,
    String? notes,
  }) async {
    if (!_canManageReps(accessContext)) {
      return Left(AuthorizationFailure(
        requiredPermission: PermissionKeys.employeesManage,
      ));
    }
    final cleanCode = code.trim();
    final cleanName = nameAr.trim();
    if (cleanCode.isEmpty || cleanName.isEmpty) {
      return const Left(ValidationFailure(
        code: 'ERR_DELIVERY_REP_FIELDS',
        messageAr: 'كود المندوب واسمه مطلوبان.',
        messageEn: 'Rep code and name are required.',
      ));
    }
    final feeError = DeliveryCalculator.validateFee(feePerDeliveryMinor);
    if (feeError != null) {
      return Left(ValidationFailure(
        code: 'ERR_DELIVERY_REP_FEE',
        messageAr: feeError,
        messageEn: 'Delivery fee cannot be negative.',
      ));
    }
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final repId = (id == null || id.trim().isEmpty)
          ? IdGenerator.newUuidV7()
          : id.trim();
      final duplicate = await _db.customSelect(
        '''
        SELECT id FROM delivery_reps
        WHERE company_id = ? AND code = ? AND id <> ?
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(cleanCode),
          Variable.withString(repId),
        ],
      ).get();
      if (duplicate.isNotEmpty) {
        return const Left(ConflictFailure(
          code: 'ERR_DELIVERY_REP_CODE_TAKEN',
          messageAr: 'كود المندوب مستخدم بالفعل في هذه الشركة.',
          messageEn: 'This rep code is already used in this company.',
        ));
      }
      final existing = await _db.customSelect(
        'SELECT id FROM delivery_reps WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(repId),
        ],
      ).get();
      if (existing.isEmpty) {
        await _db.customStatement(
          '''
          INSERT INTO delivery_reps (
            id, company_id, branch_id, code, name_ar, phone, vehicle_type,
            fee_per_delivery_minor, is_active, notes, created_at, updated_at,
            sync_version, sync_status
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 'LOCAL_ONLY');
          ''',
          [
            repId,
            companyId,
            branchId?.trim(),
            cleanCode,
            cleanName,
            phone?.trim(),
            vehicleType?.trim(),
            feePerDeliveryMinor,
            isActive ? 1 : 0,
            notes?.trim(),
            now,
            now,
          ],
        );
      } else {
        await _db.customStatement(
          '''
          UPDATE delivery_reps
          SET branch_id = ?, code = ?, name_ar = ?, phone = ?,
              vehicle_type = ?, fee_per_delivery_minor = ?, is_active = ?,
              notes = ?, updated_at = ?,
              sync_version = sync_version + 1, sync_status = 'LOCAL_ONLY'
          WHERE company_id = ? AND id = ?;
          ''',
          [
            branchId?.trim(),
            cleanCode,
            cleanName,
            phone?.trim(),
            vehicleType?.trim(),
            feePerDeliveryMinor,
            isActive ? 1 : 0,
            notes?.trim(),
            now,
            companyId,
            repId,
          ],
        );
      }
      final row = await _db.customSelect(
        'SELECT * FROM delivery_reps WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(repId),
        ],
      ).get();
      if (row.isEmpty) {
        return const Left(DatabaseFailure(
          code: 'ERR_DELIVERY_REP_NOT_FOUND',
          messageAr: 'تعذر حفظ بيانات المندوب.',
          messageEn: 'Could not save the rep.',
        ));
      }
      return Right(_mapRep(row.first));
    } catch (e) {
      return Left(DatabaseFailure(
        code: 'ERR_DELIVERY_REP_SAVE',
        messageAr: 'تعذر حفظ بيانات المندوب: $e',
        messageEn: 'Failed to save the rep: $e',
      ));
    }
  }

  @override
  Future<Either<Failure, DeliveryAssignmentEntity>> assignInvoice({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String repId,
    required String invoiceNumber,
    String? invoiceId,
    String? customerName,
    String? deliveryAddress,
    int deliveryFeeMinor = 0,
    String? note,
  }) async {
    if (!_canDeliver(accessContext)) {
      return Left(AuthorizationFailure(
        requiredPermission: PermissionKeys.posOperate,
      ));
    }
    final cleanNumber = invoiceNumber.trim();
    if (cleanNumber.isEmpty || repId.trim().isEmpty) {
      return const Left(ValidationFailure(
        code: 'ERR_DELIVERY_ASSIGN_FIELDS',
        messageAr: 'رقم الفاتورة والمندوب مطلوبان.',
        messageEn: 'Invoice number and rep are required.',
      ));
    }
    if (deliveryFeeMinor < 0) {
      return const Left(ValidationFailure(
        code: 'ERR_DELIVERY_FEE_NEGATIVE',
        messageAr: 'قيمة التوصيل لا يمكن أن تكون بالسالب.',
        messageEn: 'Delivery fee cannot be negative.',
      ));
    }
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final rep = await _db.customSelect(
        'SELECT id, is_active FROM delivery_reps WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(repId),
        ],
      ).get();
      if (rep.isEmpty || rep.first.read<int>('is_active') != 1) {
        return const Left(ValidationFailure(
          code: 'ERR_DELIVERY_REP_INACTIVE',
          messageAr: 'المندوب غير موجود أو غير نشط.',
          messageEn: 'Rep is missing or inactive.',
        ));
      }
      final assignmentId = IdGenerator.newUuidV7();
      await _db.customStatement(
        '''
        INSERT INTO delivery_assignments (
          id, company_id, branch_id, rep_id, invoice_id, invoice_number,
          customer_name, delivery_address, delivery_fee_minor, status,
          assigned_at, delivered_at, note, idempotency_key, created_at,
          updated_at, sync_version, sync_status
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'ASSIGNED', ?, NULL, ?, ?, ?, ?, 1, 'LOCAL_ONLY');
        ''',
        [
          assignmentId,
          companyId,
          branchId,
          repId,
          invoiceId?.trim(),
          cleanNumber,
          customerName?.trim(),
          deliveryAddress?.trim(),
          deliveryFeeMinor,
          now,
          note?.trim(),
          'delivery-assign-$assignmentId',
          now,
          now,
        ],
      );
      final row = await _db.customSelect(
        'SELECT * FROM delivery_assignments WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(assignmentId),
        ],
      ).get();
      return Right(_mapAssignment(row.first));
    } catch (e) {
      return Left(DatabaseFailure(
        code: 'ERR_DELIVERY_ASSIGN',
        messageAr: 'تعذر إسناد الفاتورة للمندوب: $e',
        messageEn: 'Failed to assign the invoice: $e',
      ));
    }
  }

  @override
  Future<Either<Failure, DeliveryAssignmentEntity>> markDelivered({
    required AccessContext accessContext,
    required String companyId,
    required String assignmentId,
  }) async {
    return _changeStatus(
      accessContext: accessContext,
      companyId: companyId,
      assignmentId: assignmentId,
      status: DeliveryStatus.delivered,
      note: null,
    );
  }

  @override
  Future<Either<Failure, DeliveryAssignmentEntity>> cancelAssignment({
    required AccessContext accessContext,
    required String companyId,
    required String assignmentId,
    String? reason,
  }) async {
    return _changeStatus(
      accessContext: accessContext,
      companyId: companyId,
      assignmentId: assignmentId,
      status: DeliveryStatus.cancelled,
      note: reason,
    );
  }

  Future<Either<Failure, DeliveryAssignmentEntity>> _changeStatus({
    required AccessContext accessContext,
    required String companyId,
    required String assignmentId,
    required DeliveryStatus status,
    String? note,
  }) async {
    if (!_canDeliver(accessContext)) {
      return Left(AuthorizationFailure(
        requiredPermission: PermissionKeys.posOperate,
      ));
    }
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final existing = await _db.customSelect(
        'SELECT status FROM delivery_assignments WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(assignmentId),
        ],
      ).get();
      if (existing.isEmpty) {
        return const Left(ValidationFailure(
          code: 'ERR_DELIVERY_ASSIGNMENT_NOT_FOUND',
          messageAr: 'إسناد التوصيل غير موجود.',
          messageEn: 'Delivery assignment not found.',
        ));
      }
      final current = DeliveryStatus.fromCode(existing.first.read<String>('status'));
      if (current != DeliveryStatus.assigned) {
        return Left(ValidationFailure(
          code: 'ERR_DELIVERY_ASSIGNMENT_CLOSED',
          messageAr: 'هذا الطلب ${current.labelAr} بالفعل.',
          messageEn: 'This delivery is already ${current.code}.',
        ));
      }
      await _db.customStatement(
        '''
        UPDATE delivery_assignments
        SET status = ?, delivered_at = ?, note = COALESCE(?, note),
            updated_at = ?, sync_version = sync_version + 1,
            sync_status = 'LOCAL_ONLY'
        WHERE company_id = ? AND id = ?;
        ''',
        [
          status.code,
          status == DeliveryStatus.delivered ? now : null,
          note?.trim(),
          now,
          companyId,
          assignmentId,
        ],
      );
      final row = await _db.customSelect(
        'SELECT * FROM delivery_assignments WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(assignmentId),
        ],
      ).get();
      return Right(_mapAssignment(row.first));
    } catch (e) {
      return Left(DatabaseFailure(
        code: 'ERR_DELIVERY_STATUS',
        messageAr: 'تعذر تحديث حالة التوصيل: $e',
        messageEn: 'Failed to update the delivery status: $e',
      ));
    }
  }

  @override
  Future<Either<Failure, List<DeliveryAssignmentEntity>>> listAssignments({
    required AccessContext accessContext,
    required String companyId,
    String? repId,
    DeliveryStatus? status,
    int limit = 200,
  }) async {
    if (!_canDeliver(accessContext)) {
      return Left(AuthorizationFailure(
        requiredPermission: PermissionKeys.posOperate,
      ));
    }
    try {
      final rows = await _db.customSelect(
        '''
        SELECT * FROM delivery_assignments
        WHERE company_id = ?
          AND (? IS NULL OR rep_id = ?)
          AND (? IS NULL OR status = ?)
        ORDER BY assigned_at DESC
        LIMIT ?;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable<String>(repId),
          Variable<String>(repId),
          Variable<String>(status?.code),
          Variable<String>(status?.code),
          Variable.withInt(limit),
        ],
      ).get();
      return Right(rows.map(_mapAssignment).toList(growable: false));
    } catch (e) {
      return Left(DatabaseFailure(
        code: 'ERR_DELIVERY_ASSIGNMENTS_LIST',
        messageAr: 'تعذر تحميل طلبات التوصيل: $e',
        messageEn: 'Failed to load deliveries: $e',
      ));
    }
  }

  DeliveryRepEntity _mapRep(QueryRow row) {
    return DeliveryRepEntity(
      id: row.read<String>('id'),
      companyId: row.read<String>('company_id'),
      branchId: row.readNullable<String>('branch_id'),
      code: row.read<String>('code'),
      nameAr: row.read<String>('name_ar'),
      phone: row.readNullable<String>('phone'),
      vehicleType: row.readNullable<String>('vehicle_type'),
      feePerDeliveryMinor: row.read<int>('fee_per_delivery_minor'),
      isActive: row.read<int>('is_active') == 1,
      notes: row.readNullable<String>('notes'),
    );
  }

  DeliveryAssignmentEntity _mapAssignment(QueryRow row) {
    return DeliveryAssignmentEntity(
      id: row.read<String>('id'),
      companyId: row.read<String>('company_id'),
      branchId: row.read<String>('branch_id'),
      repId: row.read<String>('rep_id'),
      invoiceId: row.readNullable<String>('invoice_id'),
      invoiceNumber: row.read<String>('invoice_number'),
      customerName: row.readNullable<String>('customer_name'),
      deliveryAddress: row.readNullable<String>('delivery_address'),
      deliveryFeeMinor: row.read<int>('delivery_fee_minor'),
      status: DeliveryStatus.fromCode(row.read<String>('status')),
      assignedAtEpochMs: row.read<int>('assigned_at'),
      deliveredAtEpochMs: row.readNullable<int>('delivered_at'),
      note: row.readNullable<String>('note'),
    );
  }
}
