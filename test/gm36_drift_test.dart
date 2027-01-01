@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/library/gm36.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;
import 'package:openmeister36/session/gm36_simulator.dart';
import 'package:openmeister36/session/gm36_workstation.dart';
import 'package:openmeister36/storage/gm36_catalog.dart';

import 'support/fake_midi_driver.dart';

/// Exercise real persistence but make the last asynchronous handoff
/// deterministic when the user switches memories during a local save.
class _Catalog extends Gm36Catalog {
  _Catalog(Directory root) : super(root: root);

  Future<void> Function()? afterStore;

  @override
  Future<void> store(int slot, Gm36Preset preset) async {
    await super.store(slot, preset);
    await afterStore?.call();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late _Catalog catalog;
  late Gm36Workstation studio;
  late FakeMidiDriver driver;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('gm36-drift-');
    catalog = _Catalog(root);
    await catalog.open();
    driver = FakeMidiDriver()..wired = true;
    studio = Gm36Workstation(catalog, driver: driver, root: root);
  });
  tearDown(() async {
    studio.dispose();
    catalog.dispose();
    await driver.sources.close();
    await driver.setup.close();
    await root.delete(recursive: true);
  });

  // A fresh simulator resets the head. The stored Gain now differs by a
  // single native step, invisible in the seven-bit controller projection.
  Future<void> drift() async {
    await studio.connection(true);
    studio.editNative(56, 1);
    await studio.store(0);
    await studio.backup();
    await studio.connection(true);
    expect(studio.previous!.toSysex()[56], 1);
    expect(studio.amp.rawBank[0]![56], 0);
    expect(studio.previous!.values[56], studio.values[56]);
    expect(studio.changed, contains(56));
  }

  test(
    'reopening uses latest route capture, never a copy or list order',
    () async {
      await drift();
      await studio.backup();
      await catalog.select(1);
      studio.openLibrary();
      await studio.backup();
      expect(catalog.dumpAt(3), catalog.dumpAt(1));
      expect(catalog.captureAt(3), isNull);
      await catalog.reorder(1, 3);
      final reopened = Gm36Catalog(root: root);
      addTearDown(reopened.dispose);
      await reopened.open();
      expect(
        reopened.latestCapture('Simulator')!.presets.first.toSysex()[56],
        0,
      );
      final second = FakeMidiDriver();
      addTearDown(second.sources.close);
      addTearDown(second.setup.close);
      final next = Gm36Workstation(reopened, driver: second, root: root);
      addTearDown(next.dispose);
      await next.connection(true);
      expect(next.previous, isNull);
    },
  );

  test(
    'Compare restores the capture, normal Store copies stored AMP to APP',
    () async {
      await studio.rename(name: 'Night', author: 'Ada');
      final original = catalog.library.presets.first;
      await drift();
      final captured = catalog.dumpAt(1)!;
      studio.compare();
      expect(studio.raw[56], 1);
      await studio.resolveDrift();
      expect(studio.comparing, isFalse);
      expect(studio.amp.bankDump, captured);
      expect(studio.previous, isNull);
      expect(catalog.library.presets.first, same(original));

      await studio.connection(true);
      final stored = studio.amp.rawBank[0]!;
      studio.editNative(56, 211);
      await studio.resolveDrift();
      expect(studio.previous, isNull);
      expect(studio.amp.rawValues[56], 211);
      expect(studio.amp.rawBank[0], stored);
      expect(studio.app.rawValues, stored);
      final saved = catalog.library.presets.first;
      expect(saved.toSysex(), stored);
      expect(saved.name, 'Night');
      expect(saved.author, 'Ada');
      expect(catalog.items.last.readOnly, isTrue);
      expect(catalog.items.last.presets.first.toSysex(), original.toSysex());
      expect(catalog.captureAt(2), isNull);
      expect(catalog.dumpAt(1), captured);
    },
  );

  test('accepting AMP keeps an unsaved APP tone and its undo', () async {
    final before = studio.app.rawValues;
    studio.editNative(56, 199);
    final undo = studio.toneRevert!;
    await drift();
    await studio.resolveDrift();
    expect(catalog.library.presets.first.toSysex()[56], 0);
    studio.switchMemory();
    expect(studio.app.rawValues[56], 199);
    expect(studio.toneRevert, same(undo));
    await studio.revertTone(undo);
    expect(studio.app.rawValues, before);
  });

  test(
    'an APP edit during the protected save supersedes the clean buffer',
    () async {
      await drift();
      void edit() {
        catalog.removeListener(edit);
        studio.app.editNative(56, 207);
      }

      catalog.addListener(edit);
      await studio.resolveDrift();
      expect(catalog.library.presets.first.toSysex()[56], 0);
      expect(studio.app.rawValues[56], 207);
    },
  );

  test(
    'a late memory switch cannot publish a save into another APP buffer',
    () async {
      await drift();
      final before = studio.app.rawValues;
      catalog.afterStore = () => catalog.select(1);
      await expectLater(studio.resolveDrift(), throwsStateError);
      expect(catalog.items.first.presets.first.toSysex()[56], 0);
      expect(catalog.library.presets.first.toSysex()[56], 1);
      expect(studio.app.rawValues, before);
      expect(studio.previous, isNotNull);
      await expectLater(studio.resolveDrift(), throwsStateError);
      expect(catalog.items, hasLength(3));
    },
  );

  for (final change in ['selection', 'stored record', 'comparison']) {
    test('a changed $change during backup cancels AMP to APP', () async {
      await drift();
      final original = catalog.library;
      final operation = studio.resolveDrift();
      switch (change) {
        case 'selection':
          studio.select(1);
        case 'stored record':
          studio.amp.loadRaw({...studio.amp.rawValues, 56: 5});
          studio.amp.store(0);
        case 'comparison':
          studio.compare();
      }
      await expectLater(operation, throwsStateError);
      expect(catalog.library, same(original));
      expect(catalog.items.last.readOnly, isTrue);
      expect(driver.writes, isEmpty);
    });
  }

  test(
    'resolution is specific to the stored tone, even on the same route',
    () async {
      await drift();
      await studio.resolveDrift();
      expect(studio.previous, isNull);
      studio.amp.loadRaw({...studio.amp.rawValues, 56: 2});
      studio.amp.store(0);
      expect(studio.previous!.toSysex()[56], 1);
      expect(studio.changed, contains(56));
    },
  );

  test('switching Compare slots invalidates a pending Store review', () async {
    await drift();
    studio.compare();
    final review = await studio.reviewBank(destination: 0);
    studio.select(1);
    studio.compare();
    await expectLater(review.commit((_) {}), throwsStateError);
    expect(studio.amp.bankDump, review.plan.before);
    expect(await studio.history(), isEmpty);
  });

  test(
    'wired simulation gates Compare restore, cancel and recovery by route',
    () async {
      final peer = Gm36Simulator();
      driver.onWrite = (bytes) =>
          driver.sources.add((id: 'A', bytes: peer.exchange(bytes)));
      Future<void> connect() async {
        await studio.midi.refresh();
        await studio.midi.connect('A', 'A');
        for (
          var i = 0;
          i < 100 && (!studio.midi.verifiedModel || studio.amp.busy);
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(studio.midi.verifiedModel, isTrue);
        expect(studio.amp.simulated, isFalse);
      }

      Iterable<List<int>> writes() => driver.writes
          .map((event) => event.bytes)
          .where(
            (message) =>
                !Gm36Sysex.isReadRequest(message) &&
                !Gm36Identity.isRequest(message),
          );

      await connect();
      await studio.backup();
      final original = catalog.dumpAt(1)!;
      await studio.midi.disconnect();
      final records = Gm36Sysex.decode(original).bank;
      peer.restore([
        GmPreset.fromBytes(records.first.bytes.toList()..[1] ^= 1),
        ...records.skip(1),
      ]);
      await connect();
      expect(studio.amp.compare(original), [0]);
      expect(studio.slotKnown, isFalse);
      expect(studio.previous, isNull);
      studio.select(0);
      expect(studio.previous, isNotNull);
      studio.compare();
      await expectLater(studio.resolveDrift(), throwsStateError);
      final cancelled = await studio.reviewBank(destination: 0);
      cancelled.cancel();
      await expectLater(cancelled.commit((_) {}), throwsStateError);
      expect(writes(), isEmpty);
      expect(studio.previous, isNotNull);
      final review = await studio.reviewBank(destination: 0);
      expect(review.plan.slots, [0]);
      expect(review.plan.target, original);
      await review.commit((_) {});
      expect(studio.amp.bankDump, original);
      expect(studio.comparing, isFalse);
      expect(catalog.captureAt(catalog.items.length - 1), isNull);
      final entry = (await studio.history()).single;
      expect((await studio.inspectTransfer(entry)).applied, [0]);
      await studio.connection(true);
      await expectLater(studio.inspectTransfer(entry), throwsStateError);
      expect(writes(), review.plan.messages);
    },
  );
}
