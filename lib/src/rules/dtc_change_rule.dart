import '../../models/comparison_result.dart';
import 'comparison_rule.dart';

/// Erkennt neu aufgetretene DTCs (Diagnostic Trouble Codes).
///
/// Signal-Input: dtc.newCodes
///
/// Neue DTCs → ROT (neues Fahrzeugproblem).
class DtcChangeRule extends ComparisonRule {
  @override
  String get id => 'dtc_change';

  @override
  String get name => 'Neue DTCs erkannt';

  @override
  int get priority => 300;

  @override
  Set<String> get inputSignals => {
    SignalId.dtcNewCodes,
    SignalId.dtcCodes,
  };

  @override
  void evaluate(AnalysisContext context) {
    final newDtcs = context.readSignal<Set<String>>(SignalId.dtcNewCodes);
    if (newDtcs == null || newDtcs.isEmpty) return;

    final before = context.before.dtcCodes;
    final after = context.after.dtcCodes;

    context.deltas.add(ComparisonDelta(
      category: 'DTCs',
      valueBefore: before.isEmpty ? 'Keine' : before.join(', '),
      valueAfter: after.join(', '),
      status: TrafficLightStatus.red,
      explanationKey: 'comparison_new_dtcs',
    ));
  }
}
