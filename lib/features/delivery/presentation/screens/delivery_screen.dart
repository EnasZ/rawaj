import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/delivery/data/repositories/delivery_repository_impl.dart';
import 'package:bizflow/features/delivery/domain/entities/delivery_entities.dart';
import 'package:bizflow/features/delivery/domain/repositories/i_delivery_repository.dart';
import 'package:bizflow/features/delivery/domain/services/delivery_calculator.dart';

final deliveryRepositoryProvider = Provider<IDeliveryRepository>((ref) {
  return DeliveryRepositoryImpl(ref.watch(appDatabaseProvider));
});

/// مندوبو التوصيل: قائمة المندوبين، إسناد فاتورة لمندوب، وتسجيل التسليم.
class DeliveryScreen extends ConsumerStatefulWidget {
  const DeliveryScreen({super.key});

  @override
  ConsumerState<DeliveryScreen> createState() => _DeliveryScreenState();
}

class _DeliveryScreenState extends ConsumerState<DeliveryScreen> {
  bool _loading = true;
  String? _errorMessage;
  List<DeliveryRepEntity> _reps = const [];
  List<DeliveryAssignmentEntity> _assignments = const [];

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  String get _companyId =>
      ref.read(authControllerProvider).valueOrNull?.companyId ?? '';

  AccessContext get _accessContext =>
      ref.read(authControllerProvider).valueOrNull?.toAccessContext() ??
      const AccessContext.unauthenticated();

  String get _branchId {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return '';
    if ((user.defaultBranchId ?? '').isNotEmpty) return user.defaultBranchId!;
    if (user.assignedBranchIds.isNotEmpty) return user.assignedBranchIds.first;
    return '';
  }

  Future<void> _load() async {
    if (_companyId.isEmpty) {
      setState(() {
        _loading = false;
        _errorMessage = 'لا توجد شركة مسجلة الدخول.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _errorMessage = null;
    });
    final repo = ref.read(deliveryRepositoryProvider);
    final repsResult = await repo.listReps(
      accessContext: _accessContext,
      companyId: _companyId,
      includeInactive: true,
    );
    final assignmentsResult = await repo.listAssignments(
      accessContext: _accessContext,
      companyId: _companyId,
    );
    if (!mounted) return;
    repsResult.fold(
      (failure) => setState(() {
        _loading = false;
        _errorMessage = failure.messageAr;
      }),
      (reps) {
        assignmentsResult.fold(
          (failure) => setState(() {
            _loading = false;
            _errorMessage = failure.messageAr;
          }),
          (assignments) => setState(() {
            _loading = false;
            _reps = reps;
            _assignments = assignments;
          }),
        );
      },
    );
  }

  String _money(int minor) => (minor / 100).toStringAsFixed(2);

  Future<void> _showRepDialog({DeliveryRepEntity? rep}) async {
    final codeCtrl = TextEditingController(
      text: rep?.code ?? 'REP-${DateTime.now().millisecondsSinceEpoch % 10000}',
    );
    final nameCtrl = TextEditingController(text: rep?.nameAr ?? '');
    final phoneCtrl = TextEditingController(text: rep?.phone ?? '');
    final feeCtrl = TextEditingController(
      text: rep == null ? '0.00' : _money(rep.feePerDeliveryMinor),
    );
    bool isActive = rep?.isActive ?? true;
    String? dialogError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(rep == null ? 'مندوب توصيل جديد' : 'تعديل المندوب'),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: codeCtrl,
                    decoration: const InputDecoration(labelText: 'كود المندوب'),
                  ),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'اسم المندوب'),
                  ),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'رقم الجوال'),
                  ),
                  TextField(
                    controller: feeCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'أجر التوصيل لكل طلب مُسلَّم (ر.س)',
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: isActive,
                    onChanged: (val) => setDialogState(() => isActive = val),
                    title: const Text('مندوب نشط'),
                  ),
                  if (dialogError != null)
                    Text(
                      dialogError!,
                      style: const TextStyle(color: Colors.red),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final feeMinor =
                    ((double.tryParse(feeCtrl.text.trim()) ?? 0) * 100).round();
                final result = await ref
                    .read(deliveryRepositoryProvider)
                    .saveRep(
                      accessContext: _accessContext,
                      companyId: _companyId,
                      id: rep?.id,
                      code: codeCtrl.text,
                      nameAr: nameCtrl.text,
                      branchId: _branchId.isEmpty ? null : _branchId,
                      phone: phoneCtrl.text,
                      feePerDeliveryMinor: feeMinor,
                      isActive: isActive,
                    );
                final error = result.fold<String?>(
                  (failure) => failure.messageAr,
                  (_) => null,
                );
                if (error == null) {
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  await _load();
                } else {
                  setDialogState(() => dialogError = error);
                }
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAssignDialog(DeliveryRepEntity rep) async {
    final invoiceCtrl = TextEditingController();
    final customerCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    final feeCtrl = TextEditingController(text: '0.00');
    String? dialogError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('إسناد طلب إلى ${rep.nameAr}'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: invoiceCtrl,
                    decoration: const InputDecoration(
                      labelText: 'رقم الفاتورة',
                      hintText: 'مثال: INV-000123',
                    ),
                  ),
                  TextField(
                    controller: customerCtrl,
                    decoration: const InputDecoration(labelText: 'اسم العميل'),
                  ),
                  TextField(
                    controller: addressCtrl,
                    decoration:
                        const InputDecoration(labelText: 'عنوان التوصيل'),
                  ),
                  TextField(
                    controller: feeCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'قيمة التوصيل المحصّلة (ر.س)',
                    ),
                  ),
                  if (dialogError != null)
                    Text(
                      dialogError!,
                      style: const TextStyle(color: Colors.red),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final feeMinor =
                    ((double.tryParse(feeCtrl.text.trim()) ?? 0) * 100).round();
                final result = await ref
                    .read(deliveryRepositoryProvider)
                    .assignInvoice(
                      accessContext: _accessContext,
                      companyId: _companyId,
                      branchId: _branchId.isEmpty ? rep.branchId ?? '' : _branchId,
                      repId: rep.id,
                      invoiceNumber: invoiceCtrl.text,
                      customerName: customerCtrl.text,
                      deliveryAddress: addressCtrl.text,
                      deliveryFeeMinor: feeMinor,
                    );
                final error = result.fold<String?>(
                  (failure) => failure.messageAr,
                  (_) => null,
                );
                if (error == null) {
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  await _load();
                } else {
                  setDialogState(() => dialogError = error);
                }
              },
              child: const Text('إسناد'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _markDelivered(DeliveryAssignmentEntity assignment) async {
    final result = await ref.read(deliveryRepositoryProvider).markDelivered(
          accessContext: _accessContext,
          companyId: _companyId,
          assignmentId: assignment.id,
        );
    if (!mounted) return;
    result.fold(
      (failure) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.messageAr)),
      ),
      (_) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم تسليم الطلب ${assignment.invoiceNumber}.'),
        ),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مندوبو التوصيل'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showRepDialog(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('مندوب جديد'),
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_errorMessage!, textAlign: TextAlign.center),
        ),
      );
    }
    if (_reps.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'لا يوجد مندوبو توصيل بعد. أضف مندوبًا من الزر بالأسفل، ثم أسند إليه طلباته.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemCount: _reps.length,
      itemBuilder: (context, index) {
        final rep = _reps[index];
        final summary = DeliveryCalculator.summarise(
          repId: rep.id,
          feePerDeliveryMinor: rep.feePerDeliveryMinor,
          assignments: _assignments,
        );
        final openAssignments = _assignments
            .where((a) => a.repId == rep.id && a.isOpen)
            .toList(growable: false);
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: ExpansionTile(
            leading: CircleAvatar(
              child: Text(
                rep.nameAr.isEmpty ? '؟' : rep.nameAr.characters.first,
              ),
            ),
            title: Text(
              rep.nameAr,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              '${rep.code}'
              '${(rep.phone ?? '').isEmpty ? '' : ' | ${rep.phone}'}'
              ' | أجر التوصيل: ${DeliveryCalculator.describeFee(rep.feePerDeliveryMinor)}'
              '${rep.isActive ? '' : ' | غير نشط'}',
            ),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Chip(
                      label: Text('قيد التوصيل: ${summary.assignedCount}'),
                    ),
                    Chip(label: Text('تم التسليم: ${summary.deliveredCount}')),
                    Chip(label: Text('ملغي: ${summary.cancelledCount}')),
                    Chip(
                      label: Text(
                        'أجر مستحق: ${_money(summary.earningsMinor)}',
                      ),
                    ),
                    Chip(
                      label: Text(
                        'توصيل محصّل: ${_money(summary.feesCollectedMinor)}',
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: () => _showRepDialog(rep: rep),
                    icon: const Icon(Icons.edit_rounded, size: 18),
                    label: const Text('تعديل'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: () => _showAssignDialog(rep),
                    icon: const Icon(Icons.assignment_ind_rounded, size: 18),
                    label: const Text('إسناد طلب'),
                  ),
                  const SizedBox(width: 16),
                ],
              ),
              if (openAssignments.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text('لا توجد طلبات قيد التوصيل لهذا المندوب.'),
                  ),
                )
              else
                ...openAssignments.map(
                  (assignment) => ListTile(
                    dense: true,
                    leading: const Icon(Icons.local_shipping_outlined),
                    title: Text('فاتورة ${assignment.invoiceNumber}'),
                    subtitle: Text(
                      '${(assignment.customerName ?? '').isEmpty ? 'بدون اسم عميل' : assignment.customerName}'
                      ' | قيمة التوصيل: ${_money(assignment.deliveryFeeMinor)}',
                    ),
                    trailing: TextButton(
                      onPressed: () => _markDelivered(assignment),
                      child: const Text('تم التسليم'),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}
