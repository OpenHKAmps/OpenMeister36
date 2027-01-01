import 'dart:typed_data';

import 'gm36.dart';

/// Candidate four-byte GM36 setup. Never edit unknown flags, mute settings,
/// MIDI Learn or hardware-reported status. Only a report may be a baseline.
abstract final class Gm36Settings {
  static bool canEdit(Gm36Config base) => base.fromAmp && base.hasKnownFields;

  static Uint8List edit(
    Gm36Config base, {
    int? midiChannel,
    bool? omni,
    bool? globalEq,
    bool? globalSoak,
  }) => Gm36Sysex.writeConfig(
    base,
    midiChannel: midiChannel,
    omni: omni,
    globalEq: globalEq,
    globalSoak: globalSoak,
  );

  static Gm36Config _decodeWrite(List<int> message) {
    if (message.length != 16) {
      throw const FormatException('Unexpected GM36 setup length');
    }
    final frame = Gm36Sysex.decode(message);
    if (frame.command != 0x50 || frame.fromAmp) {
      throw const FormatException('Expected an outbound GM36 setup message');
    }
    return frame.config;
  }

  /// A structural check alone cannot detect a changed mute or Learn bit.
  /// The transport must call [apply] with the connected device's report.
  static bool isWrite(List<int> message) {
    try {
      _decodeWrite(message);
      return true;
    } on FormatException {
      return false;
    }
  }

  static Gm36Config apply(Gm36Config base, List<int> message) {
    final next = _decodeWrite(message);
    if (!canEdit(base) ||
        next.bytes[1] != base.bytes[1] ||
        next.midiLearn != base.midiLearn) {
      throw const FormatException(
        'Setup would alter unknown flags, mutes or MIDI Learn',
      );
    }
    final bytes = next.bytes.toList()..[3] = base.bytes[3];
    return Gm36Sysex.decode(Gm36Sysex.reportConfig(bytes)).config;
  }

  /// Dynamic status can change between reads. All other bits must match.
  static bool matches(Gm36Config expected, Gm36Config actual) =>
      canEdit(expected) &&
      canEdit(actual) &&
      expected.bytes[0] == actual.bytes[0] &&
      expected.bytes[1] == actual.bytes[1] &&
      expected.bytes[2] == actual.bytes[2];
}
