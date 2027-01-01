@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/midi/transport.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/session/gm36_session.dart';
import 'package:openmeister36/session/gm36_simulator.dart';
import 'package:openmeister36/session/gm36_workstation.dart';
import 'package:openmeister36/storage/gm36_catalog.dart';

import 'support/fake_midi_driver.dart';

List<int> report({
  int endpoint = 6,
  int command = 0x51,
  int slots = 128,
  bool bad = false,
}) {
  final bytes = [
    240,
    0,
    32,
    68,
    0,
    16,
    0,
    endpoint,
    0,
    command,
    for (var slot = 0; slot < slots; slot++) ...[
      0,
      slot,
      ...List.filled(24, 0),
      1,
      2,
      3,
      4,
      64,
      bad && slot == 127 ? 127 : 0,
    ],
  ];
  return [...bytes, bytes.reduce((a, b) => a ^ b) & 127, 247];
}

class _Fixture extends FakeMidiDriver {
  @override
  Future<List<MidiPort>> discover() async => [
    MidiPort(
      'A',
      'Test',
      canReceive: true,
      canSend: true,
      wired: true,
      connected: opened.contains('A'),
    ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Factory frames require exact model, command, checksum and 128 valid slots',
    () {
      final request = Gm36Sysex.requestFactory();
      expect(request, [240, 0, 32, 68, 0, 16, 0, 5, 0, 17, 16, 247]);
      expect(Gm36Sysex.isReadRequest(request), isFalse);
      expect(Gm36Sysex.isFactoryRequest(request), isTrue);
      final frame = Gm36Sysex.decode(report());
      expect(frame.factoryBank.last.values[56], 127);
      expect(() => frame.bank, throwsStateError);
      for (final bytes in [
        report(endpoint: 10),
        report(endpoint: 5),
        report(slots: 127),
        report(bad: true),
        report()..[50] ^= 1,
      ]) {
        expect(() => Gm36Sysex.decode(bytes), throwsFormatException);
      }
    },
  );
  test('A user bank reply cannot satisfy a factory query and a changed route cancels it', () async {
    final session = Gm36Session(timeout: const Duration(milliseconds: 10));
    addTearDown(session.dispose);
    session.connect((request) async {
      session.receive(report(command: 0x41));
    });
    await expectLater(session.requestFactory(), throwsStateError);
    expect(session.bankDump, isNull);
    session.connect((request) async {
      session.receive(report());
      session.disconnect();
    });
    await expectLater(session.requestFactory(), throwsStateError);
  });
  test(
    'Only an explicit read on a verified route adds a protected reference',
    () async {
      final root = await Directory.systemTemp.createTemp('gm36-factory-');
      addTearDown(() => root.delete(recursive: true));
      final catalog = Gm36Catalog(root: root);
      addTearDown(catalog.dispose);
      await catalog.open();
      final driver = _Fixture();
      addTearDown(driver.sources.close);
      addTearDown(driver.setup.close);
      final peer = Gm36Simulator();
      driver.onWrite = (bytes) => driver.sources.add((
        id: 'A',
        bytes: Gm36Sysex.isFactoryRequest(bytes)
            ? report()
            : peer.exchange(bytes),
      ));
      final transport = MidiTransport.gm36(driver: driver);
      final studio = Gm36Workstation(catalog, transport: transport, root: root);
      addTearDown(studio.dispose);
      await expectLater(studio.readFactoryPresets(), throwsStateError);
      await transport.refresh();
      await transport.connect('A', 'A');
      for (
        var i = 0;
        i < 100 && (studio.amp.busy || !transport.verifiedModel);
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(transport.verifiedModel, isTrue);
      await studio.amp.requestBank();
      final before = studio.amp.bankDump!;
      final original = catalog.library;
      expect(
        driver.writes.any((x) => Gm36Sysex.isFactoryRequest(x.bytes)),
        isFalse,
      );
      driver.writes.clear();
      final bytes = await studio.readFactoryPresets();
      expect(driver.writes.single.bytes, Gm36Sysex.requestFactory());
      expect(studio.amp.bankDump, before);
      expect(await catalog.addFactoryReference(bytes), isTrue);
      expect(await catalog.addFactoryReference(bytes), isFalse);
      await expectLater(
        catalog.addFactoryReference(before),
        throwsFormatException,
      );
      expect(catalog.library, same(original));
      expect(catalog.references.single.readOnly, isTrue);
      expect(catalog.dumpAt(1), isNull);
      final reopened = Gm36Catalog(root: root);
      addTearDown(reopened.dispose);
      await reopened.open();
      expect(reopened.references.single.name, 'Factory presets (GM36)');
      expect(reopened.references.single.presets.last.toSysex()[56], 127);
      transport.forgetPanel();
      await expectLater(
        transport.send(Gm36Sysex.requestFactory()),
        throwsStateError,
      );
      expect(driver.writes, hasLength(1));
    },
  );
}
