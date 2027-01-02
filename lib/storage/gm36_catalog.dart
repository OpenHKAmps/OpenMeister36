import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../library/draft.dart';
import '../library/generated_title.dart';
import '../library/gm36.dart';
import '../protocol/gm36.dart';
import 'storage.dart';

Gm36Preset emptyGm36Preset() => Gm36Preset.empty();

Gm36Library emptyGm36Library(String name) => Gm36Library(
  name: name,
  presets: List.generate(128, (_) => emptyGm36Preset()),
);

/// Parse only complete GM36 device reports. Keep the original bytes alongside
/// the editable representation because reserved fields may not be in the app.
Gm36Library gm36Backup(List<int> data, String title) {
  final frame = Gm36Sysex.decode(data);
  if (!frame.fromAmp || frame.command != 0x41) {
    throw const FormatException('Expected a complete GM36 bank');
  }
  return Gm36Library(
    name: title,
    readOnly: true,
    presets: [
      for (final preset in frame.bank) Gm36Preset.fromSysex(preset.values),
    ],
  );
}

/// Provenance of an explicit paired bank read. Copies and imports never
/// inherit this marker or qualify as the latest capture for a route.
final class BankCapture {
  BankCapture(this.route, DateTime timestamp) : time = timestamp.toUtc() {
    if (route != 'Simulator' &&
        !RegExp(r'^AMP [0-9a-f]{12}$').hasMatch(route)) {
      throw const FormatException('Invalid GM36 capture route');
    }
  }
  final String route;
  final DateTime time;

  Map<String, String> toJson() => {
    'route': route,
    'time': time.toIso8601String(),
  };

  factory BankCapture.fromJson(Map<String, dynamic> data) {
    final time = DateTime.parse(data['time'] as String);
    if (!time.isUtc) throw const FormatException('Capture needs UTC time');
    return BankCapture(data['route'] as String, time);
  }
}

/// Identity survives rename and reorder. Revision changes only for preset
/// edits, so a display-only rename cannot discard an unsaved APP tone.
final class Gm36CatalogRef {
  const Gm36CatalogRef._(this.key, this.library, this.toneRevision);
  final String key;
  final Gm36Library library;
  final int toneRevision;
}

/// Each disk record contains its own digest, version and model. The original
/// serialized string is also the compare-and-swap token for concurrent edits.
class _Record {
  _Record._(this.library, this.dump, this.text, this.capture);
  final BankCapture? capture;
  final Gm36Library library;
  final Uint8List? dump;
  final String text;

  factory _Record.create(
    Gm36Library library, [
    List<int>? dump,
    BankCapture? capture,
    List<int>? factoryReport,
  ]) {
    final payload = jsonEncode({
      'model': 'GM36',
      'version': 1,
      'library': base64Encode(library.encode()),
      if (factoryReport != null) 'factoryReport': base64Encode(factoryReport),
      if (dump != null) 'sysex': base64Encode(dump),
      if (capture != null) 'capture': capture.toJson(),
    });
    final text = '${sha256.convert(utf8.encode(payload))}\n$payload';
    // Never publish something that the next launch would reject.
    _Record.parse(text);
    return _Record._(
      library,
      dump == null ? null : Uint8List.fromList(dump),
      text,
      capture,
    );
  }

  factory _Record.parse(String text) {
    final payload = text.substring(text.indexOf('\n') + 1);
    if (!text.startsWith('${sha256.convert(utf8.encode(payload))}\n')) {
      throw const FormatException('GM36 memory checksum mismatch');
    }
    final row = jsonDecode(payload);
    if (row['model'] != 'GM36' || row['version'] != 1) {
      throw const FormatException('Unsupported GM36 memory');
    }
    final library = Gm36Library.decode(base64Decode(row['library']));
    final Uint8List? dump = row['sysex'] == null
        ? null
        : base64Decode(row['sysex']);
    if (row['factoryReport'] != null) {
      final records = Gm36Sysex.decode(base64Decode(row['factoryReport']))
          .factoryBank;
      if (dump != null ||
          !library.readOnly ||
          !records.indexed.every(
            (item) =>
                mapEquals(item.$2.values, library.presets[item.$1].toSysex()),
          )) {
        throw const FormatException('Invalid GM36 factory reference');
      }
    }
    if (dump != null) {
      final bank = gm36Backup(dump, library.name);
      if (!library.readOnly ||
          !Iterable<int>.generate(128).every(
            (slot) => mapEquals(
              bank.presets[slot].toSysex(),
              library.presets[slot].toSysex(),
            ),
          )) {
        throw const FormatException('GM36 backup and memory differ');
      }
    }
    final capture = row['capture'] == null
        ? null
        : BankCapture.fromJson(row['capture']);
    if (capture != null && dump == null) {
      throw const FormatException('GM36 capture requires a full bank report');
    }
    return _Record._(library, dump, text, capture);
  }
}

/// Isolated from GM40 records, selection and order on native and web stores.
/// A damaged record stays on disk and is reported in [warnings].
class Gm36Catalog extends ChangeNotifier {
  Gm36Catalog({Object? root})
    : _store = LocalStore('gm36-memories', root: root);

  final LocalStore _store;
  final _records = <String, _Record>{};
  final _revisions = <String, int>{};
  Future<void> _imports = Future<void>.value();
  final warnings = <String>[];
  late String _active;
  String? _order;

  int get index => _records.keys.toList().indexOf(_active);
  List<Gm36Library> get items =>
      List.unmodifiable(_records.values.map((r) => r.library));
  Gm36Library get library => _records[_active]!.library;
  bool get locked => library.readOnly;
  Uint8List? get dump => _records[_active]!.dump?.asUnmodifiableView();
  Uint8List? dumpAt(int position) =>
      _records.values.elementAt(position).dump?.asUnmodifiableView();
  BankCapture? captureAt(int position) =>
      _records.values.elementAt(position).capture;

  Gm36Library? latestCapture(String route) {
    _Record? latest;
    for (final record in _records.values) {
      final capture = record.capture;
      if (capture == null || capture.route != route) continue;
      if (latest == null || capture.time.isAfter(latest.capture!.time)) {
        latest = record;
      }
    }
    return latest?.library;
  }

  Gm36CatalogRef refAt(int position) {
    final key = _records.keys.elementAt(position);
    return Gm36CatalogRef._(key, _records[key]!.library, _revisions[key] ?? 0);
  }

  int indexOfRef(Gm36CatalogRef ref) {
    if (!identical(_records[ref.key]?.library, ref.library)) {
      throw StateError('Library changed. Review the selection again.');
    }
    return _records.keys.toList().indexOf(ref.key);
  }

  void _unreadable(String key) {
    final warning = '$key preserved but unreadable';
    if (!warnings.contains(warning)) warnings.add(warning);
  }

  Future<void> open() async {
    warnings.clear();
    final rows = await _store.readAll(onUnreadable: _unreadable);
    _records.clear();
    _revisions.clear();
    _order = rows['order'];
    final keys = <String>{};
    if (_order != null) {
      try {
        keys.addAll(List<String>.from(jsonDecode(_order!) as List));
      } catch (_) {
        warnings.add('GM36 order unreadable. Using creation order.');
      }
    }
    keys.addAll(rows.keys.toList()..sort());
    for (final key in keys) {
      final text = rows[key];
      if (!key.endsWith('.g36') || text == null || text == 'deleted') continue;
      try {
        _records[key] = _Record.parse(text);
      } catch (error) {
        warnings.add('$key preserved but unreadable ($error)');
      }
    }
    if (_records.isEmpty) {
      await add(emptyGm36Library('My presets'));
    } else {
      _active = _records.containsKey(rows['active'])
          ? rows['active']!
          : _records.keys.first;
      notifyListeners();
    }
  }

  Future<void> select(int position) async {
    final ref = refAt(position);
    await _store.put('active', ref.key);
    indexOfRef(ref);
    _active = ref.key;
    notifyListeners();
  }

  Future<void> add(
    Gm36Library library, {
    bool activate = true,
    List<int>? dump,
    BankCapture? capture,
  }) {
    final key = '${DateTime.now().microsecondsSinceEpoch}.g36';
    return _add(key, library, activate, dump, capture);
  }

  /// Both the file picker and native document delivery use this queue.
  /// Allocate the title after preceding writes so simultaneous opens cannot
  /// choose the same suffix. Local saves and duplicates keep their own names.
  Future<Gm36Library> addImported(
    Gm36Library source, {
    bool activate = true,
    List<int>? dump,
  }) {
    final original = dump == null ? null : Uint8List.fromList(dump);
    final operation = _imports.then((_) async {
      final name = availableTitle(source.name, items.map((bank) => bank.name));
      final imported = name == source.name
          ? source
          : source.copyWith(name: name);
      await add(imported, activate: activate, dump: original);
      return imported;
    });
    // Report this file's failure to its caller without blocking later files.
    _imports = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
  }

  String _referenceKey(String digest) {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
      throw const FormatException('Expected a SHA-256 digest');
    }
    return 'reference_$digest.g36';
  }

  bool hasReference(String digest) =>
      _records.containsKey(_referenceKey(digest));

  static final _referenceName = RegExp(r'^reference_[a-f0-9]{64}\.g36$');

  /// Only deliberately imported references can supply cross-slot AMP names.
  /// Backups are protected too, but they describe a particular device state.
  Iterable<Gm36Library> get references sync* {
    for (final entry in _records.entries) {
      final record = entry.value;
      if (_referenceName.hasMatch(entry.key) &&
          record.library.readOnly &&
          record.capture == null) {
        yield record.library;
      }
    }
  }

  /// Protected references use the input's digest as an exclusive record key.
  Future<void> addReference(
    Gm36Library library,
    String digest, {
    List<int>? dump,
  }) => _add(
    _referenceKey(digest),
    library.copyWith(readOnly: true),
    false,
    dump,
    null,
  );

  /// Keep the original 51 frame separate from editable banks and 41 backups.
  Future<bool> addFactoryReference(List<int> report) async {
    final frame = Gm36Sysex.decode(report);
    if (frame.command != 0x51) {
      throw const FormatException('Expected a GM36 factory report.');
    }
    final digest = sha256.convert(report).toString();
    if (hasReference(digest)) return false;
    final library = Gm36Library(
      name: 'Factory presets (GM36)',
      readOnly: true,
      presets: [
        for (final record in frame.factoryBank)
          Gm36Preset.fromSysex(record.values),
      ],
    );
    await _add(
      _referenceKey(digest),
      library,
      false,
      null,
      null,
      factoryReport: report,
    );
    return true;
  }

  Future<void> _add(
    String key,
    Gm36Library library,
    bool activate,
    List<int>? dump,
    BankCapture? capture, {
    List<int>? factoryReport,
  }) async {
    final record = _Record.create(library, dump, capture, factoryReport);
    if (!await _store.insert(key, record.text)) {
      if (key.startsWith('reference_')) {
        throw StateError('Reference already stored.');
      }
      throw StateError('Concurrent memory creation. Retry.');
    }
    if (library.readOnly &&
        (await _store.readAll(onUnreadable: _unreadable))[key] != record.text) {
      throw StateError('GM36 backup readback failed. The source is unchanged.');
    }
    _records[key] = record;
    if (activate) {
      await select(_records.length - 1);
    } else {
      notifyListeners();
    }
  }

  // GM36 app backups use UTC with millisecond or microsecond precision.
  // Only remove complete trailing stamps on protected sources. Writable
  // titles, embedded dates and the original stored record remain untouched.
  static final _backupDate = RegExp(
    r' • \d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}(?:\d{3})?Z',
  );
  // Import can append a copy number after the timestamp. Keep the number
  // even when refreshing an older copy with several interleaved stamps.
  static final _backupTail = RegExp(
    '(?:${_backupDate.pattern}'
    r'| \(\d+\))+$',
  );

  /// Freeze the selected APP memory without selecting the new backup.
  /// Preserve the complete original report when re-backing up a raw bank.
  Future<void> backupActive() {
    final source = library;
    final title = source.readOnly
        ? source.name.replaceFirstMapped(
            _backupTail,
            (match) => match[0]!.replaceAll(_backupDate, ''),
          )
        : source.name;
    final stamp = DateTime.now().toUtc().toIso8601String();
    return add(
      source.copyWith(
        name: generatedTitle(title, suffix: ' • $stamp'),
        readOnly: true,
      ),
      activate: false,
      dump: dump,
    );
  }

  Future<void> save(Gm36Library updated) => _replace(_active, updated);

  Future<void> renameMemory(Gm36CatalogRef ref, String name) async {
    indexOfRef(ref);
    await _replace(ref.key, ref.library.copyWith(name: name), renameOnly: true);
  }

  Future<void> _replace(
    String key,
    Gm36Library updated, {
    bool renameOnly = false,
  }) async {
    final old = _records[key]!;
    if (old.library.readOnly) {
      throw StateError('Duplicate this protected memory to edit it.');
    }
    final record = _Record.create(updated);
    if (!await _store.replaceIfUnchanged(key, old.text, record.text)) {
      throw StateError(
        'GM36 memory changed in another window. Reopen before saving.',
      );
    }
    _records[key] = record;
    if (!renameOnly) _revisions[key] = (_revisions[key] ?? 0) + 1;
    notifyListeners();
  }

  Future<void> store(int slot, Gm36Preset preset) => save(
    library.copyWith(
      activePresetNumber: slot,
      presets: List.of(library.presets)..[slot] = preset,
    ),
  );

  /// The ID and active selection never depend on a display title.
  Future<void> reorder(int from, int to) async {
    final order = _records.keys.toList();
    RangeError.checkValidIndex(from, order);
    RangeError.checkValidIndex(to, order);
    if (from == to) return;
    order.insert(to, order.removeAt(from));
    final text = jsonEncode(order);
    final old = _order;
    final saved = old == null
        ? await _store.insert('order', text)
        : await _store.replaceIfUnchanged('order', old, text);
    if (!saved) {
      throw StateError('GM36 memory order changed. Reopen the library.');
    }
    _order = text;
    final updated = {
      for (final key in order)
        if (_records.containsKey(key)) key: _records[key]!,
      ..._records,
    };
    _records
      ..clear()
      ..addAll(updated);
    notifyListeners();
  }

  /// Preserve a verified protected copy before tombstoning a writable record.
  /// [expected] binds a confirmation to the exact library shown in the dialog.
  /// Batch deletion must never select a replacement for the editor.
  Future<void> archive(
    int position, {
    Gm36Library? expected,
    bool inactiveOnly = false,
  }) async {
    final key = _records.keys.elementAt(position);
    final old = _records[key]!;
    void checkSelection() {
      if (inactiveOnly && key == _active) {
        throw StateError('Cannot delete the active library in a selection.');
      }
    }

    checkSelection();
    if (expected != null && !identical(old.library, expected)) {
      throw StateError('Library changed. Review the selection again.');
    }
    if (old.library.readOnly) throw StateError('Protected memory');
    await add(
      old.library.copyWith(
        name: generatedTitle(old.library.name, prefix: 'Deleted • '),
        readOnly: true,
      ),
      activate: false,
    );
    // Keep the source usable if creating or selecting its replacement fails.
    final writable = _records.entries.where(
      (e) => e.key != key && !e.value.library.readOnly,
    );
    if (writable.isEmpty) {
      await add(emptyGm36Library('My presets'), activate: false);
    }
    checkSelection();
    final next = writable.first.key;
    if (_active == key) await _store.put('active', next);
    if (!await _store.replaceIfUnchanged(key, old.text, 'deleted')) {
      throw StateError('The original changed. Reopen before deleting.');
    }
    _records.remove(key);
    _revisions.remove(key);
    if (_active == key) _active = next;
    notifyListeners();
  }

  /// Follow references into the exact original GM36 libraries. A drag must
  /// not quantize an entire record through the seven-bit controller values.
  Future<void> commit(
    LibrarySave save,
    List<Gm36Library> original, {
    List<Gm36Library>? expectedRows,
  }) async {
    Gm36Preset resolve(LibraryEntry entry) {
      final source = entry.source;
      final preset = source == null
          ? emptyGm36Preset()
          : original[source.index!].presets[entry.slot];
      if (entry.nameOverride == null && entry.authorOverride == null) {
        return preset;
      }
      return preset.copyWith(
        name: entry.nameOverride,
        author: entry.authorOverride,
      );
    }

    final target = save.index;
    if (target == null) {
      if (save.activateOnly) throw StateError('Missing GM36 destination');
      await add(
        Gm36Library(
          name: save.title,
          activePresetNumber: save.activePresetNumber ?? 0,
          presets: save.entries.map(resolve).toList(),
        ),
      );
      return;
    }
    final expected = (expectedRows ?? original)[target];
    if (!identical(expected, items[target])) {
      throw StateError('GM36 destination changed. Save As a new memory.');
    }
    final prior = refAt(index);
    final destination = refAt(target);
    if (destination.library.readOnly) throw StateError('Protected memory');
    if (index != target) await select(target);
    if (!identical(library, expected)) {
      throw StateError('GM36 destination changed.');
    }
    if (save.activateOnly) return;
    try {
      await _replace(
        destination.key,
        expected.copyWith(presets: save.entries.map(resolve).toList()),
      );
      if (expectedRows != null) {
        expectedRows[target] = _records[destination.key]!.library;
      }
    } catch (_) {
      if (_active == destination.key && prior.key != destination.key) {
        await select(indexOfRef(prior));
      }
      rethrow;
    }
  }
}
