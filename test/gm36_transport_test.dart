import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/midi/transport.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart';

import 'support/fake_midi_driver.dart';

class _PickerDriver extends FakeMidiDriver {
  List<MidiPort> ports = [];

  @override
  Future<List<MidiPort>> discover() async => ports;
}

void main() {
  test(
    'suggest only one idle duplex port without authorizing writes',
    () async {
      final driver = _PickerDriver();
      final midi = MidiTransport.gm36(driver: driver);
      addTearDown(() async {
        midi.dispose();
        await driver.sources.close();
        await driver.setup.close();
      });
      const duplex = MidiPort(
        'A',
        'Adapter',
        canReceive: true,
        canSend: true,
        wired: true,
      );
      driver.ports = const [
        MidiPort('B', 'Pedal', canReceive: true, canSend: false, wired: true),
        MidiPort(
          'C',
          'Network',
          canReceive: true,
          canSend: true,
          wireless: true,
        ),
        MidiPort('D', 'Unknown', canReceive: true, canSend: true),
      ];
      await midi.refresh();
      expect(midi.quickConnectPort, isNull);
      driver.ports = [...driver.ports, duplex];
      await midi.refresh();
      expect(midi.quickConnectPort, same(duplex));
      expect(driver.opened, isEmpty);
      expect(driver.writes, isEmpty);
      driver.ports = [
        ...driver.ports,
        const MidiPort(
          'E',
          'Adapter',
          canReceive: true,
          canSend: true,
          wired: true,
        ),
      ];
      await midi.refresh();
      expect(midi.quickConnectPort, isNull);
      driver.ports = [duplex];
      await midi.refresh();
      await midi.connect('A', 'A');
      expect(midi.quickConnectPort, isNull);
      expect(midi.canCheckIdentity, isTrue);
      expect(midi.verifiedModel, isFalse);
      expect(midi.allowsStore, isFalse);
      expect(midi.allowsSetup, isFalse);
      expect(() => midi.beginLive(channel: 1), throwsStateError);
      await expectLater(midi.send(GmIdentity.request()), throwsStateError);
      expect(driver.writes, isEmpty);
      await midi.disconnect();
      expect(midi.quickConnectPort, same(duplex));
      driver.setup.add(null);
      expect(midi.quickConnectPort, isNull);
    },
  );

  test(
    'Neither constructor grants unverified writes or Deluxe reads',
    () async {
      for (final named in [true, false]) {
        final driver = FakeMidiDriver();
        final midi = named
            ? MidiTransport.gm36(driver: driver)
            : MidiTransport(driver: driver);
        await midi.refresh();
        await midi.connect('A', 'A');
        expect(midi.canCheckIdentity, isFalse);
        for (final message in [
          GmSysex.requestBank(),
          GmIdentity.request(),
          [0xc0, 1],
          [0xb0, 56, 77],
          [0xb0, 30, 0],
        ]) {
          await expectLater(midi.send(message), throwsStateError);
          await expectLater(midi.sendControl(message), throwsStateError);
          expect(() => midi.prepareWrite([message]), throwsStateError);
        }
        expect(driver.writes, isEmpty);
        await midi.send(Gm36Sysex.requestConfig());
        expect(driver.writes.single.bytes, Gm36Sysex.requestConfig());
        midi.dispose();
        await driver.sources.close();
        await driver.setup.close();
      }
    },
  );
}
