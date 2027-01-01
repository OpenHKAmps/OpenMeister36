import 'package:material_ui/material_ui.dart';

import '../library/gm36_comparison.dart';
import '../storage/gm36_catalog.dart';

/// Choose the second side without changing the selected library, even when
/// comparing a protected backup or two libraries with identical names.
Future<void> compareGm36Libraries(
  BuildContext context,
  Gm36Catalog catalog, {
  int? otherIndex,
}) async {
  final active = catalog.index;
  final rows = catalog.items;
  if (rows.length < 2) {
    throw StateError(
      'Add another library or read a GM36 bank to compare stored presets.',
    );
  }
  final sourceDump = catalog.dump;
  final selected =
      otherIndex ??
      await showDialog<int>(
        context: context,
        builder: (dialog) => SimpleDialog(
          title: Text('Compare “${rows[active].name}” with'),
          children: [
            for (final (i, library) in rows.indexed)
              if (i != active)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(dialog, i),
                  child: Text('${i + 1}. ${library.name}'),
                ),
          ],
        ),
      );
  if (selected == null || !context.mounted) return;
  final report = Gm36Comparison(
    before: '${active + 1}. ${rows[active].name}',
    after: '${selected + 1}. ${rows[selected].name}',
    source: rows[active],
    target: rows[selected],
    sourceDump: sourceDump,
    targetDump: catalog.dumpAt(selected),
  );
  await Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => Gm36ComparisonScreen(report: report)),
  );
}

/// The report remains a snapshot even if MIDI input continues or the route
/// closes. This screen never initiates a request or activates a library.
class Gm36ComparisonScreen extends StatefulWidget {
  const Gm36ComparisonScreen({super.key, required this.report});
  final Gm36Comparison report;

  @override
  State<Gm36ComparisonScreen> createState() => _Gm36ComparisonScreenState();
}

class _Gm36ComparisonScreenState extends State<Gm36ComparisonScreen> {
  String _filter = '';
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Widget _header(Gm36Comparison report, int matches) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${report.before} to ${report.after}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text('${report.changes.length} of 128 slots differ'),
          const SizedBox(height: 8),
          Text(
            report.includeCredits
                ? 'Stored settings, preset names and authors.'
                : 'Last captured bank and saved APP settings. Unsaved edits and APP labels are excluded.',
          ),
          Text(
            report.includeReserved
                ? 'Includes reserved bits from both original reports.'
                : 'Reserved bits require two original reports.',
          ),
          if (report.changes.isNotEmpty)
            TextField(
              controller: _search,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Name, control, #128 or 32D',
                suffixIcon: _filter.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _search.clear();
                          setState(() => _filter = '');
                        },
                      ),
              ),
              onChanged: (text) => setState(() => _filter = text),
            ),
          if (_filter.isNotEmpty && matches == 0)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('No matching slots'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final rows = report.changes
        .where((change) => change.matches(_filter))
        .toList();
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('GM36 Beta · Compare'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView.builder(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: rows.length + 1,
              itemBuilder: (_, index) {
                if (index == 0) return _header(report, rows.length);
                final row = rows[index - 1];
                return ExpansionTile(
                  key: PageStorageKey((row.slot, rows.length == 1)),
                  initiallyExpanded: rows.length == 1,
                  title: Text(
                    '${row.slot + 1} · ${row.address}   ${row.title}',
                  ),
                  children: [
                    for (final field in row.fields)
                      ListTile(
                        dense: true,
                        title: Text(field.label),
                        subtitle: Text('${field.before} to ${field.after}'),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
