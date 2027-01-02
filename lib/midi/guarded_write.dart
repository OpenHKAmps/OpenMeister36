part of 'transport.dart';

/// Only recognized GM36 fields are editable. Never borrow GM40 flags.
bool _editable(Gm36Config config) =>
    Gm36Settings.canEdit(config) && !config.midiLearn;

bool _confirmedSetup(MidiTransport route, List<int> message) {
  final base = route._config;
  if (base == null || !_editable(base)) return false;
  try {
    final next = Gm36Settings.apply(base, message);
    // Receiver, global EQ and global attenuation each require a separate
    // review. Never infer firmware capability from a shared config bit.
    final receiver = next.bytes[0] != base.bytes[0];
    final eq = next.globalEq != base.globalEq;
    final soak = next.globalSoak != base.globalSoak;
    if (soak) {
      return !eq &&
          !receiver &&
          route.verifiedIdentity?.supportsGlobalSoak == true &&
          route.allowsPower;
    }
    return receiver != eq;
  } on FormatException {
    return false;
  }
}

bool _matchesSoak(int requested, int reported) {
  final soak = gm36ByCc[30]!;
  return reported >= 0 &&
      reported <= 127 &&
      soak.indexFor(requested) == soak.indexFor(reported);
}

/// Check both the approved power transition and the preserved opaque bits
/// against the paired bank. A fresh addressed read is still required.
bool _confirmedSlot(
  MidiTransport route,
  List<int> message,
  TransferPlan? transfer,
) {
  final before = route._bankEvidence.paired;
  if (before == null) return false;
  final frame = Gm36Sysex.decode(message);
  if (frame.fromAmp || frame.command != 0x40 || frame.isEditBuffer) {
    return false;
  }
  final original = before.bank[frame.slot];
  final target = frame.preset;
  final change = transfer?.powerChanges[frame.slot];
  final power = original.values[30]!;
  if (change != null && change.before != power) return false;
  return target.values[30] == (change?.after ?? power) &&
      !listEquals(original.bytes, target.bytes) &&
      listEquals(
        GmPreset.fromValues(target.values, base: original).bytes,
        target.bytes,
      );
}

// Only timing clock, start, continue, stop and active sensing. An empty
// packet, reset, undefined status or any mixed data still interrupts.
bool _timingOnly(List<int> bytes) {
  const timing = {0xf8, 0xfa, 0xfb, 0xfc, 0xfe};
  return bytes.isNotEmpty && bytes.every(timing.contains);
}

/// The transport observes its own reads and the actual replies. A caller
/// cannot substitute a fabricated bank, reuse an old slot read or skip the
/// last preflight by calling a permit directly. The transfer engine separately
/// persists the backup, journal, ACKs and final verification.
final class _BankEvidence {
  Gm36Frame? _before;
  bool _matched = false;
  Gm36Frame? get paired => _matched ? _before : null;
  Gm36Frame? _pending;
  Gm36Frame? _addressed;
  Gm36Frame? _written;
  List<int>? _echo;
  bool _authorized = false;
  bool _rechecked = false;
  bool get awaitingAck => _authorized && _pending?.command == 0x40;

  /// A driver may return one exact copy of our latest bank command on MIDI
  /// Thru, either side of the reply. Neither it nor transport clock traffic
  /// can satisfy a read, consume its deadline, or authorize a second write.
  /// System Reset (FF), undefined statuses, and mixed packets still interrupt.
  bool isBackground(List<int> bytes) {
    if (_timingOnly(bytes)) return true;
    if (!listEquals(bytes, _echo)) return false;
    _echo = null;
    return true;
  }

  void reset({bool keepEcho = false}) {
    if (!keepEcho) _echo = null;
    _before = null;
    _matched = false;
    _pending = null;
    _addressed = null;
    _written = null;
    _authorized = false;
    _rechecked = false;
  }

  void arm(Gm36Frame original) {
    if (!identical(original, paired) || _pending != null || _authorized) {
      throw StateError('Repeat the paired backup before storing.');
    }
    _authorized = true;
    _addressed = null;
  }

  void sent(List<int> bytes) {
    if (bytes.isEmpty || bytes.first != 0xf0) {
      reset();
      return;
    }
    final frame = Gm36Sysex.decode(bytes);
    if (frame.command == 0x40) {
      final previous = _addressed;
      if (!_authorized ||
          !_rechecked ||
          _pending != null ||
          _written != null ||
          previous == null ||
          previous.slot != frame.slot ||
          !listEquals(previous.preset.bytes, _before!.bank[frame.slot].bytes)) {
        reset();
        throw StateError('A fresh matching slot read is required.');
      }
    } else if (frame.command != 1 &&
        (frame.command != 0 || frame.isEditBuffer)) {
      reset();
      return;
    }
    if (_pending != null) reset();
    _addressed = null;
    _pending = frame;
    _echo = List<int>.unmodifiable(bytes);
  }

  void receive(List<int> bytes) {
    final request = _pending;
    _pending = null;
    if (request == null) {
      reset();
      return;
    }
    try {
      final reply = Gm36Sysex.decode(bytes);
      if (reply.fromAmp) {
        if (request.command == 1 && reply.command == 0x41) {
          if (_written != null) {
            reset();
          } else if (listEquals(_before?.payload, reply.payload)) {
            _matched = true;
            _rechecked = _authorized;
          } else {
            // A new baseline is still the response to the latest request.
            reset(keepEcho: true);
            _before = reply;
          }
          return;
        }
        if (request.command == 0x40 &&
            reply.command == 0x4f &&
            bytes.length == 13 &&
            reply.acknowledged) {
          _written = request;
          return;
        }
        if (request.command == 0 &&
            reply.command == 0x40 &&
            !reply.isEditBuffer &&
            reply.slot == request.slot &&
            _authorized &&
            _rechecked) {
          final written = _written;
          if (written == null) {
            if (!listEquals(
              reply.preset.bytes,
              _before!.bank[reply.slot].bytes,
            )) {
              reset();
              return;
            }
            _addressed = reply;
            return;
          }
          if (written.slot == reply.slot &&
              listEquals(written.preset.bytes, reply.preset.bytes)) {
            _written = null;
            return;
          }
        }
      }
    } on FormatException {
      // Corrupt traffic invalidates evidence. The session owns diagnostics.
    }
    reset();
  }
}

/// Physical recall and CC30 temporarily own the reply stream. The driver
/// may respond synchronously, so advance only at the actual output boundary.
/// No echo substitutes for the solicited panel(s) or final settings reply.
enum _ChangeStep {
  preflight,
  awaitingConfig,
  armed,
  readPanel,
  awaitingPanel,
  readStatus,
  awaitingStatus,
  complete,
}

final class _VerifiedChange {
  _VerifiedChange(this.route, this.message, this.baseline) {
    _advance(_ChangeStep.preflight);
  }

  final MidiTransport route;
  final List<int> message;
  final Gm36Config baseline;
  bool get recall => message.length == 2;
  late _ChangeStep step;
  GmPreset? firstPanel;
  Timer? _deadline;
  final _age = Stopwatch();
  static const _limit = Duration(seconds: 8);

  void _advance(_ChangeStep next) {
    step = next;
    _deadline?.cancel();
    _age
      ..reset()
      ..start();
    if (step == _ChangeStep.complete) return;
    _deadline = Timer(_limit, () {
      if (identical(route._permit?._change, this)) {
        route.forgetPanel('Recall or Power Soak verification timed out');
      }
    });
  }

  void cancel() {
    _deadline?.cancel();
    if (route._verified &&
        step != _ChangeStep.complete &&
        step != _ChangeStep.preflight) {
      route.forgetPanel('Recall or Power Soak verification incomplete');
    }
  }

  void handoff(List<int> bytes) {
    if (route._writing == 1 && _age.elapsed < _limit) {
      if (step == _ChangeStep.preflight &&
          listEquals(bytes, Gm36Sysex.requestConfig())) {
        return _advance(_ChangeStep.awaitingConfig);
      }
      if (step == _ChangeStep.armed && listEquals(bytes, message)) {
        return _advance(_ChangeStep.readPanel);
      }
      if (step == _ChangeStep.readPanel &&
          listEquals(bytes, Gm36Sysex.requestEditBuffer())) {
        return _advance(_ChangeStep.awaitingPanel);
      }
      if (step == _ChangeStep.readStatus &&
          listEquals(bytes, Gm36Sysex.requestConfig())) {
        return _advance(_ChangeStep.awaitingStatus);
      }
    }
    route.forgetPanel('Unexpected request during recall or Power Soak');
    throw StateError('Missing preflight or out-of-order verification read.');
  }

  // Return true only for a scoped response. The raw stream still goes to
  // the AMP session, which independently verifies its own operation.
  bool receive(List<int> bytes) {
    // These packets never advance a step or extend its deadline.
    if (_timingOnly(bytes)) return true;
    if (step == _ChangeStep.complete || _age.elapsed >= _limit) return false;
    // Once a panel request leaves, another matching program could be a
    // second recall. Its tone may differ despite the same slot number.
    final echoesAllowed = step == _ChangeStep.readPanel && firstPanel == null;
    if (echoesAllowed && listEquals(bytes, message)) return true;
    if (echoesAllowed &&
        recall &&
        listEquals(bytes, [0xb0 | (message.first & 15), 16, message.last])) {
      return true;
    }
    try {
      final frame = Gm36Sysex.decode(bytes);
      if (!frame.fromAmp) return false;
      if (frame.command == 0x50) {
        final config = frame.config;
        if (!_editable(config)) return false;
        if (step == _ChangeStep.awaitingConfig) {
          if (!listEquals(config.bytes, baseline.bytes)) return false;
          _advance(_ChangeStep.armed);
        } else if (step == _ChangeStep.awaitingStatus) {
          // Effect bypass and modified bits may follow the new tone.
          if (config.bytes[0] != baseline.bytes[0] ||
              config.bytes[2] != baseline.bytes[2] ||
              config.globalMute != baseline.globalMute ||
              config.speakerConnected != baseline.speakerConnected) {
            return false;
          }
          if (recall) route._panelAddress = message.last;
          _advance(_ChangeStep.complete);
        } else {
          return false;
        }
        route._configRequest = null;
        route._solicitedConfig = true;
        route._config = config;
        return true;
      }
      if (!echoesAllowed && frame.command != 0x40) return false;
      if (frame.command == 4) {
        return frame.parameterId == (recall ? 16 : 30) &&
            (recall
                ? frame.value == message.last
                : _matchesSoak(message.last, frame.value));
      }
      if (frame.command != 0x40) return false;
      if (!frame.isEditBuffer) {
        return echoesAllowed && recall && frame.slot == message.last;
      }
      if (step != _ChangeStep.awaitingPanel) return false;
      if (recall) {
        if (frame.slot != message.last) return false;
        if (firstPanel == null) {
          firstPanel = frame.preset;
          _advance(_ChangeStep.readPanel);
          return true;
        }
        if (!listEquals(frame.preset.bytes, firstPanel!.bytes)) return false;
      } else if (frame.slot != route._panelAddress ||
          frame.preset.values[30] != message.last) {
        // CC30 cannot recall a program. Never attach another tone to the
        // previously confirmed slot, even when the new wattage matches.
        return false;
      }
      _advance(_ChangeStep.readStatus);
      return true;
    } on FormatException {
      return false;
    }
  }
}

/// Frozen proposal, bound both to the transport instance and its current
/// connection. Creating this object does not enable writing or send anything.
/// The confirmation UI must describe these exact [messages], never a future
/// re-encoding of a mutable preset or a subsequently selected slot.
final class MidiWritePlan {
  MidiWritePlan._(
    this._route,
    this.messages,
    this._baseline,
    this._bank,
    this._transfer,
  ) : routeRevision = _route.routeRevision;

  final MidiTransport _route;
  final int routeRevision;
  final List<List<int>> messages;
  final TransferPlan? _transfer;
  final Gm36Config? _baseline;
  final Gm36Frame? _bank;
  bool get _requiresPreflight =>
      !_route._rehearsal && _baseline != null && messages.single.length <= 3;

  /// Revoke a dismissed proposal. Later proposals supersede earlier ones.
  void cancel() {
    if (identical(_route._proposal, this)) _route._proposal = null;
  }

  /// Call only after user approval. This single-use transition grants
  /// exclusive access to the *specified* writes, never general SysEx output.
  MidiWritePermit authorize() {
    if (!identical(_route._proposal, this)) {
      throw StateError('This confirmation is no longer current.');
    }
    cancel();
    _checkRoute();
    if (_bank case final bank?) _route._bankEvidence.arm(bank);
    return _route._permit = MidiWritePermit._(this);
  }

  void _checkRoute() {
    if (!_route.connected ||
        _route.routeRevision != routeRevision ||
        _route.storeArmed ||
        _route._routeUnchecked ||
        _route._writing != 0) {
      throw StateError('MIDI route changed, is busy or has Store armed.');
    }
    if (_baseline != null &&
        !listEquals(_baseline.bytes, _route._config?.bytes)) {
      throw StateError('Global settings changed. Review the new values first.');
    }
  }
}

/// A consumed frame is never retried. The caller controls pacing, ACK checks
/// and readback. Use try/finally to [close] even on a timeout or cancellation.
/// Ordinary read requests remain available via [MidiTransport.send].
final class MidiWritePermit {
  MidiWritePermit._(this._plan) {
    if (_plan._requiresPreflight) {
      _change = _VerifiedChange(
        _route,
        _plan.messages.single,
        _plan._baseline!,
      );
    }
  }

  _VerifiedChange? _change;

  final MidiWritePlan _plan;
  MidiTransport get _route => _plan._route;
  int _index = 0;

  bool get active => identical(_route._permit, this);

  /// Transfer engines use one callback for writes and readbacks. Only valid
  /// reads bypass the ordered list, and never after disconnect or cancellation.
  Future<void> exchange(List<int> bytes) async {
    if (!active) throw StateError('MIDI write permission expired.');
    final message = List<int>.unmodifiable(bytes);
    if (!Gm36Sysex.isReadRequest(message)) return send(message);
    await _route.send(message);
    if (!active) throw StateError('MIDI route interrupted during readback.');
  }

  Future<void> send(List<int> bytes) async {
    if (!active) throw StateError('MIDI write permission expired.');
    try {
      if (_index >= _plan.messages.length ||
          !listEquals(_plan.messages[_index], bytes)) {
        throw StateError('Message does not match the next approved write.');
      }
      _plan._checkRoute();
      // Advance before yielding, and transmit only the frozen copy.
      final approved = _plan.messages[_index++];
      await _route._write(approved);
      if (!active) {
        throw StateError(
          'MIDI route interrupted. Check the amplifier before continuing.',
        );
      }
    } catch (_) {
      close();
      rethrow;
    }
  }

  void close() {
    if (active) {
      if (_plan._bank != null) _route._bankEvidence.reset();
      _route._permit = null;
      _change?.cancel();
    }
  }
}

/// Materialize a single recall, pedal position, mute, Power Soak or configuration change, or
/// one strictly ascending subset of the 128 stored presets. No raw edit-buffer
/// uploads, amp reports, reads, arbitrary controllers or mixed plans.
MidiWritePlan _prepare(
  MidiTransport route,
  Iterable<List<int>> source, {
  TransferPlan? transfer,
}) {
  final revision = route.routeRevision;
  if (!route.connected ||
      route.storeArmed ||
      route._permit != null ||
      route._routeUnchecked) {
    throw StateError(
      'A connected, idle route with Store disarmed is required.',
    );
  }
  route._proposal = null;
  final messages = <List<int>>[];
  for (final raw in source) {
    if (messages.length == 128 || raw.length > 47) {
      throw const FormatException('Oversized MIDI write plan');
    }
    messages.add(List<int>.unmodifiable(raw));
  }
  if (messages.isEmpty) throw const FormatException('Empty MIDI write plan');
  if (transfer != null && !route._rehearsal) {
    final bank = route._bankEvidence.paired;
    if (bank == null ||
        !listEquals(transfer.before, Gm36Sysex.reportBank(bank.bank))) {
      throw StateError('The reviewed bank must match two fresh AMP reads.');
    }
  }
  if (!messages.every(
    (message) => route._allowsConfirmed(message, transfer: transfer),
  )) {
    throw StateError('This command is unavailable on this route.');
  }

  Gm36Config? baseline;
  var lastSlot = -1;
  for (final message in messages) {
    if (messages.length == 1) {
      final channel = AmpMessage.decode(message);
      if (channel is ProgramChange) {
        if (!route._rehearsal) baseline = route._config;
        continue;
      }
      if (channel is ControlChange) {
        if (channel.cc == 7 || channel.cc == 20) continue;
        if (channel.cc == 9 && const {0, 127}.contains(channel.value)) continue;
        if (channel.cc == 30 &&
            const {0, 31, 62, 93, 124}.contains(channel.value)) {
          if (!route._rehearsal) baseline = route._config;
          continue;
        }
      }
      if (message.length == 16 && _confirmedSetup(route, message)) {
        baseline = route._config;
        if (baseline == null) throw StateError('Read global settings first.');
        continue;
      }
    }
    final frame = Gm36Sysex.decode(message);
    if (frame.fromAmp ||
        frame.command != 0x40 ||
        frame.isEditBuffer ||
        frame.slot <= lastSlot) {
      throw const FormatException(
        'Expected stored preset writes in slot order',
      );
    }
    lastSlot = frame.slot;
  }
  if (route.routeRevision != revision || route._permit != null) {
    throw StateError('MIDI route changed during preparation.');
  }
  return MidiWritePlan._(
    route,
    List.unmodifiable(messages),
    baseline,
    lastSlot >= 0 && !route._rehearsal ? route._bankEvidence.paired : null,
    transfer,
  );
}
