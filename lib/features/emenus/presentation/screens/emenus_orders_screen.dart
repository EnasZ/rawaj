import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/localization/app_localizations.dart';
import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_state_views.dart';
import 'package:bizflow/features/customer_messaging/domain/services/customer_messaging.dart';
import 'package:bizflow/features/customer_messaging/presentation/widgets/customer_message_button.dart';
import 'package:bizflow/features/emenus/domain/entities/emenus_entities.dart';
import 'package:bizflow/features/emenus/presentation/controllers/emenus_controller.dart';

/// متابعة طلبات المنيو — order follow-up board.
///
/// Each order moves through an explicit status machine and every transition is
/// appended to an immutable timeline, so the owner can see who accepted the
/// order, when it became ready, and when it was delivered.
class EMenuOrdersScreen extends ConsumerWidget {
  const EMenuOrdersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = BizStrings.of(context);
    final isAr = strings.isAr;
    final stateAsync = ref.watch(emenuOrdersControllerProvider);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          RawajAppBar(
            title: isAr ? 'طلبات المنيو' : 'Menu Orders',
            icon: Icons.receipt_long_rounded,
            actions: [
              RawajSecondaryButton(
                label: isAr ? 'المنيو' : 'Menu',
                icon: Icons.qr_code_2_rounded,
                onPressed: () => context.go(RouteNames.emenus),
              ),
            ],
          ),
          Expanded(
            child: stateAsync.when(
              loading: () => const BizLoadingView(),
              error: (err, _) => BizErrorView(
                message:
                    isAr ? 'تعذر تحميل الطلبات.' : 'Failed to load orders.',
                onRetry: () =>
                    ref.read(emenuOrdersControllerProvider.notifier).refresh(),
              ),
              data: (state) => _OrdersBody(state: state, isAr: isAr),
            ),
          ),
        ],
      ),
    );
  }
}

class _OrdersBody extends ConsumerWidget {
  final EMenuOrdersState state;
  final bool isAr;

  const _OrdersBody({required this.state, required this.isAr});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(emenuOrdersControllerProvider.notifier);
    final builderState = ref.watch(emenuBuilderControllerProvider).valueOrNull;
    final menuItems = <EMenuItemEntity>[
      for (final s in builderState?.sections ?? const <EMenuSectionEntity>[])
        ...s.items.where((i) => i.isAvailable),
    ];
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    Widget counter(String label, String value, Color color) {
      return SizedBox(
        width: 180,
        child: RawajGlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 11.5)),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(RawajSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: RawajSpacing.sm,
            runSpacing: RawajSpacing.sm,
            children: [
              counter(
                isAr ? 'طلبات جديدة' : 'New',
                '${state.summary.newCount}',
                RawajColors.danger,
              ),
              counter(
                isAr ? 'قيد التحضير' : 'Preparing',
                '${state.summary.preparingCount}',
                RawajColors.warning,
              ),
              counter(
                isAr ? 'جاهزة' : 'Ready',
                '${state.summary.readyCount}',
                RawajColors.cyan,
              ),
              counter(
                isAr ? 'تم تسليمها اليوم' : 'Fulfilled today',
                '${state.summary.fulfilledTodayCount}',
                RawajColors.success,
              ),
              counter(
                isAr ? 'مبيعات المنيو اليوم' : 'Menu sales today',
                (state.summary.revenueTodayMinor / 100).toStringAsFixed(2),
                RawajColors.blue,
              ),
            ],
          ),
          const SizedBox(height: RawajSpacing.md),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: RawajSpacing.xs,
                  runSpacing: RawajSpacing.xs,
                  children: [
                    RawajCategoryPill(
                      label: isAr ? 'الكل' : 'All',
                      isSelected: state.statusFilter == null,
                      onTap: () => controller.setStatusFilter(null),
                    ),
                    for (final status in EMenuOrderStatus.values)
                      RawajCategoryPill(
                        label: status.labelAr(),
                        isSelected: state.statusFilter == status,
                        onTap: () => controller.setStatusFilter(status),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: RawajSpacing.sm),
              RawajSecondaryButton(
                label: isAr ? 'تحديث' : 'Refresh',
                icon: Icons.refresh_rounded,
                onPressed: controller.refresh,
              ),
              const SizedBox(width: RawajSpacing.xs),
              RawajPrimaryButton(
                label: isAr ? 'محاكاة طلب' : 'Simulate order',
                icon: Icons.science_rounded,
                onPressed: menuItems.isEmpty
                    ? null
                    : () => _simulateOrder(ref, menuItems.first),
              ),
            ],
          ),
          const SizedBox(height: RawajSpacing.md),
          if (state.visibleOrders.isEmpty)
            RawajGlassCard(
              child: Padding(
                padding: const EdgeInsets.all(RawajSpacing.lg),
                child: Text(
                  isAr
                      ? 'مفيش طلبات في الفلتر ده. أول ما حد يطلب من المنيو الطلب هيظهر هنا تلقائياً بحالة "جديد".'
                      : 'No orders in this filter yet.',
                ),
              ),
            )
          else
            for (final order in state.visibleOrders) ...[
              _OrderCard(
                order: order,
                isAr: isAr,
                nowMs: nowMs,
                onAdvance: (status) =>
                    controller.changeStatus(order, status),
                onReject: () => controller.changeStatus(
                  order,
                  EMenuOrderStatus.rejected,
                  note: 'مرفوض من شاشة المتابعة',
                ),
                onShowTimeline: () => _showTimeline(context, order, isAr),
              ),
              const SizedBox(height: RawajSpacing.sm),
            ],
        ],
      ),
    );
  }

  Future<void> _simulateOrder(WidgetRef ref, EMenuItemEntity item) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    await ref.read(emenuOrdersControllerProvider.notifier).ingestOrder(
          EMenuOrderPayload(
            externalRef: 'demo-$stamp',
            orderType: EMenuOrderType.takeaway.code,
            customerName: 'عميل تجريبي',
            customerPhone: '01000000000',
            lines: [
              EMenuOrderLineInput(
                productId: item.productId,
                itemName: item.nameAr,
                quantityScaled: 20000,
                unitPriceMinor: item.priceMinor,
              ),
            ],
          ),
        );
  }

  Future<void> _showTimeline(
    BuildContext context,
    EMenuOrderEntity order,
    bool isAr,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${isAr ? 'مسار الطلب' : 'Timeline'} ${order.orderNumber}'),
        content: SizedBox(
          width: 420,
          child: order.events.isEmpty
              ? Text(isAr ? 'لا يوجد سجل بعد.' : 'No history yet.')
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final event in order.events)
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.circle, size: 8),
                        title: Text(
                          EMenuOrderStatus.fromCode(event.toStatus).labelAr(),
                          style: const TextStyle(fontSize: 13),
                        ),
                        subtitle: Text(
                          [
                            if (event.actorName != null &&
                                event.actorName!.isNotEmpty)
                              event.actorName!,
                            if (event.note != null && event.note!.isNotEmpty)
                              event.note!,
                            DateTime.fromMillisecondsSinceEpoch(event.createdAt)
                                .toString()
                                .substring(0, 16),
                          ].join(' — '),
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(isAr ? 'إغلاق' : 'Close'),
          ),
        ],
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  final EMenuOrderEntity order;
  final bool isAr;
  final int nowMs;
  final void Function(EMenuOrderStatus) onAdvance;
  final VoidCallback onReject;
  final VoidCallback onShowTimeline;

  const _OrderCard({
    required this.order,
    required this.isAr,
    required this.nowMs,
    required this.onAdvance,
    required this.onReject,
    required this.onShowTimeline,
  });

  Color get _statusColor {
    switch (order.status) {
      case EMenuOrderStatus.newOrder:
        return RawajColors.danger;
      case EMenuOrderStatus.accepted:
        return RawajColors.blue;
      case EMenuOrderStatus.preparing:
        return RawajColors.warning;
      case EMenuOrderStatus.ready:
        return RawajColors.cyan;
      case EMenuOrderStatus.outForDelivery:
        return RawajColors.info;
      case EMenuOrderStatus.fulfilled:
        return RawajColors.success;
      case EMenuOrderStatus.rejected:
      case EMenuOrderStatus.cancelled:
        return RawajColors.danger;
    }
  }

  @override
  Widget build(BuildContext context) {
    final waiting = order.waitingMinutes(nowMs);
    return RawajGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                order.orderNumber,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: RawajSpacing.xs),
              RawajStatusBadge(
                label: order.status.labelAr(),
                color: _statusColor,
              ),
              const SizedBox(width: RawajSpacing.xs),
              RawajStatusBadge(
                label: order.orderType.labelAr(),
                color: RawajColors.silverBlue,
              ),
              const Spacer(),
              if (!order.status.isTerminal)
                Text(
                  isAr ? 'منتظر $waiting دقيقة' : 'waiting $waiting min',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: waiting >= 10
                        ? RawajColors.danger
                        : RawajColors.success,
                  ),
                ),
            ],
          ),
          const SizedBox(height: RawajSpacing.xxs),
          Text(
            [
              if ((order.customerName ?? '').isNotEmpty) order.customerName!,
              if ((order.customerPhone ?? '').isNotEmpty) order.customerPhone!,
              if ((order.tableNumber ?? '').isNotEmpty)
                '${isAr ? "طاولة" : "table"} ${order.tableNumber}',
              if ((order.deliveryAddress ?? '').isNotEmpty)
                order.deliveryAddress!,
            ].join(' • '),
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: RawajSpacing.xs),
          for (final line in order.lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                '${line.quantity.toStringAsFixed(line.quantity % 1 == 0 ? 0 : 2)} × '
                '${line.itemNameSnapshot} — '
                '${(line.lineTotalMinor / 100).toStringAsFixed(2)}',
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
          const SizedBox(height: RawajSpacing.xs),
          Row(
            children: [
              Text(
                '${isAr ? "الإجمالي" : "Total"}: '
                '${(order.totalMinor / 100).toStringAsFixed(2)}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: RawajSpacing.md),
              Text(
                '${isAr ? "ضريبة" : "tax"} ${(order.taxMinor / 100).toStringAsFixed(2)}',
                style: const TextStyle(fontSize: 11.5),
              ),
              const Spacer(),
              CustomerMessageButton.forPhone(
                phone: order.customerPhone,
                template: CustomerMessageTemplate.orderStatus,
                buildMessage: (shopName) =>
                    CustomerMessaging.orderStatusMessage(
                  shopName: shopName,
                  orderNumber: order.orderNumber,
                  statusLabelAr: order.status.labelAr(),
                  totalMinor: order.totalMinor,
                ),
              ),
              TextButton.icon(
                onPressed: onShowTimeline,
                icon: const Icon(Icons.history_rounded, size: 16),
                label: Text(
                  isAr ? 'المسار' : 'Timeline',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          if (order.status.allowedNext.isNotEmpty) ...[
            const SizedBox(height: RawajSpacing.xs),
            Wrap(
              spacing: RawajSpacing.xs,
              runSpacing: RawajSpacing.xs,
              children: [
                for (final next in order.status.allowedNext)
                  if (next != EMenuOrderStatus.rejected &&
                      next != EMenuOrderStatus.cancelled)
                    RawajPrimaryButton(
                      label: next.labelAr(),
                      icon: Icons.arrow_forward_rounded,
                      onPressed: () => onAdvance(next),
                    ),
                if (order.status == EMenuOrderStatus.newOrder)
                  TextButton.icon(
                    onPressed: onReject,
                    icon: const Icon(Icons.close_rounded, size: 16),
                    label: Text(isAr ? 'رفض' : 'Reject'),
                  ),
                if (order.status.allowedNext.contains(
                  EMenuOrderStatus.cancelled,
                ))
                  TextButton.icon(
                    onPressed: () => onAdvance(EMenuOrderStatus.cancelled),
                    icon: const Icon(Icons.cancel_outlined, size: 16),
                    label: Text(isAr ? 'إلغاء' : 'Cancel'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
