import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'package:rawaj/features/pos_and_sales/domain/services/receipt_bitmap.dart';

/// Turns a shop logo file into the 1-bit raster the printer wants.
///
/// Thermal paper is pure black or pure white, so a colour photo has to be
/// reduced to dots. The image is scaled down to the paper width (never wider),
/// flattened onto white when it has transparency, then either hard-thresholded
/// (crisp for logos) or error-diffused (better for photos).
class LogoBitmapConverter {
  const LogoBitmapConverter();

  /// Luminance cut-off: darker than this prints black.
  static const int defaultThreshold = 160;

  /// Reads [path] and converts it. Returns `null` when the file is missing or
  /// is not an image the decoder understands.
  MonochromeBitmap? fromFile(
    String? path, {
    required int maxWidthDots,
    int threshold = defaultThreshold,
    bool dither = false,
  }) {
    if (path == null || path.trim().isEmpty) return null;
    return fromBytes(
      _readBytes(path),
      maxWidthDots: maxWidthDots,
      threshold: threshold,
      dither: dither,
    );
  }

  /// Converts encoded image [bytes] (PNG, JPEG, BMP, GIF...).
  MonochromeBitmap? fromBytes(
    Uint8List? bytes, {
    required int maxWidthDots,
    int threshold = defaultThreshold,
    bool dither = false,
  }) {
    if (bytes == null || bytes.isEmpty) return null;
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    return fromImage(
      decoded,
      maxWidthDots: maxWidthDots,
      threshold: threshold,
      dither: dither,
    );
  }

  /// Converts an already decoded image.
  MonochromeBitmap? fromImage(
    img.Image source, {
    required int maxWidthDots,
    int threshold = defaultThreshold,
    bool dither = false,
  }) {
    if (maxWidthDots <= 0 || source.width <= 0 || source.height <= 0) {
      return null;
    }
    var work = source;
    if (work.width > maxWidthDots) {
      work = img.copyResize(
        work,
        width: maxWidthDots,
        maintainAspect: true,
        interpolation: img.Interpolation.average,
      );
    }
    if (work.width <= 0 || work.height <= 0) return null;

    final luminance = List<int>.filled(work.width * work.height, 255);
    for (var y = 0; y < work.height; y++) {
      for (var x = 0; x < work.width; x++) {
        final pixel = work.getPixel(x, y);
        final alpha = pixel.a / 255.0;
        final grey = 0.299 * pixel.r + 0.587 * pixel.g + 0.114 * pixel.b;
        // Transparent pixels are paper, so blend towards white.
        luminance[y * work.width + x] = (grey * alpha + 255 * (1 - alpha)).round();
      }
    }

    final grid = dither
        ? _floydSteinberg(luminance, work.width, work.height, threshold)
        : luminance;

    return MonochromeBitmap.fromLuminance(
      width: work.width,
      height: work.height,
      luminance: grid,
      threshold: dither ? 127 : threshold,
    );
  }

  Uint8List? _readBytes(String path) {
    try {
      final file = File(path);
      if (!file.existsSync()) return null;
      return file.readAsBytesSync();
    } on Object {
      return null;
    }
  }

  /// Floyd-Steinberg error diffusion, used when a photo is printed.
  List<int> _floydSteinberg(
    List<int> source,
    int width,
    int height,
    int threshold,
  ) {
    final work = List<double>.from(source.map((value) => value.toDouble()));
    final out = List<int>.filled(source.length, 255);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final index = y * width + x;
        final oldValue = work[index];
        final isBlack = oldValue <= threshold;
        out[index] = isBlack ? 0 : 255;
        final error = oldValue - (isBlack ? 0 : 255);
        if (x + 1 < width) {
          work[index + 1] += error * 7 / 16;
        }
        if (y + 1 < height) {
          final below = index + width;
          if (x > 0) work[below - 1] += error * 3 / 16;
          work[below] += error * 5 / 16;
          if (x + 1 < width) work[below + 1] += error * 1 / 16;
        }
      }
    }
    return out;
  }
}
