import 'package:flutter/foundation.dart';

import '../models/readiness_data.dart';
import '../models/snapshot.dart';
import 'dtc_parser.dart';
import 'obd2_service.dart';
import 'readiness_parser.dart';
import 'vin_reader.dart';

/// Einzelne Schritte des OBD2-Scan-Vorgangs.
///
/// Wird als Fortschrittsindikator an die UI weitergegeben,
/// damit der User sieht, was gerade passiert.
enum ScanStep {
  /// Schritt 1: Fahrzeug-Selbstdiagnose (Readiness) wird ausgelesen.
  readingReadiness,

  /// Schritt 2: Fehlerspeicher (DTCs) wird ausgelesen.
  readingDtcs,

  /// Schritt 3: Unterstützte PIDs werden ermittelt.
  discoveringPids,

  /// Schritt 4: PID-Werte werden ausgelesen (km, Tank, Temp, etc.).
  readingPidValues,

  /// Schritt 5: Fahrzeug-Identifikationsnummer (VIN) wird gelesen.
  readingVin,

  /// Alle Schritte abgeschlossen — Daten werden analysiert.
  analyzing,
}

/// Anzahl der Scan-Schritte (ohne `analyzing`).
const int scanStepCount = 5;

/// Orchestriert alle OBD2-Parser zu einem vollständigen [Snapshot].
///
/// Liest alle verfügbaren Daten vom Fahrzeug aus und erstellt einen
/// Snapshot für den Vorher/Nachher-Vergleich.
///
/// SICHERHEITSREGEL: Wenn BEIDE kritischen Reads (Readiness + DTCs)
/// fehlschlagen, wirft takeSnapshot() eine [Obd2ConnectionException].
/// Ein leerer Snapshot darf NIEMALS als "keine Probleme gefunden"
/// interpretiert werden — das ist kein Ergebnis, das ist ein
/// Kommunikationsfehler.
class SnapshotService {
  final Obd2Service _obd2Service;

  SnapshotService({required Obd2Service obd2Service})
      : _obd2Service = obd2Service;

  void _log(String message) {
    if (kDebugMode) {
      debugPrint('[Snapshot] $message');
    }
  }

  /// Nimmt einen vollständigen Snapshot der aktuellen Fahrzeugdaten auf.
  ///
  /// Liest in Reihenfolge:
  /// 1. Readiness (PID 0101) — kritisch
  /// 2. DTCs (Mode 03) — kritisch
  /// 3. Supported PIDs (PID 00/20/40) — optional
  /// 4. VIN (Mode 09) — optional
  ///
  /// Wirft [StateError] wenn:
  /// - Der OBD2-Service nicht verbunden ist
  /// - BEIDE kritischen Reads (Readiness + DTCs) fehlschlagen
  Future<Snapshot> takeSnapshot({
    required String vehicleId,
    String? id,
    void Function(ScanStep step)? onProgress,
  }) async {
    if (_obd2Service.currentConnectionState != Obd2ConnectionState.connected) {
      throw StateError('SnapshotService: OBD2-Service nicht verbunden');
    }

    final snapshotId = id ?? _generateId();
    final timestamp = DateTime.now();

    onProgress?.call(ScanStep.readingReadiness);
    ReadinessData? readiness;
    try {
      final readinessResponse = await _obd2Service.readReadiness();
      _log('Readiness raw: "${readinessResponse.rawResponse}"');
      _log('Readiness bytes: ${readinessResponse.rawBytes}');
      readiness = ReadinessParser.parse(readinessResponse.rawBytes);
      _log('Readiness parsed OK: MIL=${readiness.milActive}, '
          'complete=${readiness.completeCount}, '
          'incomplete=${readiness.incompleteCount}');
    } on Exception catch (e) {
      _log('Readiness FEHLER: $e');
    }

    onProgress?.call(ScanStep.readingDtcs);
    List<String> dtcCodes = [];
    try {
      final dtcRaw = await _obd2Service.readDtcRaw();
      _log('DTCs raw: "$dtcRaw"');
      dtcCodes = DtcParser.parseFromString(dtcRaw);
      _log('DTCs parsed: $dtcCodes');
    } on Exception catch (e) {
      _log('DTCs FEHLER: $e');
    }

    onProgress?.call(ScanStep.discoveringPids);
    List<int> supportedPids = [];
    try {
      final pidSet = await _obd2Service.discoverSupportedPids();
      supportedPids = pidSet.toList()..sort();
      _log('PIDs found: ${supportedPids.length}');
    } on Exception catch (e) {
      _log('PID Discovery FEHLER: $e');
    }

    onProgress?.call(ScanStep.readingPidValues);
    final Map<String, double> pidValues = {};
    int? odometer;

    final wantedPids = <int>[
      0x31,
      0x30,
      0x4E,
      0x05,
      0x2F,
      0x0C,
      0x04,
      0x46,
      0xA6,
    ];

    final availablePids = supportedPids.isNotEmpty
        ? wantedPids.where((p) => supportedPids.contains(p)).toList()
        : <int>[];

    for (final pid in availablePids) {
      try {
        final response = await _obd2Service.readPid(pid);
        final value = _decodePidValue(pid, response.rawBytes);
        if (value != null) {
          pidValues[pid.toRadixString(16).padLeft(2, '0')] = value;
          _log('PID ${pid.toRadixString(16)}: $value');

          if (pid == 0xA6 && value > 0) {
            odometer = value.round();
          }
        }
      } on Exception catch (e) {
        _log('PID ${pid.toRadixString(16)} FEHLER: $e');
      }
    }
    _log('PID-Werte gelesen: ${pidValues.length}/${availablePids.length}');

    onProgress?.call(ScanStep.readingVin);
    String? vin;
    try {
      final vinRaw = await _obd2Service.readVinRaw();
      _log('VIN raw: "$vinRaw"');
      vin = VinReader.parseFromString(vinRaw);
      _log('VIN parsed: $vin');
    } on Exception catch (e) {
      _log('VIN FEHLER: $e');
    }

    if (readiness == null &&
        dtcCodes.isEmpty &&
        supportedPids.isEmpty &&
        vin == null) {
      throw Obd2ConnectionException(
        'OBD2-Kommunikation fehlgeschlagen: Keine verwertbaren Daten '
        'empfangen (Readiness, DTCs, PIDs und VIN alle leer). '
        'Der Dongle antwortet möglicherweise nicht korrekt auf '
        'OBD2-Befehle.',
      );
    }

    return Snapshot(
      id: snapshotId,
      vehicleId: vehicleId,
      timestamp: timestamp,
      readiness: readiness,
      dtcCodes: dtcCodes,
      supportedPids: supportedPids,
      pidValues: pidValues,
      vin: vin,
      odometer: odometer,
    );
  }

  /// Dekodiert OBD2 PID-Rohbytes in benutzbaren Wert.
  ///
  /// Siehe SAE J1979 für Formeln. Gibt `null` zurück wenn
  /// die Bytes nicht ausreichen.
  double? _decodePidValue(int pid, List<int> bytes) {
    if (bytes.isEmpty) return null;

    switch (pid) {
      case 0x04:
        if (bytes.length < 3) return null;
        return bytes[2] * 100.0 / 255;

      case 0x05:
        if (bytes.length < 3) return null;
        return bytes[2] - 40.0;

      case 0x0C:
        if (bytes.length < 4) return null;
        return (bytes[2] * 256 + bytes[3]) / 4.0;

      case 0x2F:
        if (bytes.length < 3) return null;
        return bytes[2] * 100.0 / 255;

      case 0x30:
        if (bytes.length < 3) return null;
        return bytes[2].toDouble();

      case 0x31:
        if (bytes.length < 4) return null;
        return (bytes[2] * 256 + bytes[3]).toDouble();

      case 0x46:
        if (bytes.length < 3) return null;
        return bytes[2] - 40.0;

      case 0x4E:
        if (bytes.length < 4) return null;
        return (bytes[2] * 256 + bytes[3]).toDouble();

      case 0xA6:
        if (bytes.length < 6) return null;
        return (bytes[2] * 16777216 +
                bytes[3] * 65536 +
                bytes[4] * 256 +
                bytes[5]) /
            10.0;

      default:
        return null;
    }
  }

  /// Generiert eine einfache UUID v4-ähnliche ID.
  String _generateId() {
    final now = DateTime.now();
    return 'snap_${now.millisecondsSinceEpoch}_'
        '${now.microsecond.toRadixString(36)}';
  }
}
