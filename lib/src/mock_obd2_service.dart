import 'dart:async';

import 'obd2_service.dart';
import 'safety_guard.dart';

/// Vordefinierte Test-Szenarien für MockObd2Service.
///
/// Konsil C02: 6 Szenarien (S1-S6) für Emulator/Mock-Tests.
/// Konsil C06: MockObd2Service mit Szenario-System.
enum MockScenario {
  /// S1: Gesundes Auto — keine DTCs, alle Monitore ready, MIL aus.
  healthyCar,

  /// S2: Auto mit 2 aktiven DTCs — MIL an, P0301 + P0420.
  activeDtcs,

  /// S3: Frisch gelöschte DTCs — MIL aus, Monitore incomplete.
  /// → App soll ROT zeigen (Verdacht auf Löschung).
  freshlyCleared,

  /// S4: Altes Auto — wenige Monitore verfügbar, nur Basisdaten.
  legacyVehicle,

  /// S5: Verbindungsproblem — Timeout/Disconnect nach Connect.
  connectionError,

  /// S6: Nicht unterstützte PIDs — Vehicle meldet kaum PIDs.
  limitedPids,
}

/// Mock-Implementierung von [Obd2Service] für Unit Tests.
///
/// Konsil C06: 80+ Unit Tests sollen gegen diese Implementierung laufen.
/// Jedes Szenario liefert deterministische OBD2-Responses.
class MockObd2Service implements Obd2Service {
  /// Das aktive Test-Szenario.
  final MockScenario scenario;

  /// Künstliche Verzögerung pro Befehl (simuliert BLE-Latenz).
  final Duration responseDelay;

  /// Verbindungsstatus.
  Obd2ConnectionState _connectionState = Obd2ConnectionState.disconnected;
  final StreamController<Obd2ConnectionState> _stateController =
      StreamController<Obd2ConnectionState>.broadcast();

  /// Log aller gesendeten Commands (für Test-Assertions).
  final List<String> commandLog = [];

  MockObd2Service({
    this.scenario = MockScenario.healthyCar,
    this.responseDelay = Duration.zero,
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
    await Future<void>.delayed(responseDelay);

    if (scenario == MockScenario.connectionError) {
      _updateState(Obd2ConnectionState.error);
      throw const Obd2ConnectionException(
        'Mock: Verbindung fehlgeschlagen (Szenario S5)',
      );
    }

    _updateState(Obd2ConnectionState.connected);
  }

  @override
  Future<void> disconnect() async {
    _updateState(Obd2ConnectionState.disconnected);
  }

  @override
  Future<String> sendCommand(String command) async {
    _ensureConnected();
    commandLog.add(command);
    await Future<void>.delayed(responseDelay);

    final trimmed = command.trim().toUpperCase();

    if (!isCommandSafe(command)) {
      throw UnsafeCommandException(command);
    }

    return _mockResponse(trimmed);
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
    return switch (scenario) {
      MockScenario.limitedPids => {0x01, 0x04, 0x05, 0x0C, 0x0D},
      MockScenario.legacyVehicle => {
        0x01, 0x03, 0x04, 0x05, 0x0C, 0x0D, 0x0E, 0x0F, 0x11,
      },
      _ => {
        0x01, 0x03, 0x04, 0x05, 0x06, 0x07,
        0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11,
        0x13, 0x14, 0x15, 0x1C, 0x1F, 0x21, 0x2F, 0x31,
        0x33, 0x3C, 0x3D, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47,
        0x49, 0x4A, 0x51,
      },
    };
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


  String _mockResponse(String command) {
    if (command.startsWith('01')) {
      return _mode01Response(command);
    }

    if (command == '03') {
      return _mode03Response();
    }

    if (command.startsWith('09')) {
      return _mode09Response(command);
    }

    if (command.startsWith('AT')) {
      return _atResponse(command);
    }

    return 'NO DATA';
  }

  /// Mode 01 Responses je nach Szenario.
  String _mode01Response(String command) {
    final pidHex = command.substring(2).trim();
    final pid = int.tryParse(pidHex, radix: 16) ?? 0;

    return switch (pid) {
      0x01 => _readinessResponse(),

      0x04 => '41 04 3C',

      0x05 => '41 05 6E',

      0x0C => '41 0C 0B B8',

      0x0D => '41 0D 00',

      0x0F => '41 0F 37',

      0x11 => '41 11 19',

      0x2F => '41 2F 99',

      0x00 => switch (scenario) {
        MockScenario.limitedPids => '41 00 08 18 00 00',
        MockScenario.legacyVehicle => '41 00 1C 38 00 12',
        _ => '41 00 BE 3E B8 13',
      },

      0x20 => '41 20 80 01 A0 01',

      0x40 => '41 40 7E DC 00 00',

      _ => 'NO DATA',
    };
  }

  /// PID 0101 Readiness Response je nach Szenario.
  ///
  /// Format: 41 01 [A] [B] [C] [D]
  /// A = Bits 0-6: DTC count, Bit 7: MIL on/off
  /// B = Verfügbare Tests + Zündsystem
  /// C = Incomplete-Flags (Spark Ignition Tests, obere Bits)
  /// D = Complete-Flags (Spark Ignition Tests, untere Bits)
  String _readinessResponse() {
    return switch (scenario) {
      MockScenario.healthyCar => '41 01 00 07 E1 00',

      MockScenario.activeDtcs => '41 01 82 07 E1 61',

      MockScenario.freshlyCleared => '41 01 00 07 E1 E1',

      MockScenario.legacyVehicle => '41 01 00 03 01 00',

      MockScenario.connectionError => 'NO DATA',

      MockScenario.limitedPids => '41 01 00 03 01 00',
    };
  }

  /// Mode 03 DTC Response je nach Szenario.
  String _mode03Response() {
    return switch (scenario) {
      MockScenario.healthyCar => '43 00',

      MockScenario.activeDtcs => '43 02 03 01 04 20',

      MockScenario.freshlyCleared => '43 00',

      MockScenario.legacyVehicle => '43 01 01 71',

      MockScenario.connectionError => 'NO DATA',

      MockScenario.limitedPids => '43 00',
    };
  }

  /// Mode 09 Vehicle Info Response.
  String _mode09Response(String command) {
    if (command == '0902') {
      return switch (scenario) {
        MockScenario.healthyCar ||
        MockScenario.activeDtcs ||
        MockScenario.freshlyCleared =>
          '49 02 01 57 46 30 57 58 58 47 43 44 57 4C 41 30 30 30 30 31',

        MockScenario.legacyVehicle => 'NO DATA',

        MockScenario.connectionError => 'NO DATA',

        MockScenario.limitedPids => 'NO DATA',
      };
    }

    return 'NO DATA';
  }

  /// AT-Command Responses.
  String _atResponse(String command) {
    return switch (command) {
      'ATZ' => 'ELM327 v2.1 (Mock)',
      'ATE0' => 'OK',
      'ATL0' => 'OK',
      'ATS0' => 'OK',
      'ATH0' => 'OK',
      'ATSP0' => 'OK',
      'ATI' => 'ELM327 v2.1',
      'ATRV' => '12.5V',
      _ => 'OK',
    };
  }


  void _ensureConnected() {
    if (_connectionState != Obd2ConnectionState.connected) {
      throw StateError('MockObd2Service: Nicht verbunden');
    }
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

  /// Aufräumen.
  void dispose() {
    _stateController.close();
  }
}
