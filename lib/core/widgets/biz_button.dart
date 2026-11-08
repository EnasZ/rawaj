import 'package:flutter/material.dart';
import 'package:bizflow/core/theme/design_tokens.dart';

enum BizButtonVariant { primary, secondary, danger }

/// Restrained, accessible button component with built-in loading indicator
/// and guaranteed >= 46px touch target height for Windows & Android POS.
class BizButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final IconData? icon;
  final BizButtonVariant variant;
  final bool isExpanded;

  const BizButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    this.icon,
    this.variant = BizButtonVariant.primary,
    this.isExpanded = false,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveOnPressed = isLoading ? null : onPressed;

    final (Color bg, Color fg, BorderSide side) = switch (variant) {
      BizButtonVariant.primary => (
          Theme.of(context).colorScheme.primary,
          Theme.of(context).colorScheme.onPrimary,
          BorderSide.none,
        ),
      BizButtonVariant.secondary => (
          Theme.of(context).colorScheme.surface,
          Theme.of(context).colorScheme.onSurface,
          BorderSide(color: Theme.of(context).dividerColor),
        ),
      BizButtonVariant.danger => (
          BizDesignTokens.dangerCrimson,
          Colors.white,
          BorderSide.none,
        ),
    };

    final child = isLoading
        ? SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: fg,
            ),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18),
                const SizedBox(width: BizDesignTokens.spaceSm),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          );

    final button = FilledButton(
      onPressed: effectiveOnPressed,
      style: FilledButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        minimumSize: const Size(88, BizDesignTokens.minControlHeight),
        padding: const EdgeInsets.symmetric(
          horizontal: BizDesignTokens.spaceMd,
          vertical: 10,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BizDesignTokens.radiusMd),
          side: side,
        ),
      ),
      child: child,
    );

    if (isExpanded) {
      return SizedBox(width: double.infinity, child: button);
    }
    return button;
  }
}

/// Primary button wrapper resolving DEF-01 in CashAndShiftsScreen.
class BizFlowPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool isLoading;

  const BizFlowPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    return BizButton(
      label: label,
      onPressed: onPressed,
      icon: icon,
      isLoading: isLoading,
      variant: BizButtonVariant.primary,
    );
  }
}

/// Secondary button wrapper resolving DEF-01 in CashAndShiftsScreen.
class BizFlowSecondaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool isLoading;

  const BizFlowSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    return BizButton(
      label: label,
      onPressed: onPressed,
      icon: icon,
      isLoading: isLoading,
      variant: BizButtonVariant.secondary,
    );
  }
}
