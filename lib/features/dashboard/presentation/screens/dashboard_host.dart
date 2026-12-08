import 'package:flutter/material.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/features/dashboard/presentation/screens/dashboard_screen.dart';
import 'package:bizflow/features/dashboard/presentation/screens/mobile_dashboard_screen.dart';

/// Chooses the dashboard layout for the available width.
///
/// Below the tablet breakpoint the phone dashboard is used, which reflows the
/// content into a single column with 2 KPI tiles per row and 56dp touch
/// targets. This replaces the previous behaviour where the wide dashboard was
/// shrunk with a FittedBox, which reduced a 14px label to roughly 7px on a
/// 390px-wide phone.
class DashboardHost extends StatelessWidget {
  const DashboardHost({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width.isFinite && width < AppConstants.tabletBreakpoint) {
          return const MobileDashboardScreen();
        }
        return const DashboardScreen();
      },
    );
  }
}
