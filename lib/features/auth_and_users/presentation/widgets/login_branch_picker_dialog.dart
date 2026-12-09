import 'package:flutter/material.dart';

import 'package:rawaj/core/localization/app_localizations.dart';
import 'package:rawaj/core/theme/rawaj_design_system.dart';
import 'package:rawaj/features/company_and_branches/domain/entities/company_entity.dart';

/// Branch step of the employee login.
///
/// Shows the branches this employee may work in and returns the one they tap.
/// The caller is expected to treat `null` (dialog dismissed) as "no branch
/// chosen", never as "use a default".
Future<BranchEntity?> showLoginBranchPicker(
  BuildContext context, {
  required String employeeName,
  required List<BranchEntity> branches,
}) {
  return showDialog<BranchEntity>(
    context: context,
    barrierDismissible: false,
    builder: (_) => LoginBranchPickerDialog(
      employeeName: employeeName,
      branches: branches,
    ),
  );
}

/// Lists the employee's branches so they can say which one they are working in.
class LoginBranchPickerDialog extends StatelessWidget {
  const LoginBranchPickerDialog({
    super.key,
    required this.employeeName,
    required this.branches,
  });

  final String employeeName;
  final List<BranchEntity> branches;

  @override
  Widget build(BuildContext context) {
    final strings = BizStrings.of(context);
    final isAr = strings.isAr;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(RawajSpacing.lg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: RawajGlassCard(
          useBlur: true,
          borderRadius: RawajRadius.xl,
          padding: const EdgeInsets.all(RawajSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.storefront_rounded,
                    color: RawajColors.royalBlue,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isAr
                          ? 'اختر الفرع الذي ستعمل فيه'
                          : 'Choose the branch you are working in',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                isAr
                    ? 'أهلاً $employeeName — سيُفتح التطبيق على بيانات الفرع الذي تختاره، '
                        'ويمكنك تغييره لاحقاً من شاشة الفروع.'
                    : 'Welcome $employeeName — the app opens on the branch you pick. '
                        'You can change it later from the branches screen.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: isDark
                          ? RawajColors.darkSecondaryText
                          : RawajColors.deepNavy.withValues(alpha: 0.8),
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                    ),
              ),
              const SizedBox(height: RawajSpacing.md),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final branch in branches)
                        _BranchTile(branch: branch, isAr: isAr),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BranchTile extends StatelessWidget {
  const _BranchTile({required this.branch, required this.isAr});

  final BranchEntity branch;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent =
        branch.isMainBranch ? RawajColors.warning : RawajColors.royalBlue;
    final address = branch.address?.trim() ?? '';

    return Padding(
      padding: const EdgeInsets.only(bottom: RawajSpacing.sm),
      child: Material(
        color: (isDark
                ? RawajColors.darkSurfaceGlass
                : RawajColors.lightSurfaceGlass)
            .withValues(alpha: 0.9),
        borderRadius: RawajRadius.circularSm,
        child: InkWell(
          borderRadius: RawajRadius.circularSm,
          onTap: () => Navigator.of(context).pop(branch),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: RawajSpacing.md,
              vertical: 12,
            ),
            decoration: BoxDecoration(
              borderRadius: RawajRadius.circularSm,
              border: Border.all(color: accent.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: [
                Icon(
                  branch.isMainBranch
                      ? Icons.star_rounded
                      : Icons.store_mall_directory_outlined,
                  color: accent,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${branch.nameAr} (${branch.code})',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                      if (address.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            address,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: (isDark
                                      ? RawajColors.darkSecondaryText
                                      : RawajColors.deepNavy)
                                  .withValues(alpha: 0.75),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (branch.isMainBranch)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: RawajColors.warning.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      isAr ? 'الرئيسي' : 'Main',
                      style: const TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: RawajColors.warning,
                      ),
                    ),
                  ),
                const SizedBox(width: 6),
                Icon(
                  Directionality.of(context) == TextDirection.rtl
                      ? Icons.chevron_left_rounded
                      : Icons.chevron_right_rounded,
                  color: accent,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
