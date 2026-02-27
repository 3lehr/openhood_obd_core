// ignore_for_file: avoid_print

/// Liste der erlaubten OBD2-Modes für OpenHood.
enum AllowedObd2Mode {
  /// Mode 01 — Live Powertrain Data (Sensordaten lesen)
  mode01,

  /// Mode 02 — Freeze Frame Data (Snapshot bei Fehler)
  mode02,

  /// Mode 03 — Read Diagnostic Trouble Codes (Fehlercodes lesen)
  mode03,

  /// Mode 09 — Vehicle Information (VIN etc.)
  mode09,
}

/// Prüft ob ein OBD2-Command-String sicher ist.
///
/// Gibt `false` zurück wenn der Command destruktiv ist (Mode 04, 08).
/// Nutzung: Kann als zusätzliche Runtime-Sperre vor jedem OBD2-Send
/// eingebaut werden.
bool isCommandSafe(String command) {
  final sanitized = command.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
  final trimmed = sanitized.trim().toUpperCase();

  if (trimmed.isEmpty) return false;

  final compact = trimmed.replaceAll(' ', '');

  if (compact == '04' || compact.startsWith('04')) {
    return false;
  }

  if (compact == '08' || compact.startsWith('08')) {
    return false;
  }

  return true;
}
