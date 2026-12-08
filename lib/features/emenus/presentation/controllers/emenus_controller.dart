import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:bizflow/features/emenus/data/repositories/emenus_repository_impl.dart';
import 'package:bizflow/features/emenus/domain/entities/emenus_entities.dart';
import 'package:bizflow/features/emenus/domain/repositories/i_emenus_repository.dart';

final emenusRepositoryProvider = Provider<IEMenusRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return EMenusRepositoryImpl(db);
});

AccessContext _accessContextOf(Ref ref) {
  final user = ref.read(authControllerProvider).valueOrNull;
  return user?.toAccessContext() ?? const AccessContext.unauthenticated();
}

// ---------------------------------------------------------------------------
// Menu builder
// ---------------------------------------------------------------------------

class EMenuBuilderState {
  final List<EMenuEntity> menus;
  final EMenuEntity? selectedMenu;
  final List<EMenuSectionEntity> sections;
  final String? errorMessageAr;
  final String? successMessageAr;

  const EMenuBuilderState({
    this.menus = const [],
    this.selectedMenu,
    this.sections = const [],
    this.errorMessageAr,
    this.successMessageAr,
  });

  int get totalItems =>
      sections.fold<int>(0, (sum, s) => sum + s.items.length);
  int get availableItems =>
      sections.fold<int>(0, (sum, s) => sum + s.visibleItemsCount);

  EMenuBuilderState copyWith({
    List<EMenuEntity>? menus,
    EMenuEntity? selectedMenu,
    List<EMenuSectionEntity>? sections,
    String? errorMessageAr,
    String? successMessageAr,
  }) {
    return EMenuBuilderState(
      menus: menus ?? this.menus,
      selectedMenu: selectedMenu ?? this.selectedMenu,
      sections: sections ?? this.sections,
      errorMessageAr: errorMessageAr,
      successMessageAr: successMessageAr,
    );
  }
}

final emenuBuilderControllerProvider =
    AsyncNotifierProvider<EMenuBuilderController, EMenuBuilderState>(
  EMenuBuilderController.new,
);

class EMenuBuilderController extends AsyncNotifier<EMenuBuilderState> {
  String _companyId = '';
  String _branchId = '';

  @override
  Future<EMenuBuilderState> build() async {
    final workspace = await ref.watch(companyControllerProvider.future);
    final user = ref.watch(authControllerProvider).valueOrNull;
    final company = workspace.activeCompany;
    if (company == null || user == null) return const EMenuBuilderState();
    _companyId = company.id;
    _branchId =
        user.defaultBranchId ?? workspace.branches.firstOrNull?.id ?? '';

    final repo = ref.watch(emenusRepositoryProvider);
    final ctx = user.toAccessContext();
    final menusRes = await repo.getMenus(
      accessContext: ctx,
      companyId: _companyId,
      branchId: _branchId.isEmpty ? null : _branchId,
    );
    final menus = menusRes.fold((_) => const <EMenuEntity>[], (m) => m);
    final selected = menus.isNotEmpty ? menus.first : null;
    final sections = selected == null
        ? const <EMenuSectionEntity>[]
        : (await repo.getMenuSections(
            accessContext: ctx,
            companyId: _companyId,
            menuId: selected.id,
          ))
            .fold((_) => const <EMenuSectionEntity>[], (s) => s);

    return EMenuBuilderState(
      menus: menus,
      selectedMenu: selected,
      sections: sections,
      errorMessageAr:
          menusRes.fold<Failure?>((f) => f, (_) => null)?.messageAr,
    );
  }

  Future<void> selectMenu(EMenuEntity menu) async {
    final current = state.valueOrNull ?? const EMenuBuilderState();
    final sections = (await ref.read(emenusRepositoryProvider).getMenuSections(
          accessContext: _accessContextOf(ref),
          companyId: _companyId,
          menuId: menu.id,
        ))
        .fold((_) => const <EMenuSectionEntity>[], (s) => s);
    state = AsyncData(
      current.copyWith(selectedMenu: menu, sections: sections),
    );
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  Future<bool> createMenu({
    required String slug,
    required String nameAr,
    String? descriptionAr,
    int taxBps = 0,
    int serviceFeeBps = 0,
    bool requiresTableNumber = false,
    String? whatsappPhone,
  }) async {
    final result = await ref.read(emenusRepositoryProvider).createMenu(
          accessContext: _accessContextOf(ref),
          companyId: _companyId,
          branchId: _branchId,
          slug: slug,
          nameAr: nameAr,
          descriptionAr: descriptionAr,
          taxBps: taxBps,
          serviceFeeBps: serviceFeeBps,
          requiresTableNumber: requiresTableNumber,
          whatsappPhone: whatsappPhone,
        );
    return _finish(result, 'تم إنشاء المنيو الإلكتروني.');
  }

  Future<bool> updateSettings({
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
    final menu = state.valueOrNull?.selectedMenu;
    if (menu == null) return false;
    final result =
        await ref.read(emenusRepositoryProvider).updateMenuSettings(
              accessContext: _accessContextOf(ref),
              companyId: _companyId,
              menuId: menu.id,
              nameAr: nameAr,
              descriptionAr: descriptionAr,
              isPublished: isPublished,
              acceptsOrders: acceptsOrders,
              requiresTableNumber: requiresTableNumber,
              whatsappPhone: whatsappPhone,
              taxBps: taxBps,
              serviceFeeBps: serviceFeeBps,
              minOrderMinor: minOrderMinor,
              publicUrl: publicUrl,
            );
    return _finish(result, 'تم حفظ إعدادات المنيو.');
  }

  Future<bool> createSection(String nameAr) async {
    final menu = state.valueOrNull?.selectedMenu;
    if (menu == null) return false;
    final result = await ref.read(emenusRepositoryProvider).createSection(
          accessContext: _accessContextOf(ref),
          companyId: _companyId,
          menuId: menu.id,
          nameAr: nameAr,
        );
    return _finish(result, 'تم إضافة القسم.');
  }

  Future<bool> addItem({
    String? sectionId,
    String? productId,
    required String nameAr,
    String? descriptionAr,
    required int priceMinor,
  }) async {
    final menu = state.valueOrNull?.selectedMenu;
    if (menu == null) return false;
    final result = await ref.read(emenusRepositoryProvider).addItem(
          accessContext: _accessContextOf(ref),
          companyId: _companyId,
          menuId: menu.id,
          sectionId: sectionId,
          productId: productId,
          nameAr: nameAr,
          descriptionAr: descriptionAr,
          priceMinor: priceMinor,
        );
    return _finish(result, 'تم إضافة الصنف للمنيو.');
  }

  Future<bool> toggleItem(EMenuItemEntity item) async {
    final result =
        await ref.read(emenusRepositoryProvider).setItemAvailability(
              accessContext: _accessContextOf(ref),
              companyId: _companyId,
              itemId: item.id,
              isAvailable: !item.isAvailable,
            );
    return _finish(
      result,
      item.isAvailable ? 'تم إخفاء الصنف.' : 'تم إظهار الصنف.',
    );
  }

  Future<bool> deleteItem(EMenuItemEntity item) async {
    final result = await ref.read(emenusRepositoryProvider).deleteItem(
          accessContext: _accessContextOf(ref),
          companyId: _companyId,
          itemId: item.id,
        );
    return _finish(result, 'تم حذف الصنف من المنيو.');
  }

  bool _finish(Either<Failure, Object?> result, String successAr) {
    final current = state.valueOrNull ?? const EMenuBuilderState();
    return result.fold(
      (failure) {
        state = AsyncData(current.copyWith(errorMessageAr: failure.messageAr));
        return false;
      },
      (_) {
        state = AsyncData(
          current.copyWith(successMessageAr: successAr, errorMessageAr: null),
        );
        refresh();
        return true;
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Orders board
// ---------------------------------------------------------------------------

class EMenuOrdersState {
  final List<EMenuOrderEntity> orders;
  final EMenuOrdersSummary summary;
  final EMenuOrderStatus? statusFilter;
  final String? errorMessageAr;
  final String? successMessageAr;

  const EMenuOrdersState({
    this.orders = const [],
    this.summary = const EMenuOrdersSummary(),
    this.statusFilter,
    this.errorMessageAr,
    this.successMessageAr,
  });

  List<EMenuOrderEntity> get visibleOrders {
    if (statusFilter == null) return orders;
    return orders.where((o) => o.status == statusFilter).toList();
  }

  EMenuOrdersState copyWith({
    List<EMenuOrderEntity>? orders,
    EMenuOrdersSummary? summary,
    EMenuOrderStatus? statusFilter,
    bool clearStatusFilter = false,
    String? errorMessageAr,
    String? successMessageAr,
  }) {
    return EMenuOrdersState(
      orders: orders ?? this.orders,
      summary: summary ?? this.summary,
      statusFilter:
          clearStatusFilter ? null : (statusFilter ?? this.statusFilter),
      errorMessageAr: errorMessageAr,
      successMessageAr: successMessageAr,
    );
  }
}

final emenuOrdersControllerProvider =
    AsyncNotifierProvider<EMenuOrdersController, EMenuOrdersState>(
  EMenuOrdersController.new,
);

class EMenuOrdersController extends AsyncNotifier<EMenuOrdersState> {
  String _companyId = '';
  String _branchId = '';

  @override
  Future<EMenuOrdersState> build() async {
    final workspace = await ref.watch(companyControllerProvider.future);
    final user = ref.watch(authControllerProvider).valueOrNull;
    final company = workspace.activeCompany;
    if (company == null || user == null) return const EMenuOrdersState();
    _companyId = company.id;
    _branchId =
        user.defaultBranchId ?? workspace.branches.firstOrNull?.id ?? '';

    final repo = ref.watch(emenusRepositoryProvider);
    final ctx = user.toAccessContext();
    final ordersRes = await repo.getOrders(
      accessContext: ctx,
      companyId: _companyId,
      branchId: _branchId.isEmpty ? null : _branchId,
    );
    final summaryRes = await repo.getOrdersSummary(
      accessContext: ctx,
      companyId: _companyId,
      branchId: _branchId.isEmpty ? null : _branchId,
    );
    return EMenuOrdersState(
      orders: ordersRes.fold((_) => const [], (o) => o),
      summary: summaryRes.fold((_) => const EMenuOrdersSummary(), (s) => s),
      errorMessageAr:
          ordersRes.fold<Failure?>((f) => f, (_) => null)?.messageAr,
    );
  }

  void setStatusFilter(EMenuOrderStatus? status) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(
      status == null
          ? current.copyWith(clearStatusFilter: true)
          : current.copyWith(statusFilter: status),
    );
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  Future<bool> changeStatus(
    EMenuOrderEntity order,
    EMenuOrderStatus toStatus, {
    String? note,
  }) async {
    final user = ref.read(authControllerProvider).valueOrNull;
    final result =
        await ref.read(emenusRepositoryProvider).changeOrderStatus(
              accessContext: _accessContextOf(ref),
              companyId: _companyId,
              orderId: order.id,
              toStatus: toStatus,
              note: note,
              actorName: user?.fullName ?? '',
            );
    final current = state.valueOrNull ?? const EMenuOrdersState();
    return result.fold(
      (failure) {
        state = AsyncData(current.copyWith(errorMessageAr: failure.messageAr));
        return false;
      },
      (updated) {
        state = AsyncData(
          current.copyWith(
            orders: [
              for (final o in current.orders)
                if (o.id == updated.id) updated else o,
            ],
            successMessageAr: 'تم تحديث حالة الطلب إلى ${toStatus.labelAr()}.',
            errorMessageAr: null,
          ),
        );
        refresh();
        return true;
      },
    );
  }

  /// Ingests an order that was placed on the hosted menu page. Exposed so the
  /// sync layer or a deep link can push orders into the app without duplicating
  /// the validation rules.
  Future<bool> ingestOrder(EMenuOrderPayload payload) async {
    final result = await ref.read(emenusRepositoryProvider).ingestExternalOrder(
          accessContext: _accessContextOf(ref),
          companyId: _companyId,
          branchId: _branchId,
          payload: payload,
        );
    final current = state.valueOrNull ?? const EMenuOrdersState();
    return result.fold(
      (failure) {
        state = AsyncData(current.copyWith(errorMessageAr: failure.messageAr));
        return false;
      },
      (order) {
        state = AsyncData(
          current.copyWith(
            orders: [order, ...current.orders],
            successMessageAr: 'وصل طلب جديد: ${order.orderNumber}',
            errorMessageAr: null,
          ),
        );
        refresh();
        return true;
      },
    );
  }
}
