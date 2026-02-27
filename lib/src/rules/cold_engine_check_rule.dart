import '../../models/comparison_result.dart';
import 'comparison_rule.dart';

/// Kalter-Motor-Check: Vergleicht Kühlwasser- und Umgebungstemperatur.
///
/// Wenn Kühlwassertemperatur ≈ Umgebungstemperatur → Motor war kalt.
/// Wenn Kühlwassertemperatur deutlich über Umgebung → Motor wurde
/// warmgefahren.
///
/// Im Werkstatt-Kontext (before/after):
/// - Vorher kalt, nachher warm = OK (Werkstatt musste fahren)
/// - Vorher warm, nachher kalt = ungewöhnlich
///
/// Im GW-Kontext (Einzelscan):
/// - Motor warm trotz "steht hier seit Tagen" → verdächtig
///
/// Informativ, nie rot — nur Hinweis an den Nutzer.
class ColdEngineCheckRule extends ComparisonRule {
  /// Temperaturdifferenz Coolant−Ambient unter der das Auto als „kalt" gilt.
  final double coldDeltaThreshold;

  ColdEngineCheckRule({this.coldDeltaThreshold = 10});

  @override
  String get id => 'cold_engine_check';

  @override
  String get name => 'Kalter-Motor-Check';

  @override
  int get priority => 550;

  @override
  Set<String> get inputSignals => {
    SignalId.pidCoolantTemp,
    SignalId.pidAmbientTemp,
  };

  @override
  void evaluate(AnalysisContext context) {
    final coolant = context.readSignal<double>(SignalId.pidCoolantTemp);
    final ambient = context.readSignal<double>(SignalId.pidAmbientTemp);
    if (coolant == null || ambient == null) return;

    final delta = coolant - ambient;

    if (delta > coldDeltaThreshold) {
      context.deltas.add(ComparisonDelta(
        category: 'Motortemperatur',
        valueBefore: '',
        valueAfter:
            'Kühlwasser ${coolant.toStringAsFixed(0)} °C, '
            'Umgebung ${ambient.toStringAsFixed(0)} °C',
        status: TrafficLightStatus.yellow,
        explanationKey: 'comparison_engine_warm',
      ));
    }
  }

  /// Statische Analyse für Einzelscan (GW-Check).
  ///
  /// Gibt true zurück wenn der Motor warm ist (Kühlwasser deutlich
  /// über Umgebungstemperatur).
  static bool isEngineWarm({
    required double? coolantTemp,
    required double? ambientTemp,
    double coldDeltaThreshold = 10,
  }) {
    if (coolantTemp == null || ambientTemp == null) return false;
    return (coolantTemp - ambientTemp) > coldDeltaThreshold;
  }
}
