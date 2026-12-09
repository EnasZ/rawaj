import 'dart:typed_data';

/// A 1-bit monochrome raster used by the ESC/POS `GS v 0` raster image command.
///
/// One bit per dot, packed most-significant-bit first: bit 7 of byte 0 is the
/// left-most dot of the row, and each row is padded to a whole byte. This is
/// exactly the layout the printer expects, so the bytes can be written to the
/// spooler without any further conversion.
class MonochromeBitmap {
  MonochromeBitmap({
    required this.widthDots,
    required this.heightDots,
    required List<Uint8List> rows,
  })  : assert(widthDots > 0, 'width must be positive'),
        assert(heightDots >= 0, 'height must not be negative'),
        assert(rows.length == heightDots, 'row count must match height'),
        assert(
          rows.every((row) => row.length == ((widthDots + 7) >> 3)),
          'every row must hold (widthDots + 7) ~/ 8 bytes',
        ),
        _rows = rows;

  /// Width of the image in printer dots.
  final int widthDots;

  /// Height of the image in printer dots (one dot per row).
  final int heightDots;

  final List<Uint8List> _rows;

  /// Bytes needed for one row, rounded up to a whole byte.
  int get bytesPerRow => (widthDots + 7) >> 3;

  /// The packed bytes of row [y] (bit 7 = left-most dot).
  Uint8List rowBytes(int y) => _rows[y];

  /// True when the dot at ([x], [y]) prints black.
  bool isBlack(int x, int y) {
    if (x < 0 || x >= widthDots || y < 0 || y >= heightDots) return false;
    final byte = _rows[y][x >> 3];
    return (byte & (0x80 >> (x & 7))) != 0;
  }

  /// Number of black dots, used to tell a blank render from a real one.
  int get blackDotCount {
    var total = 0;
    for (final row in _rows) {
      for (final byte in row) {
        var value = byte;
        while (value != 0) {
          total += value & 1;
          value >>= 1;
        }
      }
    }
    return total;
  }

  bool get isBlank => blackDotCount == 0;

  /// Builds a bitmap from one luminance value per dot (`0` = black,
  /// `255` = white), row-major, [width] dots per row.
  ///
  /// Dots at or below [threshold] become black.
  factory MonochromeBitmap.fromLuminance({
    required int width,
    required int height,
    required List<int> luminance,
    int threshold = 128,
  }) {
    assert(luminance.length == width * height, 'one luminance value per dot');
    final bytesPerRow = (width + 7) >> 3;
    final rows = <Uint8List>[];
    for (var y = 0; y < height; y++) {
      final row = Uint8List(bytesPerRow);
      final rowStart = y * width;
      for (var x = 0; x < width; x++) {
        if (luminance[rowStart + x] <= threshold) {
          row[x >> 3] |= 0x80 >> (x & 7);
        }
      }
      rows.add(row);
    }
    return MonochromeBitmap(
      widthDots: width,
      heightDots: height,
      rows: rows,
    );
  }

  /// A completely white bitmap of the given size.
  factory MonochromeBitmap.blank({
    required int widthDots,
    required int heightDots,
  }) {
    final bytesPerRow = (widthDots + 7) >> 3;
    return MonochromeBitmap(
      widthDots: widthDots,
      heightDots: heightDots,
      rows: List<Uint8List>.generate(
        heightDots,
        (_) => Uint8List(bytesPerRow),
      ),
    );
  }

  /// Splits the bitmap into horizontal bands of at most [maxRows] rows, because
  /// the `GS v 0` height field is a single byte (1..255) per command.
  List<MonochromeBitmap> splitIntoBands({int maxRows = 255}) {
    assert(maxRows > 0 && maxRows <= 255, 'a band must fit one byte of rows');
    if (heightDots == 0) return const [];
    final bands = <MonochromeBitmap>[];
    for (var start = 0; start < heightDots; start += maxRows) {
      final end = (start + maxRows < heightDots) ? start + maxRows : heightDots;
      bands.add(
        MonochromeBitmap(
          widthDots: widthDots,
          heightDots: end - start,
          rows: _rows.sublist(start, end),
        ),
      );
    }
    return bands;
  }
}
