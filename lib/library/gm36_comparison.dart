import '../amp/gm36.dart';
import '../amp/parameters.dart' show delayMsForCode, nativeLevelFields;
import '../protocol/gm36.dart';
import '../protocol/sysex.dart' show GmPreset;
import 'gm36.dart';

part 'comparison_fields.dart';

/// A single changed GM36 slot. The search index includes both names and
/// credits, even if only an amplifier setting changed.
class Gm36SlotChange {
  Gm36SlotChange._(this.slot, this.title, this.fields, this._credits)
    : _search = [
        _credits,
        for (final field in fields)
          '${field.label} ${field.before} ${field.after}',
      ].join(' ').toLowerCase();

  final int slot;
  final String title;
  final List<Gm36FieldChange> fields;
  final String _credits;
  final String _search;

  /// Intersect filters on the same field. Search remains scoped to visible
  /// differences and the slot's original names and authors.
  Gm36SlotChange? filtered(ChangeDirection direction, ControlGroup group) {
    if (direction == ChangeDirection.all && group == ControlGroup.all) {
      return this;
    }
    final visible = fields
        .where(
          (field) =>
              (direction == ChangeDirection.all ||
                  field.direction == direction) &&
              (group == ControlGroup.all || field.group == group),
        )
        .toList();
    if (visible.isEmpty) return null;
    if (visible.length == fields.length) return this;
    return Gm36SlotChange._(slot, title, List.unmodifiable(visible), _credits);
  }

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
      void add(String label, String? before, String? after) {
        if (before != after) {
          fields.add(Gm36FieldChange._(label, before ?? '—', after ?? '—'));
        }
      }

      final oldPreset = source?.presets[slot];
      final newPreset = target.presets[slot];
      if (oldPreset != null) {
        add('Name', oldPreset.name, newPreset.name);
        add('Author', oldPreset.author, newPreset.author);
      }
      for (final entry in a.values.entries) {
        final rightValue = b.values[entry.key]!;
        if (entry.value != rightValue) {
          fields.addAll(_controlChanges(entry.key, entry.value, rightValue));
        }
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
