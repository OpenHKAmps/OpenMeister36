import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/midi/transport.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/session/gm36_session.dart';
import 'package:openmeister36/session/gm36_simulator.dart';

import 'support/fake_midi_driver.dart';

void main() {
  late FakeMidiDriver driver;
  late MidiTransport midi;
  late Gm36Session amp;
  late StreamSubscription<List<int>> input;

  setUp(() {
    final model = Gm36Simulator();
    driver = FakeMidiDriver()..wired = true;
    driver.names.removeWhere((id, _) => id != 'A');
    driver.onWrite = (bytes) {
      driver.sources.add((id: 'A', bytes: model.exchange(bytes)));
    };
    midi = MidiTransport.gm36(driver: driver);
    amp = Gm36Session();
    input = midi.messages.listen(amp.receive);
  });

  Future<void> open() async {
    await midi.refresh();
    await midi.connect('A', 'A');
    amp.connect(midi.send);
    await amp.refresh();
    await amp.requestConfig();
    expect(midi.verifiedModel, isTrue);
    driver.writes.clear();
  }

  void live() {
    final grant = midi.beginLive(channel: 1, onRevoked: amp.disableLive);
    amp.enableLive(grant.send, onClose: grant.close);
  }

  void receive(List<int> bytes) => driver.sources.add((id: 'A', bytes: bytes));

  tearDown(() async {
    await input.cancel();
    midi.dispose();
    amp.dispose();
    await driver.sources.close();
    await driver.setup.close();
  });

  test(
    'Timing packets do not interrupt or replace verified output replies',
    () async {
      await open();
      final respond = driver.onWrite!;
      driver.onWrite = (message) async {
        receive([0xfe]);
        await respond(message);
        receive([0xf8, 0xfa, 0xfb, 0xfc, 0xfe]);
      };
      for (final recall in [true, false]) {
        final command = recall ? amp.prepareRecall(17) : amp.prepareSoak(62);
        final plan = midi.prepareWrite([command.message]);
        receive([0xf8]);
        final permit = plan.authorize();
        try {
          await command.execute(permit.send, isCurrent: () => permit.active);
        } finally {
          permit.close();
        }
        expect(midi.verifiedModel, isTrue);
        expect(driver.writes.map((e) => e.bytes), [
          Gm36Sysex.requestConfig(),
          command.message,
          Gm36Sysex.requestEditBuffer(),
          if (recall) Gm36Sysex.requestEditBuffer(),
          Gm36Sysex.requestConfig(),
        ]);
        driver.writes.clear();
      }
    },
  );

  for (final bytes in const <List<int>>[
    [],
    [0xff],
    [0xf9],
    [0xfd],
    [0xfe, 0xb0, 56, 1],
    [0xf8, 0xff],
  ]) {
    test(
      'Ambiguous traffic $bytes still cancels output verification',
      () async {
        await open();
        final command = amp.prepareRecall(17);
        final permit = midi.prepareWrite([command.message]).authorize();
        await permit.exchange(Gm36Sysex.requestConfig());
        receive(bytes);
        expect(permit.active, isFalse);
        expect(midi.verifiedModel, isFalse);
        await expectLater(permit.send(command.message), throwsStateError);
        expect(driver.writes.single.bytes, Gm36Sysex.requestConfig());
      },
    );
  }

  testWidgets('Sensing cannot extend a missing preflight reply deadline', (
    tester,
  ) async {
    await open();
    driver.onWrite = null;
    final command = amp.prepareSoak(62);
    final permit = midi.prepareWrite([command.message]).authorize();
    await permit.exchange(Gm36Sysex.requestConfig());
    await tester.pump(const Duration(seconds: 7));
    receive([0xfe]);
    expect(permit.active, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(permit.active, isFalse);
    expect(midi.verifiedModel, isFalse);
    expect(driver.writes.single.bytes, Gm36Sysex.requestConfig());
  });

  test('Revoking a queued effect pair requires a fresh panel', () async {
    await open();
    live();
    final gate = Completer<void>();
    final respond = driver.onWrite;
    driver.onWrite = (_) => gate.future;
    amp.edit(29, 73);
    amp.edit(54, 127);
    expect(() => amp.storeValues, throwsStateError);
    expect(() => amp.prepareMute(true), throwsStateError);
    midi.revokeLive();
    expect(amp.panelCurrent, isFalse);
    expect(amp.hasStoreSource, isFalse);
    expect(amp.hasLocalDraft, isFalse);
    expect(() => amp.enableLive((_) async {}), throwsStateError);
    expect(driver.writes.single.bytes, [176, 29, 73]);

    // A deliberate refresh survives late completion of the revoked edit.
    driver.onWrite = respond;
    await amp.refresh();
    await amp.requestConfig();
    expect(amp.panelCurrent, isTrue);
    amp.edit(56, 89);
    gate.complete();
    await Future<void>.delayed(Duration.zero);
    expect(driver.writes.where((e) => e.bytes.first == 176), hasLength(1));
    expect(amp.error, isNull);
    expect(amp.hasLocalDraft, isTrue);
    expect(amp.values[56], 89);
    expect(amp.values[29], isNot(73));
  });

  test(
    'Interrupted Audition cannot leave an optimistic Store source',
    () async {
      await open();
      live();
      final gate = Completer<void>();
      driver.onWrite = (_) => gate.future;
      final interrupted = expectLater(
        amp.audition(amp.values),
        throwsStateError,
      );
      amp.disableLive();
      gate.complete();
      await interrupted;
      expect(driver.writes, hasLength(1));
      expect(amp.busy, isFalse);
      expect(amp.panelCurrent, isFalse);
      expect(amp.hasStoreSource, isFalse);
    },
  );

  test('Completed gestures still allow immediate Monitor and Store', () async {
    await open();
    live();
    amp.edit(56, 79);
    await Future<void>.delayed(Duration.zero);
    amp.disableLive();
    expect(amp.panelCurrent, isTrue);
    expect(amp.hasStoreSource, isTrue);
    expect(amp.storeValues[56], amp.rawValues[56]);
    expect(driver.writes.single.bytes, [176, 56, 79]);
  });

  testWidgets('A stuck handoff retires the route before releasing the queue', (
    tester,
  ) async {
    await open();
    final gate = Completer<void>();
    driver.onWrite = (_) => gate.future;
    final grant = midi.beginLive(channel: 1);
    final first = expectLater(
      grant.send([176, 29, 73]),
      throwsA(isA<TimeoutException>()),
    );
    final queued = expectLater(grant.send([176, 54, 127]), throwsStateError);
    await tester.pump(const Duration(milliseconds: 7999));
    expect(midi.connected, isTrue);
    expect(driver.writes.single.bytes, [176, 29, 73]);
    await tester.pump(const Duration(milliseconds: 1));
    await Future.wait([first, queued]);
    expect(midi.connected, isFalse);
    expect(grant.active, isFalse);
    await tester.pump(const Duration(seconds: 5));
    expect(midi.connected, isTrue);
    expect(midi.verifiedModel, isFalse);
    gate.complete();
    await tester.pump();
    expect(driver.writes, hasLength(1));
    expect(midi.canProbe, isTrue);
  });

  testWidgets('An old handoff timeout cannot disconnect a replacement route', (
    tester,
  ) async {
    await open();
    final gate = Completer<void>();
    final respond = driver.onWrite;
    driver.onWrite = (_) => gate.future;
    final expired = expectLater(
      midi.beginLive(channel: 1).send([176, 56, 90]),
      throwsA(isA<TimeoutException>()),
    );
    await midi.disconnect();
    driver.onWrite = respond;
    await open();
    live();
    await tester.pump(const Duration(seconds: 8));
    await expired;
    gate.completeError(StateError('Late failure'));
    await tester.pump();
    expect(midi.verifiedModel, isTrue);
    expect(amp.live, isTrue);
    expect(driver.writes, isEmpty);
  });
}
