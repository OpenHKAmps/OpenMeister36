@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/library/gm36.dart';
import 'package:openmeister36/storage/gm36_catalog.dart';
import 'package:openmeister36/storage/gm36_incoming.dart';

import '../tool/windows_documents.dart' show documentInputs;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('org.openhkamp.openmeister36/documents');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  Future<ByteData?> deliver(Object? args, {String method = 'open'}) =>
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, args)),
        null,
      );
  Future<ByteData?> open(String name, Uint8List bytes) =>
      deliver({'name': name, 'bytes': bytes});

  final archive36 = emptyGm36Library('Set • 36').encode();
  final text36 = Gm36TextBank.encode(emptyGm36Library('36'));
  final single = Gm36TextBank.encodePreset(
    emptyGm36Preset().copyWith(name: 'Solo'),
  );
  late Gm36Catalog beta;
  late Gm36Incoming receiver36;
  final banks = documentInputs();
  final bank40 = banks.entries
      .singleWhere((e) => e.key.endsWith('40.SyX'))
      .value;
  final bank36 = banks.entries
      .singleWhere((e) => e.key.endsWith('36.SyX'))
      .value;
  late Directory root;
  final notices = <String>[];
  final requests = <String>[];
  setUp(() async {
    notices.clear();
    requests.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    root = await Directory.systemTemp.createTemp('openmeister-docs-');
    beta = Gm36Catalog(root: root);
    receiver36 = Gm36Incoming();
    messenger.setMockMethodCallHandler(channel, (call) async {
      requests.add(call.method);
      return null;
    });
    await beta.open();
  });

  tearDown(() async {
    receiver36.dispose();
    beta.dispose();
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
    await root.delete(recursive: true);
  });

  test(
    'Windows GM36 accepts shared text and its own archives and backups',
    () async {
      final active = beta.library;
      receiver36.start(beta, notices.add);
      await Future.wait([
        open('Set.gm36memory', archive36),
        open('Wrong.gm36memory', Uint8List.fromList([1, 2, 3])),
        open('Wrong.gm40', text36),
        open('Single.GmP', single),
        open('Song.Gm36', text36),
        open('Wrong.syx', bank40),
        open('Backup.syx', bank36),
      ]);
      expect(requests, ['ready']);
      expect(notices.where((n) => n.contains('Cannot import')), hasLength(3));
      expect(beta.library, same(active));
      await beta.open();
      expect(beta.index, 0);
      expect(beta.items.map((m) => m.name), [
        active.name,
        'Set • 36',
        'Single',
        'Song',
        'Backup',
      ]);
      expect(beta.items[2].presets.first.name, 'Solo');
      expect(beta.items[2].presets[1].name, isNull);
      expect(beta.items[2].presets[1].displayName, 'Empty preset');
      expect(beta.items.last.readOnly, isTrue);
      expect(beta.dumpAt(4), bank36);
    },
  );

  test('Windows rejects malformed or mislabelled documents', () async {
    receiver36.start(beta, notices.add);
    final data = archive36;
    const ext = 'gm36memory';
    final valid = 'Title.$ext';
    final malformed = [
      null,
      data,
      valid,
      {},
      {'bytes': data},
      {'name': valid},
      {
        'name': valid,
        'bytes': [1, 2],
      },
      {'name': valid, 'bytes': data, 'path': 'unwanted'},
      for (final name in [
        null,
        1,
        '',
        '.$ext',
        '/$valid',
        '..\\$valid',
        'C:$valid',
        '\u0000$valid',
        'Title.txt',
        'Title.syx',
        'Title.gm40memory',
      ])
        {'name': name, 'bytes': data},
    ];
    for (final args in malformed) {
      await deliver(args);
    }
    await open(valid, Uint8List(0));
    await open(valid, bank36);
    await open('Wrong.syx', bank40);
    await open('Wrong.gm40', text36);
    await open(valid, Uint8List(4 * 1024 * 1024 + 1));
    expect(notices.last, contains('4 MiB'));
    expect(notices, hasLength(malformed.length + 5));
    expect(notices, everyElement(contains('Cannot import')));
    expect(beta.items, hasLength(1));
    await open(valid, data);
    expect(notices.last, startsWith('Imported'));
  });
  test(
    'stale handlers cannot import queued files or remove replacements',
    () async {
      expect(await open('Title.syx', bank36), isNull);
      receiver36.start(beta, notices.add);
      final queued = open('Title.syx', bank36);
      receiver36.dispose();
      receiver36.start(beta, notices.add);
      await queued;
      expect(notices, isEmpty);
      expect(beta.items, hasLength(1));
      final replacement = Gm36Incoming()..start(beta, notices.add);
      addTearDown(replacement.dispose);
      receiver36.dispose();
      await open('Live.gm36memory', archive36);
      expect(beta.items, hasLength(2));
      replacement.dispose();
      expect(await open('Late.gm36memory', archive36), isNull);
      expect(beta.items, hasLength(2));
      expect(notices, hasLength(1));
    },
  );
}
