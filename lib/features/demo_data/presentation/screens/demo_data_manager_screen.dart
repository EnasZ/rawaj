import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/theme/design_tokens.dart';
import 'package:bizflow/core/widgets/biz_button.dart';
import 'package:bizflow/features/demo_data/application/demo_data_manager_service.dart';

/// Dedicated Demo Data Manager Screen allowing authorized users to seed, reset,
/// or regenerate the RAWAJ enterprise demo dataset safely without affecting real companies.
class DemoDataManagerScreen extends ConsumerWidget {
  const DemoDataManagerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(demoDataManagerControllerProvider);
    final controller = ref.read(demoDataManagerControllerProvider.notifier);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'مدير البيانات التجريبية الشاملة (RAWAJ Demo Data Manager)',
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'توليد وإعادة تعيين وحذف بيانات الشركة التجريبية المعزولة (${stats.demoCompanyId}) دون المساس بأي بيانات شركات حقيقية',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  BizButton(
                    label: 'العودة إلى لوحة التحكم',
                    icon: Icons.dashboard_rounded,
                    onPressed: () => context.go(RouteNames.dashboard),
                  ),
                ],
              ),
              const SizedBox(height: BizDesignTokens.spaceLg),

              // Safety Isolation Banner
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            stats.isDemoDataInstalled
                                ? Icons.verified_rounded
                                : Icons.info_outline_rounded,
                            color: stats.isDemoDataInstalled
                                ? BizDesignTokens.successGreen
                                : BizDesignTokens.warningAmber,
                          ),
                          const SizedBox(width: BizDesignTokens.spaceSm),
                          Expanded(
                            child: Text(
                              stats.isDemoDataInstalled
                                  ? 'حالة البيانات التجريبية: مفعلة وجاهزة (${stats.demoCompanyName})'
                                  : 'حالة البيانات التجريبية: غير مثبتة حالياً',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          Chip(
                            avatar: const Icon(
                              Icons.shield_outlined,
                              size: 16,
                              color: BizDesignTokens.successGreen,
                            ),
                            label: Text(
                              'الشركات الحقيقية المحمية: ${stats.realCompaniesPreservedCount}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: BizDesignTokens.spaceSm),
                      Text(
                        stats.lastActionMessageAr,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const Divider(height: BizDesignTokens.spaceLg),
                      Wrap(
                        spacing: BizDesignTokens.spaceMd,
                        runSpacing: BizDesignTokens.spaceSm,
                        children: [
                          FilledButton.icon(
                            onPressed: controller.seedDemoData,
                            icon: const Icon(Icons.add_chart_rounded, size: 18),
                            label: const Text(
                              'إضافة البيانات التجريبية (Add Demo Data)',
                            ),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: controller.regenerateDemoData,
                            icon: const Icon(Icons.autorenew_rounded, size: 18),
                            label: const Text(
                              'إعادة توليد البيانات بدون تكرار (Regenerate Demo Data)',
                            ),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: BizDesignTokens.dangerCrimson,
                            ),
                            onPressed: stats.isDemoDataInstalled
                                ? controller.resetDemoData
                                : null,
                            icon: const Icon(
                              Icons.delete_sweep_rounded,
                              size: 18,
                            ),
                            label: const Text(
                              'تصفير البيانات التجريبية فقط (Reset Demo Data)',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: BizDesignTokens.spaceLg),

              // Statistics Grid
              Wrap(
                spacing: BizDesignTokens.spaceMd,
                runSpacing: BizDesignTokens.spaceMd,
                children: [
                  _StatCard(
                    title: 'الفروع (Branches)',
                    value: '${stats.branchesCount}',
                    subtitle: 'الفرع الرئيسي HQ + 4 فروع',
                    icon: Icons.store_mall_directory_rounded,
                  ),
                  _StatCard(
                    title: 'المخازن (Warehouses)',
                    value: '${stats.warehousesCount}',
                    subtitle: 'مستودع مركزي + 3 مستودعات فرعية',
                    icon: Icons.warehouse_rounded,
                  ),
                  _StatCard(
                    title: 'المستخدمون والأدوار',
                    value: '${stats.usersCount}',
                    subtitle: 'المالك + مديرون + كاشير + أمين مخزن + محاسب',
                    icon: Icons.badge_rounded,
                  ),
                  _StatCard(
                    title: 'التصنيفات والوحدات',
                    value: '${stats.categoriesCount} / ${stats.unitsCount}',
                    subtitle: '16 تصنيفاً • 7 وحدات قياس (PCS, KG, GRM...)',
                    icon: Icons.category_rounded,
                  ),
                  _StatCard(
                    title: 'الأصناف والمنتجات',
                    value: '${stats.productsCount}',
                    subtitle: 'منها ${stats.weighedProductsCount} صنفاً موزوناً بالكيلو/الجرام',
                    icon: Icons.inventory_2_rounded,
                  ),
                  _StatCard(
                    title: 'فواتير المبيعات',
                    value: '${stats.salesInvoicesCount}',
                    subtitle: 'نقدي + آجل + جزئي + أصناف ميزان إلكتروني',
                    icon: Icons.receipt_long_rounded,
                  ),
                  _StatCard(
                    title: 'الموردون وفواتير الشراء',
                    value: '${stats.suppliersCount} / ${stats.purchaseInvoicesCount}',
                    subtitle: '32 مورداً • 55 فاتورة مشتريات مسجلة',
                    icon: Icons.local_shipping_rounded,
                  ),
                  _StatCard(
                    title: 'العملاء والذمم',
                    value: '${stats.customersCount}',
                    subtitle: '55 عميلاً بأرصدة وحدود ائتمانية وكشوف حساب',
                    icon: Icons.people_alt_rounded,
                  ),
                  _StatCard(
                    title: 'الموظفون والرواتب',
                    value: '${stats.employeesCount}',
                    subtitle: '18 موظفاً عبر الفروع والأقسام',
                    icon: Icons.engineering_rounded,
                  ),
                  _StatCard(
                    title: 'التحويلات وطاولات المطعم',
                    value: '${stats.interBranchTransfersCount} / ${stats.restaurantTablesCount}',
                    subtitle: 'تحويلات بين الفروع • 12 طاولة صالة وتراس',
                    icon: Icons.swap_horiz_rounded,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
  });

  final String title;
  final String value;
  final String subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 250,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(BizDesignTokens.spaceMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Icon(
                    icon,
                    color: BizDesignTokens.primaryAccent,
                    size: 20,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                value,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
