import 'dart:async';

import 'obd2_service.dart';
import 'safety_guard.dart';
import 'vehicle_profile.dart';

/// OBD2-Service der Responses aus einem [VehicleProfile] generiert.
///
/// Ersetzt [MockObd2Service] im Simulator-Modus.
/// Konvertiert die JSON-Profildaten zurück in ELM327-kompatible
/// Hex-Responses, sodass der gesamte App-Stack (Parser, Rule-Engine,
/// UI) realistisch durchlaufen wird.
class ProfileObd2Service implements Obd2Service {
  final VehicleProfile profile;
  final Duration responseDelay;

  Obd2ConnectionState _connectionState = Obd2ConnectionState.disconnected;
  final StreamController<Obd2ConnectionState> _stateController =
      StreamController<Obd2ConnectionState>.broadcast();

  ProfileObd2Service({
    required this.profile,
    this.responseDelay = const Duration(milliseconds: 50),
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
    _updateState(Obd2ConnectionState.connected);
  }

  @override
  Future<void> disconnect() async {
    _updateState(Obd2ConnectionState.disconnected);
  }

  @override
  Future<String> sendCommand(String command) async {
    _ensureConnected();
    await Future<void>.delayed(responseDelay);

    final trimmed = command.trim().toUpperCase();

    if (!isCommandSafe(command)) {
      throw UnsafeCommandException(command);
    }

    return _generateResponse(trimmed);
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
    final pids = <int>{};

    _addSupportedPids(pids, profile.supportedPids0120, 0x01);
    _addSupportedPids(pids, profile.supportedPids2140, 0x21);
    _addSupportedPids(pids, profile.supportedPids4160, 0x41);

    for (final key in profile.pidValues.keys) {
      final pidNum = int.tryParse(
        key.replaceFirst('0x', ''),
        radix: 16,
      );
      if (pidNum != null) pids.add(pidNum);
    }

    return pids;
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


  String _generateResponse(String command) {
    if (command.startsWith('01')) {
      return _mode01Response(command);
    }

    if (command == '03') {
      return _mode03Response();
    }

    if (command == '07') {
      return _mode07Response();
    }

    if (command.startsWith('09')) {
      return _mode09Response(command);
    }

    if (command.startsWith('AT')) {
      return _atResponse(command);
    }

    return 'NO DATA';
  }

  /// Mode 01 — PID Responses aus Profil-Daten.
  String _mode01Response(String command) {
    final pidHex = command.substring(2).trim();
    final pid = int.tryParse(pidHex, radix: 16) ?? 0;

    switch (pid) {
      case 0x00:
        return _supportedPidsResponse(0x00, profile.supportedPids0120);
      case 0x20:
        return _supportedPidsResponse(0x20, profile.supportedPids2140);
      case 0x40:
        return _supportedPidsResponse(0x40, profile.supportedPids4160);

      case 0x01:
        return _readinessResponse();

      default:
        return _pidValueResponse(pid);
    }
  }

  /// Supported PIDs Response aus Hex-Bitmask.
  String _supportedPidsResponse(int basePid, String hexMask) {
    final pidHex = basePid.toRadixString(16).toUpperCase().padLeft(2, '0');
    final clean = hexMask.replaceFirst('0x', '').replaceFirst('0X', '');
    if (clean.length < 8) return '41 $pidHex 00 00 00 00';
    final b0 = clean.substring(0, 2).toUpperCase();
    final b1 = clean.substring(2, 4).toUpperCase();
    final b2 = clean.substring(4, 6).toUpperCase();
    final b3 = clean.substring(6, 8).toUpperCase();
    return '41 $pidHex $b0 $b1 $b2 $b3';
  }

  /// PID 01 Readiness Response — konvertiert aus Profil-Daten.
  ///
  /// Format: 41 01 [A] [B] [C] [D]
  /// A = Bit7: MIL, Bits0-6: DTC count
  /// B = Available/Incomplete Flags + Ignition Type
  /// C/D = Monitor complete/incomplete Flags
  String _readinessResponse() {
    final milBit = profile.milOn ? 0x80 : 0x00;
    final dtcBits = profile.dtcCount.clamp(0, 127);
    final byteA = milBit | dtcBits;

    final isCompression = profile.isDiesel;

    final sparkMonitors = [
      'components',
      'fuel_system',
      'misfire',
      'catalyst',
      'heated_catalyst',
      'evap_system',
      'secondary_air',
      'oxygen_sensor',
      'oxygen_sensor_heater',
      'egr_system',
      'ac_refrigerant',
    ];
    final compressionMonitors = [
      'components',
      'fuel_system',
      'misfire',
      'nmhc_catalyst',
      'nox_aftertreatment',
      'boost_pressure',
      'exhaust_sensor',
      'pm_filter',
      'egr_vvt',
    ];

    final monitors =
        isCompression ? compressionMonitors : sparkMonitors;

    var byteB = isCompression ? 0x08 : 0x00;
    for (var i = 0; i < 3; i++) {
      final mon = monitors[i];
      final vals = profile.readiness[mon];
      if (vals != null && vals.isNotEmpty && vals[0]) {
        byteB |= (1 << i);
        if (vals.length >= 2 && !vals[1]) {
          byteB |= (1 << (i + 4));
        }
      }
    }

    var byteC = 0;
    var byteD = 0;
    for (var i = 3; i < monitors.length && (i - 3) < 8; i++) {
      final mon = monitors[i];
      final vals = profile.readiness[mon];
      final bitIndex = i - 3;
      if (vals != null && vals.isNotEmpty && vals[0]) {
        byteC |= (1 << bitIndex);
        if (vals.length >= 2 && !vals[1]) {
          byteD |= (1 << bitIndex);
        }
      }
    }

    final aHex = byteA.toRadixString(16).toUpperCase().padLeft(2, '0');
    final bHex = byteB.toRadixString(16).toUpperCase().padLeft(2, '0');
    final cHex = byteC.toRadixString(16).toUpperCase().padLeft(2, '0');
    final dHex = byteD.toRadixString(16).toUpperCase().padLeft(2, '0');
    return '41 01 $aHex $bHex $cHex $dHex';
  }

  /// PID Value Response — konvertiert Dezimalwert in Hex.
  String _pidValueResponse(int pid) {
    final pidHex = pid.toRadixString(16).toUpperCase().padLeft(2, '0');
    final key = '0x${pid.toRadixString(16).padLeft(2, '0')}';

    final value = profile.pidValues[key];
    if (value == null) return 'NO DATA';

    return switch (pid) {
      0x0C => () {
        final encoded = value * 4;
        final hi = (encoded >> 8) & 0xFF;
        final lo = encoded & 0xFF;
        return '41 $pidHex ${_hex(hi)} ${_hex(lo)}';
      }(),
      0x10 => () {
        final encoded = (value * 100).round();
        final hi = (encoded >> 8) & 0xFF;
        final lo = encoded & 0xFF;
        return '41 $pidHex ${_hex(hi)} ${_hex(lo)}';
      }(),
      0x05 || 0x0F || 0x46 => '41 $pidHex ${_hex(value + 40)}',
      0x1F || 0x21 || 0x31 => () {
        final hi = (value >> 8) & 0xFF;
        final lo = value & 0xFF;
        return '41 $pidHex ${_hex(hi)} ${_hex(lo)}';
      }(),
      0x2F => '41 $pidHex ${_hex((value * 255 / 100).round())}',
      0x0B || 0x33 => '41 $pidHex ${_hex(value)}',
      0x04 || 0x11 || 0x45 => '41 $pidHex ${_hex((value * 255 / 100).round())}',
      0x0D => '41 $pidHex ${_hex(value)}',
      _ => '41 $pidHex ${_hex(value.clamp(0, 255))}',
    };
  }

  /// Mode 03 — Stored DTCs.
  String _mode03Response() {
    if (profile.storedDtcs.isEmpty) return '43 00';

    final count = profile.storedDtcs.length;
    final dtcBytes = profile.storedDtcs.map(_encodeDtc).join(' ');
    return '43 ${_hex(count)} $dtcBytes';
  }

  /// Mode 07 — Pending DTCs.
  String _mode07Response() {
    if (profile.pendingDtcs.isEmpty) return '47 00';

    final count = profile.pendingDtcs.length;
    final dtcBytes = profile.pendingDtcs.map(_encodeDtc).join(' ');
    return '47 ${_hex(count)} $dtcBytes';
  }

  /// Mode 09 02 — VIN Response.
  String _mode09Response(String command) {
    if (command == '0902') {
      if (profile.vin.isEmpty) return 'NO DATA';
      final vinBytes = profile.vin.codeUnits
          .map((c) => c.toRadixString(16).toUpperCase().padLeft(2, '0'))
          .join(' ');
      return '49 02 01 $vinBytes';
    }
    return 'NO DATA';
  }

  /// AT-Command Responses (ELM327 Simulator).
  String _atResponse(String command) {
    return switch (command) {
      'ATZ' => 'ELM327 v2.1 (Simulator: ${profile.name})',
      'ATE0' => 'OK',
      'ATL0' => 'OK',
      'ATS0' => 'OK',
      'ATH0' => 'OK',
      'ATSP0' => 'OK',
      'ATI' => 'ELM327 v2.1',
      'ATRV' => '12.8V',
      _ => 'OK',
    };
  }


  /// DTC-String (z.B. "P0301") in 2 Hex-Bytes konvertieren.
  String _encodeDtc(String dtc) {
    if (dtc.length != 5) return '00 00';

    final category = switch (dtc[0].toUpperCase()) {
      'P' => 0x00,
      'C' => 0x40,
      'B' => 0x80,
      'U' => 0xC0,
      _ => 0x00,
    };

    final numPart = int.tryParse(dtc.substring(1), radix: 16) ?? 0;
    final hi = category | ((numPart >> 8) & 0x3F);
    final lo = numPart & 0xFF;

    return '${_hex(hi)} ${_hex(lo)}';
  }

  /// Int zu 2-stelligem Hex.
  String _hex(int value) =>
      (value & 0xFF).toRadixString(16).toUpperCase().padLeft(2, '0');

  /// Supported PIDs aus Bitmask extrahieren.
  void _addSupportedPids(Set<int> pids, String hexMask, int basePid) {
    final clean = hexMask.replaceFirst('0x', '').replaceFirst('0X', '');
    final value = int.tryParse(clean, radix: 16) ?? 0;

    for (var bit = 31; bit >= 0; bit--) {
      if ((value >> bit) & 1 == 1) {
        pids.add(basePid + (31 - bit));
      }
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

  void _ensureConnected() {
    if (_connectionState != Obd2ConnectionState.connected) {
      throw StateError('ProfileObd2Service: Nicht verbunden');
    }
  }

  /// Aufräumen.
  void dispose() {
    _stateController.close();
  }
}
