import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/amp/gm36.dart';
import 'package:openmeister36/library/binary_plist.dart';
import 'package:openmeister36/library/draft.dart';
import 'package:openmeister36/library/gm36.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;
import 'package:openmeister36/storage/gm36_catalog.dart';
import 'package:openmeister36/storage/gm36_exchange.dart';
import 'package:openmeister36/storage/gm36_incoming.dart';
import 'package:openmeister36/storage/storage.dart';
import 'package:openmeister36/ui/gm36_library.dart';
import 'package:material_ui/material_ui.dart';

/// Synthetic foreign archive. No second product or real preset data required.
Uint8List _foreignArchive() {
  final graph = BinaryPlistReader.decode(
    emptyGm36Library('Other').encode(),
  ) as Map<String, Object>;
  final objects = graph[r'$objects'] as List<Object>;
  for (final record in objects.whereType<Map<String, Object>>()) {
    final name = record[r'$classname'];
    if (name == 'GM36Memory' || name == 'GM36Preset') {
      final foreign = name == 'GM36Memory' ? 'GM40Memory' : 'GM40Preset';
      record[r'$classname'] = foreign;
      record[r'$classes'] = [foreign, 'NSObject'];
    }
  }
  return BinaryPlistWriter.encode(graph);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Gm36Catalog catalog;
  Future<Gm36Catalog> reopen() async {
    final next = Gm36Catalog(root: root);
    await next.open();
    return next;
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('openmeister36-');
    catalog = await reopen();
  });
  tearDown(() async {
    catalog.dispose();
    await root.delete(recursive: true);
  });

  final rawBank = List.generate(
    128,
    (i) => GmPreset.fromValues({
      ...gm36CcToSysex(gm36DefaultValues),
      56: i,
      4: i + 128,
    }),
  );
  final bytes = Gm36Sysex.reportBank(rawBank);

  test(
    'GM36 active library, preset and order persist independently from GM40',
    () async {
      final store = LocalStore('memories', root: root);
      await store.put('other.gm40memory', base64Encode(_foreignArchive()));
      final original = await store.readAll();
      await catalog.add(emptyGm36Library('Night'));
      await catalog.store(
        127,
        Gm36Preset.fromSysex(
          rawBank.last.values,
          name: 'Encore',
          author: 'André',
        ),
      );
      await catalog.reorder(1, 0);
      final next = await reopen();
      expect(next.index, 0);
      expect(next.library.name, 'Night');
      expect(next.library.activePresetNumber, 127);
      expect(next.library.presets.last.toSysex(), rawBank.last.values);
      expect(next.library.presets.last.author, 'André');
      expect(next.items.length, 2);
      expect(await store.readAll(), original);
      await expectLater(catalog.reorder(-1, 2), throwsRangeError);
    },
  );

  test(
    'repeated backups replace UTC suffixes and retain raw reports',
    () async {
      const base = 'Rehearsal • 2026-01-01';
      const old =
          '$base • 2026-01-02T12:30:00.001Z • 2026-01-03T13:00:00.123456Z';
      await catalog.add(gm36Backup(bytes, old), dump: bytes);
      for (var i = 0; i < 2; i++) {
        final source = catalog.library;
        await catalog.backupActive();
        expect(catalog.library, same(source));
        await catalog.select(catalog.items.length - 1);
        final name = catalog.library.name;
        expect(catalog.locked, isTrue);
        expect(name, startsWith('$base • '));
        expect(DateTime.parse(name.substring(base.length + 3)).isUtc, isTrue);
        expect(catalog.dump, bytes);
      }
      final next = await reopen();
      expect(next.items[1].name, old);
      expect(next.dump, bytes);
      expect(next.dumpAt(1), bytes);
      next.dispose();
    },
  );

  test(
    'backup preserves a timestamp chosen as part of an editable title',
    () async {
      const title = 'Encore • 2026-02-03T12:30:00.123Z';
      await catalog.add(emptyGm36Library(title));
      await catalog.backupActive();
      expect(catalog.items.last.name, startsWith('$title • '));
      expect(catalog.library.name, title);
      expect(catalog.locked, isFalse);
    },
  );

  test(
    'delete confirmation cannot target a replacement at the same index',
    () async {
      final original = catalog.library;
      await catalog.add(emptyGm36Library(original.name));
      await catalog.reorder(1, 0);
      await expectLater(
        catalog.archive(0, expected: original),
        throwsStateError,
      );
      expect(catalog.items, hasLength(2));
      expect(catalog.items.last, same(original));
      expect((await reopen()).items, hasLength(2));
    },
  );

  test('deleting last writable bank preserves the selected backup', () async {
    final tone = Gm36Preset.fromSysex(
      rawBank.last.values,
      name: 'Encore',
      author: 'Guest',
    );
    await catalog.store(127, tone);
    final stale = await reopen();
    await catalog.add(gm36Backup(bytes, 'Protected'), dump: bytes);
    await catalog.archive(0);
    await expectLater(stale.store(0, tone), throwsStateError);
    stale.dispose();
    final next = await reopen();
    expect(next.library.name, 'Protected');
    expect(next.dump, bytes);
    expect(next.items.where((m) => !m.readOnly), hasLength(1));
    final recovery = next.items.singleWhere(
      (m) => m.name == 'Deleted • My presets',
    );
    expect(recovery.readOnly, isTrue);
    expect(recovery.activePresetNumber, 127);
    expect(recovery.presets.last.author, 'Guest');
    expect(recovery.presets.last.name, 'Encore');
    expect(recovery.presets.last.toSysex(), rawBank.last.values);
    next.dispose();
  });

  testWidgets(
    'protected libraries offer Duplicate and exact export, never Delete',
    (tester) async {
      await tester.runAsync(
        () => catalog.add(gm36Backup(bytes, 'Backup'), dump: bytes),
      );
      await tester.pumpWidget(
        MaterialApp(home: Gm36LibraryScreen(catalog: catalog)),
      );
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Drag to reorder Backup'), findsOneWidget);
      expect(
        find.byTooltip('Backup • read only. Duplicate to edit.'),
        findsOneWidget,
      );
      expect(find.text('Duplicate'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.delete_outline),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.byTooltip('Library 2 actions'));
      await tester.pumpAndSettle();
      expect(find.text('Original backup (.syx)'), findsOneWidget);
      expect(find.text('Delete'), findsNothing);
      expect(find.text('Rename'), findsNothing);
    },
  );

  test('corrupt records stay on disk, stale saves fail and delete retains protected copy', () async {
    final stale = await reopen();
    await catalog.store(3, emptyGm36Preset().copyWith(name: 'Keep'));
    await expectLater(stale.store(0, emptyGm36Preset()), throwsStateError);
    await catalog.archive(0);
    final next = await reopen();
    expect(next.items.first.readOnly, isTrue);
    expect(next.items.first.presets[3].name, 'Keep');
    expect(next.locked, isFalse);
    await next.select(0);
    await expectLater(next.archive(0), throwsStateError);
    await expectLater(next.store(0, emptyGm36Preset()), throwsStateError);
    final invalid = File('${root.path}/gm36-memories/corrupt.g36');
    await invalid.writeAsString('damaged');
    final last = await reopen();
    expect(last.warnings.single, contains('preserved'));
    expect(await invalid.readAsString(), 'damaged');
  });

  test(
    'raw backups require matching protected reports and survive reopening',
    () async {
      final data = decodeGm36Document(bytes);
      expect(data.library.readOnly, isTrue);
      await catalog.add(data.library, dump: data.dump);
      final next = await reopen();
      expect(next.dump, bytes);
      expect(next.dumpAt(1), bytes);
      expect(() => next.dump![10] = 0, throwsUnsupportedError);
      await expectLater(
        catalog.add(
          emptyGm36Library('Mismatch').copyWith(readOnly: true),
          dump: bytes,
        ),
        throwsFormatException,
      );
      // Change only the synthetic endpoint and adjust the XOR check, so
      // rejection cannot pass just because of a broken checksum.
      final foreign = Uint8List.fromList(bytes);
      foreign[foreign.length - 2] ^= foreign[7] ^ 0x0a;
      foreign[7] = 0x0a;
      expect(() => decodeGm36Document(foreign), throwsFormatException);
      expect(
        () => decodeGm36Document(Gm36Sysex.requestBank()),
        throwsFormatException,
      );
      expect(
        () => decodeGm36Document(_foreignArchive()),
        throwsFormatException,
      );
      expect(
        () => decodeGm36Document(Uint8List(gm36ImportLimit + 1)),
        throwsFormatException,
      );
    },
  );

  test('explicit GM36 text banks and single presets convert without selecting a device', () {
    final data = gm36Backup(bytes, 'Archive');
    final text = Gm36TextBank.encode(data);
    final result = decodeGm36Document(text, name: 'Performance.GM36');
    expect(result.library.name, 'Performance');
    expect(result.library.presets.last.toSysex(), rawBank.last.values);
    expect(() => decodeGm36Document(text), throwsFormatException);
    expect(
      () => decodeGm36Document(text, name: 'Wrong.gm40'),
      throwsFormatException,
    );
    final single = decodeGm36Document(
      Gm36TextBank.encodePreset(data.presets.last),
      name: 'Encore.gmp',
    );
    expect(single.library.presets.first.toSysex(), rawBank.last.values);
    expect(single.library.presets.last.name, isNull);
    expect(single.library.presets.last.displayName, 'Empty preset');
  });

  test('mixed original drafts round trip resolved GM36 records', () async {
    final backup = gm36Backup(bytes, 'Source');
    await catalog.add(backup, activate: false, dump: bytes);
    final base = catalog.items;
    LibrarySource snapshot(int index) => LibrarySource(
      index: index,
      names: [for (final p in base[index].presets) p.name ?? 'Empty preset'],
      title: base[index].name,
      presets: [for (final p in base[index].presets) p.values],
      readOnly: base[index].readOnly,
    );
    final manager = DraftWorkspace(snapshot(0));
    manager.current.replace(127, snapshot(1).entry(3).renamed('Lead'));
    await catalog.commit(manager.plan().single.request, base);
    final next = await reopen();
    expect(next.library.presets.last.name, 'Lead');
    expect(next.library.presets.last.toSysex(), rawBank[3].values);
    expect(next.dumpAt(1), bytes);
    await catalog.commit(manager.plan(saveAs: 'Another').single.request, base);
    expect(catalog.library.name, 'Another');
  });

  test(
    'OS-open batch preserves selection and rejects cross-model documents',
    () async {
      // Legacy hosts can deliver bare bytes. Windows always labels files.
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const channel = MethodChannel('org.openhkamp.openmeister36/documents');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final incoming = Gm36Incoming();
      final notices = <String>[];
      var ready = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        ready = call.method == 'ready';
        return null;
      });
      addTearDown(() {
        incoming.dispose();
        messenger.setMockMethodCallHandler(channel, null);
      });
      final original = catalog.library;
      incoming.start(catalog, notices.add);
      Future<void> open(Object file) => messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('open', file)),
        null,
      );
      await Future.wait([
        open(emptyGm36Library('Singer').encode()),
        open(_foreignArchive()),
        open(bytes),
        open({'name': 'Session.gm36', 'bytes': Gm36TextBank.encode(original)}),
      ]);
      expect(ready, isTrue);
      expect(notices[1], contains('Cannot import'));
      expect(catalog.library, same(original));
      expect(catalog.items.map((l) => l.name), [
        'My presets',
        'Singer',
        'Incoming backup',
        'Session',
      ]);
      expect((await reopen()).dumpAt(2), bytes);
    },
  );

  testWidgets(
    'GM36 Libraries matches the 44-point rows and opens a typed manager',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 748));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.runAsync(() async {
        await catalog.store(0, Gm36Preset(values: const {30: 124}));
        final second = emptyGm36Library('Second');
        await catalog.add(
          second.copyWith(
            presets: [
              Gm36Preset(values: const {30: 93}),
              ...second.presets.skip(1),
            ],
          ),
          activate: false,
        );
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Gm36LibraryScreen(catalog: catalog),
        ),
      );
      expect(tester.getTopLeft(find.text('My presets')).dx, 15);
      expect(
        tester.getTopLeft(find.text('Second')).dy -
            tester.getTopLeft(find.text('My presets')).dy,
        closeTo(44, 0.01),
      );
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manage'));
      await tester.pumpAndSettle();
      expect(find.text('Choose destination…'), findsOneWidget);
      for (final tooltip in ['Show library tools', 'Preset 1 actions']) {
        await tester.tap(find.byTooltip(tooltip));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Compare'));
      await tester.pumpAndSettle();
      expect(find.textContaining('18 W'), findsOneWidget);
      expect(find.textContaining('36 W'), findsOneWidget);
      expect(find.textContaining('40 W'), findsNothing);
      await tester.tap(find.text('Done').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      await tester.binding.setSurfaceSize(const Size(320, 480));
      await tester.pumpAndSettle();
      expect(find.text('GM36'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Share'));
      await tester.pumpAndSettle();
      expect(find.textContaining('experimental'), findsOneWidget);
    },
  );
}
