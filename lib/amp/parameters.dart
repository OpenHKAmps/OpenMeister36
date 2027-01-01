/// A control shared by the GrandMeister editor and its model profiles.
///
/// All values here are seven-bit MIDI data. The numbers displayed on the
/// physical amp, packed SysEx values and file formats have different units.
/// See docs/gm36-parameters.md for the evidence behind each transformation.
final class AmpParameter {
  const AmpParameter._(
    this.cc,
    this.id,
    this.label, {
    this.choices = const [],
    this.isTransient = false,
    this.initial = 0,
    this._sectors = const [],
  });

  /// Power Soak uses five MIDI sectors on both GrandMeister models.
  /// The two highest wattages differ. The precise GM36 boundaries are inferred.
  const AmpParameter._powerSoak(List<String> levels)
    : this._(
        30,
        'powerSoak',
        'Power Soak',
        choices: levels,
        sectors: const [0, 26, 52, 78, 102],
      );

  static const powerSoak36 = AmpParameter._powerSoak([
    'Silent',
    '1 W',
    '5 W',
    '18 W',
    '36 W',
  ]);

  /// Decimal MIDI controller from the corresponding model's MIDI chart.
  final int cc;
  final String id;
  final String label;

  /// An empty list means this parameter is continuous.
  final List<String> choices;

  /// Not stored independently in a GrandMeister SysEx preset. Still usable live.
  final bool isTransient;

  /// A starting value for the offline editor, unrelated to factory settings.
  final int initial;
  final List<int> _sectors;

  bool get isSwitch => choices.length == 2;

  /// Converts a received value to a choice index or a continuous value.
  int indexFor(int raw) {
    RangeError.checkValueInInterval(raw, 0, 127, 'raw');
    if (choices.isEmpty) return raw;
    if (_sectors.isNotEmpty) {
      return _sectors.lastIndexWhere((low) => raw >= low);
    }
    return (raw * choices.length) ~/ 128;
  }

  /// Selects a representative value within a sector. For modulation type
  /// this selects the first rate. Use [modulationControl] to retain speed.
  int rawFor(int index) {
    if (choices.isEmpty) {
      return RangeError.checkValueInInterval(index, 0, 127, 'index');
    }
    RangeError.checkValidIndex(index, choices, 'index');
    return switch (cc) {
      12 => index * 32,
      30 => index * 31,
      31 => index * 42,
      _ => index * 127,
    };
  }

  String display(int raw) {
    final index = indexFor(raw);
    if (choices.isNotEmpty) return choices[index];
    if (cc == 4) return '${delayMsForRaw(raw)} ms';
    return raw.toString();
  }
}

const _switch = ['Off', 'On'];

/// Independent eight-bit GM36 preset levels. Delay Time has its own
/// conversion. The rate and type share a byte. This defines editor precision,
/// not the resolution of a physical CC command.
const nativeLevelFields = <int>{
  1, // Modulation intensity
  21, 22, 23, 24, 25, // Bass, Mid, Treble, Resonance, Presence
  27, 28, 29, // Delay feedback, Delay level, Reverb level
  56, 57, // Gain and channel Volume
};

/// The thirteen transient eight-bit fields in GM36Remote's outgoing map.
/// Modulation packs the type and six-bit rate into field 12.
const gm36NativeFields = {...nativeLevelFields, 4, 12};

/// Parameters in manual order. Physical Master and gate threshold have no CC.
const List<AmpParameter> parameters = [
  AmpParameter._(1, 'modIntensity', 'Mod intensity'),
  AmpParameter._(4, 'delayTime', 'Delay time', initial: 44),
  AmpParameter._(
    7,
    'softVolume',
    'Volume pedal',
    isTransient: true,
    initial: 127,
  ),
  AmpParameter._(9, 'mute', 'Mute', choices: _switch, isTransient: true),
  AmpParameter._(
    12,
    'modType',
    'Modulation type',
    choices: ['Chorus', 'Flanger', 'Phaser', 'Tremolo'],
  ),
  AmpParameter._(20, 'softGain', 'Gain pedal', isTransient: true, initial: 127),
  AmpParameter._(21, 'bass', 'Bass', initial: 64),
  AmpParameter._(22, 'mid', 'Mid', initial: 64),
  AmpParameter._(23, 'treble', 'Treble', initial: 64),
  AmpParameter._(24, 'resonance', 'Resonance', initial: 64),
  AmpParameter._(25, 'presence', 'Presence', initial: 64),
  AmpParameter._(26, 'modRate', 'Mod speed', initial: 32),
  AmpParameter._(27, 'feedback', 'Feedback', initial: 32),
  AmpParameter._(28, 'delayLevel', 'Delay level'),
  AmpParameter._(29, 'reverbLevel', 'Reverb level', initial: 18),
  AmpParameter._powerSoak(['Silent', '1 W', '5 W', '20 W', '40 W']),
  AmpParameter._(
    31,
    'channel',
    'Channel',
    choices: ['Clean', 'Crunch', 'Lead', 'Ultra'],
  ),
  AmpParameter._(
    52,
    'modOn',
    'Modulation',
    choices: _switch,
    isTransient: true,
  ),
  AmpParameter._(53, 'delayOn', 'Delay', choices: _switch, isTransient: true),
  AmpParameter._(
    54,
    'reverbOn',
    'Reverb',
    choices: _switch,
    isTransient: true,
    initial: 127,
  ),
  AmpParameter._(55, 'fxLoop', 'FX loop', choices: _switch),
  AmpParameter._(56, 'gain', 'Gain', initial: 36),
  AmpParameter._(57, 'volume', 'Volume', initial: 48),
  AmpParameter._(63, 'noiseGate', 'Noise gate', choices: _switch),
  AmpParameter._(64, 'boost', 'Boost', choices: _switch),
];

final Map<int, AmpParameter> byCc = Map.unmodifiable({
  for (final parameter in parameters) parameter.cc: parameter,
});

final Map<int, int> defaultValues = Map.unmodifiable({
  for (final parameter in parameters) parameter.cc: parameter.initial,
});

/// Delay Time uses the GM36 preset and archive scale. Round only when
/// displaying milliseconds or selecting the final eight-bit value.
double delayMsForCode(int code) {
  RangeError.checkValueInInterval(code, 0, 255, 'code');
  return 51 + code * 1309 / 255;
}

/// Quantize once, directly from a tap interval or 60000 / BPM.
int delayCodeForMs(num ms) {
  if (!ms.isFinite) throw ArgumentError.value(ms, 'ms');
  return ((ms.clamp(51, 1360) - 51) * 255 / 1309).round();
}

/// Linear CC scale based on the manual's 128 steps and two endpoints.
/// Milliseconds are estimates, not measurements of the attached amplifier.
int delayMsForRaw(int raw) {
  RangeError.checkValueInInterval(raw, 0, 127, 'raw');
  return 51 + (1309 * raw / 127).round();
}

/// Saturates out-of-range intervals. Callers should reject stale taps first.
int delayRawForMs(int ms) => ((ms.clamp(51, 1360) - 51) * 127 / 1309).round();

/// Choose a single representative for each pair of CC26 values. Preserve
/// both endpoints so a full turn travels from 0 to 127 on the controller.
int modulationRateControl(int step) {
  RangeError.checkValueInInterval(step, 0, 63, 'step');
  return (step * 127 / 63).round();
}

/// CC12 spans four quarters. Only five bits of speed fit in a quarter.
/// CC26 provides finer adjustment within the current type.
int modulationControl(int typeIndex, int speed) {
  RangeError.checkValueInInterval(speed, 0, 127, 'speed');
  return byCc[12]!.rawFor(typeIndex) | (speed >> 2);
}
