/// Bestimmt welche Features basierend auf unterstützten PIDs verfügbar sind.
///
/// Graceful Degradation Tiers (OBD2-Referenz):
/// - 🟢 Garantiert: DTCs, Readiness (>97%)
/// - 🟡 Meistens: VIN, KM seit Reset (80-95%)
/// - 🟠 Bonus: Tank, Kühlmitteltemp, RPM (75-90%)
/// - 🔴 Wenige: Odometer automatisch (15-35%)
class FeatureAvailability {
  /// PID 01 — Readiness + MIL Status.
  final bool hasReadiness;

  /// Mode 03 — Stored DTCs (immer verfügbar, OBD2-Pflicht).
  final bool hasDtcs;

  /// Mode 09 PID 02 — VIN (erfordert separaten Check).
  final bool hasVin;

  /// PID 2F — Kraftstoff-Füllstand.
  final bool hasFuelLevel;

  /// PID 31 — Distanz seit Codes gelöscht.
  final bool hasDistanceSinceReset;

  /// PID 05 — Kühlmitteltemperatur.
  final bool hasCoolantTemp;

  /// PID 0C — Drehzahl.
  final bool hasRpm;

  /// PID 0D — Geschwindigkeit.
  final bool hasSpeed;

  /// PID A6 — Odometer (selten, ab 2019+).
  final bool hasOdometer;

  const FeatureAvailability({
    required this.hasReadiness,
    required this.hasDtcs,
    required this.hasVin,
    required this.hasFuelLevel,
    required this.hasDistanceSinceReset,
    required this.hasCoolantTemp,
    required this.hasRpm,
    required this.hasSpeed,
    required this.hasOdometer,
  });

  /// Erstellt [FeatureAvailability] aus einer Menge unterstützter PIDs.
  ///
  /// [vinSupported] wird separat ermittelt (Mode 09 Versuch).
  factory FeatureAvailability.fromSupportedPids(
    Set<int> supportedPids, {
    bool vinSupported = false,
  }) {
    return FeatureAvailability(
      hasReadiness: supportedPids.contains(0x01),
      hasDtcs: true,
      hasVin: vinSupported,
      hasFuelLevel: supportedPids.contains(0x2F),
      hasDistanceSinceReset: supportedPids.contains(0x31),
      hasCoolantTemp: supportedPids.contains(0x05),
      hasRpm: supportedPids.contains(0x0C),
      hasSpeed: supportedPids.contains(0x0D),
      hasOdometer: supportedPids.contains(0xA6),
    );
  }

  /// Features im 🟢 Garantiert-Tier.
  List<String> get guaranteedFeatures {
    final features = <String>[];
    if (hasReadiness) features.add('Readiness');
    if (hasDtcs) features.add('DTCs');
    return features;
  }

  /// Features im 🟡 Meistens-Tier.
  List<String> get commonFeatures {
    final features = <String>[];
    if (hasVin) features.add('VIN');
    if (hasDistanceSinceReset) features.add('Distance Since Reset');
    return features;
  }

  /// Features im 🟠 Bonus-Tier.
  List<String> get bonusFeatures {
    final features = <String>[];
    if (hasFuelLevel) features.add('Fuel Level');
    if (hasCoolantTemp) features.add('Coolant Temp');
    if (hasRpm) features.add('RPM');
    if (hasSpeed) features.add('Speed');
    return features;
  }

  /// Gesamtanzahl verfügbarer Features.
  int get availableFeatureCount =>
      guaranteedFeatures.length +
      commonFeatures.length +
      bonusFeatures.length +
      (hasOdometer ? 1 : 0);
}
