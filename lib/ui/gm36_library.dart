import 'package:material_ui/material_ui.dart';

import '../amp/gm36.dart';
import '../library/generated_title.dart';
import '../library/gm36.dart';
import '../storage/gm36_catalog.dart';
import '../storage/gm36_exchange.dart';
import 'gm36_comparison.dart';
import 'gm36_catalogue.dart';
import 'import_memory.dart';
import 'legacy_import_dialog.dart';
import 'library_view.dart';

const _bar = Color(0xff151515);
const _blue = Color(0xff238aff);
const _text = TextStyle(fontSize: 17, letterSpacing: -0.4, color: Colors.white);
const _rowHeight = 44.0;

enum _Action {
  create('New library'),
  import('Import'),
  catalogue('Preset catalogue'),
  legacy('Import earlier libraries'),
  manage('Manage presets'),
  compare('Compare with active'),
  duplicate('Duplicate'),
  rename('Rename'),
  up('Move up'),
  down('Move down'),
  delete('Delete'),
  text('Text bank (.gm36)'),
  memory('Memory (.gm36memory, experimental)'),
  preset('Active preset (.gmp)'),
  raw('Original backup (.syx)');

  const _Action(this.title);
  final String title;
}

/// App-only GM36 library. The host receives a zero-based slot when the user
/// chooses a preset. The host can also observe library changes on dismissal.
class Gm36LibraryScreen extends StatefulWidget {
  const Gm36LibraryScreen({
    super.key,
    required this.catalog,
    this.appSlot,
    this.fromAmp = false,
    this.hasPendingEdits = false,
    this.pickDocument,
    this.readFactory,
    this.onExportSelection = exportGm36Memories,
  });
  final Gm36Catalog catalog;
  final Future<List<int>> Function()? readFactory;
  final int? appSlot;
  final bool fromAmp;
  final bool hasPendingEdits;
  final Future<Gm36Import?> Function()? pickDocument;
  final Future<bool> Function(BuildContext, List<Gm36Library>)
  onExportSelection;

  @override
  State<Gm36LibraryScreen> createState() => _Gm36LibraryScreenState();
}

class _Gm36LibraryScreenState extends State<Gm36LibraryScreen> {
  Gm36Catalog get catalog => widget.catalog;
  bool _editing = false;
  bool _working = false;
  bool _selecting = false;
  final _selected = <String, Gm36Library>{};
  final _batchShare = GlobalKey();
  final _share = GlobalKey();
  late final Gm36CatalogRef _entry;

  // A rename creates a fresh record but the selected APP tone still belongs
  // to this bank. Any commit that changed its presets resets that cursor.
  bool _sameEditor(Gm36CatalogRef ref) =>
      ref.key == _entry.key && ref.toneRevision == _entry.toneRevision;

  int _slot(Gm36CatalogRef ref) => _sameEditor(ref)
      ? widget.appSlot ?? ref.library.activePresetNumber
      : ref.library.activePresetNumber;

  @override
  void initState() {
    super.initState();
    _entry = catalog.refAt(catalog.index);
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_working || _selecting) return;
    setState(() => _working = true);
    try {
      await work();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _import() async {
    final pick = widget.pickDocument;
    final result = await (pick == null
        ? chooseMemoryForImport(context)
        : pick());
    if (result == null || !mounted) return;
    final imported = await catalog.addImported(
      result.library,
      dump: result.dump,
      activate: !widget.hasPendingEdits,
    );
    if (mounted && widget.hasPendingEdits) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported “${imported.name}” without switching libraries. Your edits are still open.',
          ),
        ),
      );
    }
  }

  Future<String?> _name(String title, String initial) {
    var name = initial;
    return showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: TextFormField(
          initialValue: initial,
          autofocus: true,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Library name'),
          onChanged: (text) => name = text,
          onFieldSubmitted: (text) {
            if (text.trim().isNotEmpty) Navigator.pop(dialog, text.trim());
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if (name.trim().isNotEmpty) Navigator.pop(dialog, name.trim());
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _delete(int index, Gm36Library bank) async {
    final name = bank.name;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Delete “$name”?'),
        scrollable: true,
        content: Text(
          '“${generatedTitle(name, prefix: 'Deleted • ')}” will remain in Libraries as a read-only recovery copy. '
          'Choose Duplicate to edit it again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) await catalog.archive(index, expected: bank);
  }

  LibrarySource _source(int index, Gm36Library library) => LibrarySource(
    title: library.name,
    index: index,
    activePresetNumber: _slot(catalog.refAt(index)),
    readOnly: library.readOnly,
    names: [for (final preset in library.presets) preset.displayName],
    originalNames: [for (final preset in library.presets) preset.name],
    emptySlots: {
      for (final (slot, preset) in library.presets.indexed)
        if (preset.isEmptyPreset) slot,
    },
    authors: [for (final preset in library.presets) preset.author],
    presets: [for (final preset in library.presets) preset.values],
    nativeValues: [for (final preset in library.presets) preset.toSysex()],
  );

  Future<void> _manage(int index) async {
    final rows = catalog.items;
    final expectedRows = List.of(rows);
    final active = _source(index, rows[index]);
    final result = await Navigator.push<Object>(
      context,
      MaterialPageRoute(
        builder: (page) => LibraryView(
          title: active.title,
          activeIndex: index,
          selected: active.activePresetNumber!,
          names: active.names,
          originalNames: active.originalNames,
          emptySlots: active.emptySlots,
          authors: active.authors,
          presets: active.presets,
          nativeValues: active.nativeValues,
          parameterDefinitions: gm36ByCc,
          sources: [
            for (final (i, library) in rows.indexed)
              if (i != index) _source(i, library),
          ],
          onCommit: (save) async {
            try {
              await catalog.commit(save, rows, expectedRows: expectedRows);
              return true;
            } catch (error) {
              if (page.mounted) {
                ScaffoldMessenger.of(page)
                    .showSnackBar(SnackBar(content: Text('$error')));
              }
              return false;
            }
          },
          onSelect: (slot) => Navigator.pop(page, slot),
          onImport: () => Navigator.pop(page, _Action.import),
          onExport: () => Navigator.pop(page, _Action.memory),
          onClose: () => Navigator.pop(page),
        ),
      ),
    );
    if (!mounted) return;
    if (result is int) {
      Navigator.pop(context, result);
    } else if (result == _Action.import) {
      await _import();
    } else if (result == _Action.memory) {
      await exportGm36Memory(context, catalog.library);
    }
  }

  Future<void> _action(_Action action, Gm36CatalogRef ref) => _run(() async {
    final index = catalog.indexOfRef(ref);
    final bank = ref.library;
    switch (action) {
      case _Action.create:
      case _Action.duplicate:
      case _Action.rename:
        final name = await _name(action.title, switch (action) {
          _Action.create => 'New library',
          _Action.duplicate => generatedTitle(bank.name, suffix: ' (1)'),
          _ => bank.name,
        });
        if (name == null) return;
        if (action == _Action.rename) {
          await catalog.renameMemory(ref, name);
        } else {
          await catalog.add(
            action == _Action.create
                ? emptyGm36Library(name)
                : bank.copyWith(name: name, readOnly: false),
          );
        }
      case _Action.up:
        await catalog.reorder(index, index - 1);
      case _Action.down:
        await catalog.reorder(index, index + 1);
      case _Action.compare:
        await compareGm36Libraries(context, catalog, otherIndex: index);
      case _Action.manage:
        await _manage(index);
      case _Action.delete:
        await _delete(index, bank);
      case _Action.legacy:
        await importOlderLibraries(context, catalog);
      case _Action.import:
        await _import();
      case _Action.catalogue:
        await Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => Gm36Catalogue(
              catalog: catalog,
              readFactory: widget.readFactory,
            ),
          ),
        );
      case _Action.raw:
      case _Action.preset:
      case _Action.text:
      case _Action.memory:
        await exportGm36Memory(
          _share.currentContext ?? context,
          bank,
          text: action == _Action.text,
          singleSlot: action == _Action.preset ? _slot(ref) : null,
          dump: action == _Action.raw ? catalog.dumpAt(index) : null,
        );
    }
  });

  Widget _menu(
    IconData icon,
    String tooltip,
    int index,
    List<_Action> actions,
  ) {
    final ref = catalog.refAt(index);
    return PopupMenuButton<_Action>(
      key: icon == Icons.ios_share ? _share : null,
      tooltip: tooltip,
      icon: Icon(icon, color: _blue),
      onSelected: (action) => _action(action, ref),
      itemBuilder: (_) => [
        for (final action in actions)
          PopupMenuItem(
            value: action,
            height: _rowHeight,
            child: action == _Action.preset
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(action.title),
                      Text(
                        'Saved slot ${_slot(ref) + 1}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  )
                : Text(action.title),
          ),
      ],
    );
  }

  Widget _barButton(String title, VoidCallback handler) => TextButton(
    onPressed: handler,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(title, style: _text.copyWith(color: _blue)),
    ),
  );

  Widget _header(bool narrow) => Container(
    color: _bar,
    height: _rowHeight,
    child: Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => Navigator.pop(context),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.arrow_back_ios, color: _blue, size: 20),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        narrow ? 'GM36' : 'GrandMeister36',
                        style: _text.copyWith(color: _blue),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Text('Libraries', style: _text.copyWith(fontWeight: FontWeight.w600)),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: _barButton(
              _editing ? 'Done' : 'Edit',
              () => setState(() => _editing = !_editing),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _footer(bool narrow) => Container(
    color: _bar,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    height: _rowHeight,
    child: Row(
      children: [
        _menu(Icons.ios_share, 'Share', catalog.index, [
          _Action.text,
          _Action.memory,
          _Action.preset,
          if (catalog.dump != null) _Action.raw,
        ]),
        const Spacer(),
        if (!_editing)
          _barButton('Select', () => setState(() => _selecting = true)),
        if (_editing)
          _barButton(
            catalog.locked ? 'Duplicate' : 'Manage',
            () => _action(
              catalog.locked ? _Action.duplicate : _Action.manage,
              catalog.refAt(catalog.index),
            ),
          ),
        IconButton(
          tooltip: 'Delete library',
          icon: const Icon(Icons.delete_outline),
          color: _blue,
          onPressed: catalog.locked
              ? null
              : () => _action(_Action.delete, catalog.refAt(catalog.index)),
        ),
        SizedBox(width: narrow ? 8 : 100),
        _menu(Icons.add, 'Add library', catalog.index, [
          _Action.create,
          _Action.import,
          _Action.catalogue,
          if (showLegacyImport) _Action.legacy,
        ]),
      ],
    ),
  );

  Widget _row(List<Gm36Library> banks, int index) {
    final bank = banks[index];
    final ref = catalog.refAt(index);
    final selected = catalog.index == index;
    return Material(
      key: ObjectKey(bank),
      color: selected ? const Color(0xff1c1c1c) : Colors.black,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(
            bottom: BorderSide(color: Color(0xff666666), width: 0.7),
          ),
        ),
        margin: const EdgeInsets.only(left: 15),
        child: Row(
          children: [
            if (_editing)
              ReorderableDragStartListener(
                index: index,
                child: Tooltip(
                  message: 'Drag to reorder ${bank.name}',
                  child: const SizedBox.square(
                    dimension: 44,
                    child: Icon(Icons.drag_handle),
                  ),
                ),
              ),
            Expanded(
              child: Semantics(
                selected: selected,
                button: true,
                child: InkWell(
                  onTap: () => _run(() async {
                    if (!selected) {
                      await catalog.select(catalog.indexOfRef(ref));
                    }
                    if (!identical(catalog.library, bank)) {
                      throw StateError('Library changed. Select it again.');
                    }
                    if (!_editing && mounted) {
                      Navigator.pop(
                        context,
                        _sameEditor(ref) && !widget.fromAmp ? null : _slot(ref),
                      );
                    }
                  }),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      bank.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _text.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (bank.readOnly)
              Tooltip(
                message: catalog.dumpAt(index) == null
                    ? 'Read only. Duplicate to edit.'
                    : 'Backup • read only. Duplicate to edit.',
                child: const Icon(
                  Icons.lock_outline,
                  size: 17,
                  color: Colors.white60,
                ),
              ),
            if (_editing)
              _menu(Icons.more_horiz, 'Library ${index + 1} actions', index, [
                if (!bank.readOnly) _Action.manage,
                if (!selected) _Action.compare,
                _Action.duplicate,
                if (!bank.readOnly) _Action.rename,
                if (index > 0) _Action.up,
                if (index < banks.length - 1) _Action.down,
                if (!bank.readOnly) _Action.delete,
                _Action.text,
                _Action.memory,
                _Action.preset,
                if (catalog.dumpAt(index) != null) _Action.raw,
              ])
            else if (selected)
              const SizedBox(
                width: 44,
                child: Icon(Icons.check, size: 20, color: _blue),
              ),
          ],
        ),
      ),
    );
  }

  Widget _list() {
    final banks = catalog.items;
    return Stack(
      children: [
        const Positioned.fill(child: CustomPaint(painter: _EmptyLines())),
        ReorderableListView.builder(
          buildDefaultDragHandles: false,
          itemCount: banks.length,
          itemExtent: _rowHeight,
          onReorderItem: (from, to) => _run(() => catalog.reorder(from, to)),
          itemBuilder: (_, i) => _row(banks, i),
        ),
      ],
    );
  }

  void _endSelection() {
    _selected.clear();
    _selecting = false;
  }

  String? _exportOnlyReason(Gm36CatalogRef ref) {
    if (identical(ref.library, catalog.library)) return 'Active • Export only';
    if (ref.key == _entry.key) return 'In editor • Export only';
    if (ref.library.readOnly) return 'Read only • Export only';
    return null;
  }

  int _deletionIndex(Gm36CatalogRef ref) {
    final position = catalog.indexOfRef(ref);
    if (_exportOnlyReason(ref) != null) {
      throw StateError('Cannot delete an active or protected library.');
    }
    return position;
  }

  Future<bool?> _reviewDeletion(List<Gm36CatalogRef> refs) {
    final titles = [
      for (final ref in refs) '${_deletionIndex(ref) + 1}. ${ref.library.name}',
    ];
    return showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(
          refs.length == 1
              ? 'Delete 1 library?'
              : 'Delete ${refs.length} libraries?',
        ),
        content: Text(
          '${titles.join('\n')}\n\nA read-only recovery copy of each library will remain in Libraries.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text('Delete ${refs.length}'),
          ),
        ],
      ),
    );
  }

  Future<void> _runSelection(
    List<Gm36CatalogRef> refs, {
    required bool delete,
  }) async {
    if (_working || !_selecting || refs.isEmpty) return;
    setState(() => _working = true);
    var deleted = 0;
    try {
      if (delete) {
        if (await _reviewDeletion(refs) != true || !mounted) return;
        // Reject a stale review before the first write. Each archive shifts
        // positions, so resolve the original revision again before each call.
        refs.forEach(_deletionIndex);
        for (final ref in refs) {
          if (!mounted) return;
          await catalog.archive(
            _deletionIndex(ref),
            expected: ref.library,
            inactiveOnly: true,
          );
          deleted++;
          _selected.remove(ref.key);
        }
      } else {
        refs.forEach(catalog.indexOfRef);
        final exported = await widget.onExportSelection(
          _batchShare.currentContext ?? context,
          [for (final ref in refs) ref.library],
        );
        if (!exported) return;
      }
      _endSelection();
    } catch (error) {
      if (mounted) {
        final progress = delete ? 'Deleted $deleted of ${refs.length}. ' : '';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$progress$error')));
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Widget _selection(BuildContext context, Widget? child) {
    // Keys follow reorders. A replacement at the same key is never checked.
    final refs = List.generate(catalog.items.length, catalog.refAt);
    bool checked(Gm36CatalogRef ref) =>
        identical(_selected[ref.key], ref.library);
    final chosen = refs.where(checked).toList();
    final enabled = !_working && chosen.isNotEmpty;
    final deletable = chosen.every((ref) => _exportOnlyReason(ref) == null);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: _bar,
        automaticallyImplyLeading: false,
        title: Text('${chosen.length} selected'),
        actions: [
          TextButton(
            onPressed: _working ? null : () => setState(_endSelection),
            child: const Text('Cancel'),
          ),
        ],
      ),
      body: ListView.builder(
        itemCount: refs.length,
        itemBuilder: (context, i) {
          final ref = refs[i];
          final reason = _exportOnlyReason(ref);
          return CheckboxListTile(
            key: ValueKey(ref.key),
            title: Text(ref.library.name),
            subtitle: reason == null ? null : Text(reason),
            value: checked(ref),
            onChanged: _working
                ? null
                : (value) => setState(() {
                    if (value == true) {
                      _selected[ref.key] = ref.library;
                    } else {
                      _selected.remove(ref.key);
                    }
                  }),
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Wrap(
          alignment: WrapAlignment.spaceEvenly,
          children: [
            TextButton.icon(
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete'),
              onPressed: enabled && deletable
                  ? () => _runSelection(chosen, delete: true)
                  : null,
            ),
            TextButton.icon(
              key: _batchShare,
              icon: const Icon(Icons.ios_share),
              label: const Text('Export'),
              onPressed: enabled
                  ? () => _runSelection(chosen, delete: false)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // Keep the editor behind this route until active selection is durable.
    canPop: !_working && !_selecting,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !_working && _selecting) setState(_endSelection);
    },
    child: ExcludeFocus(
      excluding: _working,
      child: _selecting
          ? ListenableBuilder(listenable: catalog, builder: _selection)
          : _libraries(),
    ),
  );

  Widget _libraries() => Scaffold(
    backgroundColor: Colors.black,
    body: SafeArea(
      child: ListenableBuilder(
        listenable: catalog,
        builder: (context, _) => AbsorbPointer(
          absorbing: _working,
          child: Column(
            children: [
              LayoutBuilder(builder: (_, size) => _header(size.maxWidth < 480)),
              if (catalog.warnings.isNotEmpty)
                MaterialBanner(
                  content: Text(catalog.warnings.first),
                  actions: [
                    TextButton(
                      onPressed: () =>
                          setState(() => catalog.warnings.removeAt(0)),
                      child: const Text('Dismiss'),
                    ),
                  ],
                ),
              Expanded(child: _list()),
              LayoutBuilder(builder: (_, size) => _footer(size.maxWidth < 480)),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The GM36 library view continues drawing row dividers below its last title.
class _EmptyLines extends CustomPainter {
  const _EmptyLines();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xff666666)
      ..strokeWidth = 0.7;
    for (double y = _rowHeight; y < size.height; y += _rowHeight) {
      canvas.drawLine(Offset(15, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_EmptyLines oldDelegate) => false;
}
