import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/localization/app_localizations.dart';
import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/services/refresh_connectivity_helper.dart';
import 'package:bizflow/core/theme/design_tokens.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_button.dart';
import 'package:bizflow/core/widgets/biz_state_views.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/backup_and_restore/domain/entities/backup_entities.dart';
import 'package:bizflow/features/backup_and_restore/presentation/controllers/backup_controller.dart';
import 'package:bizflow/features/catalog_and_products/presentation/controllers/catalog_controller.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:bizflow/features/employees/presentation/controllers/employees_controller.dart';
import 'package:bizflow/features/inventory/presentation/controllers/inventory_controller.dart';
import 'package:bizflow/features/pos_and_sales/presentation/controllers/pos_controller.dart';
import 'package:bizflow/features/settings/presentation/controllers/settings_controller.dart';
import 'package:bizflow/features/sync_and_backend/domain/entities/sync_entities.dart';
import 'package:bizflow/features/sync_and_backend/presentation/controllers/sync_controller.dart';

/// Application Settings, Local Consistent SQLite Backup, AES-256-GCM Encryption,
/// Safe Restore, Retention Policy, Optional Google Drive Integration, and Disaster Recovery Guide.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _encryptNewBackup = false;
  bool _uploadToDriveOnBackup = false;
  bool _autoPrintReceiptOnCheckout = true;
  bool _showTaxBreakdownOnReceipt = true;
  String _thermalPaperSize = '80mm';
  final TextEditingController _passphraseController = TextEditingController();
  final TextEditingController _backupNotesController = TextEditingController();
  final TextEditingController _oauthTokenController = TextEditingController();
  final TextEditingController _deviceIdController = TextEditingController();
  final TextEditingController _deviceNameController = TextEditingController();
  final TextEditingController _serverUrlController = TextEditingController();

  @override
  void dispose() {
    _passphraseController.dispose();
    _backupNotesController.dispose();
    _oauthTokenController.dispose();
    _deviceIdController.dispose();
    _deviceNameController.dispose();
    _serverUrlController.dispose();
    super.dispose();
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024.0;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    final mb = kb / 1024.0;
    return '${mb.toStringAsFixed(2)} MB';
  }

  String _formatDateTime(int epochMs) {
    final d = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return '$y-$m-$day $hh:$mm';
  }

  Future<void> _showRestoreConfirmationDialog(
    BuildContext context,
    BackupRecordEntity backup,
  ) async {
    final confirmTextController = TextEditingController();
    final decryptPassController = TextEditingController();
    bool explicitChecked = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return AlertDialog(
            title: const Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: BizDesignTokens.dangerCrimson,
                ),
                SizedBox(width: BizDesignTokens.spaceSm),
                Expanded(
                  child: Text('تأكيد استعادة قاعدة البيانات'),
                ),
              ],
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'النسخة المحددة: ${backup.fileName}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: BizDesignTokens.spaceXs),
                    Text(
                      'البصمة الرقمية (SHA-256): ${backup.sha256Checksum.substring(0, 20)}...',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    const SizedBox(height: BizDesignTokens.spaceMd),
                    Container(
                      padding: const EdgeInsets.all(BizDesignTokens.spaceSm),
                      decoration: BoxDecoration(
                        color: BizDesignTokens.warningAmber
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(
                          BizDesignTokens.radiusSm,
                        ),
                      ),
                      child: const Text(
                        'تنبيه هام: سيقوم النظام أولاً بفحص سلامة الملف، ثم إنشاء نسخة أمان احتياطية تلقائية للبيانات الحالية، ثم استبدال البيانات داخل معاملة ذرية محمية.',
                        style: TextStyle(fontSize: 12.5),
                      ),
                    ),
                    if (backup.isEncrypted) ...[
                      const SizedBox(height: BizDesignTokens.spaceMd),
                      TextField(
                        controller: decryptPassController,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'كلمة مرور فك التشفير (AES-256-GCM)',
                          hintText: 'أدخل كلمة المرور التي شُفرت بها النسخة',
                        ),
                      ),
                    ],
                    const SizedBox(height: BizDesignTokens.spaceMd),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: explicitChecked,
                      onChanged: (v) =>
                          setModalState(() => explicitChecked = v ?? false),
                      title: const Text(
                        'أقر وأوافق على استبدال البيانات النشطة بهذه النسخة الاحتياطية بعد إنشاء نسخة الأمان التلقائية.',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                    const SizedBox(height: BizDesignTokens.spaceSm),
                    TextField(
                      controller: confirmTextController,
                      onChanged: (_) => setModalState(() {}),
                      decoration: const InputDecoration(
                        labelText:
                            'اكتب عبارة التأكيد: تأكيد الاستعادة أو RESTORE-CONFIRM',
                      ),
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
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: BizDesignTokens.dangerCrimson,
                ),
                onPressed: !explicitChecked
                    ? null
                    : () async {
                        final phrase = confirmTextController.text.trim();
                        final pass = decryptPassController.text.trim();
                        Navigator.of(ctx).pop();
                        await ref
                            .read(backupControllerProvider.notifier)
                            .restoreFromBackup(
                              backupFilePath: backup.localFilePath,
                              decryptionPassphrase: pass.isEmpty ? null : pass,
                              explicitDestructiveConfirmation: explicitChecked,
                              confirmationPhrase: phrase,
                            );
                      },
                icon: const Icon(Icons.restore_rounded, size: 18),
                label: const Text('تنفيذ الاستعادة المحمية'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _confirmAndWipeToCleanStart(BuildContext context) async {
    bool confirmedCheck = false;
    bool isRunning = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Row(
            children: [
              Icon(
                Icons.cleaning_services_rounded,
                color: BizDesignTokens.dangerCrimson,
              ),
              SizedBox(width: BizDesignTokens.spaceSm),
              Expanded(
                child: Text('مسح كافة البيانات المحفوظة (بدء نسخة نظيفة)'),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'سيتم حذف جميع الشركات، الفروع، المستودعات، الأصناف، الأرصدة، الفواتير، العملاء، والموظفين من قاعدة البيانات المحلية نهائياً لبدء تشغيل نسخة نظيفة تماماً بدون أي بيانات تجريبية أو محفوظة.',
                  style: TextStyle(fontSize: 13.5),
                ),
                const SizedBox(height: BizDesignTokens.spaceMd),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: confirmedCheck,
                  onChanged: isRunning
                      ? null
                      : (v) =>
                          setModalState(() => confirmedCheck = v ?? false),
                  title: const Text(
                    'أؤكد رغبتي في مسح كافة البيانات المحفوظة والبدء من شاشة إعداد الشركة النظيفة.',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: isRunning ? null : () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: BizDesignTokens.dangerCrimson,
              ),
              onPressed: (!confirmedCheck || isRunning)
                  ? null
                  : () async {
                      setModalState(() => isRunning = true);
                      await ref
                          .read(appDatabaseProvider)
                          .wipeAllSavedDataToCleanStart();
                      ref.read(authControllerProvider.notifier).logout();
                      ref.invalidate(settingsControllerProvider);
                      ref.invalidate(companiesListProvider);
                      ref.invalidate(companyControllerProvider);
                      ref.invalidate(catalogControllerProvider);
                      ref.invalidate(inventoryControllerProvider);
                      ref.invalidate(posControllerProvider);
                      ref.invalidate(employeesControllerProvider);
                      if (ctx.mounted) {
                        Navigator.of(ctx).pop();
                      }
                      if (context.mounted) {
                        context.go(RouteNames.companySetup);
                      }
                    },
              icon: const Icon(Icons.delete_forever_rounded, size: 18),
              label: Text(
                isRunning ? 'جاري المسح...' : 'مسح نهائي وبدء نسخة نظيفة',
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = BizStrings.of(context);
    final settingsAsync = ref.watch(settingsControllerProvider);
    final companyAsync = ref.watch(companyControllerProvider);
    final backupAsync = ref.watch(backupControllerProvider);
    final syncAsync = ref.watch(syncControllerProvider);
    final activeCompany = companyAsync.valueOrNull?.activeCompany;
    final activeBranches = companyAsync.valueOrNull?.branches ?? const [];

    return settingsAsync.when(
      loading: () => const BizLoadingView(),
      error: (err, _) => BizErrorView(
        title: strings.navSettings,
        message: err.toString(),
      ),
      data: (settings) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RawajAppBar(
                    title: 'الإعدادات العامة والتهيئة والنسخ الاحتياطي',
                    icon: Icons.settings_rounded,
                    module: RawajModule.settings,
                    onHomeTap: () => context.go(RouteNames.dashboard),
                    onRefreshWithOutcome: () => ref
                        .read(refreshConnectivityHelperProvider)
                        .runCheckedRefresh(
                          localReload: () async {
                            ref.invalidate(settingsControllerProvider);
                            ref.invalidate(companyControllerProvider);
                            ref.invalidate(backupControllerProvider);
                            ref.invalidate(syncControllerProvider);
                            await ref.read(settingsControllerProvider.future);
                          },
                        ),
                    actions: [
                      BizButton(
                        label: 'فتح شاشة النسخ الاحتياطي والمزامنة',
                        icon: Icons.cloud_sync_rounded,
                        onPressed: () => context.go(RouteNames.backupAndSync),
                      ),
                    ],
                  ),
                  const SizedBox(height: BizDesignTokens.spaceLg),

                  // 0. Company, Branch, Currency & Receipt/Printer Settings Card
                  RawajGlassCard(
                    module: RawajModule.settings,
                    padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'بيانات الشركة والفرع والعملة والفاتورة',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              TextButton.icon(
                                onPressed: () =>
                                    context.go(RouteNames.branches),
                                icon: const Icon(
                                  Icons.apartment_rounded,
                                  size: 16,
                                ),
                                label: const Text('إدارة الشركات والفروع'),
                              ),
                            ],
                          ),
                          const SizedBox(height: BizDesignTokens.spaceSm),
                          Wrap(
                            spacing: BizDesignTokens.spaceLg,
                            runSpacing: BizDesignTokens.spaceSm,
                            children: [
                              Chip(
                                avatar: const Icon(
                                  Icons.business_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  'الشركة النشطة: ${activeCompany?.nameAr ?? 'RAWAJ Enterprise Group'}',
                                ),
                              ),
                              Chip(
                                avatar: const Icon(
                                  Icons.store_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  'الفروع المسجلة: ${activeBranches.length}',
                                ),
                              ),
                              Chip(
                                avatar: const Icon(
                                  Icons.payments_outlined,
                                  size: 16,
                                ),
                                label: Text(
                                  'العملة والتنسيق: ${activeCompany?.baseCurrency ?? 'SAR'} (دقة قرش/هللة Minor Units)',
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: BizDesignTokens.spaceXl),
                          Wrap(
                            spacing: BizDesignTokens.spaceMd,
                            runSpacing: BizDesignTokens.spaceSm,
                            children: [
                              BizButton(
                                label: 'إعدادات الميزان الإلكتروني (Electronic Scale)',
                                icon: Icons.scale_rounded,
                                onPressed: () =>
                                    context.go(RouteNames.electronicScale),
                              ),
                              BizButton(
                                label:
                                    'مسح كافة البيانات المحفوظة (بدء نسخة نظيفة)',
                                icon: Icons.cleaning_services_rounded,
                                variant: BizButtonVariant.danger,
                                onPressed: () =>
                                    _confirmAndWipeToCleanStart(context),
                              ),
                            ],
                          ),
                          const Divider(height: BizDesignTokens.spaceXl),
                          Text(
                            'إعدادات الفاتورة والطباعة الحرارية (Receipt & Printer)',
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _autoPrintReceiptOnCheckout,
                            onChanged: (v) => setState(
                              () => _autoPrintReceiptOnCheckout = v,
                            ),
                            title: const Text(
                              'طباعة إيصال نقطة البيع تلقائياً فور إتمام الفاتورة',
                            ),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _showTaxBreakdownOnReceipt,
                            onChanged: (v) => setState(
                              () => _showTaxBreakdownOnReceipt = v,
                            ),
                            title: const Text(
                              'إظهار تفصيل الضريبة والحد الائتماني المتبقي على إيصال العميل',
                            ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('مقاس ورق الطابعة الحرارية:'),
                              DropdownButton<String>(
                                value: _thermalPaperSize,
                                items: const [
                                  DropdownMenuItem(
                                    value: '80mm',
                                    child: Text('80mm قياسي'),
                                  ),
                                  DropdownMenuItem(
                                    value: '58mm',
                                    child: Text('58mm مدمج'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'A4',
                                    child: Text('A4 فاتورة ضريبية'),
                                  ),
                                ],
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() => _thermalPaperSize = v);
                                  }
                                },
                              ),
                            ],
                          ),
                          const Divider(height: BizDesignTokens.spaceXl),
                          const ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.info_outline_rounded),
                            title: Text(
                              'معلومات التطبيق: RAWAJ — كل أعمالك في مكان واحد',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              'الإصدار 2.6.0 • قاعدة بيانات Drift / SQLite Unified Schema v12 • متوافق مع Windows Desktop & Android',
                            ),
                          ),
                        ],
                      ),
                  ),
                  const SizedBox(height: BizDesignTokens.spaceLg),

                  // 1. Language & Theme Card
                  RawajGlassCard(
                    module: RawajModule.settings,
                    padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.languageSectionTitle,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),

                          const SizedBox(height: BizDesignTokens.spaceSm),
                          ListTile(
                            leading: Icon(
                              settings.languageCode == 'ar'
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_off_rounded,
                            ),
                            selected: settings.languageCode == 'ar',
                            title: Text(strings.arabicRtlLabel),
                            onTap: () => ref
                                .read(settingsControllerProvider.notifier)
                                .updateLanguage('ar'),
                          ),
                          ListTile(
                            leading: Icon(
                              settings.languageCode == 'en'
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_off_rounded,
                            ),
                            selected: settings.languageCode == 'en',
                            title: Text(strings.englishLtrLabel),
                            onTap: () => ref
                                .read(settingsControllerProvider.notifier)
                                .updateLanguage('en'),
                          ),
                          const Divider(height: BizDesignTokens.spaceXl),
                          Text(
                            strings.themeSectionTitle,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: BizDesignTokens.spaceSm),
                          ListTile(
                            leading: Icon(
                              settings.themeMode == ThemeMode.light
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_off_rounded,
                            ),
                            selected: settings.themeMode == ThemeMode.light,
                            title: Text(strings.lightModeLabel),
                            onTap: () => ref
                                .read(settingsControllerProvider.notifier)
                                .updateThemeMode(ThemeMode.light),
                          ),
                          ListTile(
                            leading: Icon(
                              settings.themeMode == ThemeMode.dark
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_off_rounded,
                            ),
                            selected: settings.themeMode == ThemeMode.dark,
                            title: Text(strings.darkModeLabel),
                            onTap: () => ref
                                .read(settingsControllerProvider.notifier)
                                .updateThemeMode(ThemeMode.dark),
                          ),
                          ListTile(
                            leading: Icon(
                              settings.themeMode == ThemeMode.system
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_off_rounded,
                            ),
                            selected: settings.themeMode == ThemeMode.system,
                            title: Text(strings.systemModeLabel),
                            onTap: () => ref
                                .read(settingsControllerProvider.notifier)
                                .updateThemeMode(ThemeMode.system),
                          ),
                        ],
                      ),
                  ),
                  const SizedBox(height: BizDesignTokens.spaceLg),

                  // 2. Sprint 9 Backup, Restore & Google Drive Section
                  backupAsync.when(
                    loading: () => const BizLoadingView(
                      message: 'جاري تحميل وحدة النسخ الاحتياطي والاستعادة...',
                    ),
                    error: (e, _) => BizErrorView(
                      title: 'تعذر تحميل وحدة النسخ الاحتياطي',
                      message: e.toString(),
                    ),
                    data: (backupState) =>
                        _buildBackupAndRestoreSection(context, backupState),
                  ),
                  const SizedBox(height: BizDesignTokens.spaceLg),

                  // 3. Sprint 10 Multi-Branch Synchronization & Central Backend Section
                  syncAsync.when(
                    loading: () => const BizLoadingView(
                      message: 'جاري تحميل وحدة المزامنة متعددة الفروع...',
                    ),
                    error: (e, _) => BizErrorView(
                      title: 'تعذر تحميل وحدة المزامنة المركزية',
                      message: e.toString(),
                    ),
                    data: (syncState) =>
                        _buildMultiBranchSyncSection(context, syncState),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBackupAndRestoreSection(
    BuildContext context,
    BackupAndRestoreState backupState,
  ) {
    final controller = ref.read(backupControllerProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (backupState.activeProgress != null) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    backupState.activeProgress!.stageDescriptionAr,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: BizDesignTokens.spaceSm),
                  LinearProgressIndicator(
                    value: backupState.activeProgress!.fraction,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: BizDesignTokens.spaceMd),
        ],

        if (backupState.errorMessage != null) ...[
          Container(
            padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
            decoration: BoxDecoration(
              color: BizDesignTokens.dangerCrimson.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(BizDesignTokens.radiusMd),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline,
                  color: BizDesignTokens.dangerCrimson,
                ),
                const SizedBox(width: BizDesignTokens.spaceSm),
                Expanded(
                  child: Text(
                    backupState.errorMessage!,
                    style: const TextStyle(
                      color: BizDesignTokens.dangerCrimson,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: BizDesignTokens.spaceMd),
        ],

        if (backupState.successMessage != null) ...[
          Container(
            padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
            decoration: BoxDecoration(
              color: BizDesignTokens.successGreen.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(BizDesignTokens.radiusMd),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.check_circle_outline,
                  color: BizDesignTokens.successGreen,
                ),
                const SizedBox(width: BizDesignTokens.spaceSm),
                Expanded(
                  child: Text(
                    backupState.successMessage!,
                    style: const TextStyle(
                      color: BizDesignTokens.successGreen,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: BizDesignTokens.spaceMd),
        ],

        // Create Backup Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.backup_rounded,
                      color: BizDesignTokens.primaryAccent,
                    ),
                    const SizedBox(width: BizDesignTokens.spaceSm),
                    Expanded(
                      child: Text(
                        'إنشاء نسخة احتياطية متسقة لقاعدة البيانات (SQLite VACUUM INTO)',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: BizDesignTokens.spaceXs),
                Text(
                  backupState.recoveryDocumentation.consistentSqliteBackupRuleAr,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const Divider(height: BizDesignTokens.spaceLg),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _encryptNewBackup,
                  onChanged: (v) => setState(() => _encryptNewBackup = v),
                  title: const Text(
                    'تشفير النسخة الاحتياطية بخوارزمية AES-256-GCM (موصى به)',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'لا يتم تخزين كلمة المرور أو مفتاح التشفير داخل الملف أو رفعه سحابياً.',
                  ),
                ),
                if (_encryptNewBackup) ...[
                  const SizedBox(height: BizDesignTokens.spaceSm),
                  TextField(
                    controller: _passphraseController,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText:
                          'كلمة مرور التشفير (8 خانات على الأقل - احتفظ بها في مكان آمن)',
                    ),
                  ),
                ],
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _uploadToDriveOnBackup,
                  onChanged: (v) => setState(() => _uploadToDriveOnBackup = v),
                  title: const Text(
                    'رفع نسخة احتياطية خارجية إلى Google Drive والتحقق من اكتمالها (اختياري)',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    backupState.isGoogleDriveConnected
                        ? 'حالة Google Drive: متصل جاهز للرفع'
                        : 'حالة Google Drive: غير متصل (النسخ المحلي يعمل دون الحاجة لأي اتصال سحابي)',
                  ),
                ),
                const SizedBox(height: BizDesignTokens.spaceSm),
                TextField(
                  controller: _backupNotesController,
                  decoration: const InputDecoration(
                    labelText: 'ملاحظات النسخة الاحتياطية (اختياري)',
                  ),
                ),
                const SizedBox(height: BizDesignTokens.spaceMd),
                BizButton(
                  label: backupState.isBusy
                      ? 'جاري التنفيذ...'
                      : 'إنشاء نسخة احتياطية الآن والتحقق من سلامتها',
                  icon: Icons.shield_rounded,
                  onPressed: backupState.isBusy
                      ? null
                      : () => controller.createBackup(
                            encryptionPassphrase: _encryptNewBackup
                                ? _passphraseController.text
                                : null,
                            uploadToGoogleDrive: _uploadToDriveOnBackup,
                            notes: _backupNotesController.text.trim().isEmpty
                                ? null
                                : _backupNotesController.text.trim(),
                          ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: BizDesignTokens.spaceLg),

        // Optional Google Drive Configuration & Retention Policy Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'الربط الاختياري مع Google Drive وسياسة الاحتفاظ بالنسخ القديمة',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: BizDesignTokens.spaceXs),
                Text(
                  backupState.recoveryDocumentation.googleDriveUsageBoundaryRuleAr,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const Divider(height: BizDesignTokens.spaceLg),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _oauthTokenController,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText:
                              'رمز مصادقة Google Drive OAuth2 Bearer Token (لا تُدخل كلمة مرور حساب جوجل أبداً)',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: BizDesignTokens.spaceSm),
                    FilledButton.tonal(
                      onPressed: () {
                        controller.configureGoogleDriveOAuthToken(
                          accessToken: _oauthTokenController.text,
                        );
                        _oauthTokenController.clear();
                      },
                      child: const Text('تفعيل الرمز'),
                    ),
                    if (backupState.isGoogleDriveConnected) ...[
                      const SizedBox(width: BizDesignTokens.spaceXs),
                      TextButton(
                        onPressed: controller.disconnectGoogleDrive,
                        child: const Text('فصل الحساب'),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: BizDesignTokens.spaceMd),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'الحد الأقصى لعدد النسخ الاحتياطية المحلية المحتفظ بها (Retention Policy):',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    DropdownButton<int>(
                      value:
                          backupState.retentionPolicy.maxRetainedLocalBackups,
                      items: const [3, 5, 10, 20, 30, 50]
                          .map(
                            (count) => DropdownMenuItem<int>(
                              value: count,
                              child: Text('$count نسخ احتياطية'),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          controller.updateRetentionMaxCount(val);
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: BizDesignTokens.spaceLg),

        // Backup History & Restore Table Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'سجل النسخ الاحتياطية والاستعادة الآمنة (${backupState.backupHistory.length})',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: BizDesignTokens.spaceSm),
                backupState.backupHistory.isEmpty
                    ? const Text('لا توجد نسخ احتياطية مسجلة حتى الآن.')
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columns: const [
                            DataColumn(label: Text('رقم النسخة')),
                            DataColumn(label: Text('الملف')),
                            DataColumn(label: Text('التشفير')),
                            DataColumn(label: Text('الحجم')),
                            DataColumn(label: Text('الحالة')),
                            DataColumn(label: Text('التاريخ')),
                            DataColumn(label: Text('الإجراءات')),
                          ],
                          rows: backupState.backupHistory
                              .map(
                                (b) => DataRow(
                                  cells: [
                                    DataCell(
                                      Text(
                                        b.isPreRestoreSafetyBackup
                                            ? '${b.backupNumber} (نسخة أمان)'
                                            : b.backupNumber,
                                      ),
                                    ),
                                    DataCell(Text(b.fileName)),
                                    DataCell(
                                      Text(
                                        b.isEncrypted
                                            ? 'مشفر AES-256-GCM'
                                            : 'غير مشفر',
                                      ),
                                    ),
                                    DataCell(
                                      Text(_formatBytes(b.fileSizeBytes)),
                                    ),
                                    DataCell(Text(b.status.code)),
                                    DataCell(
                                      Text(
                                        _formatDateTime(b.createdAtEpochMs),
                                      ),
                                    ),
                                    DataCell(
                                      b.status ==
                                              BackupStatus.prunedByRetention
                                          ? const Text('تم حذفها بسياسة الاحتفاظ')
                                          : Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                TextButton.icon(
                                                  onPressed: backupState.isBusy
                                                      ? null
                                                      : () => controller
                                                          .validateBackup(
                                                            backupFilePath: b
                                                                .localFilePath,
                                                          ),
                                                  icon: const Icon(
                                                    Icons.verified_outlined,
                                                    size: 16,
                                                  ),
                                                  label: const Text(
                                                    'فحص السلامة',
                                                  ),
                                                ),
                                                TextButton.icon(
                                                  onPressed: backupState.isBusy
                                                      ? null
                                                      : () =>
                                                          _showRestoreConfirmationDialog(
                                                            context,
                                                            b,
                                                          ),
                                                  icon: const Icon(
                                                    Icons.restore_rounded,
                                                    size: 16,
                                                    color: BizDesignTokens
                                                        .dangerCrimson,
                                                  ),
                                                  label: const Text(
                                                    'استعادة',
                                                    style: TextStyle(
                                                      color: BizDesignTokens
                                                          .dangerCrimson,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                    ),
                                  ],
                                ),
                              )
                              .toList(),
                        ),
                      ),
              ],
            ),
          ),
        ),
        const SizedBox(height: BizDesignTokens.spaceLg),

        // Disaster Recovery Documentation Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.menu_book_rounded,
                      color: BizDesignTokens.primaryAccent,
                    ),
                    const SizedBox(width: BizDesignTokens.spaceSm),
                    Expanded(
                      child: Text(
                        backupState.recoveryDocumentation.titleAr,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: BizDesignTokens.spaceSm),
                Text(
                  '• ${backupState.recoveryDocumentation.encryptionAndKeySeparationRuleAr}',
                ),
                const SizedBox(height: BizDesignTokens.spaceSm),
                const Text(
                  'خطوات التعافي في حال تعثر أو انقطاع عملية الاستعادة:',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                ...backupState
                    .recoveryDocumentation.failedRestoreRecoveryStepsAr
                    .map(
                      (step) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(step),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMultiBranchSyncSection(
    BuildContext context,
    MultiBranchSyncState syncState,
  ) {
    final diag = syncState.diagnostics;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (syncState.errorMessage != null) ...[
          Container(
            padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
            decoration: BoxDecoration(
              color: BizDesignTokens.dangerCrimson.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(BizDesignTokens.radiusMd),
              border: Border.all(
                color: BizDesignTokens.dangerCrimson.withValues(alpha: 0.4),
              ),
            ),
            child: Text(
              syncState.errorMessage!,
              style: const TextStyle(
                color: BizDesignTokens.dangerCrimson,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: BizDesignTokens.spaceMd),
        ],
        if (syncState.successMessage != null) ...[
          Container(
            padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
            decoration: BoxDecoration(
              color: BizDesignTokens.successEmerald.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(BizDesignTokens.radiusMd),
              border: Border.all(
                color: BizDesignTokens.successEmerald.withValues(alpha: 0.4),
              ),
            ),
            child: Text(
              syncState.successMessage!,
              style: const TextStyle(
                color: BizDesignTokens.successEmerald,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: BizDesignTokens.spaceMd),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.sync_rounded,
                      color: BizDesignTokens.primaryAccent,
                    ),
                    const SizedBox(width: BizDesignTokens.spaceSm),
                    Expanded(
                      child: Text(
                        'المزامنة متعددة الفروع والخادم المركزي (Multi-Branch Sync & Outbox)',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    BizButton(
                      label: 'مزامنة الآن (Push & Pull)',
                      icon: Icons.cloud_sync_rounded,
                      isLoading: syncState.isSyncing,
                      onPressed: () {
                        ref
                            .read(syncControllerProvider.notifier)
                            .enqueueLocalChangesAndSyncNow();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: BizDesignTokens.spaceMd),
                Wrap(
                  spacing: BizDesignTokens.spaceMd,
                  runSpacing: BizDesignTokens.spaceSm,
                  children: [
                    Chip(
                      label: Text(
                        'بانتظار الإرسال: ${diag.pendingOutboxCount}',
                      ),
                    ),
                    Chip(
                      label: Text(
                        'مجدولة لإعادة المحاولة: ${diag.retryScheduledCount}',
                      ),
                    ),
                    Chip(
                      label: Text(
                        'تمت مزامنتها (ACKED): ${diag.ackedOutboxCount}',
                      ),
                    ),
                    Chip(
                      label: Text(
                        'تعارضات مفتوحة: ${diag.openConflictsCount}',
                      ),
                    ),
                    Chip(
                      label: Text(
                        'العلامة المائية للخادم: #${diag.lastPullSequenceWatermark}',
                      ),
                    ),
                  ],
                ),
                const Divider(height: BizDesignTokens.spaceXl),
                const Text(
                  'تسجيل جهاز نقطة بيع / مستودع وربطه بالخادم المركزي (HTTPS):',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: BizDesignTokens.spaceSm),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _deviceIdController,
                        decoration: const InputDecoration(
                          labelText: 'معرّف الجهاز الفريد (source_device_id)',
                        ),
                      ),
                    ),
                    const SizedBox(width: BizDesignTokens.spaceMd),
                    Expanded(
                      child: TextField(
                        controller: _deviceNameController,
                        decoration: const InputDecoration(
                          labelText: 'اسم الجهاز / الكاشير',
                        ),
                      ),
                    ),
                    const SizedBox(width: BizDesignTokens.spaceMd),
                    Expanded(
                      child: TextField(
                        controller: _serverUrlController,
                        decoration: const InputDecoration(
                          labelText: 'عنوان الخادم المركزي (HTTPS)',
                        ),
                      ),
                    ),
                    const SizedBox(width: BizDesignTokens.spaceMd),
                    BizButton(
                      label: 'تسجيل الجهاز',
                      icon: Icons.devices_rounded,
                      isLoading: syncState.isSyncing,
                      onPressed: () {
                        ref
                            .read(syncControllerProvider.notifier)
                            .registerCurrentDevice(
                              deviceId: _deviceIdController.text,
                              deviceName: _deviceNameController.text,
                              platform: 'WINDOWS',
                              serverBaseUrl: _serverUrlController.text,
                            );
                      },
                    ),
                  ],
                ),
                if (diag.openConflicts.isNotEmpty) ...[
                  const Divider(height: BizDesignTokens.spaceXl),
                  const Text(
                    'التعارضات المكتشفة التي تتطلب قراراً إدارياً:',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: BizDesignTokens.dangerCrimson,
                    ),
                  ),
                  const SizedBox(height: BizDesignTokens.spaceSm),
                  ...diag.openConflicts.map(
                    (c) => Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(
                          '${c.conflictCode} — السجل: ${c.entityType} (${c.entityId})',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          'نسخة العميل الأساسية: v${c.baseSyncVersion} | نسخة الخادم: v${c.serverSyncVersion}',
                        ),
                        trailing: Wrap(
                          spacing: 8,
                          children: [
                            TextButton(
                              onPressed: syncState.isSyncing
                                  ? null
                                  : () => ref
                                      .read(syncControllerProvider.notifier)
                                      .resolveSyncConflict(
                                        conflictId: c.id,
                                        strategy: SyncConflictResolutionStrategy
                                            .acceptServer,
                                        notes: 'اعتماد نسخة الخادم المركزي',
                                      ),
                              child: const Text('قبول الخادم'),
                            ),
                            if (c.conflictCode !=
                                'IMMUTABLE_COMPLETED_SALE_CONFLICT')
                              FilledButton(
                                onPressed: syncState.isSyncing
                                    ? null
                                    : () => ref
                                        .read(syncControllerProvider.notifier)
                                        .resolveSyncConflict(
                                          conflictId: c.id,
                                          strategy:
                                              SyncConflictResolutionStrategy
                                                  .applyClientOverride,
                                          notes: 'اعتماد تعديل الفرع المحلي',
                                        ),
                                child: const Text('اعتماد تعديل الفرع'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
