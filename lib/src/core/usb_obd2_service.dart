import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:usb_serial/usb_serial.dart';
import 'package:usb_serial/transaction.dart';

import 'obd2_service.dart';
import 'safety_guard.dart';

/// USB-Serial Verbindungs-Konfiguration.
class UsbConfig {
  /// Baudrate für die serielle Verbindung.
  ///
  /// ELM327-Standard: 38400 (v1.x) oder 115200 (v2.x).
  /// Wir probieren 38400 zuerst, Fallback auf 115200.
  final int baudRate;

  /// Timeout für einzelne OBD2-Commands.
  final Duration commandTimeout;

  /// Maximale Retry-Versuche bei Fehlern.
  final int maxRetries;

  /// Pause zwischen Retry-Versuchen.
  final Duration retryDelay;

  const UsbConfig({
    this.baudRate = 38400,
    this.commandTimeout = const Duration(seconds: 5),
    this.maxRetries = 3,
    this.retryDelay = const Duration(milliseconds: 500),
  });
}

/// Produktion-OBD2-Service über USB-Serial (Android-only).
///
/// Implementiert [Obd2Service] für USB-ELM327-Dongles über USB-OTG.
/// Entscheidung D12 (rev. K-36): BLE + USB (Android). Kein WiFi.
///
/// Unterstützte Chips: FTDI, CH340, CP210x, PL2303, CDC/ACM.
/// Package: usb_serial (BSD-3-Clause).
///
/// Features:
/// - USB-Geräteerkennung (Vendor/Product-ID Matching)
/// - ELM327 AT-Initialisierung (identisch zu BLE)
/// - Transaction API mit Prompt-Terminator ('>')
/// - Safety Guard: Mode 04/08 blockiert
class UsbObd2Service implements Obd2Service {
  /// USB-Konfiguration.
  final UsbConfig config;

  /// Aktives USB-Port.
  UsbPort? _port;

  /// Transaction-Objekt für Request/Response-Paare.
  Transaction<String>? _transaction;

  /// Aktuell verbundenes USB-Gerät (null wenn nicht verbunden).
  ///
  /// Nützlich für UI-Anzeige (Gerätename) und Diagnostics-Logging.
  UsbDevice? get connectedDevice => _device;
  UsbDevice? _device;

  /// Verbindungsstatus.
  Obd2ConnectionState _connectionState = Obd2ConnectionState.disconnected;
  final StreamController<Obd2ConnectionState> _stateController =
      StreamController<Obd2ConnectionState>.broadcast();

  UsbObd2Service({
    this.config = const UsbConfig(),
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


  /// Prüfe ob ein USB-OBD2-Dongle angeschlossen ist.
  ///
  /// Gibt das erste erkannte OBD2-fähige USB-Gerät zurück,
  /// oder `null` wenn keins angeschlossen.
  static Future<UsbDevice?> findConnectedDongle() async {
    if (kIsWeb) return null;

    try {
      final devices = await UsbSerial.listDevices();
      for (final device in devices) {
        if (_isObd2Device(device)) {
          return device;
        }
      }
    } catch (_) {
    }
    return null;
  }

  /// Alle angeschlossenen USB-OBD2-Geräte auflisten.
  static Future<List<UsbDevice>> listDongles() async {
    if (kIsWeb) return const [];

    try {
      final devices = await UsbSerial.listDevices();
      return devices.where(_isObd2Device).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Stream für USB-Attach/Detach-Events.
  ///
  /// `true` = USB-Dongle erkannt, `false` = entfernt.
  static Stream<bool> usbStatusStream() {
    return UsbSerial.usbEventStream!.asyncMap((event) async {
      if (event.event == UsbEvent.ACTION_USB_ATTACHED) {
        final device = event.device;
        return device != null && _isObd2Device(device);
      }
      return false;
    });
  }

  /// Prüfe ob ein USB-Gerät ein typischer OBD2-Dongle ist.
  ///
  /// Erkennung über bekannte Vendor+Product-IDs und
  /// USB-Chipset-Typen (FTDI, CH340, CP210x, CDC).
  static bool _isObd2Device(UsbDevice device) {
    final vid = device.vid ?? 0;
    final pid = device.pid ?? 0;
    final productName = (device.productName ?? '').toUpperCase();

    if (vid == 0x0403 && (pid == 0x6001 || pid == 0x6015)) return true;

    if (vid == 0x10C4 && pid == 0xEA60) return true;

    if (vid == 0x067B && pid == 0x2303) return true;

    if (vid == 0x1A86 && (pid == 0x7523 || pid == 0x5523)) return true;

    if (vid == 0x1A86 && pid == 0x55D4) return true;

    if (productName.contains('ELM327') ||
        productName.contains('OBD') ||
        productName.contains('OBDII')) {
      return true;
    }

    return false;
  }


  @override
  Future<void> connect(String deviceId) async {
    _updateState(Obd2ConnectionState.connecting);

    try {
      final devices = await UsbSerial.listDevices();
      UsbDevice? target;
      for (final d in devices) {
        if (d.deviceId.toString() == deviceId || d.productName == deviceId) {
          target = d;
          break;
        }
      }

      if (target == null) {
        final dongles = await listDongles();
        if (dongles.isEmpty) {
          throw const Obd2ConnectionException(
            'Kein USB-OBD2-Dongle gefunden. '
            'Bitte per USB-OTG-Kabel verbinden.',
          );
        }
        target = dongles.first;
      }

      _device = target;
      _log('Connecting to USB: ${target.productName} '
          '(VID:0x${target.vid?.toRadixString(16)}, '
          'PID:0x${target.pid?.toRadixString(16)})');

      _port = await target.create();
      if (_port == null) {
        throw const Obd2ConnectionException(
          'USB-Port konnte nicht erstellt werden.',
        );
      }

      final opened = await _port!.open();
      if (!opened) {
        throw const Obd2ConnectionException(
          'USB-Port konnte nicht geöffnet werden. '
          'Bitte USB-Berechtigung erteilen.',
        );
      }

      await _port!.setDTR(true);
      await _port!.setRTS(true);
      _port!.setPortParameters(
        config.baudRate,
        UsbPort.DATABITS_8,
        UsbPort.STOPBITS_1,
        UsbPort.PARITY_NONE,
      );

      _transaction = Transaction.stringTerminated(
        _port!.inputStream!,
        Uint8List.fromList([0x3E]),
      );

      await _initializeElm327();

      _updateState(Obd2ConnectionState.connected);
      _log('Connected & initialized via USB');
    } on Obd2ConnectionException {
      _updateState(Obd2ConnectionState.error);
      rethrow;
    } catch (e) {
      _updateState(Obd2ConnectionState.error);
      throw Obd2ConnectionException('USB-Verbindungsfehler: $e');
    }
  }

  @override
  Future<void> disconnect() async {
    _transaction?.dispose();
    _transaction = null;
    _port?.close();
    _port = null;
    _device = null;
    _updateState(Obd2ConnectionState.disconnected);
    _log('USB disconnected');
  }


  /// ELM327 Reset + Konfiguration.
  ///
  /// Identisch zu BLE — AT-Befehle sind protokollunabhängig.
  Future<void> _initializeElm327() async {
    await _sendRaw('ATZ');
    await _sendRaw('ATE0');
    await _sendRaw('ATL0');
    await _sendRaw('ATS0');
    await _sendRaw('ATH0');
    await _sendRaw('ATSP0');
    _log('ELM327 initialized (USB)');
  }


  @override
  Future<String> sendCommand(String command) async {
    if (!isCommandSafe(command)) {
      throw UnsafeCommandException(command);
    }

    _ensureConnected();

    return _sendWithRetry(command);
  }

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
          _log('Timeout retry ${attempt + 1}: $command');
          await Future<void>.delayed(config.retryDelay);
        }
      }
    }
    throw Obd2ConnectionException(
      'Befehl fehlgeschlagen nach ${config.maxRetries + 1} Versuchen: '
      '$lastError',
    );
  }

  /// Sende einen rohen Command über USB-Serial.
  ///
  /// Nutzt die Transaction-API: Sende Befehl + \r,
  /// warte auf Antwort bis zum '>'-Prompt.
  Future<String> _sendRaw(String command) async {
    if (_port == null || _transaction == null) {
      throw const Obd2ConnectionException('USB-Port nicht geöffnet.');
    }

    final cmdBytes = Uint8List.fromList('$command\r'.codeUnits);
    final response = await _transaction!.transaction(
      _port!,
      cmdBytes,
      config.commandTimeout,
    );

    if (response == null) {
      throw Obd2ConnectionException('USB-Timeout für Befehl: $command');
    }

    return _cleanResponse(response, command);
  }

  /// Response säubern — Echo und Whitespace entfernen.
  String _cleanResponse(String response, String command) {
    var cleaned = response.trim();

    if (cleaned.startsWith(command)) {
      cleaned = cleaned.substring(command.length).trim();
    }

    cleaned = cleaned
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .trim();

    return cleaned;
  }

  void _ensureConnected() {
    if (_connectionState != Obd2ConnectionState.connected) {
      throw const Obd2ConnectionException(
        'USB-OBD2-Dongle nicht verbunden.',
      );
    }
  }


  @override
  Future<PidResponse> readPid(int pid) async {
    final hex = pid.toRadixString(16).padLeft(2, '0').toUpperCase();
    final response = await sendCommand('01$hex');

    final bytes = _parseHexResponse(response);
    return PidResponse(pid: pid, rawBytes: bytes, rawResponse: response);
  }

  @override
  Future<Map<int, PidResponse>> readPids(List<int> pids) async {
    final results = <int, PidResponse>{};
    for (final pid in pids) {
      try {
        results[pid] = await readPid(pid);
      } on Obd2ConnectionException {
      }
    }
    return results;
  }

  @override
  Future<Set<int>> discoverSupportedPids() async {
    final supported = <int>{};

    try {
      final response = await sendCommand('0100');
      final bitmap = _parseSupportedPids(response, 0);
      supported.addAll(bitmap);
    } catch (_) {
      return supported;
    }

    if (supported.contains(0x20)) {
      try {
        final response = await sendCommand('0120');
        supported.addAll(_parseSupportedPids(response, 0x20));
      } catch (_) {}
    }

    if (supported.contains(0x40)) {
      try {
        final response = await sendCommand('0140');
        supported.addAll(_parseSupportedPids(response, 0x40));
      } catch (_) {}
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


  /// Hex-Response parsen: "41 0C 1A F8" → [0x1A, 0xF8] (ohne Header).
  List<int> _parseHexResponse(String response) {
    final cleaned = response.replaceAll(RegExp(r'\s+'), ' ').trim();
    final parts = cleaned.split(' ');

    if (parts.length < 3) return [];

    return parts
        .skip(2)
        .map((hex) => int.tryParse(hex, radix: 16) ?? 0)
        .toList();
  }

  /// Supported-PID-Bitmap parsen.
  Set<int> _parseSupportedPids(String response, int offset) {
    final supported = <int>{};
    final cleaned = response.replaceAll(RegExp(r'\s+'), ' ').trim();
    final parts = cleaned.split(' ');

    if (parts.length < 6) return supported;

    final bytes = parts
        .skip(2)
        .take(4)
        .map((hex) => int.tryParse(hex, radix: 16) ?? 0)
        .toList();

    if (bytes.length < 4) return supported;

    final bitmap =
        (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];

    for (var bit = 0; bit < 32; bit++) {
      if (bitmap & (1 << (31 - bit)) != 0) {
        supported.add(offset + bit + 1);
      }
    }

    return supported;
  }

  void _log(String message) {
    // ignore: avoid_print
    if (kDebugMode) debugPrint('[UsbOBD2] $message');
  }

  /// Ressourcen freigeben.
  void dispose() {
    _transaction?.dispose();
    _port?.close();
    _connectionState = Obd2ConnectionState.disconnected;
    if (!_stateController.isClosed) {
      _stateController.add(Obd2ConnectionState.disconnected);
      _stateController.close();
    }
  }
}
