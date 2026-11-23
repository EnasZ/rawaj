import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/features/electronic_scale/domain/entities/scale_entities.dart';

/// Parsed result of an EAN-13 weight-embedded scale barcode (Prefix 20..29).
class ParsedWeightBarcode {
  const ParsedWeightBarcode({
    required this.rawBarcode,
    required this.prefix,
    required this.pluItemCode,
    required this.weightInGrams,
    required this.weightKgScaled,
    required this.isValidChecksum,
  });

  final String rawBarcode;
  final String prefix;
  final String pluItemCode;
  final int weightInGrams;
  final int weightKgScaled;
  final bool isValidChecksum;
}

/// Deterministic hardware protocol parser for commercial retail & supermarket scales.
/// Supports Mettler Toledo MT-SICS, CAS AD/PD-II/PR-II, Dibal/Avery Generic ASCII,
/// and EAN-13 weight-embedded barcodes.
abstract final class ScaleProtocolParser {
  /// Parses a raw ASCII frame from a serial port, TCP socket, or Bluetooth SPP stream.
  static ScaleReading parseFrame({
    required String rawFrame,
    required ScaleProtocolType protocol,
    required int timestampEpochMs,
    bool isMockHardware = false,
    int tareWeightGrams = 0,
  }) {
    final cleaned = rawFrame
        .replaceAll('\r', '')
        .replaceAll('\n', '')
        .replaceAll('\u0002', '') // STX
        .replaceAll('\u0003', '') // ETX
        .trim();

    final readingId = 'scale-rd-$timestampEpochMs-${cleaned.hashCode.abs()}';

    if (cleaned.isEmpty) {
      return ScaleReading(
        readingId: readingId,
        rawFrame: rawFrame,
        weightInGrams: 0,
        weightKgScaled: 0,
        displayUnit: ScaleMeasurementUnit.kilogram,
        status: ScaleReadingStatus.malformedFrame,
        isStable: false,
        isMockHardware: isMockHardware,
        capturedAtEpochMs: timestampEpochMs,
        protocolUsed: protocol,
        errorMessageAr: 'إطار بيانات فارغ من الميزان.',
      );
    }

    switch (protocol) {
      case ScaleProtocolType.mettlerToledoSics:
        return _parseMettlerToledoSics(
          cleaned: cleaned,
          rawFrame: rawFrame,
          readingId: readingId,
          timestampEpochMs: timestampEpochMs,
          isMockHardware: isMockHardware,
          tareWeightGrams: tareWeightGrams,
        );
      case ScaleProtocolType.casStandardAscii:
        return _parseCasAscii(
          cleaned: cleaned,
          rawFrame: rawFrame,
          readingId: readingId,
          timestampEpochMs: timestampEpochMs,
          isMockHardware: isMockHardware,
          tareWeightGrams: tareWeightGrams,
        );
      case ScaleProtocolType.dibalAveryGenericAscii:
        return _parseGenericAscii(
          cleaned: cleaned,
          rawFrame: rawFrame,
          readingId: readingId,
          timestampEpochMs: timestampEpochMs,
          isMockHardware: isMockHardware,
          tareWeightGrams: tareWeightGrams,
          protocol: protocol,
        );
      case ScaleProtocolType.ean13WeightBarcode:
        final parsed = parseEan13WeightBarcode(cleaned);
        if (parsed == null || !parsed.isValidChecksum || parsed.weightInGrams <= 0) {
          return ScaleReading(
            readingId: readingId,
            rawFrame: rawFrame,
            weightInGrams: 0,
            weightKgScaled: 0,
            displayUnit: ScaleMeasurementUnit.kilogram,
            status: ScaleReadingStatus.malformedFrame,
            isStable: false,
            isMockHardware: isMockHardware,
            capturedAtEpochMs: timestampEpochMs,
            protocolUsed: protocol,
            errorMessageAr: 'باركود ميزان EAN-13 غير صالح أو رقم التحقق خاطئ.',
          );
        }
        return ScaleReading(
          readingId: readingId,
          rawFrame: rawFrame,
          weightInGrams: parsed.weightInGrams,
          weightKgScaled: parsed.weightKgScaled,
          displayUnit: ScaleMeasurementUnit.kilogram,
          status: ScaleReadingStatus.stable,
          isStable: true,
          isMockHardware: isMockHardware,
          capturedAtEpochMs: timestampEpochMs,
          tareWeightGrams: tareWeightGrams,
          protocolUsed: protocol,
        );
    }
  }

  /// Mettler Toledo MT-SICS format:
  /// - `S S     2.450 kg` -> Stable, 2.450 kg
  /// - `S D     1.120 kg` -> Dynamic (Unstable), 1.120 kg
  /// - `S +` -> Overload
  /// - `S -` -> Underload (Negative)
  /// - `S I` -> Command invalid / busy
  static ScaleReading _parseMettlerToledoSics({
    required String cleaned,
    required String rawFrame,
    required String readingId,
    required int timestampEpochMs,
    required bool isMockHardware,
    required int tareWeightGrams,
  }) {
    final upper = cleaned.toUpperCase();
    if (upper.startsWith('S +') || upper.contains('OVERLOAD') || upper == 'OL') {
      return ScaleReading(
        readingId: readingId,
        rawFrame: rawFrame,
        weightInGrams: 0,
        weightKgScaled: 0,
        displayUnit: ScaleMeasurementUnit.kilogram,
        status: ScaleReadingStatus.overload,
        isStable: false,
        isMockHardware: isMockHardware,
        capturedAtEpochMs: timestampEpochMs,
        protocolUsed: ScaleProtocolType.mettlerToledoSics,
        errorMessageAr: 'تجاوز الميزان الحد الأقصى للوزن المسموح (Overload).',
      );
    }
    if (upper.startsWith('S -') || upper.startsWith('S I')) {
      return ScaleReading(
        readingId: readingId,
        rawFrame: rawFrame,
        weightInGrams: 0,
        weightKgScaled: 0,
        displayUnit: ScaleMeasurementUnit.kilogram,
        status: upper.startsWith('S -')
            ? ScaleReadingStatus.negativeUnderload
            : ScaleReadingStatus.malformedFrame,
        isStable: false,
        isMockHardware: isMockHardware,
        capturedAtEpochMs: timestampEpochMs,
        protocolUsed: ScaleProtocolType.mettlerToledoSics,
        errorMessageAr: upper.startsWith('S -')
            ? 'قراءة الميزان تحت الصفر (يرجى الضغط على زر التصفير Zero).'
            : 'الميزان مشغول أو لم يستجب للأمر.',
      );
    }

    final regex = RegExp(
      r'^S\s+([SD])\s+([+-]?\d+(?:\.\d+)?)\s*(KG|G|GM|GRM)?$',
      caseSensitive: false,
    );
    final match = regex.firstMatch(cleaned);
    if (match == null) {
      // Fallback to generic parser if a Mettler scale is set to continuous generic output
      return _parseGenericAscii(
        cleaned: cleaned,
        rawFrame: rawFrame,
        readingId: readingId,
        timestampEpochMs: timestampEpochMs,
        isMockHardware: isMockHardware,
        tareWeightGrams: tareWeightGrams,
        protocol: ScaleProtocolType.mettlerToledoSics,
      );
    }

    final stabilityFlag = match.group(1)!.toUpperCase();
    final valueStr = match.group(2)!;
    final unitStr = (match.group(3) ?? 'KG').toUpperCase();
    final isStableFlag = stabilityFlag == 'S';

    return _buildReadingFromNumeric(
      readingId: readingId,
      rawFrame: rawFrame,
      valueStr: valueStr,
      unitStr: unitStr,
      isStableFlag: isStableFlag,
      timestampEpochMs: timestampEpochMs,
      isMockHardware: isMockHardware,
      tareWeightGrams: tareWeightGrams,
      protocol: ScaleProtocolType.mettlerToledoSics,
    );
  }

  /// CAS AD / PD-II / PR-II format:
  /// - `ST,GS,+  2.450kg` or `ST,NT,+  2.450kg` -> Stable
  /// - `US,GS,+  1.250kg` -> Unstable
  /// - `OL,GS,+ 99.999kg` -> Overload
  static ScaleReading _parseCasAscii({
    required String cleaned,
    required String rawFrame,
    required String readingId,
    required int timestampEpochMs,
    required bool isMockHardware,
    required int tareWeightGrams,
  }) {
    final upper = cleaned.toUpperCase();
    if (upper.startsWith('OL') || upper.contains('OVER')) {
      return ScaleReading(
        readingId: readingId,
        rawFrame: rawFrame,
        weightInGrams: 0,
        weightKgScaled: 0,
        displayUnit: ScaleMeasurementUnit.kilogram,
        status: ScaleReadingStatus.overload,
        isStable: false,
        isMockHardware: isMockHardware,
        capturedAtEpochMs: timestampEpochMs,
        protocolUsed: ScaleProtocolType.casStandardAscii,
        errorMessageAr: 'وزن زائد يتجاوز سعة الميزان (CAS Overload).',
      );
    }

    final regex = RegExp(
      r'^(ST|US)\s*,\s*(?:GS|NT|TR)\s*,\s*([+-]?)\s*(\d+(?:\.\d+)?)\s*(KG|G|GM|GRM)?$',
      caseSensitive: false,
    );
    final match = regex.firstMatch(cleaned);
    if (match == null) {
      return _parseGenericAscii(
        cleaned: cleaned,
        rawFrame: rawFrame,
        readingId: readingId,
        timestampEpochMs: timestampEpochMs,
        isMockHardware: isMockHardware,
        tareWeightGrams: tareWeightGrams,
        protocol: ScaleProtocolType.casStandardAscii,
      );
    }

    final stabilityHeader = match.group(1)!.toUpperCase();
    final sign = match.group(2) ?? '+';
    final numericPart = match.group(3)!;
    final unitStr = (match.group(4) ?? 'KG').toUpperCase();

    return _buildReadingFromNumeric(
      readingId: readingId,
      rawFrame: rawFrame,
      valueStr: '$sign$numericPart',
      unitStr: unitStr,
      isStableFlag: stabilityHeader == 'ST',
      timestampEpochMs: timestampEpochMs,
      isMockHardware: isMockHardware,
      tareWeightGrams: tareWeightGrams,
      protocol: ScaleProtocolType.casStandardAscii,
    );
  }

  /// Dibal / Avery Berkel / Generic Continuous ASCII format:
  /// Examples:
  /// - `02.450 KG S`
  /// - `+2.450 kg`
  /// - `750 g S`
  /// - `1.200 KG U` (unstable)
  static ScaleReading _parseGenericAscii({
    required String cleaned,
    required String rawFrame,
    required String readingId,
    required int timestampEpochMs,
    required bool isMockHardware,
    required int tareWeightGrams,
    required ScaleProtocolType protocol,
  }) {
    final upper = cleaned.toUpperCase();
    if (upper.contains('OVER') || upper == 'OL' || upper == 'ERR') {
      return ScaleReading(
        readingId: readingId,
        rawFrame: rawFrame,
        weightInGrams: 0,
        weightKgScaled: 0,
        displayUnit: ScaleMeasurementUnit.kilogram,
        status: upper == 'ERR'
            ? ScaleReadingStatus.malformedFrame
            : ScaleReadingStatus.overload,
        isStable: false,
        isMockHardware: isMockHardware,
        capturedAtEpochMs: timestampEpochMs,
        protocolUsed: protocol,
        errorMessageAr: 'تنبيه خطأ أو حمولة زائدة من الميزان.',
      );
    }

    final isExplicitlyUnstable =
        upper.contains('US') || upper.endsWith(' U') || upper.contains('MOTION');

    final regex = RegExp(
      r'([+-]?\s*\d+(?:\.\d+)?)\s*(KG|G|GM|GRM)?(?:\s+([SU]))?$',
      caseSensitive: false,
    );
    final match = regex.firstMatch(cleaned);
    if (match == null) {
      return ScaleReading(
        readingId: readingId,
        rawFrame: rawFrame,
        weightInGrams: 0,
        weightKgScaled: 0,
        displayUnit: ScaleMeasurementUnit.kilogram,
        status: ScaleReadingStatus.malformedFrame,
        isStable: false,
        isMockHardware: isMockHardware,
        capturedAtEpochMs: timestampEpochMs,
        protocolUsed: protocol,
        errorMessageAr: 'تعذر تفسير إطار البيانات الوارد من الميزان: $cleaned',
      );
    }

    final valueStr = match.group(1)!.replaceAll(' ', '');
    final unitStr = (match.group(2) ?? 'KG').toUpperCase();
    final trailingFlag = match.group(3)?.toUpperCase();
    final isStableFlag =
        !isExplicitlyUnstable && (trailingFlag == null || trailingFlag == 'S');

    return _buildReadingFromNumeric(
      readingId: readingId,
      rawFrame: rawFrame,
      valueStr: valueStr,
      unitStr: unitStr,
      isStableFlag: isStableFlag,
      timestampEpochMs: timestampEpochMs,
      isMockHardware: isMockHardware,
      tareWeightGrams: tareWeightGrams,
      protocol: protocol,
    );
  }

  static ScaleReading _buildReadingFromNumeric({
    required String readingId,
    required String rawFrame,
    required String valueStr,
    required String unitStr,
    required bool isStableFlag,
    required int timestampEpochMs,
    required bool isMockHardware,
    required int tareWeightGrams,
    required ScaleProtocolType protocol,
  }) {
    final parsedDouble = double.tryParse(valueStr);
    if (parsedDouble == null) {
      return ScaleReading(
        readingId: readingId,
        rawFrame: rawFrame,
        weightInGrams: 0,
        weightKgScaled: 0,
        displayUnit: ScaleMeasurementUnit.kilogram,
        status: ScaleReadingStatus.malformedFrame,
        isStable: false,
        isMockHardware: isMockHardware,
        capturedAtEpochMs: timestampEpochMs,
        protocolUsed: protocol,
        errorMessageAr: 'قيمة وزن رقمية غير صالحة: $valueStr',
      );
    }

    final unit = ScaleMeasurementUnit.fromCode(unitStr);
    final int netGrams;
    final int netKgScaled;

    if (unit == ScaleMeasurementUnit.gram) {
      netGrams = parsedDouble.round() - tareWeightGrams;
      netKgScaled = netGrams * 10;
    } else {
      final grossGrams = (parsedDouble * 1000).round();
      netGrams = grossGrams - tareWeightGrams;
      netKgScaled = (netGrams * AppConstants.quantityScaleFactor) ~/ 1000;
    }

    if (netGrams < 0 || netKgScaled < 0) {
      return ScaleReading(
        readingId: readingId,
        rawFrame: rawFrame,
        weightInGrams: netGrams,
        weightKgScaled: netKgScaled,
        displayUnit: unit,
        status: ScaleReadingStatus.negativeUnderload,
        isStable: false,
        isMockHardware: isMockHardware,
        capturedAtEpochMs: timestampEpochMs,
        tareWeightGrams: tareWeightGrams,
        protocolUsed: protocol,
        errorMessageAr: 'قراءة وزن سالبة (${(netGrams / 1000).toStringAsFixed(3)} كجم) — يرجى تصفير الميزان (Zero).',
      );
    }

    if (netGrams == 0) {
      return ScaleReading(
        readingId: readingId,
        rawFrame: rawFrame,
        weightInGrams: 0,
        weightKgScaled: 0,
        displayUnit: unit,
        status: ScaleReadingStatus.zero,
        isStable: isStableFlag,
        isMockHardware: isMockHardware,
        capturedAtEpochMs: timestampEpochMs,
        tareWeightGrams: tareWeightGrams,
        protocolUsed: protocol,
        errorMessageAr: 'الوزن الحالي صفر — ضع الصنف على كفة الميزان.',
      );
    }

    // Reject implausible overload (> 150 kg on retail counter scale)
    if (netGrams > 150000) {
      return ScaleReading(
        readingId: readingId,
        rawFrame: rawFrame,
        weightInGrams: netGrams,
        weightKgScaled: netKgScaled,
        displayUnit: unit,
        status: ScaleReadingStatus.overload,
        isStable: false,
        isMockHardware: isMockHardware,
        capturedAtEpochMs: timestampEpochMs,
        tareWeightGrams: tareWeightGrams,
        protocolUsed: protocol,
        errorMessageAr: 'تجاوز الحد الأقصى الآمن لميزان نقطة البيع (150 كجم).',
      );
    }

    if (!isStableFlag) {
      return ScaleReading(
        readingId: readingId,
        rawFrame: rawFrame,
        weightInGrams: netGrams,
        weightKgScaled: netKgScaled,
        displayUnit: unit,
        status: ScaleReadingStatus.unstable,
        isStable: false,
        isMockHardware: isMockHardware,
        capturedAtEpochMs: timestampEpochMs,
        tareWeightGrams: tareWeightGrams,
        protocolUsed: protocol,
        errorMessageAr: 'قراءة الميزان غير مستقرة بعد — انتظر ثبات المؤشر.',
      );
    }

    return ScaleReading(
      readingId: readingId,
      rawFrame: rawFrame,
      weightInGrams: netGrams,
      weightKgScaled: netKgScaled,
      displayUnit: unit,
      status: ScaleReadingStatus.stable,
      isStable: true,
      isMockHardware: isMockHardware,
      capturedAtEpochMs: timestampEpochMs,
      tareWeightGrams: tareWeightGrams,
      protocolUsed: protocol,
    );
  }

  /// Parses an EAN-13 weight-embedded barcode printed by a deli/butcher/produce scale.
  /// Format: `PP IIIII WWWWW C`
  /// - `PP`: 2-digit scale prefix (`20`..`29`)
  /// - `IIIII`: 5-digit PLU / item code
  /// - `WWWWW`: 5-digit weight in grams (e.g. `02450` = 2,450 g = 2.450 kg)
  /// - `C`: EAN-13 modulo-10 check digit
  static ParsedWeightBarcode? parseEan13WeightBarcode(String barcode) {
    final trimmed = barcode.trim();
    if (trimmed.length != 13 || !RegExp(r'^\d{13}$').hasMatch(trimmed)) {
      return null;
    }

    final prefix = trimmed.substring(0, 2);
    final prefixNum = int.tryParse(prefix) ?? 0;
    if (prefixNum < 20 || prefixNum > 29) {
      return null;
    }

    final pluItemCode = trimmed.substring(2, 7);
    final weightInGrams = int.tryParse(trimmed.substring(7, 12)) ?? 0;
    final expectedCheckDigit = computeEan13CheckDigit(trimmed.substring(0, 12));
    final actualCheckDigit = int.parse(trimmed.substring(12, 13));

    return ParsedWeightBarcode(
      rawBarcode: trimmed,
      prefix: prefix,
      pluItemCode: pluItemCode,
      weightInGrams: weightInGrams,
      weightKgScaled: weightInGrams * 10,
      isValidChecksum: expectedCheckDigit == actualCheckDigit,
    );
  }

  /// Computes standard GS1 EAN-13 check digit for the first 12 digits.
  static int computeEan13CheckDigit(String first12Digits) {
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      final digit = int.parse(first12Digits[i]);
      sum += (i.isEven) ? digit : digit * 3;
    }
    return (10 - (sum % 10)) % 10;
  }
}
