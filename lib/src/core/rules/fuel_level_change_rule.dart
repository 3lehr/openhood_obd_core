import '../../models/comparison_result.dart';
import 'comparison_rule.dart';

/// Spritztour-Erkennung: Erkennt signifikante Tankfüllstand-Änderungen.
///
/// Wenn zwischen Vorher- und Nachher-Scan der Tankfüllstand deutlich
/// gesunken ist, wurde das Fahrzeug längere Zeit gefahren.
///
/// Im Werkstatt-Kontext: Wenn die Werkstatt nur einen Ölwechsel machen
/// sollte aber 20 % Tank fehlen → auffällig.
///
/// Schwellwert: > 10 % Differenz = merkliche Fahrt.
class FuelLevelChangeRule extends ComparisonRule {
  /// Ab dieser Differenz (%) wird gewarnt.
  final double fuelChangeThreshold;

  FuelLevelChangeRule({this.fuelChangeThreshold = 10});

  @override
  String get id => 'fuel_level_change';

  @override
  String get name => 'Spritztour-Erkennung';

  @override
  int get priority => 500;

  @override
  Set<String> get inputSignals => {
    SignalId.pidFuelLevel,
  };

  @override
  void evaluate(AnalysisContext context) {
    final fuelBefore = context.before.pidValues['2f'];
    final fuelAfter = context.after.pidValues['2f'];
    if (fuelBefore == null || fuelAfter == null) return;

    final diff = fuelBefore - fuelAfter;

    if (diff < fuelChangeThreshold) return;

    context.deltas.add(ComparisonDelta(
      category: 'Tankfüllstand',
      valueBefore: '${fuelBefore.toStringAsFixed(0)} %',
      valueAfter: '${fuelAfter.toStringAsFixed(0)} %',
      status: TrafficLightStatus.yellow,
      explanationKey: 'comparison_fuel_level_drop',
    ));
  }
}
