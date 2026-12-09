import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:rawaj/core/database/database_provider.dart';
import 'package:rawaj/core/security/permission_guard.dart';
import 'package:rawaj/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:rawaj/features/delivery_orders/data/repositories/delivery_orders_repository_impl.dart';
import 'package:rawaj/features/delivery_orders/data/services/delivery_receipt_document_service.dart';
import 'package:rawaj/features/delivery_orders/domain/entities/delivery_order_entities.dart';
import 'package:rawaj/features/delivery_orders/domain/repositories/i_delivery_orders_repository.dart';
import 'package:rawaj/features/delivery_orders/domain/services/delivery_order_calculator.dart';
import 'package:rawaj/features/delivery_orders/domain/services/delivery_receipt_layout.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/printer_settings_entity.dart';
import 'package:rawaj/features/pos_and_sales/presentation/controllers/printer_controller.dart';

/// Delivery orders handed to an outside shipping company.
final deliveryOrdersRepositoryProvider = Provider<IDeliveryOrdersRepository>(
  (ref) => DeliveryOrdersRepositoryImpl(ref.watch(appDatabaseProvider)),
);

/// Writes the shipping-company receipt as a PDF and as plain text.
final deliveryReceiptDocumentsProvider =
    Provider<DeliveryReceiptDocumentService>(
  (ref) => DeliveryReceiptDocumentService(),
);

/// طلبات التوصيل: طلبات العملاء اللي بتتسلّم لشركة شحن، مع بوليصة وإيصال
/// بيتبعت للشركة، وبيان تسليم يومي.
class DeliveryOrdersScreen extends ConsumerStatefulWidget {
  const DeliveryOrdersScreen({super.key});

  @override
  ConsumerState<DeliveryOrdersScreen> createState() =>
      _DeliveryOrdersScreenState();
}

class _DeliveryOrdersScreenState extends ConsumerState<DeliveryOrdersScreen> {
  bool _loading = true;
  String? _errorMessage;
  List<DeliveryOrderEntity> _orders = const [];
  List<ShippingCompanyEntity> _companies = const [];
  DeliveryOrderStatus? _statusFilter;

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
    final repository = ref.read(deliveryOrdersRepositoryProvider);
    final ordersResult = await repository.listOrders(
      accessContext: _accessContext,
      companyId: _companyId,
      status: _statusFilter,
    );
    final companiesResult = await repository.listShippingCompanies(
      accessContext: _accessContext,
      companyId: _companyId,
      includeInactive: true,
    );
    if (!mounted) return;
    ordersResult.fold(
      (failure) => setState(() {
        _loading = false;
        _errorMessage = failure.messageAr;
      }),
      (orders) {
        companiesResult.fold(
          (failure) => setState(() {
            _loading = false;
            _errorMessage = failure.messageAr;
          }),
          (companies) => setState(() {
            _loading = false;
            _orders = orders;
            _companies = companies;
          }),
        );
      },
    );
  }

  Future<PrinterSettingsEntity> _printerSettings() async {
    final repository = ref.read(printerSettingsRepositoryProvider);
    final result = await repository.loadPrinterSettings();
    return result.getOrElse((_) => const PrinterSettingsEntity());
  }

  Future<String> _shopName() async {
    final result = await ref.read(deliveryOrdersRepositoryProvider).loadShopHeader(
          accessContext: _accessContext,
          companyId: _companyId,
        );
    return result.fold((_) => 'RAWAJ', (header) => header.nameAr);
  }

  Future<String?> _shopPhone() async {
    final result = await ref.read(deliveryOrdersRepositoryProvider).loadShopHeader(
          accessContext: _accessContext,
          companyId: _companyId,
        );
    return result.fold((_) => null, (header) => header.phone);
  }

  ShippingCompanyEntity? _companyFor(DeliveryOrderEntity order) {
    final id = order.shippingCompanyId;
    if (id == null) return null;
    for (final company in _companies) {
      if (company.id == id) return company;
    }
    return null;
  }

  void _tell(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// Prints the parcel label on the configured thermal printer.
  Future<void> _printLabel(DeliveryOrderEntity order) async {
    final settings = await _printerSettings();
    final layout = DeliveryReceiptLayoutBuilder.shippingLabel(
      order: order,
      shippingCompany: _companyFor(order),
      shopNameAr: await _shopName(),
    );
    final result = await ref.read(receiptPrinterServiceProvider).printLayout(
          layout: layout,
          documentName: 'RAWAJ ${order.orderNumber} label',
          settingsOverride: settings,
        );
    result.fold(
      (failure) => _tell(failure.messageAr),
      (_) => _tell('تمت طباعة بوليصة ${order.orderNumber}.'),
    );
  }

  /// Prints the full receipt the shipping company receives.
  Future<void> _printReceipt(DeliveryOrderEntity order) async {
    final settings = await _printerSettings();
    final layout = DeliveryReceiptLayoutBuilder.handoverReceipt(
      order: order,
      shippingCompany: _companyFor(order),
      shopNameAr: await _shopName(),
      shopPhone: await _shopPhone(),
      footerNoteAr: settings.footerNoteAr,
    );
    final result = await ref.read(receiptPrinterServiceProvider).printLayout(
          layout: layout,
          documentName: 'RAWAJ ${order.orderNumber} receipt',
          settingsOverride: settings,
        );
    result.fold(
      (failure) => _tell(failure.messageAr),
      (_) => _tell('تمت طباعة إيصال ${order.orderNumber}.'),
    );
  }

  /// Saves the same receipt as a PDF and as plain text she can forward.
  Future<void> _saveReceipt(DeliveryOrderEntity order) async {
    final settings = await _printerSettings();
    final layout = DeliveryReceiptLayoutBuilder.handoverReceipt(
      order: order,
      shippingCompany: _companyFor(order),
      shopNameAr: await _shopName(),
      shopPhone: await _shopPhone(),
      footerNoteAr: settings.footerNoteAr,
    );
    final result =
        await ref.read(deliveryReceiptDocumentsProvider).saveReceipt(
              layout: layout,
              documentName: order.orderNumber,
              settings: settings,
            );
    result.fold(
      (failure) => _tell(failure.messageAr),
      (saved) => _showSavedFiles(saved),
    );
  }

  void _showSavedFiles(SavedDeliveryReceipt saved) {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تم حفظ إيصال ${saved.documentName}'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('الملفان في المجلد ده، وتقدري تبعتي أيهما لشركة الشحن:'),
              const SizedBox(height: 12),
              SelectableText('PDF: ${saved.pdfPath}'),
              const SizedBox(height: 8),
              SelectableText('نص: ${saved.textPath}'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('تم'),
          ),
        ],
      ),
    );
  }

  Future<void> _assign(DeliveryOrderEntity order) async {
    if (_companies.isEmpty) {
      _tell('أضف شركة شحن أولاً من زر "شركات الشحن".');
      return;
    }
    final changed = await showDialog<bool>(
      context: context,
      builder: (ctx) => _AssignShipperDialog(
        order: order,
        companies: _companies,
        accessContext: _accessContext,
        companyId: _companyId,
      ),
    );
    if (changed != true) return;
    await _load();
    // A handed-over order always gets its ready-to-send receipt, so she never
    // has to remember to press the button before forwarding it.
    for (final updated in _orders) {
      if (updated.id == order.id) {
        await _saveReceiptQuietly(updated);
        break;
      }
    }
  }

  /// Saves the receipt files and reports the folder, without a dialog.
  Future<void> _saveReceiptQuietly(DeliveryOrderEntity order) async {
    final settings = await _printerSettings();
    final layout = DeliveryReceiptLayoutBuilder.handoverReceipt(
      order: order,
      shippingCompany: _companyFor(order),
      shopNameAr: await _shopName(),
      shopPhone: await _shopPhone(),
      footerNoteAr: settings.footerNoteAr,
    );
    final result = await ref.read(deliveryReceiptDocumentsProvider).saveReceipt(
          layout: layout,
          documentName: order.orderNumber,
          settings: settings,
        );
    result.fold(
      (failure) => _tell(failure.messageAr),
      (saved) => _tell(
        'تم تسليم ${saved.documentName} وحفظ الإيصال في ${saved.directoryPath}',
      ),
    );
  }

  Future<void> _changeStatus(
    DeliveryOrderEntity order,
    DeliveryOrderStatus status,
  ) async {
    final result = await ref.read(deliveryOrdersRepositoryProvider).changeStatus(
          accessContext: _accessContext,
          companyId: _companyId,
          orderId: order.id,
          status: status,
        );
    result.fold(
      (failure) => _tell(failure.messageAr),
      (updated) => _tell('${updated.orderNumber}: ${updated.status.labelAr}'),
    );
    await _load();
  }

  Future<void> _newOrder() async {
    if (_companies.isEmpty) {
      _tell('أضف شركة شحن أولاً، ثم أنشئ الطلب وأسلّمه لها.');
      return;
    }
    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => _NewDeliveryOrderDialog(
        accessContext: _accessContext,
        companyId: _companyId,
        branchId: _branchId,
      ),
    );
    if (created == true) await _load();
  }

  Future<void> _manageCompanies() async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (ctx) => _ShippingCompaniesDialog(
        accessContext: _accessContext,
        companyId: _companyId,
        companies: _companies,
      ),
    );
    if (changed == true) await _load();
  }

  Future<void> _showManifest() async {
    if (_companies.isEmpty) {
      _tell('أضف شركة شحن أولاً.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => _ManifestDialog(
        accessContext: _accessContext,
        companyId: _companyId,
        companies: _companies,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('طلبات التوصيل'),
        actions: [
          IconButton(
            tooltip: 'شركات الشحن',
            onPressed: _manageCompanies,
            icon: const Icon(Icons.local_shipping_outlined),
          ),
          IconButton(
            tooltip: 'بيان تسليم يومي',
            onPressed: _showManifest,
            icon: const Icon(Icons.summarize_outlined),
          ),
          IconButton(
            tooltip: 'تحديث',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newOrder,
        icon: const Icon(Icons.add_rounded),
        label: const Text('طلب جديد'),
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
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('الكل'),
                selected: _statusFilter == null,
                onSelected: (_) {
                  setState(() => _statusFilter = null);
                  _load();
                },
              ),
              for (final status in DeliveryOrderStatus.values) ...[
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(status.labelAr),
                  selected: _statusFilter == status,
                  onSelected: (_) {
                    setState(() => _statusFilter = status);
                    _load();
                  },
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: _orders.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'لا توجد طلبات توصيل بعد. أنشئ طلباً جديداً ببيانات العميل '
                      'والأصناف، وسلّمه لشركة الشحن عشان تطلع البوليصة.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  itemCount: _orders.length,
                  itemBuilder: (context, index) =>
                      _buildOrderCard(context, _orders[index]),
                ),
        ),
      ],
    );
  }

  Widget _buildOrderCard(BuildContext context, DeliveryOrderEntity order) {
    final company = _companyFor(order);
    final companyLabel = company?.nameAr ??
        (order.shippingCompanyName ?? 'لم تُسلَّم لشركة شحن');
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        leading: const Icon(Icons.inventory_2_outlined),
        title: Text(
          '${order.orderNumber} — ${order.customerName}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${order.customerPhone} | $companyLabel'
          ' | ${DeliveryOrderCalculator.formatDate(order.orderDateEpochMs)}'
          ' | ${DeliveryOrderCalculator.formatMoney(order.totalMinor)}',
        ),
        trailing: Chip(
          label: Text(
            order.status.labelAr,
            style: TextStyle(fontSize: 12, color: _statusColor(order.status)),
          ),
          visualDensity: VisualDensity.compact,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('العنوان: ${order.deliveryAddress}'),
                if ((order.trackingNumber ?? '').isNotEmpty)
                  Text('رقم البوليصة: ${order.trackingNumber}'),
                const SizedBox(height: 8),
                for (final line in order.lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '${line.productName} — '
                      '${DeliveryOrderCalculator.formatQuantity(line.quantityScaled)} × '
                      '${DeliveryOrderCalculator.formatMoney(line.unitPriceMinor)} = '
                      '${DeliveryOrderCalculator.formatMoney(line.lineTotalMinor)}',
                    ),
                  ),
                const Divider(),
                Text(
                  'إجمالي المنتجات: '
                  '${DeliveryOrderCalculator.formatMoney(order.subtotalMinor)}'
                  ' | الشحن: '
                  '${DeliveryOrderCalculator.formatMoney(order.shippingMinor)}'
                  ' | الإجمالي: '
                  '${DeliveryOrderCalculator.formatMoney(order.totalMinor)}',
                ),
                Text('طريقة الدفع: ${order.paymentMethod.labelAr}'),
                if ((order.notes ?? '').isNotEmpty)
                  Text('ملاحظات: ${order.notes}'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (order.status == DeliveryOrderStatus.created)
                      FilledButton.tonalIcon(
                        onPressed: () => _assign(order),
                        icon: const Icon(Icons.local_shipping_outlined, size: 18),
                        label: const Text('تسليم لشركة الشحن'),
                      ),
                    if (order.status == DeliveryOrderStatus.handedToShipper) ...[
                      FilledButton.tonalIcon(
                        onPressed: () => _changeStatus(
                          order,
                          DeliveryOrderStatus.delivered,
                        ),
                        icon: const Icon(Icons.check_circle_outline, size: 18),
                        label: const Text('تم التسليم'),
                      ),
                      TextButton.icon(
                        onPressed: () => _changeStatus(
                          order,
                          DeliveryOrderStatus.returned,
                        ),
                        icon: const Icon(Icons.undo_rounded, size: 18),
                        label: const Text('مرتجع'),
                      ),
                    ],
                    if (order.status == DeliveryOrderStatus.created)
                      TextButton.icon(
                        onPressed: () => _changeStatus(
                          order,
                          DeliveryOrderStatus.cancelled,
                        ),
                        icon: const Icon(Icons.cancel_outlined, size: 18),
                        label: const Text('إلغاء'),
                      ),
                    TextButton.icon(
                      onPressed: () => _printLabel(order),
                      icon: const Icon(Icons.print_outlined, size: 18),
                      label: const Text('طباعة البوليصة'),
                    ),
                    TextButton.icon(
                      onPressed: () => _printReceipt(order),
                      icon: const Icon(Icons.receipt_long_outlined, size: 18),
                      label: const Text('طباعة الإيصال'),
                    ),
                    FilledButton.icon(
                      onPressed: () => _saveReceipt(order),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      label: const Text('حفظ الإيصال (PDF + نص)'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Color _statusColor(DeliveryOrderStatus status) {
    switch (status) {
      case DeliveryOrderStatus.created:
        return Colors.blue.shade700;
      case DeliveryOrderStatus.handedToShipper:
        return Colors.orange.shade800;
      case DeliveryOrderStatus.delivered:
        return Colors.green.shade700;
      case DeliveryOrderStatus.returned:
        return Colors.purple.shade700;
      case DeliveryOrderStatus.cancelled:
        return Colors.red.shade700;
    }
  }
}

/// Creates one order: customer details, lines, shipping and payment.
class _NewDeliveryOrderDialog extends ConsumerStatefulWidget {
  const _NewDeliveryOrderDialog({
    required this.accessContext,
    required this.companyId,
    required this.branchId,
  });

  final AccessContext accessContext;
  final String companyId;
  final String branchId;

  @override
  ConsumerState<_NewDeliveryOrderDialog> createState() =>
      _NewDeliveryOrderDialogState();
}

class _NewDeliveryOrderDialogState
    extends ConsumerState<_NewDeliveryOrderDialog> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _shippingCtrl = TextEditingController(text: '0');
  final _notesCtrl = TextEditingController();
  final _lineNameCtrl = TextEditingController();
  final _linePriceCtrl = TextEditingController();
  final _lineQtyCtrl = TextEditingController(text: '1');

  final List<DeliveryOrderLineDraft> _lines = [];
  DeliveryPaymentMethod _paymentMethod = DeliveryPaymentMethod.cashOnDelivery;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _shippingCtrl.dispose();
    _notesCtrl.dispose();
    _lineNameCtrl.dispose();
    _linePriceCtrl.dispose();
    _lineQtyCtrl.dispose();
    super.dispose();
  }

  int get _shippingMinor =>
      DeliveryOrderCalculator.parseMoney(_shippingCtrl.text) ?? 0;

  int get _subtotalMinor =>
      _lines.fold<int>(0, (sum, line) => sum + line.lineTotalMinor);

  int get _totalMinor => DeliveryOrderCalculator.totalMinor(
        subtotalMinor: _subtotalMinor,
        shippingMinor: _shippingMinor,
      );

  void _addLine() {
    final name = _lineNameCtrl.text.trim();
    final price = DeliveryOrderCalculator.parseMoney(_linePriceCtrl.text);
    final quantity = DeliveryOrderCalculator.parseQuantity(_lineQtyCtrl.text);
    if (name.isEmpty || price == null || quantity == null) {
      setState(() => _error = 'اكتب اسم الصنف وسعره والكمية.');
      return;
    }
    final draft = DeliveryOrderLineDraft(
      productName: name,
      unitPriceMinor: price,
      quantityScaled: quantity,
    );
    final lineError = DeliveryOrderCalculator.validateLine(draft.toEntity());
    if (lineError != null) {
      setState(() => _error = lineError);
      return;
    }
    setState(() {
      _error = null;
      _lines.add(draft);
      _lineNameCtrl.clear();
      _linePriceCtrl.clear();
      _lineQtyCtrl.text = '1';
    });
  }

  Future<void> _pickFromCatalogue() async {
    final item = await showDialog<DeliveryCatalogueItem>(
      context: context,
      builder: (ctx) => _CataloguePickerDialog(
        accessContext: widget.accessContext,
        companyId: widget.companyId,
      ),
    );
    if (item == null) return;
    setState(() {
      _lineNameCtrl.text = item.nameAr;
      _linePriceCtrl.text =
          DeliveryOrderCalculator.formatMoney(item.salePriceMinor);
    });
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = await ref
        .read(deliveryOrdersRepositoryProvider)
        .createOrder(
          accessContext: widget.accessContext,
          companyId: widget.companyId,
          branchId: widget.branchId,
          customerName: _nameCtrl.text,
          customerPhone: _phoneCtrl.text,
          deliveryAddress: _addressCtrl.text,
          lines: _lines,
          shippingMinor: _shippingMinor,
          paymentMethod: _paymentMethod,
          notes: _notesCtrl.text,
        );
    if (!mounted) return;
    result.fold(
      (failure) => setState(() {
        _saving = false;
        _error = failure.messageAr;
      }),
      (order) => Navigator.of(context).pop(true),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('طلب توصيل جديد'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'اسم العميل'),
              ),
              TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'رقم الهاتف'),
              ),
              TextField(
                controller: _addressCtrl,
                decoration: const InputDecoration(labelText: 'العنوان'),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'الأصناف',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _pickFromCatalogue,
                    icon: const Icon(Icons.storefront_outlined, size: 18),
                    label: const Text('من الكتالوج'),
                  ),
                ],
              ),
              for (var i = 0; i < _lines.length; i++)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(_lines[i].productName),
                  subtitle: Text(
                    '${DeliveryOrderCalculator.formatQuantity(_lines[i].quantityScaled)} × '
                    '${DeliveryOrderCalculator.formatMoney(_lines[i].unitPriceMinor)} = '
                    '${DeliveryOrderCalculator.formatMoney(_lines[i].lineTotalMinor)}',
                  ),
                  trailing: IconButton(
                    tooltip: 'حذف',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => setState(() => _lines.removeAt(i)),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _lineNameCtrl,
                      decoration: const InputDecoration(labelText: 'الصنف'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _linePriceCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'السعر'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _lineQtyCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'الكمية'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'إضافة الصنف',
                    onPressed: _addLine,
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _shippingCtrl,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'الشحن'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<DeliveryPaymentMethod>(
                initialValue: _paymentMethod,
                decoration: const InputDecoration(labelText: 'طريقة الدفع'),
                items: [
                  for (final method in DeliveryPaymentMethod.values)
                    DropdownMenuItem(
                      value: method,
                      child: Text(method.labelAr),
                    ),
                ],
                onChanged: (value) => setState(
                  () => _paymentMethod =
                      value ?? DeliveryPaymentMethod.cashOnDelivery,
                ),
              ),
              TextField(
                controller: _notesCtrl,
                decoration: const InputDecoration(labelText: 'ملاحظات'),
              ),
              const SizedBox(height: 12),
              Text(
                'إجمالي المنتجات: '
                '${DeliveryOrderCalculator.formatMoney(_subtotalMinor)}'
                '  |  الشحن: ${DeliveryOrderCalculator.formatMoney(_shippingMinor)}'
                '  |  الإجمالي: ${DeliveryOrderCalculator.formatMoney(_totalMinor)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(color: Colors.red.shade700),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'جارٍ الحفظ…' : 'حفظ الطلب'),
        ),
      ],
    );
  }
}

/// Picks a catalogue item to fill a line.
class _CataloguePickerDialog extends ConsumerStatefulWidget {
  const _CataloguePickerDialog({
    required this.accessContext,
    required this.companyId,
  });

  final AccessContext accessContext;
  final String companyId;

  @override
  ConsumerState<_CataloguePickerDialog> createState() =>
      _CataloguePickerDialogState();
}

class _CataloguePickerDialogState
    extends ConsumerState<_CataloguePickerDialog> {
  final _searchCtrl = TextEditingController();
  List<DeliveryCatalogueItem> _items = const [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => _search(''));
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    setState(() => _loading = true);
    final result = await ref.read(deliveryOrdersRepositoryProvider).listCatalogueItems(
          accessContext: widget.accessContext,
          companyId: widget.companyId,
          query: query,
        );
    if (!mounted) return;
    result.fold(
      (failure) => setState(() {
        _loading = false;
        _error = failure.messageAr;
      }),
      (items) => setState(() {
        _loading = false;
        _items = items;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('اختيار صنف من الكتالوج'),
      content: SizedBox(
        width: 480,
        height: 420,
        child: Column(
          children: [
            TextField(
              controller: _searchCtrl,
              decoration: const InputDecoration(
                labelText: 'بحث بالاسم أو الكود',
                prefixIcon: Icon(Icons.search),
              ),
              onSubmitted: _search,
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Expanded(child: Center(child: Text(_error!)))
            else if (_items.isEmpty)
              const Expanded(child: Center(child: Text('لا توجد أصناف مطابقة.')))
            else
              Expanded(
                child: ListView.builder(
                  itemCount: _items.length,
                  itemBuilder: (context, index) {
                    final item = _items[index];
                    return ListTile(
                      dense: true,
                      title: Text(item.nameAr),
                      subtitle: Text(
                        '${DeliveryOrderCalculator.formatMoney(item.salePriceMinor)}'
                        '${(item.unitNameAr ?? '').isEmpty ? '' : ' / ${item.unitNameAr}'}',
                      ),
                      onTap: () => Navigator.of(context).pop(item),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إغلاق'),
        ),
      ],
    );
  }
}

/// Hands one order to a shipping company and records its tracking number.
class _AssignShipperDialog extends ConsumerStatefulWidget {
  const _AssignShipperDialog({
    required this.order,
    required this.companies,
    required this.accessContext,
    required this.companyId,
  });

  final DeliveryOrderEntity order;
  final List<ShippingCompanyEntity> companies;
  final AccessContext accessContext;
  final String companyId;

  @override
  ConsumerState<_AssignShipperDialog> createState() =>
      _AssignShipperDialogState();
}

class _AssignShipperDialogState extends ConsumerState<_AssignShipperDialog> {
  final _trackingCtrl = TextEditingController();
  late String _selectedCompanyId = widget.order.shippingCompanyId ??
      widget.companies
          .firstWhere(
            (company) => company.isActive,
            orElse: () => widget.companies.first,
          )
          .id;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _trackingCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final result =
        await ref.read(deliveryOrdersRepositoryProvider).assignToShippingCompany(
              accessContext: widget.accessContext,
              companyId: widget.companyId,
              orderId: widget.order.id,
              shippingCompanyId: _selectedCompanyId,
              trackingNumber: _trackingCtrl.text,
            );
    if (!mounted) return;
    result.fold(
      (failure) => setState(() {
        _saving = false;
        _error = failure.messageAr;
      }),
      (_) => Navigator.of(context).pop(true),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('تسليم ${widget.order.orderNumber} لشركة شحن'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _selectedCompanyId,
              decoration: const InputDecoration(labelText: 'شركة الشحن'),
              items: [
                for (final company in widget.companies)
                  DropdownMenuItem(
                    value: company.id,
                    child: Text(
                      company.isActive
                          ? company.nameAr
                          : '${company.nameAr} (غير نشطة)',
                    ),
                  ),
              ],
              onChanged: (value) => setState(
                () => _selectedCompanyId = value ?? _selectedCompanyId,
              ),
            ),
            TextField(
              controller: _trackingCtrl,
              decoration: const InputDecoration(
                labelText: 'رقم البوليصة / التتبع',
                hintText: 'اتركه فارغاً لو الشركة لم تسلّم الرقم بعد',
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Colors.red.shade700),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'جارٍ الحفظ…' : 'تسليم'),
        ),
      ],
    );
  }
}

/// Manages the shipping companies.
class _ShippingCompaniesDialog extends ConsumerStatefulWidget {
  const _ShippingCompaniesDialog({
    required this.accessContext,
    required this.companyId,
    required this.companies,
  });

  final AccessContext accessContext;
  final String companyId;
  final List<ShippingCompanyEntity> companies;

  @override
  ConsumerState<_ShippingCompaniesDialog> createState() =>
      _ShippingCompaniesDialogState();
}

class _ShippingCompaniesDialogState
    extends ConsumerState<_ShippingCompaniesDialog> {
  late List<ShippingCompanyEntity> _companies = widget.companies;
  bool _changed = false;
  String? _error;

  Future<void> _edit({ShippingCompanyEntity? company}) async {
    final nameCtrl = TextEditingController(text: company?.nameAr ?? '');
    final phoneCtrl = TextEditingController(text: company?.phone ?? '');
    final prefixCtrl = TextEditingController(text: company?.trackingPrefix ?? '');
    final notesCtrl = TextEditingController(text: company?.notes ?? '');
    var isActive = company?.isActive ?? true;
    String? dialogError;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(company == null ? 'شركة شحن جديدة' : 'تعديل شركة الشحن'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'اسم الشركة'),
                  ),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'الهاتف'),
                  ),
                  TextField(
                    controller: prefixCtrl,
                    decoration: const InputDecoration(
                      labelText: 'بادئة رقم التتبع (اختياري)',
                      hintText: 'مثال: ARX-',
                    ),
                  ),
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(labelText: 'ملاحظات'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('نشطة'),
                    value: isActive,
                    onChanged: (value) =>
                        setDialogState(() => isActive = value),
                  ),
                  if (dialogError != null)
                    Text(
                      dialogError!,
                      style: TextStyle(color: Colors.red.shade700),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final result =
                    await ref.read(deliveryOrdersRepositoryProvider).saveShippingCompany(
                          accessContext: widget.accessContext,
                          companyId: widget.companyId,
                          id: company?.id,
                          nameAr: nameCtrl.text,
                          phone: phoneCtrl.text,
                          notes: notesCtrl.text,
                          trackingPrefix: prefixCtrl.text,
                          isActive: isActive,
                        );
                final error = result.fold<String?>(
                  (failure) => failure.messageAr,
                  (_) => null,
                );
                if (error == null) {
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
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

    nameCtrl.dispose();
    phoneCtrl.dispose();
    prefixCtrl.dispose();
    notesCtrl.dispose();

    if (saved != true) return;
    final refreshed =
        await ref.read(deliveryOrdersRepositoryProvider).listShippingCompanies(
              accessContext: widget.accessContext,
              companyId: widget.companyId,
              includeInactive: true,
            );
    if (!mounted) return;
    refreshed.fold(
      (failure) => setState(() => _error = failure.messageAr),
      (companies) => setState(() {
        _companies = companies;
        _changed = true;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('شركات الشحن'),
      content: SizedBox(
        width: 520,
        height: 400,
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                onPressed: () => _edit(),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('شركة جديدة'),
              ),
            ),
            const SizedBox(height: 8),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Colors.red.shade700),
                ),
              ),
            Expanded(
              child: _companies.isEmpty
                  ? const Center(
                      child: Text('لا توجد شركات شحن بعد. أضف شركة أولاً.'),
                    )
                  : ListView.builder(
                      itemCount: _companies.length,
                      itemBuilder: (context, index) {
                        final company = _companies[index];
                        return ListTile(
                          dense: true,
                          leading: const Icon(Icons.local_shipping_outlined),
                          title: Text(company.nameAr),
                          subtitle: Text(
                            '${(company.phone ?? '').isEmpty ? 'بدون هاتف' : company.phone}'
                            '${(company.trackingPrefix ?? '').isEmpty ? '' : ' | بادئة: ${company.trackingPrefix}'}'
                            '${company.isActive ? '' : ' | غير نشطة'}',
                          ),
                          trailing: TextButton(
                            onPressed: () => _edit(company: company),
                            child: const Text('تعديل'),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(_changed),
          child: const Text('تم'),
        ),
      ],
    );
  }
}

/// The daily manifest of one shipping company: print it or save it.
class _ManifestDialog extends ConsumerStatefulWidget {
  const _ManifestDialog({
    required this.accessContext,
    required this.companyId,
    required this.companies,
  });

  final AccessContext accessContext;
  final String companyId;
  final List<ShippingCompanyEntity> companies;

  @override
  ConsumerState<_ManifestDialog> createState() => _ManifestDialogState();
}

class _ManifestDialogState extends ConsumerState<_ManifestDialog> {
  late String _selectedCompanyId = widget.companies.first.id;
  final int _dayEpochMs = DateTime.now().millisecondsSinceEpoch;
  DeliveryManifestEntity? _manifest;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final result = await ref.read(deliveryOrdersRepositoryProvider).dailyManifest(
          accessContext: widget.accessContext,
          companyId: widget.companyId,
          shippingCompanyId: _selectedCompanyId,
          dayEpochMs: _dayEpochMs,
        );
    if (!mounted) return;
    result.fold(
      (failure) => setState(() {
        _loading = false;
        _error = failure.messageAr;
      }),
      (manifest) => setState(() {
        _loading = false;
        _error = null;
        _manifest = manifest;
      }),
    );
  }

  ShippingCompanyEntity? get _selectedCompany {
    for (final company in widget.companies) {
      if (company.id == _selectedCompanyId) return company;
    }
    return null;
  }

  Future<String> _shopName() async {
    final result = await ref.read(deliveryOrdersRepositoryProvider).loadShopHeader(
          accessContext: widget.accessContext,
          companyId: widget.companyId,
        );
    return result.fold((_) => 'RAWAJ', (header) => header.nameAr);
  }

  Future<void> _print() async {
    final manifest = _manifest;
    if (manifest == null || manifest.orders.isEmpty) {
      _tell('لا توجد طلبات مسلّمة لهذه الشركة في هذا اليوم.');
      return;
    }
    final settingsResult =
        await ref.read(printerSettingsRepositoryProvider).loadPrinterSettings();
    final settings = settingsResult.getOrElse(
      (_) => const PrinterSettingsEntity(),
    );
    final layout = DeliveryReceiptLayoutBuilder.dailyManifest(
      manifest: manifest,
      shopNameAr: await _shopName(),
      footerNoteAr: settings.footerNoteAr,
    );
    final result = await ref.read(receiptPrinterServiceProvider).printLayout(
          layout: layout,
          documentName: 'RAWAJ manifest ${manifest.shippingCompanyName}',
          settingsOverride: settings,
        );
    result.fold(
      (failure) => _tell(failure.messageAr),
      (_) => _tell('تمت طباعة بيان التسليم.'),
    );
  }

  Future<void> _save() async {
    final manifest = _manifest;
    if (manifest == null || manifest.orders.isEmpty) {
      _tell('لا توجد طلبات مسلّمة لهذه الشركة في هذا اليوم.');
      return;
    }
    final settingsResult =
        await ref.read(printerSettingsRepositoryProvider).loadPrinterSettings();
    final settings = settingsResult.getOrElse(
      (_) => const PrinterSettingsEntity(),
    );
    final layout = DeliveryReceiptLayoutBuilder.dailyManifest(
      manifest: manifest,
      shopNameAr: await _shopName(),
      footerNoteAr: settings.footerNoteAr,
    );
    final result = await ref.read(deliveryReceiptDocumentsProvider).saveReceipt(
          layout: layout,
          documentName:
              'manifest-${manifest.shippingCompanyName}-${DeliveryOrderCalculator.formatDate(manifest.dayStartEpochMs)}',
          settings: settings,
        );
    result.fold(
      (failure) => _tell(failure.messageAr),
      (saved) => _tell('تم الحفظ: ${saved.pdfPath}'),
    );
  }

  void _tell(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final manifest = _manifest;
    return AlertDialog(
      title: const Text('بيان تسليم يومي'),
      content: SizedBox(
        width: 520,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _selectedCompanyId,
              decoration: const InputDecoration(labelText: 'شركة الشحن'),
              items: [
                for (final company in widget.companies)
                  DropdownMenuItem(
                    value: company.id,
                    child: Text(company.nameAr),
                  ),
              ],
              onChanged: (value) {
                setState(() => _selectedCompanyId = value ?? _selectedCompanyId);
                _load();
              },
            ),
            const SizedBox(height: 8),
            Text(
              'اليوم: ${DeliveryOrderCalculator.formatDate(_dayEpochMs)}',
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Expanded(child: Center(child: Text(_error!)))
            else if (manifest == null || manifest.orders.isEmpty)
              const Expanded(
                child: Center(
                  child: Text('لا توجد طلبات مسلّمة لهذه الشركة في هذا اليوم.'),
                ),
              )
            else
              Expanded(
                child: ListView.builder(
                  itemCount: manifest.orders.length,
                  itemBuilder: (context, index) {
                    final order = manifest.orders[index];
                    return ListTile(
                      dense: true,
                      title: Text('${order.orderNumber} — ${order.customerName}'),
                      subtitle: Text(order.customerPhone),
                      trailing: Text(
                        DeliveryOrderCalculator.formatMoney(
                          order.cashOnDeliveryMinor,
                        ),
                      ),
                    );
                  },
                ),
              ),
            if (manifest != null && manifest.orders.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'عدد الطلبات: ${manifest.ordersCount}'
                  '  |  إجمالي التحصيل: '
                  '${DeliveryOrderCalculator.formatMoney(manifest.cashOnDeliveryTotalMinor)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            if (_selectedCompany == null) const SizedBox.shrink(),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إغلاق'),
        ),
        TextButton.icon(
          onPressed: _save,
          icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
          label: const Text('حفظ PDF + نص'),
        ),
        FilledButton.icon(
          onPressed: _print,
          icon: const Icon(Icons.print_outlined, size: 18),
          label: const Text('طباعة'),
        ),
      ],
    );
  }
}
