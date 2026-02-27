import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:obd2/obd2.dart';
// ignore: implementation_imports
import 'package:obd2/src/core/diagnostic_standards/sae_j1979/modes/mode_03.dart';

import 'tcp_adapter_obd2.dart';

/// Test-Screen zum Verifizieren der OBD2-Kommunikation via Emulator.
///
/// ⚠️ NUR im Debug-Modus verfügbar. Wird in Release-Builds automatisch
/// durch eine leere Seite ersetzt. Umgeht SafetyGuard via TCP-Adapter.
class Obd2TestScreen extends StatelessWidget {
  const Obd2TestScreen({super.key});

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode) {
      return Scaffold(
        appBar: AppBar(title: const Text('Not available')),
        body: const Center(child: Text('Debug only')),
      );
    }
    return const _Obd2TestScreenDebug();
  }
}

class _Obd2TestScreenDebug extends StatefulWidget {
  const _Obd2TestScreenDebug();

  @override
  State<_Obd2TestScreenDebug> createState() => _Obd2TestScreenState();
}

class _Obd2TestScreenState extends State<_Obd2TestScreenDebug> {
  final SaeJ1979 _standard = SaeJ1979();
  late final TcpAdapterOBD2 _adapter;

  bool _isConnected = false;
  bool _isConnecting = false;
  String _statusText = 'Nicht verbunden';
  final List<String> _logLines = [];

  double? _rpm;
  double? _speed;
  double? _coolantTemp;
  double? _fuelLevel;
  List<String> _dtcCodes = [];

  @override
  void initState() {
    super.initState();
    _adapter = TcpAdapterOBD2(
      standard: _standard,
      host: '127.0.0.1',
      port: 35000,
    );
  }

  @override
  void dispose() {
    _adapter.disconnect();
    super.dispose();
  }

  void _log(String message) {
    setState(() {
      _logLines.insert(0, '[${DateTime.now().toIso8601String().substring(11, 19)}] $message');
      if (_logLines.length > 50) {
        _logLines.removeLast();
      }
    });
  }

  Future<void> _connect() async {
    setState(() {
      _isConnecting = true;
      _statusText = 'Verbinde mit Emulator...';
    });

    try {
      await _adapter.connect();
      setState(() {
        _isConnected = true;
        _statusText = 'Verbunden mit Emulator (TCP 127.0.0.1:35000)';
      });
      _log('Verbindung hergestellt + AT-Init abgeschlossen');
    } catch (e) {
      setState(() {
        _statusText = 'Fehler: $e';
      });
      _log('Verbindungsfehler: $e');
    } finally {
      setState(() {
        _isConnecting = false;
      });
    }
  }

  Future<void> _disconnect() async {
    await _adapter.disconnect();
    setState(() {
      _isConnected = false;
      _statusText = 'Getrennt';
      _rpm = null;
      _speed = null;
      _coolantTemp = null;
      _fuelLevel = null;
      _dtcCodes = [];
    });
    _log('Getrennt');
  }

  Future<void> _readTelemetry() async {
    if (!_isConnected) return;

    _log('Lese Telemetrie-Daten...');

    final telemetry = _standard.telemetry;

    try {
      final results = await telemetry.query(
        detailedPIDs: [
          telemetry.rpm,
          telemetry.speed,
          telemetry.coolantTemperature,
          telemetry.fuelLevel,
        ],
        adapter: _adapter,
      );

      setState(() {
        _rpm = results[telemetry.rpm] as double?;
        _speed = results[telemetry.speed] as double?;
        _coolantTemp = results[telemetry.coolantTemperature] as double?;
        _fuelLevel = results[telemetry.fuelLevel] as double?;
      });

      _log('RPM: $_rpm | Speed: $_speed | Temp: $_coolantTemp | Fuel: $_fuelLevel');
    } catch (e) {
      _log('Telemetrie-Fehler: $e');
    }
  }

  Future<void> _readDtcs() async {
    if (!_isConnected) return;

    _log('Lese DTCs (Mode 03)...');

    try {
      final codes = await SAEJ1979ReadCodesMode()
          .getDiagnosticTroubleCodes(_adapter);
      setState(() {
        _dtcCodes = codes;
      });
      _log('DTCs: ${codes.isEmpty ? "Keine" : codes.join(", ")}');
    } catch (e) {
      _log('DTC-Fehler: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('OBD2 Test-Umgebung'),
        backgroundColor: _isConnected ? Colors.green.shade700 : Colors.grey.shade700,
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            color: _isConnected ? Colors.green.shade50 : Colors.orange.shade50,
            child: Row(
              children: [
                Icon(
                  _isConnected ? Icons.link : Icons.link_off,
                  color: _isConnected ? Colors.green : Colors.orange,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(_statusText)),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!_isConnected)
                  ElevatedButton.icon(
                    onPressed: _isConnecting ? null : _connect,
                    icon: _isConnecting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.power),
                    label: const Text('Verbinden'),
                  )
                else ...[
                  ElevatedButton.icon(
                    onPressed: _readTelemetry,
                    icon: const Icon(Icons.speed),
                    label: const Text('PIDs lesen'),
                  ),
                  ElevatedButton.icon(
                    onPressed: _readDtcs,
                    icon: const Icon(Icons.warning_amber),
                    label: const Text('DTCs lesen'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _disconnect,
                    icon: const Icon(Icons.power_off),
                    label: const Text('Trennen'),
                  ),
                ],
              ],
            ),
          ),

          if (_isConnected) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Live-Daten',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  _buildPidRow('RPM', _rpm?.toStringAsFixed(0), 'U/min'),
                  _buildPidRow('Geschwindigkeit', _speed?.toStringAsFixed(0), 'km/h'),
                  _buildPidRow('Kühlmittel', _coolantTemp?.toStringAsFixed(1), '°C'),
                  _buildPidRow('Tankfüllung', _fuelLevel?.toStringAsFixed(1), '%'),
                  if (_dtcCodes.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Fehlercodes: ${_dtcCodes.join(", ")}',
                      style: const TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],

          const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Text(
                  'Log',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() => _logLines.clear()),
                  child: const Text('Löschen'),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _logLines.length,
              itemBuilder: (context, index) => Text(
                _logLines[index],
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPidRow(String label, String? value, String unit) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
          ),
          Text(
            value ?? '—',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: value != null ? Colors.black : Colors.grey,
            ),
          ),
          const SizedBox(width: 4),
          Text(unit, style: const TextStyle(color: Colors.grey)),
        ],
      ),
    );
  }
}
