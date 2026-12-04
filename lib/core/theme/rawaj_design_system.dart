import 'dart:ui';
import 'package:flutter/material.dart';

import 'package:bizflow/core/services/refresh_connectivity_helper.dart';

/// Official RAWAJ Brand & Enterprise ERP Color Palette.
/// Brand: RAWAJ — Tagline: كل أعمالك في مكان واحد
abstract final class RawajColors {
  // Primary Brand Palette
  static const Color navy = Color(0xFF123B68);
  static const Color blue = Color(0xFF1769AA);
  static const Color cyan = Color(0xFF269FC0);
  static const Color silverBlue = Color(0xFFAFC3DB);
  static const Color iceWhite = Color(0xFFF3F6FA);

  // Light Theme Tokens
  static const Color lightBackground = Color(0xFFF1F5FA);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceGlass = Color(0xD9FFFFFF); // 85% opacity for high legibility
  static const Color lightBorder = Color(0xFFE2EAF4);
  static const Color lightSpecularBorder = Color(0xE6FFFFFF);
  static const Color lightPrimaryText = Color(0xFF142C48);
  static const Color lightSecondaryText = Color(0xFF65758B);

  // Dark Theme Tokens
  static const Color darkBackground = Color(0xFF101A2A);
  static const Color darkSurface = Color(0xFF1B2A40);
  static const Color darkSurfaceGlass = Color(0xD91B2A40); // 85% opacity
  static const Color darkBorder = Color(0xFF29415F);
  static const Color darkSpecularBorder = Color(0x4DAFC3DB);
  static const Color darkPrimaryText = Color(0xFFF3F6FA);
  static const Color darkSecondaryText = Color(0xFFAFC3DB);

  // Semantic Status Tokens (WCAG AA compliant)
  static const Color success = Color(0xFF15803D);
  static const Color successSoft = Color(0xFFDCFCE7);
  static const Color warning = Color(0xFFD97706);
  static const Color warningSoft = Color(0xFFFEF3C7);
  static const Color danger = Color(0xFFDC2626);
  static const Color dangerSoft = Color(0xFFFEE2E2);
  static const Color info = Color(0xFF1769AA);
  static const Color infoSoft = Color(0xFFE0F2FE);

  // Semantic & Screen Aliases
  static const Color royalBlue = blue;
  static const Color deepNavy = navy;
  static const Color cyanGlow = cyan;
  static const Color errorCrimson = danger;
  static const Color successEmerald = success;
  static const Color warningAmber = warning;
  static const Color glassBorderLight = lightBorder;
  static const Color tableOccupiedBg = infoSoft;
  static const Color tableReservedBg = warningSoft;
  static const Color tableAvailableBg = successSoft;

  static const LinearGradient lightWorkspaceGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFFF3F6FA),
      Color(0xFFE5EEF8),
      Color(0xFFD6E4F3),
    ],
  );

  static const LinearGradient darkWorkspaceGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFF101A2A),
      Color(0xFF15243A),
      Color(0xFF1B2E4B),
    ],
  );
}

/// Distinct semantic ERP module identifiers for consistent 1.5px accent borders & icon tinting.
enum RawajModule {
  sales,
  purchases,
  inventory,
  warehouses,
  customers,
  suppliers,
  restaurant,
  employees,
  finance,
  reports,
  branches,
  settings,
}

/// Resolves a restrained, high-contrast accent border & surface tint per [RawajModule].
abstract final class RawajModulePalette {
  static ({Color accent, Color border, Color tint, Color darkAccent}) of(
    RawajModule module, {
    bool isDark = false,
  }) {
    final (lightAccent, darkAccent) = switch (module) {
      RawajModule.sales => (const Color(0xFF1769AA), const Color(0xFF60A5FA)),
      RawajModule.purchases => (const Color(0xFF0F766E), const Color(0xFF2DD4BF)),
      RawajModule.inventory => (const Color(0xFF4F46E5), const Color(0xFF818CF8)),
      RawajModule.warehouses => (const Color(0xFF0284C7), const Color(0xFF38BDF8)),
      RawajModule.customers => (const Color(0xFF7C3AED), const Color(0xFFA78BFA)),
      RawajModule.suppliers => (const Color(0xFFB45309), const Color(0xFFFBBF24)),
      RawajModule.restaurant => (const Color(0xFFBE123C), const Color(0xFFFB7185)),
      RawajModule.employees => (const Color(0xFF0891B2), const Color(0xFF22D3EE)),
      RawajModule.finance => (const Color(0xFF15803D), const Color(0xFF4ADE80)),
      RawajModule.reports => (const Color(0xFF6D28D9), const Color(0xFFC084FC)),
      RawajModule.branches => (const Color(0xFF1D4ED8), const Color(0xFF60A5FA)),
      RawajModule.settings => (const Color(0xFF475569), const Color(0xFF94A3B8)),
    };
    final effective = isDark ? darkAccent : lightAccent;
    return (
      accent: effective,
      border: effective.withValues(alpha: isDark ? 0.55 : 0.42),
      tint: effective.withValues(alpha: isDark ? 0.14 : 0.06),
      darkAccent: darkAccent,
    );
  }
}

/// Deterministic semantic color & icon palette per product category
/// (Coffee/بن = brown, Drinks/مشروبات = sky/teal, Sweets/حلويات = berry/rose, Spices/عطارة = saffron, etc.).
abstract final class RawajCategoryPalette {
  static const List<(Color light, Color dark)> _fallbackSwatches = [
    (Color(0xFF0F766E), Color(0xFF2DD4BF)), // Teal
    (Color(0xFF6D28D9), Color(0xFFA78BFA)), // Purple
    (Color(0xFF15803D), Color(0xFF4ADE80)), // Forest
    (Color(0xFFBE123C), Color(0xFFFB7185)), // Crimson Rose
    (Color(0xFF1D4ED8), Color(0xFF60A5FA)), // Cobalt
    (Color(0xFFB45309), Color(0xFFFBBF24)), // Ochre
    (Color(0xFF0891B2), Color(0xFF22D3EE)), // Cyan
    (Color(0xFF7C3AED), Color(0xFFC084FC)), // Violet
  ];

  static ({Color accent, Color border, Color tint, IconData icon}) forCategory({
    String? categoryId,
    String? categoryName,
    bool isDark = false,
  }) {
    final name = (categoryName ?? '').trim().toLowerCase();
    final Color light;
    final Color dark;
    final IconData icon;

    if (name.contains('بن') ||
        name.contains('قهوة') ||
        name.contains('محمص') ||
        name.contains('تحميص') ||
        name.contains('إسبريسو') ||
        name.contains('coffee')) {
      light = const Color(0xFF8B4513);
      dark = const Color(0xFFE09F67);
      icon = Icons.coffee_rounded;
    } else if (name.contains('مشروب') ||
        name.contains('كافيه') ||
        name.contains('عصير') ||
        name.contains('عصائر') ||
        name.contains('شاي') ||
        name.contains('drink') ||
        name.contains('beverage')) {
      light = const Color(0xFF0284C7);
      dark = const Color(0xFF38BDF8);
      icon = Icons.local_cafe_rounded;
    } else if (name.contains('حلو') ||
        name.contains('مخبوز') ||
        name.contains('كيك') ||
        name.contains('دونات') ||
        name.contains('شوكولات') ||
        name.contains('sweet') ||
        name.contains('dessert')) {
      light = const Color(0xFFDB2777);
      dark = const Color(0xFFF472B6);
      icon = Icons.cake_rounded;
    } else if (name.contains('تمور') ||
        name.contains('تمر') ||
        name.contains('مكسرات') ||
        name.contains('nut') ||
        name.contains('date')) {
      light = const Color(0xFFB45309);
      dark = const Color(0xFFFBBF24);
      icon = Icons.spa_rounded;
    } else if (name.contains('عطار') ||
        name.contains('توابل') ||
        name.contains('بهار') ||
        name.contains('spice')) {
      light = const Color(0xFFEA580C);
      dark = const Color(0xFFFB923C);
      icon = Icons.grass_rounded;
    } else if (name.contains('طعام') ||
        name.contains('أطعم') ||
        name.contains('وجب') ||
        name.contains('مأكول') ||
        name.contains('food')) {
      light = const Color(0xFF15803D);
      dark = const Color(0xFF4ADE80);
      icon = Icons.restaurant_rounded;
    } else if (name.isEmpty && (categoryId == null || categoryId.isEmpty)) {
      light = const Color(0xFF475569);
      dark = const Color(0xFF94A3B8);
      icon = Icons.inventory_2_outlined;
    } else {
      final seed = '${categoryId ?? ''}:$name';
      int hash = 0;
      for (int i = 0; i < seed.length; i++) {
        hash = ((hash * 31) + seed.codeUnitAt(i)) & 0x7FFFFFFF;
      }
      final pair = _fallbackSwatches[hash % _fallbackSwatches.length];
      light = pair.$1;
      dark = pair.$2;
      icon = Icons.category_rounded;
    }

    final accent = isDark ? dark : light;
    return (
      accent: accent,
      border: accent.withValues(alpha: isDark ? 0.80 : 0.72),
      tint: accent.withValues(alpha: isDark ? 0.16 : 0.08),
      icon: icon,
    );
  }
}

/// Consistent 4px-grid Spacing Scale for RAWAJ ERP.
abstract final class RawajSpacing {
  static const double xxs = 4.0;
  static const double xs = 8.0;
  static const double sm = 12.0;
  static const double md = 16.0;
  static const double lg = 24.0;
  static const double xl = 32.0;
  static const double xxl = 48.0;
  static const double minTouchTarget = 46.0;
}

/// Restrained, elegant border radii for glass panels, cards, and inputs.
abstract final class RawajRadius {
  static const double xs = 6.0;
  static const double sm = 10.0;
  static const double md = 14.0;
  static const double lg = 20.0;
  static const double xl = 28.0;
  static const double pill = 999.0;
  static const double radiusLg = lg;

  static BorderRadius get circularXs => BorderRadius.circular(xs);
  static BorderRadius get circularSm => BorderRadius.circular(sm);
  static BorderRadius get circularMd => BorderRadius.circular(md);
  static BorderRadius get circularLg => BorderRadius.circular(lg);
  static BorderRadius get circularXl => BorderRadius.circular(xl);
}

/// Bilingual Typography System (Cairo / IBM Plex Sans Arabic for RTL, Inter for LTR,
/// and Tabular Figures for all financial & inventory numbers).
abstract final class RawajTypography {
  static const String arabicFontFamily = 'Cairo';
  static const String englishFontFamily = 'Inter';
  static const List<String> fontFallbacks = [
    'IBM Plex Sans Arabic',
    'Tajawal',
    'Segoe UI',
    'Roboto',
    'sans-serif',
  ];

  static TextTheme buildTextTheme(Color primaryText, Color secondaryText, {bool isAr = true}) {
    final baseFamily = isAr ? arabicFontFamily : englishFontFamily;
    return TextTheme(
      displaySmall: TextStyle(
        fontFamily: baseFamily,
        fontFamilyFallback: fontFallbacks,
        fontSize: 28,
        fontWeight: FontWeight.w800,
        color: primaryText,
        height: 1.25,
      ),
      headlineMedium: TextStyle(
        fontFamily: baseFamily,
        fontFamilyFallback: fontFallbacks,
        fontSize: 22,
        fontWeight: FontWeight.w800,
        color: primaryText,
        height: 1.3,
      ),
      headlineSmall: TextStyle(
        fontFamily: baseFamily,
        fontFamilyFallback: fontFallbacks,
        fontSize: 19,
        fontWeight: FontWeight.w700,
        color: primaryText,
        height: 1.3,
      ),
      titleLarge: TextStyle(
        fontFamily: baseFamily,
        fontFamilyFallback: fontFallbacks,
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: primaryText,
        height: 1.35,
      ),
      titleMedium: TextStyle(
        fontFamily: baseFamily,
        fontFamilyFallback: fontFallbacks,
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: primaryText,
        height: 1.4,
      ),
      titleSmall: TextStyle(
        fontFamily: baseFamily,
        fontFamilyFallback: fontFallbacks,
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        color: primaryText,
        height: 1.4,
      ),
      bodyLarge: TextStyle(
        fontFamily: baseFamily,
        fontFamilyFallback: fontFallbacks,
        fontSize: 15,
        fontWeight: FontWeight.w500,
        color: primaryText,
        height: 1.5,
      ),
      bodyMedium: TextStyle(
        fontFamily: baseFamily,
        fontFamilyFallback: fontFallbacks,
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: primaryText,
        height: 1.5,
      ),
      bodySmall: TextStyle(
        fontFamily: baseFamily,
        fontFamilyFallback: fontFallbacks,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: secondaryText,
        height: 1.45,
      ),
      labelLarge: TextStyle(
        fontFamily: baseFamily,
        fontFamilyFallback: fontFallbacks,
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
        color: primaryText,
      ),
    );
  }

  /// Enforces vertical alignment of digits in POS, ledgers, and KPIs.
  static TextStyle tabularNumber({
    double fontSize = 15,
    FontWeight fontWeight = FontWeight.w700,
    Color? color,
  }) {
    return TextStyle(
      fontFamily: englishFontFamily,
      fontFamilyFallback: fontFallbacks,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }
}

/// Complete Material 3 Theme Builder for RAWAJ Light & Dark modes.
abstract final class RawajTheme {
  static ThemeData light({bool isAr = true}) {
    const colorScheme = ColorScheme.light(
      primary: RawajColors.navy,
      onPrimary: Colors.white,
      secondary: RawajColors.blue,
      onSecondary: Colors.white,
      tertiary: RawajColors.cyan,
      onTertiary: Colors.white,
      surface: RawajColors.lightSurface,
      onSurface: RawajColors.lightPrimaryText,
      error: RawajColors.danger,
      onError: Colors.white,
      outline: RawajColors.lightBorder,
    );

    final textTheme = RawajTypography.buildTextTheme(
      RawajColors.lightPrimaryText,
      RawajColors.lightSecondaryText,
      isAr: isAr,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: colorScheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: RawajColors.lightBackground,
      dividerColor: RawajColors.lightBorder,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: RawajColors.lightPrimaryText,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: RawajColors.lightSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: RawajRadius.circularMd,
          side: const BorderSide(color: RawajColors.lightBorder, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: RawajColors.lightSurface,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: RawajRadius.circularLg,
          side: const BorderSide(color: RawajColors.lightBorder, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: RawajColors.lightSurface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: RawajSpacing.md,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: RawajRadius.circularSm,
          borderSide: const BorderSide(color: RawajColors.lightBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: RawajRadius.circularSm,
          borderSide: const BorderSide(color: RawajColors.lightBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: RawajRadius.circularSm,
          borderSide: const BorderSide(color: RawajColors.blue, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: RawajRadius.circularSm,
          borderSide: const BorderSide(color: RawajColors.danger),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: RawajColors.navy,
        unselectedLabelColor: RawajColors.lightSecondaryText,
        indicatorColor: RawajColors.blue,
        labelStyle: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        unselectedLabelStyle: textTheme.titleSmall,
      ),
    );
  }

  static ThemeData dark({bool isAr = true}) {
    const colorScheme = ColorScheme.dark(
      primary: RawajColors.cyan,
      onPrimary: RawajColors.darkBackground,
      secondary: RawajColors.blue,
      onSecondary: Colors.white,
      tertiary: RawajColors.silverBlue,
      onTertiary: RawajColors.darkBackground,
      surface: RawajColors.darkSurface,
      onSurface: RawajColors.darkPrimaryText,
      error: Color(0xFFF87171),
      onError: RawajColors.darkBackground,
      outline: RawajColors.darkBorder,
    );

    final textTheme = RawajTypography.buildTextTheme(
      RawajColors.darkPrimaryText,
      RawajColors.darkSecondaryText,
      isAr: isAr,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: RawajColors.darkBackground,
      dividerColor: RawajColors.darkBorder,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: RawajColors.darkPrimaryText,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: RawajColors.darkSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: RawajRadius.circularMd,
          side: const BorderSide(color: RawajColors.darkBorder, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: RawajColors.darkSurface,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: RawajRadius.circularLg,
          side: const BorderSide(color: RawajColors.darkBorder, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF152235),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: RawajSpacing.md,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: RawajRadius.circularSm,
          borderSide: const BorderSide(color: RawajColors.darkBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: RawajRadius.circularSm,
          borderSide: const BorderSide(color: RawajColors.darkBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: RawajRadius.circularSm,
          borderSide: const BorderSide(color: RawajColors.cyan, width: 1.6),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: RawajColors.cyan,
        unselectedLabelColor: RawajColors.darkSecondaryText,
        indicatorColor: RawajColors.cyan,
        labelStyle: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        unselectedLabelStyle: textTheme.titleSmall,
      ),
    );
  }
}

/// Custom vector painter for the signature RAWAJ 'R' ribbon monogram.
class _RawajMonogramPainter extends CustomPainter {
  final bool isDark;

  const _RawajMonogramPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Deep Navy stem & lower leg
    final navyPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [RawajColors.navy, Color(0xFF0B2545)],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..style = PaintingStyle.fill;

    final navyPath = Path()
      ..moveTo(w * 0.22, h * 0.16)
      ..lineTo(w * 0.62, h * 0.16)
      ..quadraticBezierTo(w * 0.86, h * 0.16, w * 0.84, h * 0.39)
      ..quadraticBezierTo(w * 0.83, h * 0.56, w * 0.60, h * 0.58)
      ..lineTo(w * 0.86, h * 0.86)
      ..lineTo(w * 0.63, h * 0.86)
      ..lineTo(w * 0.40, h * 0.58)
      ..lineTo(w * 0.40, h * 0.32)
      ..lineTo(w * 0.22, h * 0.32)
      ..close();

    canvas.drawPath(navyPath, navyPaint);

    // Dynamic Cyan-to-Blue upward swoosh cutting across the R
    final cyanPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.bottomLeft,
        end: Alignment.topRight,
        colors: [RawajColors.blue, RawajColors.cyan, Color(0xFF5CE1E6)],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..style = PaintingStyle.fill;

    final swooshPath = Path()
      ..moveTo(w * 0.18, h * 0.86)
      ..quadraticBezierTo(w * 0.18, h * 0.50, w * 0.52, h * 0.38)
      ..quadraticBezierTo(w * 0.75, h * 0.30, w * 0.88, h * 0.14)
      ..quadraticBezierTo(w * 0.72, h * 0.44, w * 0.44, h * 0.58)
      ..quadraticBezierTo(w * 0.28, h * 0.66, w * 0.18, h * 0.86)
      ..close();

    canvas.drawPath(swooshPath, cyanPaint);
  }

  @override
  bool shouldRepaint(covariant _RawajMonogramPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}

/// Official RAWAJ Brand Mark & Wordmark Lockup (`RAWAJ`).
class RawajLogo extends StatelessWidget {
  final double size;
  final bool showWordmark;
  final bool showTagline;
  final bool horizontal;

  const RawajLogo({
    super.key,
    this.size = 44,
    this.showWordmark = true,
    this.showTagline = false,
    this.horizontal = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final badge = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF233856), const Color(0xFF162438)]
              : [Colors.white, RawajColors.iceWhite],
        ),
        borderRadius: BorderRadius.circular(size * 0.26),
        border: Border.all(
          color: isDark ? RawajColors.darkSpecularBorder : Colors.white,
          width: 1.4,
        ),
        boxShadow: [
          BoxShadow(
            color: RawajColors.navy.withValues(alpha: isDark ? 0.35 : 0.12),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: EdgeInsets.all(size * 0.12),
      child: CustomPaint(
        painter: _RawajMonogramPainter(isDark: isDark),
      ),
    );

    if (!showWordmark) return badge;

    final primaryColor =
        isDark ? RawajColors.darkPrimaryText : RawajColors.navy;

    final wordmarkColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          horizontal ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Text(
          'RAWAJ',
          style: TextStyle(
            fontFamily: RawajTypography.englishFontFamily,
            fontSize: size * 0.46,
            fontWeight: FontWeight.w900,
            letterSpacing: 2.0,
            color: primaryColor,
            height: 1.05,
          ),
        ),
        if (showTagline) ...[
          const SizedBox(height: 6),
          Text(
            'كل أعمالك في مكان واحد',
            style: TextStyle(
              fontFamily: RawajTypography.arabicFontFamily,
              fontSize: size * 0.28,
              fontWeight: FontWeight.w600,
              color: isDark
                  ? RawajColors.darkSecondaryText
                  : RawajColors.lightSecondaryText,
            ),
          ),
        ],
      ],
    );

    if (horizontal) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          badge,
          const SizedBox(width: 8),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: wordmarkColumn,
            ),
          ),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        badge,
        const SizedBox(height: 12),
        wordmarkColumn,
      ],
    );
  }
}

typedef RawajBrandMark = RawajLogo;

/// Selective Glassmorphic Surface Card.
/// Uses real [BackdropFilter] only when [useBlur] is true (headers, docks, hero panels).
/// Wraps inner content in a transparent [Material] so child [ListTile] & [InkWell] splashes
/// always render properly without framework warnings.
class RawajGlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final bool useBlur;
  final Color? tintColor;
  final Color? backgroundColor;
  final Color? borderColor;
  final double? borderWidth;
  final RawajModule? module;
  final Color? accentColor;
  final VoidCallback? onTap;
  final Border? customBorder;

  const RawajGlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(RawajSpacing.md),
    this.margin,
    this.borderRadius = RawajRadius.md,
    this.useBlur = false,
    this.tintColor,
    this.backgroundColor,
    this.borderColor,
    this.borderWidth,
    this.module,
    this.accentColor,
    this.onTap,
    this.customBorder,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(borderRadius);
    final moduleColors =
        module != null ? RawajModulePalette.of(module!, isDark: isDark) : null;
    final effectiveAccent = accentColor ?? moduleColors?.accent;

    final effectiveTint = backgroundColor ?? tintColor;
    final baseFill = effectiveTint ??
        (isDark ? RawajColors.darkSurfaceGlass : RawajColors.lightSurfaceGlass);

    final resolvedBorderColor = borderColor ??
        (accentColor != null
            ? accentColor!.withValues(alpha: isDark ? 0.78 : 0.68)
            : (moduleColors != null
                ? moduleColors.border
                : (isDark
                    ? RawajColors.darkSpecularBorder
                    : RawajColors.lightSpecularBorder)));

    final resolvedBorderWidth = borderWidth ??
        (accentColor != null || borderColor != null
            ? 1.8
            : (moduleColors != null ? 1.5 : 1.2));

    final decoration = BoxDecoration(
      color: baseFill,
      gradient: effectiveTint == null
          ? LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? [
                      const Color(0xE6213450),
                      const Color(0xCC18263B),
                    ]
                  : [
                      Colors.white.withValues(alpha: 0.94),
                      const Color(0xE6F3F7FC),
                    ],
            )
          : null,
      borderRadius: radius,
      border: customBorder ??
          Border.all(
            color: resolvedBorderColor,
            width: resolvedBorderWidth,
          ),
      boxShadow: [
        BoxShadow(
          color: (effectiveAccent ?? RawajColors.navy)
              .withValues(alpha: isDark ? 0.22 : 0.08),
          blurRadius: 14,
          offset: const Offset(0, 4),
        ),
      ],
    );

    final innerBody = Material(
      type: MaterialType.transparency,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: onTap != null
          ? InkWell(
              borderRadius: radius,
              onTap: onTap,
              child: Padding(
                padding: padding,
                child: child,
              ),
            )
          : Padding(
              padding: padding,
              child: child,
            ),
    );

    Widget content = Container(
      decoration: decoration,
      child: innerBody,
    );

    if (useBlur) {
      content = ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: content,
        ),
      );
    }

    if (margin != null) {
      return Padding(padding: margin!, child: content);
    }
    return content;
  }
}

/// Top Glass Application Header with User Profile, Active Branch, Date/Time & Brand Mark.
class RawajGlassHeader extends StatelessWidget {
  final String userFullName;
  final String roleLabel;
  final String companyName;
  final String branchName;
  final String formattedDateTime;
  final VoidCallback? onHomeTap;
  final VoidCallback? onSwitchBranchTap;
  final VoidCallback? onLogoutTap;
  final Widget? trailingAction;

  const RawajGlassHeader({
    super.key,
    this.userFullName = '',
    required this.roleLabel,
    required this.companyName,
    required this.branchName,
    required this.formattedDateTime,
    this.onHomeTap,
    this.onSwitchBranchTap,
    this.onLogoutTap,
    this.trailingAction,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final isCompact = maxW < 520;
        final isVeryCompact = maxW < 360;

        final primaryTitle = companyName.isNotEmpty
            ? companyName
            : (branchName.isNotEmpty ? branchName : 'RAWAJ ERP');
        final subtitleParts = [
          if (branchName.isNotEmpty) branchName,
          if (roleLabel.isNotEmpty) roleLabel,
        ].join(' · ');

        return RawajGlassCard(
          useBlur: true,
          module: RawajModule.branches,
          borderRadius: RawajRadius.lg,
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? RawajSpacing.sm : RawajSpacing.md,
            vertical: RawajSpacing.xs,
          ),
          child: Row(
            children: [
              if (!isVeryCompact) ...[
                CircleAvatar(
                  radius: isCompact ? 16 : 20,
                  backgroundColor: RawajColors.blue.withValues(alpha: 0.14),
                  child: Icon(
                    Icons.apartment_rounded,
                    color: isDark ? RawajColors.cyan : RawajColors.navy,
                    size: isCompact ? 18 : 22,
                  ),
                ),
                const SizedBox(width: RawajSpacing.xs),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      primaryTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            fontSize: isCompact ? 13.5 : null,
                          ),
                    ),
                    if (subtitleParts.isNotEmpty)
                      Text(
                        subtitleParts,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontSize: isCompact ? 11 : null,
                            ),
                      ),
                  ],
                ),
              ),

              // Zone 2: Live Date & Time (Desktop / Tablet)
              if (maxW >= 720) ...[
                const SizedBox(width: RawajSpacing.md),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.calendar_today_outlined,
                      size: 15,
                      color: isDark
                          ? RawajColors.silverBlue
                          : RawajColors.lightSecondaryText,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      formattedDateTime,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
                const SizedBox(width: RawajSpacing.md),
                Container(
                  width: 1,
                  height: 28,
                  color: Theme.of(context).dividerColor,
                ),
                const SizedBox(width: RawajSpacing.md),
              ],

              // Zone 3: Optional Actions & Brand Logo
              if (trailingAction != null && !isVeryCompact) ...[
                Flexible(
                  flex: 0,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: maxW * (maxW >= 640 ? 0.38 : 0.34),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: trailingAction!,
                    ),
                  ),
                ),
                const SizedBox(width: RawajSpacing.xs),
              ],
              if (onLogoutTap != null) ...[
                IconButton(
                  tooltip: 'تسجيل الخروج',
                  visualDensity: VisualDensity.compact,
                  onPressed: onLogoutTap,
                  icon: const Icon(Icons.logout_rounded, size: 20),
                ),
              ],
              if (!isVeryCompact)
                InkWell(
                  onTap: onHomeTap,
                  borderRadius: RawajRadius.circularSm,
                  child: RawajLogo(
                    size: isCompact ? 30 : 38,
                    showWordmark: maxW >= 640,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Primary CTA Button in RAWAJ Navy/Blue gradient.
class RawajPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool isLoading;
  final bool isExpanded;
  final Color? backgroundColor;

  const RawajPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
    this.isExpanded = false,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final bg = backgroundColor ?? RawajColors.navy;
    final btn = FilledButton(
      onPressed: isLoading ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: Colors.white,
        minimumSize: const Size(72, RawajSpacing.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: RawajSpacing.md,
          vertical: 11,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: RawajRadius.circularSm,
        ),
      ),
      child: isLoading
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: Colors.white,
              ),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18),
                  const SizedBox(width: 8),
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
            ),
    );

    return isExpanded ? SizedBox(width: double.infinity, child: btn) : btn;
  }
}

/// Secondary / Outlined Glass Button.
class RawajSecondaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool isLoading;
  final bool isExpanded;

  const RawajSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
    this.isExpanded = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final btn = OutlinedButton(
      onPressed: isLoading ? null : onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor:
            isDark ? RawajColors.darkPrimaryText : RawajColors.navy,
        backgroundColor: isDark
            ? RawajColors.darkSurface.withValues(alpha: 0.7)
            : Colors.white.withValues(alpha: 0.85),
        side: BorderSide(
          color: isDark ? RawajColors.darkBorder : RawajColors.silverBlue,
        ),
        minimumSize: const Size(72, RawajSpacing.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: RawajSpacing.md,
          vertical: 11,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: RawajRadius.circularSm,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18),
            const SizedBox(width: 8),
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
      ),
    );

    return isExpanded ? SizedBox(width: double.infinity, child: btn) : btn;
  }
}

/// Search Input with rounded pill/glass styling matching the RAWAJ reference screens.
class RawajSearchField extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final IconData prefixIcon;

  const RawajSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.prefixIcon = Icons.search_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return TextField(
      controller: controller,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        hintText: hintText,
        prefixIcon: Icon(
          prefixIcon,
          size: 20,
          color: isDark ? RawajColors.silverBlue : RawajColors.navy,
        ),
        suffixIcon: controller.text.isNotEmpty && onClear != null
            ? IconButton(
                onPressed: onClear,
                icon: const Icon(Icons.close_rounded, size: 18),
              )
            : null,
        filled: true,
        fillColor: isDark
            ? RawajColors.darkSurface.withValues(alpha: 0.9)
            : Colors.white.withValues(alpha: 0.92),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: RawajSpacing.md,
          vertical: 11,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(RawajRadius.pill),
          borderSide: BorderSide(
            color: isDark ? RawajColors.darkBorder : RawajColors.lightBorder,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(RawajRadius.pill),
          borderSide: BorderSide(
            color: isDark ? RawajColors.darkBorder : RawajColors.lightBorder,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(RawajRadius.pill),
          borderSide: const BorderSide(color: RawajColors.blue, width: 1.5),
        ),
      ),
    );
  }
}

/// Interactive Filter Pill / Segmented Category Button (e.g., مشروبات، بن، حلويات).
class RawajCategoryPill extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? accentColor;

  const RawajCategoryPill({
    super.key,
    required this.label,
    bool? isSelected,
    bool? selected,
    required this.onTap,
    this.icon,
    this.accentColor,
  }) : isSelected = isSelected ?? selected ?? false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeBg = accentColor ?? RawajColors.navy;
    final idleBorder = accentColor != null
        ? accentColor!.withValues(alpha: isDark ? 0.65 : 0.55)
        : (isDark ? RawajColors.darkBorder : RawajColors.lightBorder);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(RawajRadius.pill),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? activeBg
                : (isDark
                    ? RawajColors.darkSurface.withValues(alpha: 0.78)
                    : Colors.white.withValues(alpha: 0.90)),
            borderRadius: BorderRadius.circular(RawajRadius.pill),
            border: Border.all(
              color: isSelected ? activeBg : idleBorder,
              width: accentColor != null ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (accentColor != null && !isSelected) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: accentColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 16,
                  color: isSelected
                      ? Colors.white
                      : (accentColor ??
                          (isDark
                              ? RawajColors.darkPrimaryText
                              : RawajColors.navy)),
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: isSelected
                        ? Colors.white
                        : (isDark
                            ? RawajColors.darkPrimaryText
                            : RawajColors.lightPrimaryText),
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

/// Home Dashboard Module Launcher Card matching the 8-card grid in the RAWAJ reference image.
/// Uses FittedBox + LayoutBuilder so it adapts to ANY cell height/width with zero overflow.
class RawajDashboardCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData icon;
  final VoidCallback onTap;
  final Color? iconColor;
  final RawajModule? module;

  const RawajDashboardCard({
    super.key,
    required this.title,
    required this.icon,
    required this.onTap,
    this.subtitle,
    this.iconColor,
    this.module,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette =
        module != null ? RawajModulePalette.of(module!, isDark: isDark) : null;
    final effectiveIconColor =
        iconColor ?? palette?.accent ?? (isDark ? RawajColors.cyan : RawajColors.navy);

    return RawajGlassCard(
      onTap: onTap,
      module: module,
      accentColor: iconColor,
      borderRadius: RawajRadius.lg,
      padding: const EdgeInsets.symmetric(
        horizontal: RawajSpacing.sm,
        vertical: RawajSpacing.xs,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cardW =
              constraints.maxWidth.isFinite ? constraints.maxWidth : 180.0;
          return Stack(
            children: [
              Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.center,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: cardW > 24 ? cardW - 8 : 160,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: effectiveIconColor.withValues(alpha: 0.10),
                            borderRadius: RawajRadius.circularMd,
                          ),
                          child: Icon(
                            icon,
                            size: 26,
                            color: effectiveIconColor,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                bottom: 0,
                end: 0,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: isDark
                        ? RawajColors.darkBorder.withValues(alpha: 0.6)
                        : Colors.white.withValues(alpha: 0.9),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 14,
                    color: isDark ? RawajColors.silverBlue : RawajColors.navy,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Semantic Status Text / Indicator with icon + text (never signaling state by color alone).
class RawajStatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const RawajStatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

/// 4-Icon Floating Bottom Navigation Dock for Mobile & Tablet viewports.
class RawajFloatingDock extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final List<({IconData icon, String label})> items;

  const RawajFloatingDock({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(RawajRadius.pill),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: Container(
                  height: 60,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: isDark
                        ? RawajColors.darkSurface.withValues(alpha: 0.86)
                        : RawajColors.silverBlue.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(RawajRadius.pill),
                    border: Border.all(
                      color: isDark
                          ? RawajColors.darkSpecularBorder
                          : Colors.white.withValues(alpha: 0.85),
                      width: 1.4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: RawajColors.navy.withValues(alpha: 0.16),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      for (int i = 0; i < items.length; i++)
                        _DockButton(
                          icon: items[i].icon,
                          tooltip: items[i].label,
                          isSelected: i == selectedIndex,
                          onTap: () => onSelect(i),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool isSelected;
  final VoidCallback onTap;

  const _DockButton({
    required this.icon,
    required this.tooltip,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: isSelected ? 48 : 42,
          height: isSelected ? 48 : 42,
          decoration: BoxDecoration(
            color: isSelected ? RawajColors.navy : Colors.transparent,
            shape: BoxShape.circle,
            border: isSelected
                ? Border.all(color: Colors.white.withValues(alpha: 0.8), width: 1.5)
                : null,
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: RawajColors.navy.withValues(alpha: 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Icon(
            icon,
            size: 23,
            color: isSelected
                ? Colors.white
                : (isDark ? RawajColors.silverBlue : RawajColors.navy),
          ),
        ),
      ),
    );
  }
}

/// Reusable Dropdown selector with RAWAJ label and glass border styling.
class RawajDropdown<T> extends StatelessWidget {
  final String label;
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final IconData? prefixIcon;

  const RawajDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.prefixIcon,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label.isNotEmpty) ...[
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 6),
        ],
        DropdownButtonFormField<T>(
          key: ValueKey<T?>(value),
          initialValue: value,
          isExpanded: true,
          items: items,
          onChanged: onChanged,
          decoration: InputDecoration(
            prefixIcon: prefixIcon != null ? Icon(prefixIcon, size: 19) : null,
            isDense: true,
          ),
        ),
      ],
    );
  }
}

/// Reusable Date / Date-Range trigger button with RAWAJ glass styling.
class RawajDatePicker extends StatelessWidget {
  final String label;
  final String formattedValue;
  final VoidCallback onTap;
  final IconData icon;

  const RawajDatePicker({
    super.key,
    required this.label,
    required this.formattedValue,
    required this.onTap,
    this.icon = Icons.calendar_month_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: RawajRadius.circularSm,
      child: Container(
        constraints: const BoxConstraints(minHeight: RawajSpacing.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: RawajSpacing.md,
          vertical: 8,
        ),
        decoration: BoxDecoration(
          color: isDark ? RawajColors.darkSurface : Colors.white,
          borderRadius: RawajRadius.circularSm,
          border: Border.all(
            color: isDark ? RawajColors.darkBorder : RawajColors.lightBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 18,
              color: isDark ? RawajColors.cyan : RawajColors.navy,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (label.isNotEmpty)
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontSize: 11,
                          ),
                    ),
                  Text(
                    formattedValue,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Helper for displaying a frosted RAWAJ modal bottom sheet.
abstract final class RawajBottomSheet {
  static Future<T?> show<T>({
    required BuildContext context,
    required String title,
    required Widget child,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? RawajColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(RawajRadius.xl),
        ),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            left: RawajSpacing.lg,
            right: RawajSpacing.lg,
            top: RawajSpacing.md,
            bottom: MediaQuery.viewInsetsOf(ctx).bottom + RawajSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).dividerColor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: RawajSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const Divider(),
              const SizedBox(height: RawajSpacing.sm),
              Flexible(child: SingleChildScrollView(child: child)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Connectivity-aware, double-tap-locked refresh button for RAWAJ headers & TopBars.
class RawajRefreshButton extends StatefulWidget {
  final Future<RefreshOutcome> Function()? onRefreshWithOutcome;
  final Future<void> Function()? onRefresh;
  final String tooltip;
  final String label;
  final bool compact;
  final Color? accentColor;

  const RawajRefreshButton({
    super.key,
    this.onRefreshWithOutcome,
    this.onRefresh,
    this.tooltip = 'تحديث بيانات الصفحة',
    this.label = 'تحديث',
    this.compact = false,
    this.accentColor,
  }) : assert(
          onRefreshWithOutcome != null || onRefresh != null,
          'Provide either onRefreshWithOutcome or onRefresh.',
        );

  @override
  State<RawajRefreshButton> createState() => _RawajRefreshButtonState();
}

class _RawajRefreshButtonState extends State<RawajRefreshButton> {
  bool _isRefreshing = false;

  Future<void> _handlePressed() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      RefreshOutcome outcome;
      if (widget.onRefreshWithOutcome != null) {
        outcome = await widget.onRefreshWithOutcome!();
      } else {
        await widget.onRefresh!();
        outcome = const RefreshOutcome(
          localReloadSucceeded: true,
          connectivityStatus: RefreshConnectivityStatus.onlineLocalOnly,
          messageAr: 'تم تحديث بيانات الصفحة بنجاح.',
        );
      }

      if (!mounted) return;
      final bg = !outcome.localReloadSucceeded
          ? RawajColors.danger
          : (outcome.isOffline ? RawajColors.warning : RawajColors.success);
      final icon = !outcome.localReloadSucceeded
          ? Icons.error_outline_rounded
          : (outcome.isOffline
              ? Icons.cloud_off_rounded
              : Icons.check_circle_outline_rounded);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: bg,
            duration: const Duration(seconds: 3),
            content: Row(
              children: [
                Icon(icon, color: Colors.white, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    outcome.messageAr,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: RawajColors.danger,
            content: Text('تعذر تحديث البيانات: $e'),
          ),
        );
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = widget.accentColor ??
        (isDark ? RawajColors.cyan : RawajColors.navy);

    if (widget.compact) {
      return Tooltip(
        message: _isRefreshing ? 'جاري التحديث...' : widget.tooltip,
        child: Material(
          color: fg.withValues(alpha: isDark ? 0.16 : 0.09),
          borderRadius: RawajRadius.circularSm,
          child: InkWell(
            onTap: _isRefreshing ? null : _handlePressed,
            borderRadius: RawajRadius.circularSm,
            child: Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: RawajRadius.circularSm,
                border: Border.all(
                  color: fg.withValues(alpha: 0.35),
                ),
              ),
              child: _isRefreshing
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: fg,
                      ),
                    )
                  : Icon(Icons.refresh_rounded, size: 19, color: fg),
            ),
          ),
        ),
      );
    }

    return Tooltip(
      message: _isRefreshing ? 'جاري التحديث...' : widget.tooltip,
      child: OutlinedButton.icon(
        onPressed: _isRefreshing ? null : _handlePressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: fg,
          backgroundColor: fg.withValues(alpha: isDark ? 0.14 : 0.07),
          side: BorderSide(color: fg.withValues(alpha: 0.38)),
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          shape: RoundedRectangleBorder(
            borderRadius: RawajRadius.circularSm,
          ),
        ),
        icon: _isRefreshing
            ? SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: fg,
                ),
              )
            : const Icon(Icons.refresh_rounded, size: 18),
        label: Text(
          _isRefreshing ? 'جاري التحديث...' : widget.label,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

/// Module-level Header Bar matching the top bars in the RAWAJ POS, Warehouse, and Restaurant views.
class RawajAppBar extends StatelessWidget {
  final String title;
  final IconData icon;
  final VoidCallback? onHomeTap;
  final List<Widget> actions;
  final RawajModule? module;
  final Future<RefreshOutcome> Function()? onRefreshWithOutcome;
  final Future<void> Function()? onRefresh;

  const RawajAppBar({
    super.key,
    required this.title,
    required this.icon,
    this.onHomeTap,
    this.actions = const [],
    this.module,
    this.onRefreshWithOutcome,
    this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette =
        module != null ? RawajModulePalette.of(module!, isDark: isDark) : null;
    final effectiveAccent =
        palette?.accent ?? (isDark ? RawajColors.cyan : RawajColors.navy);

    final effectiveActions = <Widget>[
      if (onRefreshWithOutcome != null || onRefresh != null) ...[
        RawajRefreshButton(
          onRefreshWithOutcome: onRefreshWithOutcome,
          onRefresh: onRefresh,
          accentColor: effectiveAccent,
        ),
        if (actions.isNotEmpty) const SizedBox(width: 6),
      ],
      ...actions,
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final isCompact = maxW < 640;

        final titleRow = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (onHomeTap != null) ...[
              InkWell(
                onTap: onHomeTap,
                customBorder: const CircleBorder(),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: isDark
                        ? RawajColors.darkBorder.withValues(alpha: 0.5)
                        : Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: effectiveAccent.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Icon(
                    Icons.home_outlined,
                    size: 19,
                    color: effectiveAccent,
                  ),
                ),
              ),
              const SizedBox(width: RawajSpacing.sm),
            ],
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: effectiveAccent.withValues(alpha: 0.12),
                borderRadius: RawajRadius.circularSm,
              ),
              child: Icon(
                icon,
                size: 20,
                color: effectiveAccent,
              ),
            ),
            const SizedBox(width: RawajSpacing.xs),
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontSize: isCompact ? 15.5 : null,
                    ),
              ),
            ),
          ],
        );

        return RawajGlassCard(
          useBlur: true,
          module: module,
          borderRadius: RawajRadius.lg,
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? RawajSpacing.sm : RawajSpacing.md,
            vertical: RawajSpacing.xs,
          ),
          child: isCompact && effectiveActions.isNotEmpty
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(child: titleRow),
                        const RawajLogo(size: 28, showWordmark: false),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (int i = 0; i < effectiveActions.length; i++) ...[
                            if (i > 0) const SizedBox(width: 6),
                            effectiveActions[i],
                          ],
                        ],
                      ),
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: titleRow),
                    if (effectiveActions.isNotEmpty)
                      Flexible(
                        flex: 0,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: effectiveActions,
                          ),
                        ),
                      ),
                    if (maxW >= 540) ...[
                      const SizedBox(width: RawajSpacing.sm),
                      RawajLogo(
                        size: 32,
                        showWordmark: maxW >= 780,
                      ),
                    ],
                  ],
                ),
        );
      },
    );
  }
}

/// Desktop Glassmorphic Sidebar with permission-filtered module navigation.
class RawajSidebar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final bool extended;
  final String companyName;
  final String branchName;
  final List<({IconData icon, IconData selectedIcon, String label})> items;
  final VoidCallback? onToggleExtended;

  const RawajSidebar({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
    required this.extended,
    required this.companyName,
    required this.branchName,
    required this.items,
    this.onToggleExtended,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: extended ? 248 : 78,
      decoration: BoxDecoration(
        color: isDark
            ? RawajColors.darkSurface.withValues(alpha: 0.92)
            : Colors.white.withValues(alpha: 0.88),
        border: BorderDirectional(
          end: BorderSide(
            color: isDark ? RawajColors.darkBorder : RawajColors.lightBorder,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(RawajSpacing.md),
            child: extended
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: RawajLogo(size: 40, showWordmark: true),
                          ),
                          if (onToggleExtended != null)
                            IconButton(
                              tooltip: 'طي القائمة الجانبية',
                              onPressed: onToggleExtended,
                              icon: const Icon(
                                Icons.menu_open_rounded,
                                size: 20,
                              ),
                            ),
                        ],
                      ),
                      if (companyName.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          companyName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                      ],
                      if (branchName.isNotEmpty)
                        Text(
                          branchName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Center(
                        child: RawajLogo(size: 38, showWordmark: false),
                      ),
                      if (onToggleExtended != null) ...[
                        const SizedBox(height: 6),
                        IconButton(
                          tooltip: 'توسيع القائمة الجانبية',
                          onPressed: onToggleExtended,
                          icon: const Icon(Icons.menu_rounded, size: 20),
                        ),
                      ],
                    ],
                  ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(
                horizontal: RawajSpacing.xs,
                vertical: RawajSpacing.sm,
              ),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                final isSelected = index == selectedIndex;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: InkWell(
                    onTap: () => onSelect(index),
                    borderRadius: RawajRadius.circularSm,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: EdgeInsets.symmetric(
                        horizontal: extended ? 14 : 0,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? RawajColors.navy
                            : Colors.transparent,
                        borderRadius: RawajRadius.circularSm,
                      ),
                      child: extended
                          ? Row(
                              children: [
                                Icon(
                                  isSelected ? item.selectedIcon : item.icon,
                                  size: 20,
                                  color: isSelected
                                      ? Colors.white
                                      : (isDark
                                          ? RawajColors.silverBlue
                                          : RawajColors.navy),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    item.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: isSelected
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      color: isSelected
                                          ? Colors.white
                                          : (isDark
                                              ? RawajColors.darkPrimaryText
                                              : RawajColors.lightPrimaryText),
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : Tooltip(
                              message: item.label,
                              child: Center(
                                child: Icon(
                                  isSelected ? item.selectedIcon : item.icon,
                                  size: 22,
                                  color: isSelected
                                      ? Colors.white
                                      : (isDark
                                          ? RawajColors.silverBlue
                                          : RawajColors.navy),
                                ),
                              ),
                            ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}


typedef RawajNavigation = RawajSidebar;

/// High-contrast readable Data Table container for financial & inventory records.
class RawajDataTable extends StatelessWidget {
  final List<DataColumn> columns;
  final List<DataRow> rows;

  const RawajDataTable({
    super.key,
    required this.columns,
    required this.rows,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return RawajGlassCard(
      padding: EdgeInsets.zero,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowHeight: 44,
          dataRowMinHeight: 42,
          dataRowMaxHeight: 52,
          headingRowColor: WidgetStatePropertyAll(
            isDark
                ? RawajColors.navy.withValues(alpha: 0.45)
                : RawajColors.iceWhite,
          ),
          columns: columns,
          rows: rows,
        ),
      ),
    );
  }
}

/// Atmospheric gradient background wrapper for RAWAJ module screens.
class RawajBackground extends StatelessWidget {
  final Widget child;

  const RawajBackground({
    super.key,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: isDark
            ? RawajColors.darkWorkspaceGradient
            : RawajColors.lightWorkspaceGradient,
      ),
      child: child,
    );
  }
}

/// Compact inline RAWAJ brand mark and wordmark for module AppBars.
class RawajBrandHeader extends StatelessWidget {
  final bool compact;

  const RawajBrandHeader({
    super.key,
    this.compact = true,
  });

  @override
  Widget build(BuildContext context) {
    return RawajLogo(
      size: compact ? 32 : 44,
      showWordmark: true,
      showTagline: !compact,
      horizontal: compact,
    );
  }
}

