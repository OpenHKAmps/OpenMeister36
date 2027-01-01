import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/amp/gm36.dart';
import 'package:openmeister36/library/binary_plist.dart';
import 'package:openmeister36/library/gm36.dart';

Gm36Library _bank(int offset) => Gm36Library(
  name: 'Set 36 🎸',
  readOnly: true,
  activePresetNumber: 127,
  presets: List.generate(128, (slot) {
    final step = slot + offset;
    return Gm36Preset.fromSysex(
      {
        ...gm36CcToSysex(gm36DefaultValues),
        12: step,
        4: step,
        56: step,
        30: step % 5 * 31,
        31: step % 4 * 42,
        64: step.isOdd ? 127 : 0,
      },
      name: 'Écho $step',
      author: 'ギター',
    );
  }),
);

void main() {
  test(
    'An exact blank and a fractional edit can have identical wire bytes',
    () {
      final blank = Gm36Preset.empty();
      final memory = Gm36Library(
        name: 'New library',
        presets: List.filled(128, blank),
      );
      final graph =
          BinaryPlistReader.decode(memory.encode()) as Map<String, Object>;
      final slots = (graph[r'$objects'] as List<Object>)
          .whereType<Map<String, Object>>()
          .where((object) => object.containsKey('presetNumber'));
      expect(slots, hasLength(128));
      final first = slots.singleWhere((object) => object['presetNumber'] == 0);
      for (final key in const [
        'gain',
        'volume',
        'bass',
        'mid',
        'treble',
        'presence',
        'resonance',
      ]) {
        expect((first[key] as PlistReal).value, 50.0);
      }
      first['gain'] = const PlistReal(50.01, wide: true);
      final decoded = Gm36Library.decode(BinaryPlistWriter.encode(graph));
      expect(decoded.presets[0].toSysex(), decoded.presets[1].toSysex());
      expect(decoded.presets[0].isEmptyPreset, isFalse);
      expect(decoded.presets[1].isEmptyPreset, isTrue);
    },
  );

  test(
    'GM36 archives preserve all packed modulation and delay codes and metadata',
    () {
      for (final start in [0, 128]) {
        final bank = _bank(start);
        final decoded = Gm36Library.decode(bank.encode());
        expect(decoded.name, bank.name);
        expect(decoded.readOnly, isTrue);
        expect(decoded.activePresetNumber, 127);
        for (final (index, slot) in decoded.presets.indexed) {
          expect(slot.name, bank.presets[index].name);
          expect(slot.author, bank.presets[index].author);
          expect(slot.toSysex(), bank.presets[index].toSysex());
          expect(slot.copyWith(values: slot.values).toSysex(), slot.toSysex());
          expect(slot.copyWith(values: {57: 0}).toSysex(), {
            ...slot.toSysex(),
            57: 0,
          });
        }
      }
    },
  );

  test('archive identity is enforced for both root and nested records', () {
    final bytes = _bank(0).encode();
    final graph = BinaryPlistReader.decode(bytes) as Map<String, Object>;
    final objects = graph[r'$objects'] as List<Object>;
    final classes = objects.whereType<Map<String, Object>>().where(
      (e) => e.containsKey(r'$classname'),
    );
    final presetClass = classes.singleWhere(
      (e) => e[r'$classname'] == 'GM36Preset',
    );
    expect(classes.any((e) => e[r'$classname'] == 'GM36Memory'), isTrue);
    expect(
      objects.whereType<Map<String, Object>>().singleWhere(
        (e) => e.containsKey('readonly'),
      )['readonly'],
      isTrue,
    );
    // Vary one class at a time so the root and nested guards are
    // independently exercised on otherwise valid archives.
    final rootClass = classes.singleWhere(
      (e) => e[r'$classname'] == 'GM36Memory',
    );
    final originalRoot = Map.of(rootClass);
    rootClass[r'$classname'] = 'GM40Memory';
    rootClass[r'$classes'] = ['GM40Memory', 'NSObject'];
    expect(
      () => Gm36Library.decode(BinaryPlistWriter.encode(graph)),
      throwsFormatException,
    );
    rootClass.addAll(originalRoot);
    expect(
      Gm36Library.decode(BinaryPlistWriter.encode(graph)).presets,
      hasLength(128),
    );
    presetClass[r'$classname'] = 'GM40Preset';
    presetClass[r'$classes'] = ['GM40Preset', 'NSObject'];
    expect(
      () => Gm36Library.decode(BinaryPlistWriter.encode(graph)),
      throwsFormatException,
    );
  });

  test('GM36Remote v1 keys, numeric types and older protection spelling', () {
    final graph =
        BinaryPlistReader.decode(_bank(0).encode()) as Map<String, Object>;
    final records = (graph[r'$objects'] as List<Object>)
        .whereType<Map<String, Object>>();
    final memory = records.singleWhere(
      (r) => r.containsKey('activePresetNumber'),
    );
    expect(
      memory.keys,
      unorderedEquals([
        r'$class',
        'version',
        'name',
        'readonly',
        'presets',
        'activePresetNumber',
      ]),
    );
    expect(memory['version'], 1);
    expect(memory['readonly'], isTrue);
    final preset = records.firstWhere((r) => r.containsKey('presetNumber'));
    expect(preset['version'], 1);
    expect(preset['name'], isA<Uid>());
    expect(preset['author'], isA<Uid>());
    for (final key in [
      'presetBank',
      'presetNumber',
      'modType',
      'soundChannel',
      'speakerPower',
    ]) {
      expect(preset[key], isA<int>(), reason: key);
    }
    for (final key in ['boost', 'fxLoop', 'noiseGate', 'speakerOff']) {
      expect(preset[key], isA<bool>(), reason: key);
    }
    for (final key in [
      'reverbLevel',
      'modIntensity',
      'modRate',
      'delayLevel',
      'delayFeedback',
      'delayTime',
      'resonance',
      'presence',
      'volume',
      'gain',
      'treble',
      'mid',
      'bass',
    ]) {
      expect((preset[key] as PlistReal).wide, isFalse, reason: key);
    }
    final original = BinaryPlistWriter.encode(graph);
    memory['readOnly'] = false;
    expect(
      () => Gm36Library.decode(BinaryPlistWriter.encode(graph)),
      throwsFormatException,
    );
    memory['readOnly'] = memory.remove('readonly')!;
    final legacy = Gm36Library.decode(BinaryPlistWriter.encode(graph));
    expect(legacy.readOnly, isTrue);
    expect(legacy.encode(), original);
    memory['readOnly'] = false;
    expect(
      Gm36Library.decode(BinaryPlistWriter.encode(graph)).readOnly,
      isFalse,
    );
    memory.remove('readOnly');
    expect(
      () => Gm36Library.decode(BinaryPlistWriter.encode(graph)),
      throwsFormatException,
    );
  });

  test(
    'legacy text spelling and one-based numbers preserve complete 36 banks',
    () {
      final bank = _bank(0);
      final content = utf8.decode(Gm36TextBank.encode(bank));
      final text = content
          .replaceAll('treble=', 'treeble=')
          .replaceAll('\n', '\r\n');
      final imported = Gm36TextBank.decode(utf8.encode(text), name: 'Test');
      for (final (index, preset) in imported.presets.indexed) {
        expect(preset.toSysex(), bank.presets[index].toSysex());
        expect(preset.name, bank.presets[index].name);
      }
      expect(
        () => Gm36TextBank.decode(
          utf8.encode(text.replaceFirst('number=128', 'number=1')),
          name: 'Duplicate',
        ),
        throwsFormatException,
      );
      final single = Gm36TextBank.encodePreset(bank.presets.last);
      expect(
        Gm36TextBank.decodePreset(single).toSysex(),
        bank.presets.last.toSysex(),
      );
      expect(
        () => Gm36TextBank.decode(single, name: 'Partial'),
        throwsFormatException,
      );
    },
  );

  test(
    'single preset accepts comments and normalizes selectors, not levels',
    () {
      final preset = _bank(0).presets.first;
      final input = utf8
          .decode(Gm36TextBank.encodePreset(preset))
          .replaceFirst('[preset]', '[preset]\nnumber=128\n# notes\n; comment')
          .replaceFirst('name=Écho 0', 'name=  A = B  ')
          .replaceFirst('channelType=0', 'channelType=255')
          .replaceFirst('powerSoak=0', 'powerSoak=94')
          .replaceFirst('channelBoost=0', 'channelBoost=1')
          .replaceFirst('gain=0', 'gain=253');
      final result = Gm36TextBank.decodePreset(utf8.encode(input));
      expect(result.name, 'A = B');
      expect(result.author, preset.author);
      expect(result.toSysex(), {
        ...preset.toSysex(),
        31: 126,
        30: 93,
        64: 127,
        56: 253,
      });
      for (final invalid in [
        input.replaceFirst('number=128', 'number=129'),
        input.replaceFirst('gain=253', 'gain=256'),
        input.replaceFirst('gain=253', ''),
        input.replaceFirst('A = B', 'x' * 65),
        input.replaceFirst('A = B', 'A\u0000B'),
        '$input\ntreeble=2',
        '$input\nunknown=0',
        '$input\n$input',
      ]) {
        expect(
          () => Gm36TextBank.decodePreset(utf8.encode(invalid)),
          throwsFormatException,
        );
      }
    },
  );

  test('line-delimited imports require 128 numbered records and canonical selectors', () {
    String line(int index) => jsonEncode({
      'nr': index,
      'name': 'Synthetic $index',
      'modIntensity': 1,
      'delTime': 2,
      'modRate': 255,
      'peqBass': 3,
      'peqMid': 4,
      'peqTreble': 5,
      'paeResonance': 6,
      'paePresence': 7,
      'delFeedback': 8,
      'delLevel': 9,
      'revLevel': 10,
      'power4state': 93,
      'cha4state': 84,
      'chaGain': 11,
      'chaVolume': 12,
      'fxloop': true,
      'noisegate': false,
      'boost': true,
    });
    final data = List.generate(128, line).reversed.join('\n');
    Gm36Library decode(String text) =>
        Gm36TextBank.decode(utf8.encode(text), name: 'JSON');
    final bank = decode(data);
    expect(bank.presets.first.name, 'Synthetic 0');
    expect(bank.presets.last.toSysex(), {
      1: 1,
      4: 2,
      12: 255,
      21: 3,
      22: 4,
      23: 5,
      24: 6,
      25: 7,
      27: 8,
      28: 9,
      29: 10,
      30: 93,
      31: 84,
      56: 11,
      57: 12,
      55: 127,
      63: 0,
      64: 127,
    });
    for (final bad in [
      line(0),
      data.replaceFirst('"power4state":93', '"power4state":3'),
      data.replaceFirst('"boost":true', '"boost":2'),
      data.replaceFirst('"nr":127', '"nr":1'),
    ]) {
      expect(() => decode(bad), throwsFormatException);
    }
  });
}
