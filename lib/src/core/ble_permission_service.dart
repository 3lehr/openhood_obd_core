import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

/// Ergebnis der BLE-Permission-Prüfung.
enum BlePermissionStatus {
  /// Alle Berechtigungen erteilt.
  granted,

  /// Bluetooth ist ausgeschaltet.
  bluetoothOff,

  /// Standort-Berechtigung fehlt (Android < 12).
  locationDenied,

  /// BLE-Scan/Connect-Berechtigung fehlt (Android 12+).
  bluetoothDenied,

  /// Berechtigung dauerhaft abgelehnt (→ App-Einstellungen).
  permanentlyDenied,

  /// BLE wird auf diesem Gerät nicht unterstützt.
  notSupported,
}

/// BLE-Berechtigungsmanagement für Android 12+ und iOS.
///
/// Android 12+ (API 31+): BLUETOOTH_SCAN + BLUETOOTH_CONNECT
/// Android < 12: ACCESS_FINE_LOCATION
/// iOS: Bluetooth-Berechtigung (automatisch beim ersten Scan)
///
/// Phase 6: BLE-Permissions (ROADMAP W15).
class BlePermissionService {
  /// Prüfe ob BLE verfügbar und alle Berechtigungen erteilt sind.
  ///
  /// Reihenfolge: Support → Permissions → Adapter-State.
  /// So wird korrekt zwischen "Permission fehlt" und "BT aus"
  /// unterschieden (auch wenn BT gerade aus ist).
  Future<BlePermissionStatus> checkPermissions() async {
    if (await FlutterBluePlus.isSupported == false) {
      return BlePermissionStatus.notSupported;
    }

    if (Platform.isAndroid) {
      final permStatus = await _checkAndroidPermissions();
      if (permStatus != BlePermissionStatus.granted) {
        return permStatus;
      }
    } else if (Platform.isIOS) {
      final permStatus = await _checkIosPermissions();
      if (permStatus != BlePermissionStatus.granted) {
        return permStatus;
      }
    }

    final adapterState = await FlutterBluePlus.adapterState
        .where((s) => s != BluetoothAdapterState.unknown)
        .first
        .timeout(
          const Duration(seconds: 3),
          onTimeout: () => FlutterBluePlus.adapterStateNow,
        );
    if (adapterState != BluetoothAdapterState.on) {
      return BlePermissionStatus.bluetoothOff;
    }

    return BlePermissionStatus.granted;
  }

  /// Fordere BLE-Berechtigungen an.
  ///
  /// Gibt den resultierenden Status zurück.
  /// Permissions werden VOR dem Bluetooth-Einschalten angefordert,
  /// da turnOn() auf Android 12+ BLUETOOTH_CONNECT voraussetzt.
  Future<BlePermissionStatus> requestPermissions() async {
    if (await FlutterBluePlus.isSupported == false) {
      return BlePermissionStatus.notSupported;
    }

    if (Platform.isAndroid) {
      final permResult = await _requestAndroidPermissions();
      if (permResult != BlePermissionStatus.granted) {
        return permResult;
      }
    } else if (Platform.isIOS) {
      final permResult = await _requestIosPermissions();
      if (permResult != BlePermissionStatus.granted) {
        return permResult;
      }
    }

    final adapterState = await FlutterBluePlus.adapterState
        .where((s) => s != BluetoothAdapterState.unknown)
        .first
        .timeout(
          const Duration(seconds: 3),
          onTimeout: () => FlutterBluePlus.adapterStateNow,
        );
    if (adapterState != BluetoothAdapterState.on) {
      if (Platform.isAndroid) {
        await FlutterBluePlus.turnOn();
        final newState = await FlutterBluePlus.adapterState
            .where((s) => s == BluetoothAdapterState.on)
            .first
            .timeout(
              const Duration(seconds: 5),
              onTimeout: () => FlutterBluePlus.adapterStateNow,
            );
        if (newState != BluetoothAdapterState.on) {
          return BlePermissionStatus.bluetoothOff;
        }
      } else {
        return BlePermissionStatus.bluetoothOff;
      }
    }

    return BlePermissionStatus.granted;
  }


  /// Android SDK-Version ermitteln.
  Future<int> _androidSdkVersion() async {
    final info = await DeviceInfoPlugin().androidInfo;
    return info.version.sdkInt;
  }

  Future<BlePermissionStatus> _checkAndroidPermissions() async {
    final sdkInt = await _androidSdkVersion();

    if (sdkInt >= 31) {
      final scanStatus = await Permission.bluetoothScan.status;
      final connectStatus = await Permission.bluetoothConnect.status;

      if (scanStatus.isPermanentlyDenied ||
          connectStatus.isPermanentlyDenied) {
        return BlePermissionStatus.permanentlyDenied;
      }

      if (scanStatus.isGranted && connectStatus.isGranted) {
        return BlePermissionStatus.granted;
      }

      return BlePermissionStatus.bluetoothDenied;
    }

    final locationStatus = await Permission.locationWhenInUse.status;
    if (locationStatus.isPermanentlyDenied) {
      return BlePermissionStatus.permanentlyDenied;
    }
    if (!locationStatus.isGranted) {
      return BlePermissionStatus.locationDenied;
    }
    return BlePermissionStatus.granted;
  }

  Future<BlePermissionStatus> _requestAndroidPermissions() async {
    final sdkInt = await _androidSdkVersion();

    if (sdkInt >= 31) {
      final results = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
      ].request();

      if (results.values.any((s) => s.isPermanentlyDenied)) {
        return BlePermissionStatus.permanentlyDenied;
      }

      final scanOk =
          results[Permission.bluetoothScan]?.isGranted ?? false;
      final connectOk =
          results[Permission.bluetoothConnect]?.isGranted ?? false;

      if (!scanOk || !connectOk) {
        return BlePermissionStatus.bluetoothDenied;
      }

      return BlePermissionStatus.granted;
    }

    final results = await [
      Permission.locationWhenInUse,
    ].request();

    if (results.values.any((s) => s.isPermanentlyDenied)) {
      return BlePermissionStatus.permanentlyDenied;
    }

    final locationOk =
        results[Permission.locationWhenInUse]?.isGranted ?? false;
    if (!locationOk) {
      return BlePermissionStatus.locationDenied;
    }

    return BlePermissionStatus.granted;
  }


  Future<BlePermissionStatus> _checkIosPermissions() async {
    final adapterState = await FlutterBluePlus.adapterState
        .where((s) => s != BluetoothAdapterState.unknown)
        .first
        .timeout(
          const Duration(seconds: 3),
          onTimeout: () => FlutterBluePlus.adapterStateNow,
        );

    if (adapterState == BluetoothAdapterState.unauthorized) {
      return BlePermissionStatus.permanentlyDenied;
    }

    return BlePermissionStatus.granted;
  }

  Future<BlePermissionStatus> _requestIosPermissions() async {
    final adapterState = await FlutterBluePlus.adapterState
        .where((s) => s != BluetoothAdapterState.unknown)
        .first
        .timeout(
          const Duration(seconds: 5),
          onTimeout: () => FlutterBluePlus.adapterStateNow,
        );

    if (adapterState == BluetoothAdapterState.unauthorized) {
      return BlePermissionStatus.permanentlyDenied;
    }

    return BlePermissionStatus.granted;
  }


  /// Fordere BLUETOOTH_ADVERTISE-Berechtigung an (für BLE-Server-Modus).
  ///
  /// Android 12+ (API 31+): BLUETOOTH_ADVERTISE + BLUETOOTH_CONNECT nötig.
  /// Android < 12: Nicht nötig (Legacy-Permissions reichen).
  /// iOS: Standard Bluetooth-Permission reicht.
  ///
  /// Permissions werden VOR dem Bluetooth-Einschalten angefordert,
  /// da turnOn() auf Android 12+ BLUETOOTH_CONNECT voraussetzt.
  Future<BlePermissionStatus> requestAdvertisePermission() async {
    if (await FlutterBluePlus.isSupported == false) {
      return BlePermissionStatus.notSupported;
    }

    if (Platform.isAndroid) {
      final sdkInt = await _androidSdkVersion();
      if (sdkInt >= 31) {
        final results = await [
          Permission.bluetoothAdvertise,
          Permission.bluetoothConnect,
        ].request();

        if (results.values.any((s) => s.isPermanentlyDenied)) {
          return BlePermissionStatus.permanentlyDenied;
        }

        final advertiseOk =
            results[Permission.bluetoothAdvertise]?.isGranted ?? false;
        final connectOk =
            results[Permission.bluetoothConnect]?.isGranted ?? false;

        if (!advertiseOk || !connectOk) {
          return BlePermissionStatus.bluetoothDenied;
        }
      }
    } else if (Platform.isIOS) {
      final iosStatus = await _requestIosPermissions();
      if (iosStatus != BlePermissionStatus.granted) {
        return iosStatus;
      }
    }

    final adapterState = await FlutterBluePlus.adapterState
        .where((s) => s != BluetoothAdapterState.unknown)
        .first
        .timeout(
          const Duration(seconds: 3),
          onTimeout: () => FlutterBluePlus.adapterStateNow,
        );
    if (adapterState != BluetoothAdapterState.on) {
      if (Platform.isAndroid) {
        await FlutterBluePlus.turnOn();
        final newState = await FlutterBluePlus.adapterState
            .where((s) => s == BluetoothAdapterState.on)
            .first
            .timeout(
              const Duration(seconds: 5),
              onTimeout: () => FlutterBluePlus.adapterStateNow,
            );
        if (newState != BluetoothAdapterState.on) {
          return BlePermissionStatus.bluetoothOff;
        }
      } else {
        return BlePermissionStatus.bluetoothOff;
      }
    }

    return BlePermissionStatus.granted;
  }
}
