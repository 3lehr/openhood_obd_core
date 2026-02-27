import 'dart:async';

import 'obd2_service.dart';

/// OBD2-Service der bei jeder Operation eine Exception wirft.
///
/// Wird als Fallback verwendet wenn:
/// - Kein BLE-Dongle verbunden ist
/// - Demo-Modus NICHT aktiv ist
///
/// Stellt sicher, dass NIEMALS falsche Positiv-Ergebnisse aus Mock-Daten
/// kommen, wenn kein echtes Fahrzeug angeschlossen ist.
///
/// Konsil-Regel: Ein grünes Ergebnis ohne echte Fahrzeugdaten ist
/// gefährlicher als ein Fehler — es wiegt den User in falscher Sicherheit.
class DisconnectedObd2Service implements Obd2Service {
  final StreamController<Obd2ConnectionState> _stateController =
      StreamController<Obd2ConnectionState>.broadcast();

  @override
  Obd2ConnectionState get currentConnectionState =>
      Obd2ConnectionState.disconnected;

  @override
  Stream<Obd2ConnectionState> get connectionStateStream =>
      _stateController.stream;

  Never _throwNotConnected() {
    throw const Obd2ConnectionException(
      'Kein OBD2-Dongle verbunden. '
      'Bitte verbinde zuerst einen Dongle über Bluetooth.',
    );
  }

  @override
  Future<void> connect(String deviceId) async {
    _throwNotConnected();
  }

  @override
  Future<void> disconnect() async {
  }

  @override
  Future<String> sendCommand(String command) async {
    _throwNotConnected();
  }

  @override
  Future<PidResponse> readPid(int pid) async {
    _throwNotConnected();
  }

  @override
  Future<Map<int, PidResponse>> readPids(List<int> pids) async {
    _throwNotConnected();
  }

  @override
  Future<Set<int>> discoverSupportedPids() async {
    _throwNotConnected();
  }

  @override
  Future<PidResponse> readReadiness() async {
    _throwNotConnected();
  }

  @override
  Future<String> readDtcRaw() async {
    _throwNotConnected();
  }

  @override
  Future<String> readVinRaw() async {
    _throwNotConnected();
  }

  /// Aufräumen.
  void dispose() {
    _stateController.close();
  }
}
