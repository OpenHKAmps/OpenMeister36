import 'package:material_ui/material_ui.dart';

import '../session/gm36_workstation.dart';

String _slots(List<int> slots) {
  if (slots.isEmpty) return 'None';
  final ranges = <String>[];
  for (var i = 0; i < slots.length; i++) {
    final first = slots[i] + 1;
    while (i + 1 < slots.length && slots[i + 1] == slots[i] + 1) {
      i++;
    }
    final last = slots[i] + 1;
    ranges.add(first == last ? '$first' : '$first–$last');
  }
  return ranges.join(', ');
}

/// Read-only recovery. The user explicitly chooses a record before a fresh
/// bank query. Selecting a transfer never retries or rolls back a write.
Future<void> showTransferHistory(
  BuildContext context,
  Gm36Workstation studio,
) async {
  final generation = studio.amp.routeGeneration;
  final records = await studio.history();
  if (!context.mounted) return;
  if (studio.amp.routeGeneration != generation) {
    throw StateError('Connection changed. Open transfer history again.');
  }
  final selected = await showDialog<int>(
    context: context,
    builder: (dialog) => SimpleDialog(
      title: const Text('Transfer history'),
      children: [
        if (records.isNotEmpty)
          const ListTile(
            title: Text(
              'Select a transfer to compare it with a fresh AMP read.',
            ),
            subtitle: Text(
              'Check the connected amplifier first. Another amp can use the same MIDI port.',
            ),
          ),
        for (final warning in studio.journal.warnings)
          ListTile(title: Text(warning)),
        if (records.isEmpty)
          const ListTile(title: Text('No transfers on this route.')),
        for (final (index, record) in records.indexed)
          ListTile(
            title: Text(record.description),
            subtitle: Text(
              record.uncertainSlot == null
                  ? 'Slots ${_slots(record.plan.slots)}'
                  : 'Check slot ${record.uncertainSlot! + 1}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.pop(dialog, index),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
        ),
      ],
    ),
  );
  if (!context.mounted || selected == null) return;
  if (studio.amp.routeGeneration != generation) {
    throw StateError('Connection changed. Open transfer history again.');
  }
  final report = await studio.inspectTransfer(records[selected]);
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      scrollable: true,
      title: const Text('Recovery comparison'),
      content: Text(
        'Applied • ${_slots(report.applied)}\n'
        'Unchanged • ${_slots(report.unchanged)}\n'
        'Conflicts • ${_slots(report.conflicts)}\n\n'
        'Conflicts differ from both the backup and the intended result. '
        'Review the backup in Library before starting another transfer. '
        'Nothing is retried automatically.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
