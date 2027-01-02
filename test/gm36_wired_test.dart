import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/midi/live_controllers.dart';
import 'package:openmeister36/midi/transport.dart';
import 'package:openmeister36/midi/wmi.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart';
import 'package:openmeister36/protocol/transfer.dart';

import 'support/fake_midi_driver.dart';

class _Driver extends FakeMidiDriver {
  String name = 'Test port';
  @override
  Future<List<MidiPort>> discover() async => [
    for (final id in ['A', 'B'])
      MidiPort(
        id,
        name,
        canSend: true,
        canReceive: true,
        wired: true,
        connected: opened.contains(id),
      ),
  ];

  void receive(List<int> bytes) => sources.add((id: 'A', bytes: bytes));
}

class _Link implements WmiLink {
  final incoming = StreamController<List<int>>.broadcast();
  final requests = <List<int>>[];
  @override
  Stream<List<int>> get messages => incoming.stream;
  @override
  Future<void> write(List<int> bytes) async => requests.add(bytes);
  @override
  void close() {}
}

void main() {
  late _Driver driver;
  late MidiTransport midi;
  final original = GmPreset.fromBytes(List.filled(32, 0));
  final config = Gm36Sysex.reportConfig([0, 0, 0, 1]);
  final panel = Gm36Sysex.reportPreset(0, original, editBuffer: true);

  setUp(() {
    driver = _Driver();
    midi = MidiTransport.gm36(driver: driver);
  });
  tearDown(() async {
    midi.dispose();
    await driver.sources.close();
    await driver.setup.close();
  });

  Future<void> connect({String destination = 'A'}) async {
    await midi.refresh();
    await midi.connect('A', destination);
  }

  Future<void> read([List<int>? settings]) async {
    await midi.send(Gm36Sysex.requestEditBuffer());
    driver.receive(panel);
    await midi.send(Gm36Sysex.requestConfig());
    driver.receive(settings ?? config);
  }

  group('Optional startup firmware request', () {
    final identity = [
      240,
      126,
      0,
      6,
      2,
      0,
      32,
      68,
      16,
      0,
      6,
      0,
      ...'1.00'.codeUnits,
      247,
    ];

    setUp(() {
      midi.dispose();
      midi = MidiTransport.gm36(driver: driver, queryFirmware: true);
    });

    test('Only the first panel triggers a query and neither reply replaces settings', () async {
      await connect();
      expect(driver.writes, isEmpty);
      await expectLater(midi.send(Gm36Identity.request()), throwsStateError);
      driver.onWrite = (bytes) {
        if (Gm36Identity.isRequest(bytes)) driver.receive(identity);
      };
      await midi.send(Gm36Sysex.requestEditBuffer());
      expect(midi.verifiedIdentity, isNull);
      expect(midi.allowsLive, isFalse);
      driver.receive(panel);
      expect(midi.verifiedModel, isFalse);
      await midi.send(Gm36Sysex.requestConfig());
      driver.receive(config);
      expect(midi.verifiedIdentity?.firmware, '1.00');
      await read();
      expect(midi.verifiedIdentity?.firmware, '1.00');
      expect(driver.writes.map((w) => w.bytes), [
        Gm36Identity.request(),
        Gm36Sysex.requestEditBuffer(),
        Gm36Sysex.requestConfig(),
        Gm36Sysex.requestEditBuffer(),
        Gm36Sysex.requestConfig(),
      ]);
    });

    test('Member 05 requires a solicited reply on the same route', () async {
      await connect();
      final appIdentity = [...identity]..[10] = 5;
      driver.onWrite = (bytes) {
        if (Gm36Identity.isRequest(bytes)) driver.receive(appIdentity);
      };
      await read();
      expect(midi.verifiedIdentity?.supportsGlobalSoak, isTrue);
      driver.setup.add(null);
      expect(midi.verifiedIdentity, isNull);
      await midi.disconnect();
      driver.onWrite = null;
      await connect();
      driver.receive(appIdentity);
      await read();
      expect(midi.verifiedIdentity, isNull);
    });

    test('No firmware response is required for a valid pair', () async {
      await connect();
      await read();
      expect(midi.verifiedModel, isTrue);
      expect(midi.verifiedIdentity, isNull);
      expect(driver.writes.first.bytes, Gm36Identity.request());
      await midi.disconnect();
      await connect();
      await read();
      expect(
        driver.writes.where((w) => Gm36Identity.isRequest(w.bytes)),
        hasLength(2),
      );
    });

    test('Duplicate responders revoke Live until a new connection', () async {
      await connect();
      driver.onWrite = (bytes) {
        if (Gm36Identity.isRequest(bytes)) driver.receive(identity);
      };
      await read();
      final grant = midi.beginLive(channel: 1);
      driver.receive(identity);
      expect(grant.active, isFalse);
      expect(midi.verifiedIdentity, isNull);
      await read();
      expect(midi.allowsLive, isFalse);
      await midi.disconnect();
      await connect();
      await read();
      expect(midi.allowsLive, isTrue);
    });

    test(
      'Foreign identity during handoff prevents completing qualification',
      () async {
        await connect();
        driver.onWrite = (_) => driver.receive([...identity]..[10] = 9);
        await expectLater(
          midi.send(Gm36Sysex.requestEditBuffer()),
          throwsStateError,
        );
        expect(driver.writes.single.bytes, Gm36Identity.request());
        expect(midi.identityIssue, 'Unexpected model reply');
        expect(midi.verifiedModel, isFalse);
      },
    );

    test(
      'A panel arriving before its request cannot count as a response',
      () async {
        await connect();
        driver.onWrite = (_) => driver.receive(panel);
        await expectLater(
          midi.send(Gm36Sysex.requestEditBuffer()),
          throwsStateError,
        );
        expect(midi.checkingIdentity, isFalse);
        expect(midi.allowsStore, isFalse);
      },
    );

    test(
      'Disconnect during firmware handoff cannot move a read to a new port',
      () async {
        await connect();
        final gate = Completer<void>();
        driver.onWrite = (_) => gate.future;
        final pending = expectLater(
          midi.send(Gm36Sysex.requestEditBuffer()),
          throwsStateError,
        );
        await midi.disconnect();
        await connect();
        gate.complete();
        await pending;
        expect(driver.writes.single.bytes, Gm36Identity.request());
        expect(midi.verifiedModel, isFalse);
      },
    );

    test('Split MIDI paths never receive a universal query', () async {
      await connect(destination: 'B');
      await read();
      expect(driver.writes.map((w) => w.bytes), [
        Gm36Sysex.requestEditBuffer(),
        Gm36Sysex.requestConfig(),
      ]);
      expect(midi.verifiedModel, isFalse);
    });
  });

  test(
    'Only requested GM36 replies and completed handoffs qualify a route',
    () async {
      await connect();
      driver.receive(panel);
      driver.receive(config);
      expect(midi.allowsLive, isFalse);
      await midi.send(Gm36Sysex.requestEditBuffer());
      driver.receive(panel);
      driver.receive(config);
      expect(midi.verifiedModel, isFalse);
      final handoff = Completer<void>();
      driver.onWrite = (bytes) {
        if (bytes[9] == 0x10) {
          driver.receive(config);
          return handoff.future;
        }
      };
      await midi.send(Gm36Sysex.requestEditBuffer());
      driver.receive(panel);
      final pending = midi.send(Gm36Sysex.requestConfig());
      expect(midi.verifiedModel, isFalse);
      handoff.complete();
      await pending;
      expect(midi.verifiedModel, isTrue);
      expect(midi.verifiedIdentity, isNull);
      expect(driver.writes, hasLength(3));
      driver.receive(GmSysex.reportConfig([0, 0, 0, 1]));
      expect(midi.verifiedModel, isFalse);
    },
  );

  test(
    'Learn, unknown fields and unsolicited slot reports revoke grants',
    () async {
      await connect();
      for (final status in [
        [0, 0, 1, 1],
        [0, 0, 64, 1],
        [0, 0, 16, 1],
        [0, 0, 0, 9],
        [0, 0, 0, 64],
      ]) {
        await read(Gm36Sysex.reportConfig(status));
        expect(midi.allowsLive, isFalse);
        expect(midi.allowsStore, isFalse);
        expect(midi.allowsPower, isFalse);
        expect(midi.allowsSetup, isFalse);
        expect(midi.allowsMute, isFalse);
      }
      await read();
      final live = midi.beginLive(channel: 1);
      driver.receive(Gm36Sysex.reportPreset(44, original));
      expect(live.active, isFalse);
      expect(midi.verifiedModel, isFalse);
    },
  );

  test('A held draft, interrupted verification or receiver change bars stale commands', () async {
    await connect();
    await read();
    final draft = midi.prepareWrite([
      [0xb0, 20, 60],
    ]);
    midi.holdDraft(true);
    expect(midi.allowsLive, isFalse);
    midi.holdDraft(false);
    expect(draft.authorize, throwsStateError);
    final pedal = midi.prepareWrite([
      [0xb0, 20, 60],
    ]).authorize();
    driver.receive(Gm36Sysex.reportConfig([1, 0, 0, 1]));
    driver.receive(config);
    await expectLater(pedal.send([0xb0, 20, 60]), throwsStateError);
    await midi.send(Gm36Sysex.requestEditBuffer());
    driver.receive(panel);
    await expectLater(midi.send(Gm36Sysex.requestBank()), throwsStateError);
    expect(midi.checkingIdentity, isFalse);
    expect(midi.verifiedModel, isFalse);
  });

  test(
    'Loss of speaker indication during recall preflight prevents dispatch',
    () async {
      await connect();
      await read();
      final permit = midi.prepareWrite([
        [0xc0, 3],
      ]).authorize();
      await permit.exchange(Gm36Sysex.requestConfig());
      driver.receive(Gm36Sysex.reportConfig([0, 0, 0, 0]));
      await expectLater(permit.send([0xc0, 3]), throwsStateError);
      expect(midi.verifiedModel, isFalse);
      expect(
        driver.writes.every((e) => Gm36Sysex.isReadRequest(e.bytes)),
        isTrue,
      );
    },
  );

  testWidgets('Settings reply deadline prevents late verification', (
    tester,
  ) async {
    await connect();
    await midi.send(Gm36Sysex.requestEditBuffer());
    driver.receive(panel);
    await midi.send(Gm36Sysex.requestConfig());
    await tester.pump(const Duration(seconds: 8));
    driver.receive(config);
    expect(midi.checkingIdentity, isFalse);
    expect(midi.verifiedModel, isFalse);
    await midi.disconnect();
  });

  test('A split pair cannot qualify even with two GM36 responses', () async {
    await connect(destination: 'B');
    await read();
    expect(midi.verifiedModel, isFalse);
    expect(
      () => midi.beginLive(channel: 1, allowWireless: true),
      throwsStateError,
    );
    expect(midi.allowsStore, isFalse);
  });

  test(
    'Live has exactly 21 controllers, bound to the confirmed receiver',
    () async {
      await connect();
      await read();
      expect(() => midi.beginLive(channel: 2), throwsStateError);
      final grant = midi.beginLive(channel: 1);
      expect(liveControllers, hasLength(21));
      for (final cc in liveControllers) {
        await grant.send([0xb0, cc, 64]);
      }
      expect(driver.writes, hasLength(23));
      await expectLater(grant.send([0xb0, 9, 127]), throwsStateError);
      expect(grant.active, isFalse);
      final replacement = midi.beginLive(channel: 1);
      final hold = Completer<void>();
      driver.onWrite = (_) => hold.future;
      final first = expectLater(
        replacement.send([0xb0, 56, 5]),
        throwsStateError,
      );
      final queued = expectLater(
        replacement.send([0xb0, 56, 6]),
        throwsStateError,
      );
      driver.setup.add(null);
      expect(midi.verifiedModel, isFalse);
      hold.complete();
      await Future.wait([first, queued]);
      expect(driver.writes, hasLength(24));
    },
  );

  test('Exact one-shot pedals, mute and separate setup fields only', () async {
    await connect();
    await read();
    final baseline = Gm36Sysex.decode(config).config;
    for (final bytes in [
      [0xb0, 7, 119],
      [0xb0, 20, 127],
      [0xb0, 9, 127],
      [0xb0, 9, 0],
      Gm36Sysex.writeConfig(baseline, globalEq: true),
      Gm36Sysex.writeConfig(baseline, midiChannel: 2, omni: true),
    ]) {
      final permit = midi.prepareWrite([bytes]).authorize();
      await permit.send(bytes);
      expect(driver.writes.last.bytes, bytes);
      await expectLater(permit.send(bytes), throwsStateError);
    }
    for (final denied in [
      [0xb0, 9, 1],
      [0xb1, 7, 1],
      [0xb0, 80, 127],
      [0xb0, 30, 127],
      [0xc1, 50],
      Gm36Sysex.writeConfig(baseline, midiChannel: 2, globalEq: true),
      Gm36Sysex.writeParameter(56, 12),
      Gm36Sysex.writeEditBuffer(original),
    ]) {
      expect(
        () => midi.prepareWrite([denied]),
        throwsA(anyOf(isA<StateError>(), isA<FormatException>())),
      );
    }
    final stale = midi.prepareWrite([
      [0xb0, 7, 80],
    ]);
    driver.receive([0xb0, 80, 127]);
    expect(stale.authorize, throwsStateError);
    expect(midi.storeArmed, isTrue);
  });

  test(
    'PC and CC30 need a fresh config, scoped panels and final status',
    () async {
      await connect();
      await read();
      for (final message in [
        [0xc0, 7],
        [0xb0, 30, 62],
      ]) {
        final permit = midi.prepareWrite([message]).authorize();
        await permit.exchange(Gm36Sysex.requestConfig());
        driver.receive(config);
        await permit.send(message);
        final preset = GmPreset.fromValues({
          ...original.values,
          30: message.length == 2 ? 0 : 62,
        });
        for (var i = 0; i < (message.length == 2 ? 2 : 1); i++) {
          await permit.exchange(Gm36Sysex.requestEditBuffer());
          driver.receive(Gm36Sysex.reportPreset(7, preset, editBuffer: true));
        }
        await permit.exchange(Gm36Sysex.requestConfig());
        driver.receive(config);
        expect(permit.active, isTrue);
        permit.close();
        expect(midi.verifiedModel, isTrue);
      }
      final skipped = midi.prepareWrite([
        [0xc0, 3],
      ]).authorize();
      await expectLater(skipped.send([0xc0, 3]), throwsStateError);
      expect(midi.verifiedModel, isFalse);
      await read(Gm36Sysex.reportConfig([0, 0, 0, 0]));
      expect(midi.allowsRecall, isFalse);
      expect(midi.allowsPower, isFalse);
      expect(midi.allowsSpeakerOff, isTrue);
    },
  );

  test(
    'Raw Store needs paired bank, recheck, same slot and unchanged soak',
    () async {
      await connect();
      await read();
      final bank = Gm36Sysex.reportBank(List.filled(128, original));
      final changed = GmPreset.fromValues({...original.values, 56: 32});
      final store = Gm36Sysex.writePreset(3, changed);
      final changedPower = Gm36Sysex.writePreset(
        3,
        GmPreset.fromValues({...changed.values, 30: 31}),
      );
      for (var i = 0; i < 2; i++) {
        expect(() => midi.prepareWrite([store]), throwsStateError);
        await midi.send(Gm36Sysex.requestBank());
        driver.receive(bank);
      }
      expect(() => midi.prepareWrite([changedPower]), throwsStateError);
      final permit = midi.prepareWrite([store]).authorize();
      await permit.exchange(Gm36Sysex.requestBank());
      driver.receive(bank);
      await permit.exchange(Gm36Sysex.requestPreset(3));
      driver.receive(Gm36Sysex.reportPreset(3, original));
      await permit.exchange(store);
      driver.receive(Gm36Sysex.reportAck(true));
      await permit.exchange(Gm36Sysex.requestPreset(3));
      driver.receive(Gm36Sysex.reportPreset(3, changed));
      expect(permit.active, isTrue);
      permit.close();
      expect(() => midi.prepareWrite([store]), throwsStateError);
    },
  );

  group('Reviewed stored power', () {
    const slot = 3;
    final records = List.filled(128, original);
    final before = Gm36Sysex.reportBank(records);
    final changed = GmPreset.fromValues({...original.values, 30: 124});
    final target = Gm36Sysex.reportBank(records.toList()..[slot] = changed);
    final plan = TransferPlan(before: before, target: target, slot: slot);

    Future<void> pair() async {
      await connect();
      await read();
      for (var i = 0; i < 2; i++) {
        expect(() => midi.prepareTransfer(plan), throwsStateError);
        await midi.send(Gm36Sysex.requestBank());
        driver.receive(before);
      }
    }

    test(
      'the whole baseline must match even for a single destination',
      () async {
        await pair();
        final different = Gm36Sysex.reportBank(
          records.toList()..[90] = changed,
        );
        final stale = TransferPlan(
          before: different,
          target: target,
          slot: slot,
        );
        // Both plans request identical writes. An untouched slot has drifted.
        expect(stale.messages, plan.messages);
        expect(() => midi.prepareTransfer(stale), throwsStateError);
        expect(() => midi.prepareWrite(plan.messages), throwsStateError);
        final proposal = midi.prepareTransfer(plan);
        expect(proposal.messages, plan.messages);
        proposal.cancel();
        expect(proposal.authorize, throwsStateError);
        expect(
          driver.writes.every((w) => Gm36Sysex.isReadRequest(w.bytes)),
          isTrue,
        );
      },
    );

    test('reviewed power never authorizes a reserved-bit change', () async {
      await pair();
      final opaque = GmPreset.fromBytes(changed.bytes.toList()..[30] ^= 0x40);
      final conflicted = TransferPlan(
        before: before,
        target: Gm36Sysex.reportBank(records.toList()..[slot] = opaque),
      );
      expect(conflicted.powerChanges, plan.powerChanges);
      expect(conflicted.changesOpaque, isTrue);
      expect(() => midi.prepareTransfer(conflicted), throwsStateError);
      expect(
        driver.writes.every((w) => Gm36Sysex.isReadRequest(w.bytes)),
        isTrue,
      );
    });

    for (final (label, substitution) in [
      ('a live CC30', Gm36Midi.control(1, 30, 124)),
      ('another slot', Gm36Sysex.writePreset(slot + 1, changed)),
      (
        'another power',
        Gm36Sysex.writePreset(
          slot,
          GmPreset.fromValues({...original.values, 30: 93}),
        ),
      ),
    ]) {
      test('a reviewed record cannot be exchanged for $label', () async {
        await pair();
        final permit = midi.prepareTransfer(plan).authorize();
        await permit.exchange(Gm36Sysex.requestBank());
        driver.receive(before);
        await permit.exchange(Gm36Sysex.requestPreset(slot));
        driver.receive(Gm36Sysex.reportPreset(slot, original));
        await expectLater(permit.exchange(substitution), throwsStateError);
        expect(permit.active, isFalse);
        await expectLater(
          permit.exchange(plan.messages.single),
          throwsStateError,
        );
        expect(
          driver.writes.every((w) => Gm36Sysex.isReadRequest(w.bytes)),
          isTrue,
        );
      });
    }
  });

  testWidgets('WMI polls only GM36 settings without authorizing output', (
    tester,
  ) async {
    final link = _Link();
    final wireless = MidiTransport.gm36(
      driver: driver,
      openWireless: (_, _) async => link,
    );
    await wireless.connectWmi('fixture.invalid');
    await tester.pump(const Duration(seconds: 5));
    expect(link.requests, [Gm36Sysex.requestConfig()]);
    expect(wireless.canCheckIdentity, isFalse);
    expect(
      () => wireless.beginLive(channel: 1, allowWireless: true),
      throwsStateError,
    );
    wireless.dispose();
    await link.incoming.close();
  });

  testWidgets(
    'Retry stops after three attempts and never opens a replacement',
    (tester) async {
      await connect();
      driver.name = 'Different interface';
      driver.sources.addError(StateError('connection lost'));
      for (var i = 1; i <= 3; i++) {
        expect(midi.retryProgress.value!.attempt, i);
        expect(midi.retryProgress.value!.secondsRemaining, 5);
        await tester.pump(const Duration(seconds: 5));
        expect(driver.opened, isEmpty);
      }
      expect(midi.retryProgress.value!.exhausted, isTrue);
      driver.name = 'Test port';
      await tester.pump(const Duration(seconds: 20));
      expect(driver.opened, isEmpty);
      await midi.reconnect();
      expect(midi.connected, isTrue);
      expect(midi.retryProgress.value, isNull);
      expect(midi.allowsLive, isFalse);
      await midi.disconnect();
    },
  );
}
