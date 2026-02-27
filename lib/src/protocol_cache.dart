import 'package:shared_preferences/shared_preferences.dart';

/// Cache für das zuletzt erkannte OBD2-Protokoll pro Dongle.
///
/// ELM327 `ATSP0` (Auto-Protokoll) ist der Flaschenhals bei jedem
/// Connect: Der Dongle probiert alle Protokolle durch (~5–15s,
/// besonders langsam bei Klon-Dongles).
///
/// Strategie:
/// 1. Nach erstem Connect: `ATDPN` → Protokollnummer cachen
/// 2. Bei Re-Connect: `ATSPn` mit gecachtem Protokoll (sofort!)
/// 3. Falls Cache-Treffer fehlschlägt → Fallback auf `ATSP0`
///
/// Key-Format: `elm327_protocol_{deviceId}` — pro Dongle getrennt,
/// damit verschiedene Dongles verschiedene Protokolle cachen können.
class ProtocolCache {
  final SharedPreferences _prefs;

  /// Prefix für SharedPreferences-Keys.
  static const String _keyPrefix = 'elm327_protocol_';

  /// Max-Alter eines Cache-Eintrags (30 Tage).
  /// Danach wird neu gescannt — Fahrzeug könnte gewechselt worden sein.
  static const Duration maxAge = Duration(days: 30);

  /// Timestamp-Key-Prefix.
  static const String _tsPrefix = 'elm327_protocol_ts_';

  ProtocolCache({required SharedPreferences prefs}) : _prefs = prefs;

  /// Gecachtes Protokoll für einen Dongle abrufen.
  ///
  /// Gibt den ELM327-Protokoll-Nummer-String zurück (z.B. "6" für
  /// ISO 15765-4 CAN 11-Bit 500kBaud), oder `null` wenn nichts
  /// gecacht / abgelaufen ist.
  String? getProtocol(String deviceId) {
    final key = '$_keyPrefix$deviceId';
    final tsKey = '$_tsPrefix$deviceId';

    final protocol = _prefs.getString(key);
    if (protocol == null) return null;

    final timestamp = _prefs.getInt(tsKey);
    if (timestamp != null) {
      final cachedAt = DateTime.fromMillisecondsSinceEpoch(timestamp);
      if (DateTime.now().difference(cachedAt) > maxAge) {
        _prefs.remove(key);
        _prefs.remove(tsKey);
        return null;
      }
    }

    return protocol;
  }

  /// Erkanntes Protokoll für einen Dongle cachen.
  ///
  /// [protocolNumber] ist die Antwort von `ATDPN`,
  /// z.B. "A6" (Auto, ISO 15765-4 CAN 11-Bit 500kBaud).
  /// Das 'A'-Prefix (Auto-Detect) wird entfernt, nur die Ziffer
  /// wird gespeichert.
  Future<void> setProtocol(String deviceId, String protocolNumber) async {
    final cleaned = protocolNumber
        .replaceAll(RegExp(r'[^0-9A-Fa-f]'), '')
        .replaceFirst(RegExp(r'^[Aa]'), '');

    if (cleaned.isEmpty) return;

    final key = '$_keyPrefix$deviceId';
    final tsKey = '$_tsPrefix$deviceId';

    await _prefs.setString(key, cleaned);
    await _prefs.setInt(tsKey, DateTime.now().millisecondsSinceEpoch);
  }

  /// Cache-Eintrag für einen Dongle löschen (z.B. nach Protokoll-Fehler).
  Future<void> clearProtocol(String deviceId) async {
    await _prefs.remove('$_keyPrefix$deviceId');
    await _prefs.remove('$_tsPrefix$deviceId');
  }

  /// Alle gecachten Protokolle löschen.
  Future<void> clearAll() async {
    final keys = _prefs.getKeys();
    for (final key in keys) {
      if (key.startsWith(_keyPrefix) || key.startsWith(_tsPrefix)) {
        await _prefs.remove(key);
      }
    }
  }
}
