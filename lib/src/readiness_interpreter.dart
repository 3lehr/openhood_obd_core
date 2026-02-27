import '../models/comparison_result.dart';
import '../models/readiness_data.dart';

/// Ergebnis der Readiness-Interpretation.
///
/// Enthält den Ampel-Status, den Verdacht auf Reset und
/// den Schlüssel für die lokalisierte Erklärung.
class ReadinessInterpretation {
  /// Ampel-Farbe für die Readiness-Bewertung.
  final TrafficLightStatus status;

  /// Verdacht auf kürzliches Löschen des Fehlerspeichers.
  final bool resetSuspicion;

  /// Anteil der abgeschlossenen Monitore (0.0 - 1.0).
  final double readinessRatio;

  /// Schlüssel für den lokalisierten Erklärungstext (ARB-Key).
  final String explanationKey;

  const ReadinessInterpretation({
    required this.status,
    required this.resetSuspicion,
    required this.readinessRatio,
    required this.explanationKey,
  });
}

/// Interpretiert [ReadinessData] zu einer Laien-verständlichen Ampel.
///
/// Konsil C04: Farbe + Text + Icon (EAA-Pflicht).
/// D19: Positiv-Wording vermeiden — nur "Keine Auffälligkeiten" verwenden.
/// D20: Wertende Begriffe vermeiden — nur "Auffälligkeiten" verwenden.
///
/// Regeln (Priorität absteigend):
/// 1. MIL aktiv → ROT
/// 2. 0 DTCs + hoher Incomplete-Anteil → ROT (Reset-Verdacht)
/// 3. DTCs ohne MIL → GELB
/// 4. Wenige Monitore incomplete (≤ Schwelle) → GELB
/// 5. Alle complete + 0 DTCs → GRÜN
/// 6. Keine Monitore verfügbar → GRAU
class ReadinessInterpreter {
  ReadinessInterpreter._();

  /// Schwellwert: Ab diesem Anteil incomplete Monitore → Reset-Verdacht.
  /// Bei ≥50% incomplete UND 0 DTCs → verdächtig.
  static const _resetSuspicionThreshold = 0.5;

  /// Interpretiert die Readiness-Daten für Laien.
  static ReadinessInterpretation interpret(ReadinessData data) {
    if (data.availableCount == 0) {
      return const ReadinessInterpretation(
        status: TrafficLightStatus.gray,
        resetSuspicion: false,
        readinessRatio: 0.0,
        explanationKey: 'readiness_insufficient_data',
      );
    }

    final ratio = data.completeCount / data.availableCount;
    final incompleteRatio = data.incompleteCount / data.availableCount;

    if (data.milActive) {
      return ReadinessInterpretation(
        status: TrafficLightStatus.red,
        resetSuspicion: false,
        readinessRatio: ratio,
        explanationKey: 'readiness_mil_active',
      );
    }

    final resetSuspicion = data.dtcCount == 0 &&
        !data.milActive &&
        incompleteRatio >= _resetSuspicionThreshold;

    if (resetSuspicion) {
      return ReadinessInterpretation(
        status: TrafficLightStatus.red,
        resetSuspicion: true,
        readinessRatio: ratio,
        explanationKey: 'readiness_reset_suspected',
      );
    }

    if (data.dtcCount > 0) {
      return ReadinessInterpretation(
        status: TrafficLightStatus.yellow,
        resetSuspicion: false,
        readinessRatio: ratio,
        explanationKey: 'readiness_dtcs_without_mil',
      );
    }

    if (data.incompleteCount > 0) {
      return ReadinessInterpretation(
        status: TrafficLightStatus.yellow,
        resetSuspicion: false,
        readinessRatio: ratio,
        explanationKey: 'readiness_some_checks_incomplete',
      );
    }

    return ReadinessInterpretation(
      status: TrafficLightStatus.green,
      resetSuspicion: false,
      readinessRatio: ratio,
      explanationKey: 'readiness_all_systems_checked',
    );
  }
}
