part of 'gm36_session.dart';

enum _Kind { pedal, mute, settings, recall, soak }

extension Gm36Commands on Gm36Session {
  void _checkPhysical() {
    if (_pendingLive != 0) {
      throw StateError('Wait for GM36 Live edits to finish.');
    }
    if (!panelCurrent || busy || _pendingProgram != null || _recovered) {
      throw StateError('Read the current GM36 panel first.');
    }
  }

  Gm36Config _baseline({bool speaker = false, bool routing = false}) {
    _checkPhysical();
    final current = _config;
    if (current == null ||
        !current.hasKnownFields ||
        current.midiLearn ||
        current.globalMute != reportedMute ||
        (speaker && !current.speakerConnected)) {
      throw StateError(
        'Check GM36 settings, MIDI Learn and speaker connection.',
      );
    }
    if (!routing) _checkReceiver();
    return current;
  }

  Gm36Operation preparePedal(int cc, int position) {
    _checkPhysical();
    _checkReceiver();
    if (cc != 7 && cc != 20) throw ArgumentError.value(cc, 'cc');
    return Gm36Operation._(
      this,
      _Kind.pedal,
      Gm36Midi.control(channel, cc, position),
    );
  }

  Gm36Operation prepareMute(bool muted) => Gm36Operation._(
    this,
    _Kind.mute,
    Gm36Midi.control(channel, 9, muted ? 127 : 0),
    baseline: _baseline(),
  );

  Gm36Operation prepareSettings({
    int? midiChannel,
    bool? omni,
    bool? globalEq,
    bool? globalSoak,
  }) {
    final current = _baseline(routing: true, speaker: globalSoak != null);
    if ((globalEq != null && globalSoak != null) ||
        ((globalEq != null || globalSoak != null) &&
            (midiChannel != null || omni != null))) {
      throw ArgumentError('Review each amplifier setting separately.');
    }
    final bytes = Gm36Settings.edit(
      current,
      midiChannel: midiChannel,
      omni: omni,
      globalEq: globalEq,
      globalSoak: globalSoak,
    );
    final expected = Gm36Settings.apply(current, bytes);
    if (Gm36Settings.matches(current, expected)) {
      throw StateError('No GM36 settings changed.');
    }
    return Gm36Operation._(
      this,
      _Kind.settings,
      bytes,
      baseline: current,
      expected: expected,
      channel: midiChannel,
      omni: omni,
    );
  }

  Gm36Operation prepareRecall(int slot) => Gm36Operation._(
    this,
    _Kind.recall,
    Gm36Midi.program(channel, slot),
    baseline: _baseline(speaker: true),
  );

  Gm36Operation prepareSoak(int raw) {
    final soak = gm36ByCc[30]!;
    if (soak.rawFor(soak.indexFor(raw)) != raw) {
      throw ArgumentError.value(raw, 'raw', 'Use a GM36 Power Soak step.');
    }
    if (_address == null) {
      throw StateError('Read the current GM36 tone before changing power.');
    }
    return Gm36Operation._(
      this,
      _Kind.soak,
      Gm36Midi.control(channel, 30, raw),
      baseline: _baseline(speaker: raw != 0),
    );
  }
}

/// A single immutable request. The caller must authorize these exact bytes
/// on the selected transport. A reply cannot substitute for driver handoff.
final class Gm36Operation {
  Gm36Operation._(
    this._amp,
    this._kind,
    List<int> bytes, {
    this.baseline,
    this.expected,
    this.channel,
    this.omni,
  }) : message = List.unmodifiable(bytes),
       _route = _amp.routeGeneration,
       _revision = _amp.toneRevision;
  final Gm36Session _amp;
  final _Kind _kind;
  final List<int> message;
  final int _route, _revision;
  final int? channel;
  final bool? omni;
  final Gm36Config? baseline, expected;
  bool _used = false;
  bool _sent = false;
  bool _interrupted = false;
  bool _checkingPanel = false;
  bool get hasReadback => _kind != _Kind.pedal;
  bool get isMute => _kind == _Kind.mute;
  bool get isRecall => _kind == _Kind.recall;
  bool get _output => _kind == _Kind.recall || _kind == _Kind.soak;
  bool get current =>
      !_used &&
      _route == _amp.routeGeneration &&
      _revision == _amp.toneRevision &&
      _amp.panelCurrent &&
      !_amp.busy &&
      (baseline == null || listEquals(baseline!.bytes, _amp.config?.bytes));

  void _observeChannel(List<int> bytes) {
    if (!_sent || _checkingPanel || !listEquals(bytes, message)) {
      _interrupted = true;
    }
  }

  void _observe(Gm36Frame frame) {
    if (frame.command == 0x50) {
      if (!_sent && !listEquals(frame.config.bytes, baseline?.bytes)) {
        _interrupted = true;
      }
      if (_sent && hasReadback && !_matches(frame.config)) _interrupted = true;
      return;
    }
    if (frame.command == 0x40) {
      if (frame.isEditBuffer &&
          _checkingPanel &&
          _amp._read == _Read.panel &&
          _amp._reply?.isCompleted == false) {
        return;
      }
      if (_sent &&
          !_checkingPanel &&
          _kind == _Kind.recall &&
          !frame.isEditBuffer &&
          frame.slot == message.last) {
        return;
      }
    }
    if (frame.command == 4 && _sent && !_checkingPanel) {
      if (isMute && frame.parameterId == 9 && frame.value == message.last) {
        return;
      }
      if (_kind == _Kind.soak &&
          frame.parameterId == 30 &&
          frame.value <= 127 &&
          gm36ByCc[30]!.indexFor(frame.value) ==
              gm36ByCc[30]!.indexFor(message.last)) {
        return;
      }
      // A physical pedal may cause a Gain or Volume report, but the
      // controller position itself still has no verified readback.
      if (_kind == _Kind.pedal) return;
    }
    _interrupted = true;
  }

  bool _matches(Gm36Config actual) {
    final before = baseline!;
    if (!actual.hasKnownFields ||
        actual.speakerConnected != before.speakerConnected) {
      return false;
    }
    if (_kind == _Kind.settings) return Gm36Settings.matches(expected!, actual);
    if (before.bytes[0] != actual.bytes[0] ||
        before.bytes[2] != actual.bytes[2]) {
      return false;
    }
    if (_output) return before.globalMute == actual.globalMute;
    // CC9 must leave all three effect bypasses unchanged.
    return actual.globalMute == (message.last == 127) &&
        actual.modulationMuted == before.modulationMuted &&
        actual.delayMuted == before.delayMuted &&
        actual.reverbMuted == before.reverbMuted;
  }

  Future<void> execute(Gm36Send send, {bool Function()? isCurrent}) async {
    if (!current || isCurrent?.call() == false) {
      throw StateError('GM36 changed. Review the operation again.');
    }
    _used = true;
    _amp._checkPhysical();
    _amp._operation = this;
    _amp._error = null;
    _amp._revoke();
    void guard() {
      if (_interrupted ||
          _route != _amp.routeGeneration ||
          !identical(_amp._operation, this) ||
          isCurrent?.call() == false ||
          _amp.error != null ||
          !_amp.panelCurrent ||
          (!_sent && _amp.toneRevision != _revision)) {
        throw StateError(
          'GM36 confirmation interrupted. Read the current tone.',
        );
      }
    }

    Future<Gm36Frame> read(_Read type) async {
      guard();
      final bytes = await _amp._query(type);
      guard();
      // An unsolicited response to the subsequent edit must not satisfy
      // (or look like a duplicate of) the preceding preflight request.
      _amp._reply = null;
      _amp._read = null;
      return Gm36Sysex.decode(bytes);
    }

    try {
      _amp._announce();
      guard();
      if (baseline case final before?) {
        final status = (await read(_Read.config)).config;
        if (!listEquals(status.bytes, before.bytes) ||
            _amp.reportedMute != before.globalMute) {
          throw StateError('GM36 settings changed before dispatch.');
        }
      }
      guard();
      if (isMute) {
        _amp._config = null;
        _amp._reportedMute = null;
        _amp._values[9] = 0;
      }
      _sent = true;
      await send(message).timeout(_amp.timeout);
      guard();
      if (!hasReadback) return;
      Gm36Frame? panel;
      if (_output) {
        _checkingPanel = true;
        panel = await read(_Read.panel);
        if (_kind == _Kind.recall) {
          // A startup address is not proof of the program. For a reviewed
          // recall require two matching requested panels at this address.
          if (panel.slot != message.last) {
            throw StateError('GM36 recall address mismatch.');
          }
          final second = await read(_Read.panel);
          if (!listEquals(panel.payload, second.payload)) {
            throw StateError('GM36 recall replies differ.');
          }
        } else if (panel.slot != _amp._address ||
            panel.preset.values[30] != message.last) {
          throw StateError('GM36 Power Soak readback mismatch.');
        }
      }
      final status = (await read(_Read.config)).config;
      guard();
      if (!_matches(status) ||
          !_matches(_amp.config!) ||
          _amp.reportedMute != status.globalMute) {
        throw StateError('GM36 settings readback mismatch.');
      }
      if (panel != null) {
        if (_kind == _Kind.recall) _amp._reportedProgram = message.last;
        _amp._publishPanel(panel, requested: true);
      }
      if (channel case final selected?) _amp.channel = selected;
      if (omni case final enabled?) _amp.omni = enabled;
    } catch (error) {
      if (identical(_amp._operation, this)) {
        _amp._error = 'GM36 verification failed. $error';
        _amp.invalidatePanel();
      }
      rethrow;
    } finally {
      if (identical(_amp._operation, this)) {
        _amp._operation = null;
        _amp._read = null;
        _amp._reply = null;
        _amp._announce();
      }
    }
  }
}
