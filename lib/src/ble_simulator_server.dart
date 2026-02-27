import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:ble_peripheral/ble_peripheral.dart';
import 'package:flutter/foundation.dart';

import 'elm327_handler.dart';
import 'vehicle_profile.dart';

/// BLE GATT Server that advertises as an ELM327 OBD2 dongle.
///
/// Turns a phone into a virtual BLE OBD2 dongle so that another phone
/// running the normal OpenHood app can connect and run a full end-to-end
/// test without a real car or dongle.
///
/// Architecture mirrors `tools/rpi-ble-simulator/ble_server_bless.py`:
/// - Service UUID: FFF0
/// - Write Characteristic: FFF1 (App → Dongle: AT/OBD commands)
/// - Notify Characteristic: FFF2 (Dongle → App: responses)
class BleSimulatorServer {
  static const String _serviceUuid = '0000fff0-0000-1000-8000-00805f9b34fb';
  static const String _writeCharUuid =
      '0000fff1-0000-1000-8000-00805f9b34fb';
  static const String _notifyCharUuid =
      '0000fff2-0000-1000-8000-00805f9b34fb';

  /// Device name prefix for simulator dongles.
  ///
  /// The full name is `OH-SIM-XXXX` where XXXX is a random 4-char hex suffix.
  /// This makes it distinguishable from real `OBDII` dongles in BLE scans
  /// and in beta feedback reports.
  static String generateSimulatorName() {
    final suffix = Random().nextInt(0xFFFF).toRadixString(16).padLeft(4, '0').toUpperCase();
    return 'OH-SIM-$suffix';
  }

  final Elm327Handler _handler;
  final String deviceName;

  bool _isAdvertising = false;
  bool _isInitialized = false;
  String? _subscribedDeviceId;

  final _stateController =
      StreamController<BleSimulatorState>.broadcast();
  final _logController =
      StreamController<Elm327LogEntry>.broadcast();

  BleSimulatorServer({
    required VehicleProfile profile,
    String? deviceName,
    String? cloneVersion,
  }) : _handler = Elm327Handler(
          profile: profile,
          cloneVersion: cloneVersion,
        ),
       deviceName = deviceName ?? generateSimulatorName();

  /// Current server state stream.
  Stream<BleSimulatorState> get stateStream => _stateController.stream;

  /// Live command log stream (for UI).
  Stream<Elm327LogEntry> get logStream => _logController.stream;

  /// Whether the server is currently advertising.
  bool get isAdvertising => _isAdvertising;

  /// The ELM327 handler (exposed for UI controls).
  Elm327Handler get handler => _handler;

  /// The active vehicle profile.
  VehicleProfile get profile => _handler.profile;

  /// Initialize the BLE peripheral and add GATT services.
  Future<void> initialize() async {
    if (_isInitialized) return;

    try {
      _stateController.add(BleSimulatorState.initializing);

      await BlePeripheral.initialize();

      BlePeripheral.setWriteRequestCallback(_onWriteRequest);
      BlePeripheral.setCharacteristicSubscriptionChangeCallback(
        _onSubscriptionChange,
      );
      BlePeripheral.setConnectionStateChangeCallback(
        _onConnectionStateChange,
      );
      BlePeripheral.setAdvertisingStatusUpdateCallback(
        _onAdvertisingStatusUpdate,
      );

      await BlePeripheral.addService(
        BleService(
          uuid: _serviceUuid,
          primary: true,
          characteristics: [
            BleCharacteristic(
              uuid: _writeCharUuid,
              properties: [
                CharacteristicProperties.write.index,
                CharacteristicProperties.writeWithoutResponse.index,
              ],
              value: null,
              permissions: [
                AttributePermissions.writeable.index,
              ],
            ),
            BleCharacteristic(
              uuid: _notifyCharUuid,
              properties: [
                CharacteristicProperties.notify.index,
                CharacteristicProperties.read.index,
              ],
              value: null,
              permissions: [
                AttributePermissions.readable.index,
              ],
            ),
          ],
        ),
      );

      _isInitialized = true;
      _stateController.add(BleSimulatorState.ready);
      debugPrint('[BleSimulatorServer] Initialized with service FFF0');
    } catch (e) {
      debugPrint('[BleSimulatorServer] Init error: $e');
      _stateController.add(BleSimulatorState.error);
      rethrow;
    }
  }

  /// Start advertising as an ELM327 BLE dongle.
  Future<void> startAdvertising() async {
    if (!_isInitialized) await initialize();

    try {
      await BlePeripheral.startAdvertising(
        services: [_serviceUuid],
        localName: deviceName,
      );
      _logController.add(
        Elm327LogEntry.system('▶ Advertising as "$deviceName"'),
      );
      debugPrint(
        '[BleSimulatorServer] Advertising as "$deviceName"',
      );
    } catch (e) {
      debugPrint('[BleSimulatorServer] Advertising error: $e');
      _stateController.add(BleSimulatorState.error);
      rethrow;
    }
  }

  /// Stop advertising and disconnect clients.
  Future<void> stopAdvertising() async {
    try {
      await BlePeripheral.stopAdvertising();
      _isAdvertising = false;
      _subscribedDeviceId = null;
      _logController.add(Elm327LogEntry.system('⏹ Server gestoppt'));
      _stateController.add(BleSimulatorState.ready);
      debugPrint('[BleSimulatorServer] Stopped advertising');
    } catch (e) {
      debugPrint('[BleSimulatorServer] Stop error: $e');
    }
  }

  /// Clean up resources.
  Future<void> dispose() async {
    await stopAdvertising();
    try {
      await BlePeripheral.clearServices();
    } catch (_) {}
    _isInitialized = false;
    _stateController.add(BleSimulatorState.disposed);
    await _stateController.close();
    await _logController.close();
  }


  /// Called when the client writes to FFF1 (command received).
  WriteRequestResult? _onWriteRequest(
    String deviceId,
    String characteristicId,
    int offset,
    Uint8List? value,
  ) {
    if (value == null || value.isEmpty) return null;

    final command = utf8.decode(value, allowMalformed: true);
    debugPrint('[BleSimulatorServer] RX: $command');

    final response = _handler.processCommand(command);

    final delay = _handler.delayMs;
    if (delay > 0) {
      Future.delayed(Duration(milliseconds: delay), () {
        _sendResponse(response);
      });
    } else {
      _sendResponse(response);
    }

    if (_handler.commandLog.isNotEmpty) {
      _logController.add(_handler.commandLog.last);
    }

    return WriteRequestResult(status: 0);
  }

  /// Send response via notify characteristic.
  void _sendResponse(String response) {
    final bytes = Uint8List.fromList(utf8.encode(response));

    try {
      BlePeripheral.updateCharacteristic(
        characteristicId: _notifyCharUuid,
        value: bytes,
        deviceId: _subscribedDeviceId,
      );
      debugPrint(
        '[BleSimulatorServer] TX: ${response.replaceAll('\r\n', '↵').replaceAll('\r', '↵')}',
      );
    } catch (e) {
      debugPrint('[BleSimulatorServer] Send error: $e');
    }
  }

  /// Called when a client subscribes/unsubscribes from FFF2 notifications.
  void _onSubscriptionChange(
    String deviceId,
    String characteristicId,
    bool isSubscribed,
    String? name,
  ) {
    debugPrint(
      '[BleSimulatorServer] Device $deviceId '
      '${isSubscribed ? "subscribed to" : "unsubscribed from"} '
      '$characteristicId',
    );

    if (isSubscribed) {
      _subscribedDeviceId = deviceId;
      _logController.add(
        Elm327LogEntry.system('🔗 Client verbunden: ${name ?? deviceId}'),
      );
      _stateController.add(BleSimulatorState.clientConnected);
    } else {
      _logController.add(
        Elm327LogEntry.system('🔌 Client getrennt: ${name ?? deviceId}'),
      );
      _subscribedDeviceId = null;
      _stateController.add(BleSimulatorState.advertising);
    }
  }

  /// Called when a client connects/disconnects (Android only).
  void _onConnectionStateChange(String deviceId, bool connected) {
    debugPrint(
      '[BleSimulatorServer] Device $deviceId '
      '${connected ? "connected" : "disconnected"}',
    );

    if (!connected) {
      _logController.add(
        Elm327LogEntry.system('⚡ Verbindung getrennt: $deviceId'),
      );
      _subscribedDeviceId = null;
      if (_isAdvertising) {
        _stateController.add(BleSimulatorState.advertising);
      }
    }
  }

  /// Called when advertising starts/stops.
  void _onAdvertisingStatusUpdate(bool advertising, String? error) {
    _isAdvertising = advertising;
    if (error != null) {
      debugPrint('[BleSimulatorServer] Advertising error: $error');
      _stateController.add(BleSimulatorState.error);
    } else if (advertising) {
      _stateController.add(BleSimulatorState.advertising);
    } else {
      _stateController.add(BleSimulatorState.ready);
    }
  }
}

/// Server lifecycle states.
enum BleSimulatorState {
  /// Initializing BLE peripheral.
  initializing,

  /// Ready to advertise (services added).
  ready,

  /// Actively advertising as BLE device.
  advertising,

  /// A client (the other phone) has connected and subscribed.
  clientConnected,

  /// An error occurred.
  error,

  /// Server disposed.
  disposed,
}
