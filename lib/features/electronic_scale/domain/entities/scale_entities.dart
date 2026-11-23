import 'package:bizflow/core/config/app_constants.dart';

/// Connection transport modes supported by RAWAJ Electronic Weighing Scale architecture.
enum ScaleConnectionType {
  usbSerialComPort('USB_SERIAL_COM', 'منفذ تسلسلي USB / COM Port (Windows)'),
  rs232SerialAdapter('RS232_SERIAL', 'محول تسلسلي RS232 إلى USB'),
  tcpIpNetworkSocket('TCP_IP_SOCKET', 'شبكة محلية TCP/IP Socket (Ethernet/Wi-Fi)'),
  bluetoothSerialSpp('BLUETOOTH_SPP', 'بلوتوث تسلسلي Bluetooth SPP (Android)'),
  barcodeEmbeddedWeight('EAN13_WEIGHT_BARCODE', 'باركود ميزان مضمن بالوزن (EAN-13 Prefix 20-29)'),
  mockSimulationAdapter('MOCK_SIMULATION', 'محاكي اختبار الميزان (Mock Hardware Simulation)');

  const ScaleConnectionType(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static ScaleConnectionType fromCode(String code) {
    return ScaleConnectionType.values.firstWhere(
      (e) => e.code == code,
      orElse: () => ScaleConnectionType.usbSerialComPort,
    );
  }
}

/// Industry-standard commercial scale serial/network protocols.
enum ScaleProtocolType {
  mettlerToledoSics('MT_SICS', 'Mettler Toledo MT-SICS / Toledo 8217'),
  casStandardAscii('CAS_AD_PD2', 'CAS AD / PD-II / PR-II Standard ASCII'),
  dibalAveryGenericAscii('DIBAL_GENERIC_ASCII', 'Dibal / Avery Berkel / Generic Continuous ASCII'),
  ean13WeightBarcode('EAN13_BARCODE', 'EAN-13 Weight-Embedded Barcode (20..29)');

  const ScaleProtocolType(this.code, this.labelAr);
  final String code;
  final String labelAr;

  static ScaleProtocolType fromCode(String code) {
    return ScaleProtocolType.values.firstWhere(
      (e) => e.code == code,
      orElse: () => ScaleProtocolType.casStandardAscii,
    );
  }
}

/// Supported weighing measurement units.
enum ScaleMeasurementUnit {
  kilogram('KG', 'كجم (kg)', 10000),
  gram('GRM', 'جرام (g)', 10);

  const ScaleMeasurementUnit(
    this.code,
    this.labelAr,
    this.scaledQuantityPerUnit,
  );
  final String code;
  final String labelAr;

  /// How many scaled quantity units (10,000 = 1.0000 kg) correspond to 1 unit of this measurement.
  final int scaledQuantityPerUnit;

  static ScaleMeasurementUnit fromCode(String code) {
    final normalized = code.trim().toUpperCase();
    if (normalized == 'G' || normalized == 'GM' || normalized == 'GRM' || normalized == 'GRAM') {
      return ScaleMeasurementUnit.gram;
    }
    return ScaleMeasurementUnit.kilogram;
  }
}

/// Hardware status of an individual scale weight frame.
enum ScaleReadingStatus {
  stable('STABLE', 'قراءة مستقرة وصالحة للبيع'),
  unstable('UNSTABLE', 'القراءة غير مستقرة (يتحرك)'),
  zero('ZERO', 'الوزن صفر'),
  negativeUnderload('NEGATIVE', 'وزن سالب (تحت الصفر / خطأ تصفير)'),
  overload('OVERLOAD', 'تجاوز الحد الأقصى للميزان (Overload)'),
  disconnected('DISCONNECTED', 'الميزان غير متصل'),
  malformedFrame('MALFORMED', 'بيانات تالفة أو غير مفهومة من الميزان'),
  staleTimeout('STALE', 'انتهت صلاحية القراءة (انقطاع الإشارة)');

  const ScaleReadingStatus(this.code, this.labelAr);
  final String code;
  final String labelAr;
}

/// Audit trail indicator recording how a weight-based invoice line obtained its quantity.
enum WeightSourceType {
  electronicScaleLive('ELECTRONIC_SCALE', 'قراءة مباشرة من الميزان الإلكتروني'),
  ean13WeightBarcode('EAN13_WEIGHT_BARCODE', 'باركود ميزان مضمن بالوزن'),
  manualAuthorizedFallback('MANUAL_AUTHORIZED', 'إدخال يدوي مصرح به عند تعذر الميزان');

  const WeightSourceType(this.code, this.labelAr);
  final String code;
  final String labelAr;
}

/// Immutable representation of a weight reading captured from an electronic scale adapter or parser.
class ScaleReading {
  const ScaleReading({
    required this.readingId,
    required this.rawFrame,
    required this.weightInGrams,
    required this.weightKgScaled,
    required this.displayUnit,
    required this.status,
    required this.isStable,
    required this.isMockHardware,
    required this.capturedAtEpochMs,
    this.tareWeightGrams = 0,
    this.protocolUsed = ScaleProtocolType.casStandardAscii,
    this.errorMessageAr,
  });

  final String readingId;
  final String rawFrame;

  /// Exact weight in grams (e.g. 2450 for 2.450 kg).
  final int weightInGrams;

  /// Fixed-point weight in kilograms scaled by [AppConstants.quantityScaleFactor] (10,000 = 1.0000 kg).
  /// Example: 2.450 kg = 24500.
  final int weightKgScaled;

  final ScaleMeasurementUnit displayUnit;
  final ScaleReadingStatus status;
  final bool isStable;
  final bool isMockHardware;
  final int capturedAtEpochMs;
  final int tareWeightGrams;
  final ScaleProtocolType protocolUsed;
  final String? errorMessageAr;

  /// Returns weight in kilograms as a display double (e.g., 2.450).
  double get weightInKilograms =>
      weightKgScaled / AppConstants.quantityScaleFactor;

  /// Formatted weight string in kg with 3 decimals (e.g. "2.450 kg").
  String get formattedWeightKg =>
      '${weightInKilograms.toStringAsFixed(3)} kg';

  /// Formatted weight string in the scale's active unit.
  String get formattedDisplayWeight {
    if (displayUnit == ScaleMeasurementUnit.gram) {
      return '$weightInGrams g';
    }
    return '${weightInKilograms.toStringAsFixed(3)} kg';
  }

  /// Checks whether this reading is safe and valid to be inserted into a POS sale line.
  /// Never allows disconnected, unstable, zero, negative, overload, malformed, or stale readings.
  bool isValidForSale({int? currentTimeEpochMs, int maxStaleAgeMs = 6000}) {
    if (status != ScaleReadingStatus.stable) return false;
    if (!isStable) return false;
    if (weightInGrams <= 0 || weightKgScaled <= 0) return false;
    if (currentTimeEpochMs != null) {
      final ageMs = currentTimeEpochMs - capturedAtEpochMs;
      if (ageMs > maxStaleAgeMs) return false;
    }
    return true;
  }
}

/// Deterministic fixed-point price calculation for weighed POS items.
/// Uses integer arithmetic so there are never IEEE-754 floating-point drift errors.
class WeightPriceCalculation {
  const WeightPriceCalculation({
    required this.weightInGrams,
    required this.weightKgScaled,
    required this.unitPricePerKgMinor,
    required this.lineTotalMinor,
    required this.sourceType,
    required this.readingId,
  });

  final int weightInGrams;
  final int weightKgScaled;
  final int unitPricePerKgMinor;
  final int lineTotalMinor;
  final WeightSourceType sourceType;
  final String readingId;

  /// Calculates exact total in minor currency units (halalas/piastres) from scaled kg quantity
  /// and price per kilogram in minor units.
  ///
  /// Example:
  /// - Product price = 40.00 per kg (`unitPricePerKgMinor = 4000`)
  /// - Scale reading = 2.450 kg (`weightKgScaled = 24500`, `weightInGrams = 2450`)
  /// - Total = `(24500 * 4000 + 5000) ~/ 10000 = 9800` minor units (`98.00`).
  factory WeightPriceCalculation.fromKilogramScaled({
    required int weightKgScaled,
    required int unitPricePerKgMinor,
    required WeightSourceType sourceType,
    required String readingId,
  }) {
    if (weightKgScaled <= 0) {
      throw ArgumentError.value(
        weightKgScaled,
        'weightKgScaled',
        'لا يمكن احتساب سعر لصنف موزون بكمية صفر أو سالبة.',
      );
    }
    if (unitPricePerKgMinor < 0) {
      throw ArgumentError.value(
        unitPricePerKgMinor,
        'unitPricePerKgMinor',
        'سعر الكيلوجرام لا يمكن أن يكون سالباً.',
      );
    }

    final weightInGrams = (weightKgScaled * 1000) ~/ AppConstants.quantityScaleFactor;
    final rawProduct = weightKgScaled * unitPricePerKgMinor;
    const halfScale = AppConstants.quantityScaleFactor ~/ 2;
    final lineTotalMinor = (rawProduct + halfScale) ~/ AppConstants.quantityScaleFactor;

    return WeightPriceCalculation(
      weightInGrams: weightInGrams,
      weightKgScaled: weightKgScaled,
      unitPricePerKgMinor: unitPricePerKgMinor,
      lineTotalMinor: lineTotalMinor,
      sourceType: sourceType,
      readingId: readingId,
    );
  }

  /// Calculates from a weight given in grams (`weightInGrams = 750` g -> `0.750 kg`).
  factory WeightPriceCalculation.fromGrams({
    required int weightInGrams,
    required int unitPricePerKgMinor,
    required WeightSourceType sourceType,
    required String readingId,
  }) {
    final weightKgScaled = weightInGrams * 10;
    return WeightPriceCalculation.fromKilogramScaled(
      weightKgScaled: weightKgScaled,
      unitPricePerKgMinor: unitPricePerKgMinor,
      sourceType: sourceType,
      readingId: readingId,
    );
  }
}

/// Hardware device descriptor discovered or configured for a branch POS workstation.
class ScaleDevice {
  const ScaleDevice({
    required this.deviceId,
    required this.displayName,
    required this.connectionType,
    required this.protocol,
    required this.addressOrPort,
    required this.isMockDevice,
  });

  final String deviceId;
  final String displayName;
  final ScaleConnectionType connectionType;
  final ScaleProtocolType protocol;
  final String addressOrPort;
  final bool isMockDevice;
}

/// Persistent configuration for a POS workstation's electronic scale.
class ScaleSettingsEntity {
  const ScaleSettingsEntity({
    required this.isEnabled,
    required this.connectionType,
    required this.protocol,
    required this.serialPortName,
    required this.baudRate,
    required this.dataBits,
    required this.stopBits,
    required this.parity,
    required this.tcpHost,
    required this.tcpPort,
    required this.bluetoothDeviceAddress,
    required this.defaultUnit,
    required this.autoPopulateWeightInPos,
    required this.requireStableReadingForSale,
    required this.allowAuthorizedManualWeightEntry,
    required this.pollingIntervalMs,
    required this.staleReadingTimeoutMs,
  });

  factory ScaleSettingsEntity.defaults() {
    return const ScaleSettingsEntity(
      isEnabled: true,
      connectionType: ScaleConnectionType.usbSerialComPort,
      protocol: ScaleProtocolType.casStandardAscii,
      serialPortName: 'COM3',
      baudRate: 9600,
      dataBits: 8,
      stopBits: 1,
      parity: 'NONE',
      tcpHost: '192.168.1.150',
      tcpPort: 4001,
      bluetoothDeviceAddress: '00:11:22:33:AA:BB',
      defaultUnit: ScaleMeasurementUnit.kilogram,
      autoPopulateWeightInPos: true,
      requireStableReadingForSale: true,
      allowAuthorizedManualWeightEntry: true,
      pollingIntervalMs: 350,
      staleReadingTimeoutMs: 6000,
    );
  }

  final bool isEnabled;
  final ScaleConnectionType connectionType;
  final ScaleProtocolType protocol;
  final String serialPortName;
  final int baudRate;
  final int dataBits;
  final int stopBits;
  final String parity;
  final String tcpHost;
  final int tcpPort;
  final String bluetoothDeviceAddress;
  final ScaleMeasurementUnit defaultUnit;
  final bool autoPopulateWeightInPos;
  final bool requireStableReadingForSale;
  final bool allowAuthorizedManualWeightEntry;
  final int pollingIntervalMs;
  final int staleReadingTimeoutMs;

  ScaleSettingsEntity copyWith({
    bool? isEnabled,
    ScaleConnectionType? connectionType,
    ScaleProtocolType? protocol,
    String? serialPortName,
    int? baudRate,
    int? dataBits,
    int? stopBits,
    String? parity,
    String? tcpHost,
    int? tcpPort,
    String? bluetoothDeviceAddress,
    ScaleMeasurementUnit? defaultUnit,
    bool? autoPopulateWeightInPos,
    bool? requireStableReadingForSale,
    bool? allowAuthorizedManualWeightEntry,
    int? pollingIntervalMs,
    int? staleReadingTimeoutMs,
  }) {
    return ScaleSettingsEntity(
      isEnabled: isEnabled ?? this.isEnabled,
      connectionType: connectionType ?? this.connectionType,
      protocol: protocol ?? this.protocol,
      serialPortName: serialPortName ?? this.serialPortName,
      baudRate: baudRate ?? this.baudRate,
      dataBits: dataBits ?? this.dataBits,
      stopBits: stopBits ?? this.stopBits,
      parity: parity ?? this.parity,
      tcpHost: tcpHost ?? this.tcpHost,
      tcpPort: tcpPort ?? this.tcpPort,
      bluetoothDeviceAddress:
          bluetoothDeviceAddress ?? this.bluetoothDeviceAddress,
      defaultUnit: defaultUnit ?? this.defaultUnit,
      autoPopulateWeightInPos:
          autoPopulateWeightInPos ?? this.autoPopulateWeightInPos,
      requireStableReadingForSale:
          requireStableReadingForSale ?? this.requireStableReadingForSale,
      allowAuthorizedManualWeightEntry: allowAuthorizedManualWeightEntry ??
          this.allowAuthorizedManualWeightEntry,
      pollingIntervalMs: pollingIntervalMs ?? this.pollingIntervalMs,
      staleReadingTimeoutMs:
          staleReadingTimeoutMs ?? this.staleReadingTimeoutMs,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'isEnabled': isEnabled,
      'connectionType': connectionType.code,
      'protocol': protocol.code,
      'serialPortName': serialPortName,
      'baudRate': baudRate,
      'dataBits': dataBits,
      'stopBits': stopBits,
      'parity': parity,
      'tcpHost': tcpHost,
      'tcpPort': tcpPort,
      'bluetoothDeviceAddress': bluetoothDeviceAddress,
      'defaultUnit': defaultUnit.code,
      'autoPopulateWeightInPos': autoPopulateWeightInPos,
      'requireStableReadingForSale': requireStableReadingForSale,
      'allowAuthorizedManualWeightEntry': allowAuthorizedManualWeightEntry,
      'pollingIntervalMs': pollingIntervalMs,
      'staleReadingTimeoutMs': staleReadingTimeoutMs,
    };
  }

  factory ScaleSettingsEntity.fromJson(Map<String, dynamic> json) {
    final defaults = ScaleSettingsEntity.defaults();
    return ScaleSettingsEntity(
      isEnabled: json['isEnabled'] as bool? ?? defaults.isEnabled,
      connectionType: ScaleConnectionType.fromCode(
        json['connectionType'] as String? ?? defaults.connectionType.code,
      ),
      protocol: ScaleProtocolType.fromCode(
        json['protocol'] as String? ?? defaults.protocol.code,
      ),
      serialPortName:
          json['serialPortName'] as String? ?? defaults.serialPortName,
      baudRate: json['baudRate'] as int? ?? defaults.baudRate,
      dataBits: json['dataBits'] as int? ?? defaults.dataBits,
      stopBits: json['stopBits'] as int? ?? defaults.stopBits,
      parity: json['parity'] as String? ?? defaults.parity,
      tcpHost: json['tcpHost'] as String? ?? defaults.tcpHost,
      tcpPort: json['tcpPort'] as int? ?? defaults.tcpPort,
      bluetoothDeviceAddress: json['bluetoothDeviceAddress'] as String? ??
          defaults.bluetoothDeviceAddress,
      defaultUnit: ScaleMeasurementUnit.fromCode(
        json['defaultUnit'] as String? ?? defaults.defaultUnit.code,
      ),
      autoPopulateWeightInPos: json['autoPopulateWeightInPos'] as bool? ??
          defaults.autoPopulateWeightInPos,
      requireStableReadingForSale:
          json['requireStableReadingForSale'] as bool? ??
              defaults.requireStableReadingForSale,
      allowAuthorizedManualWeightEntry:
          json['allowAuthorizedManualWeightEntry'] as bool? ??
              defaults.allowAuthorizedManualWeightEntry,
      pollingIntervalMs:
          json['pollingIntervalMs'] as int? ?? defaults.pollingIntervalMs,
      staleReadingTimeoutMs:
          json['staleReadingTimeoutMs'] as int? ?? defaults.staleReadingTimeoutMs,
    );
  }
}
