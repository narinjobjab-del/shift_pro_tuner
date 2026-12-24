import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'ble_service.dart';
import 'tune_screen.dart';

void main() {
  runApp(const ShiftProApp());
}

class ShiftProApp extends StatelessWidget {
  const ShiftProApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: const BleScanPage(),
    );
  }
}

class BleScanPage extends StatefulWidget {
  const BleScanPage({super.key});

  @override
  State<BleScanPage> createState() => _BleScanPageState();
}

class _BleScanPageState extends State<BleScanPage> {
  final ShiftProBleService _ble = ShiftProBleService();
  List<ScanResult> _results = [];
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    _startScan();
  }

  Future<void> _startScan() async {
    setState(() {
      _results = [];
      _scanning = true;
    });

    final sub = FlutterBluePlus.scanResults.listen((list) {
      if (mounted) setState(() => _results = list);
    });

    await FlutterBluePlus.startScan(timeout: const Duration(seconds: 6));
    await Future.delayed(const Duration(seconds: 6));
    await sub.cancel();
    if (mounted) setState(() => _scanning = false);
  }

  Future<void> _connectAndOpen(BluetoothDevice device) async {
    try {
      await _ble.connect(device);
      if (!mounted) return;
      final label = device.platformName.isEmpty
          ? device.remoteId.str
          : device.platformName;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ShiftProTuneScreen(
            bleService: _ble,
            deviceLabel: label,
          ),
        ),
      );
      await _ble.disconnect();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('เชื่อมต่อไม่สำเร็จ: $e')),
      );
    }
  }

  @override
  void dispose() {
    _ble.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Connect Shift Pro'),
        actions: [
          IconButton(
            onPressed: _scanning ? null : _startScan,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView.builder(
        itemCount: _results.length,
        itemBuilder: (_, i) {
          final r = _results[i];
          final name = r.device.platformName.isEmpty
              ? '(Unknown BLE)'
              : r.device.platformName;
          return ListTile(
            title: Text(name),
            subtitle: Text(r.device.remoteId.str),
            trailing: ElevatedButton(
              onPressed: () => _connectAndOpen(r.device),
              child: const Text('Connect'),
            ),
          );
        },
      ),
    );
  }
}
