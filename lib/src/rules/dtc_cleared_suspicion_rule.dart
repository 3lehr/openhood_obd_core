import '../../models/comparison_result.dart';
import 'comparison_rule.dart';

/// Bewertet verschwundene DTCs: Reparatur oder Löschung?
///
/// Signal-Input: dtc.removedCodes, dtc.newCodes,
///               readiness.incompleteRatio, readiness.availableCount
///
/// DTCs weg + Monitore complete → GRÜN (echte Reparatur)
/// DTCs weg + Monitore incomplete → ROT (Verdacht auf Löschung)
class DtcClearedSuspicionRule extends ComparisonRule {
  /// Ab diesem Anteil incomplete Monitore: Verdacht.
  final double threshold;

  DtcClearedSuspicionRule({this.threshold = 0.5});

  @override
  String get id => 'dtc_cleared_suspicion';

  @override
  String get name => 'DTC-Löschverdacht';

  @override
  int get priority => 400;

  @override
  Set<String> get inputSignals => {
    SignalId.dtcRemovedCodes,
    SignalId.dtcNewCodes,
    SignalId.readinessIncompleteCount,
    SignalId.readinessAvailableCount,
  };

  @override
  void evaluate(AnalysisContext context) {
    final removedDtcs =
        context.readSignal<Set<String>>(SignalId.dtcRemovedCodes);
    final newDtcs = context.readSignal<Set<String>>(SignalId.dtcNewCodes);

    if (removedDtcs == null || removedDtcs.isEmpty) return;
    if (newDtcs != null && newDtcs.isNotEmpty) return;

    final afterReadiness = context.after.readiness;
    final isResetSuspicion = afterReadiness != null &&
        afterReadiness.availableCount > 0 &&
        afterReadiness.incompleteCount / afterReadiness.availableCount >=
            threshold;

    final before = context.before.dtcCodes;
    final after = context.after.dtcCodes;

    context.deltas.add(ComparisonDelta(
      category: 'DTCs',
      valueBefore: before.join(', '),
      valueAfter: after.isEmpty ? 'Keine' : after.join(', '),
      status: isResetSuspicion
          ? TrafficLightStatus.red
          : TrafficLightStatus.green,
      explanationKey: isResetSuspicion
          ? 'comparison_dtcs_cleared_suspicious'
          : 'comparison_dtcs_resolved',
    ));
  }
}
