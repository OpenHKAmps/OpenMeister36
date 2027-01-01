part of 'gm36_session.dart';

/// A native GM36 level report carries no bypass bit. If it disagrees with
/// the switch, ask for settings once the player stops moving the controls.
extension _Gm36EffectStatus on Gm36Session {
  bool get _canReadEffectStatus =>
      _send != null &&
      _havePanel &&
      !_needsPanel &&
      !_draft &&
      !_recovered &&
      !_unreachable &&
      !_previewing &&
      _pendingProgram == null &&
      _pendingLive == 0 &&
      !_playing &&
      _operation == null &&
      (!reading || readingSettings) &&
      canReadEffectStatus?.call() == true;

  void _cancelEffectChecks([int? toggle]) {
    if (toggle == null) {
      _queuedEffectChecks.clear();
      _checkingEffects.clear();
    } else {
      _queuedEffectChecks.remove(toggle);
      _checkingEffects.remove(toggle);
    }
    if (_queuedEffectChecks.isEmpty) {
      _effectTimer?.cancel();
      _effectTimer = null;
    }
  }

  void _recheckEffect(int toggle) {
    if (!_canReadEffectStatus) {
      _cancelEffectChecks(toggle);
      return;
    }
    // A read already on the wire can still resolve the other two effects.
    _checkingEffects.remove(toggle);
    _queuedEffectChecks.add(toggle);
    _effectTimer?.cancel();
    late final Timer timer;
    timer = Timer(const Duration(milliseconds: 250), () async {
      final pending = _active;
      if (readingSettings && pending != null) await pending.future;
      if (!identical(timer, _effectTimer)) return;
      _effectTimer = null;
      if (!_canReadEffectStatus || busy) {
        _queuedEffectChecks.clear();
        return;
      }
      await _queue(_Read.config, automatic: true);
    });
    _effectTimer = timer;
  }
}
