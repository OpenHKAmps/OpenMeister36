/// Alternate line-delimited .gm36 records recognized by the Ctrlr editor.
/// No original phone application file has been verified. Only complete banks
/// with unambiguous selector positions are eligible for import.
library;

import 'dart:convert';

import 'archive.dart';

abstract final class Gm36Json {
  static const _knobs = {
    'modIntensity': 1,
    'delTime': 4,
    'modRate': 12,
    'peqBass': 21,
    'peqMid': 22,
    'peqTreble': 23,
    'paeResonance': 24,
    'paePresence': 25,
    'delFeedback': 27,
    'delLevel': 28,
    'revLevel': 29,
    'power4state': 30,
    'cha4state': 31,
    'chaGain': 56,
    'chaVolume': 57,
  };
  static const _switches = {'fxloop': 55, 'noisegate': 63, 'boost': 64};

  static List<ArchivePreset> decode(String content) {
    final slots = <int, ArchivePreset>{};
    for (final (lineIndex, line) in LineSplitter.split(content).indexed) {
      if (line.trim().isEmpty) continue;
      final problem = FormatException(
        'Invalid GM36 JSON on line ${lineIndex + 1}',
      );
      if (line.length > 8192) throw problem;
      final row = jsonDecode(line);
      if (row is! Map<String, dynamic> ||
          row.length != _knobs.length + _switches.length + 2) {
        throw problem;
      }
      final slot = row['nr'];
      final name = row['name'];
      if (slot is! int ||
          slot < 0 ||
          slot >= 128 ||
          slots.containsKey(slot) ||
          name is! String ||
          name.length > 1024) {
        throw problem;
      }
      final raw = <int, int>{};
      for (final field in _knobs.entries) {
        final value = row[field.key];
        if (value is! int) throw problem;
        raw[field.value] = value;
      }
      for (final field in _switches.entries) {
        final value = row[field.key];
        if (value is! bool) throw problem;
        raw[field.value] = value ? 127 : 0;
      }
      slots[slot] = ArchivePreset.fromSysex(raw, name: name);
    }
    if (slots.length != 128) {
      throw const FormatException('Expected all 128 GM36 JSON slots');
    }
    return [for (var slot = 0; slot < 128; slot++) slots[slot]!];
  }
}
