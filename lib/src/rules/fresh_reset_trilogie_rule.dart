import '../../models/comparison_result.dart';
import 'comparison_rule.dart';

/// Fresh-Reset-Trilogie: Kreuzanalyse dreier Reset-Indikatoren.
///
/// Kombiniert PID 31 (km seit Clear), PID 30 (Warmup-Zyklen),
/// PID 4E (Minuten seit Clear) für eine robustere Reset-Erkennung.
///
/// Einzeln betrachtet kann jeder Wert natürlich niedrig sein
/// (z. B. Neuwagen). Aber wenn ALLE drei gleichzeitig sehr niedrig
/// sind UND Monitore incomplete → starker Hinweis auf Reset.
///
/// Kann auch im Einzelscan genutzt werden (GW-Check).
class FreshResetTrilogieRule extends ComparisonRule {
  /// km seit Clear: verdächtig wenn darunter (SAE J1979, PID 31).
  final double kmThreshold;

  /// Warmup-Zyklen: verdächtig wenn darunter (PID 30).
  final double warmupThreshold;

  /// Minuten seit Clear: verdächtig wenn darunter (PID 4E).
  final double minutesThreshold;

  FreshResetTrilogieRule({
    this.kmThreshold = 50,
    this.warmupThreshold = 3,
    this.minutesThreshold = 300,
  });

  @override
  String get id => 'fresh_reset_trilogie';

  @override
  String get name => 'Fresh-Reset-Trilogie';

  @override
  int get priority => 150;

  @override
  Set<String> get inputSignals => {
    SignalId.pidKmSinceReset,
    SignalId.pidWarmupCycles,
    SignalId.pidMinutesSinceReset,
    SignalId.readinessIncompleteCount,
    SignalId.readinessAvailableCount,
    SignalId.readinessDtcCount,
  };

  @override
  void evaluate(AnalysisContext context) {
    final km = context.readSignal<double>(SignalId.pidKmSinceReset);
    final warmups = context.readSignal<double>(SignalId.pidWarmupCycles);
    final minutes = context.readSignal<double>(SignalId.pidMinutesSinceReset);

    final available = [km, warmups, minutes].where((v) => v != null).length;
    if (available < 2) return;

    var suspiciousCount = 0;
    if (km != null && km < kmThreshold) suspiciousCount++;
    if (warmups != null && warmups < warmupThreshold) suspiciousCount++;
    if (minutes != null && minutes < minutesThreshold) suspiciousCount++;

    if (suspiciousCount < 2) return;

    final incompleteCount =
        context.readSignal<int>(SignalId.readinessIncompleteCount) ?? 0;
    final availableCount =
        context.readSignal<int>(SignalId.readinessAvailableCount) ?? 0;
    final dtcCount =
        context.readSignal<int>(SignalId.readinessDtcCount) ?? 0;

    final hasIncompleteMonitors =
        availableCount > 0 && incompleteCount > 0 && dtcCount == 0;

    if (!hasIncompleteMonitors && suspiciousCount < 3) return;

    final isStrong = suspiciousCount == 3;

    final valueParts = <String>[];
    if (km != null) valueParts.add('${km.toStringAsFixed(0)} km');
    if (warmups != null) {
      valueParts.add('${warmups.toStringAsFixed(0)} Warmups');
    }
    if (minutes != null) {
      valueParts.add('${minutes.toStringAsFixed(0)} min');
    }

    context.deltas.add(ComparisonDelta(
      category: 'Fresh-Reset-Trilogie',
      valueBefore: '',
      valueAfter: valueParts.join(', '),
      status:
          isStrong ? TrafficLightStatus.red : TrafficLightStatus.yellow,
      explanationKey: isStrong
          ? 'comparison_fresh_reset_strong'
          : 'comparison_fresh_reset_moderate',
    ));
  }

  /// Statische Analyse für Einzelscan (GW-Check).
  ///
  /// Gibt (suspiciousCount, isStrong) zurück.
  /// suspiciousCount ≥ 2 → Reset-Verdacht, 3 → starker Verdacht.
  static ({int count, bool isStrong}) analyzeSingle({
    required double? kmSinceReset,
    required double? warmupCycles,
    required double? minutesSinceReset,
    double kmThreshold = 50,
    double warmupThreshold = 3,
    double minutesThreshold = 300,
  }) {
    var count = 0;
    if (kmSinceReset != null && kmSinceReset < kmThreshold) count++;
    if (warmupCycles != null && warmupCycles < warmupThreshold) count++;
    if (minutesSinceReset != null && minutesSinceReset < minutesThreshold) {
      count++;
    }
    return (count: count, isStrong: count >= 3);
  }
}
