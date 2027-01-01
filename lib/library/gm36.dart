/// GrandMeister 36 typed preset and memory. The model-specific adapters keep
/// live CC projections separate from the original archive precision.
library;

import 'dart:typed_data';

import '../amp/gm36.dart';
import 'archive.dart';
import 'gm36_json.dart';
import 'text_records.dart';

class Gm36Preset extends ArchivePreset {
  /// An unlabelled GM36Remote slot. Preserve its exact fractional fields.
  factory Gm36Preset.empty() => Gm36Preset._(ArchivePreset.empty());

  factory Gm36Preset({
    String? name,
    String? author,
    required Map<int, int> values,
  }) => Gm36Preset.fromSysex(
    gm36CcToSysex({...gm36DefaultValues, ...values}),
    name: name,
    author: author,
  );

  factory Gm36Preset.fromSysex(
    Map<int, int> raw, {
    String? name,
    String? author,
  }) => Gm36Preset._(ArchivePreset.fromSysex(raw, name: name, author: author));

  Gm36Preset._(super.source) : super.fromSlot();
  late final Map<int, int> values = Map.unmodifiable(gm36SysexToCc(toSysex()));

  static final _emptyTone = ArchivePreset.empty().toSysex();

  /// Display only. Never use this label to decide whether to replace a slot.
  /// Compare every native field so even a one-step change is visible.
  late final String displayName = _displayName();

  String _displayName() {
    final saved = name;
    if (saved != null && saved.isNotEmpty) return saved;
    final raw = toSysex();
    return _emptyTone.entries.every((e) => raw[e.key] == e.value)
        ? 'Empty preset'
        : 'No name';
  }

  /// Preserve untouched archive precision while saving native eight-bit edits.
  Gm36Preset withRaw(Map<int, int> raw) => Gm36Preset._(updated(raw: raw));

  Gm36Preset copyWith({String? name, String? author, Map<int, int>? values}) =>
      Gm36Preset._(
        updated(
          name: name,
          author: author,
          raw: values == null
              ? null
              : gm36CcToSysex({...this.values, ...values}, original: toSysex()),
        ),
      );
}

/// Ordered 128-slot library. Slot and active preset indexes are zero-based.
class Gm36Library extends ArchiveBank<Gm36Preset> {
  Gm36Library({
    required super.name,
    required super.presets,
    super.activePresetNumber,
    super.readOnly,
  }) : super(model: ArchiveModel.gm36);

  factory Gm36Library.decode(List<int> bytes) =>
      Gm36Library._fromBank(ArchiveBank.decodeBank(bytes, ArchiveModel.gm36));

  /// Manual library conversion only. Keep the archive precision and ordinal
  /// positions. The upper two output settings become 18 W and 36 W.
  factory Gm36Library.fromGm40Memory(List<int> bytes) =>
      Gm36Library._fromBank(ArchiveBank.decodeBank(bytes, ArchiveModel.gm40));

  factory Gm36Library._fromBank(ArchiveBank<ArchivePreset> bank) {
    return Gm36Library(
      name: bank.name,
      activePresetNumber: bank.activePresetNumber,
      readOnly: bank.readOnly,
      presets: bank.presets.map(Gm36Preset._).toList(),
    );
  }

  Gm36Library copyWith({
    String? name,
    List<Gm36Preset>? presets,
    int? activePresetNumber,
    bool? readOnly,
  }) => Gm36Library(
    name: name ?? this.name,
    presets: presets ?? this.presets,
    activePresetNumber: activePresetNumber ?? this.activePresetNumber,
    readOnly: readOnly ?? this.readOnly,
  );
}

/// Complete plain-text banks have 128 numbered records and no model marker.
/// The caller chooses the model from an explicit file type or workspace.
abstract final class Gm36TextBank {
  static Gm36Library decode(List<int> bytes, {required String name}) {
    final content = TextRecords.content(bytes);
    final records = content.trimLeft().startsWith('{')
        ? Gm36Json.decode(content)
        : TextRecords.decode(content);
    return Gm36Library(name: name, presets: records.map(Gm36Preset._).toList());
  }

  static Uint8List encode(Gm36Library library) =>
      TextRecords.encode(library.presets);

  static Gm36Preset decodePreset(List<int> bytes) =>
      Gm36Preset._(TextRecords.decodePreset(bytes));
  static Uint8List encodePreset(Gm36Preset preset) =>
      TextRecords.encodePreset(preset);
}
