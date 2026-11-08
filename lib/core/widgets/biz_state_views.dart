import 'package:flutter/material.dart';
import 'package:bizflow/core/theme/design_tokens.dart';
import 'package:bizflow/core/widgets/biz_button.dart';

/// Standard Loading State widget.
class BizLoadingView extends StatelessWidget {
  final String? message;

  const BizLoadingView({super.key, this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 30,
              height: 30,
              child: CircularProgressIndicator(strokeWidth: 2.6),
            ),
            if (message != null) ...[
              const SizedBox(height: BizDesignTokens.spaceMd),
              Text(message!, textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }
}

/// Standard Error State widget with optional retry handler.
class BizErrorView extends StatelessWidget {
  final String title;
  final String message;
  final String? retryLabel;
  final VoidCallback? onRetry;

  const BizErrorView({
    super.key,
    this.title = 'حدث خطأ غير متوقع',
    required this.message,
    this.retryLabel,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                color: BizDesignTokens.dangerCrimson,
                size: 38,
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: BizDesignTokens.spaceXs),
              Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              if (onRetry != null) ...[
                const SizedBox(height: BizDesignTokens.spaceMd),
                BizButton(
                  label: retryLabel ?? 'إعادة المحاولة',
                  onPressed: onRetry,
                  variant: BizButtonVariant.secondary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Standard Empty State widget (Fixes DEF-04 across Catalog, Inventory, and Cash & Shifts).
class BizEmptyView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const BizEmptyView({
    super.key,
    this.icon = Icons.inbox_outlined,
    required this.title,
    this.message,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveSubtitle = message ?? subtitle;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 44,
                color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.55),
              ),
              const SizedBox(height: BizDesignTokens.spaceSm),
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                textAlign: TextAlign.center,
              ),
              if (effectiveSubtitle != null && effectiveSubtitle.isNotEmpty) ...[
                const SizedBox(height: BizDesignTokens.spaceXs),
                Text(
                  effectiveSubtitle,
                  style: Theme.of(context).textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ],
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: BizDesignTokens.spaceMd),
                BizButton(
                  label: actionLabel!,
                  icon: Icons.add_rounded,
                  onPressed: onAction,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

typedef BizFlowLoadingView = BizLoadingView;
typedef BizFlowErrorView = BizErrorView;
typedef BizFlowEmptyView = BizEmptyView;
typedef RawajLoadingState = BizLoadingView;
typedef RawajErrorState = BizErrorView;
typedef RawajEmptyState = BizEmptyView;
