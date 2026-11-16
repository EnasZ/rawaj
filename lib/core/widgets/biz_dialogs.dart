import 'package:flutter/material.dart';
import 'package:bizflow/core/widgets/biz_button.dart';

/// Reusable confirmation and information dialogs for RAWAJ ERP workflows.
abstract final class BizDialogs {
  static Future<bool> showConfirmDialog({
    required BuildContext context,
    required String title,
    required String message,
    required String confirmLabel,
    required String cancelLabel,
    bool isDestructive = false,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        content: Text(message),
        actions: [
          BizButton(
            label: cancelLabel,
            variant: BizButtonVariant.secondary,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          BizButton(
            label: confirmLabel,
            variant: isDestructive
                ? BizButtonVariant.danger
                : BizButtonVariant.primary,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  /// Displays a clean informational modal dialog (Fixes DEF-03 across Catalog & Inventory).
  static Future<void> showInfo({
    required BuildContext context,
    required String title,
    required String message,
    String okLabel = 'حسناً',
  }) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        content: SelectableText(message),
        actions: [
          BizButton(
            label: okLabel,
            variant: BizButtonVariant.primary,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
  }
}

typedef RawajDialog = BizDialogs;
