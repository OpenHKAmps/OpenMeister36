import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/midi/transport.dart';
import 'package:openmeister36/midi/wmi.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;

import 'support/fake_midi_driver.dart';

class _Link implements WmiLink {
  final incoming = StreamController<List<int>>.broadcast();
  final writes = <List<int>>[];
  @override
  Stream<List<int>> get messages => incoming.stream;
  @override
  Future<void> write(List<int> bytes) async => writes.add(bytes);
  @override
  void close() {}
}

void main() {
  late FakeMidiDriver driver;
  late MidiTransport midi;
  // Pin the exact set independently of the editor's parameter table.
  const fields = {1, 4, 12, 21, 22, 23, 24, 25, 27, 28, 29, 56, 57};
  final panel = Gm36Sysex.reportPreset(
    0,
    GmPreset.fromBytes(List.filled(32, 0)),
    editBuffer: true,
  );
  final settings = Gm36Sysex.reportConfig([0, 0, 0, 1]);
  void receive(List<int> bytes) => driver.sources.add((id: 'A', bytes: bytes));

  setUp(() {
    driver = FakeMidiDriver()..wired = true;
    midi = MidiTransport.gm36(driver: driver);
  });
  tearDown(() async {
    midi.dispose();
    await driver.sources.close();
    await driver.setup.close();
  });

  Future<void> qualify() async {
    await midi.refresh();
    await midi.connect('A', 'A');
    await midi.send(Gm36Sysex.requestEditBuffer());
    receive(panel);
    await midi.send(Gm36Sysex.requestConfig());
    receive(settings);
    expect(midi.verifiedModel, isTrue);
    driver.writes.clear();
  }

  test(
    'Native grant sends immutable GM36 host parameter frames only',
    () async {
      await qualify();
      final grant = midi.beginLive(channel: 1);
      expect(grant.supportsNative, isTrue);
      for (final field in fields) {
        for (final code in [0, 1, 127, 128, 255]) {
          await grant.sendNative(field, code);
          final bytes = driver.writes.last.bytes;
          expect(bytes.sublist(0, 13), [
            240,
            0,
            32,
            68,
            0,
            16,
            0,
            5,
            0,
            4,
            field,
            code >> 7,
            code & 127,
          ]);
          expect(Gm36Sysex.decode(bytes).value, code);
          expect(() => bytes[10] = 30, throwsUnsupportedError);
        }
      }
      expect(driver.writes, hasLength(65));
      for (final code in [-1, 256, 65536]) {
        await expectLater(grant.sendNative(4, code), throwsRangeError);
      }
      expect(driver.writes, hasLength(65));
    },
  );

  test(
    'Unknown fields, switches, CC26, power and routing are denied',
    () async {
      await qualify();
      for (var field = -1; field <= 128; field++) {
        if (fields.contains(field)) continue;
        final grant = midi.beginLive(channel: 1);
        await expectLater(grant.sendNative(field, 1), throwsStateError);
        expect(grant.active, isFalse);
      }
      expect(driver.writes, isEmpty);
    },
  );

  test('Packed modulation needs both type and rate permissions', () async {
    await qualify();
    for (final missing in [
      {12},
      {26},
      {4},
    ]) {
      final grant = midi.beginLive(channel: 1, controllers: missing);
      missing.addAll([12, 26]);
      await expectLater(grant.sendNative(12, 255), throwsStateError);
    }
    final grant = midi.beginLive(channel: 1, controllers: {12, 26});
    await grant.sendNative(12, 255);
    await expectLater(grant.sendNative(4, 1), throwsStateError);
    expect(driver.writes.single.bytes, Gm36Sysex.writeParameter(12, 255));
  });

  test(
    'Raw SysEx cannot bypass typed Live, read or proposal boundaries',
    () async {
      await qualify();
      final bytes = Gm36Sysex.writeParameter(4, 193);
      await expectLater(midi.send(bytes), throwsStateError);
      expect(() => midi.prepareWrite([bytes]), throwsStateError);
      final grant = midi.beginLive(channel: 1);
      await expectLater(grant.send(bytes), throwsStateError);
      expect(grant.active, isFalse);
      expect(driver.writes, isEmpty);
    },
  );

  test('Conflicting model identity revokes wired native output', () async {
    await qualify();
    final grant = midi.beginLive(channel: 1);
    receive([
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
      9,
      0,
      ...'1.00'.codeUnits,
      247,
    ]);
    expect(grant.supportsNative, isFalse);
    expect(midi.canCheckIdentity, isFalse);
    await expectLater(grant.sendNative(56, 129), throwsStateError);
    expect(() => midi.beginLive(channel: 1), throwsStateError);
    expect(driver.writes, isEmpty);
  });

  test('Receiver change revokes queued native edits behind a CC', () async {
    await qualify();
    expect(() => midi.beginLive(channel: 2), throwsStateError);
    final grant = midi.beginLive(channel: 1);
    final gate = Completer<void>();
    driver.onWrite = (_) => gate.future;
    final sent = expectLater(grant.send([176, 52, 127]), throwsStateError);
    final queued = expectLater(grant.sendNative(12, 137), throwsStateError);
    receive(Gm36Sysex.reportConfig([1, 0, 0, 1]));
    receive(settings);
    gate.complete();
    await Future.wait([sent, queued]);
    expect(driver.writes.single.bytes, [176, 52, 127]);
    expect(grant.supportsNative, isFalse);
  });

  test(
    'Replacement grant cannot revive pending or expired callbacks',
    () async {
      await qualify();
      final grant = midi.beginLive(channel: 1);
      final gate = Completer<void>();
      driver.onWrite = (_) => gate.future;
      final sent = expectLater(grant.sendNative(4, 151), throwsStateError);
      final queued = expectLater(grant.sendNative(56, 133), throwsStateError);
      final replacement = midi.beginLive(channel: 1);
      gate.complete();
      await Future.wait([sent, queued]);
      await expectLater(grant.sendNative(1, 45), throwsStateError);
      expect(driver.writes.single.bytes, Gm36Sysex.writeParameter(4, 151));
      expect(replacement.supportsNative, isTrue);
    },
  );

  test(
    'Direct WMI rehearsal permits CC only and is unavailable on web',
    () async {
      midi.dispose();
      final link = _Link();
      addTearDown(link.incoming.close);
      midi = MidiTransport.rehearsal(
        driver: driver,
        openWireless: (_, _) async => link,
      );
      if (kIsWeb) {
        // A browser can use Web MIDI ports but has no direct TCP route.
        expect(() => midi.connectWmi('fixture.invalid'), throwsArgumentError);
        expect(
          () => midi.beginLive(channel: 1, allowWireless: true),
          throwsStateError,
        );
        expect(link.writes, isEmpty);
        expect(driver.writes, isEmpty);
        return;
      }
      await midi.connectWmi('fixture.invalid');
      final grant = midi.beginLive(channel: 1, allowWireless: true);
      expect(grant.supportsNative, isFalse);
      await grant.send([176, 56, 89]);
      await expectLater(grant.sendNative(56, 179), throwsStateError);
      expect(link.writes.single, [176, 56, 89]);
      expect(driver.writes, isEmpty);
    },
  );
}
