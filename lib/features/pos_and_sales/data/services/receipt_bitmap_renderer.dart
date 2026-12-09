import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:rawaj/core/theme/rawaj_design_system.dart';
import 'package:rawaj/features/pos_and_sales/data/services/logo_bitmap_converter.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/printer_settings_entity.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/receipt_bitmap.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/receipt_layout.dart';

/// Draws a [ReceiptLayout] into a 1-bit bitmap exactly [ReceiptPaperSize.dotsPerLine]
/// dots wide, ready for the ESC/POS `GS v 0` raster command.
///
/// The text is drawn by Flutter's own text engine, so Arabic is shaped and
/// ordered correctly (joined letters, right-to-left) no matter what the printer
/// firmware can do. This is the "image" Arabic mode and the default.
class ReceiptBitmapRenderer {
  const ReceiptBitmapRenderer({this.logoConverter = const LogoBitmapConverter()});

  final LogoBitmapConverter logoConverter;

  /// Dots of margin on each side.
  static const int horizontalPadding = 12;
  static const int verticalPadding = 10;

  /// Renders [layout] for the paper size and logo in [settings].
  Future<MonochromeBitmap> render({
    required ReceiptLayout layout,
    required PrinterSettingsEntity settings,
    String? logoPathOverride,
  }) async {
    final widthDots = settings.printableDots;
    final contentWidth = widthDots - horizontalPadding * 2;

    final logo = logoConverter.fromFile(
      logoPathOverride ?? settings.logoPath,
      maxWidthDots: contentWidth,
    );

    final blocks = <_RenderBlock>[];
    if (logo != null && !logo.isBlank) {
      blocks.add(_RenderBlock.image(logo));
    }
    for (final line in layout.lines) {
      if (line.isRule) {
        blocks.add(
          _RenderBlock.rule(
            height: line.style == ReceiptLineStyle.heavyDivider ? 4 : 2,
          ),
        );
        continue;
      }
      if (line.text.trim().isEmpty) continue;
      final painter = TextPainter(
        text: TextSpan(
          text: isolateNumericRuns(line.text),
          style: _styleFor(line.style),
        ),
        textDirection: TextDirection.rtl,
        textAlign: _alignFor(line.style),
        textScaler: TextScaler.noScaling,
      )..layout(
          minWidth: contentWidth.toDouble(),
          maxWidth: contentWidth.toDouble(),
        );
      blocks.add(_RenderBlock.text(painter));
    }

    const spacing = 3;
    var totalHeight = verticalPadding * 2;
    for (final block in blocks) {
      totalHeight += block.height + spacing;
    }
    if (totalHeight <= verticalPadding * 2) {
      return MonochromeBitmap.blank(
        widthDots: widthDots,
        heightDots: verticalPadding * 2,
      );
    }

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, widthDots.toDouble(), totalHeight.toDouble()),
      Paint()..color = const Color(0xFFFFFFFF),
    );

    var y = verticalPadding.toDouble();
    for (final block in blocks) {
      block.paint(
        canvas: canvas,
        top: y,
        left: horizontalPadding.toDouble(),
        width: contentWidth.toDouble(),
      );
      y += block.height + spacing;
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(widthDots, totalHeight);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    picture.dispose();
    image.dispose();
    for (final block in blocks) {
      block.dispose();
    }
    if (byteData == null) {
      return MonochromeBitmap.blank(
        widthDots: widthDots,
        heightDots: totalHeight,
      );
    }

    final rgba = byteData.buffer.asUint8List();
    final luminance = List<int>.filled(widthDots * totalHeight, 255);
    for (var row = 0; row < totalHeight; row++) {
      for (var column = 0; column < widthDots; column++) {
        final offset = (row * widthDots + column) * 4;
        // The canvas is black-on-white, so one channel is enough.
        luminance[row * widthDots + column] = rgba[offset];
      }
    }

    // Stamp the logo as hard dots so it stays crisp instead of being resampled.
    if (logo != null && !logo.isBlank) {
      final offsetX = (widthDots - logo.widthDots) ~/ 2;
      for (var row = 0; row < logo.heightDots; row++) {
        final targetRow = verticalPadding + row;
        if (targetRow >= totalHeight) break;
        for (var column = 0; column < logo.widthDots; column++) {
          final targetColumn = offsetX + column;
          if (targetColumn < 0 || targetColumn >= widthDots) continue;
          if (logo.isBlack(column, row)) {
            luminance[targetRow * widthDots + targetColumn] = 0;
          }
        }
      }
    }

    return MonochromeBitmap.fromLuminance(
      width: widthDots,
      height: totalHeight,
      luminance: luminance,
      threshold: 128,
    );
  }

  /// Numbers that carry separators (tax ids, phone numbers, dates) are wrapped
  /// in a left-to-right isolate, so `123-456-789` prints as written instead of
  /// having its groups reordered by the right-to-left paragraph.
  static final RegExp _numericRun = RegExp(r'[0-9]+(?:[-./:][0-9]+)+');

  static String isolateNumericRuns(String text) {
    return text.replaceAllMapped(
      _numericRun,
      (match) => '\u2066${match[0]}\u2069',
    );
  }

  /// Font sizes are the same on 58mm and 80mm paper: a printer dot is the same
  /// size on both, so shrinking the type for 58mm would only make the Arabic
  /// thin and hard to read. Narrow paper wraps instead.
  TextStyle _styleFor(ReceiptLineStyle style) {
    const base = TextStyle(
      fontFamily: RawajTypography.arabicFontFamily,
      fontFamilyFallback: RawajTypography.fontFallbacks,
      color: Color(0xFF000000),
      height: 1.18,
    );
    switch (style) {
      case ReceiptLineStyle.title:
        return base.copyWith(
          fontSize: 34,
          fontWeight: FontWeight.w800,
        );
      case ReceiptLineStyle.subtitle:
        return base.copyWith(
          fontSize: 24,
          fontWeight: FontWeight.w600,
        );
      case ReceiptLineStyle.meta:
        return base.copyWith(fontSize: 22);
      case ReceiptLineStyle.itemName:
        return base.copyWith(
          fontSize: 23,
          fontWeight: FontWeight.w700,
        );
      case ReceiptLineStyle.itemDetail:
        return base.copyWith(fontSize: 21);
      case ReceiptLineStyle.summary:
        return base.copyWith(fontSize: 22);
      case ReceiptLineStyle.total:
        return base.copyWith(
          fontSize: 26,
          fontWeight: FontWeight.w800,
        );
      case ReceiptLineStyle.divider:
      case ReceiptLineStyle.heavyDivider:
        return base.copyWith(fontSize: 22);
    }
  }

  TextAlign _alignFor(ReceiptLineStyle style) {
    switch (style) {
      case ReceiptLineStyle.title:
      case ReceiptLineStyle.subtitle:
        return TextAlign.center;
      case ReceiptLineStyle.divider:
      case ReceiptLineStyle.heavyDivider:
        return TextAlign.center;
      default:
        return TextAlign.right;
    }
  }
}

/// One drawn element of the receipt: a text run, a horizontal rule or the logo.
class _RenderBlock {
  _RenderBlock.text(TextPainter painter)
      : _painter = painter,
        _ruleHeight = 0,
        _logo = null;

  _RenderBlock.rule({required int height})
      : _painter = null,
        _ruleHeight = height < 1 ? 1 : height,
        _logo = null;

  _RenderBlock.image(MonochromeBitmap logo)
      : _painter = null,
        _ruleHeight = 0,
        _logo = logo;

  final TextPainter? _painter;
  final int _ruleHeight;
  final MonochromeBitmap? _logo;

  int get height {
    final painter = _painter;
    if (painter != null) return painter.height.ceil();
    final logo = _logo;
    if (logo != null) return logo.heightDots;
    return _ruleHeight;
  }

  void paint({
    required Canvas canvas,
    required double top,
    required double left,
    required double width,
  }) {
    final painter = _painter;
    if (painter != null) {
      painter.paint(canvas, Offset(left, top));
      return;
    }
    final logo = _logo;
    if (logo != null) {
      // Painted later as hard dots; reserve the space here only.
      return;
    }
    canvas.drawRect(
      Rect.fromLTWH(left, top, width, _ruleHeight.toDouble()),
      Paint()..color = const Color(0xFF000000),
    );
  }

  void dispose() {
    _painter?.dispose();
  }
}
