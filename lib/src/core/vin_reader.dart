/// Parser für OBD2 Mode 09 PID 02 — Vehicle Identification Number (VIN).
///
/// VIN ist 17 Zeichen, ASCII-kodiert in der OBD2-Response.
/// Response-Format: `49 02 01 [17 ASCII-Bytes]`
///
/// ~90-95% der Fahrzeuge ab BJ 2004 unterstützen VIN.
/// Klon-Dongles haben ~30% Multi-Frame-Fehler → Retry + manuelle Eingabe.
///
/// Referenz: SAE J1979, ISO 3779
class VinReader {
  VinReader._();

  /// VIN-Länge nach ISO 3779.
  static const vinLength = 17;

  /// Parst eine Hex-String-Response wie
  /// `"49 02 01 57 46 30 57 58 58 47 43 44 57 4C 41 30 30 30 30 30 31"`.
  ///
  /// Gibt `null` zurück bei ungültiger/fehlender Response.
  static String? parseFromString(String response) {
    final trimmed = response.trim().toUpperCase();

    if (trimmed.isEmpty || trimmed == 'NO DATA' || trimmed == 'ERROR') {
      return null;
    }

    final bytes = _hexToBytes(trimmed);
    if (bytes.isEmpty) return null;

    return parse(bytes);
  }

  /// Konvertiert einen Hex-String (mit oder ohne Leerzeichen) in Bytes.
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

  /// Parst Roh-Bytes zu einem VIN-String.
  ///
  /// Erkennt automatisch Multi-Line-Responses:
  /// ```
  /// 49 02 01 W  0  L  0    ← Line 1 (Sequence 01)
  /// 49 02 02 0  0  0  0    ← Line 2 (Sequence 02)
  /// 49 02 03 0  Y  2  7    ← Line 3 (Sequence 03)
  /// 49 02 04 7  7  6  6    ← Line 4 (Sequence 04)
  /// 49 02 05 6  0  0  0    ← Line 5 (Sequence 05, Padding)
  /// ```
  static String? parse(List<int> bytes) {
    if (bytes.isEmpty) return null;

    List<int> asciiBytes;

    if (bytes.length >= 3 &&
        bytes[0] == 0x49 &&
        bytes[1] == 0x02) {
      asciiBytes = <int>[];
      var i = 0;
      while (i < bytes.length) {
        if (i + 2 < bytes.length &&
            bytes[i] == 0x49 &&
            bytes[i + 1] == 0x02) {
          i += 3;
        } else {
          asciiBytes.add(bytes[i]);
          i++;
        }
      }
    } else {
      asciiBytes = bytes;
    }

    while (asciiBytes.isNotEmpty && asciiBytes.last == 0) {
      asciiBytes.removeLast();
    }

    if (asciiBytes.length < vinLength) return null;

    final vin = String.fromCharCodes(asciiBytes.take(vinLength));

    if (!isValidVin(vin)) return null;

    return vin;
  }

  /// Prüft ob ein VIN-String gültig ist (Basis-Check).
  ///
  /// Prüft nur Länge und erlaubte Zeichen, NICHT die Prüfziffer.
  static bool isValidVin(String? vin) {
    if (vin == null || vin.length != vinLength) return false;

    return RegExp(r'^[A-Z0-9]{17}$').hasMatch(vin);
  }
}
