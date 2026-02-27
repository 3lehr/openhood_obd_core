import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'obd2_service.dart';
import 'safety_guard.dart';

/// OBD2-Service für den Ircama ELM327-Emulator via TCP/IP.
///
/// NUR für Entwicklung und Tests — NICHT für Produktion.
/// Konsil C05: Emulator-First bis Closed Beta.
class EmulatorObd2Service implements Obd2Service {
  /// TCP Host (Standard: localhost).
  final String host;

  /// TCP Port (Standard: 35000 = Ircama-Emulator).
  final int port;

  /// Timeout für einzelne Commands.
  final Duration commandTimeout;

  Socket? _socket;
  Obd2ConnectionState _connectionState = Obd2ConnectionState.disconnected;
  final StreamController<Obd2ConnectionState> _stateController =
      StreamController<Obd2ConnectionState>.broadcast();

  /// Buffer für eingehende Daten.
  final StringBuffer _responseBuffer = StringBuffer();

  /// Completer für die aktuelle Command-Response.
  Completer<String>? _pendingResponse;

  EmulatorObd2Service({
    this.host = '127.0.0.1',
    this.port = 35000,
    this.commandTimeout = const Duration(seconds: 5),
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

  @override
  Future<void> connect(String deviceId) async {
    _updateState(Obd2ConnectionState.connecting);

    try {
      _socket = await Socket.connect(host, port);
      _log('TCP connected to $host:$port');

      _socket!.listen(
        _onData,
        onError: _onError,
        onDone: _onDone,
      );

      await _initializeElm327();

      _updateState(Obd2ConnectionState.connected);
      _log('ELM327 initialized');
    } on SocketException catch (e) {
      _updateState(Obd2ConnectionState.error);
      throw Obd2ConnectionException(
        'TCP-Verbindung zu $host:$port fehlgeschlagen: $e',
      );
    }
  }

  @override
  Future<void> disconnect() async {
    await _socket?.close();
    _socket = null;
    _pendingResponse?.completeError(
      StateError('Verbindung getrennt'),
    );
    _pendingResponse = null;
    _updateState(Obd2ConnectionState.disconnected);
    _log('Disconnected');
  }

  @override
  Future<String> sendCommand(String command) async {
    _ensureConnected();

    if (!isCommandSafe(command)) {
      throw UnsafeCommandException(command);
    }

    final completer = Completer<String>();
    _pendingResponse = completer;
    _responseBuffer.clear();

    final cmdBytes = utf8.encode('$command\r');
    _socket!.add(cmdBytes);
    _log('TX: $command');

    try {
      final response = await completer.future.timeout(commandTimeout);
      _log('RX: $response');
      return response;
    } on TimeoutException {
      _pendingResponse = null;
      throw const Obd2ConnectionException(
        'Command timeout — keine Antwort vom Emulator',
      );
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


  Future<void> _initializeElm327() async {
    await sendCommand('ATZ');
    await sendCommand('ATE0');
    await sendCommand('ATL0');
    await sendCommand('ATS0');
    await sendCommand('ATH0');
    await sendCommand('ATSP0');
  }

  void _onData(List<int> data) {
    final chunk = utf8.decode(data, allowMalformed: true);
    _responseBuffer.write(chunk);

    final content = _responseBuffer.toString();
    if (content.contains('>')) {
      final response = content
          .replaceAll('>', '')
          .replaceAll('\r', ' ')
          .replaceAll('\n', ' ')
          .trim();

      _pendingResponse?.complete(response);
      _pendingResponse = null;
      _responseBuffer.clear();
    }
  }

  void _onError(Object error) {
    _log('Socket error: $error');
    _pendingResponse?.completeError(
      Obd2ConnectionException('Socket error: $error'),
    );
    _pendingResponse = null;
    _updateState(Obd2ConnectionState.error);
  }

  void _onDone() {
    _log('Socket closed by server');
    _pendingResponse?.completeError(
      const Obd2ConnectionException('Verbindung vom Server geschlossen'),
    );
    _pendingResponse = null;
    _updateState(Obd2ConnectionState.disconnected);
  }

  void _ensureConnected() {
    if (_connectionState != Obd2ConnectionState.connected) {
      throw StateError('EmulatorObd2Service: Nicht verbunden');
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
    return clean
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .map((s) => int.parse(s, radix: 16))
        .toList();
  }

  void _log(String message) {
    developer.log(message, name: 'EmulatorObd2');
  }

  /// Aufräumen.
  Future<void> dispose() async {
    await disconnect();
    await _stateController.close();
  }
}
