import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show ZipDecoder;
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;
import 'package:openmeister36/storage/gm36_catalog.dart';
import 'package:openmeister36/storage/gm36_exchange.dart';
import 'package:openmeister36/storage/storage.dart';

// Vary every level, all selectors and the bits outside the APP format.
Uint8List _report() => Gm36Sysex.reportBank([
  for (var slot = 0; slot < 128; slot++)
    GmPreset.fromBytes([
      for (var control = 0; control < 13; control++) ...[
        (slot + control) & 1,
        (slot + 7 * control) & 127,
      ],
      slot,
      127 - slot,
      44,
      91,
      127 - slot,
      (slot % 5) * 16 + (slot & 15),
    ]),
]);

void main() {
  Future<Gm36Catalog> open(Directory root) async {
    final catalog = Gm36Catalog(root: root);
    addTearDown(catalog.dispose);
    await catalog.open();
    return catalog;
  }

  Future<Directory> scratch() async {
    final root = await Directory.systemTemp.createTemp('gm36-fidelity-');
    addTearDown(() => root.delete(recursive: true));
    return root;
  }

  test(
    'decoded device report owns immutable bytes before catalog insertion',
    () {
      final bytes = _report();
      final decoded = decodeGm36Document(bytes, name: 'Amp.SYX');
      bytes.fillRange(0, bytes.length, 0);
      expect(decoded.dump, _report());
      expect(() => decoded.dump![12] = 0, throwsUnsupportedError);
    },
  );

  test('text and archive retain native fields but only SysEx carries reserved bits', () async {
    final bank = _report();
    final source = gm36Backup(bank, 'Amp');
    final edited = source.copyWith(
      activePresetNumber: 127,
      presets: [
        ...source.presets.take(127),
        source.presets.last.copyWith(name: 'Encore', author: 'Band'),
      ],
    );
    final raw = encodeGm36Document(source, dump: bank);
    expect(await gm36ExportFile(raw).readAsBytes(), bank);
    final projected = Gm36Sysex.reportBank([
      for (final p in source.presets) GmPreset.fromValues(p.toSysex()),
    ]);
    expect(projected, isNot(equals(bank)));
    for (final text in [true, false]) {
      final document = encodeGm36Document(edited, text: text);
      final copy = decodeGm36Document(document.bytes, name: document.name);
      expect(copy.dump, isNull);
      expect(copy.library.activePresetNumber, text ? 0 : 127);
      expect(copy.library.readOnly, !text);
      expect(copy.library.presets.first.name, text ? 'Preset 1' : null);
      expect(copy.library.presets.last.author, 'Band');
      expect(
        copy.library.presets.map((p) => p.toSysex()),
        Gm36Sysex.decode(bank).bank.map((p) => p.values),
      );
    }
    final single = encodeGm36Document(edited, singleSlot: 127);
    final copy = decodeGm36Document(single.bytes, name: single.name);
    expect(copy.dump, isNull);
    expect(copy.library.presets.first.toSysex(), edited.presets.last.toSysex());
    expect(copy.library.presets.first.author, 'Band');
    expect(copy.library.presets.skip(1).every((p) => p.isEmptyPreset), isTrue);
  });

  test(
    'protected import copy number survives refreshing a backup timestamp',
    () async {
      final catalog = await open(await scratch());
      const title = 'Gig • 2024-03-04T12:34:56.123456Z';
      final original = emptyGm36Library(title).copyWith(readOnly: true);
      await catalog.add(original);
      final numbered = await catalog.addImported(original);
      expect(numbered.name, '$title (1)');
      await catalog.backupActive();
      final copy = catalog.items.last;
      expect(copy.name, startsWith('Gig (1) • '));
      expect(DateTime.parse(copy.name.split(' • ').last).isUtc, isTrue);
      expect(catalog.library, same(numbered));
      expect(catalog.dumpAt(catalog.items.length - 1), isNull);
      await catalog.add(
        copy.copyWith(name: '$title (1) • 2025-03-04T01:02:03.456Z (2)'),
      );
      await catalog.backupActive();
      expect(catalog.items.last.name, startsWith('Gig (1) (2) • '));
      expect(catalog.items.last.name.split(' • '), hasLength(2));
    },
  );

  test(
    'long titles keep distinct portable suggestions and date or copy suffixes',
    () {
      final base = '🎸' * 230;
      final first = emptyGm36Library('$base A $base (1)');
      final second = first.copyWith(name: '$base B $base (1)');
      final a = encodeGm36Document(first);
      final b = encodeGm36Document(second);
      expect(a.name, isNot(b.name));
      expect(a.name, endsWith(' (1).gm36memory'));
      expect(decodeGm36Document(a.bytes).library.name, first.name);
      final report = _report();
      final dated = gm36Backup(report, '$base • 2025-03-04T12:34:56.123456Z');
      for (final doc in [
        encodeGm36Document(dated, dump: report),
        encodeGm36Document(dated, text: true),
      ]) {
        expect(utf8.encode(doc.name).length, lessThanOrEqualTo(255));
        expect(doc.name, contains(' • 2025-03-04T12_34_56.123456Z.'));
        expect(doc.name, isNot(contains('�')));
      }
    },
  );

  test(
    'recomputed checksum cannot conceal a low-bit mismatch after restart',
    () async {
      final root = await scratch();
      final catalog = await open(root);
      final bank = _report();
      await catalog.add(gm36Backup(bank, 'Original'), dump: bank);
      final key = catalog.refAt(catalog.index).key;
      final store = LocalStore('gm36-memories', root: root);
      final record = (await store.readAll())[key]!;
      final payload =
          jsonDecode(record.split('\n').last) as Map<String, dynamic>;
      final presets = Gm36Sysex.decode(bank).bank.toList();
      final bytes = presets.last.bytes.toList();
      bytes[1] ^= 1;
      presets.last = GmPreset.fromBytes(bytes);
      payload['sysex'] = base64Encode(Gm36Sysex.reportBank(presets));
      final text = jsonEncode(payload);
      final mismatched = '${sha256.convert(utf8.encode(text))}\n$text';
      await store.put(key, mismatched);
      final reopened = await open(root);
      expect(reopened.items, hasLength(1));
      expect(reopened.warnings.single, contains('backup and memory differ'));
      expect((await store.readAll())[key], mismatched);
    },
  );

  test('same-title raw capture, APP backup and reference remain separate after ZIP import', () async {
    final root = await scratch();
    final catalog = await open(root);
    final bank = _report();
    final original = gm36Backup(bank, 'Gig');
    await catalog.add(
      original,
      dump: bank,
      capture: BankCapture('Simulator', DateTime.utc(2025)),
    );
    final key = catalog.refAt(catalog.index).key;
    final store = LocalStore('gm36-memories', root: root);
    final untouched = (await store.readAll())[key];
    expect(untouched, isNotNull);
    await catalog.backupActive();
    final copy = catalog.items.last;
    final editable = original.copyWith(readOnly: false);
    final digest = sha256.convert(editable.encode()).toString();
    await catalog.addReference(editable, digest);
    final bundle = encodeGm36Bundle([
      original,
      copy,
      catalog.references.single,
    ]);
    for (final file in ZipDecoder().decodeBytes(bundle.bytes, verify: true)) {
      final imported = decodeGm36Document(file.content, name: file.name);
      expect(imported.dump, isNull);
      await catalog.addImported(imported.library, activate: false);
    }
    final next = await open(root);
    expect(next.refAt(next.index).key, key);
    expect(next.latestCapture('Simulator'), same(next.library));
    expect(next.dump, bank);
    expect(next.dumpAt(2), bank);
    expect(next.captureAt(2), isNull);
    expect(next.references.single.name, 'Gig');
    for (var slot = 3; slot < next.items.length; slot++) {
      expect(next.captureAt(slot), isNull);
      expect(next.dumpAt(slot), isNull);
    }
    expect((await store.readAll())[key], untouched);
  });
}
