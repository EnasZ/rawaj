import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:rawaj/core/router/route_names.dart';
import 'package:rawaj/core/theme/design_tokens.dart';
import 'package:rawaj/core/theme/rawaj_design_system.dart';
import 'package:rawaj/core/widgets/biz_button.dart';
import 'package:rawaj/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:rawaj/features/pos_and_sales/data/services/receipt_logo_storage_service.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/printer_settings_entity.dart';
import 'package:rawaj/features/pos_and_sales/presentation/controllers/printer_controller.dart';

/// Receipt printer, cash drawer and shop logo configuration for the POS.
///
/// Everything here is stored locally in `app_settings`, so the choices survive
/// closing the app. The screen never claims a print worked: the test buttons
/// report exactly what the Windows spooler answered.
class PrinterSettingsScreen extends ConsumerStatefulWidget {
  const PrinterSettingsScreen({super.key});

  @override
  ConsumerState<PrinterSettingsScreen> createState() =>
      _PrinterSettingsScreenState();
}

class _PrinterSettingsScreenState extends ConsumerState<PrinterSettingsScreen> {
  final TextEditingController _footerController = TextEditingController();
  List<String> _printers = const <String>[];
  String? _printersError;
  bool _loadingPrinters = true;
  bool _testPrinting = false;
  bool _testingDrawer = false;
  bool _pickingLogo = false;
  bool _footerInitialised = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPrinters());
  }

  @override
  void dispose() {
    _footerController.dispose();
    super.dispose();
  }

  Future<void> _loadPrinters() async {
    setState(() => _loadingPrinters = true);
    final (printers, error) =
        await ref.read(printerSettingsControllerProvider.notifier).listPrinters();
    if (!mounted) return;
    setState(() {
      _printers = printers;
      _printersError = error;
      _loadingPrinters = false;
    });
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _runTestPrint(String companyNameAr) async {
    setState(() => _testPrinting = true);
    final result = await ref
        .read(printerSettingsControllerProvider.notifier)
        .printTestPage(companyNameAr);
    if (!mounted) return;
    setState(() => _testPrinting = false);
    result.fold(
      (message) => _showMessage(message),
      (_) => _showMessage(
        'تم إرسال الصفحة التجريبية إلى الطابعة. لو الورق خرج فيه رموز غريبة '
        'بدل العربي، اختاري وضع الطباعة بالصورة.',
      ),
    );
  }

  Future<void> _runDrawerTest() async {
    setState(() => _testingDrawer = true);
    final result =
        await ref.read(printerSettingsControllerProvider.notifier).testCashDrawer();
    if (!mounted) return;
    setState(() => _testingDrawer = false);
    result.fold(
      (message) => _showMessage(message),
      (_) => _showMessage(
        'تم إرسال أمر فتح الدرج. لو الدرج ما فتحش، تأكدي إن كابل الدرج في '
        'مخرج الدرج بالطابعة وإن الطابعة شغالة.',
      ),
    );
  }

  Future<void> _pickLogo() async {
    setState(() => _pickingLogo = true);
    final path =
        await ref.read(printerSettingsControllerProvider.notifier).pickAndStoreLogo();
    if (!mounted) return;
    setState(() => _pickingLogo = false);
    if (path == null) {
      _showMessage('لم يتم اختيار صورة. اختاري ملف صورة PNG أو JPG.');
      return;
    }
    _showMessage('تم حفظ اللوجو وسيظهر في أول الإيصال.');
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(printerSettingsControllerProvider);
    final settings = settingsAsync.valueOrNull ?? const PrinterSettingsEntity();
    final transport = ref.watch(receiptTransportProvider);
    final controller = ref.read(printerSettingsControllerProvider.notifier);
    final companyNameAr = ref.watch(companyControllerProvider).valueOrNull
            ?.activeCompany
            ?.nameAr ??
        'RAWAJ';

    if (!_footerInitialised && settingsAsync.hasValue) {
      _footerController.text = settings.footerNoteAr;
      _footerInitialised = true;
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RawajAppBar(
                title: 'إعدادات طابعة الإيصالات ودرج النقدية',
                icon: Icons.print_rounded,
                module: RawajModule.settings,
                onHomeTap: () => context.go(RouteNames.dashboard),
                actions: [
                  BizButton(
                    label: 'الانتقال إلى نقطة البيع (POS)',
                    icon: Icons.point_of_sale_rounded,
                    variant: BizButtonVariant.secondary,
                    onPressed: () => context.go(RouteNames.pos),
                  ),
                ],
              ),
              const SizedBox(height: BizDesignTokens.spaceLg),

              if (!transport.isSupported)
                Padding(
                  padding: const EdgeInsets.only(
                    bottom: BizDesignTokens.spaceLg,
                  ),
                  child: RawajGlassCard(
                    module: RawajModule.settings,
                    padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          color: BizDesignTokens.warningAmber,
                        ),
                        const SizedBox(width: BizDesignTokens.spaceMd),
                        Expanded(
                          child: Text(
                            transport.unsupportedReasonAr,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              _sectionCard(
                context,
                title: '1. الطابعة المتصلة',
                icon: Icons.usb_rounded,
                children: [
                  Text(
                    'اختاري طابعة الإيصالات من قائمة الطابعات المثبتة على '
                    'ويندوز. الطابعة الحرارية بتظهر باسمها زي ما هو مسجل في '
                    'تعريف الويندوز.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: BizDesignTokens.spaceMd),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _selectedPrinterName(settings),
                          decoration: const InputDecoration(
                            labelText: 'طابعة الإيصالات',
                            border: OutlineInputBorder(),
                          ),
                          items: _printerItems(settings),
                          onChanged: _loadingPrinters
                              ? null
                              : (value) async {
                                  if (value == null || value.isEmpty) return;
                                  final saved =
                                      await controller.selectPrinter(value);
                                  if (!saved) {
                                    _showMessage(
                                      'تعذر حفظ اختيار الطابعة في قاعدة '
                                      'البيانات.',
                                    );
                                  }
                                },
                        ),
                      ),
                      const SizedBox(width: BizDesignTokens.spaceMd),
                      BizButton(
                        label: _loadingPrinters ? 'جارٍ التحديث' : 'تحديث القائمة',
                        icon: Icons.refresh_rounded,
                        variant: BizButtonVariant.secondary,
                        isLoading: _loadingPrinters,
                        onPressed: _loadPrinters,
                      ),
                    ],
                  ),
                  if (_printersError != null) ...[
                    const SizedBox(height: BizDesignTokens.spaceSm),
                    Text(
                      _printersError!,
                      style: const TextStyle(
                        color: BizDesignTokens.dangerCrimson,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ] else if (!_loadingPrinters && _printers.isEmpty) ...[
                    const SizedBox(height: BizDesignTokens.spaceSm),
                    const Text(
                      'مفيش طابعات ظاهرة. ثبّتي تعريف طابعة RP350 على ويندوز، '
                      'أو أضيفي طابعة من نوع Generic / Text Only، وبعدين '
                      'اضغطي "تحديث القائمة".',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                  const SizedBox(height: BizDesignTokens.spaceMd),
                  Wrap(
                    spacing: BizDesignTokens.spaceMd,
                    runSpacing: BizDesignTokens.spaceSm,
                    children: [
                      BizButton(
                        label: 'طباعة صفحة تجريبية',
                        icon: Icons.receipt_long_rounded,
                        isLoading: _testPrinting,
                        onPressed: settings.hasPrinter
                            ? () => _runTestPrint(companyNameAr)
                            : null,
                      ),
                      BizButton(
                        label: 'اختبار فتح درج النقدية',
                        icon: Icons.point_of_sale_rounded,
                        variant: BizButtonVariant.secondary,
                        isLoading: _testingDrawer,
                        onPressed: settings.hasPrinter ? _runDrawerTest : null,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: BizDesignTokens.spaceLg),

              _sectionCard(
                context,
                title: '2. شكل الإيصال',
                icon: Icons.tune_rounded,
                children: [
                  const Text(
                    'مقاس ورق الطابعة الحرارية',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: BizDesignTokens.spaceSm),
                  Wrap(
                    spacing: BizDesignTokens.spaceSm,
                    children: [
                      for (final size in ReceiptPaperSize.values)
                        ChoiceChip(
                          label: Text(size.labelAr),
                          selected: settings.paperSize == size,
                          onSelected: (_) =>
                              unawaited(controller.selectPaperSize(size)),
                        ),
                    ],
                  ),
                  const Divider(height: BizDesignTokens.spaceXl),
                  const Text(
                    'طريقة طباعة العربي',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: BizDesignTokens.spaceSm),
                  for (final mode in ReceiptArabicMode.values)
                    RadioListTile<ReceiptArabicMode>(
                      contentPadding: EdgeInsets.zero,
                      value: mode,
                      groupValue: settings.arabicMode,
                      onChanged: (value) {
                        if (value == null) return;
                        unawaited(controller.selectArabicMode(value));
                      },
                      title: Text(
                        mode.labelAr,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        mode == ReceiptArabicMode.image
                            ? 'الإيصال بيتحول لصورة سوداء وأبيض والطابعة تطبعها '
                                'زي ما هي، فالحروف العربية بتطلع موصولة وبالترتيب '
                                'الصح على أي طابعة. أبطأ شوية وده الوضع المضمون.'
                            : 'الإيصال بيتبعت نص بكود الصفحة العربي (CP1256). أسرع، '
                                'بس الحروف بتطلع صح فقط لو الطابعة نفسها بتدعم '
                                'العربي. لو طلع رموز غريبة ارجعي لوضع الصورة.',
                      ),
                    ),
                  const Divider(height: BizDesignTokens.spaceXl),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: settings.autoPrintOnCheckout,
                    onChanged: (value) =>
                        unawaited(controller.setAutoPrintOnCheckout(value)),
                    title: const Text(
                      'طباعة إيصال نقطة البيع تلقائياً فور إتمام الفاتورة',
                    ),
                    subtitle: const Text(
                      'لو قفلتيها، الفاتورة بتتحفظ والإيصال يفضل في شاشة '
                      'المبيعات لحد ما تطبعيه بنفسك.',
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: settings.drawerKickEnabled,
                    onChanged: (value) =>
                        unawaited(controller.setDrawerKickEnabled(value)),
                    title: const Text(
                      'فتح درج النقدية تلقائياً بعد البيع النقدي',
                    ),
                    subtitle: const Text(
                      'الدرج بيتوصل بمخرج الدرج في الطابعة، والأمر بيتبعت بعد '
                      'ما الإيصال يطبع.',
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: settings.showTaxBreakdownOnReceipt,
                    onChanged: (value) =>
                        unawaited(controller.setShowTaxBreakdown(value)),
                    title: const Text('إظهار سطر الضريبة على الإيصال'),
                  ),
                  const Divider(height: BizDesignTokens.spaceXl),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _footerController,
                          decoration: const InputDecoration(
                            labelText: 'آخر سطر في الإيصال (تذييل)',
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: (value) =>
                              unawaited(controller.setFooterNote(value)),
                        ),
                      ),
                      const SizedBox(width: BizDesignTokens.spaceMd),
                      BizButton(
                        label: 'حفظ النص',
                        icon: Icons.save_rounded,
                        variant: BizButtonVariant.secondary,
                        onPressed: () async {
                          final saved = await controller.setFooterNote(
                            _footerController.text,
                          );
                          _showMessage(
                            saved
                                ? 'تم حفظ تذييل الإيصال.'
                                : 'تعذر حفظ النص في قاعدة البيانات.',
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: BizDesignTokens.spaceLg),

              _sectionCard(
                context,
                title: '3. لوجو المحل أعلى الإيصال',
                icon: Icons.image_rounded,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 200,
                        height: 120,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(
                            BizDesignTokens.radiusMd,
                          ),
                          border: Border.all(
                            color: Theme.of(context).dividerColor,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: ReceiptLogoStorageService.fileExistsSync(
                          settings.logoPath,
                        )
                            ? Image.file(
                                File(settings.logoPath!),
                                fit: BoxFit.contain,
                              )
                            : const Text(
                                'لا يوجد لوجو',
                                style: TextStyle(fontSize: 12),
                              ),
                      ),
                      const SizedBox(width: BizDesignTokens.spaceLg),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'الصورة بتتحول تلقائياً لأسود وأبيض وبعرض ورق '
                              'الطابعة (576 نقطة لحد 80 مم)، وبتتطبع في أول '
                              'الإيصال.',
                            ),
                            const SizedBox(height: BizDesignTokens.spaceSm),
                            const Text(
                              'أفضل نتيجة: لوجو بسيط عالي التباين. الصور '
                              'الفوتوغرافية بتطلع مبكسلة على الورق الحراري.',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: BizDesignTokens.spaceMd),
                            Wrap(
                              spacing: BizDesignTokens.spaceMd,
                              runSpacing: BizDesignTokens.spaceSm,
                              children: [
                                BizButton(
                                  label: settings.logoPath == null
                                      ? 'اختيار صورة اللوجو'
                                      : 'تغيير اللوجو',
                                  icon: Icons.upload_file_rounded,
                                  isLoading: _pickingLogo,
                                  onPressed: _pickLogo,
                                ),
                                if (settings.logoPath != null)
                                  BizButton(
                                    label: 'إزالة اللوجو',
                                    icon: Icons.delete_outline_rounded,
                                    variant: BizButtonVariant.danger,
                                    onPressed: () async {
                                      await controller.clearLogo();
                                      _showMessage('تم حذف اللوجو من الإيصال.');
                                    },
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: BizDesignTokens.spaceLg),

              _sectionCard(
                context,
                title: '4. أول طباعة على جهاز المحل',
                icon: Icons.help_outline_rounded,
                children: const [
                  _NumberedLine(
                    number: '1',
                    text: 'ثبّتي تعريف طابعة Rongta RP350 على ويندوز من قرص '
                        'التعريف، أو أضيفي طابعة جديدة من نوع Generic / Text '
                        'Only على نفس منفذ USB.',
                  ),
                  _NumberedLine(
                    number: '2',
                    text: 'وصّلي الطابعة بالكهرباء والUSB وشغّليها، وبعدين '
                        'اضغطي "تحديث القائمة" واختاري اسمها.',
                  ),
                  _NumberedLine(
                    number: '3',
                    text: 'اضغطي "طباعة صفحة تجريبية". لو الورق خرج فيه عربي '
                        'مظبوط، جربي فاتورة حقيقية من نقطة البيع.',
                  ),
                  _NumberedLine(
                    number: '4',
                    text: 'لو مفيش طباعة خالص: اتأكدي إن الطابعة مش متوقفة في '
                        'قائمة الطابعات في ويندوز، وإنها هي الافتراضية لو '
                        'هتستخدمي تعريف Generic / Text Only.',
                  ),
                ],
              ),
              const SizedBox(height: BizDesignTokens.spaceXl),
            ],
          ),
        ),
      ),
    );
  }

  String? _selectedPrinterName(PrinterSettingsEntity settings) {
    if (settings.printerName.isEmpty) return null;
    if (_printers.contains(settings.printerName)) return settings.printerName;
    // Keep a saved printer selectable even when it is currently unplugged.
    return settings.printerName;
  }

  List<DropdownMenuItem<String>> _printerItems(PrinterSettingsEntity settings) {
    final names = <String>[..._printers];
    if (settings.printerName.isNotEmpty && !names.contains(settings.printerName)) {
      names.insert(0, settings.printerName);
    }
    return [
      for (final name in names)
        DropdownMenuItem<String>(value: name, child: Text(name)),
    ];
  }

  Widget _sectionCard(
    BuildContext context, {
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    return RawajGlassCard(
      module: RawajModule.settings,
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: BizDesignTokens.spaceSm),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const Divider(height: BizDesignTokens.spaceXl),
          ...children,
        ],
      ),
    );
  }
}

class _NumberedLine extends StatelessWidget {
  const _NumberedLine({required this.number, required this.text});

  final String number;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: BizDesignTokens.spaceSm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: BizDesignTokens.primaryAccent,
              shape: BoxShape.circle,
            ),
            child: Text(
              number,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: BizDesignTokens.spaceSm),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
