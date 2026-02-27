import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'obd2_service.dart';
import 'safety_guard.dart';
import '../services/ble_session_logger.dart';

/// Maximale BLE-Buffer-Größe (4 KB) — verhindert DoS via endlose Antworten.
const int kMaxBleBufferSize = 4096;

/// Ergebnis der Dongle-Klon-Erkennung via AT I.
///
/// Konsil: Dongle-Klon-Erkennung dokumentiert in obd2-reference.md §6.
class DongleInfo {
  /// Firmware-Version-String vom Dongle (AT I Response).
  final String firmwareVersion;

  /// `true` wenn der Dongle ein bekannter Klon ist.
  final bool isClone;

  /// Einschätzung der Klon-Wahrscheinlichkeit (0.0 – 1.0).
  final double cloneProbability;

  /// Menschenlesbare Warnung (l10n-Key, nicht hardcoded).
  final String? warningKey;

  const DongleInfo({
    required this.firmwareVersion,
    required this.isClone,
    required this.cloneProbability,
    this.warningKey,
  });
}

/// BLE-Verbindungs-Konfiguration.
class BleConfig {
  /// Timeout für die BLE-Verbindung zum Dongle.
  final Duration connectTimeout;

  /// Timeout für einzelne OBD2-Commands.
  final Duration commandTimeout;

  /// Maximale Retry-Versuche bei BLE-Fehlern.
  final int maxRetries;

  /// Pause zwischen Retry-Versuchen.
  final Duration retryDelay;

  /// BLE-Scan-Timeout.
  final Duration scanTimeout;

  const BleConfig({
    this.connectTimeout = const Duration(seconds: 10),
    this.commandTimeout = const Duration(seconds: 5),
    this.maxRetries = 3,
    this.retryDelay = const Duration(milliseconds: 500),
    this.scanTimeout = const Duration(seconds: 10),
  });
}

/// Produktions-OBD2-Service über Bluetooth Low Energy (BLE).
///
/// Implementiert [Obd2Service] für echte ELM327-Dongles.
/// Entscheidung D12: Nur BLE, kein WiFi, kein USB.
/// Entscheidung D16: Interface-Pattern mit 3 Implementierungen.
///
/// Features:
/// - BLE-Scan nach OBD2-Dongles (OBDII Service UUID)
/// - ELM327 AT-Initialisierung
/// - Dongle-Klon-Erkennung (AT I) → obd2-reference.md §6
/// - Error-Handling mit konfigurierbarem Retry
/// - Safety Guard: Mode 04/08 blockiert
class BleObd2Service implements Obd2Service {
  /// BLE-Konfiguration.
  final BleConfig config;

  /// Verbundenes BLE-Gerät.
  BluetoothDevice? _device;

  /// Write-Characteristic für OBD2-Commands.
  BluetoothCharacteristic? _writeChar;

  /// Notify-Characteristic für OBD2-Responses.
  BluetoothCharacteristic? _notifyChar;

  /// Response-Buffer (ELM327 sendet stückweise).
  final StringBuffer _responseBuffer = StringBuffer();

  /// Completer für aktuelle Command-Response.
  Completer<String>? _pendingResponse;

  /// Silence-Timeout: Wenn Daten kommen aber kein '>' innerhalb von 1s,
  /// akzeptiere die partielle Antwort (BLE-Notification mit '>' ging verloren).
  Timer? _silenceTimer;

  /// Subscription für BLE-Notifications.
  StreamSubscription<List<int>>? _notifySubscription;

  /// Subscription für BLE-Connection-State.
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;

  /// Verbindungsstatus.
  Obd2ConnectionState _connectionState = Obd2ConnectionState.disconnected;
  final StreamController<Obd2ConnectionState> _stateController =
      StreamController<Obd2ConnectionState>.broadcast();

  /// Dongle-Info nach erfolgreicher Verbindung (null wenn nicht verbunden).
  DongleInfo? dongleInfo;

  /// Optionaler Session-Logger für Beta-Tester-Logging.
  ///
  /// Wenn gesetzt und [BleSessionLogger.isEnabled] true, werden alle
  /// TX/RX/Events/Errors persistiert im Ring-Buffer.
  BleSessionLogger? sessionLogger;

  BleObd2Service({
    this.config = const BleConfig(),
    this.sessionLogger,
  });

  @override
  Obd2ConnectionState get currentConnectionState => _connectionState;

  @override
  Stream<Obd2ConnectionState> get connectionStateStream =>
      _stateController.stream;

  void _updateState(Obd2ConnectionState state) {
    _connectionState = state;
    _stateController.add(state);
  }


  /// Scanne nach BLE-Dongles (zeigt ALLE gefundenen Geräte, kein Name-Filter).
  ///
  /// Gibt einen Stream von allen ScanResults zurück.
  Stream<ScanResult> scanForDongles() {
    return FlutterBluePlus.onScanResults.expand((results) => results);
  }

  /// Starte BLE-Scan.
  ///
  /// `androidUsesFineLocation: false` weil AndroidManifest BLUETOOTH_SCAN
  /// mit `neverForLocation` deklariert. Auf Android 12+ (API 31+) wird
  /// keine Location-Permission mehr benötigt.
  Future<void> startScan() async {
    await FlutterBluePlus.startScan(
      timeout: config.scanTimeout,
      androidUsesFineLocation: false,
    );
  }

  /// Stoppe BLE-Scan.
  Future<void> stopScan() async {
    await FlutterBluePlus.stopScan();
  }


  @override
  Future<void> connect(String deviceId) async {
    _updateState(Obd2ConnectionState.connecting);

    try {
      _device = BluetoothDevice.fromId(deviceId);
      _log('Connecting to $deviceId');

      try {
        await _device!.removeBond();
        _log('Stale bond removed');
      } catch (_) {
      }

      await Future<void>.delayed(const Duration(milliseconds: 500));

      await _device!.connect(
        license: License.free,
        timeout: config.connectTimeout,
        autoConnect: false,
      );

      _connectionSubscription =
          _device!.connectionState.listen(_onConnectionStateChange);

      try {
        await _device!.requestMtu(512);
        _log('MTU negotiated');
      } catch (e) {
        _log('MTU negotiation failed (using default): $e');
      }

      final services = await _device!.discoverServices();
      _findObd2Characteristics(services);

      if (_writeChar == null || _notifyChar == null) {
        throw const Obd2ConnectionException(
          'OBD2-Characteristics nicht gefunden — '
          'ist das ein ELM327-Dongle?',
        );
      }

      await _notifyChar!.setNotifyValue(true);
      _notifySubscription = _notifyChar!.onValueReceived.listen(_onData);

      await _initializeElm327();

      dongleInfo = await _detectClone();
      if (dongleInfo!.isClone) {
        _log('WARNUNG: Dongle ist wahrscheinlich ein Klon '
            '(${dongleInfo!.firmwareVersion})');
      }

      _updateState(Obd2ConnectionState.connected);
      _log('Connected & initialized');
      sessionLogger?.logEvent(
        'Connected to $deviceId '
        '(FW: ${dongleInfo?.firmwareVersion ?? "unknown"}, '
        'clone: ${dongleInfo?.isClone ?? false})',
      );
    } on TimeoutException {
      _updateState(Obd2ConnectionState.error);
      sessionLogger?.logError('Connect timeout: $deviceId');
      throw const Obd2ConnectionException(
        'BLE-Verbindung Timeout — Dongle in Reichweite?',
      );
    } on Obd2ConnectionException catch (e) {
      _updateState(Obd2ConnectionState.error);
      sessionLogger?.logError('Connect failed: ${e.message}');
      rethrow;
    } catch (e) {
      _updateState(Obd2ConnectionState.error);
      sessionLogger?.logError('Connect error: $e');
      throw Obd2ConnectionException('BLE-Verbindungsfehler: $e');
    }
  }

  @override
  Future<void> disconnect() async {
    _silenceTimer?.cancel();
    _silenceTimer = null;
    await _notifySubscription?.cancel();
    _notifySubscription = null;
    await _connectionSubscription?.cancel();
    _connectionSubscription = null;
    _pendingResponse?.completeError(
      StateError('Verbindung getrennt'),
    );
    _pendingResponse = null;
    sessionLogger?.logEvent('Disconnected');
    try {
      await _device?.disconnect();
    } catch (_) {
      // Ignore disconnect errors
    }
    _device = null;
    _writeChar = null;
    _notifyChar = null;
    dongleInfo = null;
    _updateState(Obd2ConnectionState.disconnected);
    _log('Disconnected');
  }


  @override
  Future<String> sendCommand(String command) async {
    _ensureConnected();

    if (!isCommandSafe(command)) {
      throw UnsafeCommandException(command);
    }

    return _sendWithRetry(command);
  }

  /// Sende Command mit Retry-Logik.
  Future<String> _sendWithRetry(String command) async {
    var lastError = '';
    for (var attempt = 0; attempt <= config.maxRetries; attempt++) {
      try {
        return await _sendRaw(command);
      } on Obd2ConnectionException catch (e) {
        lastError = e.message;
        if (attempt < config.maxRetries) {
          _log('Retry ${attempt + 1}/${config.maxRetries}: $command');
          await Future<void>.delayed(config.retryDelay);
        }
      } on TimeoutException {
        lastError = 'Command timeout: $command';
        if (attempt < config.maxRetries) {
          _log('Timeout retry ${attempt + 1}/${config.maxRetries}: $command');
          await Future<void>.delayed(config.retryDelay);
        }
      }
    }
    throw Obd2ConnectionException(
      'Befehl fehlgeschlagen nach ${config.maxRetries + 1} Versuchen: '
      '$lastError',
    );
  }

  /// Sende rohen Command ohne Retry.
  Future<String> _sendRaw(String command) async {
    _silenceTimer?.cancel();
    if (_pendingResponse != null && !_pendingResponse!.isCompleted) {
      _pendingResponse!.completeError(
        const Obd2ConnectionException('Neuer Befehl überschreibt ausstehenden'),
      );
    }
    final completer = Completer<String>();
    _pendingResponse = completer;
    _responseBuffer.clear();
    _lastChunkHash = 0;

    final cmdBytes = utf8.encode('$command\r');
    final useWriteWithoutResponse =
        _writeChar!.properties.writeWithoutResponse &&
        !_writeChar!.properties.write;
    await _writeChar!.write(cmdBytes, withoutResponse: useWriteWithoutResponse);
    _log('TX: $command');
    sessionLogger?.logTx(command);

    try {
      final response = await completer.future.timeout(config.commandTimeout);
      _log('RX: $response');
      sessionLogger?.logRx(response);
      return response;
    } on TimeoutException {
      _pendingResponse = null;
      _log('TIMEOUT nach ${config.commandTimeout.inSeconds}s für: $command '
          '(Buffer: ${_responseBuffer.length} Bytes, '
          'Inhalt: "${_responseBuffer.toString().replaceAll('\r', '\\r').replaceAll('\n', '\\n')}")');
      sessionLogger?.logError(
        'TIMEOUT ${config.commandTimeout.inSeconds}s: $command',
      );
      rethrow;
    }
  }

  @override
  Future<PidResponse> readPid(int pid) async {
    final hex = pid.toRadixString(16).toUpperCase().padLeft(2, '0');
    final response = await sendCommand('01$hex');
    return PidResponse(
      pid: pid,
      rawBytes: _parseHexBytes(response),
      rawResponse: response,
    );
  }

  @override
  Future<Map<int, PidResponse>> readPids(List<int> pids) async {
    final results = <int, PidResponse>{};
    for (final pid in pids) {
      results[pid] = await readPid(pid);
    }
    return results;
  }

  @override
  Future<Set<int>> discoverSupportedPids() async {
    _ensureConnected();
    final supported = <int>{};

    final response00 = await sendCommand('0100');
    supported.addAll(_parseSupportedPids(response00, 0x00));

    if (supported.contains(0x20)) {
      final response20 = await sendCommand('0120');
      supported.addAll(_parseSupportedPids(response20, 0x20));
    }

    if (supported.contains(0x40)) {
      final response40 = await sendCommand('0140');
      supported.addAll(_parseSupportedPids(response40, 0x40));
    }

    return supported;
  }

  @override
  Future<PidResponse> readReadiness() async {
    return readPid(0x01);
  }

  @override
  Future<String> readDtcRaw() async {
    return sendCommand('03');
  }

  @override
  Future<String> readVinRaw() async {
    return sendCommand('0902');
  }


  /// Finde die ELM327 Write/Notify Characteristics.
  ///
  /// ELM327 BLE-Dongles nutzen typischerweise:
  /// - Service UUID: FFF0 oder 18F0
  /// - Write Char:   FFF1 oder 2AF1
  /// - Notify Char:  FFF2 oder 2AF2
  /// Manche Dongles nutzen auch den SPP-over-BLE Service.
  void _findObd2Characteristics(List<BluetoothService> services) {
    for (final service in services) {
      final svcUuid = service.uuid.toString().toLowerCase();
      _log('Service: $svcUuid '
          '(${service.characteristics.length} chars)');
      for (final char in service.characteristics) {
        final p = char.properties;
        _log('  Char: ${char.uuid} — '
            'write=${p.write} wnr=${p.writeWithoutResponse} '
            'notify=${p.notify} indicate=${p.indicate} '
            'read=${p.read}');
      }
    }

    final knownServiceUuids = [
      'fff0', '18f0', 'e7810a71-73ae-499d-8c15-faa9aef0c3f2',
      'ffe0',
      '0000ffe0', '0000fff0',
    ];

    for (final service in services) {
      final svcUuid = service.uuid.toString().toLowerCase();
      final isObd2Service = knownServiceUuids.any(
        (uuid) => svcUuid.contains(uuid),
      );

      if (isObd2Service) {
        _log('OBD2 service found: $svcUuid');
        for (final char in service.characteristics) {
          final props = char.properties;
          if (props.write || props.writeWithoutResponse) {
            _writeChar ??= char;
          }
          if (props.notify || props.indicate) {
            _notifyChar ??= char;
          }
        }
      }
    }

    if (_writeChar == null || _notifyChar == null) {
      _log('FALLBACK: OBD2 service nicht über bekannte UUIDs gefunden');
      for (final service in services) {
        for (final char in service.characteristics) {
          final props = char.properties;
          if (_writeChar == null &&
              (props.write || props.writeWithoutResponse)) {
            _writeChar = char;
            _log('Fallback write: ${char.uuid}');
          }
          if (_notifyChar == null && (props.notify || props.indicate)) {
            _notifyChar = char;
            _log('Fallback notify: ${char.uuid}');
          }
        }
      }
    }

    _log('Write Char: ${_writeChar?.uuid}');
    _log('Notify Char: ${_notifyChar?.uuid}');
  }

  /// ELM327 AT-Initialisierung (identisch zu EmulatorObd2Service).
  Future<void> _initializeElm327() async {
    await _sendRaw('ATZ');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await _sendRaw('ATE0');
    await _sendRaw('ATL0');
    await _sendRaw('ATS1');
    await _sendRaw('ATH0');
    await _sendRaw('ATSP0');
  }

  /// Dongle-Klon-Erkennung via AT I.
  ///
  /// obd2-reference.md §6:
  /// - "ELM327 v1.5" = 100% Klon (Version gab es nie)
  /// - "ELM327 v2.1" bei <20€ = 99% Klon
  /// - Echte ELM327 haben v2.2+ oder v2.3+
  Future<DongleInfo> _detectClone() async {
    try {
      final firmware = await _sendRaw('ATI');
      return analyzeCloneStatus(firmware.trim());
    } catch (_) {
      return const DongleInfo(
        firmwareVersion: 'unknown',
        isClone: false,
        cloneProbability: 0.5,
        warningKey: 'dongleCloneUnknown',
      );
    }
  }


  /// Letzter empfangener Chunk (Zeitstempel + Hash) für Deduplication.
  /// flutter_blue_plus liefert auf manchen Plattformen (macOS, manche Android)
  /// jede Notification doppelt. Ohne Guard kann das Duplikat den NÄCHSTEN
  /// _pendingResponse-Completer füllen (Race Condition).
  int _lastChunkHash = 0;
  int _lastChunkTime = 0;

  void _onData(List<int> data) {
    if (_pendingResponse == null || _pendingResponse!.isCompleted) {
      return;
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final hash = Object.hashAll(data);
    if (hash == _lastChunkHash && (now - _lastChunkTime) < 50) {
      _log('BLE duplicate notification suppressed (${data.length}B)');
      return;
    }
    _lastChunkHash = hash;
    _lastChunkTime = now;

    if (_responseBuffer.length + data.length > kMaxBleBufferSize) {
      _log('BLE buffer overflow — truncating');
      _pendingResponse?.completeError(
        const Obd2ConnectionException('BLE-Antwort zu groß (>4 KB)'),
      );
      _pendingResponse = null;
      _responseBuffer.clear();
      return;
    }

    _silenceTimer?.cancel();

    final chunk = utf8.decode(data, allowMalformed: true);
    _responseBuffer.write(chunk);
    _log('BLE chunk (${data.length}B): '
        '${chunk.replaceAll('\r', '\\r').replaceAll('\n', '\\n')}');

    final content = _responseBuffer.toString();
    if (content.contains('>')) {
      final response = content
          .replaceAll('>', '')
          .replaceAll('\r', ' ')
          .replaceAll('\n', ' ')
          .trim();

      _log('BLE complete response: "$response"');
      _pendingResponse?.complete(response);
      _pendingResponse = null;
      _responseBuffer.clear();
    } else if (_pendingResponse != null) {
      _silenceTimer = Timer(const Duration(seconds: 1), () {
        if (_pendingResponse != null && !_pendingResponse!.isCompleted) {
          final partial = _responseBuffer
              .toString()
              .replaceAll('\r', ' ')
              .replaceAll('\n', ' ')
              .trim();
          if (partial.isNotEmpty) {
            _log('BLE silence timeout — accepting partial response '
                '(missing ">": BLE notification likely lost): "$partial"');
            _pendingResponse?.complete(partial);
            _pendingResponse = null;
            _responseBuffer.clear();
          }
        }
      });
    }
  }

  void _onConnectionStateChange(BluetoothConnectionState state) {
    if (state == BluetoothConnectionState.disconnected &&
        _connectionState != Obd2ConnectionState.disconnected) {
      _log('BLE disconnected unexpectedly');
      _silenceTimer?.cancel();
      _silenceTimer = null;
      if (_pendingResponse != null && !_pendingResponse!.isCompleted) {
        _pendingResponse!.completeError(
          const Obd2ConnectionException('BLE-Verbindung unerwartet getrennt'),
        );
      }
      _pendingResponse = null;
      _responseBuffer.clear();
      _updateState(Obd2ConnectionState.disconnected);
    }
  }

  void _ensureConnected() {
    if (_connectionState != Obd2ConnectionState.connected) {
      throw StateError('BleObd2Service: Nicht verbunden');
    }
  }


  /// Parse PID-Support-Bitmask (32 Bits = 4 Bytes).
  Set<int> _parseSupportedPids(String response, int baseOffset) {
    final bytes = _parseHexBytes(response);
    if (bytes.length < 6) return {};

    final supported = <int>{};
    for (var byteIdx = 0; byteIdx < 4; byteIdx++) {
      final byte = bytes[2 + byteIdx];
      for (var bit = 7; bit >= 0; bit--) {
        if (byte & (1 << bit) != 0) {
          final pid = baseOffset + (byteIdx * 8) + (7 - bit) + 1;
          supported.add(pid);
        }
      }
    }
    return supported;
  }

  List<int> _parseHexBytes(String response) {
    final clean = response.replaceAll(RegExp(r'[^0-9A-Fa-f\s]'), '').trim();
    if (clean.isEmpty) return [];

    if (clean.contains(' ')) {
      return clean
          .split(RegExp(r'\s+'))
          .where((s) => s.isNotEmpty)
          .map((s) => int.tryParse(s, radix: 16))
          .whereType<int>()
          .toList();
    }

    final bytes = <int>[];
    for (var i = 0; i + 1 < clean.length; i += 2) {
      final pair = clean.substring(i, i + 2);
      final value = int.tryParse(pair, radix: 16);
      if (value != null) bytes.add(value);
    }
    return bytes;
  }

  void _log(String message) {
    if (kDebugMode) {
      debugPrint('[BleObd2] $message');
    }
  }

  /// Aufräumen — IMMER aufrufen wenn Service nicht mehr benötigt wird.
  Future<void> dispose() async {
    await disconnect();
    await _stateController.close();
  }
}


/// Analysiere Firmware-String auf Klon-Indikatoren.
///
/// Öffentlich für Unit-Tests und potenzielle Wiederverwendung.
/// Siehe obd2-reference.md §6 für Hintergründe.
DongleInfo analyzeCloneStatus(String firmware) {
  final upper = firmware.toUpperCase();

  if (upper.contains('V1.5') || upper.contains('V 1.5')) {
    return DongleInfo(
      firmwareVersion: firmware,
      isClone: true,
      cloneProbability: 1.0,
      warningKey: 'dongleCloneV15',
    );
  }

  if (upper.contains('V2.1') || upper.contains('V 2.1')) {
    return DongleInfo(
      firmwareVersion: firmware,
      isClone: true,
      cloneProbability: 0.95,
      warningKey: 'dongleCloneV21',
    );
  }

  final versionMatch = RegExp(r'V\s*(\d+)\.(\d+)').firstMatch(upper);
  if (versionMatch != null) {
    final major = int.tryParse(versionMatch.group(1)!) ?? 0;
    final minor = int.tryParse(versionMatch.group(2)!) ?? 0;
    if (major < 2 || (major == 2 && minor < 2)) {
      return DongleInfo(
        firmwareVersion: firmware,
        isClone: true,
        cloneProbability: 0.8,
        warningKey: 'dongleCloneLowVersion',
      );
    }
  }

  return DongleInfo(
    firmwareVersion: firmware,
    isClone: false,
    cloneProbability: 0.1,
  );
}
