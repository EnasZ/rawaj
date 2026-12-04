import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/customers/data/repositories/customers_repository_impl.dart';
import 'package:bizflow/features/customers/domain/entities/customer_entities.dart';
import 'package:bizflow/features/customers/domain/repositories/i_customers_repository.dart';
import 'package:bizflow/features/customers/domain/usecases/manage_customers_usecases.dart';

final customersRepositoryProvider = Provider<ICustomersRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return CustomersRepositoryImpl(db);
});

final manageCustomersUseCasesProvider = Provider<ManageCustomersUseCases>((ref) {
  return ManageCustomersUseCases(ref.watch(customersRepositoryProvider));
});

class CustomersState {
  final bool isLoading;
  final List<CustomerEntity> customers;
  final CustomerAccountStatement? selectedStatement;
  final List<CustomerReceiptEntity> recentReceipts;
  final List<CustomerCreditInvoiceEntity> creditInvoices;
  final List<CustomerBranchCreditLimitEntity> selectedCustomerBranchLimits;
  final OwnerConsolidatedReceivablesSummaryEntity? consolidatedSummary;
  final String? selectedBranchIdFilter;
  final String searchQuery;
  final bool includeInactive;
  final String? errorMessageAr;
  final String? successMessageAr;

  const CustomersState({
    this.isLoading = false,
    this.customers = const [],
    this.selectedStatement,
    this.recentReceipts = const [],
    this.creditInvoices = const [],
    this.selectedCustomerBranchLimits = const [],
    this.consolidatedSummary,
    this.selectedBranchIdFilter,
    this.searchQuery = '',
    this.includeInactive = false,
    this.errorMessageAr,
    this.successMessageAr,
  });

  int get totalReceivablesMinor =>
      customers.fold<int>(0, (sum, c) => sum + c.currentBalanceMinor);

  int get overdueInvoicesCount =>
      creditInvoices.where((i) => i.isOverdue).length;

  int get dueTodayInvoicesCount =>
      creditInvoices.where((i) => i.isDueToday).length;

  CustomersState copyWith({
    bool? isLoading,
    List<CustomerEntity>? customers,
    CustomerAccountStatement? selectedStatement,
    bool clearSelectedStatement = false,
    List<CustomerReceiptEntity>? recentReceipts,
    List<CustomerCreditInvoiceEntity>? creditInvoices,
    List<CustomerBranchCreditLimitEntity>? selectedCustomerBranchLimits,
    OwnerConsolidatedReceivablesSummaryEntity? consolidatedSummary,
    String? selectedBranchIdFilter,
    bool clearBranchFilter = false,
    String? searchQuery,
    bool? includeInactive,
    String? errorMessageAr,
    String? successMessageAr,
  }) {
    return CustomersState(
      isLoading: isLoading ?? this.isLoading,
      customers: customers ?? this.customers,
      selectedStatement: clearSelectedStatement
          ? null
          : (selectedStatement ?? this.selectedStatement),
      recentReceipts: recentReceipts ?? this.recentReceipts,
      creditInvoices: creditInvoices ?? this.creditInvoices,
      selectedCustomerBranchLimits:
          selectedCustomerBranchLimits ?? this.selectedCustomerBranchLimits,
      consolidatedSummary: consolidatedSummary ?? this.consolidatedSummary,
      selectedBranchIdFilter: clearBranchFilter
          ? null
          : (selectedBranchIdFilter ?? this.selectedBranchIdFilter),
      searchQuery: searchQuery ?? this.searchQuery,
      includeInactive: includeInactive ?? this.includeInactive,
      errorMessageAr: errorMessageAr,
      successMessageAr: successMessageAr,
    );
  }
}

class CustomersController extends Notifier<CustomersState> {
  @override
  CustomersState build() {
    Future.microtask(loadCustomers);
    return const CustomersState(isLoading: true);
  }

  AccessContext _resolveAccessContext(String companyId) {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user != null && user.companyId == companyId) {
      return user.toAccessContext();
    }
    return const AccessContext.unauthenticated();
  }

  Future<void> loadCustomers({
    String? searchQuery,
    bool? includeInactive,
    String? branchIdFilter,
    bool clearBranchFilter = false,
  }) async {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) {
      state = state.copyWith(isLoading: false);
      return;
    }
    final companyId = user.companyId;
    final accessContext = _resolveAccessContext(companyId);
    final nextSearch = searchQuery ?? state.searchQuery;
    final nextInactive = includeInactive ?? state.includeInactive;
    final nextBranchFilter = clearBranchFilter
        ? null
        : (branchIdFilter ??
            state.selectedBranchIdFilter ??
            (accessContext.isOwner ? null : user.defaultBranchId));

    state = state.copyWith(
      isLoading: true,
      searchQuery: nextSearch,
      includeInactive: nextInactive,
      selectedBranchIdFilter: nextBranchFilter,
      clearBranchFilter: nextBranchFilter == null,
    );

    final useCases = ref.read(manageCustomersUseCasesProvider);
    final customersFuture = useCases.listCustomers(
      accessContext: accessContext,
      companyId: companyId,
      searchQuery: nextSearch,
      includeInactive: nextInactive,
    );
    final receiptsFuture = useCases.listCustomerReceipts(
      accessContext: accessContext,
      companyId: companyId,
      branchId: nextBranchFilter,
    );
    final creditInvoicesFuture = useCases.listCreditInvoices(
      accessContext: accessContext,
      companyId: companyId,
      branchId: nextBranchFilter,
      openOnly: false,
    );
    final consolidatedFuture = useCases.getConsolidatedReceivablesSummary(
      accessContext: accessContext,
      companyId: companyId,
      branchId: accessContext.isOwner ? null : nextBranchFilter,
    );

    final customersRes = await customersFuture;
    final receiptsRes = await receiptsFuture;
    final creditInvoicesRes = await creditInvoicesFuture;
    final consolidatedRes = await consolidatedFuture;

    customersRes.fold(
      (failure) {
        state = state.copyWith(
          isLoading: false,
          errorMessageAr: failure.messageAr,
        );
      },
      (customers) {
        final receipts = receiptsRes.getRight().toNullable() ?? const [];
        final creditInvoices =
            creditInvoicesRes.getRight().toNullable() ?? const [];
        final consolidated = consolidatedRes.getRight().toNullable();
        state = state.copyWith(
          isLoading: false,
          customers: customers,
          recentReceipts: receipts,
          creditInvoices: creditInvoices,
          consolidatedSummary: consolidated,
        );
      },
    );
  }

  Future<void> refreshCustomersPreservingSelection() async {
    final selectedId = state.selectedStatement?.customer.id;
    await loadCustomers();
    if (selectedId != null) {
      await loadCustomerStatement(selectedId);
      await loadCustomerBranchCreditLimits(selectedId);
    }
  }

  Future<void> selectBranchFilter(String? branchId) async {
    await loadCustomers(
      branchIdFilter: branchId,
      clearBranchFilter: branchId == null || branchId.isEmpty,
    );
  }

  Future<void> loadCustomerBranchCreditLimits(String customerId) async {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return;
    final companyId = user.companyId;
    final accessContext = _resolveAccessContext(companyId);

    final res = await ref
        .read(manageCustomersUseCasesProvider)
        .getCustomerBranchCreditLimits(
          accessContext: accessContext,
          companyId: companyId,
          customerId: customerId,
        );
    res.fold(
      (failure) => state = state.copyWith(errorMessageAr: failure.messageAr),
      (limits) =>
          state = state.copyWith(selectedCustomerBranchLimits: limits),
    );
  }

  Future<bool> upsertCustomerBranchCreditLimit({
    required String branchId,
    required String customerId,
    required bool isCreditAllowed,
    required int creditLimitMinor,
    required int paymentTermsDays,
  }) async {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return false;
    final companyId = user.companyId;
    final accessContext = _resolveAccessContext(companyId);

    final res = await ref
        .read(manageCustomersUseCasesProvider)
        .upsertCustomerBranchCreditLimit(
          accessContext: accessContext,
          companyId: companyId,
          branchId: branchId,
          customerId: customerId,
          isCreditAllowed: isCreditAllowed,
          creditLimitMinor: creditLimitMinor,
          paymentTermsDays: paymentTermsDays,
        );

    return res.fold(
      (failure) {
        state = state.copyWith(errorMessageAr: failure.messageAr);
        return false;
      },
      (_) async {
        await loadCustomerBranchCreditLimits(customerId);
        state = state.copyWith(
          successMessageAr: 'تم تحديث إعداد الائتمان للعميل على مستوى الفرع.',
        );
        return true;
      },
    );
  }

  Future<bool> createCustomer({
    required String code,
    required String nameAr,
    String? nameEn,
    String? phone,
    String? email,
    String? taxNumber,
    String? nationalAddress,
    required int creditLimitMinor,
    int openingBalanceMinor = 0,
    int paymentTermsDays = 30,
    String? notes,
  }) async {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return false;
    final companyId = user.companyId;
    final accessContext = _resolveAccessContext(companyId);

    state = state.copyWith(isLoading: true);
    final res = await ref.read(manageCustomersUseCasesProvider).createCustomer(
          accessContext: accessContext,
          companyId: companyId,
          branchId: user.defaultBranchId,
          code: code,
          nameAr: nameAr,
          nameEn: nameEn,
          phone: phone,
          email: email,
          taxNumber: taxNumber,
          nationalAddress: nationalAddress,
          creditLimitMinor: creditLimitMinor,
          openingBalanceMinor: openingBalanceMinor,
          paymentTermsDays: paymentTermsDays,
          notes: notes,
        );

    return res.fold(
      (failure) {
        state = state.copyWith(
          isLoading: false,
          errorMessageAr: failure.messageAr,
        );
        return false;
      },
      (created) {
        loadCustomers();
        state = state.copyWith(
          isLoading: false,
          successMessageAr: 'تم إضافة العميل "${created.nameAr}" بنجاح.',
        );
        return true;
      },
    );
  }

  Future<bool> recordCustomerReceipt({
    required String branchId,
    required String customerId,
    String? salesInvoiceId,
    required int amountMinor,
    String paymentMethod = 'CASH',
    String? referenceNumber,
    String? notes,
  }) async {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return false;
    final companyId = user.companyId;
    final accessContext = _resolveAccessContext(companyId);

    state = state.copyWith(isLoading: true);
    final res =
        await ref.read(manageCustomersUseCasesProvider).recordCustomerReceipt(
              accessContext: accessContext,
              companyId: companyId,
              branchId: branchId,
              customerId: customerId,
              salesInvoiceId: salesInvoiceId,
              amountMinor: amountMinor,
              paymentMethod: paymentMethod,
              referenceNumber: referenceNumber,
              idempotencyKey: 'rcpt-${IdGenerator.newUuidV7()}',
              notes: notes,
            );

    return res.fold(
      (failure) {
        state = state.copyWith(
          isLoading: false,
          errorMessageAr: failure.messageAr,
        );
        return false;
      },
      (receipt) {
        loadCustomers();
        loadCustomerStatement(customerId);
        state = state.copyWith(
          isLoading: false,
          successMessageAr:
              'تم تسجيل سند القبض (${receipt.receiptNumber}) بنجاح.',
        );
        return true;
      },
    );
  }

  Future<void> loadCustomerStatement(String customerId) async {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return;
    final companyId = user.companyId;
    final accessContext = _resolveAccessContext(companyId);

    final res =
        await ref.read(manageCustomersUseCasesProvider).getCustomerStatement(
              accessContext: accessContext,
              companyId: companyId,
              customerId: customerId,
            );

    res.fold(
      (failure) {
        state = state.copyWith(errorMessageAr: failure.messageAr);
      },
      (statement) {
        state = state.copyWith(selectedStatement: statement);
      },
    );
    await loadCustomerBranchCreditLimits(customerId);
  }
}

final customersControllerProvider =
    NotifierProvider<CustomersController, CustomersState>(
  CustomersController.new,
);

