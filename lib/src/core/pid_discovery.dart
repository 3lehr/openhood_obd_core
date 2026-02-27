/// Parser für OBD2 PID 00/20/40 Supported PIDs Bitmasks.
///
/// Jede Response enthält 4 Datenbytes (32 Bits), wobei jedes Bit
/// angibt ob der entsprechende PID unterstützt wird.
///
/// ```
/// PID 00: Supported PIDs [01-20]
/// PID 20: Supported PIDs [21-40]
/// PID 40: Supported PIDs [41-60]
/// ```
///
/// Wenn Bit 32 (= PID 20 bzw. 40) gesetzt ist, weitere Gruppen abfragen.
///
/// Referenz: SAE J1979
class PidDiscovery {
  PidDiscovery._();

  /// Parst eine Hex-String-Response wie `"41 00 BE 3E B8 13"`.
  ///
  /// [baseOffset] ist der erste PID in der Gruppe (0x01, 0x21, 0x41).
  /// Gibt ein Set der unterstützten PID-Nummern zurück.
  static Set<int> parseSupportedPids(
    String response, {
    required int baseOffset,
  }) {
    final trimmed = response.trim().toUpperCase();

    if (trimmed.isEmpty || trimmed == 'NO DATA' || trimmed == 'ERROR') {
      return {};
    }

    final parts = trimmed
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();

    if (parts.length < 6) return {};

    final bytes = <int>[];
    for (final part in parts) {
      final value = int.tryParse(part, radix: 16);
      if (value == null) return {};
      bytes.add(value);
    }

    if (bytes.length < 6) return {};

    final dataBytes = bytes.sublist(2, 6);
    return parseBitmask(dataBytes, baseOffset: baseOffset);
  }

  /// Parst 4 Bitmask-Bytes zu einem Set von PID-Nummern.
  ///
  /// Bit 7 (MSB) von Byte 0 = erster PID ([baseOffset]).
  /// Bit 0 (LSB) von Byte 3 = letzter PID ([baseOffset + 31]).
  static Set<int> parseBitmask(
    List<int> dataBytes, {
    required int baseOffset,
  }) {
    if (dataBytes.length < 4) return {};

    final pids = <int>{};

    for (var byteIndex = 0; byteIndex < 4; byteIndex++) {
      final byte = dataBytes[byteIndex];
      for (var bit = 7; bit >= 0; bit--) {
        if ((byte & (1 << bit)) != 0) {
          final pid = baseOffset + (byteIndex * 8) + (7 - bit);
          pids.add(pid);
        }
      }
    }

    return pids;
  }
}
