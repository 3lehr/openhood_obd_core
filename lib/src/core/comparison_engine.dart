import '../models/comparison_result.dart';
import '../models/readiness_data.dart';
import '../models/snapshot.dart';
import 'rules/comparison_rule.dart';
import 'rules/cold_engine_check_rule.dart';
import 'rules/dtc_change_rule.dart';
import 'rules/dtc_cleared_suspicion_rule.dart';
import 'rules/fresh_reset_trilogie_rule.dart';
import 'rules/fuel_level_change_rule.dart';
import 'rules/mil_change_rule.dart';
import 'rules/readiness_reset_rule.dart';

/// Vergleicht zwei [Snapshot]s (Vorher/Nachher) und erzeugt ein [ComparisonResult].
///
/// Die zentrale Logik des Werkstatt-Wächters.
/// Delegiert die eigentliche Analyse an [ComparisonRule]-Klassen.
///
/// **Architektur (Konsil 2026-02-13):**
/// - Jede Regel ist eine eigenständige Klasse mit [inputSignals]/[outputSignals]
/// - Neue Regel = neue Datei, kein bestehender Code ändert sich
/// - Signal-Modell für Impact-Analyse ("Was beeinflusst was?")
/// - Decision Matrix + Property-Based Tests decken Lücken auf
///
/// D19: Positiv-Wording vermeiden — nur "Keine Auffälligkeiten" verwenden.
/// D20: Wertende Begriffe vermeiden — nur "Auffälligkeiten"/"Abweichungen" verwenden.
class ComparisonEngine {
  ComparisonEngine._();

  /// Standard-Regeln in Prioritätsreihenfolge.
  ///
  /// Neue Regel hinzufügen = 1 Zeile hier + 1 Datei + 1 Testdatei.
  static final List<ComparisonRule> defaultRules = [
    ReadinessResetRule(),
    FreshResetTrilogieRule(),
    MilChangeRule(),
    DtcChangeRule(),
    DtcClearedSuspicionRule(),
    FuelLevelChangeRule(),
    ColdEngineCheckRule(),
  ];

  /// Vergleicht zwei Snapshots und erzeugt ein [ComparisonResult].
  ///
  /// [rules] kann überschrieben werden für Tests oder Custom-Konfigurationen.
  static ComparisonResult compare({
    required Snapshot before,
    required Snapshot after,
    required String vehicleId,
    List<ComparisonRule>? rules,
  }) {
    final activeRules = rules ?? defaultRules;

    final context = AnalysisContext(
      before: before,
      after: after,
      vehicleId: vehicleId,
    );

    final sortedRules = [...activeRules]
      ..sort((a, b) => a.priority.compareTo(b.priority));

    for (final rule in sortedRules) {
      rule.evaluate(context);
    }

    final overallStatus = _calculateOverallStatus(
      context.deltas,
      before.readiness,
      after.readiness,
    );

    return ComparisonResult(
      id: _generateId(),
      vehicleId: vehicleId,
      beforeSnapshotId: before.id,
      afterSnapshotId: after.id,
      comparedAt: DateTime.now(),
      overallStatus: overallStatus,
      deltas: context.deltas,
      readinessBefore: before.readiness,
      readinessAfter: after.readiness,
      dtcsBefore: before.dtcCodes,
      dtcsAfter: after.dtcCodes,
    );
  }

  /// Gibt alle Signal-IDs zurück die von Rules gelesen werden.
  ///
  /// Für Impact-Analyse: "Welche Regeln sind betroffen
  /// wenn sich Signal X ändert?"
  static Map<String, List<String>> signalDependencyMap({
    List<ComparisonRule>? rules,
  }) {
    final activeRules = rules ?? defaultRules;
    final map = <String, List<String>>{};
    for (final rule in activeRules) {
      for (final signal in rule.inputSignals) {
        map.putIfAbsent(signal, () => []).add(rule.id);
      }
    }
    return map;
  }

  /// Berechnet den Gesamt-Ampel-Status.
  static TrafficLightStatus _calculateOverallStatus(
    List<ComparisonDelta> deltas,
    ReadinessData? before,
    ReadinessData? after,
  ) {
    if (deltas.any((d) => d.status == TrafficLightStatus.red)) {
      return TrafficLightStatus.red;
    }
    if (deltas.any((d) => d.status == TrafficLightStatus.yellow)) {
      return TrafficLightStatus.yellow;
    }

    if (before == null && after == null && deltas.isEmpty) {
      return TrafficLightStatus.gray;
    }

    return TrafficLightStatus.green;
  }

  static String _generateId() {
    final now = DateTime.now();
    return 'cmp_${now.millisecondsSinceEpoch}_'
        '${now.microsecond.toRadixString(36)}';
  }
}
