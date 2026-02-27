import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

// ignore: implementation_imports
import 'package:obd2/src/core/adapter_obd2.dart';

/// TCP-basierter OBD2-Adapter für den ELM327-Emulator.
///
/// Verbindet sich via TCP/IP statt BLE — identisches AT-Protokoll.
/// NUR für Entwicklung/Tests, NICHT für Produktion.
class TcpAdapterOBD2 extends AdapterOBD2 {
  final String host;
  final int port;

  Socket? _socket;
  final StreamController<List<int>> _incomingDataController =
      StreamController<List<int>>.broadcast();

  TcpAdapterOBD2({
    required super.standard,
    this.host = '127.0.0.1',
    this.port = 35000,
  });

  @override
  bool get isConnected => _socket != null;

  @override
  Stream<List<int>> get incomingData => _incomingDataController.stream;

  /// Verbinde zum ELM327-Emulator via TCP.
  Future<void> connect() async {
    _socket = await Socket.connect(host, port);

    _socket!.listen(
      (List<int> data) {
        if (!_incomingDataController.isClosed) {
          _incomingDataController.add(data);
        }
      },
      onError: (Object error) {
        developer.log('Socket error: $error', name: 'TcpAdapter');
        disconnect();
      },
      onDone: () {
        developer.log('Socket closed by server', name: 'TcpAdapter');
        disconnect();
      },
    );

    await initializeAdapter();
  }

  @override
  Future<void> write(List<int> data) async {
    if (_socket == null) {
      throw StateError('TCP adapter is not connected.');
    }
    _socket!.add(data);
  }

  @override
  Future<void> disconnect() async {
    await _socket?.close();
    _socket = null;
  }
}
