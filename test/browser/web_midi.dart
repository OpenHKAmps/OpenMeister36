@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter_midi_command/flutter_midi_command.dart'
    show MidiCommand;
import 'package:flutter_midi_command_web/flutter_midi_command_web.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/midi/transport.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart';

import 'package:web/web.dart' as web;

@JS('navigator')
external JSObject get _navigator;

/// Browser test only. Supply synthetic JS Web MIDI ports in the test frame.
/// No permission dialog, OS device selection or physical traffic is involved.
JSObject _port(String id) {
  final port = JSObject();
  port['id'] = id.toJS;
  port['name'] = 'OpenMeister browser fixture'.toJS;
  port['manufacturer'] = 'OpenMeister'.toJS;
  port['state'] = 'connected'.toJS;
  port['open'] = (() => Future.value(port).toJS).toJS;
  port['close'] = (() => Future.value(port).toJS).toJS;
  return port;
}

void main() {
  test('missing Web MIDI is reported before any discovery', () async {
    final previous = _navigator['requestMIDIAccess'];
    addTearDown(() => _navigator['requestMIDIAccess'] = previous);
    _navigator['requestMIDIAccess'] = null;
    final transport = MidiTransport();
    addTearDown(transport.dispose);
    expect(transport.accessIssue, MidiAccessIssue.unsupported);
    await transport.refresh();
    expect(transport.accessIssue, MidiAccessIssue.unsupported);
    expect(transport.quickConnectPort, isNull);
  });

  for (final (name, issue) in [
    ('NotAllowedError', MidiAccessIssue.denied),
    ('SecurityError', MidiAccessIssue.denied),
    ('InvalidStateError', MidiAccessIssue.unavailable),
  ]) {
    test('discovery handles $name once and recovers on retry', () async {
      final previous = _navigator['requestMIDIAccess'];
      addTearDown(() => _navigator['requestMIDIAccess'] = previous);
      final requests = <bool>[];
      _navigator['requestMIDIAccess'] = ((JSObject options) {
        requests.add((options['sysex'] as JSBoolean).toDart);
        if (requests.length == 1) {
          return Future<JSObject>.error(
            web.DOMException('Private browser detail', name),
          ).toJS;
        }
        final access = JSObject();
        access['inputs'] = <JSObject>[].toJS;
        access['outputs'] = <JSObject>[].toJS;
        return Future.value(access).toJS;
      }).toJS;
      MidiCommand.setPlatformOverride(FlutterMidiCommandWeb());
      addTearDown(MidiCommand.resetForTest);
      final transport = MidiTransport();
      addTearDown(transport.dispose);
      expect(transport.accessIssue, isNull);
      expect(requests, isEmpty);
      await transport.refresh();
      expect(requests, [true]);
      expect(transport.accessIssue, issue);
      expect(transport.error, issue.message);
      expect(transport.inputId, isNull);
      expect(transport.ports, isEmpty);
      expect(transport.quickConnectPort, isNull);
      await transport.refresh();
      expect(requests, [true, true]);
      expect(transport.accessIssue, isNull);
      expect(transport.error, isNull);
      expect(transport.ports, isEmpty);
      expect(transport.connected, isFalse);
    });
  }

  test(
    'Web MIDI picker permits only GM36 reads before qualification',
    () async {
      final input = _port('fixture-in');
      final output = _port('fixture-out');
      final access = JSObject();
      access['inputs'] = [input].toJS;
      access['outputs'] = [output].toJS;
      final requests = <List<int>>[];
      final bank = Gm36Sysex.reportBank(
        List.generate(128, (i) {
          final bytes = List.filled(32, 0);
          bytes[1] = i;
          return GmPreset.fromBytes(bytes);
        }),
      );
      output['send'] = ((JSArray<JSNumber> data) {
        requests.add(data.toDart.map((x) => x.toDartInt).toList());
        final event = JSObject();
        event['timeStamp'] = 1.toJS;
        event['data'] = Uint8List.fromList(bank).toJS;
        input.callMethod<JSAny?>('onmidimessage'.toJS, event);
      }).toJS;
      var askedForSysex = false;
      final previous = _navigator['requestMIDIAccess'];
      addTearDown(() => _navigator['requestMIDIAccess'] = previous);
      final requestAccess = ((JSObject options) {
        askedForSysex = (options['sysex'] as JSBoolean).toDart;
        return Future.value(access).toJS;
      }).toJS;
      _navigator['requestMIDIAccess'] = requestAccess;
      expect(_navigator['requestMIDIAccess'], same(requestAccess));
      // Flutter browser unit tests run outside the normal plugin registrant.
      MidiCommand.setPlatformOverride(FlutterMidiCommandWeb());
      addTearDown(MidiCommand.resetForTest);
      final transport = MidiTransport.gm36();
      addTearDown(transport.dispose);
      await transport.refresh();
      expect(transport.error, isNull);
      expect(askedForSysex, isTrue);
      final port = transport.quickConnectPort!;
      expect(port, transport.ports.single);
      expect(port.name, 'OpenMeister browser fixture');
      await transport.connect(port.id, port.id);
      expect(transport.connected, isTrue, reason: transport.error);
      expect(transport.quickConnectPort, isNull);
      expect(transport.canCheckIdentity, isTrue);
      expect(transport.verifiedModel, isFalse);
      expect(requests, isEmpty);
      final received = transport.messages.first.timeout(
        const Duration(seconds: 3),
      );
      await transport.send(Gm36Sysex.requestBank());
      expect(await received, bank);
      for (final message in [
        GmIdentity.request(),
        GmSysex.requestBank(),
        [0xb0, 29, 1],
        [0xc0, 0],
      ]) {
        await expectLater(transport.send(message), throwsStateError);
      }
      expect(() => transport.beginLive(channel: 1), throwsStateError);
      expect(transport.allowsStore, isFalse);
      expect(transport.allowsPower, isFalse);
      expect(transport.counts.value, (received: 1, sent: 1));
      await transport.disconnect();
      expect(requests, [Gm36Sysex.requestBank()]);
    },
  );
}
