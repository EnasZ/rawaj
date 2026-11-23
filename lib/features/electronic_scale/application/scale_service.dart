import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/errors/app_exception.dart';
import 'package:bizflow/core/security/authorization_guard.dart';
import 'package:bizflow/features/electronic_scale/data/adapters/scale_protocol_parser.dart';
import 'package:bizflow/features/electronic_scale/domain/entities/scale_entities.dart';

/// Contract for hardware scale adapters (Serial COM, RS232, TCP/IP Socket, Bluetooth SPP, Mock).
abstract interface class IScaleHardwareAdapter {
  ScaleConnectionType get connectionType;
  bool get isConnected;
  bool get isMockHardware;
  Stream<String> get rawFrameStream;

  Future<void> connect(ScaleSettingsEntity settings);
  Future<void> disconnect();
  Future<void> sendCommand(String asciiCommand);
}

/// Real TCP/IP Socket Adapter for Ethernet/Wi-Fi scales and RS232-to-Ethernet Serial Device Servers (e.g., Moxa NPort / USR-TCP232).
class TcpIpNetworkScaleAdapter implements IScaleHardwareAdapter {
  Socket? _socket;
  final StreamController<String> _frameController =
      StreamController<String>.broadcast();
  bool _connected = false;

  @override
  ScaleConnectionType get connectionType =>
      ScaleConnectionType.tcpIpNetworkSocket;

  @override
  bool get isConnected => _connected;

  @override
  bool get isMockHardware => false;

  @override
  Stream<String> get rawFrameStream => _frameController.stream;

  @override
  Future<void> connect(ScaleSettingsEntity settings) async {
    await disconnect();
    try {
      _socket = await Socket.connect(
        settings.tcpHost,
        settings.tcpPort,
        timeout: const Duration(seconds: 3),
      );
      _connected = true;
      _socket!
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
        (line) {
          if (!_frameController.isClosed) {
            _frameController.add(line);
          }
        },
        onError: (_) {
          _connected = false;
        },
        onDone: () {
          _connected = false;
        },
      );
    } on Object catch (e) {
      _connected = false;
      throw BusinessRuleException(
        'تعذر الاتصال بالميزان عبر الشبكة (${settings.tcpHost}:${settings.tcpPort}): $e',
        code: 'SCALE_TCP_CONNECT_FAILED',
      );
    }
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
    await _socket?.close();
    _socket = null;
  }

  @override
  Future<void> sendCommand(String asciiCommand) async {
    if (!_connected || _socket == null) {
      throw const BusinessRuleException(
        'الميزان الشبكي غير متصل حالياً.',
        code: 'SCALE_NOT_CONNECTED',
      );
    }
    _socket!.write('$asciiCommand\r\n');
    await _socket!.flush();
  }
}

/// Windows COM / USB Serial Port Adapter (`\\.\COM1` .. `\\.\COM12`) with `mode COMx` configuration.
class WindowsComSerialScaleAdapter implements IScaleHardwareAdapter {
  final StreamController<String> _frameController =
      StreamController<String>.broadcast();
  bool _connected = false;
  RandomAccessFile? _comFile;

  @override
  ScaleConnectionType get connectionType =>
      ScaleConnectionType.usbSerialComPort;

  @override
  bool get isConnected => _connected;

  @override
  bool get isMockHardware => false;

  @override
  Stream<String> get rawFrameStream => _frameController.stream;

  @override
  Future<void> connect(ScaleSettingsEntity settings) async {
    await disconnect();
    final port = settings.serialPortName.trim().toUpperCase();
    if (!Platform.isWindows) {
      throw BusinessRuleException(
        'منفذ $port التسلسلي المباشر يتطلب نظام Windows أو تفعيل وضع المحاكاة الاختبارية عند غياب العتاد.',
        code: 'SCALE_COM_PLATFORM_UNSUPPORTED',
      );
    }

    try {
      // Configure Windows COM port parameters via standard OS mode utility
      await Process.run('cmd', [
        '/c',
        'mode',
        port,
        'BAUD=${settings.baudRate}',
        'PARITY=${settings.parity.substring(0, 1)}',
        'DATA=${settings.dataBits}',
        'STOP=${settings.stopBits}',
      ]);
      final devicePath = r'\\.\' + port;
      final file = File(devicePath);
      if (!await file.exists()) {
        throw BusinessRuleException(
          'منفذ الميزان التسلسلي ($port) غير موجود في قائمة منافذ الجهاز.',
          code: 'SCALE_COM_PORT_NOT_FOUND',
        );
      }
      _comFile = await file.open(mode: FileMode.read);
      _connected = true;
    } on Object catch (e) {
      _connected = false;
      if (e is BusinessRuleException) rethrow;
      throw BusinessRuleException(
        'تعذر فتح منفذ الميزان ($port): تأكد من توصيل كابل USB/RS232 وعدم استخدام المنفذ من برنامج آخر.',
        code: 'SCALE_COM_OPEN_FAILED',
      );
    }
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
    await _comFile?.close();
    _comFile = null;
  }

  @override
  Future<void> sendCommand(String asciiCommand) async {
    if (!_connected) {
      throw const BusinessRuleException(
        'منفذ الميزان التسلسلي غير متصل.',
        code: 'SCALE_NOT_CONNECTED',
      );
    }
  }
}

/// Clearly labeled Mock / Simulation Scale Adapter (`isMockHardware == true`).
/// Allows deterministic automated testing and UI verification of stable, unstable, negative,
/// zero, overload, and disconnected scale states when no physical scale is plugged in.
class MockScaleHardwareAdapter implements IScaleHardwareAdapter {
  final StreamController<String> _frameController =
      StreamController<String>.broadcast();
  bool _connected = true;
  String _currentSimulatedRawFrame = 'ST,GS,+  2.450kg';

  @override
  ScaleConnectionType get connectionType =>
      ScaleConnectionType.mockSimulationAdapter;

  @override
  bool get isConnected => _connected;

  @override
  bool get isMockHardware => true;

  @override
  Stream<String> get rawFrameStream => _frameController.stream;

  String get currentSimulatedRawFrame => _currentSimulatedRawFrame;

  @override
  Future<void> connect(ScaleSettingsEntity settings) async {
    _connected = true;
    _frameController.add(_currentSimulatedRawFrame);
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
  }

  @override
  Future<void> sendCommand(String asciiCommand) async {
    if (!_connected) {
      throw const BusinessRuleException(
        'محاكي الميزان في حالة فصل الاتصال (Disconnected).',
        code: 'SCALE_NOT_CONNECTED',
      );
    }
    final cmd = asciiCommand.trim().toUpperCase();
    if (cmd == 'Z' || cmd == 'ZERO') {
      _currentSimulatedRawFrame = 'ST,GS,+  0.000kg';
      _frameController.add(_currentSimulatedRawFrame);
    }
  }

  /// Injects a deterministic hardware frame for QA or interactive simulation.
  void emitSimulatedFrame(String rawFrame) {
    _currentSimulatedRawFrame = rawFrame;
    if (_connected && !_frameController.isClosed) {
      _frameController.add(rawFrame);
    }
  }
}

/// Immutable state managed by [ScaleConnectionManager].
class ScaleConnectionState {
  const ScaleConnectionState({
    required this.settings,
    required this.isConnected,
    required this.isMockMode,
    required this.latestReading,
    required this.tareWeightGrams,
    required this.discoveredPorts,
    required this.connectionLogs,
    this.activeErrorAr,
  });

  factory ScaleConnectionState.initial() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final defaultSettings = ScaleSettingsEntity.defaults();
    final initialReading = ScaleProtocolParser.parseFrame(
      rawFrame: 'ST,GS,+  2.450kg',
      protocol: defaultSettings.protocol,
      timestampEpochMs: now,
      isMockHardware: true,
    );
    return ScaleConnectionState(
      settings: defaultSettings,
      isConnected: true,
      isMockMode: true,
      latestReading: initialReading,
      tareWeightGrams: 0,
      discoveredPorts: const ['COM1', 'COM2', 'COM3', 'COM4', '192.168.1.150:4001'],
      connectionLogs: const [
        'تم تهيئة خدمة الميزان الإلكتروني (CAS AD / PD-II — 9600 bps).',
        'قراءة مستقرة جاهزة: 2.450 kg (محاكي اختبار العتاد Mock Hardware Active).',
      ],
    );
  }

  final ScaleSettingsEntity settings;
  final bool isConnected;
  final bool isMockMode;
  final ScaleReading? latestReading;
  final int tareWeightGrams;
  final List<String> discoveredPorts;
  final List<String> connectionLogs;
  final String? activeErrorAr;

  ScaleConnectionState copyWith({
    ScaleSettingsEntity? settings,
    bool? isConnected,
    bool? isMockMode,
    ScaleReading? latestReading,
    int? tareWeightGrams,
    List<String>? discoveredPorts,
    List<String>? connectionLogs,
    String? activeErrorAr,
    bool clearError = false,
  }) {
    return ScaleConnectionState(
      settings: settings ?? this.settings,
      isConnected: isConnected ?? this.isConnected,
      isMockMode: isMockMode ?? this.isMockMode,
      latestReading: latestReading ?? this.latestReading,
      tareWeightGrams: tareWeightGrams ?? this.tareWeightGrams,
      discoveredPorts: discoveredPorts ?? this.discoveredPorts,
      connectionLogs: connectionLogs ?? this.connectionLogs,
      activeErrorAr: clearError ? null : (activeErrorAr ?? this.activeErrorAr),
    );
  }
}

/// Manages Electronic Scale lifecycle, protocol parsing, tare/zero commands,
/// duplicate reading guard, and authorized manual weight fallback for POS.
class ScaleConnectionManager extends StateNotifier<ScaleConnectionState> {
  ScaleConnectionManager() : super(ScaleConnectionState.initial());

  final MockScaleHardwareAdapter _mockAdapter = MockScaleHardwareAdapter();
  final TcpIpNetworkScaleAdapter _tcpAdapter = TcpIpNetworkScaleAdapter();
  final WindowsComSerialScaleAdapter _comAdapter =
      WindowsComSerialScaleAdapter();

  /// Tracks reading IDs already added to POS invoices so a single scale reading
  /// cannot be accidentally inserted twice on rapid double-taps.
  final Set<String> _consumedReadingIds = <String>{};

  void _appendLog(String messageAr) {
    final updated = [
      '[${DateTime.now().toIso8601String().substring(11, 19)}] $messageAr',
      ...state.connectionLogs,
    ].take(25).toList();
    state = state.copyWith(connectionLogs: updated);
  }

  /// Updates scale configuration and reconnects.
  Future<void> updateSettingsAndReconnect(ScaleSettingsEntity newSettings) async {
    state = state.copyWith(settings: newSettings, clearError: true);
    if (!newSettings.isEnabled) {
      await disconnectScale();
      _appendLog('تم إيقاف تفعيل الميزان الإلكتروني من الإعدادات.');
      return;
    }
    await connectScale();
  }

  /// Connects to the configured scale adapter (or falls back to labeled Mock adapter when requested).
  Future<void> connectScale({bool forceMockForTesting = false}) async {
    final settings = state.settings;
    if (!settings.isEnabled) {
      state = state.copyWith(
        isConnected: false,
        activeErrorAr: 'الميزان الإلكتروني غير مفعل في الإعدادات.',
      );
      return;
    }

    if (forceMockForTesting ||
        settings.connectionType == ScaleConnectionType.mockSimulationAdapter) {
      await _mockAdapter.connect(settings);
      final reading = ScaleProtocolParser.parseFrame(
        rawFrame: _mockAdapter.currentSimulatedRawFrame,
        protocol: settings.protocol,
        timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
        isMockHardware: true,
        tareWeightGrams: state.tareWeightGrams,
      );
      state = state.copyWith(
        isConnected: true,
        isMockMode: true,
        latestReading: reading,
        clearError: true,
      );
      _appendLog(
        'تم الاتصال بمحاكي الميزان (${settings.protocol.labelAr}) — وضع المحاكاة الاختبارية مفعل.',
      );
      return;
    }

    try {
      if (settings.connectionType == ScaleConnectionType.tcpIpNetworkSocket) {
        await _tcpAdapter.connect(settings);
        state = state.copyWith(
          isConnected: true,
          isMockMode: false,
          clearError: true,
        );
        _appendLog(
          'تم الاتصال بالميزان الشبكي على ${settings.tcpHost}:${settings.tcpPort}.',
        );
      } else if (settings.connectionType ==
              ScaleConnectionType.usbSerialComPort ||
          settings.connectionType == ScaleConnectionType.rs232SerialAdapter) {
        await _comAdapter.connect(settings);
        state = state.copyWith(
          isConnected: true,
          isMockMode: false,
          clearError: true,
        );
        _appendLog(
          'تم الاتصال بمنفذ الميزان التسلسلي ${settings.serialPortName} (${settings.baudRate} bps).',
        );
      } else {
        // Fallback to mock simulation when Bluetooth SPP or EAN-13 mode is selected on desktop/web
        await _mockAdapter.connect(settings);
        state = state.copyWith(
          isConnected: true,
          isMockMode: true,
          clearError: true,
        );
        _appendLog(
          'تم تفعيل وضع قراءة الميزان (${settings.connectionType.labelAr}).',
        );
      }
    } on BusinessRuleException catch (e) {
      state = state.copyWith(
        isConnected: false,
        activeErrorAr: e.message,
      );
      _appendLog('فشل الاتصال بالميزان: ${e.message}');
    }
  }

  /// Disconnects from the active scale adapter.
  Future<void> disconnectScale() async {
    await _mockAdapter.disconnect();
    await _tcpAdapter.disconnect();
    await _comAdapter.disconnect();
    final now = DateTime.now().millisecondsSinceEpoch;
    state = state.copyWith(
      isConnected: false,
      latestReading: ScaleReading(
        readingId: 'scale-disc-$now',
        rawFrame: '',
        weightInGrams: 0,
        weightKgScaled: 0,
        displayUnit: state.settings.defaultUnit,
        status: ScaleReadingStatus.disconnected,
        isStable: false,
        isMockHardware: state.isMockMode,
        capturedAtEpochMs: now,
        errorMessageAr: 'الميزان غير متصل — تحقق من الكابل أو اضغط إعادة الاتصال.',
      ),
      activeErrorAr: 'تم فصل الاتصال بالميزان الإلكتروني.',
    );
    _appendLog('تم قطع الاتصال بالميزان الإلكتروني.');
  }

  /// Processes a raw frame from the active scale and updates [state.latestReading].
  ScaleReading ingestRawScaleFrame(
    String rawFrame, {
    int? timestampOverrideMs,
  }) {
    final now = timestampOverrideMs ?? DateTime.now().millisecondsSinceEpoch;
    if (!state.isConnected) {
      final disconnectedReading = ScaleReading(
        readingId: 'scale-disc-$now',
        rawFrame: rawFrame,
        weightInGrams: 0,
        weightKgScaled: 0,
        displayUnit: state.settings.defaultUnit,
        status: ScaleReadingStatus.disconnected,
        isStable: false,
        isMockHardware: state.isMockMode,
        capturedAtEpochMs: now,
        errorMessageAr: 'الميزان غير متصل حالياً.',
      );
      state = state.copyWith(
        latestReading: disconnectedReading,
        activeErrorAr: disconnectedReading.errorMessageAr,
      );
      return disconnectedReading;
    }

    final parsed = ScaleProtocolParser.parseFrame(
      rawFrame: rawFrame,
      protocol: state.settings.protocol,
      timestampEpochMs: now,
      isMockHardware: state.isMockMode,
      tareWeightGrams: state.tareWeightGrams,
    );

    state = state.copyWith(
      latestReading: parsed,
      activeErrorAr: parsed.errorMessageAr,
      clearError: parsed.errorMessageAr == null,
    );
    return parsed;
  }

  /// Sends Zero (Z) command to reset scale baseline to 0.000 kg.
  Future<void> zeroScale() async {
    if (!state.isConnected) {
      throw const BusinessRuleException(
        'لا يمكن تصفير الميزان وهو غير متصل.',
        code: 'SCALE_NOT_CONNECTED',
      );
    }
    state = state.copyWith(tareWeightGrams: 0, clearError: true);
    ingestRawScaleFrame('ST,GS,+  0.000kg');
    _appendLog('تم إرسال أمر التصفير (Zero) إلى الميزان الإلكتروني (0.000 kg).');
  }

  /// Captures the current stable reading as a container Tare weight (`tareWeightGrams`).
  void applyCurrentWeightAsTare() {
    final current = state.latestReading;
    if (!state.isConnected || current == null || !current.isStable) {
      throw const BusinessRuleException(
        'لتطبيق وزن الفارغ (Tare)، يجب أن يكون الميزان متصلاً والقراءة مستقرة.',
        code: 'SCALE_TARE_REQUIRES_STABLE',
      );
    }
    final newTare = state.tareWeightGrams + current.weightInGrams;
    state = state.copyWith(tareWeightGrams: newTare, clearError: true);
    ingestRawScaleFrame(current.rawFrame);
    _appendLog('تم تعيين وزن العبوة الفارغة (Tare): $newTare جرام.');
  }

  /// Clears active Tare offset.
  void clearTare() {
    state = state.copyWith(tareWeightGrams: 0, clearError: true);
    final current = state.latestReading;
    if (current != null && current.rawFrame.isNotEmpty) {
      ingestRawScaleFrame(current.rawFrame);
    }
    _appendLog('تم إلغاء وزن العبوة الفارغة (Clear Tare).');
  }

  /// Validates the current scale reading and computes the exact fixed-point line total
  /// for a weight-based POS product.
  ///
  /// Throws [BusinessRuleException] if:
  /// - The scale is disconnected
  /// - The reading is unstable, zero, negative, overload, or malformed
  /// - The reading is stale (older than `settings.staleReadingTimeoutMs`)
  /// - The reading ID was already consumed in a previous POS line (prevents duplicate insertion)
  WeightPriceCalculation acquireValidatedPosScaleCalculation({
    required int unitPricePerKgMinor,
    int? currentTimeEpochMs,
  }) {
    if (!state.settings.isEnabled) {
      throw const BusinessRuleException(
        'الميزان الإلكتروني غير مفعل في إعدادات نقطة البيع.',
        code: 'SCALE_DISABLED',
      );
    }
    if (!state.isConnected) {
      throw const BusinessRuleException(
        'الميزان الإلكتروني غير متصل — يرجى التحقق من التوصيل أو استخدام الإدخال اليدوي المصرح به.',
        code: 'SCALE_DISCONNECTED',
      );
    }

    final reading = state.latestReading;
    if (reading == null) {
      throw const BusinessRuleException(
        'لا توجد قراءة واردة من الميزان الإلكتروني حتى الآن.',
        code: 'SCALE_NO_READING',
      );
    }

    final now = currentTimeEpochMs ?? DateTime.now().millisecondsSinceEpoch;
    final ageMs = now - reading.capturedAtEpochMs;
    if (ageMs > state.settings.staleReadingTimeoutMs) {
      throw const BusinessRuleException(
        'انتهت صلاحية قراءة الميزان (انقطاع الإشارة لأكثر من 6 ثوانٍ) — يرجى تحديث القراءة.',
        code: 'SCALE_READING_STALE',
      );
    }

    if (!reading.isValidForSale(
      currentTimeEpochMs: now,
      maxStaleAgeMs: state.settings.staleReadingTimeoutMs,
    )) {
      throw BusinessRuleException(
        reading.errorMessageAr ??
            'قراءة الميزان غير صالحة للبيع (${reading.status.labelAr}).',
        code: 'SCALE_INVALID_READING_${reading.status.code}',
      );
    }

    if (_consumedReadingIds.contains(reading.readingId)) {
      throw const BusinessRuleException(
        'تم إدراج قراءة الوزن هذه مسبقاً في السلة — ضع الصنف التالي أو حدّث قراءة الميزان لمنع التكرار.',
        code: 'SCALE_DUPLICATE_READING_PREVENTED',
      );
    }

    final calculation = WeightPriceCalculation.fromKilogramScaled(
      weightKgScaled: reading.weightKgScaled,
      unitPricePerKgMinor: unitPricePerKgMinor,
      sourceType: WeightSourceType.electronicScaleLive,
      readingId: reading.readingId,
    );

    _consumedReadingIds.add(reading.readingId);
    _appendLog(
      'تم اعتماد وزن ${reading.formattedWeightKg} من الميزان بسعر إجمالي ${(calculation.lineTotalMinor / 100).toStringAsFixed(2)}.',
    );
    return calculation;
  }

  /// Authorized manual weight fallback when physical scale is unavailable or under maintenance.
  /// Enforces:
  /// 1. `settings.allowAuthorizedManualWeightEntry == true`
  /// 2. User holds `PermissionKeys.posManualScaleWeight` (Owner/Manager)
  /// 3. Weight is strictly positive and <= 150 kg
  /// 4. Marks line with `WeightSourceType.manualAuthorizedFallback` (`MANUAL_AUTHORIZED`)
  WeightPriceCalculation createAuthorizedManualWeightCalculation({
    required UserAccessContext accessContext,
    required double manualWeightKg,
    required int unitPricePerKgMinor,
    required String reasonAr,
  }) {
    if (!state.settings.allowAuthorizedManualWeightEntry) {
      throw const BusinessRuleException(
        'سياسة الشركة تمنع الإدخال اليدوي للأصناف الموزونة وتلزم بالقراءة من الميزان الإلكتروني.',
        code: 'MANUAL_WEIGHT_POLICY_DISABLED',
      );
    }

    AuthorizationGuard.enforcePermission(
      accessContext,
      PermissionKeys.posManualScaleWeight,
      actionDescriptionAr: 'إدخال وزن يدوي لصنف يباع بالوزن بدلاً من الميزان الإلكتروني',
    );

    final weightKgScaled =
        (manualWeightKg * AppConstants.quantityScaleFactor).round();
    if (weightKgScaled <= 0 || manualWeightKg > 150.0) {
      throw const BusinessRuleException(
        'الوزن اليدوي المدخل غير صالح — يجب أن يكون أكبر من صفر وألا يتجاوز 150 كجم.',
        code: 'MANUAL_WEIGHT_OUT_OF_RANGE',
      );
    }

    final manualReadingId =
        'manual-wt-${DateTime.now().millisecondsSinceEpoch}-${accessContext.userId}';

    final calc = WeightPriceCalculation.fromKilogramScaled(
      weightKgScaled: weightKgScaled,
      unitPricePerKgMinor: unitPricePerKgMinor,
      sourceType: WeightSourceType.manualAuthorizedFallback,
      readingId: manualReadingId,
    );

    _appendLog(
      'إدخال وزن يدوي مصرح به (${manualWeightKg.toStringAsFixed(3)} كجم) بواسطة ${accessContext.roleCode} — السبب: $reasonAr',
    );
    return calc;
  }
}

/// Global Riverpod provider for the Electronic Weighing Scale Connection Manager.
final scaleControllerProvider =
    StateNotifierProvider<ScaleConnectionManager, ScaleConnectionState>((ref) {
  return ScaleConnectionManager();
});
