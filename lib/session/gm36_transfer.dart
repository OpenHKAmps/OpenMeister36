part of 'gm36_workstation.dart';

/// Reordering a library leaves its key and contents intact. A selection,
/// replacement, local edit or newly armed Store invalidates the old review.
typedef _BankSource = ({
  String key,
  Gm36Library library,
  int revision,
  int appRevision,
  int? ampRevision,
  Gm36Preset? armed,
  bool hardware,
  bool comparing,
});

/// A one-use, route-bound comparison. Check the source before consuming
/// approval. After that point send only the frozen records shown at review.
final class BankReview {
  BankReview._(
    this._owner,
    this.plan,
    this._proposal,
    this.label,
    this._generation,
    this._controlRevision,
    this._simulatedWrite,
    this._source,
  );

  final Gm36Workstation _owner;
  final TransferPlan plan;
  final MidiWritePlan? _proposal;
  final String label;
  final int _generation;
  final int _controlRevision;
  final bool _simulatedWrite;
  final _BankSource _source;
  bool _closed = false;
  String? _journalError;

  /// A failed final checkpoint after exact device readback must never
  /// result in a second attempt to overwrite the same slots.
  String? get journalError => _journalError;

  bool get _controlsCurrent => _owner._bankControlRevision == _controlRevision;
  bool get _routeCurrent =>
      !_owner._disposed &&
      _controlsCurrent &&
      _owner.amp.routeGeneration == _generation &&
      _owner.amp.connected &&
      _owner.amp.simulated == _simulatedWrite &&
      !_owner.storeBlocked;

  void cancel() {
    _closed = true;
    _proposal?.cancel();
  }

  Future<void> commit(void Function(TransferProgress) progress) async {
    final amp = _owner.amp;
    if (_closed ||
        !_routeCurrent ||
        amp.busy ||
        (!_simulatedWrite && _proposal == null) ||
        _owner._bankSource != _source ||
        _owner._preparingBank ||
        _owner._transfer != null) {
      cancel();
      throw StateError('Review the connection and changes again.');
    }
    _closed = true;
    await _owner._bankOperation(() => _commit(progress));
  }

  Future<void> _commit(void Function(TransferProgress) progress) async {
    final amp = _owner.amp;
    final permit = _proposal?.authorize();
    try {
      // Only a simulated write can use the in-process endpoint. A stale
      // permission never falls through to an unrestricted physical sender.
      late final BankTransfer transfer;
      Future<void> send(List<int> message) async {
        if (_simulatedWrite) {
          transfer.receive(amp.exchangeSimulation(message));
        } else {
          await permit!.exchange(message);
        }
      }

      bool current() =>
          _routeCurrent && !amp.busy && (_simulatedWrite || permit!.active);
      transfer = BankTransfer(
        plan,
        send: send,
        isCurrent: current,
        checkpoint: _owner.journal.start(_owner._routeLabel),
        onProgress: progress,
      );
      _owner._transfer = transfer;
      _owner._transferRoute = _generation;
      final result = await transfer.run();
      if (!result.success || !current()) {
        // A new controller event already invalidated the old panel. Preserve
        // any subsequent program announcement on the incoming route.
        if (!_owner._disposed &&
            _controlsCurrent &&
            amp.routeGeneration == _generation) {
          amp.invalidatePanel(invalidateBank: true);
        }
        final uncertain = result.uncertainSlot;
        throw StateError(
          '${result.error ?? "Route changed."} '
          '${result.verified.length} slots verified. '
          '${uncertain == null ? "" : "Check slot ${uncertain + 1}. "}'
          'Review transfer history before retrying.',
        );
      }
      _owner._source = null;
      _owner.comparing = false;
      final readback = result.readback!;
      final records = Gm36Sysex.decode(readback).bank;
      for (final slot in plan.slots) {
        _owner._resolved[slot] = records[slot].values;
      }
      amp.acceptVerifiedBank(readback);
      _journalError = result.journalError;
    } finally {
      _owner._transfer = null;
      _owner._transferRoute = null;
      permit?.close();
    }
  }
}

extension DeviceWorkflow on Gm36Workstation {
  void cancelTransfer() => _transfer?.cancel();

  _BankSource get _bankSource {
    final current = catalog.refAt(catalog.index);
    return (
      key: current.key,
      library: current.library,
      revision: current.toneRevision,
      appRevision: app.toneRevision,
      // A preview or editor change may leave Compare enabled on another
      // slot. Only an explicitly armed source is independent of the editor.
      ampRevision: hardware && !storing ? amp.toneRevision : null,
      armed: _source,
      hardware: hardware,
      comparing: comparing,
    );
  }

  /// The session's busy flag covers MIDI reads only. Hold the workstation
  /// across catalog and journal I/O too, so a heartbeat or another review
  /// cannot replace the paired evidence while a backup is being persisted.
  Future<T> _bankOperation<T>(Future<T> Function() operation) async {
    if (amp.pendingHeartbeat != null) await waitForHeartbeat();
    if (_disposed || _preparingBank || _transfer != null) {
      throw StateError('Another bank operation is in progress.');
    }
    _preparingBank = true;
    try {
      return await operation();
    } finally {
      _preparingBank = false;
      if (!_disposed) _resumeRouteChecks();
    }
  }

  /// Route addressed reads to the transfer engine without turning them
  /// into panel updates. External changes invalidate even a pending review.
  void _receive(List<int> bytes) {
    if (_disposed) return;
    final transfer = _transfer;
    final active = transfer != null && _transferRoute == amp.routeGeneration;
    if (BankTransfer.interruptsReview(bytes)) {
      _bankControlRevision++;
      if (active) {
        transfer.receive(bytes);
        amp.invalidatePanel(invalidateBank: true);
      }
      amp.receive(bytes);
      // Program changes revoke Live in the session. Normal echoed knob
      // and pedal messages must not disable a live editing session.
      if (midi.programReadTarget != null) _scheduleProgramRead();
      return;
    }
    if (!active) {
      amp.receive(bytes);
    } else if (bytes.isNotEmpty && bytes.first < 0xf0) {
      transfer.cancel();
      amp.receive(bytes);
    } else {
      transfer.receive(bytes);
    }
  }

  void _checkBankRoute(int generation, int revision) {
    if (_disposed ||
        _bankControlRevision != revision ||
        amp.routeGeneration != generation ||
        !amp.connected ||
        (!amp.simulated && !midi.connected) ||
        amp.busy ||
        _transfer != null ||
        storeBlocked) {
      throw StateError('Check the GM36 connection and make sure STORE is off.');
    }
  }

  /// A comparison needs one fresh bank. A potential overwrite requires
  /// two matching reads and a durable, byte-preserving protected library.
  Future<Uint8List> _readBank(
    int generation,
    int revision, {
    bool protect = false,
    bool explicitBackup = false,
  }) async {
    void check() => _checkBankRoute(generation, revision);
    check();
    if (protect) {
      await amp.readMatchingBank();
    } else {
      await amp.requestBank();
    }
    check();
    if (amp.error != null || amp.bankDump == null) {
      throw StateError(amp.error ?? 'Missing GM36 bank report.');
    }
    final bytes = Uint8List.fromList(amp.bankDump!);
    if (protect) {
      final now = DateTime.now().toUtc();
      final route = _routeLabel;
      final copy = gm36Backup(bytes, '$route • ${now.toIso8601String()}');
      await catalog.add(
        copy,
        activate: false,
        dump: bytes,
        capture: explicitBackup ? BankCapture(route, now) : null,
      );
      check();
      if (explicitBackup) _baseline ??= copy;
    }
    return bytes;
  }

  Future<void> backupBank() => _bankOperation(() async {
    await _readBank(
      amp.routeGeneration,
      ++_bankControlRevision,
      protect: true,
      explicitBackup: true,
    );
  });

  Future<BankReview> reviewBank({
    int? destination,
    bool compareOnly = false,
  }) => _bankOperation(() async {
    if (destination != null) {
      RangeError.checkValueInInterval(destination, 0, 127, 'destination');
    }
    if (!compareOnly && !amp.simulated && !midi.allowsStore) {
      throw StateError('This connection supports backup and comparison only.');
    }
    final generation = amp.routeGeneration;
    final revision = ++_bankControlRevision;
    final origin = _bankSource;
    final library = origin.library;
    final dump = catalog.dump;
    final source = destination == null ? null : _source ?? _snapshot();
    final before = await _readBank(generation, revision, protect: !compareOnly);
    _checkBankRoute(generation, revision);
    if (_bankSource != origin) {
      throw StateError('The source changed. Review the bank again.');
    }
    final original = Gm36Sysex.decode(before).bank;
    // Only an intact GM36 backup contains opaque bytes to restore. APP
    // libraries and individual stores retain each destination's reserved bits.
    final target = destination == null && dump != null
        ? dump
        : Gm36Sysex.reportBank([
            for (final (i, base) in original.indexed)
              if (destination != null && i != destination)
                base
              else
                GmPreset.fromValues(
                  (source ?? library.presets[i]).toSysex(),
                  base: base,
                ),
          ]);
    final plan = TransferPlan(
      before: before,
      target: target,
      slot: destination,
    );
    final writable =
        !compareOnly &&
        plan.slots.isNotEmpty &&
        (amp.simulated ||
            midi.allowsPowerTransfer ||
            (!plan.changesPower && !plan.changesOpaque));
    return BankReview._(
      this,
      plan,
      writable && !amp.simulated ? midi.prepareWrite(plan.messages) : null,
      source?.name ?? library.name,
      generation,
      revision,
      writable && amp.simulated,
      origin,
    );
  });

  Future<List<TransferRecord>> history() => journal.history(_routeLabel);

  /// A fresh read classifies every slot. Never retry or automatically
  /// reverse a write on a route that may now lead to another amplifier.
  Future<RecoveryReport> inspectTransfer(TransferRecord entry) =>
      _bankOperation(() async {
        final generation = amp.routeGeneration;
        final revision = ++_bankControlRevision;
        final records = await history();
        if (!records.any(
          (r) =>
              r.started == entry.started &&
              r.plan.beforeHash == entry.plan.beforeHash &&
              r.plan.targetHash == entry.plan.targetHash,
        )) {
          throw StateError('This transfer belongs to another route.');
        }
        final fresh = await _readBank(generation, revision);
        _checkBankRoute(generation, revision);
        return entry.plan.compareRecovery(fresh);
      });
}
