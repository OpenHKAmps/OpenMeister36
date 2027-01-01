import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/midi/transport.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;
import 'package:openmeister36/session/gm36_session.dart';
import 'package:openmeister36/session/gm36_simulator.dart';

import 'support/fake_midi_driver.dart';

/// Exercise the production grant and confirmation paths with synthetic
/// responses only. No platform MIDI plugin or device is involved.
class _Driver extends FakeMidiDriver {
  final model = Gm36Simulator();
  _Driver() {
    onWrite = (request) => emit(model.exchange(request));
  }
  void emit(List<int> bytes) => sources.add((id: 'A', bytes: bytes));
  List<List<int>> get sent => [for (final write in writes) write.bytes];
  @override
  Future<List<MidiPort>> discover() async => [
    MidiPort(
      'A',
      'Synthetic',
      canReceive: true,
      canSend: true,
      wired: true,
      connected: opened.contains('A'),
    ),
  ];
}

void main() {
  late Gm36Session amp;
  late MidiTransport midi;
  late _Driver driver;
  late StreamSubscription<List<int>> subscription;
  setUp(() async {
    amp = Gm36Session(timeout: const Duration(milliseconds: 300));
    driver = _Driver();
    midi = MidiTransport.gm36(driver: driver);
    subscription = midi.messages.listen(amp.receive);
    await midi.refresh();
    await midi.connect('A', 'A');
    amp.connect(midi.send);
    await amp.refresh();
    await amp.requestConfig();
    expect(midi.verifiedModel, isTrue);
    expect(amp.panelCurrent, isTrue);
    driver.writes.clear();
  });
  tearDown(() async {
    await subscription.cancel();
    midi.dispose();
    amp.dispose();
    await driver.sources.close();
    await driver.setup.close();
  });
  void live() {
    final grant = midi.beginLive(
      channel: amp.channel,
      onRevoked: amp.disableLive,
    );
    amp.enableLive(grant.send, onClose: grant.close);
  }

  Future<void> confirm(Gm36Operation command) async {
    final permit = midi.prepareWrite([command.message]).authorize();
    try {
      await command.execute(permit.send, isCurrent: () => permit.active);
    } finally {
      permit.close();
    }
  }

  test('FSM preset echoes cannot recall a slot or replace Program Change', () {
    // Synthetic host frames, based on the two-message sequence in research.md.
    void echo(int slot) {
      final data = [0xf0, 0, 0x20, 0x44, 0, 0x10, 0, 5, 0, 4, 90, 0, slot];
      driver.emit([...data, data.fold<int>(0, (a, b) => a ^ b) & 127, 0xf7]);
    }

    final original = amp.slot;
    for (var slot = 0; slot < 128; slot++) {
      echo(slot);
    }
    expect(amp.slot, original);
    expect(amp.panelCurrent, isTrue);
    expect(amp.pendingProgram, isNull);
    driver.emit([0xc0, 93]);
    expect(amp.pendingProgram, 93);
    echo(93);
    echo(2);
    expect(amp.pendingProgram, 93);
    expect(amp.panelCurrent, isFalse);
    expect(amp.error, isNull);
    expect(driver.sent, isEmpty);
  });

  test(
    'A jack transition invalidates stale output until a fresh panel',
    () async {
      live();
      driver.emit(Gm36Sysex.reportConfig([16, 0, 0, 0]));
      expect(amp.live, isFalse);
      expect(amp.panelCurrent, isFalse);
      driver.emit(Gm36Sysex.reportConfig([16, 0, 0, 1]));
      expect(() => amp.prepareSoak(124), throwsStateError);
      expect(driver.sent, isEmpty);
      await amp.recoverPanel();
      await amp.requestConfig();
      expect(amp.panelCurrent, isTrue);
      expect(amp.prepareSoak(93).current, isTrue);
    },
  );

  test(
    'Conflicting automatic recall cannot turn a hint into a known slot',
    () async {
      driver.emit([192, 87]);
      expect(amp.pendingProgram, 87);
      await amp.recoverPanel();
      expect(amp.error, contains('panel differ'));
      expect(amp.slotKnown, isFalse);
      expect(amp.panelCurrent, isFalse);
      expect(amp.recoveryPanelReceived, isFalse);
    },
  );

  test(
    'Paired bank verification stops on duplicate replies to one request',
    () async {
      driver.onWrite = (query) {
        final reply = driver.model.exchange(query);
        driver.emit(reply);
        driver.emit(reply);
      };
      await expectLater(amp.readMatchingBank(), throwsStateError);
      expect(driver.sent, [Gm36Sysex.requestBank()]);
      expect(amp.bankDump, isNull);
    },
  );

  test(
    'Revert includes the old channel cache and respects Global EQ',
    () async {
      await confirm(amp.prepareSettings(globalEq: true));
      driver.emit(driver.model.exchange([176, 56, 36]));
      live();
      final original = amp.rawValues;
      final controls = amp.values;
      amp.edit(56, 90);
      amp.edit(31, 42);
      await Future<void>.delayed(Duration.zero);
      expect(amp.values[56], 36);
      final plan = amp.liveRevertControls(original, [31, 24, 25]);
      expect(plan, [31, 56]);
      driver.writes.clear();
      await amp.revertLiveTone(original, controls, plan);
      expect(driver.sent, [
        [176, 31, 0],
        [176, 56, 36],
      ]);
      expect(amp.values[56], 36);
      expect(amp.live, isTrue);
      amp.edit(24, 91);
      await Future<void>.delayed(Duration.zero);
      expect(amp.liveRevertControls(original, [24]), [24]);
      await amp.revertLiveTone(original, controls, [24]);
      expect(amp.values[24], controls[24]);
    },
  );

  test('Monitor Revert restores odd raw values with no transmission', () {
    driver.emit(Gm36Sysex.reportParameter(24, 155));
    final raw = amp.rawValues;
    final controls = amp.values;
    amp.edit(24, 5);
    amp.revertLocalTone(raw, controls);
    expect(amp.rawValues[24], 155);
    expect(driver.sent, isEmpty);
    expect(amp.panelSlotHint, 0);
    expect(amp.slotKnown, isFalse);
  });

  test(
    'Preflight changes and contradictory panel replies stop verification',
    () async {
      final forward = driver.onWrite!;
      driver.onWrite = (_) =>
          driver.emit(Gm36Sysex.reportConfig([16, 2, 0, 1]));
      await expectLater(confirm(amp.prepareMute(true)), throwsStateError);
      expect(driver.sent, [Gm36Sysex.requestConfig()]);
      expect(amp.panelCurrent, isFalse);
      driver.onWrite = forward;
      await amp.refresh();
      await amp.requestConfig();
      driver.writes.clear();
      var panels = 0;
      driver.onWrite = (message) async {
        if (message.length == 15 && ++panels == 2) {
          driver.model.exchange([176, 56, 80]);
        }
        await forward(message);
      };
      await expectLater(confirm(amp.prepareRecall(39)), throwsStateError);
      expect(panels, 2);
      expect(amp.panelCurrent, isFalse);
      expect(amp.slotKnown, isFalse);
      expect(driver.sent.where((bytes) => bytes.first == 192), hasLength(1));
    },
  );

  test('Live interruption does not replay queued audition controls', () async {
    live();
    final gate = Completer<void>();
    driver.onWrite = (_) => gate.future;
    final pending = amp.audition(amp.values);
    expect(amp.auditioning, isTrue);
    amp.disconnect();
    gate.complete();
    await expectLater(pending, throwsStateError);
    expect(driver.sent, hasLength(1));
    expect(amp.live, isFalse);
    expect(amp.busy, isFalse);
  });

  test('Only synthetic GM36 identity and flags are reflected', () {
    driver.emit(driver.model.exchange(Gm36Identity.request()));
    expect(amp.identity?.firmware, 'SIM1');
    driver.emit(Gm36Sysex.reportParameter(29, 141));
    driver.emit(Gm36Sysex.reportConfig([16, 8, 0, 1]));
    expect(amp.values[54], 0);
    expect(amp.reportedMute, isFalse);
    driver.emit(Gm36Sysex.reportConfig([16, 1, 0, 1]));
    expect(amp.values[54], 127);
    expect(amp.reportedMute, isTrue);
    expect(driver.sent, isEmpty);
  });

  test('CC9 confirmation rejects changes to any effect bypass', () async {
    final forward = driver.onWrite!;
    var settingsReads = 0;
    driver.onWrite = (message) async {
      if (message.length == 12 && message[9] == 0x10 && ++settingsReads == 2) {
        // Mute was requested but Reverb also changed.
        driver.emit(Gm36Sysex.reportConfig([16, 9, 0, 1]));
      } else {
        await forward(message);
      }
    };
    await expectLater(confirm(amp.prepareMute(true)), throwsStateError);
    expect(amp.reportedMute, isNull);
    expect(amp.panelCurrent, isFalse);
  });

  test(
    'Monitor draft is isolated, Live starts at the observed amp panel',
    () async {
      amp.edit(31, 42);
      amp.edit(56, 90);
      driver.emit(Gm36Sysex.reportParameter(56, 101));
      expect(amp.values[56], 90);
      expect(amp.hasLocalDraft, isTrue);
      live();
      expect(amp.rawValues[56], 101);
      expect(amp.values[31], 0);
      expect(driver.sent, isEmpty);
      for (final cc in [7, 9, 20, 30]) {
        expect(() => amp.edit(cc, 127), throwsStateError);
      }
      amp.edit(56, 79);
      await Future<void>.delayed(Duration.zero);
      expect(driver.sent, [
        [176, 56, 79],
      ]);
      amp.omni = true;
      expect(amp.live, isFalse);
    },
  );
  test(
    'Live audition sends exactly the 21 GM36 CCs and rechecks the panel',
    () async {
      live();
      await amp.audition({...amp.values, 29: 79, 54: 127});
      expect(driver.sent.where((m) => m.first == 176).map((m) => m[1]), [
        31,
        57,
        56,
        64,
        21,
        22,
        23,
        24,
        25,
        12,
        26,
        1,
        4,
        27,
        28,
        29,
        52,
        53,
        54,
        55,
        63,
      ]);
      expect(driver.sent.last, Gm36Sysex.requestEditBuffer());
      expect(amp.live, isFalse);
      expect(amp.values[29], 79);
      await amp.requestConfig();
      await confirm(amp.prepareSettings(globalEq: true));
      expect(amp.config?.globalEq, isTrue);
      driver.writes.clear();
      live();
      await amp.audition(amp.values);
      final controls = driver.sent
          .where((m) => m.first == 176)
          .map((m) => m[1]);
      expect(controls, hasLength(19));
      expect(controls.toSet().intersection({24, 25}), isEmpty);
    },
  );
  test('CC9 reads back GM36 bit 0, pedals have no confirmation read', () async {
    final mute = amp.prepareMute(true);
    await confirm(mute);
    expect(amp.reportedMute, isTrue);
    expect(amp.config!.bytes[1], 1);
    expect(driver.sent, [
      Gm36Sysex.requestConfig(),
      [176, 9, 127],
      Gm36Sysex.requestConfig(),
    ]);
    await expectLater(mute.execute(midi.send), throwsStateError);
    driver.writes.clear();
    for (final cc in [7, 20]) {
      final pedal = amp.preparePedal(cc, 99);
      expect(pedal.hasReadback, isFalse);
      await confirm(pedal);
      expect(amp.pedalInput(cc), 99);
    }
    expect(driver.sent, [
      [176, 7, 99],
      [176, 20, 99],
    ]);
    await confirm(amp.prepareMute(false));
    expect(amp.reportedMute, isFalse);
  });
  test('Routing changes follow readback, stale reviews cannot write', () async {
    final stale = amp.prepareSettings(omni: false);
    driver.emit(Gm36Sysex.reportParameter(56, 111));
    expect(stale.current, isFalse);
    await expectLater(stale.execute(midi.send), throwsStateError);
    expect(driver.sent, isEmpty);
    await confirm(amp.prepareSettings(midiChannel: 3, omni: false));
    expect(amp.channel, 3);
    expect(amp.config!.midiChannel, 3);
    expect(amp.config!.omni, isFalse);
    amp.channel = 1;
    expect(() => amp.preparePedal(7, 1), throwsStateError);
    expect(() => amp.prepareMute(true), throwsStateError);
    expect(live, throwsStateError);
  });
  test('Recall needs matching panels, Power Soak uses GM36 steps', () async {
    await confirm(amp.prepareRecall(17));
    expect(amp.slot, 17);
    expect(amp.values[56], 17);
    expect(driver.sent, [
      Gm36Sysex.requestConfig(),
      [192, 17],
      Gm36Sysex.requestEditBuffer(),
      Gm36Sysex.requestEditBuffer(),
      Gm36Sysex.requestConfig(),
    ]);
    for (final step in [31, 62, 93, 124, 0]) {
      await confirm(amp.prepareSoak(step));
      expect(amp.rawValues[30], step);
    }
    driver.emit(Gm36Sysex.reportConfig([16, 0, 0, 0]));
    expect(() => amp.prepareSoak(93), throwsStateError);
    expect(() => amp.prepareRecall(12), throwsStateError);
    expect(() => amp.prepareSoak(95), throwsArgumentError);
  });
  test('Addressed report does not replace the current panel or slot', () async {
    final before = amp.rawValues;
    final record = await amp.requestPreset(77);
    expect(record.values[56], isNot(before[56]));
    expect(amp.rawValues, before);
    expect(amp.slotKnown, isFalse);
    expect(amp.panelCurrent, isTrue);
    final sim = driver.model;
    final next = GmPreset.fromValues({...record.values, 56: 103}, base: record);
    final ack = sim.exchange(Gm36Sysex.writePreset(77, next));
    expect(Gm36Sysex.decode(ack).acknowledged, isTrue);
    expect((await amp.requestPreset(77)).bytes, next.bytes);
  });
  test('Reconnect and unsolicited reports preserve a Monitor draft', () async {
    amp.edit(56, 90);
    driver.emit([192, 33]);
    amp.disconnect(preserveDraft: true);
    amp.connect(midi.send, preserveDraft: true);
    await amp.recoverPanel();
    await amp.requestConfig();
    expect(amp.values[56], 90);
    expect(amp.recoveredDraft, isTrue);
    expect(amp.panelCurrent, isFalse);
    expect(live, throwsStateError);
    await amp.refresh();
    expect(amp.recoveredDraft, isFalse);
    expect(amp.values[56], 0);
  });
  test('Simulator carries odd native EQ through slot and channel changes', () {
    amp.simulate();
    amp.setSimulatorSettings(globalEq: true);
    amp.keepLocalSettings({24: 101, 25: 55}, eq: true);
    amp.select(1);
    amp.edit(31, 84);
    expect(amp.rawValues[24], 101);
    expect(amp.rawValues[25], 55);
    expect(driver.sent, isEmpty);
  });
}
