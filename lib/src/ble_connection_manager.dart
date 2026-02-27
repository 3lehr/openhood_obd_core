import 'dart:async';

import 'package:flutter/foundation.dart';

import 'ble_obd2_service.dart';
import 'obd2_service.dart';

/// BLE-spezifische Fehlertypen für strukturiertes Error Handling.
///
/// Phase 6, W16: Graceful BLE Errors (ROADMAP).
sealed class BleError {
  /// Menschenlesbare Fehlerbeschreibung.
  String get message;

  /// l10n-Key für lokalisierte Fehlermeldung.
  String get l10nKey;

  const BleError();
}

/// BLE-Adapter ist ausgeschaltet.
class BleAdapterOffError extends BleError {
  @override
  String get message => 'Bluetooth ist ausgeschaltet';

  @override
  String get l10nKey => 'bleErrorBluetoothOff';

  const BleAdapterOffError();
}

/// Dongle nicht in Reichweite oder nicht gefunden.
class BleDeviceNotFoundError extends BleError {
  @override
  String get message => 'Dongle nicht gefunden';

  @override
  String get l10nKey => 'bleErrorDeviceNotFound';

  const BleDeviceNotFoundError();
}

/// Verbindungs-Timeout.
class BleConnectionTimeoutError extends BleError {
  final Duration timeout;

  @override
  String get message => 'Verbindungs-Timeout nach ${timeout.inSeconds}s';

  @override
  String get l10nKey => 'bleErrorConnectionTimeout';

  const BleConnectionTimeoutError(this.timeout);
}

/// Verbindung unerwartet verloren.
class BleConnectionLostError extends BleError {
  @override
  String get message => 'Verbindung zum Dongle verloren';

  @override
  String get l10nKey => 'bleErrorConnectionLost';

  const BleConnectionLostError();
}

/// OBD2-Characteristics nicht gefunden (kein ELM327-Dongle?).
class BleCharacteristicsNotFoundError extends BleError {
  @override
  String get message =>
      'OBD2-Schnittstelle nicht gefunden — ist das ein ELM327-Dongle?';

  @override
  String get l10nKey => 'bleErrorCharacteristicsNotFound';

  const BleCharacteristicsNotFoundError();
}

/// Command-Timeout (einzelner Befehl).
class BleCommandTimeoutError extends BleError {
  final String command;

  @override
  String get message => 'Befehl-Timeout: $command';

  @override
  String get l10nKey => 'bleErrorCommandTimeout';

  const BleCommandTimeoutError(this.command);
}

/// Allgemeiner BLE-Fehler.
class BleGenericError extends BleError {
  final String details;

  @override
  String get message => details;

  @override
  String get l10nKey => 'bleErrorGeneric';

  const BleGenericError(this.details);
}

/// Status des BLE Connection Managers.
enum BleManagerState {
  /// Nicht verbunden, kein Auto-Reconnect aktiv.
  idle,

  /// Scan nach Dongles läuft.
  scanning,

  /// Verbindung wird aufgebaut.
  connecting,

  /// Verbunden und bereit.
  connected,

  /// Reconnect läuft (nach Verbindungsverlust).
  reconnecting,

  /// Fehler — manuelles Eingreifen nötig.
  error,
}

/// Detaillierter Status des Connection Managers.
class BleConnectionStatus {
  /// Aktueller Zustand.
  final BleManagerState state;

  /// Verbundenes Gerät (oder letztes verbundenes Gerät bei Reconnect).
  final String? deviceId;

  /// Letzter Fehler (null wenn kein Fehler).
  final BleError? error;

  /// Dongle-Info (nach erfolgreichem Connect).
  final DongleInfo? dongleInfo;

  /// Reconnect-Versuch Nummer (0 wenn kein Reconnect).
  final int reconnectAttempt;

  const BleConnectionStatus({
    required this.state,
    this.deviceId,
    this.error,
    this.dongleInfo,
    this.reconnectAttempt = 0,
  });

  /// Initialer Status.
  static const idle = BleConnectionStatus(state: BleManagerState.idle);

  /// Ob gerade aktiv kommuniziert werden kann.
  bool get isReady => state == BleManagerState.connected;

  /// Ob ein Fehler vorliegt der manuelles Eingreifen erfordert.
  bool get hasError => state == BleManagerState.error;

  /// Ob gerade eine automatische Wiederherstellung läuft.
  bool get isReconnecting => state == BleManagerState.reconnecting;

  BleConnectionStatus copyWith({
    BleManagerState? state,
    String? deviceId,
    BleError? error,
    DongleInfo? dongleInfo,
    int? reconnectAttempt,
  }) {
    return BleConnectionStatus(
      state: state ?? this.state,
      deviceId: deviceId ?? this.deviceId,
      error: error,
      dongleInfo: dongleInfo ?? this.dongleInfo,
      reconnectAttempt: reconnectAttempt ?? this.reconnectAttempt,
    );
  }
}

/// Konfiguration für Auto-Reconnect.
class ReconnectConfig {
  /// Maximale Reconnect-Versuche.
  final int maxAttempts;

  /// Initiale Wartezeit zwischen Versuchen.
  final Duration initialDelay;

  /// Maximale Wartezeit (exponentielles Backoff).
  final Duration maxDelay;

  /// Backoff-Faktor (Verzögerung × Faktor pro Versuch).
  final double backoffFactor;

  const ReconnectConfig({
    this.maxAttempts = 5,
    this.initialDelay = const Duration(seconds: 2),
    this.maxDelay = const Duration(seconds: 30),
    this.backoffFactor = 2.0,
  });

  /// Berechne Delay für n-ten Reconnect-Versuch (exponentielles Backoff).
  Duration delayForAttempt(int attempt) {
    var delay = initialDelay;
    for (var i = 0; i < attempt; i++) {
      delay = Duration(
        milliseconds: (delay.inMilliseconds * backoffFactor).round(),
      );
      if (delay > maxDelay) return maxDelay;
    }
    return delay;
  }
}

/// BLE Connection Manager mit Auto-Reconnect.
///
/// Verwaltet den BLE-Verbindungslebenszyklus:
/// - Verbinden/Trennen
/// - Automatisches Reconnect bei Verbindungsverlust
/// - Exponentielles Backoff bei wiederholtem Fehlschlag
/// - Strukturierte Fehlertypen für UI-Feedback
///
/// Phase 6, W16: Error-Handling + Retry-Logik (ROADMAP).
class BleConnectionManager {
  final BleObd2Service _bleService;
  final ReconnectConfig reconnectConfig;

  /// Letztes verbundenes Gerät für Auto-Reconnect.
  String? _lastDeviceId;

  /// Timer für Reconnect-Delay.
  Timer? _reconnectTimer;

  /// Ob Auto-Reconnect aktiv ist.
  bool _autoReconnectEnabled = true;

  /// Status-Stream.
  final StreamController<BleConnectionStatus> _statusController =
      StreamController<BleConnectionStatus>.broadcast();

  /// Aktueller Status.
  BleConnectionStatus _status = BleConnectionStatus.idle;

  /// Subscription für den BLE-Connection-State des Services.
  StreamSubscription<Obd2ConnectionState>? _connectionSubscription;

  BleConnectionManager(
    this._bleService, {
    this.reconnectConfig = const ReconnectConfig(),
  }) {
    _connectionSubscription =
        _bleService.connectionStateStream.listen(_onServiceStateChange);
  }

  /// Aktueller Status (synchron).
  BleConnectionStatus get status => _status;

  /// Status-Stream.
  Stream<BleConnectionStatus> get statusStream => _statusController.stream;

  /// Ob aktuell verbunden und bereit.
  bool get isConnected => _status.isReady;

  /// Zugriff auf den unterliegenden BLE-Service.
  BleObd2Service get bleService => _bleService;


  /// Verbinde mit einem BLE-Dongle.
  ///
  /// Startet Auto-Reconnect bei Verbindungsverlust.
  Future<void> connect(String deviceId) async {
    _cancelReconnect();
    _lastDeviceId = deviceId;
    _autoReconnectEnabled = true;

    _updateStatus(BleConnectionStatus(
      state: BleManagerState.connecting,
      deviceId: deviceId,
    ));

    try {
      await _bleService.connect(deviceId);
      _updateStatus(BleConnectionStatus(
        state: BleManagerState.connected,
        deviceId: deviceId,
        dongleInfo: _bleService.dongleInfo,
      ));
    } on Obd2ConnectionException catch (e) {
      final bleError = _classifyError(e);
      _updateStatus(BleConnectionStatus(
        state: BleManagerState.error,
        deviceId: deviceId,
        error: bleError,
      ));
    } on TimeoutException {
      _updateStatus(BleConnectionStatus(
        state: BleManagerState.error,
        deviceId: deviceId,
        error: BleConnectionTimeoutError(_bleService.config.connectTimeout),
      ));
    } catch (e) {
      _updateStatus(BleConnectionStatus(
        state: BleManagerState.error,
        deviceId: deviceId,
        error: BleGenericError(e.toString()),
      ));
    }
  }

  /// Trenne die Verbindung.
  ///
  /// Deaktiviert Auto-Reconnect (bewusste Trennung).
  Future<void> disconnect() async {
    _autoReconnectEnabled = false;
    _cancelReconnect();
    await _bleService.disconnect();
    _updateStatus(BleConnectionStatus.idle);
  }

  /// Manuellen Reconnect-Versuch starten.
  ///
  /// Nützlich wenn Auto-Reconnect fehlgeschlagen ist
  /// und der User es nochmal versuchen möchte.
  Future<void> retryConnect() async {
    final deviceId = _lastDeviceId;
    if (deviceId == null) return;
    await connect(deviceId);
  }

  /// Auto-Reconnect temporär deaktivieren (z.B. wenn User in Settings).
  void disableAutoReconnect() {
    _autoReconnectEnabled = false;
    _cancelReconnect();
  }

  /// Auto-Reconnect reaktivieren.
  void enableAutoReconnect() {
    _autoReconnectEnabled = true;
  }

  /// Aufräumen — IMMER aufrufen wenn Manager nicht mehr benötigt wird.
  Future<void> dispose() async {
    _cancelReconnect();
    await _connectionSubscription?.cancel();
    _connectionSubscription = null;
    await _statusController.close();
  }


  void _onServiceStateChange(Obd2ConnectionState state) {
    if (state == Obd2ConnectionState.disconnected &&
        _status.state == BleManagerState.connected) {
      _log('Unerwarteter Disconnect erkannt');
      if (_autoReconnectEnabled && _lastDeviceId != null) {
        _startReconnect();
      } else {
        _updateStatus(_status.copyWith(
          state: BleManagerState.error,
          error: const BleConnectionLostError(),
        ));
      }
    }
  }

  void _startReconnect() {
    _log('Auto-Reconnect gestartet');
    _reconnectAttempt(0);
  }

  void _reconnectAttempt(int attempt) {
    if (attempt >= reconnectConfig.maxAttempts) {
      _log('Auto-Reconnect fehlgeschlagen nach '
          '${reconnectConfig.maxAttempts} Versuchen');
      _updateStatus(_status.copyWith(
        state: BleManagerState.error,
        error: const BleConnectionLostError(),
        reconnectAttempt: attempt,
      ));
      return;
    }

    _updateStatus(_status.copyWith(
      state: BleManagerState.reconnecting,
      reconnectAttempt: attempt + 1,
    ));

    final delay = reconnectConfig.delayForAttempt(attempt);
    _log('Reconnect-Versuch ${attempt + 1}/${reconnectConfig.maxAttempts} '
        'in ${delay.inMilliseconds}ms');

    _reconnectTimer = Timer(delay, () async {
      if (!_autoReconnectEnabled || _lastDeviceId == null) return;

      try {
        await _bleService.connect(_lastDeviceId!);
        _log('Reconnect erfolgreich');
        _updateStatus(BleConnectionStatus(
          state: BleManagerState.connected,
          deviceId: _lastDeviceId,
          dongleInfo: _bleService.dongleInfo,
        ));
      } catch (e) {
        _log('Reconnect-Versuch ${attempt + 1} fehlgeschlagen: $e');
        _reconnectAttempt(attempt + 1);
      }
    });
  }

  void _cancelReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }


  BleError _classifyError(Obd2ConnectionException e) {
    final msg = e.message.toLowerCase();
    if (msg.contains('timeout') || msg.contains('zeit')) {
      return BleConnectionTimeoutError(_bleService.config.connectTimeout);
    }
    if (msg.contains('characteristics') || msg.contains('elm327')) {
      return const BleCharacteristicsNotFoundError();
    }
    if (msg.contains('getrennt') || msg.contains('disconnect')) {
      return const BleConnectionLostError();
    }
    return BleGenericError(e.message);
  }

  void _updateStatus(BleConnectionStatus newStatus) {
    _status = newStatus;
    _statusController.add(newStatus);
  }

  void _log(String message) {
    if (kDebugMode) {
      debugPrint('[BleConnMgr] $message');
    }
  }
}
