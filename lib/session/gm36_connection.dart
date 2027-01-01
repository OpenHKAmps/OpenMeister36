part of 'gm36_workstation.dart';

/// Keep connection recovery separate from tone and transfer workflows.
/// Recovery can only request data. It cannot re-enable a write grant.
extension Gm36Connection on Gm36Workstation {
  static const _probeTimeout = Duration(seconds: 2);
  static const _expiredStore = 'Amp check paused during Store or MIDI Learn';

  String get _routeLabel {
    if (amp.simulated) return 'Simulator';
    final path = jsonEncode([
      midi.inputId,
      midi.outputId,
      midi.wmiHost,
      midi.wmiHost == null ? 1470 : midi.wmiPort,
    ]);
    final key = sha256.convert(utf8.encode(path)).toString().substring(0, 12);
    return 'AMP $key';
  }

  void _loadBaseline() {
    _resolved.clear();
    _baseline = catalog.latestCapture(_routeLabel);
  }

  bool get _canReadPanel =>
      !_disposed &&
      midi.canProbe &&
      !amp.busy &&
      !storeBlocked &&
      !storing &&
      !_preparingBank &&
      _transfer == null;

  bool _sameRoute(int revision) =>
      !_disposed &&
      revision == midi.routeRevision &&
      midi.connected &&
      amp.connected &&
      !amp.simulated;

  /// Read the immutable factory bank only when explicitly requested. A
  /// reconnected route must never complete an earlier catalogue import.
  Future<Uint8List> readFactoryPresets() async {
    final route = midi.routeRevision;
    final generation = amp.routeGeneration;
    await waitForHeartbeat();
    if (!_sameRoute(route) ||
        generation != amp.routeGeneration ||
        !_canReadPanel ||
        !midi.canReadFactory) {
      throw StateError('Connect an idle, verified GM36 via wired MIDI first.');
    }
    final report = await amp.requestFactory();
    if (!_sameRoute(route) ||
        generation != amp.routeGeneration ||
        !midi.verifiedModel) {
      throw StateError('GM36 connection changed during the factory read.');
    }
    return report;
  }

  /// Wait for the one outstanding status request, never replaying a command
  /// on a replacement connection or against a different editor state.
  Future<void> waitForHeartbeat() async {
    final pending = amp.pendingHeartbeat;
    if (pending == null) return;
    final route = midi.routeRevision;
    final generation = amp.routeGeneration;
    final revision = amp.toneRevision;
    final editor = (
      hardware,
      comparing,
      storing,
      amp.live,
      amp.channel,
      amp.omni,
    );
    await pending;
    if (!_sameRoute(route) ||
        !midi.verifiedModel ||
        generation != amp.routeGeneration ||
        revision != amp.toneRevision ||
        editor !=
            (hardware, comparing, storing, amp.live, amp.channel, amp.omni) ||
        amp.busy ||
        amp.settingsTimedOut ||
        amp.config == null ||
        storeBlocked) {
      throw StateError('AMP changed. Check the connection and try again.');
    }
  }

  /// The GM36 handshake needs two distinct requested reports. A
  /// firmware reply, an opened adapter or a single valid message is insufficient.
  Future<void> readCurrentTone() async {
    if (amp.pendingHeartbeat != null) await waitForHeartbeat();
    await _readPair(keepDraft: false);
  }

  Future<void> _readPair({required bool keepDraft, Duration? limit}) async {
    final revision = midi.routeRevision;
    if (!_sameRoute(revision) ||
        amp.busy ||
        storeBlocked ||
        _transfer != null) {
      return;
    }
    if (keepDraft) {
      await amp.recoverPanel(readTimeout: limit);
    } else {
      await amp.refresh(readTimeout: limit);
    }
    if (!_sameRoute(revision) ||
        amp.error != null ||
        storeBlocked ||
        (!amp.panelCurrent && !amp.recoveryPanelReceived)) {
      return;
    }
    await amp.requestConfig(readTimeout: limit);
    if (!_sameRoute(revision)) return;
    if (amp.settingsTimedOut && midi.canCheckIdentity) {
      _lostReply();
    } else if (amp.error != null && midi.checkingIdentity) {
      midi.forgetPanel('Settings check failed');
    }
  }

  Future<void> retryConnection() async {
    if (amp.pendingHeartbeat != null) await waitForHeartbeat();
    if (amp.busy ||
        storing ||
        storeBlocked ||
        _transfer != null ||
        midi.checkingIdentity) {
      return;
    }
    if (!midi.connected) return midi.reconnect();
    await _readPair(keepDraft: true);
  }

  Future<void> _startup(int route, bool restoring) async {
    await _readPair(keepDraft: restoring);
    if (_sameRoute(route) &&
        _baseline != null &&
        midi.verifiedModel &&
        !amp.busy &&
        !storeBlocked &&
        amp.error == null &&
        !amp.hasLocalDraft) {
      await amp.requestBank();
    }
  }

  Future<void> _recheck(int route) async {
    await _startupReads;
    if (_sameRoute(route) &&
        _canReadPanel &&
        !midi.verifiedModel &&
        !amp.live &&
        !comparing &&
        (amp.error == null || midi.startupPanelInterrupted)) {
      await _readPair(keepDraft: true);
    }
  }

  // A program message can arrive before its new tone is ready. Coalesce
  // rapid selections, retaining only the last program on the same route.
  void _scheduleProgramRead() {
    _programRead?.cancel();
    _deferredProgram = null;
    final slot = midi.programReadTarget;
    final route = midi.routeRevision;
    if (slot == null || amp.hasLocalDraft) return;
    bool ready() {
      if (!_sameRoute(route) ||
          slot != midi.programReadTarget ||
          amp.hasLocalDraft) {
        return false;
      }
      if (_canReadPanel && !comparing) return true;
      _deferredProgram = (route, slot);
      return false;
    }

    if (!ready()) return;
    _programRead = Timer(const Duration(milliseconds: 200), () {
      if (ready()) unawaited(_readPair(keepDraft: true));
    });
  }

  bool get _canRecheckOutput =>
      midi.needsOutputCheck &&
      midi.verifiedModel &&
      !amp.hasLocalDraft &&
      !amp.live &&
      !comparing &&
      amp.error == null;

  void _resumeRouteChecks() {
    final route = midi.routeRevision;
    if (storeBlocked && midi.verifiedModel) {
      // Lost release messages must not leave an old connection qualified.
      // Do not poll or clear the interlock until the controller releases it.
      _storeExpiry ??= Timer(const Duration(seconds: 20), () {
        _storeExpiry = null;
        if (_sameRoute(route) &&
            storeBlocked &&
            midi.verifiedModel &&
            _transfer == null) {
          midi.forgetPanel(_expiredStore);
        }
      });
    } else {
      _storeExpiry?.cancel();
      _storeExpiry = null;
    }
    if (!_canReadPanel || _programRead?.isActive == true) return;
    if (midi.identityIssue == _expiredStore) {
      _programRead = Timer(Duration.zero, () {
        if (!_sameRoute(route) ||
            !_canReadPanel ||
            midi.identityIssue != _expiredStore) {
          return;
        }
        unawaited(_readPair(keepDraft: true));
      });
    } else if (_deferredProgram != null && !comparing) {
      if (_deferredProgram == (route, midi.programReadTarget)) {
        _scheduleProgramRead();
      } else {
        _deferredProgram = null;
      }
    } else if (_canRecheckOutput) {
      _programRead = Timer(const Duration(milliseconds: 200), () {
        if (_sameRoute(route) && _canReadPanel && _canRecheckOutput) {
          unawaited(_readPair(keepDraft: true));
        }
      });
    }
  }

  void _schedulePanelRetry() {
    _watch?.cancel();
    _watch = null;
    midi.schedulePanelRetry(
      ready: () => _canReadPanel && !_polling,
      readPanel: () => _readPair(keepDraft: true, limit: _probeTimeout),
    );
  }

  void _lostReply() {
    // Retire both permission layers before scheduling read-only recovery.
    midi.markUnresponsive();
    amp.markUnreachable();
    _schedulePanelRetry();
    comparing = false;
    _emit();
  }

  // USB can remain present after the amplifier or either DIN lead disappears.
  Future<void> _checkReachability(int route) async {
    // Browsing destinations for a local Store does not block a settings
    // query. Never refresh the tone or touch the frozen Store source here.
    if (_polling ||
        !_sameRoute(route) ||
        !midi.verifiedModel ||
        !midi.canProbe ||
        amp.busy ||
        storeBlocked ||
        _preparingBank ||
        _transfer != null) {
      return;
    }
    _polling = true;
    try {
      await amp.checkConnection(readTimeout: _probeTimeout);
      if (_sameRoute(route) && midi.verifiedModel && amp.settingsTimedOut) {
        _lostReply();
      }
    } finally {
      _polling = false;
      if (!_disposed) _resumeRouteChecks();
    }
  }

  void _route() {
    if (_disposed) return;
    if (!midi.connected) {
      cancelTransfer();
      _programRead?.cancel();
      _deferredProgram = null;
      _storeExpiry?.cancel();
      _storeExpiry = null;
      _watch?.cancel();
      _watch = null;
      if (midi.inputId == null) _interruptedRoute = null;
    }
    if (midi.connected && (!amp.connected || amp.simulated)) {
      final restoring = _interruptedRoute == _routeLabel;
      _interruptedRoute = null;
      amp.connect(midi.send, preserveDraft: restoring);
      _switch(!restoring || _wasHardware);
      _loadBaseline();
      if (midi.canCheckIdentity) {
        _startupReads = _startup(midi.routeRevision, restoring);
      }
    } else if (midi.connected && midi.takeStartupRecheck()) {
      unawaited(_recheck(midi.routeRevision));
    } else if (!midi.connected && amp.connected && !amp.simulated) {
      final retrying = midi.inputId != null && midi.wmiHost == null;
      _interruptedRoute = retrying ? _routeLabel : null;
      _wasHardware = hardware;
      amp.disconnect(preserveDraft: retrying);
      _switch(false);
    }
    if (midi.verifiedModel) {
      final route = midi.routeRevision;
      _watch ??= Timer.periodic(
        const Duration(seconds: 5),
        (_) => unawaited(_checkReachability(route)),
      );
    } else if (midi.shouldRetryPanel(timedOut: amp.panelTimedOut)) {
      _schedulePanelRetry();
    }
    _emit();
  }
}
