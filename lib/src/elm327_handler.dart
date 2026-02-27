import 'dart:convert';

import 'vehicle_profile.dart';

/// Simulates an ELM327 chip's command processing.
///
/// Receives AT commands and OBD2 hex requests as strings,
/// returns response strings exactly as a real ELM327 would.
/// Port of `tools/rpi-ble-simulator/elm327_handler.py`.
///
/// Used by [BleSimulatorServer] to turn a phone into a virtual
/// OBD2 BLE dongle that another phone can connect to.
class Elm327Handler {
  final VehicleProfile profile;

  bool _echo = true;
  bool _linefeed = true;
  bool _headers = false;
  bool _spaces = true;

  final String identity;
  final String description;
  final String voltage;


  /// Response delay in milliseconds (0 = instant).
  int delayMs = 0;

  /// Probability (0–100) that a response is replaced with "NO DATA".
  int errorRate = 0;

  /// Override MIL (check engine light). null = use profile default.
  bool? milOverride;

  /// Live list of injected DTCs (on top of profile's DTCs).
  final List<String> injectedDtcs = [];

  /// True after Mode 04 has been received — profile DTCs are cleared.
  bool _dtcsCleared = false;

  /// Mutable readiness state (initialized from profile, reset by Mode 04).
  late final Map<String, List<bool>> _readinessState;

  /// Effective MIL state.
  bool get effectiveMil {
    if (_dtcsCleared && milOverride == null) return false;
    return milOverride ?? profile.milOn;
  }

  /// Effective stored DTCs (profile + injected, empty after clear).
  List<String> get effectiveDtcs => [
        if (!_dtcsCleared) ...profile.storedDtcs,
        ...injectedDtcs,
      ];

  /// Effective pending DTCs (empty after clear).
  List<String> get effectivePendingDtcs =>
      _dtcsCleared ? [] : profile.pendingDtcs;

  /// Command log for debugging / UI display.
  final List<Elm327LogEntry> commandLog = [];
  static const int _maxLogEntries = 200;

  Elm327Handler({
    required this.profile,
    String? cloneVersion,
  })  : identity = cloneVersion != null
            ? 'ELM327 v$cloneVersion'
            : 'ELM327 v2.1',
        description =
            cloneVersion != null ? '?' : 'OBDLink MX+',
        voltage = cloneVersion != null ? '0.0' : '12.3' {
    _readinessState = {
      for (final e in profile.readiness.entries)
        e.key: List<bool>.from(e.value),
    };
  }

  /// Process a command string (AT or OBD2) and return the response.
  ///
  /// Input: Raw string received via BLE (e.g., "AT Z\r", "0100\r")
  /// Output: Response string with proper ELM327 formatting
  String processCommand(String rawInput) {
    final cmd = rawInput
        .trim()
        .replaceAll('\r', '')
        .replaceAll('\n', '')
        .toUpperCase();

    if (cmd.isEmpty) return _formatResponse('');

    String response;

    if (errorRate > 0) {
      final roll = DateTime.now().microsecondsSinceEpoch % 100;
      if (roll < errorRate) {
        response = _formatResponse('NO DATA');
        if (_echo) response = '$cmd\r$response';
        _addLogEntry(cmd, response);
        return response;
      }
    }

    if (cmd.startsWith('AT')) {
      response = _handleAtCommand(cmd.substring(2).trim());
    } else {
      response = _handleObd2Command(cmd);
    }

    if (_echo) {
      response = '$cmd\r$response';
    }

    _addLogEntry(cmd, response);

    return response;
  }


  String _handleAtCommand(String cmd) {
    final cmdNoSpace = cmd.replaceAll(' ', '');

    if (cmdNoSpace == 'Z' || cmdNoSpace == 'WS') {
      _echo = true;
      _linefeed = true;
      _headers = false;
      _spaces = true;
      return _formatResponse('\r\r$identity');
    }

    if (cmdNoSpace == 'I') return _formatResponse(identity);
    if (cmdNoSpace == '@1') return _formatResponse(description);
    if (cmdNoSpace == '@2') return _formatResponse('?');
    if (cmdNoSpace == 'RV') return _formatResponse('${voltage}V');

    if (cmdNoSpace == 'E0') {
      _echo = false;
      return _formatResponse('OK');
    }
    if (cmdNoSpace == 'E1') {
      _echo = true;
      return _formatResponse('OK');
    }
    if (cmdNoSpace == 'L0') {
      _linefeed = false;
      return _formatResponse('OK');
    }
    if (cmdNoSpace == 'L1') {
      _linefeed = true;
      return _formatResponse('OK');
    }
    if (cmdNoSpace == 'H0') {
      _headers = false;
      return _formatResponse('OK');
    }
    if (cmdNoSpace == 'H1') {
      _headers = true;
      return _formatResponse('OK');
    }
    if (cmdNoSpace == 'S0') {
      _spaces = false;
      return _formatResponse('OK');
    }
    if (cmdNoSpace == 'S1') {
      _spaces = true;
      return _formatResponse('OK');
    }

    if (cmdNoSpace.startsWith('SP')) return _formatResponse('OK');
    if (cmdNoSpace == 'DP') {
      return _formatResponse('ISO 15765-4 (CAN 11/500)');
    }
    if (cmdNoSpace == 'DPN') return _formatResponse('6');

    if (cmdNoSpace.startsWith('AT')) return _formatResponse('OK');
    if (cmdNoSpace.startsWith('ST')) return _formatResponse('OK');
    if (cmdNoSpace.startsWith('CAF')) return _formatResponse('OK');
    if (cmdNoSpace.startsWith('CFC')) return _formatResponse('OK');
    if (cmdNoSpace.startsWith('PC')) return _formatResponse('OK');

    return _formatResponse('OK');
  }


  String _handleObd2Command(String cmd) {
    final hexStr = cmd.replaceAll(' ', '');

    if (hexStr.length < 2) return _formatResponse('?');

    final mode = int.tryParse(hexStr.substring(0, 2), radix: 16);
    if (mode == null) return _formatResponse('?');

    int? pid;
    if (hexStr.length >= 4) {
      pid = int.tryParse(hexStr.substring(2, 4), radix: 16);
    }

    return switch (mode) {
      0x01 => _handleMode01(pid),
      0x03 => _handleMode03(),
      0x04 => _handleMode04(),
      0x07 => _handleMode07(),
      0x09 => _handleMode09(pid),
      _ => _formatResponse('NO DATA'),
    };
  }

  /// Mode 01 — Current Data
  String _handleMode01(int? pid) {
    if (pid == null) return _formatResponse('?');

    const responseMode = 0x41;

    if (pid == 0x00 || pid == 0x20 || pid == 0x40) {
      final mask = switch (pid) {
        0x00 => profile.supportedPids0120,
        0x20 => profile.supportedPids2140,
        0x40 => profile.supportedPids4160,
        _ => '0x00000000',
      };
      return _formatObd2Response(
        responseMode,
        pid,
        _parseBitmask(mask),
      );
    }

    if (pid == 0x01) {
      return _formatObd2Response(responseMode, pid, _readinessBytes());
    }

    final data = _pidValueBytes(pid);
    if (data != null) {
      return _formatObd2Response(responseMode, pid, data);
    }

    return _formatResponse('NO DATA');
  }

  /// Mode 03 — Stored DTCs
  String _handleMode03() {
    final dtcs = effectiveDtcs;
    if (dtcs.isEmpty) return _formatResponse('43 00');

    final parts = <String>['43', _hex(dtcs.length)];
    for (final dtc in dtcs) {
      final bytes = _encodeDtc(dtc);
      parts.add(_hex(bytes[0]));
      parts.add(_hex(bytes[1]));
    }

    while ((parts.length - 2) % 6 != 0) {
      parts.addAll(['00', '00']);
    }

    final sep = _spaces ? ' ' : '';
    return _formatResponse(parts.join(sep));
  }

  /// Mode 04 — Clear DTCs (Safety: blocked in production app, OK in simulator)
  ///
  /// Simulates the real ECU behavior:
  /// - Clears stored & pending DTCs
  /// - Turns off MIL (check engine light)
  /// - Resets readiness monitors to incomplete
  /// - Resets distance-since-clear (PID 0x31) to 0
  ///
  /// This is intentional: The simulator must behave like a real car
  /// so we can verify that the production app's Safety Guard blocks it.
  String _handleMode04() {
    _dtcsCleared = true;
    injectedDtcs.clear();
    milOverride = false;

    final alwaysComplete = {'components', 'fuel_system', 'misfire'};
    for (final key in _readinessState.keys) {
      if (!alwaysComplete.contains(key)) {
        final vals = _readinessState[key]!;
        if (vals.isNotEmpty && vals[0]) {
          if (vals.length >= 2) vals[1] = false;
        }
      }
    }

    return _formatResponse('44');
  }

  /// Mode 07 — Pending DTCs
  String _handleMode07() {
    if (effectivePendingDtcs.isEmpty) return _formatResponse('47 00');

    final parts = <String>['47', _hex(effectivePendingDtcs.length)];
    for (final dtc in effectivePendingDtcs) {
      final bytes = _encodeDtc(dtc);
      parts.add(_hex(bytes[0]));
      parts.add(_hex(bytes[1]));
    }

    while ((parts.length - 2) % 6 != 0) {
      parts.addAll(['00', '00']);
    }

    final sep = _spaces ? ' ' : '';
    return _formatResponse(parts.join(sep));
  }

  /// Mode 09 — Vehicle Information
  String _handleMode09(int? pid) {
    if (pid == null) return _formatResponse('?');

    if (pid == 0x00) {
      const supported = 0x50000200;
      return _formatObd2Response(0x49, pid, [
        (supported >> 24) & 0xFF,
        (supported >> 16) & 0xFF,
        (supported >> 8) & 0xFF,
        supported & 0xFF,
      ]);
    }

    if (pid == 0x02) return _handleVinResponse();

    return _formatResponse('NO DATA');
  }

  /// VIN multi-frame response (Mode 09.02).
  String _handleVinResponse() {
    if (profile.vin.isEmpty) return _formatResponse('NO DATA');

    final vin = profile.vin.padRight(20, '\x00');
    final vinBytes = utf8.encode(vin);

    final lines = <String>[];
    for (var i = 0; i < 5; i++) {
      final chunk = vinBytes.sublist(
        i * 4,
        (i + 1) * 4 > vinBytes.length ? vinBytes.length : (i + 1) * 4,
      );
      if (chunk.isEmpty) break;
      final lineNum = i + 1;
      if (_spaces) {
        final hexData = chunk.map(_hex).join(' ');
        lines.add('49 02 ${_hex(lineNum)} $hexData');
      } else {
        final hexData = chunk.map(_hex).join('');
        lines.add('4902${_hex(lineNum)}$hexData');
      }
    }

    return _formatResponse(lines.join('\r'));
  }


  String _formatObd2Response(int responseMode, int pid, List<int> data) {
    final parts = <String>[];
    if (_headers) {
      parts.add('7E8');
    }
    parts.add(_hex(responseMode));
    parts.add(_hex(pid));
    for (final b in data) {
      parts.add(_hex(b));
    }
    final sep = _spaces ? ' ' : '';
    return _formatResponse(parts.join(sep));
  }

  String _formatResponse(String data) {
    final sep = _linefeed ? '\r\n' : '\r';
    return '$data$sep$sep>';
  }


  /// Readiness bytes (PID 01): [A, B, C, D]
  List<int> _readinessBytes() {
    final milBit = effectiveMil ? 0x80 : 0x00;
    final dtcBits = effectiveDtcs.length.clamp(0, 127);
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

    final monitors = isCompression ? compressionMonitors : sparkMonitors;

    var byteB = isCompression ? 0x08 : 0x00;
    for (var i = 0; i < 3; i++) {
      final vals = _readinessState[monitors[i]];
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
      final vals = _readinessState[monitors[i]];
      final bitIndex = i - 3;
      if (vals != null && vals.isNotEmpty && vals[0]) {
        byteC |= (1 << bitIndex);
        if (vals.length >= 2 && !vals[1]) {
          byteD |= (1 << bitIndex);
        }
      }
    }

    return [byteA, byteB, byteC, byteD];
  }

  /// Parse supported PIDs bitmask to 4 bytes.
  List<int> _parseBitmask(String hexMask) {
    final clean = hexMask.replaceFirst('0x', '').replaceFirst('0X', '');
    final value = int.tryParse(clean, radix: 16) ?? 0;
    return [
      (value >> 24) & 0xFF,
      (value >> 16) & 0xFF,
      (value >> 8) & 0xFF,
      value & 0xFF,
    ];
  }

  /// PID value encoded as bytes, or null if not available.
  List<int>? _pidValueBytes(int pid) {
    final key = '0x${pid.toRadixString(16).padLeft(2, '0')}';
    final value = profile.pidValues[key];
    if (value == null) return null;

    return switch (pid) {
      0x0C => () {
          final encoded = value * 4;
          return [(encoded >> 8) & 0xFF, encoded & 0xFF];
        }(),
      0x10 => () {
          final encoded = (value * 100).round();
          return [(encoded >> 8) & 0xFF, encoded & 0xFF];
        }(),
      0x05 || 0x0F || 0x46 => [value + 40],
      0x1F || 0x21 || 0x31 => [(value >> 8) & 0xFF, value & 0xFF],
      0x2F => [(value * 255 / 100).round()],
      0x0B || 0x33 => [value],
      0x04 || 0x11 || 0x45 => [(value * 255 / 100).round()],
      0x0D => [value],
      _ => [value.clamp(0, 255)],
    };
  }

  /// DTC string (e.g. "P0301") to 2 bytes.
  List<int> _encodeDtc(String dtc) {
    if (dtc.length != 5) return [0, 0];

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
    return [hi, lo];
  }

  String _hex(int value) =>
      (value & 0xFF).toRadixString(16).toUpperCase().padLeft(2, '0');


  void _addLogEntry(String command, String response) {
    commandLog.add(Elm327LogEntry(
      timestamp: DateTime.now(),
      command: command,
      response: response.replaceAll('\r\n', '↵').replaceAll('\r', '↵'),
    ));
    if (commandLog.length > _maxLogEntries) {
      commandLog.removeAt(0);
    }
  }
}

/// Single command/response exchange for the log UI.
///
/// When [isSystemEvent] is true, the entry represents a server
/// lifecycle event (connect, disconnect, advertising) rather than
/// a command/response pair.
class Elm327LogEntry {
  final DateTime timestamp;
  final String command;
  final String response;

  /// True for server lifecycle events (not OBD2 command/response).
  final bool isSystemEvent;

  const Elm327LogEntry({
    required this.timestamp,
    required this.command,
    required this.response,
    this.isSystemEvent = false,
  });

  /// Factory for server lifecycle events.
  factory Elm327LogEntry.system(String message) => Elm327LogEntry(
        timestamp: DateTime.now(),
        command: '',
        response: message,
        isSystemEvent: true,
      );
}
