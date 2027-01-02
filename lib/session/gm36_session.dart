import 'dart:async';

import 'package:flutter/foundation.dart';

import '../amp/conversion.dart' show effectLevelSwitch;
import '../amp/gm36.dart';
import '../amp/midi.dart';
import '../amp/parameters.dart' show gm36NativeFields, nativeLevelFields;
import '../midi/live_controllers.dart';
import '../protocol/gm36.dart';
import '../protocol/settings.dart' show Gm36Settings;
import '../protocol/sysex.dart' show GmPreset;
import 'gm36_simulator.dart';

part 'gm36_effect_status.dart';
part 'gm36_live.dart';
part 'gm36_operation.dart';

enum _Read { config, panel, bank, matchingBank, preset, factoryBank }

typedef Gm36Send = Future<void> Function(List<int>);
typedef _Tone = ({Map<int, int> raw, Map<int, int> values});

/// The GM36 read route, Live grant and one-use commands are independent.
/// A received identity is diagnostic. Only the transport qualifies a route.
final class Gm36Session extends ChangeNotifier {
  Gm36Session({
    this.timeout = const Duration(seconds: 8),
    this.onPanelReadFailure,
    this.canReadEffectStatus,
  });
  final Duration timeout;
  final VoidCallback? onPanelReadFailure;
  final bool Function()? canReadEffectStatus;
  Gm36Send? _send;
  Gm36Simulator? _sim;
  int _generation = 0;
  int _channel = 1;
  int _slot = 0;
  bool _omni = false;
  bool _havePanel = false;
  bool _awaitingFirstTone = false;
  int? _reportedProgram;
  bool _previewing = false;
  bool _draft = false;
  bool _recovered = false;
  bool _unreachable = false;
  bool _recoveryPanel = false;
  bool _settingsTimedOut = false;
  bool _panelTimedOut = false;
  bool? _speakerConnected;
  bool _needsPanel = false;
  bool get panelTimedOut => _panelTimedOut;
  int? _address;

  /// The panel address can anchor an explicit step, letter or comparison.
  /// It cannot prove which slot is active or authorize an implicit Store.
  int? get panelSlotHint => panelCurrent && !slotKnown ? _address : null;
  int? _pendingProgram;
  int _revision = 0;
  _Tone? _monitor;
  Gm36Send? _live;
  Future<void> Function(int field, int code)? _native;
  int _grant = 0;
  int _pendingLive = 0;
  VoidCallback? _onClose;
  Set<int> _controllers = const {};
  final _editedChannels = <int, Map<int, int>>{};
  final _editedGlobalEq = <int>{};
  bool _allowAudition = false;
  bool _playing = false;
  bool _automatic = false;
  bool _heartbeat = false;
  int? _requestedSlot;
  Gm36Operation? _operation;
  final _pedals = <int, int>{};
  final _switchFeedback = <int, int>{};
  final _queuedEffectChecks = <int>{};
  final _checkingEffects = <int>{};
  Timer? _effectTimer;
  bool? _reportedMute;
  int? get pendingProgram => _pendingProgram;
  int get toneRevision => _revision;
  bool get hasLocalDraft => _draft;
  bool get recoveredDraft => _recovered;
  bool get awaitingRecovery => _unreachable;
  bool get recoveryPanelReceived => _recoveryPanel;
  bool get previewing => _previewing;
  bool get readingSettings => _read == _Read.config;
  bool get settingsTimedOut => _settingsTimedOut;
  bool get live => _live != null;
  bool get auditioning => _playing;
  bool get canAudition => live && _allowAudition;
  bool canSendLive(int cc) => live && _controllers.contains(cc);
  bool get canEditNativeLevels => nativeLevelFields.every(canEditNative);

  /// Editor precision comes from the stored values. An injected CC-only
  /// session must never advertise a precision its grant cannot send.
  bool canEditNative(int field) =>
      gm36NativeFields.contains(field) &&
      (!live ||
          (_native != null &&
              canSendLive(field) &&
              (field != 12 || canSendLive(26))));
  bool? get reportedMute => _reportedMute;
  int? pedalInput(int cc) => _pedals[cc];
  bool get hasStoreSource => simulated || _havePanel || _draft || _previewing;
  void _announce() => notifyListeners();

  /// An edit-buffer address is not evidence of a GM36 program number.
  bool get slotKnown => simulated || _previewing || _reportedProgram != null;
  bool get awaitingPanel => _awaitingFirstTone;
  String? _error;
  Gm36Config? _config;
  Gm36Identity? _identity;
  Map<int, int> _values = {...gm36DefaultValues};
  Map<int, int> _raw = gm36CcToSysex(gm36DefaultValues);
  Map<int, Map<int, int>> _bank = const {};
  Map<int, Map<int, int>> _rawBank = const {};
  Uint8List? _dump;
  Completer<void>? _active;
  Completer<Uint8List>? _reply;
  _Read? _read;

  int get routeGeneration => _generation;
  bool get connected => _send != null || simulated;
  bool get simulated => _sim != null;
  bool get canRestore => simulated;
  bool get hasPanel => _havePanel;
  bool get panelCurrent =>
      _send != null && !_needsPanel && (_havePanel || _monitor != null);

  /// The GM36 chart does not document a STORE feedback controller.
  bool? get storeArmed => null;
  bool get reading => _active != null;
  // A heartbeat still occupies the request queue. Only presentation may
  // ignore it. Commands must wait for the reply and check eligibility again.
  Future<void>? get pendingHeartbeat => _heartbeat ? _active?.future : null;
  bool get foregroundReading => reading && !_heartbeat;
  bool get foregroundBusy =>
      foregroundReading || _operation != null || _playing;
  bool get busy => reading || _operation != null || _playing;
  bool get sendingCommand => _operation != null;
  int get slot => _slot;
  int get channel => _channel;
  bool get omni => _omni;
  String? get error => _error;
  Gm36Config? get config => _config;
  Gm36Identity? get identity => _identity;
  Map<int, int> get values => Map.unmodifiable(_values);
  Map<int, int> get rawValues => Map.unmodifiable(_raw);

  /// Only an explicit Store folds the three transient bypasses into levels.
  /// Drafts, comparisons and full-bank restores keep their native values.
  Map<int, int> get storeValues {
    if (_pendingLive != 0) {
      throw StateError('Wait for GM36 Live edits to finish before Store.');
    }
    return {
      ..._raw,
      for (final entry in effectLevelSwitch.entries)
        if (_values[entry.value]! < 64) entry.key: 0,
    };
  }

  Map<int, Map<int, int>> get bank => _bank;
  Map<int, Map<int, int>> get rawBank => _rawBank;
  Uint8List? get bankDump => _dump?.asUnmodifiableView();

  set channel(int value) {
    RangeError.checkValueInInterval(value, 1, 16);
    if (value != _channel) _routingChanged();
    _channel = RangeError.checkValueInInterval(value, 1, 16);
    notifyListeners();
  }

  set omni(bool value) {
    if (_omni != value) _routingChanged();
    _omni = value;
    notifyListeners();
  }

  void _routingChanged() {
    _revision++;
    _pedals.clear();
    _revoke();
  }

  void _reset({bool preserveDraft = false}) {
    _routingChanged();
    _draft = preserveDraft && _draft;
    _recovered = _draft;
    _monitor = null;
    _pendingProgram = null;
    _recoveryPanel = false;
    _settingsTimedOut = false;
    _panelTimedOut = false;
    _speakerConnected = null;
    _needsPanel = false;
    _address = null;
    _reportedMute = null;
    _switchFeedback.clear();
    _unreachable = false;
    _playing = false;
    _operation = null;
    _generation++;
    _reportedProgram = null;
    _previewing = false;
    final reply = _reply;
    if (reply != null && !reply.isCompleted) reply.complete(Uint8List(0));
    _heartbeat = false;
    _active?.complete();
    _active = null;
    _reply = null;
    _read = null;
    _send = null;
    _sim = null;
    _error = null;
    _identity = null;
    _config = null;
    _havePanel = false;
    _awaitingFirstTone = false;
    _bank = const {};
    _rawBank = const {};
    _dump = null;
  }

  void connect(Gm36Send send, {bool preserveDraft = false}) {
    _reset(preserveDraft: preserveDraft);
    _send = send;
    _slot = 0;
    if (!_draft) {
      _values = {...gm36DefaultValues};
      _raw = gm36CcToSysex(_values);
      _awaitingFirstTone = true;
    }
    notifyListeners();
  }

  void disconnect({bool preserveDraft = false}) {
    _reset(preserveDraft: preserveDraft);
    notifyListeners();
  }

  void markUnreachable() {
    final send = _send;
    if (send == null) return;
    _reset(preserveDraft: true);
    _send = send;
    _unreachable = true;
    notifyListeners();
  }

  void invalidatePanel({bool invalidateBank = false}) {
    _revision++;
    _revoke();
    _havePanel = false;
    _needsPanel = true;
    _monitor = null;
    _reportedProgram = null;
    _reportedMute = null;
    _config = null;
    if (invalidateBank) {
      _bank = const {};
      _rawBank = const {};
      _dump = null;
    }
    notifyListeners();
  }

  void simulate() {
    _reset();
    _sim = Gm36Simulator();
    _capture(_sim!.exchange(Gm36Sysex.requestBank()));
    select(0);
  }

  @override
  void dispose() {
    _reset();
    super.dispose();
  }

  Future<void> checkConnection({required Duration readTimeout}) =>
      _queue(_Read.config, limit: readTimeout, heartbeat: true);

  Future<void> requestConfig({Duration? readTimeout}) =>
      _queue(_Read.config, limit: readTimeout);
  Future<void> refresh({Duration? readTimeout}) =>
      _queue(_Read.panel, limit: readTimeout);
  Future<void> recoverPanel({Duration? readTimeout}) =>
      _queue(_Read.panel, automatic: true, limit: readTimeout);
  Future<void> requestBank() => _queue(_Read.bank);

  /// Return the validated factory report without replacing the captured user bank.
  Future<Uint8List> requestFactory() async {
    if (simulated || busy || live) {
      throw StateError('Wait for an idle wired GM36.');
    }
    final result = await _queue(_Read.factoryBank);
    if (result == null) {
      throw StateError(_error ?? 'GM36 factory read interrupted.');
    }
    return result;
  }

  /// Project an addressed read exactly like a bank slot, without publishing
  /// a new bank or replacing the sounding tone.
  Future<({Map<int, int> raw, Map<int, int> values})> comparisonTone(
    int slot,
  ) async {
    final cached = _rawBank[slot];
    if (cached != null) return (raw: cached, values: _bank[slot]!);
    final raw = (await requestPreset(slot)).values;
    return (
      raw: Map<int, int>.unmodifiable(raw),
      values: Map<int, int>.unmodifiable(_controls(raw)),
    );
  }

  Future<GmPreset> requestPreset(int slot) async {
    RangeError.checkValueInInterval(slot, 0, 127);
    final record = await _queue(_Read.preset, slot: slot);
    if (record == null) {
      throw StateError(_error ?? 'GM36 preset read interrupted.');
    }
    return Gm36Sysex.decode(record).preset;
  }

  /// Stage both replies privately. A mismatch, missing response or route
  /// replacement cannot promote one partial read into a saved snapshot.
  Future<void> readMatchingBank() async {
    final route = _generation;
    await _queue(_Read.matchingBank);
    if (route != _generation || _error != null || _dump == null) {
      throw StateError(_error ?? 'GM36 route changed before verification.');
    }
  }

  Future<Uint8List?> _queue(
    _Read read, {
    int? slot,
    Duration? limit,
    bool automatic = false,
    bool heartbeat = false,
  }) async {
    final route = _generation;
    while (_active != null) {
      await _active!.future;
      if (route != _generation) return null;
    }
    if (_operation != null || _playing) throw StateError('GM36 is busy.');
    if (!connected) {
      _error = 'Connect a GM36 first.';
      notifyListeners();
      return null;
    }
    final task = _active = Completer<void>();
    _heartbeat = heartbeat;
    final previousError = _error;
    _error = null;
    _read = read;
    _requestedSlot = slot;
    _automatic = automatic;
    if (read == _Read.config) {
      _checkingEffects
        ..clear()
        ..addAll(automatic ? _queuedEffectChecks : effectLevelSwitch.values);
      if (automatic) _queuedEffectChecks.clear();
    }
    _settingsTimedOut = false;
    if (read == _Read.panel) {
      _panelTimedOut = false;
      _revoke();
      _recoveryPanel = false;
      _identity = null;
    }
    if (!heartbeat) notifyListeners();
    try {
      if (route != _generation) return null;
      final result = await _query(read, limit: limit);
      if (route != _generation) return null;
      if (read == _Read.matchingBank) {
        if (_error case final failure?) throw FormatException(failure);
        final second = await _query(read);
        if (route != _generation) return null;
        if (!listEquals(result, second)) {
          throw StateError('GM36 bank reads differ. No snapshot replaced.');
        }
      }
      if (_error case final failure?) throw FormatException(failure);
      if (read == _Read.bank || read == _Read.matchingBank) _capture(result);
      if (read == _Read.panel) {
        if (_draft && automatic) {
          _monitor = null;
          _recovered = true;
          _havePanel = false;
        } else {
          final frame = Gm36Sysex.decode(result);
          if (_pendingProgram != null && frame.slot != _pendingProgram) {
            _reportedProgram = null;
            if (automatic) {
              throw StateError(
                'Program and GM36 panel differ. Read the current tone.',
              );
            }
          }
          _publishPanel(frame, requested: true);
        }
        _recoveryPanel = automatic;
        _unreachable = false;
      }
      return result;
    } catch (error) {
      if (route != _generation) return null;
      _error = 'GM36 ${read.name} failed. $error';
      if (read == _Read.panel) {
        _havePanel = false;
        _needsPanel = true;
        _monitor = null;
        _panelTimedOut = error is TimeoutException;
        onPanelReadFailure?.call();
      }
      if (read == _Read.config) {
        _settingsTimedOut = error is TimeoutException;
        _config = null;
        _reportedMute = null;
        _values[9] = 0;
        _revoke();
      }
      if (read == _Read.matchingBank) throw StateError(_error!);
      return null;
    } finally {
      if (_active == task) {
        _checkingEffects.clear();
        _read = null;
        _requestedSlot = null;
        _active = null;
        _reply = null;
        _heartbeat = false;
        task.complete();
        if (heartbeat && _error == null) {
          _error = previousError;
        } else {
          notifyListeners();
        }
      }
    }
  }

  Future<Uint8List> _query(_Read read, {Duration? limit}) async {
    _read = read;
    final request = switch (read) {
      _Read.factoryBank => Gm36Sysex.requestFactory(),
      _Read.config => Gm36Sysex.requestConfig(),
      _Read.panel => Gm36Sysex.requestEditBuffer(),
      _Read.preset => Gm36Sysex.requestPreset(_requestedSlot!),
      _Read.bank || _Read.matchingBank => Gm36Sysex.requestBank(),
    };
    if (read == _Read.factoryBank
        ? !Gm36Sysex.isFactoryRequest(request)
        : !Gm36Sysex.isReadRequest(request)) {
      throw StateError('Invalid GM36 query.');
    }
    final reply = _reply = Completer<Uint8List>();
    final simulator = _sim;
    if (simulator != null) {
      receive(simulator.exchange(request));
    } else {
      // Await driver handoff even when a reply arrived synchronously.
      await _send!(request).timeout(limit ?? timeout);
    }
    return reply.future.timeout(limit ?? timeout);
  }

  void _accept(List<int> bytes) {
    final reply = _reply;
    if (reply == null) return;
    if (reply.isCompleted) {
      _error = 'Duplicate GM36 reply. Read again.';
    } else {
      reply.complete(Uint8List.fromList(bytes));
    }
  }

  static Map<int, int> _controls(Map<int, int> raw) {
    final values = {...gm36DefaultValues, ...gm36SysexToCc(raw)};
    for (final pair in effectLevelSwitch.entries) {
      values[pair.value] = raw[pair.key] == 0 ? 0 : 127;
    }
    return values;
  }

  void _panel(Map<int, int> raw) {
    _revision++;
    _raw = {...raw};
    _values = _controls(raw);
    _values[9] = _reportedMute == true ? 127 : 0;
    _awaitingFirstTone = false;
  }

  static void _check(int id, int value) {
    if (!gm36ByCc.containsKey(id)) throw ArgumentError.value(id, 'cc');
    RangeError.checkValueInInterval(value, 0, 127);
  }

  /// Atomically swap a local edit buffer. Keep the current performance
  /// controls, and restore the effect switches independently of their levels.
  void revertLocalTone(Map<int, int> raw, Map<int, int> controls) {
    if (live || busy || (_send != null && !_draft && !_havePanel)) {
      throw StateError('Only idle local drafts can be reverted.');
    }
    final next = GmPreset.fromValues(raw);
    final values = _controls(next.values);
    for (final cc in const [52, 53, 54]) {
      final value = controls[cc]!;
      _check(cc, value);
      values[cc] = value;
    }
    for (final cc in const [7, 9, 20]) {
      values[cc] = _values[cc]!;
    }
    // APP can address two controller positions per packed six-bit rate.
    final speed = controls[26]!;
    _check(26, speed);
    if ((speed >> 1) != (next.values[12]! & 63)) {
      throw ArgumentError('Modulation rate does not match the tone.');
    }
    values[26] = speed;
    _beginDraft();
    _revision++;
    _sim?.revertBuffer(next, values);
    _values = values;
    _raw = {...next.values};
    _havePanel = simulated;
    notifyListeners();
  }

  void loadRaw(Map<int, int> raw) {
    final next = GmPreset.fromValues(raw);
    _replaceDraft();
    _panel(next.values);
    _sim?.load(_raw);
    _havePanel = simulated;
    notifyListeners();
  }

  void load(Map<int, int> values) {
    for (final entry in values.entries) {
      _check(entry.key, entry.value);
    }
    _replaceDraft();
    _panel(gm36CcToSysex({...gm36DefaultValues, ...values}));
    _values.addAll(values);
    if (connected) _values[9] = _reportedMute == true ? 127 : 0;
    _sim?.load(_raw, switches: values);
    _havePanel = simulated;
    notifyListeners();
  }

  void _replaceDraft() {
    if (_operation != null || _playing) throw StateError('GM36 is busy.');
    _revoke();
    _draft = _send != null;
    _monitor = null;
    _previewing = false;
    _pendingProgram = null;
    if (_read == _Read.panel) _error = 'GM36 tone changed during read.';
  }

  /// Preserve the actual native EQ bytes, including both low bits.
  void keepLocalSettings(Map<int, int> raw, {required bool eq}) {
    if (!eq) return;
    if (_send != null) throw StateError('Only local GM36 tones can retain EQ.');
    final prior = {24: raw[24]!, 25: raw[25]!};
    _values.addAll(gm36SysexToCc(prior));
    _raw.addAll(prior);
    _sim?.revertBuffer(GmPreset.fromValues(_raw), _values);
    _revision++;
    notifyListeners();
  }

  void _cc(int id, int value, {bool wire = true}) {
    final parameter = gm36ByCc[id];
    if (parameter == null) return;
    _values[id] = parameter.rawFor(parameter.indexFor(value));
    if (wire && id == 12) _values[26] = ((value & 31) << 2) + 2;
    _raw = gm36CcToSysex(_values, original: _raw);
  }

  /// Apply one exact preset field without first projecting it onto a CC.
  /// Only a typed, wired Live grant can forward the edit to an amplifier.
  void editNative(int field, int code) {
    if (!canEditNative(field)) throw StateError('Not a GM36 native control.');
    RangeError.checkValueInInterval(code, 0, 255, 'code');
    if (_playing || _operation != null) throw StateError('GM36 is busy.');
    _awaitingFirstTone = false;
    if (_sim case final model?) {
      receive(model.exchange(Gm36Sysex.writeParameter(field, code)));
      return;
    }
    if (!live) _beginDraft();
    _revision++;
    _parameter(field, code);
    if (live) {
      _rememberLiveControl(field);
      unawaited(_sendGesture(field, code, native: true));
    }
    notifyListeners();
  }

  /// Unconfirmed performance or power changes never use the Live grant.
  void edit(int cc, int raw) {
    _check(cc, raw);
    if (_playing || _operation != null) throw StateError('GM36 is busy.');
    if (live && !canSendLive(cc)) throw StateError('Not a GM36 Live control.');
    // APP and Monitor keep the exact incoming controller position in the
    // local draft. Only a wire-format round trip packs it to six bits.
    if ((live || simulated) && (cc == 12 || cc == 26) && canEditNative(12)) {
      final previous = _raw[12]!;
      final packed = cc == 12
          ? (gm36ByCc[12]!.indexFor(raw) << 6) | (previous & 63)
          : (previous & 192) | (raw >> 1);
      editNative(12, packed);
      return;
    }
    _awaitingFirstTone = false;
    if (_sim case final model?) {
      final value = cc == 12 ? (raw & 96) | (_values[26]! >> 2) : raw;
      receive(model.exchange(Gm36Midi.control(channel, cc, value)));
    } else {
      _revision++;
      if (!live) _beginDraft();
      _cc(cc, raw, wire: false);
      if (live) _rememberLiveControl(cc);
      if (live) unawaited(_sendGesture(cc, _wireValue(cc, raw, _values[26]!)));
      notifyListeners();
    }
  }

  void select(int slot) {
    RangeError.checkValueInInterval(slot, 0, 127);
    _replaceDraft();
    _slot = slot;
    if (_sim case final model?) {
      receive(model.exchange(Gm36Midi.program(channel, slot)));
    } else {
      final saved = _rawBank[slot];
      _previewing = saved != null;
      if (saved != null) _panel(saved);
      _havePanel = false;
      notifyListeners();
    }
  }

  void _publishPanel(Gm36Frame frame, {bool requested = false}) {
    final previous = _values;
    final oldAddress = _reportedProgram ?? _address;
    final moved = requested && oldAddress != null && frame.slot != oldAddress;
    final keepSwitches = _havePanel && !_draft && frame.isEditBuffer && !moved;
    if (requested) {
      _needsPanel = false;
      if (_pendingProgram == frame.slot) {
        _reportedProgram = frame.slot;
      } else if (moved) {
        _reportedProgram = null;
      }
      _address = frame.slot;
      if (moved && _operation == null) {
        _config = null;
        _reportedMute = null;
        _pedals.clear();
      }
    } else if (!frame.isEditBuffer || _address != frame.slot) {
      _address = null;
    }
    if (moved || !frame.isEditBuffer || _operation?._kind == _Kind.recall) {
      _cancelEffectChecks();
      _switchFeedback.clear();
    }
    _previewing = _draft = _recovered = false;
    _monitor = null;
    if (frame.isEditBuffer || simulated) _pendingProgram = null;
    if (!frame.isEditBuffer) _reportedProgram = frame.slot;
    _slot = _reportedProgram ?? 0;
    _panel(frame.preset.values);
    if (keepSwitches) {
      for (final id in const [52, 53, 54]) {
        _values[id] = previous[id]!;
      }
    }
    if (!simulated) {
      for (final id in const [1, 28, 29]) {
        _updateSwitch(id);
      }
    }
    _havePanel = frame.isEditBuffer || simulated;
  }

  // GM36 level reports omit the separate bypass flag. Use the exact
  // native level, unless a newer switch or a reported bypass overrides it.
  void _updateSwitch(int level) {
    final (toggle, muted) = switch (level) {
      1 => (52, _config?.modulationMuted),
      28 => (53, _config?.delayMuted),
      29 => (54, _config?.reverbMuted),
      _ => (0, null),
    };
    if (toggle == 0) return;
    _values[toggle] =
        _switchFeedback[toggle] ??
        (muted == true || _raw[level] == 0 ? 0 : 127);
  }

  // Identical settings bytes can still resolve a mute or bypass change.
  // Compare after applying all flags, including pending live feedback.
  (int, bool, bool?, int?, int?, int?, int?) get _settingsState => (
    _revision,
    live,
    _reportedMute,
    _values[9],
    _values[52],
    _values[53],
    _values[54],
  );

  void _flags(Gm36Config settings) {
    _reportedMute = settings.globalMute;
    _values[9] = settings.globalMute ? 127 : 0;
    void update() {
      for (final pair in effectLevelSwitch.entries) {
        // A poll can predate a newer switch or sweep. A targeted read
        // must also leave unrelated explicit switches untouched.
        if (_queuedEffectChecks.contains(pair.value)) continue;
        if (readingSettings &&
            reading &&
            (!_checkingEffects.contains(pair.value) ||
                (_automatic && !_canReadEffectStatus))) {
          continue;
        }
        _switchFeedback.remove(pair.value);
        _updateSwitch(pair.key);
      }
    }

    if (_draft) {
      _incoming(update);
    } else {
      update();
    }
  }

  void _controlReport(int id, int value, {required bool native}) {
    if (id == 7 || id == 20) {
      if (value <= 127) {
        if (_pedals[id] != value) _revision++;
        _pedals[id] = _values[id] = value;
      }
    } else if (id == 9) {
      final previous = _reportedMute;
      if (native || simulated) {
        _reportedMute = switch (value) {
          0 => false,
          127 => true,
          _ => null,
        };
      } else if (_reportedMute != (value >= 64)) {
        _reportedMute = null;
      }
      _values[9] = _reportedMute == true ? 127 : 0;
      if (_reportedMute != previous) _revision++;
    } else {
      _incoming(() {
        if (native) {
          _parameter(id, value);
        } else {
          _cc(id, value);
        }
        if (effectLevelSwitch.containsValue(id) && value <= 127) {
          _cancelEffectChecks(id);
          _switchFeedback[id] = _values[id]!;
        }
        _updateSwitch(id);
        final toggle = effectLevelSwitch[id];
        if (native && toggle != null) {
          if ((_values[toggle]! >= 64) != (value != 0)) {
            _recheckEffect(toggle);
          } else {
            _cancelEffectChecks(toggle);
          }
        }
      });
    }
  }

  void _parameter(int id, int value) {
    final p = gm36ByCc[id];
    if (p == null) return;
    if (p.isTransient) {
      if (value <= 127) _cc(id, value);
      return;
    }
    final projected = gm36SysexToCc({id: value});
    _values.addAll(projected);
    if (id == 26) {
      _raw = gm36CcToSysex(_values, original: _raw);
    } else {
      _raw[id] = p.choices.isNotEmpty && id != 12 ? projected[id]! : value;
    }
  }

  /// Only an inbound GM36 report can satisfy a query. Ignore echoes,
  /// foreign models, and generic MIDI traffic unrelated to this channel.
  void receive(List<int> bytes) {
    if (!connected || bytes.isEmpty) return;
    if (bytes.first != 0xf0) {
      final event = Gm36Midi.decode(bytes);
      if (event == null || (!omni && event.channel != channel)) return;
      if (_operation case final operation?) {
        operation._observeChannel(bytes);
        if (event is ProgramChange) return;
      }
      if (event is ControlChange) {
        _controlReport(event.cc, event.value, native: false);
      } else if (event is ProgramChange) {
        _revision++;
        _revoke();
        _config = null;
        _reportedMute = null;
        _switchFeedback.clear();
        _pedals.clear();
        _monitor = null;
        _address = null;
        _havePanel = false;
        if (_read == _Read.panel) {
          _error = 'Program changed while reading the panel.';
        }
        if (_draft) {
          _recovered = true;
        } else {
          _previewing = false;
          _reportedProgram = _pendingProgram = _slot = event.program;
          _awaitingFirstTone = true;
        }
      }
      notifyListeners();
      return;
    }
    if (Gm36Identity.tryDecode(bytes) case final identity?) {
      _identity = identity;
      notifyListeners();
      return;
    }
    if (bytes.length < 8 || bytes[7] != 6) return;
    try {
      final frame = Gm36Sysex.decode(bytes);
      if (!frame.fromAmp) return;
      _operation?._observe(frame);
      switch (frame.command) {
        case 4:
          if (_operation?._output != true) {
            _controlReport(frame.parameterId, frame.value, native: true);
          }
        case 0x40:
          if (_read == _Read.preset) {
            if (!frame.isEditBuffer && frame.slot == _requestedSlot) {
              _accept(bytes);
            }
          } else if (_read == _Read.panel && frame.isEditBuffer) {
            _accept(bytes);
          } else if (_operation == null &&
              !_draft &&
              !_needsPanel &&
              _read != _Read.panel) {
            if (!frame.isEditBuffer) _revoke();
            _publishPanel(frame);
          }
        case 0x51:
          if (_read == _Read.factoryBank) _accept(bytes);
        case 0x41:
          if (_read == _Read.bank || _read == _Read.matchingBank) {
            _accept(bytes);
          }
        case 0x50:
          final before = _settingsState;
          if (!listEquals(_config?.bytes, frame.config.bytes)) _revision++;
          final plugged = frame.config.speakerConnected;
          // The jack status alone cannot tell us the current output step.
          if (_speakerConnected != null && _speakerConnected != plugged) {
            _needsPanel = true;
            _havePanel = false;
            _monitor = null;
            _address = null;
            _revoke();
            if (_read == _Read.panel) {
              _error = 'Speaker status changed. Read the tone again.';
            }
          }
          _speakerConnected = plugged;
          if (live &&
              _config != null &&
              _config!.globalEq != frame.config.globalEq &&
              !_playing) {
            _revoke();
          }
          _config = frame.config;
          if (!_config!.hasKnownFields ||
              _config!.midiLearn ||
              (!_config!.omni && _config!.midiChannel != channel)) {
            _revoke();
          }
          _flags(_config!);
          if (_read == _Read.config) _accept(bytes);
          if (_heartbeat && before == _settingsState) return;
        default:
          return;
      }
    } on FormatException catch (error) {
      _error = error.message;
      _revoke();
    }
    notifyListeners();
  }

  static List<GmPreset> _decode(List<int> bytes) {
    final frame = Gm36Sysex.decode(bytes);
    if (!frame.fromAmp || frame.command != 0x41 || frame.bank.length != 128) {
      throw const FormatException('Expected a full GM36 bank report.');
    }
    return frame.bank;
  }

  static Uint8List encodeBank(List<Map<int, int>> rawPresets) =>
      Gm36Sysex.reportBank(rawPresets.map(GmPreset.fromValues).toList());

  void _capture(List<int> bytes) {
    final records = _decode(bytes);
    final raw = <int, Map<int, int>>{};
    final projected = <int, Map<int, int>>{};
    for (final (slot, record) in records.indexed) {
      raw[slot] = Map.unmodifiable(record.values);
      projected[slot] = Map.unmodifiable(_controls(record.values));
    }
    _bank = Map.unmodifiable(projected);
    _rawBank = Map.unmodifiable(raw);
    _dump = Uint8List.fromList(bytes);
    // Reading a bank alone does not identify the sounding program. Use the
    // selected slot as a local preview instead of showing a previous route.
    if (_awaitingFirstTone && !_draft && _pendingProgram == null) {
      _previewing = _reportedProgram == null;
      _draft = _send != null;
      _panel(raw[_slot]!);
    }
  }

  List<int> compare(List<int> dump) {
    final baseline = _dump;
    if (baseline == null) {
      throw StateError('Read the GM36 bank before comparing.');
    }
    final current = _decode(baseline);
    final other = _decode(dump);
    return [
      for (var i = 0; i < 128; i++)
        if (!listEquals(current[i].bytes, other[i].bytes)) i,
    ];
  }

  /// The transfer engine has separately checked every ACK and final byte.
  void acceptVerifiedBank(List<int> bytes) {
    _capture(bytes);
    invalidatePanel();
  }

  void applyVerifiedBank(List<int> bytes) => acceptVerifiedBank(bytes);

  Gm36Simulator get _model =>
      _sim ??
      (throw StateError('Physical GM36 writes require transfer review.'));

  List<int> exchangeSimulation(List<int> message) => _model.exchange(message);

  void setSimulatorSettings({int? midiChannel, bool? omni, bool? globalEq}) {
    final model = _model;
    final current = Gm36Sysex.decode(model.exchange(Gm36Sysex.requestConfig()))
        .config;
    receive(
      model.exchange(
        Gm36Settings.edit(
          current,
          midiChannel: midiChannel,
          omni: omni,
          globalEq: globalEq,
        ),
      ),
    );
  }

  void store(int slot) {
    RangeError.checkValueInInterval(slot, 0, 127);
    _model.store(slot);
    _slot = slot;
    _capture(_model.exchange(Gm36Sysex.requestBank()));
    notifyListeners();
  }

  void restore(List<int> dump) {
    final model = _model;
    model.restore(_decode(dump));
    _capture(model.exchange(Gm36Sysex.requestBank()));
    select(slot);
  }
}
