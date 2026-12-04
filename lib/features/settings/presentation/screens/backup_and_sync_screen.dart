import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/services/refresh_connectivity_helper.dart';
import 'package:bizflow/core/theme/design_tokens.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_button.dart';
import 'package:bizflow/core/widgets/biz_state_views.dart';
import 'package:bizflow/features/backup_and_restore/domain/entities/backup_entities.dart';
import 'package:bizflow/features/backup_and_restore/presentation/controllers/backup_controller.dart';
import 'package:bizflow/features/sync_and_backend/domain/entities/sync_entities.dart';
import 'package:bizflow/features/sync_and_backend/presentation/controllers/sync_controller.dart';

/// Screen #16: Backup & Sync — النسخ الاحتياطي والمزامنة
/// Provides:
/// - Local consistent SQLite backup (`VACUUM INTO`)
/// - Restore previous backup with automatic safety backup
/// - AES-256-GCM backup encryption
/// - Local save or Google Drive upload
/// - Multi-branch sync status, pending outbox operations, errors & conflict resolution
class BackupAndSyncScreen extends ConsumerStatefulWidget {
  const BackupAndSyncScreen({super.key});

  @override
  ConsumerState<BackupAndSyncScreen> createState() =>
      _BackupAndSyncScreenState();
}

class _BackupAndSyncScreenState extends ConsumerState<BackupAndSyncScreen> {
  int _selectedTab = 0; // 0 = Backup & Restore, 1 = Multi-Branch Sync
  bool _encryptNewBackup = false;
  bool _uploadToDriveOnBackup = false;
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

  @override
  Widget build(BuildContext context) {
    final backupAsync = ref.watch(backupControllerProvider);
    final syncAsync = ref.watch(syncControllerProvider);

    return RawajBackground(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(RawajSpacing.lg),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RawajAppBar(
                  title: 'النسخ الاحتياطي والمزامنة (Backup & Sync)',
                  icon: Icons.cloud_sync_rounded,
                  module: RawajModule.settings,
                  onHomeTap: () => context.go(RouteNames.dashboard),
                  onRefreshWithOutcome: () => ref
                      .read(refreshConnectivityHelperProvider)
                      .runCheckedRefresh(
                        localReload: () async {
                          ref.invalidate(backupControllerProvider);
                          ref.invalidate(syncControllerProvider);
                          await ref.read(backupControllerProvider.future);
                        },
                      ),
                  actions: [
                    RawajCategoryPill(
                      label: 'النسخ الاحتياطي والاستعادة',
                      icon: Icons.backup_rounded,
                      isSelected: _selectedTab == 0,
                      onTap: () => setState(() => _selectedTab = 0),
                    ),
                    const SizedBox(width: RawajSpacing.xs),
                    RawajCategoryPill(
                      label: 'المزامنة متعددة الفروع (Outbox)',
                      icon: Icons.sync_rounded,
                      isSelected: _selectedTab == 1,
                      onTap: () => setState(() => _selectedTab = 1),
                    ),
                  ],
                ),
                const SizedBox(height: RawajSpacing.lg),
                if (_selectedTab == 0)
                  backupAsync.when(
                    loading: () => const BizLoadingView(
                      message: 'جاري تحميل وحدة النسخ الاحتياطي والاستعادة...',
                    ),
                    error: (e, _) => BizErrorView(
                      title: 'تعذر تحميل وحدة النسخ الاحتياطي',
                      message: e.toString(),
                    ),
                    data: (backupState) =>
                        _buildBackupTab(context, backupState),
                  )
                else
                  syncAsync.when(
                    loading: () => const BizLoadingView(
                      message: 'جاري تحميل وحدة المزامنة متعددة الفروع...',
                    ),
                    error: (e, _) => BizErrorView(
                      title: 'تعذر تحميل وحدة المزامنة المركزية',
                      message: e.toString(),
                    ),
                    data: (syncState) => _buildSyncTab(context, syncState),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBackupTab(
    BuildContext context,
    BackupAndRestoreState backupState,
  ) {
    final controller = ref.read(backupControllerProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (backupState.activeProgress != null) ...[
          RawajGlassCard(
            module: RawajModule.settings,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  backupState.activeProgress!.stageDescriptionAr,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: RawajSpacing.sm),
                LinearProgressIndicator(
                  value: backupState.activeProgress!.fraction,
                ),
              ],
            ),
          ),
          const SizedBox(height: RawajSpacing.md),
        ],
        if (backupState.errorMessage != null) ...[
          RawajGlassCard(
            tintColor: RawajColors.danger.withValues(alpha: 0.12),
            child: Text(
              backupState.errorMessage!,
              style: const TextStyle(
                color: RawajColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: RawajSpacing.md),
        ],
        if (backupState.successMessage != null) ...[
          RawajGlassCard(
            tintColor: RawajColors.success.withValues(alpha: 0.12),
            child: Text(
              backupState.successMessage!,
              style: const TextStyle(
                color: RawajColors.success,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: RawajSpacing.md),
        ],
        RawajGlassCard(
          module: RawajModule.settings,
          padding: const EdgeInsets.all(RawajSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.shield_rounded, color: RawajColors.blue),
                  const SizedBox(width: RawajSpacing.sm),
                  Expanded(
                    child: Text(
                      'إنشاء نسخة احتياطية محلية أو سحابية مشفرة (AES-256-GCM)',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: RawajSpacing.xs),
              Text(
                backupState.recoveryDocumentation.consistentSqliteBackupRuleAr,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const Divider(height: RawajSpacing.lg),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _encryptNewBackup,
                onChanged: (v) => setState(() => _encryptNewBackup = v),
                title: const Text(
                  'تشفير النسخة الاحتياطية بخوارزمية AES-256-GCM',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              if (_encryptNewBackup) ...[
                const SizedBox(height: RawajSpacing.sm),
                TextField(
                  controller: _passphraseController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'كلمة مرور التشفير (8 خانات على الأقل)',
                  ),
                ),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _uploadToDriveOnBackup,
                onChanged: (v) => setState(() => _uploadToDriveOnBackup = v),
                title: const Text(
                  'رفع النسخة الاحتياطية إلى Google Drive بعد الحفظ المحلي',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  backupState.isGoogleDriveConnected
                      ? 'حالة Google Drive: متصل'
                      : 'حالة Google Drive: غير متصل (النسخ المحلي متاح دائماً)',
                ),
              ),
              const SizedBox(height: RawajSpacing.sm),
              TextField(
                controller: _backupNotesController,
                decoration: const InputDecoration(
                  labelText: 'ملاحظات النسخة الاحتياطية (اختياري)',
                ),
              ),
              const SizedBox(height: RawajSpacing.md),
              RawajPrimaryButton(
                label: backupState.isBusy
                    ? 'جاري التنفيذ...'
                    : 'إنشاء نسخة احتياطية الآن',
                icon: Icons.backup_rounded,
                isLoading: backupState.isBusy,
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
        const SizedBox(height: RawajSpacing.lg),
        RawajGlassCard(
          module: RawajModule.settings,
          padding: const EdgeInsets.all(RawajSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'إعدادات Google Drive وسياسة الاحتفاظ بالنسخ (${backupState.retentionPolicy.maxRetainedLocalBackups} نسخ)',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: RawajSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _oauthTokenController,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'رمز مصادقة Google Drive OAuth2 Bearer Token',
                      ),
                    ),
                  ),
                  const SizedBox(width: RawajSpacing.sm),
                  RawajSecondaryButton(
                    label: 'تفعيل الرمز',
                    icon: Icons.vpn_key_rounded,
                    onPressed: () {
                      controller.configureGoogleDriveOAuthToken(
                        accessToken: _oauthTokenController.text,
                      );
                      _oauthTokenController.clear();
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: RawajSpacing.lg),
        RawajGlassCard(
          module: RawajModule.settings,
          padding: const EdgeInsets.all(RawajSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'سجل النسخ الاحتياطية والاستعادة (${backupState.backupHistory.length})',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: RawajSpacing.sm),
              if (backupState.backupHistory.isEmpty)
                const Text('لا توجد نسخ احتياطية مسجلة حتى الآن.')
              else
                RawajDataTable(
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
                            DataCell(Text(b.backupNumber)),
                            DataCell(Text(b.fileName)),
                            DataCell(
                              Text(
                                b.isEncrypted ? 'AES-256-GCM' : 'غير مشفر',
                              ),
                            ),
                            DataCell(Text(_formatBytes(b.fileSizeBytes))),
                            DataCell(Text(b.status.code)),
                            DataCell(Text(_formatDateTime(b.createdAtEpochMs))),
                            DataCell(
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  TextButton(
                                    onPressed: backupState.isBusy
                                        ? null
                                        : () => controller.validateBackup(
                                              backupFilePath: b.localFilePath,
                                            ),
                                    child: const Text('فحص'),
                                  ),
                                  TextButton(
                                    onPressed: backupState.isBusy
                                        ? null
                                        : () => _showRestoreConfirmationDialog(
                                              context,
                                              b,
                                            ),
                                    child: const Text(
                                      'استعادة',
                                      style: TextStyle(
                                        color: RawajColors.danger,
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
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSyncTab(
    BuildContext context,
    MultiBranchSyncState syncState,
  ) {
    final diag = syncState.diagnostics;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RawajGlassCard(
          module: RawajModule.settings,
          padding: const EdgeInsets.all(RawajSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.sync_rounded, color: RawajColors.blue),
                  const SizedBox(width: RawajSpacing.sm),
                  Expanded(
                    child: Text(
                      'حالة المزامنة والعمليات المعلقة بين الفروع (Multi-Branch Sync)',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ),
                  RawajPrimaryButton(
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
              const SizedBox(height: RawajSpacing.md),
              Wrap(
                spacing: RawajSpacing.md,
                runSpacing: RawajSpacing.sm,
                children: [
                  Chip(
                    label: Text('عمليات معلقة: ${diag.pendingOutboxCount}'),
                  ),
                  Chip(
                    label: Text('إعادة محاولة: ${diag.retryScheduledCount}'),
                  ),
                  Chip(
                    label: Text('تمت مزامنتها: ${diag.ackedOutboxCount}'),
                  ),
                  Chip(
                    label: Text('تعارضات مفتوحة: ${diag.openConflictsCount}'),
                  ),
                  Chip(
                    label: Text(
                      'العلامة المائية: #${diag.lastPullSequenceWatermark}',
                    ),
                  ),
                ],
              ),
              const Divider(height: RawajSpacing.xl),
              const Text(
                'ربط جهاز نقطة البيع / الفرع بالخادم المركزي (HTTPS):',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: RawajSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _deviceIdController,
                      decoration: const InputDecoration(
                        labelText: 'معرّف الجهاز (source_device_id)',
                      ),
                    ),
                  ),
                  const SizedBox(width: RawajSpacing.sm),
                  Expanded(
                    child: TextField(
                      controller: _deviceNameController,
                      decoration: const InputDecoration(
                        labelText: 'اسم الجهاز / الفرع',
                      ),
                    ),
                  ),
                  const SizedBox(width: RawajSpacing.sm),
                  Expanded(
                    child: TextField(
                      controller: _serverUrlController,
                      decoration: const InputDecoration(
                        labelText: 'عنوان الخادم (HTTPS)',
                      ),
                    ),
                  ),
                  const SizedBox(width: RawajSpacing.sm),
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
                const Divider(height: RawajSpacing.xl),
                const Text(
                  'الأخطاء والتعارضات التي تتطلب معالجة إدارية:',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: RawajColors.danger,
                  ),
                ),
                const SizedBox(height: RawajSpacing.sm),
                ...diag.openConflicts.map(
                  (c) => ListTile(
                    title: Text(
                      '${c.conflictCode} — ${c.entityType} (${c.entityId})',
                    ),
                    subtitle: Text(
                      'نسخة العميل الأساسية: v${c.baseSyncVersion} | نسخة الخادم: v${c.serverSyncVersion}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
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
                          child: const Text('اعتماد الخادم'),
                        ),
                        if (c.conflictCode !=
                            'IMMUTABLE_COMPLETED_SALE_CONFLICT')
                          TextButton(
                            onPressed: syncState.isSyncing
                                ? null
                                : () => ref
                                    .read(syncControllerProvider.notifier)
                                    .resolveSyncConflict(
                                      conflictId: c.id,
                                      strategy: SyncConflictResolutionStrategy
                                          .applyClientOverride,
                                      notes: 'إعادة إرسال النسخة المحلية',
                                    ),
                            child: const Text('اعتماد تعديل الفرع'),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
