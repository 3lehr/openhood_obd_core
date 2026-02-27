import '../../models/comparison_result.dart';
import 'comparison_rule.dart';

/// Erkennt MIL-Statusänderungen (Motorkontrollleuchte).
///
/// Signal-Input: readiness.milActive (before + after)
///
/// MIL an → ROT (neues Problem)
/// MIL aus → GRÜN (repariert)
class MilChangeRule extends ComparisonRule {
  @override
  String get id => 'mil_change';

  @override
  String get name => 'MIL-Statusänderung';

  @override
  int get priority => 200;

  @override
  Set<String> get inputSignals => {
    SignalId.readinessMilActive,
  };

  @override
  void evaluate(AnalysisContext context) {
    final beforeReadiness = context.before.readiness;
    final afterReadiness = context.after.readiness;
    if (beforeReadiness == null || afterReadiness == null) return;

    if (beforeReadiness.milActive == afterReadiness.milActive) return;

    if (afterReadiness.milActive) {
      context.deltas.add(const ComparisonDelta(
        category: 'MIL',
        valueBefore: 'Aus',
        valueAfter: 'An',
        status: TrafficLightStatus.red,
        explanationKey: 'comparison_mil_turned_on',
      ));
    } else {
      context.deltas.add(const ComparisonDelta(
        category: 'MIL',
        valueBefore: 'An',
        valueAfter: 'Aus',
        status: TrafficLightStatus.green,
        explanationKey: 'comparison_mil_turned_off',
      ));
    }
  }
}
