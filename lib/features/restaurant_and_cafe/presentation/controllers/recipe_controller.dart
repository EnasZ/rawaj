import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/security/permission_guard.dart';
import 'package:rawaj/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:rawaj/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:rawaj/features/catalog_and_products/presentation/controllers/catalog_controller.dart';
import 'package:rawaj/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:rawaj/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:rawaj/features/restaurant_and_cafe/domain/entities/restaurant_entities.dart';
import 'package:rawaj/features/restaurant_and_cafe/presentation/controllers/restaurant_controller.dart';

/// Everything the recipes (توليفات) screen needs: the catalog it can pick
/// ingredients from, the branch/warehouse its costs are read from, and the
/// recipes already defined for the company.
class RecipeWorkspaceState {
  final String companyId;
  final String currencyCode;
  final String selectedBranchId;
  final String selectedWarehouseId;
  final List<BranchEntity> branches;
  final List<WarehouseEntity> warehouses;
  final List<ProductAggregate> catalogProducts;
  final List<UnitOfMeasureEntity> units;
  final List<ProductRecipeEntity> recipes;
  final bool canManage;
  final String? feedbackMessage;
  final String? errorMessage;

  const RecipeWorkspaceState({
    required this.companyId,
    required this.currencyCode,
    required this.selectedBranchId,
    required this.selectedWarehouseId,
    required this.branches,
    required this.warehouses,
    required this.catalogProducts,
    required this.units,
    required this.recipes,
    required this.canManage,
    this.feedbackMessage,
    this.errorMessage,
  });

  RecipeWorkspaceState copyWith({
    String? selectedBranchId,
    String? selectedWarehouseId,
    List<ProductAggregate>? catalogProducts,
    List<UnitOfMeasureEntity>? units,
    List<ProductRecipeEntity>? recipes,
    bool? canManage,
    String? feedbackMessage,
    bool clearFeedback = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return RecipeWorkspaceState(
      companyId: companyId,
      currencyCode: currencyCode,
      selectedBranchId: selectedBranchId ?? this.selectedBranchId,
      selectedWarehouseId: selectedWarehouseId ?? this.selectedWarehouseId,
      branches: branches,
      warehouses: warehouses,
      catalogProducts: catalogProducts ?? this.catalogProducts,
      units: units ?? this.units,
      recipes: recipes ?? this.recipes,
      canManage: canManage ?? this.canManage,
      feedbackMessage:
          clearFeedback ? null : (feedbackMessage ?? this.feedbackMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  ProductRecipeEntity? recipeForVariant(String variantId) {
    for (final r in recipes) {
      if (r.variantId == variantId) return r;
    }
    return null;
  }
}

final recipeControllerProvider =
    AsyncNotifierProvider<RecipeController, RecipeWorkspaceState>(
  RecipeController.new,
);

class RecipeController extends AsyncNotifier<RecipeWorkspaceState> {
  String? _selectedBranchId;
  String? _selectedWarehouseId;

  AccessContext? _accessContext() {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return null;
    return AccessContext(
      actorUserId: user.id,
      actorCompanyId: user.companyId,
      roleCode: user.roleCode,
      isActorActive: user.isActive,
      grantedPermissions: user.permissions.toSet(),
      permittedBranchIds: user.permittedBranchIds.toSet(),
    );
  }

  @override
  Future<RecipeWorkspaceState> build() async {
    final user = await ref.watch(authControllerProvider.future);
    final companyState = await ref.watch(companyControllerProvider.future);
    final activeCompany = companyState.activeCompany;

    if (user == null || activeCompany == null) {
      return const RecipeWorkspaceState(
        companyId: '',
        currencyCode: 'SAR',
        selectedBranchId: '',
        selectedWarehouseId: '',
        branches: [],
        warehouses: [],
        catalogProducts: [],
        units: [],
        recipes: [],
        canManage: false,
      );
    }

    final accessContext = AccessContext(
      actorUserId: user.id,
      actorCompanyId: user.companyId,
      roleCode: user.roleCode,
      isActorActive: user.isActive,
      grantedPermissions: user.permissions.toSet(),
      permittedBranchIds: user.permittedBranchIds.toSet(),
    );

    final canManage = accessContext.isOwner ||
        accessContext.hasPermission(PermissionKeys.restaurantManageRecipes);

    final permittedBranches = companyState.branches
        .where((b) => b.isActive && accessContext.canAccessBranch(b.id))
        .toList();

    if (permittedBranches.isEmpty) {
      return RecipeWorkspaceState(
        companyId: activeCompany.id,
        currencyCode: activeCompany.baseCurrency,
        selectedBranchId: '',
        selectedWarehouseId: '',
        branches: const [],
        warehouses: const [],
        catalogProducts: const [],
        units: const [],
        recipes: const [],
        canManage: canManage,
      );
    }

    final branchId = (_selectedBranchId != null &&
            permittedBranches.any((b) => b.id == _selectedBranchId))
        ? _selectedBranchId!
        : permittedBranches.first.id;
    _selectedBranchId = branchId;

    final branchWarehouses = companyState.warehouses
        .where((w) => w.isActive && w.branchId == branchId)
        .toList();
    final warehouseId = (_selectedWarehouseId != null &&
            branchWarehouses.any((w) => w.id == _selectedWarehouseId))
        ? _selectedWarehouseId!
        : (branchWarehouses.isNotEmpty ? branchWarehouses.first.id : '');
    _selectedWarehouseId = warehouseId;

    final catalogRepo = ref.watch(catalogRepositoryProvider);
    final restaurantRepo = ref.watch(restaurantRepositoryProvider);

    final productsRes = await catalogRepo.searchProducts(
      accessContext: accessContext,
      companyId: activeCompany.id,
      filter: const ProductFilterQuery(activeOnly: true),
    );
    final unitsRes = await catalogRepo.getUnits(
      accessContext: accessContext,
      companyId: activeCompany.id,
    );
    final recipesRes = await restaurantRepo.getRecipes(
      accessContext: accessContext,
      companyId: activeCompany.id,
      warehouseIdForCosting: warehouseId,
    );

    final products = productsRes.getOrElse((_) => const <ProductAggregate>[]);
    final units = unitsRes.getOrElse((_) => const <UnitOfMeasureEntity>[]);
    final recipes = recipesRes.getOrElse((_) => const <ProductRecipeEntity>[]);

    return RecipeWorkspaceState(
      companyId: activeCompany.id,
      currencyCode: activeCompany.baseCurrency,
      selectedBranchId: branchId,
      selectedWarehouseId: warehouseId,
      branches: permittedBranches,
      warehouses: branchWarehouses,
      catalogProducts: products,
      units: units.where((u) => u.isActive).toList(),
      recipes: recipes,
      canManage: canManage,
      errorMessage: recipesRes.isLeft()
          ? 'تعذر تحميل التوليفات المحفوظة.'
          : null,
    );
  }

  Future<void> selectBranch(String branchId) async {
    if (branchId == state.valueOrNull?.selectedBranchId) return;
    _selectedBranchId = branchId;
    _selectedWarehouseId = null;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> selectWarehouse(String warehouseId) async {
    if (warehouseId == state.valueOrNull?.selectedWarehouseId) return;
    _selectedWarehouseId = warehouseId;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(build);
  }

  Future<void> refresh() async {
    state = await AsyncValue.guard(build);
  }

  /// Saves (creates or replaces) the recipe of one menu variant.
  Future<bool> saveRecipe({
    required String productId,
    required String variantId,
    required String nameAr,
    required int yieldQuantityScaled,
    String? prepNotes,
    required List<RecipeIngredientInput> ingredients,
  }) async {
    final current = state.valueOrNull;
    final accessContext = _accessContext();
    if (current == null || accessContext == null) return false;

    final repo = ref.read(restaurantRepositoryProvider);
    final result = await repo.saveProductRecipe(
      accessContext: accessContext,
      companyId: current.companyId,
      productId: productId,
      variantId: variantId,
      nameAr: nameAr,
      yieldQuantityScaled: yieldQuantityScaled,
      prepNotes: prepNotes,
      ingredients: ingredients,
      warehouseIdForCosting: current.selectedWarehouseId,
    );

    return result.fold(
      (failure) {
        state = AsyncValue.data(
          current.copyWith(errorMessage: failure.messageAr),
        );
        return false;
      },
      (saved) {
        final updated = [
          ...current.recipes.where((r) => r.variantId != saved.variantId),
          saved,
        ]..sort((a, b) => a.productNameAr.compareTo(b.productNameAr));
        state = AsyncValue.data(
          current.copyWith(
            recipes: updated,
            feedbackMessage: 'تم حفظ توليفة "${saved.nameAr}" ومكوناتها.',
            clearError: true,
          ),
        );
        return true;
      },
    );
  }

  Future<bool> deleteRecipe(String recipeId) async {
    final current = state.valueOrNull;
    final accessContext = _accessContext();
    if (current == null || accessContext == null) return false;

    final repo = ref.read(restaurantRepositoryProvider);
    final result = await repo.deleteProductRecipe(
      accessContext: accessContext,
      companyId: current.companyId,
      recipeId: recipeId,
    );

    return result.fold(
      (failure) {
        state = AsyncValue.data(
          current.copyWith(errorMessage: failure.messageAr),
        );
        return false;
      },
      (_) {
        state = AsyncValue.data(
          current.copyWith(
            recipes:
                current.recipes.where((r) => r.id != recipeId).toList(),
            feedbackMessage: 'تم حذف التوليفة، والصنف بقى يتخصم نفسه من المخزون.',
            clearError: true,
          ),
        );
        return true;
      },
    );
  }

  void clearMessages() {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncValue.data(
      current.copyWith(clearFeedback: true, clearError: true),
    );
  }
}
