import '../amp/gm36.dart';
import '../amp/parameters.dart' show gm36NativeFields;
import '../amp/midi.dart';
import '../protocol/gm36.dart';
import '../protocol/sysex.dart' show GmPreset;

/// In-memory GM36 for development. No transport, factory data, or GM40
/// envelope functions. The 32-byte preset record is shared by the models.
final class Gm36Simulator {
  Gm36Simulator() {
    _recall(0);
  }

  List<GmPreset> _slots = List.generate(
    128,
    (i) => GmPreset.fromValues(
      gm36CcToSysex({
        ...gm36DefaultValues,
        56: i,
        31: gm36ByCc[31]!.rawFor(i % 4),
      }),
    ),
  );
  int _slot = 0;
  late GmPreset _panel;
  final _channels = <int, Map<int, int>>{};
  final _transient = <int, int>{};
  int _receiver = 16;
  bool _globalEq = false;
  bool _globalSoak = false;
  static const _local = [56, 57, 21, 22, 23, 24, 25, 64];

  void _recall(int slot) {
    final prior = _globalEq || _globalSoak ? _panel.values : null;
    _slot = slot;
    _panel = _slots[slot];
    if (prior != null) {
      _panel = GmPreset.fromValues({
        ..._panel.values,
        if (_globalEq) 24: prior[24]!,
        if (_globalEq) 25: prior[25]!,
        if (_globalSoak) 30: prior[30]!,
      }, base: _panel);
    }
    _channels.clear();
    // A synthetic recall changes effect bypasses but keeps output mute.
    _transient.removeWhere((cc, _) => cc != 9);
  }

  void load(Map<int, int> raw, {Map<int, int> switches = const {}}) {
    _panel = GmPreset.fromValues(raw);
    _channels.clear();
    // A stored tone has no mute field. Loading it cannot unmute the amp.
    _transient.removeWhere((cc, _) => cc != 9);
    for (final cc in const [52, 53, 54]) {
      if (switches[cc] case final value?) _transient[cc] = value;
    }
  }

  void _rememberChannel() {
    final index = gm36ByCc[31]!.indexFor(_panel.values[31]!);
    _channels[index] = {for (final key in _local) key: _panel.values[key]!};
  }

  /// A tone swap is not a slot recall. Save a departing channel's current
  /// scratch values, leave all other channels, pedals and mute untouched.
  void revertBuffer(GmPreset next, Map<int, int> switches) {
    if (next.values[31] != _panel.values[31]) _rememberChannel();
    _panel = GmPreset.fromValues(next.values, base: _panel);
    for (final cc in const [52, 53, 54]) {
      _transient[cc] = switches[cc]!;
    }
  }

  void store(int slot) {
    // Preserve reserved bytes at the destination, even on a cross-slot copy.
    _slots[slot] = GmPreset.fromValues(_panel.values, base: _slots[slot]);
    _slot = slot;
  }

  void restore(List<GmPreset> slots) {
    if (slots.length != 128) {
      throw const FormatException('Expected 128 GM36 records');
    }
    _slots = List.of(slots);
    _recall(_slot);
  }

  List<int> _panelReport() =>
      Gm36Sysex.reportPreset(_slot, _panel, editBuffer: true);

  List<int> _settings() => Gm36Sysex.reportConfig([
    _receiver,
    _muteMask,
    (_globalEq ? 4 : 0) | (_globalSoak ? 32 : 0),
    1,
  ]);

  /// Reply to complete GM36 requests or process controller and program
  /// messages sent exclusively inside the simulated route.
  List<int> exchange(List<int> bytes) {
    if (bytes.isEmpty) throw const FormatException('Empty GM36 message');
    if (bytes.first == 0xf0) {
      if (Gm36Identity.isRequest(bytes)) {
        return [
          240,
          126,
          0,
          6,
          2,
          0,
          32,
          68,
          16,
          0,
          6,
          0,
          ...'SIM1'.codeUnits,
          247,
        ];
      }
      final frame = Gm36Sysex.decode(bytes);
      if (!frame.fromAmp &&
          frame.command == 4 &&
          gm36NativeFields.contains(frame.parameterId)) {
        final field = frame.parameterId;
        _panel = GmPreset.fromValues({
          ..._panel.values,
          field: frame.value,
        }, base: _panel);
        return Gm36Sysex.reportParameter(field, _panel.values[field]!);
      }
      if (!frame.fromAmp && frame.command == 0x40 && !frame.isEditBuffer) {
        _slots[frame.slot] = frame.preset;
        return Gm36Sysex.reportAck(true);
      }
      if (!frame.fromAmp && frame.command == 0x50) {
        final next = frame.config;
        if (!next.hasKnownFields ||
            next.midiLearn ||
            next.bytes[3] != 0 ||
            next.bytes[1] != _muteMask) {
          throw const FormatException('Unsupported GM36 setup change.');
        }
        _receiver = next.bytes[0];
        _globalEq = next.globalEq;
        _globalSoak = next.globalSoak;
        return _settings();
      }
      if (!Gm36Sysex.isReadRequest(bytes)) {
        throw const FormatException('Expected GM36 query');
      }
      return switch (frame.command) {
        0 =>
          frame.isEditBuffer
              ? _panelReport()
              : Gm36Sysex.reportPreset(frame.slot, _slots[frame.slot]),
        1 => Gm36Sysex.reportBank(_slots),
        0x10 => _settings(),
        _ => throw const FormatException('Unsupported GM36 query'),
      };
    }
    final event = Gm36Midi.decode(bytes);
    if (event is ProgramChange) {
      _recall(event.program);
      return Gm36Sysex.reportPreset(_slot, _panel);
    }
    if (event is! ControlChange || !gm36ByCc.containsKey(event.cc)) {
      throw const FormatException('Unexpected GM36 controller');
    }
    final id = event.cc;
    final value = event.value;
    if (gm36ByCc[id]!.isTransient) {
      _transient[id] = value;
      return bytes;
    }
    final controls = gm36SysexToCc(_panel.values);
    if (id == 31) {
      final channel = gm36ByCc[31]!;
      _rememberChannel();
      final next =
          _channels[channel.indexFor(value)] ??
          gm36CcToSysex(gm36DefaultValues);
      _panel = GmPreset.fromValues({
        ..._panel.values,
        for (final key in _local)
          if (!_globalEq || (key != 24 && key != 25)) key: next[key]!,
        31: channel.rawFor(channel.indexFor(value)),
      }, base: _panel);
      return _panelReport();
    }
    controls[id] = value;
    if (id == 12) controls[26] = ((value & 31) << 2) + 2;
    _panel = GmPreset.fromValues(
      gm36CcToSysex(controls, original: _panel.values),
      base: _panel,
    );
    final key = id == 26 ? 12 : id;
    return Gm36Sysex.reportParameter(key, _panel.values[key]!);
  }

  int get _muteMask {
    // GM36 Remote 1.1.0 uses bit 0 for global mute and bits 1–3 for
    // modulation, delay and reverb. The bypass CCs have inverse polarity.
    var mask = (_transient[9] ?? 0) >= 64 ? 1 : 0;
    for (var i = 0; i < 3; i++) {
      if ((_transient[52 + i] ?? 127) < 64) mask |= 2 << i;
    }
    return mask;
  }
}
