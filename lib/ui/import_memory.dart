import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../library/gm36.dart';
import '../storage/gm36_exchange.dart';

/// Manual Library imports can convert a Deluxe 40 bank. Keep platform file-open
/// events and automatic catalog recovery on the strict GM36 decoder.
Future<Gm36Import?> chooseMemoryForImport(
  BuildContext context, {
  Future<XFile?> Function() pick = openFile,
}) async {
  final file = await pick();
  if (file == null || !context.mounted) return null;
  const limit = gm36ImportLimit;
  if (await file.length() > limit) {
    throw const FormatException('Memory exceeds 4 MiB');
  }
  final bytes = await file.readAsBytes();
  if (!context.mounted) return null;
  if (!file.name.toLowerCase().endsWith('.gm40memory')) {
    return decodeGm36Document(bytes, name: file.name);
  }
  if (bytes.isEmpty || bytes.length > limit) {
    throw const FormatException('Expected a nonempty memory up to 4 MiB');
  }
  final library = Gm36Library.fromGm40Memory(bytes);
  final approved = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Import a GrandMeister Deluxe 40 library?'),
      scrollable: true,
      content: Text(
        'Create a GM36 copy of “${library.name}” with all 128 presets. '
        'The original file and the amp stay unchanged.\n\n'
        'Power Soak positions carry over. On the GM36, 20 W becomes '
        '18 W and 40 W becomes 36 W. Speaker Off, 1 W and 5 W stay the same.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: const Text('Import copy'),
        ),
      ],
    ),
  );
  return approved == true && context.mounted
      ? (library: library, dump: null)
      : null;
}
