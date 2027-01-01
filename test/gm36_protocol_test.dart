import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/amp/gm36.dart';
import 'package:openmeister36/amp/midi.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart';

List<int> hex(String source) => source
    .trim()
    .split(RegExp(r'\s+'))
    .map((s) => int.parse(s, radix: 16))
    .toList();

// Reconstruct a report from independently transcribed observations in
// the 2014 user forum. No project capture. See docs/gm36-protocol.md.
final startup = hex('''
 F0 00 20 44 00 10 00 06 00 40 7F 7F 42
 00 08 00 12 00 00 00 1E 01 2E 01 0C 00 70
 00 3E 00 00 00 23 01 4E 00 00 00 00 00 00
 00 00 01 42 47 F7
''');

void main() {
  test('manual 1.4 controller chart and MIDI boundaries', () {
    for (var channel = 1; channel <= 16; channel++) {
      for (final id in gm36ByCc.keys) {
        for (final raw in [0, 127]) {
          final data = Gm36Midi.control(channel, id, raw);
          expect(data, [0xaf + channel, id, raw]);
          expect(Gm36Midi.decode(data)!.encode(), data);
        }
      }
      for (final slot in [0, 127]) {
        final bytes = Gm36Midi.program(channel, slot);
        expect(bytes, [0xbf + channel, slot]);
        expect((Gm36Midi.decode(bytes) as ProgramChange).program, slot);
      }
    }
    expect(Gm36Midi.decode([0xb0, 80, 127]), isNull);
    expect(Gm36Midi.decode([0xb0, 1, 128]), isNull);
    expect(() => Gm36Midi.control(1, 80, 127), throwsArgumentError);
    expect(() => Gm36Midi.program(0, 0), throwsRangeError);
    expect(() => Gm36Midi.program(1, 128), throwsRangeError);
  });

  test('published startup config and edit-buffer reports', () {
    final setup = hex('F0 00 20 44 00 10 00 06 00 50 10 00 00 01 43 F7');
    final config = Gm36Sysex.decode(setup).config;
    expect(config.midiChannel, 1);
    expect(config.omni, isTrue);
    expect(config.speakerConnected, isTrue);
    expect(config.globalEq, isFalse);
    expect(Gm36Sysex.reportConfig(config.bytes), setup);
    final state = Gm36Sysex.decode(startup);
    expect(state.fromAmp, isTrue);
    expect(state.isEditBuffer, isTrue);
    expect(state.slot, 0x42);
    expect(state.preset.values[56], 8);
    expect(state.preset.values[31], 84);
    expect(state.preset.values[30], 124);
    expect(state.preset.values[63], 127);
    expect(state.preset.values[27], 206);
    expect(Gm36Sysex.reportPreset(66, state.preset, editBuffer: true), startup);
  });

  test('published raw switch positions, hard volume response and conflicting check', () {
    for (final (value, check) in [
      (0, 24),
      (32, 56),
      (64, 88),
      (95, 71),
      (127, 103),
    ]) {
      final data = [
        0xf0,
        0,
        32,
        68,
        0,
        16,
        0,
        6,
        0,
        4,
        30,
        0,
        value,
        check,
        0xf7,
      ];
      expect(Gm36Sysex.decode(data).value, value);
      expect(Gm36Sysex.reportParameter(30, value), data);
    }
    final volume = Gm36Sysex.decode(
      hex('F0 00 20 44 00 10 00 06 00 04 39 01 79 47 F7'),
    );
    expect(volume.parameterId, 57);
    expect(volume.value, 249);
    final disputed = hex('F0 00 20 44 00 10 00 06 00 04 19 01 02 3C F7');
    expect(() => Gm36Sysex.decode(disputed), throwsFormatException);
    expect(Gm36Sysex.reportParameter(25, 130)[13], 0x1c);
  });

  test('raw flags stay immutable and compact configs are rejected', () {
    final config = Gm36Sysex.decode(Gm36Sysex.reportConfig([31, 15, 5, 7]))
        .config;
    expect(config.midiChannel, 16);
    expect([
      config.omni,
      config.modulationMuted,
      config.delayMuted,
      config.reverbMuted,
      config.globalMute,
      config.globalEq,
      config.midiLearn,
      config.speakerConnected,
      config.modified,
      config.fxAccess,
    ], everyElement(isTrue));
    expect(() => config.bytes[1] = 0, throwsUnsupportedError);
    expect(() => Gm36Sysex.reportConfig([0, 0]), throwsArgumentError);
    expect(
      () => Gm36Sysex.decode(hex('F0 00 20 44 00 10 00 06 00 50 00 00 52 F7')),
      throwsFormatException,
    );
  });

  test('Ctrlr request vectors and strict read-only gate', () {
    expect(Gm36Sysex.requestBank(), hex('F0 00 20 44 00 10 00 05 00 01 00 F7'));
    expect(
      Gm36Sysex.requestEditBuffer(),
      hex('F0 00 20 44 00 10 00 05 00 00 7F 7F 00 01 F7'),
    );
    expect(
      Gm36Sysex.requestConfig(),
      hex('F0 00 20 44 00 10 00 05 00 10 11 F7'),
    );
    for (final data in [
      Gm36Sysex.requestBank(),
      Gm36Sysex.requestConfig(),
      Gm36Sysex.requestEditBuffer(),
      for (var i = 0; i < 128; i++) Gm36Sysex.requestPreset(i),
    ]) {
      expect(Gm36Sysex.isReadRequest(data), isTrue);
      expect(GmSysex.isReadRequest(data), isFalse);
      expect(() => GmSysex.decode(data), throwsFormatException);
      for (var offset = 0; offset < data.length; offset++) {
        final altered = data.toList()..[offset] ^= 1;
        expect(Gm36Sysex.isReadRequest(altered), isFalse);
      }
    }
    for (final blocked in [
      startup,
      Gm36Sysex.reportParameter(56, 200),
      Gm36Midi.program(1, 40),
      Gm36Midi.control(1, 30, 127),
      hex('F0 00 20 44 00 10 00 05 00 04 50 00 7F 2A F7'),
      hex('F0 00 20 44 00 10 00 05 00 00 7F 7F 01 00 F7'),
      hex('F0 00 20 44 00 10 00 05 00 00 01 01 00 01 F7'),
    ]) {
      expect(Gm36Sysex.isReadRequest(blocked), isFalse);
    }
  });

  test(
    'all records survive a bank round trip and foreign models fail closed',
    () {
      final bank = List.generate(
        128,
        (slot) => GmPreset.fromBytes(
          List.filled(32, 0)
            ..[1] = slot
            ..[28] = slot
            ..[30] = 65
            ..[31] = slot % 80,
        ),
      );
      final data = Gm36Sysex.reportBank(bank);
      expect(data, hasLength(4108));
      final decoded = Gm36Sysex.decode(data);
      expect(decoded.command, 0x41);
      expect(decoded.bank.last.bytes[28], 127);
      expect(Gm36Sysex.reportBank(decoded.bank), data);
      expect(() => GmSysex.decode(data), throwsFormatException);
      expect(
        () => Gm36Sysex.decode(GmSysex.reportBank(bank)),
        throwsFormatException,
      );
      expect(
        () => Gm36Sysex.decode(GmSysex.requestBank()),
        throwsFormatException,
      );
      expect(() => Gm36Sysex.decode(data.sublist(1)), throwsFormatException);
      expect(
        () => Gm36Sysex.reportBank(bank.skip(1).toList()),
        throwsArgumentError,
      );
      data[4105] = 127;
      data[4106] = data.take(4106).reduce((a, b) => a ^ b) & 127;
      expect(() => Gm36Sysex.decode(data), throwsFormatException);
    },
  );

  test('identity hypothesis remains separate from the GM40 reply', () {
    final reply = hex('F0 7E 00 06 02 00 20 44 10 00 06 00 31 2E 30 30 F7');
    expect(Gm36Identity.tryDecode(reply)?.firmware, '1.00');
    expect(GmIdentity.tryDecode(reply), isNull);
    reply[10] = 9;
    expect(Gm36Identity.tryDecode(reply), isNull);
    expect(GmIdentity.tryDecode(reply)?.firmware, '1.00');
  });
}
