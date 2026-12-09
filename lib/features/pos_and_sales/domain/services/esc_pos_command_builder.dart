import 'dart:typed_data';

import 'package:rawaj/features/pos_and_sales/domain/services/receipt_bitmap.dart';

/// Text alignment values of the ESC/POS `ESC a n` command.
enum EscPosAlignment {
  left(0),
  center(1),
  right(2);

  const EscPosAlignment(this.commandValue);

  final int commandValue;
}

/// Encodes Dart text into the bytes of the Windows Arabic code page CP1256,
/// which is what an Arabic-capable ESC/POS printer expects in text mode.
///
/// Only bytes 0x00-0x7F and the CP1256 high half are mapped; any character the
/// code page cannot hold is replaced by `?` so a receipt never throws while a
/// customer is waiting. The mapping table is generated from the Unicode
/// consortium's CP1256.TXT.
class EscPosTextCodec {
  const EscPosTextCodec();

  /// Unicode code point to CP1256 byte, for the 0x80-0xFF range only.
  static const Map<int, int> highHalf = <int, int>{
  0x80: 0x20AC, 0x81: 0x067E, 0x82: 0x201A, 0x83: 0x0192,
  0x84: 0x201E, 0x85: 0x2026, 0x86: 0x2020, 0x87: 0x2021,
  0x88: 0x02C6, 0x89: 0x2030, 0x8A: 0x0679, 0x8B: 0x2039,
  0x8C: 0x0152, 0x8D: 0x0686, 0x8E: 0x0698, 0x8F: 0x0688,
  0x90: 0x06AF, 0x91: 0x2018, 0x92: 0x2019, 0x93: 0x201C,
  0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014,
  0x98: 0x06A9, 0x99: 0x2122, 0x9A: 0x0691, 0x9B: 0x203A,
  0x9C: 0x0153, 0x9D: 0x200C, 0x9E: 0x200D, 0x9F: 0x06BA,
  0xA1: 0x060C, 0xAA: 0x06BE, 0xBA: 0x061B, 0xBF: 0x061F,
  0xC0: 0x06C1, 0xC1: 0x0621, 0xC2: 0x0622, 0xC3: 0x0623,
  0xC4: 0x0624, 0xC5: 0x0625, 0xC6: 0x0626, 0xC7: 0x0627,
  0xC8: 0x0628, 0xC9: 0x0629, 0xCA: 0x062A, 0xCB: 0x062B,
  0xCC: 0x062C, 0xCD: 0x062D, 0xCE: 0x062E, 0xCF: 0x062F,
  0xD0: 0x0630, 0xD1: 0x0631, 0xD2: 0x0632, 0xD3: 0x0633,
  0xD4: 0x0634, 0xD5: 0x0635, 0xD6: 0x0636, 0xD8: 0x0637,
  0xD9: 0x0638, 0xDA: 0x0639, 0xDB: 0x063A, 0xDC: 0x0640,
  0xDD: 0x0641, 0xDE: 0x0642, 0xDF: 0x0643, 0xE1: 0x0644,
  0xE3: 0x0645, 0xE4: 0x0646, 0xE5: 0x0647, 0xE6: 0x0648,
  0xEC: 0x0649, 0xED: 0x064A, 0xF0: 0x064B, 0xF1: 0x064C,
  0xF2: 0x064D, 0xF3: 0x064E, 0xF5: 0x064F, 0xF6: 0x0650,
  0xF8: 0x0651, 0xFA: 0x0652, 0xFD: 0x200E, 0xFE: 0x200F,
  0xFF: 0x06D2,
  };

  /// Reverse map, built once, CP1256 byte to Unicode code point.
  static final Map<int, int> _reverse = <int, int>{
    for (final entry in highHalf.entries) entry.value: entry.key,
  };

  /// True when [text] contains a character outside printable ASCII.
  static bool needsHighHalf(String text) {
    for (final rune in text.runes) {
      if (rune < 0x20 || rune > 0x7E) return true;
    }
    return false;
  }

  /// Encodes [text]; unknown characters become `?` (0x3F).
  Uint8List encode(String text) {
    final out = Uint8List(text.runes.length);
    var index = 0;
    for (final rune in text.runes) {
      out[index++] = encodeRune(rune);
    }
    return out;
  }

  /// Encodes a single Unicode code point, or returns 0x3F when unmappable.
  int encodeRune(int rune) {
    if (rune >= 0x20 && rune <= 0x7E) return rune;
    if (rune == 0x0A) return 0x0A;
    if (rune == 0x09) return 0x09;
    return _reverse[rune] ?? 0x3F;
  }
}

/// Builds the raw ESC/POS byte stream for a receipt.
///
/// Every method appends to the same buffer, so a receipt is described top to
/// bottom and then collected once with [build]. The class has no I/O and no
/// Flutter dependency, which keeps the byte layout unit-testable.
class EscPosCommandBuilder {
  EscPosCommandBuilder({this.codec = const EscPosTextCodec()});

  final EscPosTextCodec codec;
  final BytesBuilder _buffer = BytesBuilder(copy: false);

  /// Maximum number of rows in one `GS v 0` command (the height field is a byte).
  static const int maxRasterBandHeight = 255;

  /// `ESC @` - reset the printer and clear its buffer.
  static const List<int> initializeCommand = <int>[0x1B, 0x40];

  /// `ESC p 0 25 250` - the standard drawer kick pulse (pin 2, 50 ms on, 500 ms off).
  static const List<int> cashDrawerKickCommand = <int>[
    0x1B,
    0x70,
    0x00,
    0x19,
    0xFA,
  ];

  /// `GS V 66 0` - feed the paper to the cutter and cut (ignored by printers
  /// without a cutter, which simply advance the paper).
  static const List<int> fullCutWithFeedCommand = <int>[0x1D, 0x56, 0x42, 0x00];

  /// Bytes written so far.
  int get length => _buffer.length;

  /// Returns the bytes written so far and clears the buffer.
  Uint8List build() => _buffer.takeBytes();

  void initialize() => _buffer.add(initializeCommand);

  /// `ESC a n` - set the alignment of following text lines.
  void setAlignment(EscPosAlignment alignment) {
    _buffer.add(<int>[0x1B, 0x61, alignment.commandValue]);
  }

  /// `ESC E n` - emphasise following text.
  void setBold(bool enabled) {
    _buffer.add(<int>[0x1B, 0x45, enabled ? 1 : 0]);
  }

  /// `GS ! n` - magnify following text up to 8x in each direction.
  void setCharacterSize({int widthMultiplier = 1, int heightMultiplier = 1}) {
    final width = widthMultiplier.clamp(1, 8) - 1;
    final height = heightMultiplier.clamp(1, 8) - 1;
    _buffer.add(<int>[0x1D, 0x21, (width << 4) | height]);
  }

  /// Appends [value] encoded for the printer, without a line break.
  void addText(String value) => _buffer.add(codec.encode(value));

  /// Appends [value] followed by a line feed.
  void addLine(String value) {
    addText(value);
    _buffer.addByte(0x0A);
  }

  /// `ESC d n` - feed [lines] blank lines.
  void feed(int lines) {
    _buffer.add(<int>[0x1B, 0x64, lines.clamp(0, 255)]);
  }

  /// Cuts the receipt after feeding it to the cutter.
  void cut() => _buffer.add(fullCutWithFeedCommand);

  /// Pulses the cash drawer connected to the printer's 24V cashbox port.
  void kickCashDrawer() => _buffer.add(cashDrawerKickCommand);

  /// `GS v 0` - print [bitmap] as a raster image, split into bands of at most
  /// [maxRasterBandHeight] rows because the height field is a single byte.
  void rasterImage(MonochromeBitmap bitmap) {
    for (final band in bitmap.splitIntoBands(maxRows: maxRasterBandHeight)) {
      final bytesPerRow = band.bytesPerRow;
      _buffer.add(<int>[
        0x1D,
        0x76,
        0x30,
        0x00,
        bytesPerRow & 0xFF,
        (bytesPerRow >> 8) & 0xFF,
        band.heightDots & 0xFF,
        (band.heightDots >> 8) & 0xFF,
      ]);
      for (var y = 0; y < band.heightDots; y++) {
        _buffer.add(band.rowBytes(y));
      }
    }
  }
}
