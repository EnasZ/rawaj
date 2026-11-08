import 'package:flutter/material.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';

/// Unified Design Tokens for RAWAJ ERP (backward-compatible with all BizFlow screens).
/// Includes all color, spacing, and radius constants required across all modules.
abstract final class BizDesignTokens {
  // Light Mode Palette (RAWAJ Ice White & Navy)
  static const Color canvasLight = RawajColors.lightBackground;
  static const Color surfaceLight = RawajColors.lightSurface;
  static const Color surfaceSubtleLight = RawajColors.iceWhite;
  static const Color borderLight = RawajColors.lightBorder;
  static const Color textPrimaryLight = RawajColors.lightPrimaryText;
  static const Color textSecondaryLight = RawajColors.lightSecondaryText;
  static const Color textMutedLight = Color(0xFF7C8DA3);

  // Dark Mode Palette (RAWAJ Deep Navy)
  static const Color canvasDark = RawajColors.darkBackground;
  static const Color surfaceDark = RawajColors.darkSurface;
  static const Color surfaceSubtleDark = Color(0xFF233652);
  static const Color borderDark = RawajColors.darkBorder;
  static const Color textPrimaryDark = RawajColors.darkPrimaryText;
  static const Color textSecondaryDark = RawajColors.darkSecondaryText;

  // Brand & Semantic Status Colors
  static const Color primaryAccent = RawajColors.navy;
  static const Color primaryAccentDark = RawajColors.cyan;
  static const Color primaryBlue = RawajColors.blue;
  static const Color accentCyan = RawajColors.cyan;
  static const Color silverBlue = RawajColors.silverBlue;
  static const Color successGreen = RawajColors.success;
  static const Color emeraldGreen = RawajColors.success;
  static const Color successEmerald = RawajColors.success;
  static const Color warningAmber = RawajColors.warning;
  static const Color amberWarning = RawajColors.warning;
  static const Color dangerCrimson = RawajColors.danger;
  static const Color crimsonRed = RawajColors.danger;
  static const Color slate400 = Color(0xFF94A3B8);
  static const Color slate500 = Color(0xFF64748B);

  // Spacing Scale
  static const double spaceXs = RawajSpacing.xxs;
  static const double spaceSm = RawajSpacing.xs;
  static const double spaceMd = RawajSpacing.md;
  static const double spaceLg = RawajSpacing.lg;
  static const double spaceXl = RawajSpacing.xl;

  // Aliases for legacy DesignTokens.spacing* references
  static const double spacingXs = spaceXs;
  static const double spacingSm = spaceSm;
  static const double spacingMd = spaceMd;
  static const double spacingLg = spaceLg;
  static const double spacingXl = spaceXl;

  // Border Radius Scale
  static const double radiusSm = RawajRadius.xs;
  static const double radiusMd = RawajRadius.sm;
  static const double radiusLg = RawajRadius.md;

  // Minimum interactive touch target height for POS & Tablet accuracy
  static const double minControlHeight = RawajSpacing.minTouchTarget;
}

typedef DesignTokens = BizDesignTokens;
