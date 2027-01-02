part of 'gm36_session.dart';

/// Only an explicit grant supplied by the connected transport can receive
/// edits. The ordinary query callback is never used for Live output.
extension Gm36Live on Gm36Session {
  void _revoke() {
    _cancelEffectChecks();
    if (_pendingLive != 0) {
      // A level may have reached the head while its paired switch was
      // still queued. Neither the optimistic tone nor a late echo can
      // establish the current panel. Leave any requested read running.
      _pendingLive = 0;
      _revision++;
      _needsPanel = true;
      _havePanel = false;
      _switchFeedback.clear();
    }
    _grant++;
    _live = null;
    _native = null;
    _controllers = const {};
    _editedChannels.clear();
    _editedGlobalEq.clear();
    _allowAudition = false;
    final close = _onClose;
    _onClose = null;
    close?.call();
  }

  void disableLive() {
    _revoke();
    _announce();
  }

  void enableLive(
    Gm36Send send, {
    Future<void> Function(int field, int code)? sendNative,
    VoidCallback? onClose,
    Iterable<int> controllers = liveControllers,
    bool allowAudition = true,
  }) {
    if (!panelCurrent ||
        busy ||
        _pendingLive != 0 ||
        _pendingProgram != null ||
        _recovered) {
      throw StateError('Read the current GM36 panel before enabling Live.');
    }
    _checkReceiver();
    final allowed = Set<int>.unmodifiable(controllers);
    if (allowed.isEmpty || !liveControllers.containsAll(allowed)) {
      throw ArgumentError('Invalid GM36 Live controls.');
    }
    _revoke();
    // An unsent channel or modulation type must not affect the next CC.
    if (_monitor case final original?) {
      for (final id in const [7, 9, 20]) {
        original.values[id] = _values[id]!;
      }
      _values = original.values;
      _raw = original.raw;
      _revision++;
    }
    _draft = false;
    _monitor = null;
    _havePanel = true;
    _controllers = allowed;
    _allowAudition = allowAudition && allowed.containsAll(liveControllers);
    _onClose = onClose;
    _live = send;
    _native = sendNative;
    _announce();
  }

  void _checkReceiver() {
    final settings = _config;
    if (settings != null && (!settings.hasKnownFields || settings.midiLearn)) {
      throw StateError('GM36 settings require monitor mode.');
    }
    if (settings != null && !settings.omni && settings.midiChannel != channel) {
      throw StateError('Set APP MIDI channel to ${settings.midiChannel}.');
    }
  }

  /// A local draft is reversible. Preserve a separate view of actual
  /// controls so switching to Live never transmits or adopts draft values.
  void _beginDraft() {
    if (_send == null) return;
    _cancelEffectChecks();
    if (_havePanel && !_draft) {
      _monitor = (raw: {..._raw}, values: {..._values});
    }
    _draft = true;
    _havePanel = false;
    if (_read == _Read.panel && !_automatic) {
      _error = 'Panel read superseded by an edit.';
    }
  }

  void _incoming(void Function() apply) {
    final observed = _monitor;
    if (!_draft) {
      _revision++;
      apply();
    } else if (observed != null) {
      final draft = (raw: _raw, values: _values);
      _raw = observed.raw;
      _values = observed.values;
      try {
        apply();
        _monitor = (raw: _raw, values: _values);
      } finally {
        _raw = draft.raw;
        _values = draft.values;
      }
    }
  }

  int _wireValue(int id, int value, int speed) =>
      id == 12 ? (value & 96) | (speed >> 2) : value;

  void _rememberLiveControl(int cc) {
    if (effectLevelSwitch.containsValue(cc)) {
      _cancelEffectChecks(cc);
      _switchFeedback[cc] = _values[cc]!;
    } else if (effectLevelSwitch[cc] case final toggle?) {
      _cancelEffectChecks(toggle);
    }
    if (!const {56, 57, 21, 22, 23, 24, 25, 64}.contains(cc)) return;
    if ((cc == 24 || cc == 25) && _config?.globalEq != false) {
      _editedGlobalEq.add(cc);
    } else {
      final cached = _editedChannels.putIfAbsent(_raw[31]!, () => {});
      cached[cc] = _raw[cc]!;
    }
  }

  /// A recalled channel may recover edits no longer visible in this
  /// channel. Include those in the preview even when the current position
  /// happens to match the target. Exclude untouched global EQ throughout.
  List<int> liveRevertControls(Map<int, int> raw, Iterable<int> controls) {
    final ids = controls.where(canSendLive).toSet();
    if (ids.contains(31)) {
      final cached = _editedChannels[raw[31]];
      if (cached != null) {
        for (final entry in cached.entries) {
          if (entry.value != raw[entry.key]) ids.add(entry.key);
        }
      }
      if (_config?.globalEq != false) {
        ids.removeWhere(
          (id) => (id == 24 || id == 25) && !_editedGlobalEq.contains(id),
        );
      }
    }
    return List.unmodifiable(ids);
  }

  Future<void> _deliverLive(int field, int value, {bool native = false}) async {
    final grant = _grant;
    _pendingLive++;
    final delivery = native
        ? _native!(field, value)
        : _live!(Gm36Midi.control(channel, field, value));
    await delivery.timeout(timeout);
    // Failure revokes the entire queue. An old success cannot drain a
    // replacement grant, including after a reconnect.
    if (grant == _grant) _pendingLive--;
  }

  Future<void> _sendGesture(int cc, int value, {bool native = false}) async {
    final grant = _grant;
    final route = _generation;
    try {
      await _deliverLive(cc, value, native: native);
    } catch (error) {
      if (route != _generation || grant != _grant) return;
      _error = 'Live edit failed. Read the current GM36 tone. $error';
      invalidatePanel();
    }
  }

  /// Restore native bytes only when authorized. CC-only sessions retain
  /// their original seven-bit path and never synthesize a precise readback.
  Future<void> revertLiveTone(
    Map<int, int> raw,
    Map<int, int> values,
    Iterable<int> controls,
  ) async {
    GmPreset.fromValues(raw);
    final ids = controls.toSet();
    if (ids.isEmpty || !setEquals(ids, liveRevertControls(raw, ids).toSet())) {
      throw StateError('Review the GM36 Live controls again.');
    }
    final order = <int>{
      if (ids.contains(31)) 31,
      if (ids.contains(57)) 57,
      if (ids.contains(12)) 12,
      ...ids,
      if (ids.contains(12)) 26,
    };
    final target = {...values};
    if (!ids.contains(26)) target[26] = _values[26]!;
    await _play(order, target, audition: false, raw: raw);
  }

  /// Apply APP's effects and selected channel without changing the output,
  /// pedals, mute, or global EQ. Never write a preset during Audition.
  Future<void> audition(
    Map<int, int> values, {
    Map<int, int>? raw,
    bool globalEq = false,
  }) async {
    final snapshot = raw == null ? null : GmPreset.fromValues(raw).values;
    if (simulated) {
      final next = snapshot ?? gm36CcToSysex({...gm36DefaultValues, ...values});
      final preserveEq = globalEq || _config?.globalEq == true;
      final tone = {
        ...next,
        30: _raw[30]!,
        if (preserveEq) 24: _raw[24]!,
        if (preserveEq) 25: _raw[25]!,
      };
      final switches = Gm36Session._controls(tone);
      for (final cc in const [52, 53, 54]) {
        switches[cc] = values[cc] ?? switches[cc]!;
      }
      revertLocalTone(tone, switches);
      return;
    }
    if (!canAudition || _config == null) {
      throw StateError('Check GM36 settings and enable Live before Audition.');
    }
    final route = _generation;
    final grant = _grant;
    await _play(
      const [
        31,
        57,
        56,
        64,
        21,
        22,
        23,
        24,
        25,
        12,
        26,
        1,
        4,
        27,
        28,
        29,
        52,
        53,
        54,
        55,
        63,
      ],
      {...values},
      audition: true,
      raw: snapshot,
    );
    if (route != _generation || grant != _grant) {
      throw StateError('GM36 route changed during Audition.');
    }
    await refresh();
    if (route != _generation) {
      throw StateError('GM36 route changed during Audition verification.');
    }
    if (_error case final failure?) throw StateError(failure);
  }

  Future<void> _play(
    Iterable<int> order,
    Map<int, int> target, {
    required bool audition,
    required Map<int, int>? raw,
  }) async {
    if (!panelCurrent || busy || !live || !order.every(canSendLive)) {
      throw StateError('GM36 Live session unavailable.');
    }
    for (final id in order) {
      Gm36Session._check(id, target[id]!);
    }
    final route = _generation;
    final grant = _grant;
    final eq = _config?.globalEq;
    void guard() {
      if (route != _generation || grant != _grant || !live || !panelCurrent) {
        throw StateError('GM36 Live interrupted. Check the current tone.');
      }
    }

    _cancelEffectChecks();
    _playing = true;
    _announce();
    try {
      bool packedModulationSent = false;
      for (final id in order) {
        guard();
        if (id == 24 || id == 25) {
          if (audition && _config?.globalEq != false) continue;
          if (!audition && eq != _config?.globalEq) {
            throw StateError('Global EQ changed. Review the GM36 tone.');
          }
        }
        final field = id == 26 ? 12 : id;
        if (raw != null && canEditNative(field)) {
          // Both CCs describe the same packed byte. Send it only once,
          // even when Revert includes both the type and the rate.
          if (field == 12) {
            if (packedModulationSent) continue;
            packedModulationSent = true;
          }
          final code = raw[field]!;
          _parameter(field, code);
          if (!audition) _rememberLiveControl(field);
          _revision++;
          await _deliverLive(field, code, native: true);
          guard();
          continue;
        }
        final value = target[id]!;
        final wire = _wireValue(id, value, target[26]!);
        _cc(id, value, wire: false);
        if (!audition) _rememberLiveControl(id);
        _revision++;
        await _deliverLive(id, wire);
        guard();
      }
    } catch (_) {
      if (route == _generation && grant == _grant) invalidatePanel();
      rethrow;
    } finally {
      if (route == _generation) {
        _playing = false;
        _announce();
      }
    }
  }
}
