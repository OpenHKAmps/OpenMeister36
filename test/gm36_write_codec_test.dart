import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/settings.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset, GmSysex;

Gm36Config _report(List<int> flags) =>
    Gm36Sysex.decode(Gm36Sysex.reportConfig(flags)).config;

List<int> _change(List<int> data, int offset, int value) {
  final bytes = data.toList();
  bytes[bytes.length - 2] ^= bytes[offset] ^ value;
  bytes[offset] = value;
  return bytes;
}

void main() {
  // Synthetic vectors calculated independently from the candidate framing.
  // These are not captures from a GrandMeister 36.
  const header = [0xf0, 0, 32, 68, 0, 16, 0, 5, 0];
  final preset = GmPreset.fromBytes(
    List.filled(32, 0)
      ..[26] = 11
      ..[30] = 64
      ..[31] = 16,
  );

  test('universal identity query is exact and separate from GM36 frames', () {
    final message = Gm36Identity.request();
    expect(message, [0xf0, 126, 127, 6, 1, 0xf7]);
    expect(Gm36Identity.isRequest(message), isTrue);
    expect(Gm36Sysex.isReadRequest(message), isFalse);
    for (var i = 0; i < message.length; i++) {
      expect(Gm36Identity.isRequest(message.toList()..[i] ^= 1), isFalse);
    }
    expect(Gm36Identity.isRequest([...message, 0]), isFalse);
  });

  test('slot and edit-buffer addresses, parameters and ACK are distinct', () {
    final panel = Gm36Sysex.writeEditBuffer(preset);
    final last = Gm36Sysex.writePreset(127, preset);
    final parameter = Gm36Sysex.writeParameter(29, 200);
    expect(panel, [...header, 64, 127, 127, 0, ...preset.bytes, 0x1a, 247]);
    expect(last, [...header, 64, 0, 0, 127, ...preset.bytes, 0x65, 247]);
    expect(parameter, [...header, 4, 29, 1, 72, 0x51, 247]);
    expect(Gm36Sysex.decode(parameter).value, 200);
    expect(Gm36Sysex.decode(panel).isEditBuffer, isTrue);
    expect(Gm36Sysex.reportAck(true), [
      240,
      0,
      32,
      68,
      0,
      16,
      0,
      6,
      0,
      79,
      127,
      0x32,
      247,
    ]);
    expect(Gm36Sysex.decode(Gm36Sysex.reportAck(false)).acknowledged, isFalse);
    expect(() => Gm36Sysex.writePreset(128, preset), throwsRangeError);
    expect(() => Gm36Sysex.writeParameter(80, 127), throwsArgumentError);
    expect(() => Gm36Sysex.writeParameter(29, 256), throwsRangeError);
    expect(
      () => Gm36Sysex.decode(_change(panel, 12, 1)),
      throwsFormatException,
    );
    expect(
      () => Gm36Sysex.decode(_change(last, 11, 127)),
      throwsFormatException,
    );
    expect(
      () => Gm36Sysex.decode(_change(parameter, 10, 80)),
      throwsFormatException,
    );
    expect(
      () => Gm36Sysex.decode(_change(parameter, 11, 2)),
      throwsFormatException,
    );
    expect(
      () => Gm36Sysex.decode(_change(Gm36Sysex.reportAck(true), 7, 5)),
      throwsFormatException,
    );
    for (var slot = 0; slot < 128; slot++) {
      final data = Gm36Sysex.writePreset(slot, preset);
      final frame = Gm36Sysex.decode(data);
      expect(frame.slot, slot);
      expect(frame.preset.bytes, preset.bytes);
      expect(frame.isEditBuffer, isFalse);
      expect(frame.fromAmp, isFalse);
      expect(Gm36Sysex.isReadRequest(data), isFalse);
      expect(() => GmSysex.decode(data), throwsFormatException);
    }
  });

  test('setup preserves mute and Learn, never outputs dynamic status', () {
    final base = _report([16, 9, 1, 7]);
    final write = Gm36Settings.edit(
      base,
      midiChannel: 16,
      omni: false,
      globalEq: true,
    );
    expect(write, [...header, 80, 15, 9, 5, 0, 0x52, 247]);
    expect(Gm36Sysex.isReadRequest(write), isFalse);
    expect(Gm36Settings.isWrite(write), isTrue);
    final predicted = Gm36Settings.apply(base, write);
    expect(predicted.bytes, [15, 9, 5, 7]);
    expect(Gm36Settings.matches(predicted, _report([15, 9, 5, 0])), isTrue);
    expect(Gm36Settings.matches(predicted, _report([15, 9, 1, 0])), isFalse);
    final outbound = Gm36Sysex.decode(write).config;
    expect(Gm36Settings.canEdit(outbound), isFalse);
    expect(Gm36Settings.matches(predicted, outbound), isFalse);
    expect(() => Gm36Settings.edit(outbound), throwsFormatException);
    expect(() => Gm36Settings.edit(base, midiChannel: 0), throwsRangeError);
    expect(() => Gm36Settings.edit(base, midiChannel: 17), throwsRangeError);
    for (final (offset, value) in [(10, 32), (11, 16), (12, 64), (13, 1)]) {
      expect(Gm36Settings.isWrite(_change(write, offset, value)), isFalse);
    }
    for (final (offset, value) in [(11, 0), (12, 4)]) {
      expect(
        () => Gm36Settings.apply(base, _change(write, offset, value)),
        throwsFormatException,
      );
    }
    for (final flags in [
      [32, 0, 0, 0],
      [0, 16, 0, 0],
      [0, 0, 2, 0],
      [0, 0, 8, 0],
      [0, 0, 16, 0],
      [0, 0, 64, 0],
      [0, 0, 0, 8],
    ]) {
      final unknown = _report(flags);
      expect(unknown.bytes, flags);
      expect(Gm36Settings.canEdit(unknown), isFalse);
      expect(() => Gm36Settings.edit(unknown), throwsFormatException);
    }
  });

  test(
    'official setup masks keep output mute separate from three bypasses',
    () {
      for (var mask = 0; mask < 16; mask++) {
        final status = _report([16, mask, 36, 7]);
        expect(status.globalMute, mask.isOdd);
        expect(status.modulationMuted, mask & 2 != 0);
        expect(status.delayMuted, mask & 4 != 0);
        expect(status.reverbMuted, mask & 8 != 0);
        expect(status.globalSoak, isTrue);
        final edit = Gm36Settings.edit(status, globalEq: false);
        expect(Gm36Sysex.decode(edit).payload, [16, mask, 32, 0]);
        final mode = Gm36Settings.edit(status, globalSoak: false);
        expect(Gm36Sysex.decode(mode).payload, [16, mask, 4, 0]);
      }
      final menus = _report([0, 0, 26, 8]);
      expect(
        menus.midiMenu && menus.globalMenu && menus.testMode && menus.powerFail,
        isTrue,
      );
      expect(Gm36Settings.canEdit(menus), isFalse);
    },
  );

  test(
    'only the official member with numeric firmware opens the soak gate',
    () {
      Gm36Identity? identity(int member, String firmware, {int id = 0}) =>
          Gm36Identity.tryDecode([
            240,
            126,
            id,
            6,
            2,
            0,
            32,
            68,
            16,
            0,
            member,
            0,
            ...firmware.codeUnits,
            247,
          ]);
      expect(identity(5, '1.00')!.supportsGlobalSoak, isTrue);
      expect(identity(5, '0.99')!.supportsGlobalSoak, isFalse);
      expect(identity(5, '1e10')!.supportsGlobalSoak, isFalse);
      expect(identity(5, '1.00', id: 1), isNull);
      expect(identity(6, '1.00')!.supportsGlobalSoak, isFalse);
      expect(identity(9, '1.00'), isNull);
    },
  );
}
