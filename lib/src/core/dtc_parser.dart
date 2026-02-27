/// Parser für OBD2 Mode 03 Diagnostic Trouble Codes (DTCs).
///
/// DTC-Format: 2 Bytes pro Code.
/// ```
/// Byte 1 High Nibble → Typ + Subkategorie:
///   00 = P0, 01 = P1, 02 = P2, 03 = P3
///   04 = C0, 05 = C1, 06 = C2, 07 = C3
///   08 = B0, 09 = B1, 0A = B2, 0B = B3
///   0C = U0, 0D = U1, 0E = U2, 0F = U3
/// Byte 1 Low Nibble + Byte 2 → 3-stelliger Code
/// ```
///
/// Referenz: SAE J1979, ISO 15031-6
class DtcParser {
  DtcParser._();

  /// Typ-Buchstabe basierend auf den obersten 2 Bits von Byte 1.
  static const _typeChars = ['P', 'C', 'B', 'U'];

  /// Parst eine Roh-Response (Hex-String) wie `"43 02 03 01 04 20"`.
  ///
  /// Gibt eine Liste von DTC-Strings zurück (z.B. `["P0301", "P0420"]`).
  /// Gibt leere Liste bei `"NO DATA"` oder fehlenden Daten.
  static List<String> parseFromString(String response) {
    final trimmed = response.trim().toUpperCase();

    if (trimmed.isEmpty || trimmed == 'NO DATA' || trimmed == 'ERROR') {
      return [];
    }

    final bytes = _hexToBytes(trimmed);
    if (bytes.isEmpty) return [];

    return parse(bytes);
  }

  /// Konvertiert einen Hex-String (mit oder ohne Leerzeichen) in Bytes.
  ///
  /// Handhabt beide Formate:
  /// - Mit Spaces: `"43 03 01 04"` (ATS1 / Standard)
  /// - Ohne Spaces: `"43030104"` (ATS0 / Klon-Dongles)
  static List<int> _hexToBytes(String hex) {
    final clean = hex.replaceAll(RegExp(r'[^0-9A-Fa-f\s]'), '').trim();
    if (clean.isEmpty) return [];

    if (clean.contains(' ')) {
      final bytes = <int>[];
      for (final part in clean.split(RegExp(r'\s+'))) {
        if (part.isEmpty) continue;
        final value = int.tryParse(part, radix: 16);
        if (value == null) return [];
        bytes.add(value);
      }
      return bytes;
    }

    final bytes = <int>[];
    for (var i = 0; i + 1 < clean.length; i += 2) {
      final value = int.tryParse(clean.substring(i, i + 2), radix: 16);
      if (value == null) return [];
      bytes.add(value);
    }
    return bytes;
  }

  /// Parst Roh-Bytes `[0x43, count, byte1, byte2, ...]` zu DTC-Strings.
  static List<String> parse(List<int> bytes) {
    if (bytes.length < 2) return [];

    if (bytes[0] != 0x43) return [];

    final count = bytes[1];
    if (count == 0) return [];

    final dtcs = <String>[];

    for (var i = 2; i + 1 < bytes.length && dtcs.length < count; i += 2) {
      final high = bytes[i];
      final low = bytes[i + 1];

      if (high == 0 && low == 0) continue;

      dtcs.add(decodeSingleDtc(high, low));
    }

    return dtcs;
  }

  /// Dekodiert ein einzelnes 2-Byte DTC-Paar zu einem String.
  ///
  /// Beispiel: `decodeSingleDtc(0x04, 0x20)` → `"P0420"`
  static String decodeSingleDtc(int highByte, int lowByte) {
    final typeIndex = (highByte >> 6) & 0x03;
    final typeChar = _typeChars[typeIndex];

    final secondDigit = (highByte >> 4) & 0x03;

    final thirdDigit = highByte & 0x0F;

    final lastTwo = lowByte.toRadixString(16).toUpperCase().padLeft(2, '0');

    return '$typeChar$secondDigit$thirdDigit$lastTwo';
  }
}
