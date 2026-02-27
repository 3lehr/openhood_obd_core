import 'dart:convert';

/// Datenmodell für ein simuliertes Fahrzeugprofil.
///
/// Wird aus den JSON-Profilen in `assets/profiles/` geladen.
/// Enthält alle OBD2-Daten die der Simulator braucht.
class VehicleProfile {
  final String name;
  final String description;
  final String vin;
  final int year;
  final String fuelType;
  final bool milOn;
  final int dtcCount;
  final List<String> storedDtcs;
  final List<String> pendingDtcs;
  final Map<String, List<bool>> readiness;
  final Map<String, int> pidValues;
  final String supportedPids0120;
  final String supportedPids2140;
  final String supportedPids4160;

  const VehicleProfile({
    required this.name,
    required this.description,
    required this.vin,
    required this.year,
    required this.fuelType,
    required this.milOn,
    required this.dtcCount,
    required this.storedDtcs,
    required this.pendingDtcs,
    required this.readiness,
    required this.pidValues,
    required this.supportedPids0120,
    required this.supportedPids2140,
    required this.supportedPids4160,
  });

  /// Ob das Fahrzeug ein Diesel ist.
  bool get isDiesel => fuelType == 'diesel';

  /// Ob das Fahrzeug ein Benziner ist.
  bool get isGasoline => fuelType == 'gasoline';

  /// Aus JSON-String parsen.
  factory VehicleProfile.fromJson(String jsonString) {
    final map = json.decode(jsonString) as Map<String, dynamic>;
    return VehicleProfile.fromMap(map);
  }

  /// Aus Map parsen.
  factory VehicleProfile.fromMap(Map<String, dynamic> map) {
    final readinessMap = <String, List<bool>>{};
    final rawReadiness = map['readiness'] as Map<String, dynamic>? ?? {};
    for (final entry in rawReadiness.entries) {
      final values = (entry.value as List<dynamic>)
          .map((v) => v as bool)
          .toList();
      readinessMap[entry.key] = values;
    }

    final pidMap = <String, int>{};
    final rawPids = map['pid_values'] as Map<String, dynamic>? ?? {};
    for (final entry in rawPids.entries) {
      pidMap[entry.key] = (entry.value as num).toInt();
    }

    return VehicleProfile(
      name: map['name'] as String? ?? 'unknown',
      description: map['description'] as String? ?? '',
      vin: map['vin'] as String? ?? '',
      year: (map['year'] as num?)?.toInt() ?? 2020,
      fuelType: map['fuel_type'] as String? ?? 'gasoline',
      milOn: map['mil_on'] as bool? ?? false,
      dtcCount: (map['dtc_count'] as num?)?.toInt() ?? 0,
      storedDtcs: (map['stored_dtcs'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          [],
      pendingDtcs: (map['pending_dtcs'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          [],
      readiness: readinessMap,
      pidValues: pidMap,
      supportedPids0120:
          map['supported_pids_01_20'] as String? ?? '0x00000000',
      supportedPids2140:
          map['supported_pids_21_40'] as String? ?? '0x00000000',
      supportedPids4160:
          map['supported_pids_41_60'] as String? ?? '0x00000000',
    );
  }

  /// Benutzerfreundlicher Anzeige-Name.
  String get displayName {
    return name
        .replaceAll('_', ' ')
        .split(' ')
        .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }

  /// Status-Icon basierend auf Profil-Daten.
  String get statusEmoji {
    if (milOn && dtcCount > 0) return '🔴';
    if (pendingDtcs.isNotEmpty) return '🟡';
    final hasIncomplete = readiness.values.any(
      (v) => v.length >= 2 && v[0] && !v[1],
    );
    if (!milOn && dtcCount == 0 && hasIncomplete) return '🟠';
    if (!milOn && dtcCount == 0) return '🟢';
    return '⚪';
  }
}
