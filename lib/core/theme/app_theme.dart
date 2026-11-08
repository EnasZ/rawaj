import 'package:flutter/material.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';

/// Material 3 Theme configuration for رَواج | RAWAJ ERP.
/// Supports Light, Dark, and System themes with Cairo (RTL) & Inter (LTR) typography.
abstract final class BizAppTheme {
  static ThemeData lightTheme({bool isAr = true}) => RawajTheme.light(isAr: isAr);

  static ThemeData darkTheme({bool isAr = true}) => RawajTheme.dark(isAr: isAr);
}
