import '../protocol/sysex.dart' show GmPreset;
import 'gm36.dart';

typedef Gm36AmpLabel = ({String name, String credit});
typedef _Title = ({String name, String author});

/// GM36 bank records have no names. These display hints must never determine
/// the selected program or become metadata when saving an AMP preset.
final class Gm36AmpLabels {
  Gm36AmpLabels({
    required this._active,
    required Iterable<Gm36Library> references,
  }) {
    for (final reference in references) {
      if (!reference.readOnly) continue;
      for (final preset in reference.presets) {
        final title = _title(preset);
        if (title == null) continue;
        // A disagreement stays ambiguous even if a later title repeats.
        _references.update(
          _key(preset.toSysex()),
          (old) => old == title ? old : null,
          ifAbsent: () => title,
        );
      }
    }
  }

  final Gm36Library _active;
  final _references = <String, _Title?>{};

  // Canonical wire order retains every native control, including Volume and
  // low dial bits lost by a seven-bit CC projection. Ignore reserved bytes.
  static String _key(Map<int, int> raw) =>
      String.fromCharCodes(GmPreset.fromValues(raw).bytes);

  static _Title? _title(Gm36Preset preset) {
    final name = preset.name?.trim();
    if (name == null || name.isEmpty) return null;
    return (name: name, author: preset.author?.trim() ?? '');
  }

  static Gm36AmpLabel fallback(int slot) =>
      (name: 'AMP ${slot ~/ 4 + 1}${'ABCD'[slot % 4]}', credit: '');

  Gm36AmpLabel forSlot(int slot, Map<int, int>? stored) {
    if (stored == null) return fallback(slot);
    Gm36AmpLabel label(_Title title, String source) => (
      name: title.name,
      credit: title.author.isEmpty ? source : '$source • ${title.author}',
    );
    final key = _key(stored);
    final local = _active.presets[slot];
    final title = _title(local);
    if (title != null && key == _key(local.toSysex())) {
      return label(title, 'APP match');
    }
    final match = _references[key];
    return match == null ? fallback(slot) : label(match, 'Reference match');
  }
}
