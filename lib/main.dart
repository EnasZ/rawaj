import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/app.dart';

/// BizFlow — Application Entry Point
/// Targets: Windows Desktop (x64) & Android (API 26+)
/// Default Interface: Arabic RTL ('ar') with secondary English LTR ('en')
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const ProviderScope(
      child: BizFlowApp(),
    ),
  );
}
