import 'dart:convert';
import 'dart:io' show ZLibEncoder;
import 'dart:typed_data';

import 'package:rawaj/features/pos_and_sales/domain/services/receipt_bitmap.dart';

/// Writes a one-page PDF holding a single monochrome image.
///
/// The delivery receipt is drawn by Flutter into a [MonochromeBitmap] (the same
/// raster the thermal printer gets, so Arabic is shaped by Flutter and not by
/// any PDF font), and this class wraps those dots in a minimal, valid PDF 1.4
/// file: one page sized to the paper, one 1-bit DeviceGray image, FlateDecode
/// compressed. No third-party package, and nothing in it depends on Flutter, so
/// the byte layout can be checked in a unit test.
abstract final class SimplePdfWriter {
  /// Dots per inch of a 203 dpi thermal head, used to turn dots into PDF points
  /// (72 points to the inch) so the page comes out at its real paper size.
  static const double defaultDpi = 203.0;

  /// Builds a PDF whose single page is [bitmap], scaled at [dpi].
  static Uint8List fromMonochromeBitmap({
    required MonochromeBitmap bitmap,
    double dpi = defaultDpi,
    String title = 'RAWAJ delivery receipt',
  }) {
    assert(bitmap.widthDots > 0, 'a PDF page needs a width');
    final safeDpi = dpi <= 0 ? defaultDpi : dpi;
    final widthPt = _number(bitmap.widthDots / safeDpi * 72);
    final heightPt = _number(bitmap.heightDots / safeDpi * 72);

    // One bit per dot, rows padded to whole bytes: exactly how the bitmap is
    // already packed, so the rows concatenate into a valid DeviceGray image.
    final raw = BytesBuilder(copy: false);
    for (var y = 0; y < bitmap.heightDots; y++) {
      raw.add(bitmap.rowBytes(y));
    }
    final imageData = Uint8List.fromList(
      ZLibEncoder(level: 6).convert(raw.toBytes()),
    );

    final content = ascii.encode(
      'q\n$widthPt 0 0 $heightPt 0 0 cm\n/Im0 Do\nQ\n',
    );

    final out = BytesBuilder(copy: false);
    final offsets = <int>[];

    void writeAscii(String value) => out.add(ascii.encode(value));

    void writeObject(int number, List<int> body, {bool stream = false}) {
      offsets.add(out.length);
      writeAscii('$number 0 obj\n');
      if (stream) {
        writeAscii('<< /Length ${body.length} >>\nstream\n');
        out.add(body);
        writeAscii('\nendstream\n');
      } else {
        out.add(body);
        writeAscii('\n');
      }
      writeAscii('endobj\n');
    }

    writeAscii('%PDF-1.4\n');
    // Marks the file as binary for tools that sniff the first bytes.
    out.add(const <int>[0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]);

    writeObject(
      1,
      ascii.encode('<< /Type /Catalog /Pages 2 0 R >>'),
    );
    writeObject(
      2,
      ascii.encode('<< /Type /Pages /Kids [3 0 R] /Count 1 >>'),
    );
    writeObject(
      3,
      ascii.encode(
        '<< /Type /Page /Parent 2 0 R '
        '/MediaBox [0 0 $widthPt $heightPt] '
        '/Resources << /XObject << /Im0 4 0 R >> >> '
        '/Contents 5 0 R >>',
      ),
    );
    // Decode [1 0] flips the 1-bit samples: in the PDF a 1 sample is white,
    // while in the printer raster a 1 bit is a black dot.
    writeObject(
      4,
      <int>[
        ...ascii.encode(
          '<< /Type /XObject /Subtype /Image '
          '/Width ${bitmap.widthDots} /Height ${bitmap.heightDots} '
          '/ColorSpace /DeviceGray /BitsPerComponent 1 /Decode [1 0] '
          '/Filter /FlateDecode /Length ${imageData.length} >>\nstream\n',
        ),
        ...imageData,
        ...ascii.encode('\nendstream'),
      ],
    );
    writeObject(5, content, stream: true);
    writeObject(
      6,
      ascii.encode(
        '<< /Title (${_escapeAsciiText(title)}) /Producer (RAWAJ) >>',
      ),
    );

    final xrefOffset = out.length;
    writeAscii('xref\n0 7\n');
    writeAscii('0000000000 65535 f \n');
    for (final offset in offsets) {
      writeAscii('${offset.toString().padLeft(10, '0')} 00000 n \n');
    }
    writeAscii(
      'trailer\n<< /Size 7 /Root 1 0 R /Info 6 0 R >>\n'
      'startxref\n$xrefOffset\n%%EOF\n',
    );

    return out.toBytes();
  }

  /// Trims a double to at most two decimals and never prints `1e+3` style
  /// exponents, which PDF readers do not accept.
  static String _number(double value) {
    final text = value.toStringAsFixed(2);
    if (text.contains('.') && text.endsWith('0')) {
      return text.substring(0, text.length - 1);
    }
    return text;
  }

  /// PDF literal strings are 7-bit; keep the title plain and balanced.
  static String _escapeAsciiText(String raw) {
    final buffer = StringBuffer();
    for (final unit in raw.codeUnits) {
      if (unit == 0x28 || unit == 0x29 || unit == 0x5C) {
        buffer.write(r'\');
        buffer.writeCharCode(unit);
      } else if (unit >= 0x20 && unit <= 0x7E) {
        buffer.writeCharCode(unit);
      }
    }
    final text = buffer.toString();
    return text.isEmpty ? 'RAWAJ' : text;
  }
}
