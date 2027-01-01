import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/amp/gm36.dart';
import 'package:openmeister36/midi/transport.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart';
import 'package:openmeister36/session/gm36_session.dart';
import 'package:openmeister36/session/gm36_simulator.dart';

import 'support/fake_midi_driver.dart';

void main() {
  late Gm36Session amp;
  late Gm36Simulator model;
  setUp(() {
    amp = Gm36Session(timeout: const Duration(milliseconds: 100));
    model = Gm36Simulator();
  });
  tearDown(() => amp.dispose());

  test('All 16 GM36 Remote mute masks leave preset data unchanged', () async {
    amp.simulate();
    for (final id in [1, 28, 29]) {
      amp.edit(id, 80);
    }
    final raw = amp.rawValues;
    final bank = amp.bankDump!;
    for (var mask = 0; mask < 16; mask++) {
      amp.edit(9, mask & 1 == 0 ? 0 : 127);
      amp.edit(52, mask & 2 == 0 ? 127 : 0);
      amp.edit(53, mask & 4 == 0 ? 127 : 0);
      amp.edit(54, mask & 8 == 0 ? 127 : 0);
      await amp.requestConfig();
      expect(amp.config!.bytes[1], mask);
      expect(amp.reportedMute, mask & 1 != 0);
      expect(amp.values[52], mask & 2 == 0 ? 127 : 0);
      expect(amp.values[53], mask & 4 == 0 ? 127 : 0);
      expect(amp.values[54], mask & 8 == 0 ? 127 : 0);
      expect(amp.rawValues, raw);
    }
    await amp.requestBank();
    expect(amp.bankDump, bank);
    amp.loadRaw(raw);
    expect(amp.values[9], 127);
    await amp.requestConfig();
    expect(amp.config!.bytes[1], 1);
    amp.load({...amp.values, 9: 0, 54: 0});
    expect(amp.values[9], 127);
    await amp.requestConfig();
    expect(amp.config!.bytes[1], 9);
    amp.store(42);
    amp.select(42);
    await amp.requestConfig();
    expect(amp.config!.bytes[1], 1);
    expect(amp.rawBank[42], raw);
  });

  test(
    'simulated recall covers all 128 slots and every chart control',
    () async {
      amp.simulate();
      expect(amp.bankDump, hasLength(4108));
      expect(amp.bankDump![7], 6);
      await amp.readMatchingBank();
      expect(amp.bankDump, Gm36Session.encodeBank(amp.rawBank.values.toList()));
      for (var slot = 0; slot < 128; slot++) {
        amp.select(slot);
        expect(amp.slot, slot);
        expect(amp.values[56], slot);
        expect(amp.values, amp.bank[slot]);
        expect(amp.rawValues, amp.rawBank[slot]);
      }
      for (final p in gm36Parameters) {
        for (final value in [0, 127]) {
          amp.edit(p.cc, value);
          expect(
            p.indexFor(amp.values[p.cc]!),
            p.indexFor(value),
            reason: p.id,
          );
        }
      }
      expect(gm36ByCc[30]!.display(amp.values[30]!), '36 W');
      expect(amp.error, isNull);
      expect(() => amp.edit(80, 127), throwsArgumentError);
      expect(() => amp.select(128), throwsRangeError);
      expect(() => amp.values[56] = 1, throwsUnsupportedError);
      expect(() => amp.bank[0]![56] = 1, throwsUnsupportedError);
    },
  );

  test(
    'synthetic channels retain independent gain, shared effects and bypasses',
    () async {
      amp.simulate();
      amp.edit(56, 112);
      amp.edit(64, 127);
      amp.edit(31, 42);
      amp.edit(56, 23);
      amp.edit(29, 106);
      amp.edit(54, 0);
      amp.edit(31, 0);
      expect(amp.values[56], 112);
      expect(amp.values[64], 127);
      expect(amp.values[29], 106);
      expect(amp.values[54], 0);
      await amp.requestConfig();
      expect(amp.config?.reverbMuted, isTrue);
      amp.edit(31, 42);
      expect(amp.values[56], 23);
    },
  );

  test(
    'unknown bytes survive store and restore, foreign frames fail closed',
    () {
      amp.simulate();
      final original = amp.bankDump!;
      final records = Gm36Sysex.decode(original).bank.toList();
      records[0] = GmPreset.fromBytes(
        records.first.bytes.toList()
          ..[26] = 66
          ..[1] = 1,
      );
      final edited = Gm36Sysex.reportBank(records);
      amp.restore(edited);
      expect(amp.compare(original), [0]);
      amp.edit(21, 112);
      amp.store(0);
      expect(amp.rawBank[0]![56], 1);
      expect(Gm36Sysex.decode(amp.bankDump!).bank.first.bytes[26], 66);
      final before = amp.bankDump!;
      expect(
        () => amp.restore(GmSysex.reportBank(records)),
        throwsFormatException,
      );
      expect(
        () => amp.restore(edited.toList()..[100] ^= 1),
        throwsFormatException,
      );
      expect(amp.bankDump, before);
      amp.restore(original);
      expect(amp.bankDump, original);
      expect(() => GmSysex.decode(amp.bankDump!), throwsFormatException);
    },
  );

  test(
    'explicit GM36 route issues four read requests, blocks all live outputs',
    () async {
      final driver = FakeMidiDriver();
      final transport = MidiTransport.gm36(driver: driver);
      final sub = transport.messages.listen(amp.receive);
      addTearDown(() async {
        await sub.cancel();
        transport.dispose();
        await driver.sources.close();
        await driver.setup.close();
      });
      await transport.refresh();
      await transport.connect('A', 'A');
      driver.onWrite = (request) {
        expect(Gm36Sysex.isReadRequest(request), isTrue);
        driver.sources.add((id: 'A', bytes: request));
        driver.sources.add((id: 'A', bytes: model.exchange(request)));
      };
      amp.connect(transport.send);
      expect(driver.writes, isEmpty);
      await Future.wait([
        amp.requestConfig(),
        amp.refresh(),
        amp.readMatchingBank(),
      ]);
      expect(amp.error, isNull);
      expect(amp.config?.omni, isTrue);
      expect(amp.panelCurrent, isTrue);
      expect(amp.bank, hasLength(128));
      amp.select(56);
      expect(amp.values[56], 56);
      expect(amp.panelCurrent, isFalse);
      amp.edit(30, 124);
      amp.edit(56, 99);
      amp.load({21: 33});
      expect(() => amp.store(1), throwsStateError);
      expect(() => amp.restore(amp.bankDump!), throwsStateError);
      await expectLater(
        transport.send(GmSysex.requestConfig()),
        throwsStateError,
      );
      await expectLater(transport.send([0xc0, 1]), throwsStateError);
      await expectLater(transport.sendControl([0xb0, 56, 1]), throwsStateError);
      expect(
        () => transport.prepareWrite([
          [0xc0, 1],
        ]),
        throwsStateError,
      );
      expect(driver.writes.map((m) => m.bytes), [
        Gm36Sysex.requestConfig(),
        Gm36Sysex.requestEditBuffer(),
        Gm36Sysex.requestBank(),
        Gm36Sysex.requestBank(),
      ]);
    },
  );

  test(
    'unknown channel/system traffic cannot contaminate the selected panel',
    () {
      amp.connect((_) async => fail('Unexpected send'));
      amp.channel = 11;
      amp.receive([0xb0, 56, 100]);
      expect(amp.values[56], gm36DefaultValues[56]);
      amp.receive([0xba, 56, 77]);
      expect(amp.values[56], 77);
      amp.receive(GmSysex.reportParameter(56, 177));
      expect(amp.values[56], 77);
      amp.receive(Gm36Sysex.reportParameter(57, 249));
      expect(amp.rawValues[57], 249);
      expect(amp.values[57], 124);
      amp.receive(Gm36Sysex.reportParameter(30, 95));
      expect(amp.rawValues[30], 93);
      amp.receive(Gm36Sysex.reportParameter(30, 127));
      expect(amp.rawValues[30], 124);
      amp.omni = true;
      amp.receive([0xc1, 7]);
      amp.receive(
        Gm36Sysex.reportPreset(
          66,
          GmPreset.fromValues(amp.rawValues),
          editBuffer: true,
        ),
      );
      expect(amp.slot, 7);
      expect(amp.hasPanel, isTrue);
      amp.receive([
        0xf0,
        0x7e,
        0,
        6,
        2,
        0,
        0x20,
        0x44,
        0x10,
        0,
        6,
        0,
        ...'1.00'.codeUnits,
        0xf7,
      ]);
      expect(amp.identity?.firmware, '1.00');
    },
  );

  test('mismatch never replaces a previously captured bank', () async {
    var count = 0;
    amp.connect((request) async {
      count++;
      if (count == 3) {
        model.exchange([0xb0, 56, 77]);
        model.store(0);
      }
      amp.receive(model.exchange(request));
    });
    await amp.requestBank();
    final before = amp.bankDump!;
    final failed = amp.readMatchingBank();
    final queued = amp.refresh();
    await expectLater(failed, throwsStateError);
    await queued;
    expect(amp.bankDump, before);
    expect(amp.reading, isFalse);
    await amp.readMatchingBank();
    expect(amp.compare(before), [0]);
  });

  test(
    'missing second response, malformed and foreign frames cannot verify',
    () async {
      var count = 0;
      amp.connect((request) async {
        if (++count == 1) {
          amp.receive(model.exchange(request));
        } else {
          amp.receive(
            GmSysex.reportBank(Gm36Sysex.decode(model.exchange(request)).bank),
          );
          amp.receive(model.exchange(request).toList()..[200] ^= 1);
        }
      });
      await expectLater(amp.readMatchingBank(), throwsStateError);
      expect(amp.error, isNotNull);
      expect(amp.bankDump, isNull);
      expect(amp.busy, isFalse);
    },
  );

  test('disconnect cancels queued reads and incomplete verification', () async {
    final sent = <List<int>>[];
    final gate = Completer<void>();
    amp.connect((request) async {
      sent.add(request);
      amp.receive(model.exchange(request));
      await gate.future;
    });
    final pending = amp.readMatchingBank();
    final queued = amp.requestConfig();
    amp.disconnect();
    amp.connect((_) async => fail('Reads must not migrate'));
    gate.complete();
    await expectLater(pending, throwsStateError);
    await queued;
    expect(sent, [Gm36Sysex.requestBank()]);
    expect(amp.bankDump, isNull);
    expect(amp.error, isNull);
  });

  test(
    'a new route cannot present the previous endpoint as its current tone',
    () async {
      amp.simulate();
      amp.select(127);
      amp.connect((request) async => amp.receive(model.exchange(request)));
      expect(amp.hasPanel, isFalse);
      expect(amp.values[56], gm36DefaultValues[56]);
      expect(amp.bankDump, isNull);
      await amp.readMatchingBank();
      expect(amp.values, amp.bank[0]);
      expect(amp.hasPanel, isFalse);
      await amp.refresh();
      expect(amp.hasPanel, isTrue);
      amp.edit(56, 72);
      await amp.requestBank();
      expect(amp.values[56], 72);
      expect(amp.hasPanel, isFalse);
    },
  );
}
