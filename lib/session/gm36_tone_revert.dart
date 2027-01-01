part of 'gm36_workstation.dart';

typedef _Tone = ({Map<int, int> values, Map<int, int> raw});
const _performance = {7, 9, 20};

_Tone _tone(Gm36Session session) =>
    (values: session.values, raw: session.rawValues);

List<int> _toneChanges(_Tone current, _Tone target) {
  final changes = changedControls(
    current: current.values,
    currentRaw: current.raw,
    stored: target.values,
    storedRaw: target.raw,
  );
  return List.unmodifiable(changes.where((id) => !_performance.contains(id)));
}

/// Immutable preview and one-use authorization for the current buffer.
final class Gm36ToneRevert {
  Gm36ToneRevert._(
    this._before,
    this._target,
    this.controls,
    this.redo,
    this._route,
    this._live,
    this._slot,
  );
  final int _route, _slot;
  final bool _live;

  final _Tone _before;
  final _Tone _target;
  final List<int> controls;
  final bool redo;

  String get preview => [for (final id in controls) _line(id)].join('\n');

  String _display(int id, _Tone tone) {
    final parameter = gm36ByCc[id]!;
    final value = tone.values[id]!;
    if (parameter.choices.isNotEmpty) return parameter.display(value);
    // The faceplate reads the exact 8-bit delay code, not its CC projection.
    if (id == 4) return '${(51 + tone.raw[4]! * 1309 / 255).round()} ms';
    final level = id == 26 ? value / 127 : tone.raw[id]! / 255;
    return '${(100 * level).round()}%';
  }

  String _line(int id) {
    final label = gm36ByCc[id]!.label;
    final current = _display(id, _before);
    final target = _display(id, _target);
    if (current != target) return '$label  $current → $target';
    if (_before.values[id] == _target.values[id] &&
        _before.raw[id] == _target.raw[id]) {
      return '$label  Restore channel value ($target)';
    }
    if (id == 26 || _before.raw[id] == _target.raw[id]) {
      return '$label (CC)  ${_before.values[id]} → ${_target.values[id]}';
    }
    return '$label (raw)  ${_before.raw[id]} → ${_target.raw[id]}';
  }
}
