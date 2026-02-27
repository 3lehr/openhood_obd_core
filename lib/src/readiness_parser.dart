import '../models/readiness_data.dart';

/// Parser für OBD2 PID 0101 (Monitor Status since DTCs cleared).
///
/// Das Killer-Feature von OpenHood: Erkennt gelöschte Fehlerspeicher.
///
/// Response-Format: `41 01 [A] [B] [C] [D]`
/// - Byte A: Bit 7 = MIL, Bits 0-6 = DTC-Anzahl
/// - Byte B: Bits 0-2 = Common Monitors supported, Bit 3 = Zündsystem,
///           Bits 4-6 = Common Monitors incomplete
/// - Byte C: Specific monitors supported (Spark oder Diesel)
/// - Byte D: Specific monitors incomplete
///
/// Referenz: SAE J1979, ISO 15031-5
class ReadinessParser {
  ReadinessParser._();

  /// Spark Ignition monitor names (Benzin), Byte C/D, Bit 0-7.
  static const _sparkMonitors = [
    'Catalyst',
    'Heated Catalyst',
    'EVAP System',
    'Secondary Air',
    'A/C Refrigerant',
    'O2 Sensor',
    'O2 Sensor Heater',
    'EGR/VVT',
  ];

  /// Compression Ignition monitor names (Diesel), Byte C/D, Bit 0-7.
  /// Bits 2 und 4 sind reserviert.
  static const _dieselMonitors = [
    'NMHC Catalyst',
    'NOx/SCR',
    null,
    'Boost Pressure',
    null,
    'Exhaust Gas Sensor',
    'PM Filter',
    'EGR/VVT',
  ];

  /// Common monitor names (Byte B), Bits 0-2 supported, Bits 4-6 incomplete.
  static const _commonMonitors = [
    'Misfire',
    'Fuel System',
    'Components',
  ];

  /// Parst Roh-Bytes `[0x41, 0x01, A, B, C, D]` zu [ReadinessData].
  ///
  /// Wirft [FormatException] bei ungültigen Daten.
  static ReadinessData parse(List<int> bytes) {
    if (bytes.length < 6) {
      throw FormatException(
        'ReadinessParser: Mindestens 6 Bytes erwartet, '
        'erhalten: ${bytes.length}',
      );
    }

    if (bytes[0] != 0x41 || bytes[1] != 0x01) {
      throw FormatException(
        'ReadinessParser: Erwarte Header 41 01, erhalten: '
        '${bytes[0].toRadixString(16).toUpperCase()} '
        '${bytes[1].toRadixString(16).toUpperCase()}',
      );
    }

    final byteA = bytes[2];
    final byteB = bytes[3];
    final byteC = bytes[4];
    final byteD = bytes[5];

    final milActive = (byteA & 0x80) != 0;
    final dtcCount = byteA & 0x7F;

    final isSparkIgnition = (byteB & 0x08) == 0;

    final monitors = <String, MonitorStatus>{};

    for (var i = 0; i < _commonMonitors.length; i++) {
      final supported = (byteB & (1 << i)) != 0;
      final incomplete = (byteB & (1 << (i + 4))) != 0;

      monitors[_commonMonitors[i]] = _toStatus(
        supported: supported,
        incomplete: incomplete,
      );
    }

    final monitorNames =
        isSparkIgnition ? _sparkMonitors : _dieselMonitors;

    for (var i = 0; i < monitorNames.length; i++) {
      final name = monitorNames[i];
      if (name == null) continue;

      final supported = (byteC & (1 << i)) != 0;
      final incomplete = (byteD & (1 << i)) != 0;

      monitors[name] = _toStatus(
        supported: supported,
        incomplete: incomplete,
      );
    }

    var completeCount = 0;
    var incompleteCount = 0;
    var availableCount = 0;

    for (final status in monitors.values) {
      switch (status) {
        case MonitorStatus.complete:
          completeCount++;
          availableCount++;
        case MonitorStatus.incomplete:
          incompleteCount++;
          availableCount++;
        case MonitorStatus.notAvailable:
          break;
      }
    }

    return ReadinessData(
      milActive: milActive,
      dtcCount: dtcCount,
      isSparkIgnition: isSparkIgnition,
      monitors: monitors,
      incompleteCount: incompleteCount,
      completeCount: completeCount,
      availableCount: availableCount,
      rawBytes: bytes,
    );
  }

  /// Parst eine Hex-String-Response wie `"41 01 00 07 E1 00"`.
  static ReadinessData parseFromString(String response) {
    final clean = response.replaceAll(RegExp(r'[^0-9A-Fa-f\s]'), '').trim();
    if (clean.isEmpty) {
      throw const FormatException('ReadinessParser: Leere Response');
    }

    final bytes = clean
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .map((s) => int.parse(s, radix: 16))
        .toList();

    return parse(bytes);
  }

  static MonitorStatus _toStatus({
    required bool supported,
    required bool incomplete,
  }) {
    if (!supported) return MonitorStatus.notAvailable;
    if (incomplete) return MonitorStatus.incomplete;
    return MonitorStatus.complete;
  }
}
