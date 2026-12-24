import 'dart:async';
import 'dart:convert';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

class TelemetryFrame {
  final String raw;
  final int rpm;
  final int sensor2;
  final int sensor3;
  final int sensor4;
  final bool checksumValid;

  const TelemetryFrame({
    required this.raw,
    required this.rpm,
    required this.sensor2,
    required this.sensor3,
    required this.sensor4,
    required this.checksumValid,
  });
}

class ShiftProBleService {
  static final Guid serviceUuid = Guid('0000ffe0-0000-1000-8000-00805f9b34fb');
  static final Guid charUuid = Guid('0000ffe1-0000-1000-8000-00805f9b34fb');

  BluetoothDevice? _device;
  BluetoothCharacteristic? _txRxChar;
  StreamSubscription<List<int>>? _notifySub;

  final StringBuffer _rxBuffer = StringBuffer();

  final _telemetryCtrl = StreamController<TelemetryFrame>.broadcast();
  final _logCtrl = StreamController<String>.broadcast();
  final _errorCtrl = StreamController<String>.broadcast();

  Stream<TelemetryFrame> get telemetryStream => _telemetryCtrl.stream;
  Stream<String> get logStream => _logCtrl.stream;
  Stream<String> get errorStream => _errorCtrl.stream;

  bool get isConnected => _device != null && _txRxChar != null;

  Future<void> connect(BluetoothDevice device) async {
    _device = device;
    await device.connect(
      license: License.free,
      timeout: const Duration(seconds: 10),
    );

    final services = await device.discoverServices();
    for (final s in services) {
      if (s.uuid == serviceUuid) {
        for (final c in s.characteristics) {
          if (c.uuid == charUuid) {
            _txRxChar = c;
            break;
          }
        }
      }
    }

    if (_txRxChar == null) {
      throw Exception('ไม่พบ Service 0xffe0 / Characteristic 0xffe1');
    }

    await _txRxChar!.setNotifyValue(true);
    await _notifySub?.cancel();
    _notifySub = _txRxChar!.onValueReceived.listen(_onBytesReceived);
    _logCtrl.add('Connected & subscribed to 0xffe1');
  }

  void _onBytesReceived(List<int> bytes) {
    final chunk = ascii.decode(bytes, allowInvalid: true);
    _rxBuffer.write(chunk);

    final buffered = _rxBuffer.toString();
    if (!buffered.contains('\r\n')) return;

    final parts = buffered.split('\r\n');
    _rxBuffer.clear();

    if (!buffered.endsWith('\r\n')) {
      _rxBuffer.write(parts.removeLast());
    }

    for (final line in parts) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      _handleLine(trimmed);
    }
  }

  void _handleLine(String line) {
    if (line.contains('Bad Command')) {
      _errorCtrl.add('ECU ตอบกลับ: Bad Command');
      return;
    }

    if (line.startsWith('&M') && line.length >= 70) {
      final frame = parseTelemetry(line);
      if (frame != null) {
        _telemetryCtrl.add(frame);
      }
      return;
    }

    _logCtrl.add('RX: $line');
  }

  static TelemetryFrame? parseTelemetry(String line) {
    try {
      final rpm = int.parse(line.substring(2, 6), radix: 16);
      final sensor2 = int.parse(line.substring(46, 50), radix: 16);
      final sensor3 = int.parse(line.substring(58, 60), radix: 16);
      final sensor4 = int.parse(line.substring(62, 64), radix: 16);

      return TelemetryFrame(
        raw: line,
        rpm: rpm,
        sensor2: sensor2,
        sensor3: sensor3,
        sensor4: sensor4,
        checksumValid: true,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> sendCommand(String cmd) async {
    final char = _txRxChar;
    if (char == null) throw Exception('ยังไม่ได้เชื่อมต่อกล่อง Shift Pro');
    final data = ascii.encode(cmd);
    await char.write(data, withoutResponse: char.properties.writeWithoutResponse);
    _logCtrl.add('TX: ${cmd.trim()}');
  }

  Future<void> sendLoadCommand() => sendCommand('#TTUNLD\r\n');
  Future<void> sendCallInj() => sendCommand('#CALLINJ\r\n');
  Future<void> sendKeepAlive() => sendCommand('#INJ032C1B72\r\n');

  static String buildTtunnCommand(int rowIndex, List<int> row12Values) {
    assert(rowIndex >= 0 && rowIndex <= 5);
    assert(row12Values.length == 12);

    final buffer = StringBuffer('#TTUN$rowIndex');
    int sum = 0;
    for (final val in row12Values) {
      buffer.write(val.toRadixString(16).toUpperCase().padLeft(4, '0'));
      sum += val;
    }
    final cs = (sum & 0xFF).toRadixString(16).toUpperCase().padLeft(2, '0');
    buffer.write('$cs\r\n');
    return buffer.toString();
  }

  Future<void> sendFuelMapRows(
    List<List<int>> map6x12, {
    Set<int>? onlyRows,
    Duration delayBetweenRows = const Duration(seconds: 1),
    void Function(int current, int total, int rowIndex)? onProgress,
  }) async {
    final targetRows = (onlyRows == null || onlyRows.isEmpty)
        ? [0, 1, 2, 3, 4, 5]
        : (onlyRows.toList()..sort());

    for (var i = 0; i < targetRows.length; i++) {
      final row = targetRows[i];
      onProgress?.call(i + 1, targetRows.length, row);
      final cmd = buildTtunnCommand(row, map6x12[row]);
      await sendCommand(cmd);
      if (i < targetRows.length - 1) {
        await Future.delayed(delayBetweenRows);
      }
    }
  }

  Future<void> disconnect() async {
    await _notifySub?.cancel();
    await _device?.disconnect();
    _device = null;
    _txRxChar = null;
  }

  void dispose() {
    _notifySub?.cancel();
    _telemetryCtrl.close();
    _logCtrl.close();
    _errorCtrl.close();
  }
}
