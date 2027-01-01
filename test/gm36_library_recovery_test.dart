@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openmeister36/library/draft.dart';
import 'package:openmeister36/library/gm36.dart';
import 'package:openmeister36/library/gm36_catalogue.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;
import 'package:openmeister36/storage/gm36_catalog.dart';
import 'package:openmeister36/storage/gm36_exchange.dart';
import 'package:openmeister36/ui/gm36_library.dart';

LibrarySource _source(List<Gm36Library> rows, int index, {int? selected}) {
  final library = rows[index];
  return LibrarySource(
    index: index,
    title: library.name,
    activePresetNumber: selected ?? library.activePresetNumber,
    names: [for (final p in library.presets) p.name ?? 'Empty preset'],
    presets: [for (final p in library.presets) p.values],
  );
}

void main() {
  late Directory root;
  late Gm36Catalog catalog;
  final bank = Gm36Sysex.reportBank([
    for (final preset in emptyGm36Library('Test').presets)
      GmPreset.fromValues(preset.toSysex()),
  ]);

  Future<Gm36Catalog> reopen() async {
    final result = Gm36Catalog(root: root);
    addTearDown(result.dispose);
    await result.open();
    return result;
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('om36-recovery-');
    addTearDown(() => root.delete(recursive: true));
    catalog = await reopen();
  });

  test(
    'non-UTF8 record remains intact beside readable banks and backups',
    () async {
      final file = File('${root.path}/gm36-memories/broken.g36');
      await file.writeAsBytes([0xff]);
      await catalog.store(127, emptyGm36Preset().copyWith(name: 'Encore'));
      final next = await reopen();
      expect(next.warnings.single, contains('broken.g36'));
      expect(next.library.presets.last.name, 'Encore');
      await next.backupActive();
      expect((await reopen()).items.last.readOnly, isTrue);
      expect(await file.readAsBytes(), [0xff]);
    },
  );

  test('failed replacement selection keeps the original editable', () async {
    final source = catalog.library;
    await catalog.add(emptyGm36Library('Other'), activate: false);
    final path = '${root.path}/gm36-memories/active';
    await File(path).delete();
    await Directory(path).create();
    await expectLater(catalog.archive(0), throwsA(isA<FileSystemException>()));
    expect(catalog.library, same(source));
    expect(catalog.index, 0);
    await Directory(path).delete();
    await catalog.store(5, emptyGm36Preset().copyWith(name: 'Still here'));
    final next = await reopen();
    expect(next.library.presets[5].name, 'Still here');
    expect(next.items.last.readOnly, isTrue);
  });

  test('rename follows exact bank after reorder, preserving selection and revision', () async {
    final first = catalog.refAt(0);
    await catalog.add(emptyGm36Library(first.library.name));
    final active = catalog.refAt(1);
    await catalog.reorder(0, 1);
    await catalog.renameMemory(first, 'Other');
    expect(catalog.library, same(active.library));
    await expectLater(catalog.renameMemory(first, 'Stale'), throwsStateError);
    await catalog.renameMemory(active, 'Current');
    final saved = catalog.refAt(0);
    expect(saved.key, active.key);
    expect(saved.toneRevision, active.toneRevision);
    await catalog.store(3, emptyGm36Preset().copyWith(name: 'Edited'));
    expect(catalog.refAt(0).toneRevision, greaterThan(saved.toneRevision));
    final next = await reopen();
    expect(next.index, 0);
    expect(next.items.map((b) => b.name), ['Current', 'Other']);
  });

  test('Save As keeps the editor selection and exact preset bytes', () async {
    final tone = emptyGm36Preset().copyWith(name: 'Lead', author: 'Guest');
    await catalog.store(127, tone.withRaw({...tone.toSysex(), 56: 93}));
    await catalog.store(0, emptyGm36Preset().copyWith(name: 'Clean'));
    final rows = catalog.items;
    final draft = DraftWorkspace(_source(rows, 0, selected: 127));
    await catalog.commit(draft.plan(saveAs: 'Set').single.request, rows);
    final next = await reopen();
    expect(next.items.first.activePresetNumber, 0);
    expect(next.library.activePresetNumber, 127);
    final file = encodeGm36Document(next.library, singleSlot: 127);
    expect(file.name, 'Lead.gmp');
    expect(Gm36TextBank.decodePreset(file.bytes).toSysex()[56], 93);
    expect(Gm36TextBank.decodePreset(file.bytes).author, 'Guest');
  });

  test('retry after a partial commit uses the original source and latest own revision', () async {
    await catalog.store(0, emptyGm36Preset().copyWith(name: 'Original'));
    await catalog.add(emptyGm36Library('B'));
    final original = catalog.items;
    final expected = List.of(original);
    final a = _source(original, 0);
    final b = _source(original, 1);
    final draft = DraftWorkspace(a);
    draft.current.replace(0, b.entry(0).renamed('First write'));
    draft.select(b);
    draft.current.replace(0, a.entry(0));
    final first = draft.plan().first;
    await catalog.commit(first.request, original, expectedRows: expected);
    draft.committed(a);
    final path = '${root.path}/gm36-memories/active';
    await File(path).delete();
    await Directory(path).create();
    await expectLater(
      catalog.commit(
        draft.plan().single.request,
        original,
        expectedRows: expected,
      ),
      throwsA(isA<FileSystemException>()),
    );
    await Directory(path).delete();
    draft.select(a);
    draft.current.replace(1, a.entry(0));
    for (final step in draft.plan()) {
      await catalog.commit(step.request, original, expectedRows: expected);
      draft.committed(step.bank);
    }
    final next = await reopen();
    expect(next.items[0].presets.first.name, 'First write');
    expect(next.items[0].presets[1].name, 'Original');
    expect(next.items[1].presets.first.name, 'Original');
    expect(draft.pending, isEmpty);
  });

  test(
    'maximum-length library title still permits backup and recovery',
    () async {
      final title = '🎸' * 512;
      await catalog.add(emptyGm36Library(title));
      final exported = encodeGm36Document(catalog.library);
      expect(utf8.encode(exported.name).length, lessThanOrEqualTo(255));
      expect(exported.name, endsWith('🎸.gm36memory'));
      expect(Gm36Library.decode(exported.bytes).name, title);
      expect(
        encodeGm36Document(emptyGm36Library('CON')).name,
        '_CON.gm36memory',
      );
      await catalog.backupActive();
      expect(catalog.library.name, title);
      await catalog.archive(catalog.index);
      final next = await reopen();
      expect(next.items[1].name, contains('… • '));
      expect(next.items.last.name, startsWith('Deleted • '));
      for (final library in next.items.skip(1)) {
        expect(library.name.length, lessThanOrEqualTo(1024));
        expect(library.readOnly, isTrue);
      }
    },
  );

  test(
    'copies, references and imports do not advance the route capture',
    () async {
      const route = 'AMP 0123456789ab';
      final source = gm36Backup(bank, 'Read');
      for (final year in [2024, 2026, 2025]) {
        await catalog.add(
          source.copyWith(name: '$year'),
          dump: bank,
          capture: BankCapture(route, DateTime.utc(year)),
        );
      }
      await catalog.backupActive();
      final incoming = decodeGm36Document(bank, name: 'Original.SYX');
      expect(
        encodeGm36Document(incoming.library, dump: incoming.dump).name,
        'Original.syx',
      );
      await catalog.add(incoming.library, dump: bank);
      await catalog.addReference(source, '0' * 64, dump: bank);
      await catalog.reorder(2, 0);
      final next = await reopen();
      expect(next.latestCapture(route)?.name, '2026');
      expect(next.latestCapture('Simulator'), isNull);
      expect(next.captureAt(0)?.time, DateTime.utc(2026));
      expect(next.captureAt(next.items.length - 1), isNull);
      expect(next.dumpAt(0), bank);
      await expectLater(
        next.add(source, capture: BankCapture(route, DateTime.now())),
        throwsFormatException,
      );
    },
  );

  test(
    'content-addressed references are protected and do not activate',
    () async {
      final stale = await reopen();
      final before = catalog.library;
      final digest = 'a' * 64;
      await catalog.addReference(emptyGm36Library('Reference'), digest);
      expect(catalog.library, same(before));
      expect(catalog.items.last.readOnly, isTrue);
      await expectLater(stale.addReference(before, digest), throwsStateError);
      expect((await reopen()).hasReference(digest), isTrue);
    },
  );

  test(
    'pinned community download rejects redirects and an altered file',
    () async {
      for (final status in [302, 200]) {
        final client = MockClient((request) async {
          expect(request.url, CommunityBank.url);
          expect(request.followRedirects, isFalse);
          return http.Response('unverified', status);
        });
        addTearDown(client.close);
        await expectLater(
          CommunityBank.download(client, (_) {}),
          status == 200 ? throwsFormatException : throwsStateError,
        );
      }
    },
  );

  test('retry after a manager commit rejects newer external changes', () async {
    final original = catalog.items;
    final expected = List.of(original);
    final a = _source(original, 0);
    final draft = DraftWorkspace(a);
    draft.current.replace(0, a.entry(0).renamed('First write'));
    await catalog.commit(
      draft.plan().single.request,
      original,
      expectedRows: expected,
    );
    draft.committed(a);
    final newer = await reopen();
    await newer.store(0, emptyGm36Preset().copyWith(name: 'External'));
    draft.current.replace(1, a.entry(0).renamed('Another edit'));
    await expectLater(
      catalog.commit(
        draft.plan().single.request,
        original,
        expectedRows: expected,
      ),
      throwsStateError,
    );
    expect(draft.pending, isNotEmpty);
    expect((await reopen()).library.presets.first.name, 'External');
  });

  testWidgets('Share exports slot 8 even with saved active slot 1', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await catalog.store(7, emptyGm36Preset().copyWith(name: 'Lead'));
      await catalog.store(0, emptyGm36Preset().copyWith(name: 'Clean'));
    });
    const channel = MethodChannel('plugins.flutter.io/file_selector');
    String? suggestion;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      expect(call.method, 'getSavePath');
      suggestion = call.arguments['suggestedName'] as String;
      return null;
    });
    await tester.pumpWidget(
      MaterialApp(home: Gm36LibraryScreen(catalog: catalog, appSlot: 7)),
    );
    await tester.tap(find.byTooltip('Share'));
    await tester.pumpAndSettle();
    expect(find.text('Saved slot 8'), findsOneWidget);
    await tester.tap(find.text('Active preset (.gmp)'));
    await tester.pumpAndSettle();
    expect(suggestion, 'Lead.gmp');
    expect(catalog.library.activePresetNumber, 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('reselecting the APP library leaves its draft in place', (
    tester,
  ) async {
    int? returned = -1;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              returned = await Navigator.push<int>(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      Gm36LibraryScreen(catalog: catalog, appSlot: 7),
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('My presets'));
    await tester.pumpAndSettle();
    expect(find.byType(Gm36LibraryScreen), findsNothing);
    expect(returned, isNull);
  });

  testWidgets('Share identifies the APP slot and catalogue opens offline', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: Gm36LibraryScreen(catalog: catalog, appSlot: 127)),
    );
    await tester.tap(find.byTooltip('Share'));
    await tester.pumpAndSettle();
    expect(find.text('Saved slot 128'), findsOneWidget);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preset catalogue'));
    await tester.pumpAndSettle();
    expect(find.text('Download'), findsOneWidget);
    expect(find.text('Choose bank'), findsOneWidget);
    expect(find.text('Copy link'), findsOneWidget);
  });
}
