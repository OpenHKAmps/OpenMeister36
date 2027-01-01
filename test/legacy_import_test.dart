import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/library/binary_plist.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;
import 'package:openmeister36/storage/gm36_catalog.dart';
import 'package:openmeister36/storage/legacy_import.dart';

void main() {
  late Directory root;
  late Directory folder;
  late Gm36Catalog original;
  late Gm36Catalog current;
  File file(String name) => File('${folder.path}/$name');

  setUp(() async {
    root = await Directory.systemTemp.createTemp('openmeister36-migration-');
    original = Gm36Catalog(root: Directory('${root.path}/old'));
    await original.open();
    folder = Directory('${root.path}/old/gm36-memories');
    current = Gm36Catalog(root: root);
    await current.open();
  });

  tearDown(() async {
    original.dispose();
    current.dispose();
    await root.delete(recursive: true);
  });

  Future<Map<String, String>> contents() async => {
    await for (final entity in folder.list(followLinks: false))
      if (entity is File) entity.path: await entity.readAsString(),
  };

  test(
    'preserves order and protected raw data without activation or source edits',
    () async {
      final raw = Gm36Sysex.reportBank(
        List.generate(
          128,
          (i) => GmPreset.fromBytes(List.filled(32, 0)..[27] = i),
        ),
      );
      await original.add(emptyGm36Library('Night'));
      await original.add(
        gm36Backup(raw, 'Protected'),
        dump: raw,
        capture: BankCapture('Simulator', DateTime.utc(2026)),
      );
      await original.reorder(2, 0);
      await file('deleted.g36').writeAsString('deleted');
      await file('ignored.plan').writeAsString('untouched');
      final before = await contents();
      final active = current.library;
      final result = await importLegacyFolder(current, folder.path);
      expect(result.imported, 2);
      expect(result.duplicates, 1);
      expect(result.deleted, 1);
      expect(result.skipped, 0);
      expect(result.journalPresent, isTrue);
      expect(result.summary, contains('Transfer'));
      expect(current.library, same(active));
      expect(await contents(), before);
      final reopened = Gm36Catalog(root: root);
      addTearDown(reopened.dispose);
      await reopened.open();
      expect(reopened.index, 0);
      expect(reopened.items.map((item) => item.name), [
        'My presets',
        'Protected',
        'Night',
      ]);
      expect(reopened.items[1].readOnly, isTrue);
      expect(reopened.dumpAt(1), raw);
      expect(reopened.latestCapture('Simulator'), isNull);
      var i = 0;
      for (final path in before.keys.where((name) => name.endsWith('.g36'))) {
        await File(path).rename(file('renamed-${i++}.g36').path);
      }
      final second = await importLegacyFolder(reopened, folder.path);
      expect(second.imported, 0);
      expect(second.duplicates, 3);
      expect(reopened.items.length, 3);
    },
  );

  test(
    'prior readOnly records import once without accepting arbitrary encodings',
    () async {
      final source = emptyGm36Library('Earlier').copyWith(readOnly: true);
      final graph =
          BinaryPlistReader.decode(source.encode()) as Map<String, Object>;
      final records = (graph[r'$objects'] as List<Object>)
          .whereType<Map<String, Object>>();
      final memory = records.singleWhere((r) => r.containsKey('readonly'));
      // Recreate the old writer order so this remains an exact catalog record.
      final fields = {
        for (final entry in memory.entries)
          (entry.key == 'readonly' ? 'readOnly' : entry.key): entry.value,
      };
      memory
        ..clear()
        ..addAll(fields);
      Future<void> write(String key) async {
        final text = jsonEncode({
          'model': 'GM36',
          'version': 1,
          'library': base64Encode(BinaryPlistWriter.encode(graph)),
        });
        await file(key)
            .writeAsString('${sha256.convert(utf8.encode(text))}\n$text');
      }

      await write('earlier.g36');
      memory['readOnly'] = memory.remove('readOnly')!;
      await write('noncanonical.g36');
      final first = await importLegacyFolder(current, folder.path);
      expect(first.imported, 1);
      expect(first.skipped, 1);
      expect(current.items.last.readOnly, isTrue);
      expect(current.items.last.encode(), source.encode());
      expect((await importLegacyFolder(current, folder.path)).imported, 0);
    },
  );

  test('rejects noncanonical records, foreign models, invalid checksums and oversized files', () async {
    await original.add(emptyGm36Library('Night'));
    final sample = (await contents()).entries
        .firstWhere((entry) => entry.key.endsWith('.g36'))
        .value;
    final row = jsonDecode(sample.substring(65)) as Map<String, dynamic>;
    Future<void> malformed(String id, Map<String, dynamic> fields) async {
      final text = jsonEncode({...row, ...fields});
      await file('$id.g36')
          .writeAsString('${sha256.convert(utf8.encode(text))}\n$text');
    }

    await malformed('foreign', {'model': 'GM40'});
    await malformed('version', {'version': 2});
    await malformed('backup', {'sysex': 'AA=='});
    await file('foreign.gh').writeAsString(sample);
    await file('bad.g36').writeAsString('${sample}x');
    final large = await file('huge.g36').open(mode: FileMode.write);
    await large.truncate(6 * 1024 * 1024);
    await large.close();
    await file('order').writeAsString('not JSON');
    final result = await importLegacyFolder(current, folder.path);
    expect(result.orderIgnored, isTrue);
    expect(result.imported, 1);
    expect(result.skipped, 6);
    expect(current.items.length, 2);
  });

  test('never follows links or paths in order metadata', () async {
    final missing = Directory('${root.path}/missing');
    await expectLater(
      importLegacyFolder(current, missing.path),
      throwsFormatException,
    );
    expect(await missing.exists(), isFalse);
    final other = await Directory('${root.path}/other').create();
    await File('${other.path}/foreign.gh').writeAsString('deleted');
    await expectLater(
      importLegacyFolder(current, other.path),
      throwsFormatException,
    );
    await original.add(emptyGm36Library('Night'));
    final selected = await file('active').readAsString();
    final outside = await file(selected).rename('${root.path}/outside.g36');
    await file('order')
        .writeAsString(jsonEncode(['../../outside.g36', outside.path]));
    await Directory(file('directory.g36').path).create();
    if (!Platform.isWindows) {
      await Link(file('link.g36').path).create(outside.path);
      final linked = await Link('${root.path}/link').create(folder.path);
      await expectLater(
        importLegacyFolder(current, linked.path),
        throwsFormatException,
      );
    }
    final result = await importLegacyFolder(current, folder.path);
    expect(result.imported, 0);
    expect(result.skipped, Platform.isWindows ? 1 : 2);
    expect(current.items.length, 1);
  });
}
