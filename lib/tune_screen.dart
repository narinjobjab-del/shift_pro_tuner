import 'dart:async';
import 'package:flutter/material.dart';
import 'ble_service.dart';
import 'tune_dialogs.dart';

enum TuneMode { eco, street, race, smooth }
enum FuelType { g95, g91, e20 }

class ShiftProTuneScreen extends StatefulWidget {
  final ShiftProBleService bleService;
  final String deviceLabel;

  const ShiftProTuneScreen({
    super.key,
    required this.bleService,
    this.deviceLabel = 'Shift Pro',
  });

  @override
  State<ShiftProTuneScreen> createState() => _ShiftProTuneScreenState();
}

class _ShiftProTuneScreenState extends State<ShiftProTuneScreen> {
  TuneMode selectedMode = TuneMode.street;
  FuelType selectedFuel = FuelType.g95;
  bool isAutoTuneOn = false;
  bool isSending = false;
  String statusText = '';

  int liveRpm = 1646;
  double liveAfr = 13.4;
  int liveDutyIndex = 1;
  int liveRpmIndex = 2;

  StreamSubscription<TelemetryFrame>? _telemetrySub;
  StreamSubscription<String>? _errorSub;

  final List<String> rpmHeaders = [
    '1.2k', '1.6k', '2.0k', '2.4k', '2.8k', '3.2k',
    '3.6k', '4.0k', '4.5k', '5.0k', '5.4k', '5.7k'
  ];
  final List<String> dutyLabels = ['2%', '10%', '25%', '50%', '75%', '90%'];

  List<List<int>> fuelMap = [
    [75, 86, 96, 107, 117, 128, 138, 163, 207, 275, 315, 321],
    [74, 83, 92, 101, 110, 119, 128, 158, 204, 275, 315, 320],
    [73, 81, 88, 96, 103, 111, 118, 153, 193, 275, 285, 290],
    [72, 78, 84, 90, 95, 101, 107, 150, 163, 167, 240, 240],
    [71, 75, 80, 84, 88, 93, 97, 128, 139, 150, 220, 220],
    [71, 73, 76, 79, 81, 84, 88, 108, 139, 150, 220, 221],
  ];

  late List<List<int>> originalMap =
      fuelMap.map((r) => List<int>.from(r)).toList();

  @override
  void initState() {
    super.initState();
    _telemetrySub = widget.bleService.telemetryStream.listen((frame) {
      if (!mounted) return;
      setState(() {
        liveRpm = frame.rpm;
        liveRpmIndex = (frame.rpm ~/ 500).clamp(0, 11);
      });
    });
    _errorSub = widget.bleService.errorStream.listen((err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    });
  }

  @override
  void dispose() {
    _telemetrySub?.cancel();
    _errorSub?.cancel();
    super.dispose();
  }

  Color _getHeatmapColor(int val) {
    final t = ((val - 70) / 250).clamp(0.0, 1.0);
    return Color.lerp(const Color(0xFF1B5E20), const Color(0xFFD32F2F), t)!
        .withValues(alpha: 0.45);
  }

  double get _targetAfr {
    final stoich = selectedFuel == FuelType.e20 ? 13.5 : 14.1;
    final lambda = switch (selectedMode) {
      TuneMode.eco => 0.98,
      TuneMode.street => 0.92,
      TuneMode.race => 0.87,
      TuneMode.smooth => 0.94,
    };
    return stoich * lambda;
  }

  void _onFuelChanged(FuelType newFuel) {
    if (newFuel == selectedFuel) return;
    final factor = newFuel == FuelType.e20
        ? 1.05
        : (selectedFuel == FuelType.e20 ? (1 / 1.05) : 1.0);
    setState(() {
      selectedFuel = newFuel;
      if (factor != 1.0) {
        fuelMap = fuelMap
            .map((row) => row.map((v) => (v * factor).round().clamp(0, 999)).toList())
            .toList();
      }
    });
  }

  Future<void> _onTapCell(int row, int col) async {
    final updated = await showCellEditorDialog(
      context: context,
      dutyLabel: dutyLabels[row],
      rpmLabel: rpmHeaders[col],
      initialVal: fuelMap[row][col],
    );
    if (updated != null && mounted) {
      setState(() => fuelMap[row][col] = updated);
    }
  }

  Future<void> _onLoadPressed() async {
    try {
      await widget.bleService.sendLoadCommand();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ส่งคำสั่ง #TTUNLD แล้ว')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('LOAD ไม่สำเร็จ: $e')),
      );
    }
  }

  Future<void> _onSendPressed() async {
    if (isSending) return;
    final changes = computeMapDiff(originalMap, fuelMap);
    if (changes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ไม่มีช่องที่เปลี่ยนแปลง')),
      );
      return;
    }

    final confirmed = await showDiffPreviewDialog(
      context: context,
      changes: changes,
      dutyLabels: dutyLabels,
      rpmHeaders: rpmHeaders,
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      isSending = true;
      statusText = 'กำลังส่ง...';
    });

    try {
      final rowsToSend = changes.map((c) => c.row).toSet();
      await widget.bleService.sendFuelMapRows(
        fuelMap,
        onlyRows: rowsToSend,
        onProgress: (cur, total, row) {
          if (mounted) {
            setState(() => statusText = 'ส่ง #TTUN$row ($cur/$total)');
          }
        },
      );
      if (!mounted) return;
      setState(() {
        originalMap = fuelMap.map((r) => List<int>.from(r)).toList();
        statusText = 'ส่งสำเร็จ';
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('SEND ไม่สำเร็จ: $e')),
      );
    } finally {
      if (mounted) setState(() => isSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isConnected = widget.bleService.isConnected;
    return Scaffold(
      backgroundColor: const Color(0xFF0D0F12),
      appBar: AppBar(
        backgroundColor: const Color(0xFF15181E),
        elevation: 0,
        title: Row(
          children: [
            Icon(
              Icons.circle,
              size: 12,
              color: isConnected ? Colors.greenAccent : Colors.redAccent,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.deviceLabel,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: SegmentedButton<FuelType>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                selectedBackgroundColor: Colors.amber.shade700,
                selectedForegroundColor: Colors.black,
                foregroundColor: Colors.white70,
              ),
              segments: const [
                ButtonSegment(value: FuelType.g95, label: Text('G95')),
                ButtonSegment(value: FuelType.g91, label: Text('G91')),
                ButtonSegment(value: FuelType.e20, label: Text('E20')),
              ],
              selected: {selectedFuel},
              onSelectionChanged: (val) => _onFuelChanged(val.first),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            color: const Color(0xFF15181E),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _metricCard('RPM', '$liveRpm', Colors.cyanAccent),
                _metricCard('LIVE AFR', liveAfr.toStringAsFixed(1), Colors.amberAccent),
                _metricCard('TARGET', _targetAfr.toStringAsFixed(1), Colors.greenAccent),
                _metricCard('DUTY', dutyLabels[liveDutyIndex], Colors.white),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: TuneMode.values.map((mode) {
                final isSelected = selectedMode == mode;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isSelected
                            ? Colors.redAccent.shade700
                            : const Color(0xFF1E222B),
                        foregroundColor: isSelected ? Colors.white : Colors.white60,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: () => setState(() => selectedMode = mode),
                      child: Text(
                        mode.name.toUpperCase(),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          if (statusText.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(statusText, style: const TextStyle(color: Colors.amberAccent, fontSize: 12)),
            ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 48),
                      ...rpmHeaders.map((r) => Container(
                            width: 56,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Text(r, style: const TextStyle(color: Colors.white54, fontSize: 11)),
                          )),
                    ],
                  ),
                  ...List.generate(6, (row) {
                    return Row(
                      children: [
                        Container(
                          width: 48,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'D ${dutyLabels[row]}',
                            style: const TextStyle(
                              color: Colors.amberAccent,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        ...List.generate(12, (col) {
                          final val = fuelMap[row][col];
                          final isLiveCell = row == liveDutyIndex && col == liveRpmIndex;
                          return GestureDetector(
                            onTap: () => _onTapCell(row, col),
                            child: Container(
                              width: 54,
                              height: 44,
                              margin: const EdgeInsets.all(1),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _getHeatmapColor(val),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: isLiveCell ? Colors.amberAccent : Colors.white10,
                                  width: isLiveCell ? 2.5 : 0.5,
                                ),
                              ),
                              child: Text(
                                (val / 10).toStringAsFixed(1),
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: isLiveCell ? FontWeight.bold : FontWeight.normal,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          );
                        }),
                      ],
                    );
                  }),
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            decoration: const BoxDecoration(
              color: Color(0xFF15181E),
              border: Border(top: BorderSide(color: Colors.white12)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: isSending ? null : _onLoadPressed,
                    icon: const Icon(Icons.download, size: 18),
                    label: const Text('LOAD'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white24),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    onPressed: () => setState(() => isAutoTuneOn = !isAutoTuneOn),
                    icon: Icon(isAutoTuneOn ? Icons.bolt : Icons.auto_fix_high, size: 18),
                    label: Text(isAutoTuneOn ? 'AUTO-TUNE: ON' : 'AUTO-TUNE'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isAutoTuneOn ? Colors.green.shade700 : Colors.blueGrey.shade800,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: isSending ? null : _onSendPressed,
                    icon: const Icon(Icons.upload, size: 18),
                    label: const Text('SEND'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.amber.shade700,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricCard(String title, String value, Color valueColor) {
    return Column(
      children: [
        Text(title, style: const TextStyle(color: Colors.white54, fontSize: 10, letterSpacing: 1)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: valueColor,
            fontSize: 20,
            fontWeight: FontWeight.bold,
            fontFamily: 'monospace',
          ),
        ),
      ],
    );
  }
}
