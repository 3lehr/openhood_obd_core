import 'dart:async';

import 'package:flutter/foundation.dart';

import 'ble_obd2_service.dart';

/// Einzelner Testlauf mit einer bestimmten Konfiguration.
class DiagnosticRun {
  /// Laufende Nummer.
  final int runNumber;

  /// Konfiguration die bei diesem Lauf verwendet wurde.
  final DiagnosticConfig config;

  /// Zeitstempel des Starts.
  final DateTime startedAt;

  /// Dauer des Testlaufs.
  final Duration duration;

  /// Ob der Lauf komplett erfolgreich war.
  final bool success;

  /// Einzelne Schritt-Ergebnisse.
  final List<DiagnosticStep> steps;

  /// Fehlermeldung falls der Lauf fehlgeschlagen ist.
  final String? errorMessage;

  const DiagnosticRun({
    required this.runNumber,
    required this.config,
    required this.startedAt,
    required this.duration,
    required this.success,
    required this.steps,
    this.errorMessage,
  });

  /// Erfolgsquote der einzelnen Schritte (0.0–1.0).
  double get stepSuccessRate {
    if (steps.isEmpty) return 0.0;
    return steps.where((s) => s.success).length / steps.length;
  }

  Map<String, dynamic> toJson() => {
        'run': runNumber,
        'config': config.toJson(),
        'startedAt': startedAt.toUtc().toIso8601String(),
        'durationMs': duration.inMilliseconds,
        'success': success,
        'stepSuccessRate': stepSuccessRate,
        'steps': steps.map((s) => s.toJson()).toList(),
        if (errorMessage != null) 'error': errorMessage,
      };
}

/// Einzelner Schritt innerhalb eines Testlaufs.
class DiagnosticStep {
  /// Name des Schritts (z.B. "ATZ", "0101", "03").
  final String name;

  /// Gesendeter Befehl.
  final String command;

  /// Beschreibung des Schritts.
  final String description;

  /// Rohe Antwort vom Dongle.
  final String? rawResponse;

  /// Geparster Wert (für Anzeige).
  final String? parsedValue;

  /// Ob der Schritt erfolgreich war.
  final bool success;

  /// Dauer des Schritts.
  final Duration duration;

  /// Fehlermeldung bei Misserfolg.
  final String? error;

  const DiagnosticStep({
    required this.name,
    required this.command,
    required this.description,
    this.rawResponse,
    this.parsedValue,
    required this.success,
    required this.duration,
    this.error,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'command': command,
        'description': description,
        'rawResponse': rawResponse,
        'parsedValue': parsedValue,
        'success': success,
        'durationMs': duration.inMilliseconds,
        if (error != null) 'error': error,
      };
}

/// Konfiguration für einen einzelnen Testlauf.
///
/// Die Testschleife variiert diese Parameter automatisch.
class DiagnosticConfig {
  /// Beschreibung der Konfiguration.
  final String label;

  /// Inter-Command-Delay (Pause zwischen Befehlen).
  final Duration interCommandDelay;

  /// Command-Timeout.
  final Duration commandTimeout;

  /// Ob vor jedem Command ein ATZ-Reset gesendet wird.
  final bool resetBeforeCommands;

  /// AT-Init-Sequenz (alternative Initialisierungen).
  final List<String> initSequence;

  /// Ob Spaces in Antworten erwartet werden (ATS1 vs ATS0).
  final bool spacesEnabled;

  /// Retry-Anzahl pro Command.
  final int retriesPerCommand;

  const DiagnosticConfig({
    required this.label,
    this.interCommandDelay = const Duration(milliseconds: 100),
    this.commandTimeout = const Duration(seconds: 5),
    this.resetBeforeCommands = false,
    this.initSequence = const ['ATZ', 'ATE0', 'ATL0', 'ATS1', 'ATH0', 'ATSP0'],
    this.spacesEnabled = true,
    this.retriesPerCommand = 1,
  });

  Map<String, dynamic> toJson() => {
        'label': label,
        'interCommandDelayMs': interCommandDelay.inMilliseconds,
        'commandTimeoutMs': commandTimeout.inMilliseconds,
        'resetBeforeCommands': resetBeforeCommands,
        'initSequence': initSequence,
        'spacesEnabled': spacesEnabled,
        'retriesPerCommand': retriesPerCommand,
      };
}

/// Gesamtbericht aller Testdurchläufe.
class DongleDiagnosticReport {
  /// Zeitstempel der Diagnose.
  final DateTime timestamp;

  /// Dongle-Firmware.
  final String? dongleFirmware;

  /// Dongle-Name (BLE advertised name).
  final String? dongleName;

  /// Geräte-Info (Phone-Modell, OS-Version).
  final String deviceInfo;

  /// App-Version.
  final String appVersion;

  /// Alle Testdurchläufe.
  final List<DiagnosticRun> runs;

  /// Die beste Konfiguration (höchste Erfolgsquote, schnellste Zeit).
  final DiagnosticConfig? bestConfig;

  /// Zusammenfassung.
  final String summary;

  const DongleDiagnosticReport({
    required this.timestamp,
    this.dongleFirmware,
    this.dongleName,
    required this.deviceInfo,
    required this.appVersion,
    required this.runs,
    this.bestConfig,
    required this.summary,
  });

  /// Gesamte Erfolgsquote über alle Runs.
  double get overallSuccessRate {
    if (runs.isEmpty) return 0.0;
    return runs.where((r) => r.success).length / runs.length;
  }

  /// Als JSON für Export.
  Map<String, dynamic> toJson() => {
        'timestamp': timestamp.toUtc().toIso8601String(),
        'dongleFirmware': dongleFirmware,
        'dongleName': dongleName,
        'deviceInfo': deviceInfo,
        'appVersion': appVersion,
        'overallSuccessRate': overallSuccessRate,
        'bestConfig': bestConfig?.toJson(),
        'summary': summary,
        'runs': runs.map((r) => r.toJson()).toList(),
      };

  /// Als lesbarer Text für Share/Copy.
  String toShareText() {
    final buf = StringBuffer()
      ..writeln('=== OpenHood Dongle-Diagnose ===')
      ..writeln('Datum: ${timestamp.toUtc().toIso8601String()}')
      ..writeln('Dongle: ${dongleName ?? "?"} (${dongleFirmware ?? "?"})')
      ..writeln('Gerät: $deviceInfo')
      ..writeln('App: $appVersion')
      ..writeln()
      ..writeln('Ergebnis: ${(overallSuccessRate * 100).toStringAsFixed(0)}% '
          'erfolgreich (${runs.where((r) => r.success).length}/${runs.length} Durchläufe)')
      ..writeln();

    if (bestConfig != null) {
      buf
        ..writeln('Beste Konfiguration: ${bestConfig!.label}')
        ..writeln('  Delay: ${bestConfig!.interCommandDelay.inMilliseconds}ms')
        ..writeln('  Timeout: ${bestConfig!.commandTimeout.inSeconds}s')
        ..writeln('  Spaces: ${bestConfig!.spacesEnabled ? "AN" : "AUS"}')
        ..writeln();
    }

    buf.writeln('--- Einzelne Durchläufe ---');
    for (final run in runs) {
      buf
        ..writeln()
        ..writeln('#${run.runNumber}: ${run.config.label} '
            '— ${run.success ? "OK" : "FEHLER"} '
            '(${run.duration.inMilliseconds}ms, '
            '${(run.stepSuccessRate * 100).toStringAsFixed(0)}% Schritte OK)');
      for (final step in run.steps) {
        buf.writeln('  ${step.success ? "✓" : "✗"} ${step.name}: '
            '${step.parsedValue ?? step.rawResponse ?? step.error ?? "?"} '
            '(${step.duration.inMilliseconds}ms)');
      }
      if (run.errorMessage != null) {
        buf.writeln('  FEHLER: ${run.errorMessage}');
      }
    }

    buf
      ..writeln()
      ..writeln(summary);

    return buf.toString();
  }
}

/// Status-Callback für die UI.
typedef DiagnosticProgressCallback = void Function(
  int currentRun,
  int totalRuns,
  String currentStep,
  DiagnosticRun? lastCompletedRun,
);

/// Vordefinierte Konfigurationen zum Durchprobieren.
///
/// Jede Konfiguration variiert einen oder mehrere Parameter.
/// Die Schleife probiert alle durch und findet die beste.
List<DiagnosticConfig> get defaultDiagnosticConfigs => [
      const DiagnosticConfig(
        label: 'Standard',
        interCommandDelay: Duration(milliseconds: 100),
        commandTimeout: Duration(seconds: 5),
        spacesEnabled: true,
      ),
      const DiagnosticConfig(
        label: 'Langsam (300ms Delay)',
        interCommandDelay: Duration(milliseconds: 300),
        commandTimeout: Duration(seconds: 8),
        spacesEnabled: true,
      ),
      const DiagnosticConfig(
        label: 'Schnell (50ms Delay)',
        interCommandDelay: Duration(milliseconds: 50),
        commandTimeout: Duration(seconds: 3),
        spacesEnabled: true,
      ),
      const DiagnosticConfig(
        label: 'Ohne Spaces (ATS0)',
        interCommandDelay: Duration(milliseconds: 100),
        commandTimeout: Duration(seconds: 5),
        spacesEnabled: false,
        initSequence: ['ATZ', 'ATE0', 'ATL0', 'ATS0', 'ATH0', 'ATSP0'],
      ),
      const DiagnosticConfig(
        label: 'Klon-Modus (langsam+ATS0)',
        interCommandDelay: Duration(milliseconds: 500),
        commandTimeout: Duration(seconds: 10),
        spacesEnabled: false,
        initSequence: ['ATZ', 'ATE0', 'ATL0', 'ATS0', 'ATH0', 'ATSP0'],
        retriesPerCommand: 2,
      ),
      const DiagnosticConfig(
        label: 'Reset-Modus (ATZ vor Daten)',
        interCommandDelay: Duration(milliseconds: 200),
        commandTimeout: Duration(seconds: 8),
        spacesEnabled: true,
        resetBeforeCommands: true,
        retriesPerCommand: 2,
      ),
    ];

/// Service für die automatisierte Dongle-Diagnose-Schleife.
///
/// Führt mehrere Testdurchläufe mit unterschiedlichen Konfigurationen durch:
/// - Variiert Timing (Delays, Timeouts)
/// - Variiert AT-Init-Sequenzen (ATS0 vs ATS1, Reset-Modus)
/// - Variiert Retry-Strategien
/// - Sammelt alle Ergebnisse in einem exportierbaren Report
///
/// Für Beta-Tester: Report als Text/JSON teilen → Entwickler analysiert.
class DongleDiagnosticService {
  final BleObd2Service _bleService;
  final String deviceInfo;
  final String appVersion;

  DongleDiagnosticService({
    required BleObd2Service bleService,
    required this.deviceInfo,
    this.appVersion = '1.0.0-beta.1',
  }) : _bleService = bleService;

  /// Führe die komplette Diagnose-Schleife durch.
  ///
  /// [configs] — die zu testenden Konfigurationen (Default: alle 6).
  /// [onProgress] — Callback für UI-Updates.
  /// [stopOnFirstSuccess] — Stoppe nach erstem komplett erfolgreichen Lauf.
  Future<DongleDiagnosticReport> runDiagnosticLoop({
    List<DiagnosticConfig>? configs,
    DiagnosticProgressCallback? onProgress,
    bool stopOnFirstSuccess = false,
  }) async {
    final testConfigs = configs ?? defaultDiagnosticConfigs;
    final runs = <DiagnosticRun>[];
    String? firmware;
    DiagnosticConfig? bestConfig;
    double bestScore = -1;

    for (var i = 0; i < testConfigs.length; i++) {
      final config = testConfigs[i];

      onProgress?.call(i + 1, testConfigs.length, 'Initialisiere...', null);

      final run = await _runSingleDiagnostic(
        runNumber: i + 1,
        config: config,
        onProgress: (step) {
          onProgress?.call(
            i + 1,
            testConfigs.length,
            step,
            runs.isNotEmpty ? runs.last : null,
          );
        },
      );

      runs.add(run);

      if (firmware == null) {
        for (final step in run.steps) {
          if (step.name == 'ATI' && step.success && step.parsedValue != null) {
            firmware = step.parsedValue;
            break;
          }
        }
      }

      final score = run.stepSuccessRate * 100 -
          (run.duration.inMilliseconds / 1000);
      if (score > bestScore) {
        bestScore = score;
        bestConfig = config;
      }

      if (stopOnFirstSuccess && run.success) {
        _log('Erster erfolgreicher Lauf bei Konfig #${i + 1}: ${config.label}');
        break;
      }
    }

    final successCount = runs.where((r) => r.success).length;
    final summary = _generateSummary(runs, bestConfig);

    return DongleDiagnosticReport(
      timestamp: DateTime.now(),
      dongleFirmware: firmware,
      dongleName: _bleService.dongleInfo?.firmwareVersion,
      deviceInfo: deviceInfo,
      appVersion: appVersion,
      runs: runs,
      bestConfig: successCount > 0 ? bestConfig : null,
      summary: summary,
    );
  }

  /// Einzelner Testlauf mit einer bestimmten Konfiguration.
  Future<DiagnosticRun> _runSingleDiagnostic({
    required int runNumber,
    required DiagnosticConfig config,
    void Function(String step)? onProgress,
  }) async {
    final startTime = DateTime.now();
    final steps = <DiagnosticStep>[];

    try {
      onProgress?.call('Init: ${config.label}');
      for (final cmd in config.initSequence) {
        final step = await _runStep(
          name: cmd,
          command: cmd,
          description: 'AT-Init: $cmd',
          timeout: config.commandTimeout,
        );
        steps.add(step);
        await Future<void>.delayed(config.interCommandDelay);
      }

      await Future<void>.delayed(const Duration(milliseconds: 300));

      if (config.resetBeforeCommands) {
        onProgress?.call('Reset vor Daten...');
        final resetStep = await _runStep(
          name: 'ATZ-Pre',
          command: 'ATZ',
          description: 'Reset vor Daten-Commands',
          timeout: config.commandTimeout,
        );
        steps.add(resetStep);
        await Future<void>.delayed(const Duration(milliseconds: 500));

        for (final cmd in ['ATE0', 'ATL0',
          config.spacesEnabled ? 'ATS1' : 'ATS0', 'ATH0', 'ATSP0']) {
          await _runStep(
            name: 'ReInit-$cmd',
            command: cmd,
            description: 'Re-Init nach Reset',
            timeout: config.commandTimeout,
          );
          await Future<void>.delayed(config.interCommandDelay);
        }
      }

      onProgress?.call('Firmware (ATI)...');
      final firmwareStep = await _runStep(
        name: 'ATI',
        command: 'ATI',
        description: 'Dongle-Firmware abfragen',
        timeout: config.commandTimeout,
      );
      steps.add(firmwareStep);
      await Future<void>.delayed(config.interCommandDelay);

      onProgress?.call('Protokoll (ATDPN)...');
      final protocolStep = await _runStep(
        name: 'ATDPN',
        command: 'ATDPN',
        description: 'OBD2-Protokoll erkennen',
        timeout: config.commandTimeout,
      );
      steps.add(protocolStep);
      await Future<void>.delayed(config.interCommandDelay);

      onProgress?.call('PID 00 (Supported PIDs)...');
      final pid00Step = await _runStep(
        name: '0100',
        command: '0100',
        description: 'Unterstützte PIDs abfragen',
        timeout: config.commandTimeout,
        validator: (response) =>
            response.contains('41') && !response.contains('ERROR'),
      );
      steps.add(pid00Step);
      await Future<void>.delayed(config.interCommandDelay);

      onProgress?.call('Readiness (0101)...');
      final readinessStep = await _runStep(
        name: '0101',
        command: '0101',
        description: 'Readiness & MIL-Status',
        timeout: config.commandTimeout,
        validator: (response) => response.contains('41 01') ||
            response.contains('4101'),
        parser: (response) => _parseMilStatus(response),
      );
      steps.add(readinessStep);
      await Future<void>.delayed(config.interCommandDelay);

      onProgress?.call('DTCs (Mode 03)...');
      final dtcStep = await _runStep(
        name: 'Mode03',
        command: '03',
        description: 'Fehlercodes auslesen',
        timeout: config.commandTimeout,
        validator: (response) => response.contains('43'),
        parser: (response) => _parseDtcCount(response),
      );
      steps.add(dtcStep);
      await Future<void>.delayed(config.interCommandDelay);

      onProgress?.call('VIN (0902)...');
      final vinStep = await _runStep(
        name: '0902',
        command: '0902',
        description: 'Fahrzeug-Identifikationsnr. (Multi-Frame)',
        timeout: Duration(
          milliseconds: config.commandTimeout.inMilliseconds * 2,
        ),
        validator: (response) => response.contains('49 02') ||
            response.contains('4902'),
        parser: (response) => _parseVin(response),
      );
      steps.add(vinStep);

      final duration = DateTime.now().difference(startTime);
      final allSuccess = steps.every((s) => s.success);

      return DiagnosticRun(
        runNumber: runNumber,
        config: config,
        startedAt: startTime,
        duration: duration,
        success: allSuccess,
        steps: steps,
      );
    } catch (e) {
      return DiagnosticRun(
        runNumber: runNumber,
        config: config,
        startedAt: startTime,
        duration: DateTime.now().difference(startTime),
        success: false,
        steps: steps,
        errorMessage: e.toString(),
      );
    }
  }

  /// Einzelnen Schritt ausführen mit Timing + Error Handling.
  Future<DiagnosticStep> _runStep({
    required String name,
    required String command,
    required String description,
    required Duration timeout,
    bool Function(String response)? validator,
    String Function(String response)? parser,
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      final response = await _bleService
          .sendCommand(command)
          .timeout(timeout);
      stopwatch.stop();

      final isValid = validator?.call(response) ?? true;
      final parsed = parser?.call(response);

      return DiagnosticStep(
        name: name,
        command: command,
        description: description,
        rawResponse: response,
        parsedValue: parsed ?? (isValid ? response.trim() : null),
        success: isValid,
        duration: stopwatch.elapsed,
        error: isValid ? null : 'Validation failed',
      );
    } on TimeoutException {
      stopwatch.stop();
      return DiagnosticStep(
        name: name,
        command: command,
        description: description,
        success: false,
        duration: stopwatch.elapsed,
        error: 'Timeout (${timeout.inSeconds}s)',
      );
    } catch (e) {
      stopwatch.stop();
      return DiagnosticStep(
        name: name,
        command: command,
        description: description,
        success: false,
        duration: stopwatch.elapsed,
        error: e.toString(),
      );
    }
  }


  String _parseMilStatus(String response) {
    final parts = response.trim().split(RegExp(r'\s+'));
    if (parts.length >= 4) {
      final statusByte = int.tryParse(parts[2], radix: 16);
      if (statusByte != null) {
        final milOn = (statusByte & 0x80) != 0;
        final dtcCount = statusByte & 0x7F;
        return '${milOn ? "MIL ON" : "MIL OFF"}, $dtcCount DTCs';
      }
    }
    final clean = response.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
    if (clean.length >= 8) {
      final statusByte = int.tryParse(clean.substring(4, 6), radix: 16);
      if (statusByte != null) {
        final milOn = (statusByte & 0x80) != 0;
        final dtcCount = statusByte & 0x7F;
        return '${milOn ? "MIL ON" : "MIL OFF"}, $dtcCount DTCs';
      }
    }
    return 'Parse-Fehler';
  }

  String _parseDtcCount(String response) {
    final parts = response.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2 && parts[0] == '43') {
      final count = int.tryParse(parts[1], radix: 16) ?? 0;
      return '$count Fehlercodes';
    }
    return response.trim();
  }

  String _parseVin(String response) {
    final bytes = response
        .replaceAll(RegExp(r'[^0-9A-Fa-f\s]'), '')
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .map((s) => int.tryParse(s, radix: 16))
        .whereType<int>()
        .toList();
    final vinChars = <int>[];
    for (var i = 0; i < bytes.length; i++) {
      if (i + 2 < bytes.length && bytes[i] == 0x49 && bytes[i + 1] == 0x02) {
        i += 2;
        continue;
      }
      if (bytes[i] >= 0x20 && bytes[i] <= 0x7E) {
        vinChars.add(bytes[i]);
      }
    }
    if (vinChars.length >= 10) {
      return String.fromCharCodes(vinChars).replaceAll('\x00', '').trim();
    }
    return 'VIN nicht lesbar (${vinChars.length} Zeichen)';
  }

  String _generateSummary(
    List<DiagnosticRun> runs,
    DiagnosticConfig? bestConfig,
  ) {
    final successCount = runs.where((r) => r.success).length;
    final buf = StringBuffer();

    if (successCount == runs.length) {
      buf.writeln(
        'ERGEBNIS: Dongle voll kompatibel ($successCount/$successCount Durchläufe erfolgreich).',
      );
    } else if (successCount > 0) {
      buf.writeln(
        'ERGEBNIS: Dongle teilweise kompatibel ($successCount/${runs.length} Durchläufe erfolgreich).',
      );
      if (bestConfig != null) {
        buf.writeln('Empfehlung: Konfiguration "${bestConfig.label}" verwenden.');
      }
    } else {
      buf.writeln(
        'ERGEBNIS: Dongle nicht kompatibel (0/${runs.length} Durchläufe erfolgreich).',
      );
      buf.writeln('Bitte prüfe:');
      buf.writeln('- Ist der Dongle im OBD2-Port eingesteckt?');
      buf.writeln('- Ist die Zündung eingeschaltet?');
      buf.writeln('- Ist der Dongle ein ELM327-kompatibler BLE-Dongle?');
    }

    final failedSteps = <String, int>{};
    for (final run in runs) {
      for (final step in run.steps) {
        if (!step.success) {
          failedSteps[step.name] = (failedSteps[step.name] ?? 0) + 1;
        }
      }
    }
    if (failedSteps.isNotEmpty) {
      buf.writeln();
      buf.writeln('Problematische Befehle:');
      final sorted = failedSteps.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      for (final entry in sorted.take(3)) {
        buf.writeln(
          '- ${entry.key}: ${entry.value}x fehlgeschlagen',
        );
      }
    }

    return buf.toString();
  }

  void _log(String message) {
    if (kDebugMode) {
      debugPrint('[DongleDiag] $message');
    }
  }
}
