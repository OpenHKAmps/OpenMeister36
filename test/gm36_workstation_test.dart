import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/amp/gm36.dart';
import 'package:openmeister36/library/gm36.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/session/gm36_session.dart';
import 'package:openmeister36/session/gm36_simulator.dart';
import 'package:openmeister36/session/gm36_workstation.dart';
import 'package:openmeister36/storage/gm36_catalog.dart';

import 'support/fake_midi_driver.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Gm36Catalog catalog;
  late Gm36Workstation studio;
  late FakeMidiDriver driver;

  Future<Gm36Catalog> open() async {
    final next = Gm36Catalog(root: root);
    await next.open();
    expect(next.warnings, isEmpty);
    return next;
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('gm36-workstation-');
    catalog = await open();
    driver = FakeMidiDriver();
    studio = Gm36Workstation(catalog, driver: driver);
  });

  tearDown(() async {
    studio.dispose();
    catalog.dispose();
    await driver.sources.close();
    await driver.setup.close();
    await root.delete(recursive: true);
  });

  test(
    'First Store after import edits slot 47 without reselecting it',
    () async {
      studio.select(127);
      final source = Gm36Library(
        name: 'Active slot',
        activePresetNumber: 46,
        presets: List.generate(
          128,
          (i) => Gm36Preset(
            name: 'Slot ${i + 1}',
            author: 'Fixture',
            values: {56: i, 57: 0, 30: i % 5 * 31, 31: i % 4 * 42, 29: 127 - i},
          ),
        ),
      );
      await catalog.addImported(Gm36Library.decode(source.encode()));
      studio.openLibrary();
      expect(studio.slot, 46);
      expect(studio.raw, source.presets[46].toSysex());
      studio.edit(64, 127);
      await studio.store(studio.slot);

      final reopened = await open();
      addTearDown(reopened.dispose);
      expect(reopened.library.activePresetNumber, 46);
      for (var i = 0; i < 128; i++) {
        final saved = reopened.library.presets[i];
        final before = source.presets[i];
        expect(saved.name, before.name);
        expect(saved.author, before.author);
        expect(saved.toSysex(), {
          ...before.toSysex(),
          if (i == 46) 64: 127,
        }, reason: 'Slot ${i + 1}');
      }
      expect(driver.writes, isEmpty);
    },
  );

  test('New memory keeps native defaults and unnamed one-step edits', () async {
    expect(catalog.library.presets, hasLength(128));
    for (final preset in catalog.library.presets) {
      expect(preset.isEmptyPreset, isTrue);
      expect(preset.name, isNull);
      expect(preset.author, isNull);
      expect(preset.displayName, 'Empty preset');
    }
    for (final field in [56, 57, 21, 22, 23, 24, 25]) {
      expect(studio.raw[field], 128);
    }
    for (final field in [1, 4, 12, 27, 28, 29, 30]) {
      expect(studio.raw[field], 0);
    }
    expect(studio.delayMs, 51);
    expect(studio.hasPendingAppEdits, isFalse);
    studio.editNative(56, 129);
    expect(studio.hasPendingAppEdits, isTrue);
    expect(studio.changed, {56});
    await studio.store(0);
    expect(studio.hasPendingAppEdits, isFalse);
    final reopened = await open();
    addTearDown(reopened.dispose);
    final saved = reopened.library.presets.first;
    expect(saved.name, isNull);
    expect(saved.displayName, 'No name');
    expect(saved.isEmptyPreset, isFalse);
    expect(saved.toSysex()[56], 129);
    expect(() => studio.editNative(30, 0), throwsArgumentError);
    expect(() => studio.editNative(56, 256), throwsRangeError);
  });

  test('APP and Simulator keep every eight-bit level, rate and type', () async {
    for (final simulator in [false, true]) {
      if (simulator) await studio.connection(true);
      for (final field in [1, 4, 21, 22, 23, 24, 25, 27, 28, 29, 56, 57]) {
        for (var code = 0; code <= 255; code++) {
          studio.editNative(field, code);
          if (studio.raw[field] != code) fail('Field $field lost step $code');
        }
      }
      for (var rate = 0; rate < 64; rate++) {
        studio.edit(26, (rate * 127 / 63).round());
        for (var type = 0; type < 4; type++) {
          studio.edit(12, type * 32);
          expect(studio.raw[12], type * 64 + rate);
        }
      }
      for (final (level, toggle) in [(1, 52), (28, 53), (29, 54)]) {
        studio.editNative(level, 0);
        expect(studio.values[toggle], 0);
        studio.editNative(level, 1);
        expect(studio.values[toggle], 127);
        expect(studio.raw[level], 1);
        studio.editNative(level, 0);
        expect(studio.values[toggle], 0);
      }
    }
    expect(driver.writes, isEmpty);
  });

  test('Audition respects APP bypasses, power, mute and global EQ', () async {
    studio.editNative(29, 133);
    studio.edit(54, 0);
    studio.editNative(1, 1);
    studio.editNative(4, 187);
    studio.edit(30, 124);
    await studio.connection(true);
    expect(studio.hasPendingAppEdits, isTrue);
    studio.editNative(24, 13);
    studio.editNative(25, 27);
    studio.edit(9, 127);
    final initialPower = studio.raw[30]!;
    await studio.amp.audition(
      studio.app.values,
      raw: studio.app.rawValues,
      globalEq: true,
    );
    expect(studio.raw[24], 13);
    expect(studio.raw[25], 27);
    expect(studio.raw[30], initialPower);
    expect(studio.raw[29], 133);
    expect(studio.raw[4], 187);
    expect(studio.values[54], 0);
    expect(studio.values[52], 127);
    expect(studio.values[9], 127);
    await studio.amp.requestConfig();
    expect(studio.values[54], 0);
    expect(studio.values[9], 127);
    expect(driver.writes, isEmpty);
  });

  for (final useSimulator in [false, true]) {
    final mode = useSimulator ? 'Simulator' : 'APP';
    test(
      '$mode Store recalls bypassed effects at zero and retains active levels',
      () async {
        if (useSimulator) await studio.connection(true);
        final editor = studio.buffer;
        final raw = {
          ...editor.rawValues,
          1: 1,
          28: 137,
          29: 253,
          4: 99,
          12: 127,
          27: 101,
        };
        for (var mask = 0; mask < 8; mask++) {
          editor.loadRaw(raw);
          final expected = {...raw};
          for (final (level, toggle, bit) in [
            (1, 52, 1),
            (28, 53, 2),
            (29, 54, 4),
          ]) {
            if (mask & bit == 0) continue;
            studio.edit(toggle, 0);
            expected[level] = 0;
          }
          studio.arm();
          expect(
            editor.rawValues,
            raw,
            reason: 'Arming must retain the audible draft',
          );
          await studio.store(mask + 1);
          studio.select(0);
          studio.select(mask + 1);
          expect(editor.rawValues, expected, reason: 'bypass mask $mask');
          for (final (toggle, bit) in [(52, 1), (53, 2), (54, 4)]) {
            expect(editor.values[toggle], mask & bit == 0 ? 127 : 0);
          }
          if (!useSimulator) {
            final saved = await open();
            addTearDown(saved.dispose);
            expect(saved.library.presets[mask + 1].toSysex(), expected);
          }
        }
      },
    );

    test(
      '$mode Compare copies the saved preset despite a bypassed draft',
      () async {
        if (useSimulator) await studio.connection(true);
        studio.buffer.loadRaw({...studio.buffer.rawValues, 29: 139});
        await studio.store(1);
        final original = studio.buffer.rawValues;
        studio.edit(54, 0);
        studio.compare();
        studio.arm();
        await studio.store(2);
        expect(studio.buffer.rawValues, original);
        studio.select(1);
        expect(studio.buffer.rawValues, original);
      },
    );
  }

  test('revert and redo preserve low bits, bypass and current pedal state', () {
    studio.app.loadRaw({...studio.raw, 56: 101, 12: 67});
    final original = studio.raw;
    studio.edit(56, 1);
    final stale = studio.toneRevert!;
    studio.edit(26, 53);
    studio.edit(30, 124);
    studio.edit(54, studio.values[54] == 0 ? 127 : 0);
    final edited = studio.raw;
    final bypass = studio.values[54];
    final plan = studio.toneRevert!;
    expect(plan.preview, contains('Gain'));
    expect(plan.preview, contains('36 W'));
    expect(plan.controls, containsAll([56, 26, 30, 54]));
    expect(() => studio.revertTone(stale), throwsStateError);
    studio.edit(7, 12);
    studio.edit(9, 127);
    studio.revertTone(plan);
    expect(studio.raw, original);
    expect(studio.values[54], isNot(bypass));
    expect(studio.values[7], 12);
    expect(studio.values[9], 127);
    expect(studio.toneRevert!.redo, isTrue);
    studio.revertTone(studio.toneRevert!);
    expect(studio.raw, edited);
    expect(studio.values[26], 53);
    expect(studio.values[54], bypass);
    studio.revertTone(studio.toneRevert!);
    studio.edit(56, 31);
    expect(studio.toneRevert!.redo, isFalse);
    studio.select(1);
    expect(studio.toneRevert, isNull);
  });

  test(
    'simulator history is isolated, guarded and never stored or sent',
    () async {
      studio.edit(56, studio.values[56]! ^ 64);
      final appPlan = studio.toneRevert!;
      await studio.connection(true);
      final stored = studio.amp.bankDump;
      final baseline = studio.raw;
      studio.edit(56, 82);
      final plan = studio.toneRevert!;
      studio.arm();
      expect(studio.toneRevert, isNull);
      studio.arm();
      studio.compare();
      expect(() => studio.revertTone(plan), throwsStateError);
      studio.compare();
      studio.revertTone(plan);
      expect(studio.raw, baseline);
      studio.revertTone(studio.toneRevert!);
      expect(studio.values[56], 82);
      expect(studio.amp.bankDump, stored);
      studio.switchMemory();
      expect(studio.toneRevert, same(appPlan));
      studio.switchMemory();
      final sent = <List<int>>[];
      studio.amp.connect((bytes) async {
        sent.add(bytes);
      });
      final baselineMonitor = studio.raw;
      studio.edit(56, 4);
      final localUndo = studio.toneRevert!;
      await studio.revertTone(localUndo);
      expect(studio.raw, baselineMonitor);
      expect(studio.amp.live, isFalse);
      expect(() => studio.revertTone(plan), throwsStateError);
      expect(sent, isEmpty);
    },
  );

  test(
    'tone swap preserves other channels and the departing channel',
    () async {
      await studio.connection(true);
      final bank = studio.amp.bankDump;
      studio.edit(31, 42);
      studio.edit(56, 101);
      studio.edit(31, 84);
      studio.edit(56, 67);
      studio.edit(54, 0);
      studio.edit(9, 127);
      studio.revertTone(studio.toneRevert!);
      expect(studio.values[31], 0);
      expect(studio.values[9], 127);
      studio.revertTone(studio.toneRevert!);
      expect(studio.values[56], 67);
      expect(studio.values[54], 0);
      studio.revertTone(studio.toneRevert!);
      studio.edit(31, 42);
      expect(studio.values[56], 101);
      studio.edit(31, 84);
      expect(studio.values[56], 67);
      await studio.amp.refresh();
      expect(studio.values[56], 67);
      expect(studio.amp.bankDump, bank);
    },
  );

  test('preview displays the exact eight-bit delay like the faceplate', () {
    studio.app.loadRaw({...studio.raw, 4: 13});
    studio.edit(4, 127);
    expect(studio.toneRevert!.preview, 'Delay time  1360 ms → 118 ms');
    studio.revertTone(studio.toneRevert!);
    expect(studio.raw[4], 13);
    expect(studio.toneRevert!.preview, 'Delay time  118 ms → 1360 ms');
  });

  for (final simulated in [false, true]) {
    for (final (level, toggle) in [(1, 52), (28, 53), (29, 54)]) {
      test(
        'level $level movement groups level and switch (simulator $simulated)',
        () async {
          if (simulated) await studio.connection(true);
          studio.buffer.edit(toggle, 0);
          final initial = studio.values[level]!;
          studio.edit(level, initial);
          expect(studio.values[toggle], 0);
          expect(studio.toneRevert, isNull);
          studio.edit(level, 88);
          expect(studio.values[toggle], 127);
          expect(studio.toneRevert!.controls, unorderedEquals([level, toggle]));
          studio.revertTone(studio.toneRevert!);
          expect(studio.values[level], initial);
          expect(studio.values[toggle], 0);
          studio.revertTone(studio.toneRevert!);
          expect(studio.values[toggle], 127);
          studio.edit(level, 0);
          expect(studio.values[toggle], 0);
          if (simulated) {
            studio.amp.receive(Gm36Sysex.reportParameter(level, 120));
            expect(studio.values[toggle], 0);
          }
        },
      );
    }
  }

  test('compare distinguishes low-bit tone changes and packed type/rate', () {
    final baseline = studio.raw;
    final edited = {
      ...baseline,
      for (final id in [4, 21, 22, 23, 24, 25, 27, 28, 29, 56, 57])
        id: baseline[id]! ^ 1,
    };
    studio.app.loadRaw(edited);
    expect(studio.values[56], studio.preset.values[56]);
    expect(studio.changed, {4, 21, 22, 23, 24, 25, 27, 28, 29, 56, 57});
    studio.compare();
    expect(studio.raw, baseline);
    expect(studio.changed, contains(56));
    studio.compare();
    expect(studio.raw, edited);
    for (final (difference, ids) in [
      (1, {26}),
      (64, {12}),
      (65, {12, 26}),
    ]) {
      studio.app.loadRaw({...baseline, 12: baseline[12]! ^ difference});
      expect(studio.changed, ids);
    }
    studio.app.loadRaw(baseline);
    expect(studio.changed, isEmpty);
  });

  test(
    'APP compare is reversible and a newer edit cancels armed Store',
    () async {
      expect(studio.hardware, isFalse);
      expect(studio.switchMemory, throwsStateError);
      final baseline = studio.raw;
      await studio.rename(name: 'Café', author: 'Zoë');
      studio.edit(56, 106);
      expect(studio.changed, {56});
      final edited = studio.raw;
      studio.compare();
      expect(studio.raw, baseline);
      expect(studio.values[56], 64); // Blank GM36Remote slot starts at 50%.
      studio.compare();
      expect(studio.raw, edited);

      studio.arm();
      studio.edit(56, 1);
      expect(studio.storing, isFalse);
      final newer = studio.raw;
      expect(newer, isNot(edited));
      await studio.store(127);
      expect(studio.storing, isFalse);
      expect(studio.raw, newer);
      expect(studio.changed, isEmpty);
      final next = await open();
      addTearDown(next.dispose);
      expect(next.library.activePresetNumber, 127);
      expect(next.library.presets.first.toSysex(), baseline);
      final saved = next.library.presets.last;
      expect(saved.toSysex(), newer);
      expect(saved.name, 'Café');
      expect(saved.author, 'Zoë');
      expect(driver.writes, isEmpty);
    },
  );

  test(
    'APP to simulated AMP and back retains unedited eight-bit fields',
    () async {
      final raw = {
        ...gm36CcToSysex(gm36DefaultValues),
        4: 137,
        12: 231,
        56: 99,
      };
      await catalog.store(11, Gm36Preset.fromSysex(raw, name: 'Source'));
      studio.openLibrary();
      expect(studio.slot, 11);
      await studio.connection(true);
      expect(studio.hardware, isTrue);
      final baseline = studio.amp.bankDump!;
      studio.switchMemory();
      studio.arm();
      studio.switchMemory();
      await studio.store(125);
      expect(studio.slot, 125);
      expect(studio.amp.compare(baseline), [125]);
      expect(studio.amp.rawBank[125], raw);
      studio.edit(57, 100);
      final changed = studio.raw;
      expect(studio.changed, {57});
      studio.compare();
      expect(studio.raw, raw);
      studio.compare();
      studio.arm();
      studio.switchMemory();
      await studio.store(126);
      expect(studio.raw, changed);
      expect(catalog.library.presets[11].toSysex(), raw);
      expect(studio.amp.rawBank[125], raw);
      final next = await open();
      addTearDown(next.dispose);
      expect(next.library.presets[126].toSysex(), changed);
      expect(driver.writes, isEmpty);
    },
  );

  test(
    'Compare copies the stored tone and cancellation releases the snapshot',
    () async {
      final saved = studio.raw;
      studio.edit(21, 117);
      studio.compare();
      studio.arm();
      await studio.store(1);
      expect(studio.raw, saved);
      expect(studio.comparing, isFalse);
      studio.arm();
      studio.arm();
      expect(studio.storing, isFalse);
      studio.edit(21, 121);
      await studio.store(2);
      expect(studio.values[21], 121);
      studio.arm();
      await studio.connection(true);
      expect(studio.storing, isFalse);
      studio.arm();
      await studio.connection(false);
      expect(studio.hardware, isFalse);
      expect(studio.storing, isFalse);
      expect(studio.slot, 2);
      expect(driver.writes, isEmpty);
    },
  );

  test(
    'local backup captures committed APP memory and rejects edits',
    () async {
      await studio.rename(name: 'Before backup');
      final saved = studio.original!;
      studio.edit(21, 2);
      await studio.backup();
      expect(catalog.index, 0);
      expect(catalog.items, hasLength(2));
      expect(catalog.dumpAt(1), isNull);
      expect(catalog.items[1].presets.first.toSysex(), saved);
      await catalog.select(1);
      studio.openLibrary();
      expect(catalog.locked, isTrue);
      await expectLater(studio.rename(name: 'Blocked'), throwsStateError);
      await expectLater(studio.store(2), throwsStateError);
      expect(studio.preset.name, 'Before backup');
      expect(studio.raw, saved);
      expect(driver.writes, isEmpty);
    },
  );

  test(
    'back up simulator, reopen protected bytes, compare and restore',
    () async {
      await studio.connection(true);
      studio.edit(56, 123);
      await studio.store(1);
      final before = studio.amp.bankDump!;
      studio.edit(56, 69);
      await studio.backup();
      expect(catalog.index, 0);
      expect(catalog.dumpAt(1), before);
      expect(catalog.items[1].readOnly, isTrue);
      expect(catalog.items[1].presets[1].values[56], 123);
      await studio.store(1);
      studio.edit(21, 7);
      await studio.store(127);
      expect(studio.amp.compare(before), [1, 127]);
      await catalog.open();
      await catalog.select(1);
      studio.openLibrary();
      final restore = studio.transferData;
      expect(restore, before);
      expect(studio.amp.compare(restore), [1, 127]);
      studio.amp.restore(restore);
      expect(studio.amp.compare(restore), isEmpty);
      expect(studio.amp.bankDump, before);
      expect(studio.amp.bank[1]![56], 123);
      expect(catalog.dump, before);
      expect(driver.writes, isEmpty);
    },
  );

  test(
    'global EQ retains only presence and resonance across APP selections',
    () async {
      studio.globalEq = true;
      studio.edit(24, 7);
      studio.edit(25, 96);
      studio.edit(21, 10);
      studio.select(22);
      expect(studio.values[21], gm36DefaultValues[21]);
      expect(studio.values[24], 7);
      expect(studio.values[25], 96);
      expect(studio.changed, isEmpty);
      studio.edit(21, 19);
      expect(studio.changed, {21});
      studio.globalEq = false;
      expect(studio.changed, {21, 24, 25});
      studio.select(23);
      expect(studio.changed, isEmpty);
      expect(driver.writes, isEmpty);
    },
  );

  test(
    'unclassified route permits only requested reads and local copies',
    () async {
      final remote = Gm36Simulator();
      driver.onWrite = (request) {
        expect(Gm36Sysex.isReadRequest(request), isTrue);
        driver.sources.add((id: 'A', bytes: remote.exchange(request)));
      };
      await studio.midi.refresh();
      await studio.midi.connect('A', 'A');
      expect(studio.hardware, isTrue);
      expect(studio.amp.simulated, isFalse);
      expect(driver.writes, isEmpty);
      expect(studio.arm, throwsStateError);
      expect(studio.compare, throwsStateError);
      expect(() => studio.select(6), throwsStateError);
      await studio.backup();
      expect(driver.writes.map((event) => event.bytes), [
        Gm36Sysex.requestBank(),
        Gm36Sysex.requestBank(),
      ]);
      studio.select(6);
      final source = studio.raw;
      await expectLater(studio.store(4), throwsStateError);
      await expectLater(studio.rename(name: 'Blocked'), throwsStateError);
      expect(() => studio.amp.restore(studio.transferData), throwsStateError);
      studio.arm();
      studio.switchMemory();
      await studio.store(4);
      expect(catalog.library.presets[4].toSysex(), source);
      expect(driver.writes, hasLength(2));
      await studio.midi.disconnect();
      expect(studio.hardware, isFalse);
      expect(studio.amp.connected, isFalse);
      expect(driver.opened, isEmpty);
    },
  );

  test(
    'APP transfer includes every raw slot and excludes unsaved edits',
    () async {
      final seed = gm36CcToSysex(gm36DefaultValues);
      final tones = List.generate(
        128,
        (i) => Gm36Preset.fromSysex({
          ...seed,
          56: 255 - i,
          4: i * 2 + 1,
          12: i + 97,
          30: (i % 5) * 31,
          31: (i % 4) * 42,
        }),
      );
      await catalog.add(Gm36Library(name: 'Transport fixture', presets: tones));
      studio.openLibrary();
      studio.edit(4, 105);
      final bank = studio.transferData;
      await studio.connection(true);
      studio.amp.restore(bank);
      for (final (index, tone) in tones.indexed) {
        expect(
          studio.amp.rawBank[index],
          tone.toSysex(),
          reason: 'slot $index',
        );
      }
      expect(studio.amp.compare(studio.transferData), isEmpty);
      expect(studio.app.values[4], 105);
      expect(driver.writes, isEmpty);
    },
  );

  test(
    'different reads keep the last verified catalog and session backup',
    () async {
      final device = Gm36Simulator();
      driver.onWrite = (request) {
        expect(request, Gm36Sysex.requestBank());
        if (driver.writes.length == 4) {
          device.exchange(Gm36Midi.control(1, 56, 91));
          device.store(127);
        }
        driver.sources.add((id: 'A', bytes: device.exchange(request)));
      };
      await studio.midi.refresh();
      await studio.midi.connect('A', 'A');
      await studio.backup();
      final first = catalog.dumpAt(1)!;
      await expectLater(studio.backup(), throwsStateError);
      expect(driver.writes, hasLength(4));
      expect(studio.amp.error, contains('reads differ'));
      expect(studio.amp.bankDump, first);
      expect(catalog.items, hasLength(2));
      final next = await open();
      addTearDown(next.dispose);
      expect(next.items, hasLength(2));
      expect(next.dumpAt(1), first);
    },
  );

  test(
    'concurrent APP change refuses stale save without discarding the source',
    () async {
      final other = await open();
      addTearDown(other.dispose);
      studio.edit(56, 117);
      studio.arm();
      await other.store(18, emptyGm36Preset().copyWith(name: 'Other window'));
      await expectLater(studio.store(18), throwsStateError);
      expect(studio.storing, isTrue);
      expect(studio.slot, 0);
      expect(studio.values[56], 117);
      final next = await open();
      addTearDown(next.dispose);
      expect(next.library.presets[18].name, 'Other window');
      expect(driver.writes, isEmpty);
    },
  );

  test('Store completion keeps a newer edit, selection or memory', () async {
    studio.edit(56, 30);
    final saved = studio.store(7);
    studio.edit(56, 90);
    await saved;
    expect(catalog.library.presets[7].values[56], 30);
    expect(studio.slot, 0);
    expect(studio.values[56], 90);
    expect(studio.toneRevert, isNotNull);
    final moved = studio.store(8);
    studio.select(20);
    await moved;
    expect(studio.slot, 20);
    expect(catalog.library.presets[8].values[56], 90);
    expect(driver.writes, isEmpty);
  });

  test('Global EQ preserves all native steps and can be reverted', () async {
    studio.globalEq = true;
    final target = catalog.library.presets[7].toSysex();
    for (var raw = 0; raw < 256; raw++) {
      studio.app.loadRaw({...studio.raw, 24: raw, 25: 255 - raw});
      studio.select(7);
      expect(studio.raw[24], raw);
      expect(studio.raw[25], 255 - raw);
      if (target[24] != raw || target[25] != 255 - raw) {
        await studio.revertTone(studio.toneRevert!);
        expect(studio.raw, target);
        await studio.revertTone(studio.toneRevert!);
        expect(studio.raw[24], raw);
        expect(studio.raw[25], 255 - raw);
      }
    }
    await catalog.store(8, Gm36Preset.fromSysex({...target, 24: 101, 25: 214}));
    studio.app.loadRaw({...studio.raw, 24: 100, 25: 215});
    studio.select(8);
    await studio.store(8);
    expect(studio.preset.toSysex()[24], 100);
    expect(studio.preset.toSysex()[25], 215);
    await studio.connection(true);
    studio.amp.loadRaw({...studio.raw, 24: 103, 25: 212});
    studio.select(9);
    expect(studio.raw[24], 103);
    expect(studio.raw[25], 212);
    expect(driver.writes, isEmpty);
  });
}
