import 'package:flutter/material.dart';

class CellChange {
  final int row;
  final int col;
  final int oldVal;
  final int newVal;

  const CellChange({
    required this.row,
    required this.col,
    required this.oldVal,
    required this.newVal,
  });

  double get diffPct => oldVal == 0 ? 0 : ((newVal - oldVal) / oldVal) * 100;
}

List<CellChange> computeMapDiff(
  List<List<int>> originalMap,
  List<List<int>> currentMap,
) {
  final changes = <CellChange>[];
  for (var r = 0; r < 6; r++) {
    for (var c = 0; c < 12; c++) {
      if (originalMap[r][c] != currentMap[r][c]) {
        changes.add(CellChange(
          row: r,
          col: c,
          oldVal: originalMap[r][c],
          newVal: currentMap[r][c],
        ));
      }
    }
  }
  return changes;
}

Future<int?> showCellEditorDialog({
  required BuildContext context,
  required String dutyLabel,
  required String rpmLabel,
  required int initialVal,
}) {
  int val = initialVal;
  return showDialog<int>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          void adjust(int delta) {
            setModalState(() => val = (val + delta).clamp(0, 999));
          }

          return AlertDialog(
            backgroundColor: const Color(0xFF15181E),
            title: Text(
              'Edit Cell • D $dutyLabel / $rpmLabel',
              style: const TextStyle(color: Colors.white, fontSize: 16),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  (val / 10).toStringAsFixed(1),
                  style: const TextStyle(
                    color: Colors.amberAccent,
                    fontSize: 36,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    _stepBtn('-0.5', () => adjust(-5)),
                    _stepBtn('-0.1', () => adjust(-1)),
                    _stepBtn('+0.1', () => adjust(1)),
                    _stepBtn('+0.5', () => adjust(5)),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('CANCEL', style: TextStyle(color: Colors.white54)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.amber.shade700,
                  foregroundColor: Colors.black,
                ),
                onPressed: () => Navigator.pop(ctx, val),
                child: const Text('APPLY'),
              ),
            ],
          );
        },
      );
    },
  );
}

Widget _stepBtn(String label, VoidCallback onTap) {
  return OutlinedButton(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      side: const BorderSide(color: Colors.white24),
    ),
    child: Text(label),
  );
}

Future<bool?> showDiffPreviewDialog({
  required BuildContext context,
  required List<CellChange> changes,
  required List<String> dutyLabels,
  required List<String> rpmHeaders,
}) {
  final affectedRows = changes.map((e) => e.row).toSet().toList()..sort();

  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xFF15181E),
      title: Text(
        'Confirm SEND (${changes.length} cells)',
        style: const TextStyle(color: Colors.white, fontSize: 16),
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'แถวที่จะส่ง: ${affectedRows.map((r) => '#TTUN$r').join(', ')}',
              style: const TextStyle(color: Colors.amberAccent, fontSize: 13),
            ),
            const SizedBox(height: 10),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: changes.length,
                separatorBuilder: (_, __) => const Divider(color: Colors.white12, height: 1),
                itemBuilder: (_, i) {
                  final ch = changes[i];
                  final sign = ch.newVal > ch.oldVal ? '+' : '';
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'D ${dutyLabels[ch.row]} / ${rpmHeaders[ch.col]}',
                          style: const TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                        Text(
                          '${(ch.oldVal / 10).toStringAsFixed(1)} → ${(ch.newVal / 10).toStringAsFixed(1)} ($sign${ch.diffPct.toStringAsFixed(1)}%)',
                          style: TextStyle(
                            color: ch.newVal > ch.oldVal
                                ? Colors.greenAccent
                                : Colors.orangeAccent,
                            fontSize: 12,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('CANCEL', style: TextStyle(color: Colors.white54)),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.amber.shade700,
            foregroundColor: Colors.black,
          ),
          onPressed: () => Navigator.pop(ctx, true),
          icon: const Icon(Icons.upload, size: 16),
          label: const Text('SEND TO ECU'),
        ),
      ],
    ),
  );
}
