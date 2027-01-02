import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../amp/conversion.dart';
import '../amp/gm36.dart';
import '../amp/parameters.dart' show delayMsForCode, nativeLevelFields;
import '../library/gm36.dart';
import '../midi/driver.dart';
import '../midi/transport.dart';
import '../protocol/gm36.dart';
import '../protocol/sysex.dart' show GmPreset;
import '../protocol/transfer.dart';
import '../storage/gm36_catalog.dart';
import '../storage/transfer_journal.dart';
import 'gm36_session.dart';

part 'gm36_connection.dart';
part 'gm36_tone_revert.dart';
part 'gm36_transfer.dart';

/// Own the independent APP and AMP buffers. A connection starts in Monitor.
/// Only an explicit user action may acquire a Live or one-use write permit.
class Gm36Workstation extends ChangeNotifier {
  Gm36Workstation(
    this.catalog, {
    MidiDriver? driver,
    Object? root,
    MidiTransport? transport,
  }) : assert(driver == null || transport == null),
       midi =
           transport ?? MidiTransport.gm36(driver: driver, queryFirmware: true),
       journal = TransferJournal(root: root) {
    amp = Gm36Session(
      onPanelReadFailure: midi.forgetPanel,
      canReadEffectStatus: () =>
          !_disposed &&
          midi.verifiedModel &&
          (midi.canProbe || amp.readingSettings) &&
          !storeBlocked &&
          !storing &&
          !comparing &&
          !_preparingBank &&
          _transfer == null,
    );
    _input = midi.messages.listen(_receive);
    midi.addListener(_route);
    addListener(_resumeRouteChecks);
    app.addListener(() => _sessionChanged(app));
    amp.addListener(() {
      midi.holdDraft(amp.recoveredDraft);
      if (_comparisonContext != null
          ? _comparisonContext != _currentContext
          : comparing && !slotKnown) {
        comparing = false;
      }
      _sessionChanged(amp);
    });
    openLibrary();
  }

  final Gm36Catalog catalog;
  final MidiTransport midi;
  final TransferJournal journal;
  final app = Gm36Session();
  late final Gm36Session amp;
  late final StreamSubscription<List<int>> _input;
  BankTransfer? _transfer;
  int? _transferRoute;
  int _bankControlRevision = 0;
  bool _preparingBank = false;
  bool _disposed = false;
  void _emit() {
    if (!_disposed) notifyListeners();
  }

  bool hardware = false;
  bool _comparing = false;
  bool get comparing => _comparing;
  set comparing(bool value) {
    _comparing = value;
    if (!value) _clearComparison();
  }

  void _clearComparison() {
    _comparisonEpoch++;
    _comparisonContext = null;
    _comparisonTone = null;
    _comparisonSlot = null;
  }

  // Comparison is a display overlay. A provisional panel address or a picker
  // selection must never change the program, preview, bank or Store source.
  int _comparisonEpoch = 0;
  Record? _comparisonContext;
  _Tone? _comparisonTone;
  int? _comparisonSlot;
  int? get comparisonSlot => _comparisonSlot;
  int? get panelSlotHint =>
      hardware && midi.verifiedModel ? amp.panelSlotHint : null;
  Record get _currentContext => (
    _comparisonEpoch,
    hardware,
    midi.routeRevision,
    amp.routeGeneration,
    amp.toneRevision,
    amp.live,
    slotKnown,
    slot,
    panelSlotHint,
    amp.pendingProgram,
    amp.connected,
    amp.awaitingRecovery,
    storing,
    storeBlocked,
  );
  bool get canChooseComparison =>
      hardware &&
      !amp.simulated &&
      amp.connected &&
      !slotKnown &&
      panelSlotHint == null &&
      !comparing &&
      !storing &&
      _comparisonContext == null &&
      amp.pendingProgram == null;

  bool _globalEq = false;
  bool get globalEq => _globalEq;
  set globalEq(bool enabled) {
    if (_globalEq == enabled) return;
    _globalEq = enabled;
    notifyListeners();
  }

  // The state used by automatic read-only recovery is scoped to this owner.
  Timer? _watch;
  Timer? _storeExpiry;
  Timer? _programRead;
  (int, int)? _deferredProgram;
  String? _interruptedRoute;
  bool _wasHardware = false;
  bool _polling = false;
  Future<void>? _startupReads;

  Gm36Preset? _source;
  bool get storing => _source != null;
  Gm36Session get buffer => hardware ? amp : app;
  int get slot => buffer.slot;
  bool get slotKnown => !hardware || amp.slotKnown;
  bool get storeBlocked => amp.storeArmed == true || midi.storeArmed;
  Gm36Preset get preset => catalog.library.presets[slot];

  /// A file picked while viewing AMP must still preserve an edited APP tone.
  /// Redo also constitutes pending local work after reverting an edit.
  bool get hasPendingAppEdits {
    if (_history.containsKey(app) || storing) return true;
    final saved = catalog.library.presets[app.slot];
    return _toneChanges(_tone(app), (
      raw: saved.toSysex(),
      values: saved.values,
    )).isNotEmpty;
  }

  Gm36Library? _baseline;
  // Accepting a particular stored tone must not hide a later external edit
  // at the same address. These snapshots contain native (eight-bit) values.
  final _resolved = <int, Map<int, int>>{};

  /// A previous protected snapshot can expose a change made outside the editor.
  /// The route hash groups snapshots and does not identify a particular head.
  Gm36Preset? get previous {
    if (!hardware ||
        !slotKnown ||
        amp.rawBank[slot] == null ||
        mapEquals(_resolved[slot], amp.rawBank[slot])) {
      return null;
    }
    final saved = _baseline?.presets[slot];
    if (saved == null || mapEquals(saved.toSysex(), amp.rawBank[slot])) {
      return null;
    }
    return saved;
  }

  Map<int, int>? get original =>
      _comparisonTone?.raw ??
      (!hardware
          ? preset.toSysex()
          : amp.slotKnown
          ? previous?.toSysex() ?? amp.rawBank[slot]
          : null);
  Map<int, int> get raw =>
      comparing ? original ?? buffer.rawValues : buffer.rawValues;
  Map<int, int>? get _stored =>
      _comparisonTone?.values ??
      (!hardware
          ? preset.values
          : amp.slotKnown
          ? previous?.values ?? amp.bank[slot]
          : null);

  /// APP and Simulator retain local settings. A real AMP uses its own report.
  bool get usesGlobalEq =>
      hardware && !amp.simulated ? amp.config?.globalEq == true : globalEq;

  bool get usesGlobalSoak =>
      hardware &&
      !amp.simulated &&
      amp.config?.globalSoak == true &&
      midi.verifiedIdentity?.supportsGlobalSoak == true;

  /// The faceplate marker describes preset edits. An external change since
  /// the last backup must remain visible even when the control is global.
  Set<int> get changed {
    final changes = changedControls(
      current: buffer.values,
      currentRaw: buffer.rawValues,
      stored: _stored,
      storedRaw: original,
    );
    if (changes.isEmpty || previous != null) return changes;
    if (usesGlobalEq) changes.removeAll(const [24, 25]);
    if (usesGlobalSoak) changes.remove(30);
    return changes;
  }

  Map<int, int> get values =>
      comparing ? {...buffer.values, ...?_stored} : buffer.values;

  int get delayMs {
    if (!hardware && (comparing || app.rawValues[4] == preset.toSysex()[4])) {
      return preset.delayMs;
    }
    if (comparing && previous != null) return previous!.delayMs;
    return delayMsForCode(raw[4] ?? 0).round();
  }

  void enableLive() {
    if (!hardware ||
        storing ||
        comparing ||
        !amp.panelCurrent ||
        amp.busy ||
        storeBlocked ||
        !midi.allowsLive ||
        _transfer != null) {
      throw StateError(
        'Check the wired GM36 connection and read the current tone.',
      );
    }
    final grant = midi.beginLive(
      channel: amp.channel,
      onRevoked: amp.disableLive,
    );
    try {
      amp.enableLive(
        grant.send,
        sendNative: grant.supportsNative ? grant.sendNative : null,
        controllers: grant.controllers,
        allowAudition: midi.allowsAudition,
        onClose: grant.close,
      );
    } catch (_) {
      grant.close();
      rethrow;
    }
  }

  void _switch(bool value) {
    _source = null;
    hardware = value;
    comparing = false;
    notifyListeners();
  }

  Future<void> connection(bool simulate) async {
    await midi.disconnect();
    if (_disposed) return;
    amp.disconnect();
    if (simulate) {
      amp.simulate();
      _loadBaseline();
    }
    _switch(simulate);
  }

  void switchMemory() {
    if (!amp.connected) throw StateError('Connect a GM36 or choose Simulator.');
    if (amp.live) amp.disableLive();
    hardware = !hardware;
    comparing = false;
    notifyListeners();
  }

  void openLibrary([int? index]) {
    if (amp.live) amp.disableLive();
    _switch(false);
    select(index ?? catalog.library.activePresetNumber);
  }

  void select(int index) {
    if (hardware && !amp.simulated && !amp.rawBank.containsKey(index)) {
      throw StateError('Read the GM36 bank before previewing a stored slot.');
    }
    _source = null;
    comparing = false;
    final editor = buffer;
    final prior = editor.rawValues;
    _history.remove(editor);
    if (editor.live) editor.disableLive();
    editor.select(index);
    if (!hardware) app.loadRaw(preset.toSysex());
    if (globalEq && (!hardware || amp.simulated)) {
      final loaded = _tone(editor);
      editor.keepLocalSettings(prior, eq: true);
      _remember(editor, _tone(editor), loaded, false);
    }
    notifyListeners();
  }

  // Ignore connection status redraws, heartbeat replies and pedal changes.
  // A new on-wire tone invalidates only its own history. When Live feedback
  // matches the current CC snapshot, keep a reversible physical edit.
  final _history = <Gm36Session, Gm36ToneRevert>{};
  Gm36Session? _editing;
  void _sessionChanged(Gm36Session session) {
    if (session == _editing || _disposed) return;
    final plan = _history[session];
    if (plan != null &&
        (plan._route != session.routeGeneration ||
            plan._live != session.live ||
            plan._slot != session.slot ||
            _toneChanges(_tone(session), plan._before).isNotEmpty)) {
      _history.remove(session);
    }
    notifyListeners();
  }

  Gm36ToneRevert? get toneRevert =>
      !comparing && !storing && !buffer.foregroundBusy
      ? _history[buffer]
      : null;

  void edit(int cc, int value) => _edit(cc, value, native: false);

  /// Use the full position of each level dial and Delay Time. The packed
  /// modulation controls are edited separately via their type and speed.
  void editNative(int field, int code) {
    if (field != 4 && !nativeLevelFields.contains(field)) {
      throw ArgumentError.value(field, 'field');
    }
    _edit(field, code, native: true);
  }

  void _edit(int cc, int value, {required bool native}) {
    final session = buffer;
    if (session.auditioning || comparing) return;
    _source = null;
    final previous = _history[session];
    final before = _tone(session);
    final route = session.routeGeneration;
    final wasLive = session.live;
    final selected = session.slot;
    // A synchronous driver callback can invalidate a gesture before the
    // linked bypass edit. Do not turn the rest of the gesture into a draft.
    bool interrupted() {
      if (route == session.routeGeneration &&
          wasLive == session.live &&
          selected == session.slot &&
          identical(session, buffer)) {
        return false;
      }
      _history.remove(session);
      return true;
    }

    _editing = session;
    try {
      if (native) {
        session.editNative(cc, value);
      } else {
        session.edit(cc, value);
      }
      if (interrupted()) return;
      // Group a deliberate level movement and bypass in one undo step.
      // Incoming MIDI goes through the session and never synthesizes a send.
      final toggle = effectLevelSwitch[cc];
      if (toggle != null &&
          (native ? before.raw[cc] : before.values[cc]) != value) {
        final enabled = value == 0 ? 0 : 127;
        if (before.values[toggle] != enabled) session.edit(toggle, enabled);
        if (interrupted()) return;
      }
      final after = _tone(session);
      if (_toneChanges(before, after).isNotEmpty) {
        final target = previous == null || previous.redo
            ? before
            : previous._target;
        _remember(session, after, target, false);
      }
    } finally {
      _editing = null;
      notifyListeners();
    }
  }

  void _remember(Gm36Session session, _Tone current, _Tone target, bool redo) {
    final changed = _toneChanges(current, target);
    final controls = session.live
        ? session.liveRevertControls(target.raw, changed)
        : changed;
    if (controls.isEmpty) {
      _history.remove(session);
    } else {
      _history[session] = Gm36ToneRevert._(
        current,
        target,
        controls,
        redo,
        session.routeGeneration,
        session.live,
        session.slot,
      );
    }
  }

  /// Local undo is synchronous and retains eight-bit precision. Live undo
  /// uses only the permitted transient controllers. It never stores a preset.
  FutureOr<void> revertTone(Gm36ToneRevert plan) {
    if (buffer.pendingHeartbeat != null) {
      return waitForHeartbeat().then((_) => _applyRevert(plan));
    }
    return _applyRevert(plan);
  }

  FutureOr<void> _applyRevert(Gm36ToneRevert plan) {
    if (!identical(plan, toneRevert)) {
      throw StateError('Tone changed. Review the changes again.');
    }
    final session = buffer;
    final before = _tone(session);
    _history.remove(session);
    if (session.live) return _revertLive(session, plan, before);
    _editing = session;
    try {
      session.revertLocalTone(plan._target.raw, plan._target.values);
      _remember(session, _tone(session), before, !plan.redo);
    } finally {
      _editing = null;
      notifyListeners();
    }
  }

  Future<void> _revertLive(
    Gm36Session session,
    Gm36ToneRevert plan,
    _Tone before,
  ) async {
    await session.revertLiveTone(
      plan._target.raw,
      plan._target.values,
      plan.controls,
    );
    if (_disposed ||
        session.routeGeneration != plan._route ||
        !session.live ||
        session.error != null ||
        !hardware) {
      return;
    }
    _remember(session, _tone(session), before, !plan.redo);
    notifyListeners();
  }

  /// A physical comparison may need a single addressed read. Keep the usual
  /// protected baseline for a known slot and discard replies after any edit,
  /// route change, cancellation or memory switch, even a switch away and back.
  Future<void> compareStored([int? selected]) async {
    if (selected != null && !canChooseComparison) return;
    if (comparing ||
        _comparisonContext != null ||
        !hardware ||
        amp.simulated ||
        (slotKnown && original != null)) {
      compare();
      return;
    }
    final target = slotKnown ? slot : panelSlotHint ?? selected;
    if (target == null ||
        !amp.connected ||
        amp.pendingProgram != null ||
        storing ||
        storeBlocked ||
        amp.awaitingRecovery ||
        amp.foregroundBusy ||
        _preparingBank ||
        _transfer != null) {
      throw StateError('Wait for an idle GM36 and choose a preset to compare.');
    }
    final context = _comparisonContext = _currentContext;
    bool current() => !_disposed && context == _currentContext;
    try {
      if (amp.pendingHeartbeat != null) await waitForHeartbeat();
      if (!current()) return;
      final tone = await amp.comparisonTone(target);
      if (!current()) return;
      _comparisonTone = tone;
      _comparisonSlot = slotKnown ? null : target;
      comparing = true;
    } catch (_) {
      if (current()) rethrow;
    } finally {
      if (context == _comparisonContext) {
        if (!comparing) _clearComparison();
        _emit();
      }
    }
  }

  void compare() {
    if (_comparisonContext != null) {
      comparing = false;
      _emit();
      return;
    }
    if (!slotKnown) {
      throw StateError(
        'Preview a slot or hold Compare to check all 128 slots.',
      );
    }
    if (original == null) throw StateError('Read the GM36 bank to compare.');
    comparing = !comparing;
    notifyListeners();
  }

  Gm36Preset _snapshot() {
    if (_comparisonContext != null && (!comparing || !slotKnown)) {
      throw StateError('Exit Compare before storing a tone.');
    }
    if (!hardware) return comparing ? preset : preset.withRaw(app.storeValues);
    if (comparing && previous != null) return previous!;
    if (!amp.hasStoreSource && !(comparing && amp.rawBank.containsKey(slot))) {
      throw StateError('Read a GM36 tone first.');
    }
    return Gm36Preset.fromSysex(
      comparing ? raw : amp.storeValues,
      name: preset.name,
      author: preset.author,
    );
  }

  void arm() {
    _source = storing ? null : _snapshot();
    if (storing && amp.live) amp.disableLive();
    notifyListeners();
  }

  Future<void> store(int destination) async {
    final frozen = _source ?? _snapshot();
    if (hardware) {
      if (!amp.simulated) {
        throw StateError('Review and confirm a physical Store before writing.');
      }
      amp.loadRaw(frozen.toSysex());
      amp.store(destination);
      _resolved[destination] = amp.rawBank[destination]!;
    } else {
      final key = catalog.refAt(catalog.index).key;
      final revision = app.toneRevision;
      final pending = _source;
      await catalog.store(destination, frozen);
      if (_disposed) return;
      if (hardware ||
          key != catalog.refAt(catalog.index).key ||
          app.toneRevision != revision ||
          !identical(pending, _source)) {
        if (identical(pending, _source)) _source = null;
        notifyListeners();
        return;
      }
    }
    _source = null;
    select(destination);
  }

  Future<void> rename({String? name, String? author}) async {
    if (hardware) throw StateError('Names and authors belong to APP memory.');
    _source = null;
    await catalog.store(slot, preset.copyWith(name: name, author: author));
    if (!_disposed) notifyListeners();
  }

  /// Resolve a slot that has drifted from an earlier capture. Copying to APP
  /// first preserves the stored library and never discards a pending edit.
  Future<void> resolveDrift() async {
    final saved = previous;
    if (saved == null) throw StateError('Review the changed slot again.');
    final target = slot;
    final generation = amp.routeGeneration;
    final source = amp.rawBank[target]!;
    void checkSource() {
      if (_disposed ||
          generation != amp.routeGeneration ||
          target != slot ||
          !identical(saved, previous) ||
          !mapEquals(source, amp.rawBank[target]) ||
          comparing) {
        throw StateError('AMP source changed. Compare the slot again.');
      }
    }

    if (comparing) {
      if (!amp.simulated) throw StateError('Review the physical Store first.');
      amp.loadRaw(saved.toSysex());
      amp.store(target);
    } else {
      if (catalog.locked) {
        throw StateError('Duplicate this library before editing.');
      }
      final updated = preset.withRaw(source);
      final destination = catalog.refAt(catalog.index);
      final revision = app.toneRevision;
      final clean =
          app.slot == target &&
          _history[app] == null &&
          mapEquals(
            app.rawValues,
            destination.library.presets[target].toSysex(),
          );
      await catalog.backupActive();
      if (catalog.refAt(catalog.index).key != destination.key ||
          !identical(destination.library, catalog.library)) {
        throw StateError('Active library changed.');
      }
      checkSource();
      await catalog.store(target, updated);
      // The write is durable, but a different library or a newer save can
      // now own the editor. Leave its buffer and this comparison untouched.
      if (catalog.refAt(catalog.index).key != destination.key ||
          !identical(catalog.library.presets[target], updated)) {
        throw StateError('APP changed during the save. Compare again.');
      }
      checkSource();
      if (clean && app.slot == target && app.toneRevision == revision) {
        app.loadRaw(updated.toSysex());
      }
    }
    _resolved[target] = amp.rawBank[target]!;
    comparing = false;
    notifyListeners();
  }

  Future<void> backup() async {
    if (!hardware) return catalog.backupActive();
    return backupBank();
  }

  Uint8List get transferData =>
      catalog.dump ??
      Gm36Session.encodeBank([
        for (final p in catalog.library.presets) p.toSysex(),
      ]);

  @override
  void dispose() {
    _disposed = true;
    cancelTransfer();
    _programRead?.cancel();
    _watch?.cancel();
    _storeExpiry?.cancel();
    midi.removeListener(_route);
    _input.cancel();
    midi.dispose();
    app.dispose();
    amp.dispose();
    super.dispose();
  }
}
