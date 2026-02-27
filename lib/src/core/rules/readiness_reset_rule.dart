import '../../models/comparison_result.dart';
import 'comparison_rule.dart';

/// Erkennt Reset-Verdacht: Monitore waren complete, jetzt incomplete.
///
/// Signal-Input: readiness.incompleteCount (before + after),
///               readiness.availableCount, readiness.dtcCount
///
/// Wenn nach dem Werkstattbesuch plötzlich viele Monitore
/// incomplete sind UND keine DTCs vorhanden → Verdacht auf Löschung.
class ReadinessResetRule extends ComparisonRule {
  /// Ab diesem Anteil incomplete Monitore (nach): Reset-Verdacht.
  final double threshold;

  ReadinessResetRule({this.threshold = 0.5});

  @override
  String get id => 'readiness_reset';

  @override
  String get name => 'Readiness Reset-Erkennung';

  @override
  int get priority => 100;

  @override
  Set<String> get inputSignals => {
    SignalId.readinessIncompleteCount,
    SignalId.readinessAvailableCount,
    SignalId.readinessDtcCount,
  };

  @override
  void evaluate(AnalysisContext context) {
    final beforeReadiness = context.before.readiness;
    final afterReadiness = context.after.readiness;
    if (beforeReadiness == null || afterReadiness == null) return;

    final beforeIncomplete = beforeReadiness.incompleteCount;
    final afterIncomplete = afterReadiness.incompleteCount;

    if (afterIncomplete <= beforeIncomplete) return;

    final available = afterReadiness.availableCount;
    if (available == 0) return;

    final incompleteRatio = afterIncomplete / available;
    final isResetSuspicion =
        incompleteRatio >= threshold && afterReadiness.dtcCount == 0;

    context.deltas.add(ComparisonDelta(
      category: 'Readiness',
      valueBefore:
          '${beforeReadiness.completeCount}/${beforeReadiness.availableCount} complete',
      valueAfter:
          '${afterReadiness.completeCount}/${afterReadiness.availableCount} complete',
      status: isResetSuspicion
          ? TrafficLightStatus.red
          : TrafficLightStatus.yellow,
      explanationKey: isResetSuspicion
          ? 'comparison_readiness_reset_suspected'
          : 'comparison_readiness_degraded',
    ));
  }
}
