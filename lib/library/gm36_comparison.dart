import '../amp/gm36.dart';
import '../amp/parameters.dart' show nativeLevelFields;
import '../protocol/gm36.dart';
import '../protocol/sysex.dart' show GmPreset;
import 'gm36.dart';

/// Only continuous level fields have a pair of native 0–255 meter values.
/// Labels and credits are arbitrary text and must never drive a meter.
typedef Gm36FieldChange = ({
  String label,
  String before,
  String after,
  ({int before, int after})? levels,
});

/// A single changed GM36 slot. The search index includes both names and
/// credits, even if only an amplifier setting changed.
class Gm36SlotChange {
  Gm36SlotChange._(this.slot, this.title, this.fields, String credits)
    : _search = [
        credits,
        for (final field in fields)
          '${field.label} ${field.before} ${field.after}',
      ].join(' ').toLowerCase();

  final int slot;
  final String title;
  final List<Gm36FieldChange> fields;
  final String _search;

  String get address => '${1 + slot ~/ 4}${"ABCD"[slot % 4]}';

  bool matches(String query) {
    final term = query.trim().toLowerCase();
    if (term.startsWith('#')) {
      return int.tryParse(term.substring(1)) == slot + 1;
    }
    return term == '${slot + 1}' ||
        term == address.toLowerCase() ||
        _search.contains(term);
  }
}

/// A local snapshot with no reference to the MIDI route or live editor.
/// Compare stored fields at their GM36 wire precision. CC projections can
/// hide one-bit changes and combine modulation type and rate.
class Gm36Comparison {
  Gm36Comparison._(
    this.before,
    this.after,
    this.includeCredits,
    this.includeReserved,
    this.changes,
  );

  final String before;
  final String after;
  final bool includeCredits;
  final bool includeReserved;
  final List<Gm36SlotChange> changes;

  /// Use a captured monitor bank or two stored libraries. Only a genuine
  /// pair of reports establishes whether unassigned record bits differ.
  factory Gm36Comparison({
    required String before,
    required String after,
    required Gm36Library target,
    Gm36Library? source,
    List<int>? sourceDump,
    List<int>? targetDump,
  }) {
    List<GmPreset> records(Gm36Library? library, List<int>? dump) {
      if (dump != null) {
        final frame = Gm36Sysex.decode(dump);
        if (!frame.fromAmp || frame.command != 0x41) {
          throw const FormatException('Expected a GM36 stored bank report.');
        }
        return frame.bank;
      }
      if (library == null) {
        throw StateError('Read the GM36 bank before comparing.');
      }
      return [
        for (final p in library.presets) GmPreset.fromValues(p.toSysex()),
      ];
    }

    final left = records(source, sourceDump);
    final right = records(target, targetDump);
    final exact = sourceDump != null && targetDump != null;
    final changed = <Gm36SlotChange>[];
    for (var slot = 0; slot < 128; slot++) {
      final a = left[slot];
      final b = right[slot];
      final fields = <Gm36FieldChange>[];
      void add(
        String label,
        String? before,
        String? after, {
        ({int before, int after})? levels,
      }) {
        if (before != after) {
          fields.add((
            label: label,
            before: before ?? '—',
            after: after ?? '—',
            levels: levels,
          ));
        }
      }

      final oldPreset = source?.presets[slot];
      final newPreset = target.presets[slot];
      if (oldPreset != null) {
        add('Name', oldPreset.name, newPreset.name);
        add('Author', oldPreset.author, newPreset.author);
      }
      for (final entry in a.values.entries) {
        final id = entry.key;
        final x = entry.value;
        final y = b.values[id]!;
        if (x == y) continue;
        final parameter = gm36ByCc[id]!;
        if (id == 12) {
          add(
            'Modulation type',
            parameter.choices[x >> 6],
            parameter.choices[y >> 6],
          );
          add('Modulation rate', '${x & 63}/63', '${y & 63}/63');
          continue;
        }
        String format(int raw) {
          if (parameter.choices.isNotEmpty) return parameter.display(raw);
          final unit = id == 4
              ? '${(51 + raw * 1309 / 255).round()} ms'
              : '${(raw * 100 / 255).round()}%';
          return '$unit ($raw/255)';
        }

        add(
          parameter.label,
          format(x),
          format(y),
          levels: nativeLevelFields.contains(id) ? (before: x, after: y) : null,
        );
      }
      if (exact) {
        // GM36 offsets 26–29 remain opaque. The low bit of byte 30
        // encodes the gate, which has already been compared above.
        for (var offset = 26; offset <= 30; offset++) {
          final mask = offset == 30 ? 0x7e : 0x7f;
          add(
            'Reserved bits at byte $offset',
            '${a.bytes[offset] & mask}',
            '${b.bytes[offset] & mask}',
          );
        }
      }
      if (fields.isNotEmpty) {
        final credits = [
          oldPreset?.name,
          oldPreset?.author,
          newPreset.name,
          newPreset.author,
        ];
        changed.add(
          Gm36SlotChange._(
            slot,
            newPreset.name ?? oldPreset?.name ?? '',
            List.unmodifiable(fields),
            credits.whereType<String>().join(' '),
          ),
        );
      }
    }
    return Gm36Comparison._(
      before,
      after,
      source != null,
      exact,
      List.unmodifiable(changed),
    );
  }
}
