// ignore_for_file: unused_import
import 'dart:async';

/// Verbindungsstatus der OBD2-Kommunikation.
enum Obd2ConnectionState {
  /// Nicht verbunden.
  disconnected,

  /// Verbindung wird aufgebaut.
  connecting,

  /// Verbunden und bereit.
  connected,

  /// Fehler bei der Verbindung.
  error,
}

/// Ergebnis eines einzelnen PID-Reads.
class PidResponse {
  /// Der angeforderte PID (z.B. 0x0C für RPM).
  final int pid;

  /// Die Roh-Bytes der Antwort (ohne Header 41 XX).
  final List<int> rawBytes;

  /// Die Roh-Antwort als String.
  final String rawResponse;

  const PidResponse({
    required this.pid,
    required this.rawBytes,
    required this.rawResponse,
  });
}

/// Abstrakte Schnittstelle für OBD2-Kommunikation.
///
/// Drei Implementierungen (D16):
/// - [BleObd2Service] — Produktion: BLE → ELM327 Dongle
/// - [EmulatorObd2Service] — Entwicklung: TCP → Ircama-Emulator
/// - [MockObd2Service] — Unit Tests: Vordefinierte Responses
///
/// Safety Guard: Mode 04 (Clear DTCs) und Mode 08 (Component Test)
/// werden NICHT exponiert. Siehe [safety_guard.dart].
abstract class Obd2Service {
  /// Verbinde mit einem OBD2-Gerät.
  ///
  /// [deviceId] ist bei BLE die Geräte-Adresse,
  /// bei Emulator der Host:Port, bei Mock ignoriert.
  Future<void> connect(String deviceId);

  /// Trenne die Verbindung.
  Future<void> disconnect();

  /// Aktueller Verbindungsstatus als Stream.
  Stream<Obd2ConnectionState> get connectionStateStream;

  /// Aktueller Verbindungsstatus (synchron).
  Obd2ConnectionState get currentConnectionState;

  /// Sende einen rohen AT/OBD2-Befehl und erhalte die Antwort.
  ///
  /// Der Befehl wird durch den Safety Guard geprüft.
  /// Wirft [UnsafeCommandException] bei Mode 04/08.
  Future<String> sendCommand(String command);


  /// Lese einzelnen PID aus Mode 01.
  Future<PidResponse> readPid(int pid);

  /// Lese mehrere PIDs aus Mode 01.
  Future<Map<int, PidResponse>> readPids(List<int> pids);

  /// PID 01 00/20/40: Welche PIDs unterstützt das Fahrzeug?
  Future<Set<int>> discoverSupportedPids();


  /// Lese Readiness-Daten (PID 0101).
  ///
  /// Gibt die Roh-Bytes zurück. Parsing in [ReadinessParser].
  Future<PidResponse> readReadiness();


  /// Lese Diagnostic Trouble Codes (Mode 03).
  ///
  /// Gibt die Roh-Response zurück. Parsing in [DtcParser].
  Future<String> readDtcRaw();


  /// Lese Vehicle Identification Number (Mode 09 PID 02).
  ///
  /// Gibt die Roh-Response zurück. Parsing in [VinReader].
  Future<String> readVinRaw();
}

/// Ausnahme bei unsicherem OBD2-Befehl (Mode 04/08).
class UnsafeCommandException implements Exception {
  final String command;

  const UnsafeCommandException(this.command);

  @override
  String toString() =>
      'UnsafeCommandException: Command "$command" ist verboten '
      '(Mode 04/08 nicht erlaubt).';
}

/// Ausnahme bei OBD2-Verbindungsproblemen.
class Obd2ConnectionException implements Exception {
  final String message;

  const Obd2ConnectionException(this.message);

  @override
  String toString() => message;
}
