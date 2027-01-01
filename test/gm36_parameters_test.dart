import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/amp/gm36.dart';
import 'package:openmeister36/amp/parameters.dart';

void main() {
  test('manual 1.4 §8.2 covers exactly 25 named controllers', () {
    const chart = {
      1: 'modIntensity',
      4: 'delayTime',
      7: 'softVolume',
      9: 'mute',
      12: 'modType',
      20: 'softGain',
      21: 'bass',
      22: 'mid',
      23: 'treble',
      24: 'resonance',
      25: 'presence',
      26: 'modRate',
      27: 'feedback',
      28: 'delayLevel',
      29: 'reverbLevel',
      30: 'powerSoak',
      31: 'channel',
      52: 'modOn',
      53: 'delayOn',
      54: 'reverbOn',
      55: 'fxLoop',
      56: 'gain',
      57: 'volume',
      63: 'noiseGate',
      64: 'boost',
    };
    expect(gm36Parameters, hasLength(chart.length));
    expect(gm36ByCc.map((cc, p) => MapEntry(cc, p.id)), chart);
    expect(gm36DefaultValues.keys, orderedEquals(chart.keys));
    for (final p in gm36Parameters) {
      expect(p.display(gm36DefaultValues[p.cc]!), isNotEmpty);
    }
    expect(() => gm36DefaultValues[30] = 127, throwsUnsupportedError);
    expect(() => gm36ByCc[30] = byCc[30]!, throwsUnsupportedError);
    expect(() => gm36Parameters.clear(), throwsUnsupportedError);
  });

  test('CC30 separates reported live values from preset representatives', () {
    // Power Soak reports in the public GM36 discussion, see the source notes.
    const reports = [0, 32, 64, 95, 127];
    const representatives = [0, 31, 62, 93, 124];
    const labels = ['Silent', '1 W', '5 W', '18 W', '36 W'];
    final soak = gm36ByCc[30]!;
    expect(soak.choices, labels);
    for (var i = 0; i < labels.length; i++) {
      final cc = gm36SysexToCc({30: reports[i]});
      expect(cc[30], representatives[i]);
      expect(soak.display(cc[30]!), labels[i]);
      expect(gm36CcToSysex({30: reports[i]}), {30: representatives[i]});
    }
    expect(byCc[30]!.choices, ['Silent', '1 W', '5 W', '20 W', '40 W']);
  });

  test(
    'provisional switch and selector boundaries cover all seven-bit inputs',
    () {
      const channels = ['Clean', 'Crunch', 'Lead', 'Ultra'];
      const effects = ['Chorus', 'Flanger', 'Phaser', 'Tremolo'];
      for (var raw = 0; raw < 128; raw++) {
        expect(gm36ByCc[12]!.display(raw), effects[raw ~/ 32]);
        expect(gm36ByCc[31]!.display(raw), channels[raw ~/ 32]);
        final sector = [25, 51, 77, 101, 127].indexWhere((high) => raw <= high);
        expect(gm36ByCc[30]!.indexFor(raw), sector);
        for (final cc in [9, 52, 53, 54, 55, 63, 64]) {
          expect(gm36ByCc[cc]!.display(raw), raw < 64 ? 'Off' : 'On');
        }
      }
    },
  );

  test('delay uses 128 distinct estimates across the documented endpoints', () {
    expect(gm36DelayMsForRaw(0), 51);
    expect(gm36DelayMsForRaw(127), 1360);
    for (var cc = 0; cc < 128; cc++) {
      final ms = gm36DelayMsForRaw(cc);
      expect(gm36DelayRawForMs(ms), cc);
      expect(gm36ByCc[4]!.display(cc), '$ms ms');
    }
    expect(gm36DelayRawForMs(0), 0);
    expect(gm36DelayRawForMs(1500), 127);
    expect(() => gm36DelayMsForRaw(-1), throwsRangeError);
  });

  test('edits preserve every other raw byte and skip live-only controls', () {
    final seed = gm36CcToSysex(gm36DefaultValues);
    expect(seed, hasLength(18));
    expect(
      gm36CcToSysex({
        for (final cc in [7, 9, 20, 52, 53, 54]) cc: 127,
      }),
      isEmpty,
    );
    for (var byte = 0; byte <= 255; byte++) {
      final raw = {...seed, 12: byte, 57: 255 - byte, 4: byte, 99: 17};
      final projected = gm36SysexToCc(raw);
      expect(projected.containsKey(99), isFalse);
      expect(projected[12], (byte >> 6) * 32);
      expect(projected[26]! >> 1, byte & 63);
      final edited = gm36CcToSysex({...projected, 56: 127}, original: raw);
      expect(edited, {...raw, 56: 255});
    }
  });

  test('single parameter reports and partial modulation edits', () {
    expect(gm36SysexToCc({57: 249}), {57: 124});
    expect(gm36CcToSysex({12: 96}, original: {12: 45}), {12: 237});
    expect(gm36CcToSysex({26: 127}, original: {12: 128}), {12: 191});
    expect(() => gm36CcToSysex({26: 40}), throwsArgumentError);
    expect(() => gm36SysexToCc({12: 256}), throwsFormatException);
    expect(() => gm36SysexToCc({30: 128}), throwsFormatException);
    expect(() => gm36CcToSysex({56: -1}), throwsRangeError);
  });
}
