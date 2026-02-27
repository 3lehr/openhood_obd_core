import '../../models/comparison_result.dart';
import '../../models/snapshot.dart';

/// Ein Signal ist ein benanntes Datenstück aus einem [Snapshot].
///
/// Statt impliziter Abhängigkeiten (versteckte Variablen in if/else)
/// deklariert jede [ComparisonRule] explizit welche Signale sie liest.
///
/// Damit kann man fragen: "Welche Regeln benutzen `readiness.incompleteRatio`?"
/// → Impact-Analyse bei Änderungen.
///
/// Konsil [2026-02-13]: Hybrid Rule Engine + Signal-Modell.
class Signal<T> {
  /// Eindeutiger Bezeichner (z.B. 'readiness.incompleteRatio').
  final String id;

  /// Der Wert des Signals.
  final T value;

  /// Herkunft (z.B. 'PID 0101, Byte C/D').
  final String source;

  const Signal({
    required this.id,
    required this.value,
    required this.source,
  });

  @override
  String toString() => 'Signal($id=$value, source=$source)';
}

/// Bekannte Signal-IDs als Konstanten.
///
/// Zentraler Katalog — wenn ein neues Signal hinzukommt,
/// wird es hier deklariert. Regeln referenzieren diese IDs.
abstract final class SignalId {
  static const readinessIncompleteRatio = 'readiness.incompleteRatio';
  static const readinessCompleteCount = 'readiness.completeCount';
  static const readinessIncompleteCount = 'readiness.incompleteCount';
  static const readinessAvailableCount = 'readiness.availableCount';
  static const readinessDtcCount = 'readiness.dtcCount';
  static const readinessMilActive = 'readiness.milActive';
  static const readinessIsSparkIgnition = 'readiness.isSparkIgnition';

  static const dtcCodes = 'dtc.codes';
  static const dtcNewCodes = 'dtc.newCodes';
  static const dtcRemovedCodes = 'dtc.removedCodes';

  static const vin = 'vehicle.vin';

  /// PID 31: km seit letzter Fehlerspeicher-Löschung.
  static const pidKmSinceReset = 'pid.kmSinceReset';
  /// PID 30: Warmup-Zyklen seit letzter Löschung.
  static const pidWarmupCycles = 'pid.warmupCycles';
  /// PID 4E: Minuten seit letzter Löschung.
  static const pidMinutesSinceReset = 'pid.minutesSinceReset';
  /// PID 05: Kühlwassertemperatur (°C).
  static const pidCoolantTemp = 'pid.coolantTemp';
  /// PID 46: Umgebungstemperatur (°C).
  static const pidAmbientTemp = 'pid.ambientTemp';
  /// PID 2F: Tankfüllstand (%).
  static const pidFuelLevel = 'pid.fuelLevel';
}

/// Kontext der an alle Regeln übergeben wird.
///
/// Enthält die Roh-Snapshots UND die daraus extrahierten Signale.
/// Regeln können neue Signale hinzufügen (z.B. berechnete Werte).
class AnalysisContext {
  /// Vorher-Snapshot.
  final Snapshot before;

  /// Nachher-Snapshot.
  final Snapshot after;

  /// Fahrzeug-ID.
  final String vehicleId;

  /// Alle Signale, nach ID indexiert.
  final Map<String, Signal<dynamic>> signals = {};

  /// Gesammelte Deltas von allen Regeln.
  final List<ComparisonDelta> deltas = [];

  AnalysisContext({
    required this.before,
    required this.after,
    required this.vehicleId,
  }) {
    _extractSignals();
  }

  /// Extrahiert Basis-Signale aus den Snapshots.
  void _extractSignals() {
    final afterReadiness = after.readiness;

    if (afterReadiness != null) {
      final available = afterReadiness.availableCount;
      addSignal(Signal<double>(
        id: SignalId.readinessIncompleteRatio,
        value: available > 0
            ? afterReadiness.incompleteCount / available
            : 0.0,
        source: 'PID 0101, Byte C/D (after)',
      ));
      addSignal(Signal<int>(
        id: SignalId.readinessCompleteCount,
        value: afterReadiness.completeCount,
        source: 'PID 0101 (after)',
      ));
      addSignal(Signal<int>(
        id: SignalId.readinessIncompleteCount,
        value: afterReadiness.incompleteCount,
        source: 'PID 0101 (after)',
      ));
      addSignal(Signal<int>(
        id: SignalId.readinessAvailableCount,
        value: afterReadiness.availableCount,
        source: 'PID 0101 (after)',
      ));
      addSignal(Signal<int>(
        id: SignalId.readinessDtcCount,
        value: afterReadiness.dtcCount,
        source: 'PID 0101, Byte A (after)',
      ));
      addSignal(Signal<bool>(
        id: SignalId.readinessMilActive,
        value: afterReadiness.milActive,
        source: 'PID 0101, Byte A Bit 7 (after)',
      ));
      addSignal(Signal<bool>(
        id: SignalId.readinessIsSparkIgnition,
        value: afterReadiness.isSparkIgnition,
        source: 'PID 0101, Byte B Bit 3 (after)',
      ));
    }

    final beforeSet = before.dtcCodes.toSet();
    final afterSet = after.dtcCodes.toSet();
    addSignal(Signal<List<String>>(
      id: SignalId.dtcCodes,
      value: after.dtcCodes,
      source: 'Mode 03 (after)',
    ));
    addSignal(Signal<Set<String>>(
      id: SignalId.dtcNewCodes,
      value: afterSet.difference(beforeSet),
      source: 'Mode 03 diff',
    ));
    addSignal(Signal<Set<String>>(
      id: SignalId.dtcRemovedCodes,
      value: beforeSet.difference(afterSet),
      source: 'Mode 03 diff',
    ));

    if (after.vin != null) {
      addSignal(Signal<String>(
        id: SignalId.vin,
        value: after.vin!,
        source: 'Mode 09 PID 02',
      ));
    }

    _extractPidSignal(after, '31', SignalId.pidKmSinceReset, 'PID 0131');
    _extractPidSignal(after, '30', SignalId.pidWarmupCycles, 'PID 0130');
    _extractPidSignal(after, '4e', SignalId.pidMinutesSinceReset, 'PID 014E');
    _extractPidSignal(after, '05', SignalId.pidCoolantTemp, 'PID 0105');
    _extractPidSignal(after, '46', SignalId.pidAmbientTemp, 'PID 0146');
    _extractPidSignal(after, '2f', SignalId.pidFuelLevel, 'PID 012F');
  }

  /// Extrahiert einen PID-Wert als Signal, falls vorhanden.
  void _extractPidSignal(
    Snapshot snapshot,
    String pidKey,
    String signalId,
    String source,
  ) {
    final value = snapshot.pidValues[pidKey];
    if (value != null) {
      addSignal(Signal<double>(
        id: signalId,
        value: value,
        source: '$source (after)',
      ));
    }
  }

  /// Fügt ein Signal zum Kontext hinzu.
  void addSignal(Signal<dynamic> signal) {
    signals[signal.id] = signal;
  }

  /// Liest ein Signal. Gibt null zurück wenn nicht vorhanden.
  T? readSignal<T>(String id) {
    final signal = signals[id];
    if (signal == null) return null;
    return signal.value as T;
  }

  /// Prüft ob ein Signal vorhanden ist.
  bool hasSignal(String id) => signals.containsKey(id);
}

/// Abstrakte Basis für alle Vergleichs-Regeln.
///
/// Jede Regel:
/// - deklariert welche Signale sie **liest** ([inputSignals])
/// - deklariert welche Signale sie **erzeugt** ([outputSignals])
/// - hat eine Priorität (niedrigere Zahl = läuft zuerst)
/// - evaluiert den Kontext und fügt ggf. [ComparisonDelta]s hinzu
///
/// Open/Closed Principle: Neue Regel = neue Klasse.
/// Bestehende Regeln werden NICHT verändert.
abstract class ComparisonRule {
  /// Eindeutige ID der Regel (z.B. 'readiness_reset').
  String get id;

  /// Menschenlesbarer Name.
  String get name;

  /// Priorität: niedrigere Zahl = wird zuerst evaluiert.
  /// Standard-Regeln: 100-900. Custom-Regeln: 1000+.
  int get priority;

  /// Welche Signale diese Regel LIEST.
  ///
  /// Dient der Impact-Analyse: "Wenn sich Signal X ändert,
  /// welche Regeln sind betroffen?"
  Set<String> get inputSignals;

  /// Welche Signale diese Regel ERZEUGT (optional).
  ///
  /// Regeln können berechnete Signale hinzufügen,
  /// die von späteren Regeln gelesen werden.
  Set<String> get outputSignals => {};

  /// Evaluiert die Regel gegen den Analyse-Kontext.
  ///
  /// Kann:
  /// - [ComparisonDelta]s zu `context.deltas` hinzufügen
  /// - Neue Signale zu `context.signals` hinzufügen
  /// - Oder nichts tun (wenn die Regel nicht zutrifft)
  void evaluate(AnalysisContext context);
}
