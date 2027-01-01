part of 'gm36_command_replay.dart';

/// Require exact untouched bytes, including reserved fields. A voice change
/// may recover channel-local scratch settings in the GM36 simulator. Keep
/// explicit commands and global EQ authoritative even across that change.
void _checkTone(
  Gm36Frame before,
  Gm36Frame after,
  Gm36Config config,
  Gm36Config status,
  Map<int, int> edits,
) {
  final prior = before.preset;
  final voice = edits[31];
  final tone = GmPreset.fromValues({
    ...prior.values,
    if (voice != null && voice != prior.values[31])
      for (final field in [
        56,
        57,
        21,
        22,
        23,
        64,
        if (!config.globalEq) ...[24, 25],
      ])
        field: after.preset.values[field]!,
    ...edits,
  }, base: prior);
  _check(
    _equal(tone.bytes, after.preset.bytes),
    'Tone readback mismatch or collateral panel change.',
  );
  var flags = config.bytes[1];
  for (final cc in [52, 53, 54]) {
    if (edits[cc] case final value?) {
      final mask = 2 << (cc - 52);
      flags = value == 0 ? flags | mask : flags & ~mask;
    }
  }
  _check(status.bytes[1] == flags, 'Mute or bypass readback mismatch.');
}

extension _Performance on _Trace {
  /// Follow the GM36 one-use command sequence. A matching echo, when
  /// present, cannot replace a requested status or panel report.
  Map<String, Object> performance(
    String profile,
    Gm36Frame before,
    Gm36Config config,
    Gm36Identity? identity,
  ) {
    if (profile != 'pedal') {
      _check(
        _equal(config.bytes, settings().bytes),
        'Changed settings preflight.',
      );
      // The faceplate refreshes mute before planning the command. The
      // session then performs its own preflight. A direct operation has
      // only the latter. Never skip arbitrary reads or changed settings.
      if (profile == 'mute' &&
          !done &&
          events[next]['frame'] == base64Encode(Gm36Sysex.requestConfig())) {
        _check(
          _equal(config.bytes, settings().bytes),
          'Changed mute preflight.',
        );
      }
    }
    final bytes = take('out');
    final message = Gm36Midi.decode(bytes);
    if (message != null) {
      _check(
        config.omni || message.channel == config.midiChannel,
        'Command on wrong MIDI channel.',
      );
    }
    if (profile == 'pedal') {
      _check(
        message is ControlChange && const {7, 20}.contains(message.cc),
        'Expected a pedal command.',
      );
      final echo = hasReply;
      if (echo) _check(_equal(take('in'), bytes), 'Unexpected pedal feedback.');
      return {
        'observedCommands': 1,
        'echoObserved': echo,
        'positionReadback': false,
      };
    }

    switch (profile) {
      case 'settings':
        final expected = Gm36Settings.apply(config, bytes);
        final soak = expected.globalSoak != config.globalSoak;
        final groups = [
          expected.bytes[0] != config.bytes[0],
          expected.globalEq != config.globalEq,
          soak,
        ];
        _check(
          groups.where((changed) => changed).length == 1,
          'Expected exactly one settings group.',
        );
        if (soak) {
          _check(
            config.speakerConnected && identity?.supportsGlobalSoak == true,
            'Global attenuation evidence missing.',
          );
        }
        if (hasReply) {
          final reply = Gm36Sysex.decode(take('in'));
          _check(
            reply.fromAmp &&
                reply.command == 0x50 &&
                Gm36Settings.matches(expected, reply.config) &&
                reply.config.speakerConnected == config.speakerConnected,
            'Conflicting settings feedback.',
          );
        }
        final status = settings();
        _check(
          Gm36Settings.matches(expected, status) &&
              status.speakerConnected == config.speakerConnected,
          'Settings readback mismatch.',
        );
      case 'mute':
        _check(
          message is ControlChange &&
              message.cc == 9 &&
              message.value == (config.globalMute ? 0 : 127),
          'Expected a mute transition.',
        );
        if (hasReply) {
          final feedback = take('in');
          _check(
            _equal(feedback, bytes) ||
                _equal(feedback, Gm36Sysex.reportParameter(9, bytes.last)),
            'Conflicting mute feedback.',
          );
        }
        final status = _stableStatus(config);
        _check(
          status.bytes[1] == (config.bytes[1] ^ 1),
          'Mute or effect bypass mismatch.',
        );
      case 'recall':
        _check(
          message is ProgramChange && config.speakerConnected,
          'Expected a recall with speaker indication.',
        );
        if (hasReply) {
          final feedback = take('in');
          if (!_equal(feedback, bytes)) {
            final frame = Gm36Sysex.decode(feedback);
            _check(
              frame.fromAmp &&
                  frame.command == 0x40 &&
                  !frame.isEditBuffer &&
                  frame.slot == bytes.last,
              'Unexpected recall feedback.',
            );
          }
        }
        final first = panel();
        _check(
          first.slot == bytes.last && _equal(first.payload, panel().payload),
          'Recall address or panel mismatch.',
        );
        _check(
          _stableStatus(config).globalMute == config.globalMute,
          'Mute changed on recall.',
        );
      case 'soak':
        _check(
          message is ControlChange &&
              message.cc == 30 &&
              const {0, 31, 62, 93, 124}.contains(message.value) &&
              (message.value == 0 || config.speakerConnected),
          'Unsupported output step or missing speaker indication.',
        );
        if (hasReply) {
          final feedback = take('in');
          _check(
            _equal(feedback, bytes) ||
                _equal(feedback, Gm36Sysex.reportParameter(30, bytes.last)),
            'Conflicting output feedback.',
          );
        }
        final after = panel();
        _check(before.slot == after.slot, 'Panel address changed.');
        _checkTone(before, after, config, _stableStatus(config), {
          30: bytes.last,
        });
      default:
        throw const ProbeError('Unsupported command profile.');
    }
    return {'matchedCommands': 1};
  }

  Gm36Config _stableStatus(Gm36Config before) {
    final status = settings();
    _check(
      status.bytes[0] == before.bytes[0] &&
          status.bytes[2] == before.bytes[2] &&
          status.speakerConnected == before.speakerConnected,
      'Receiver, global mode or speaker indication changed.',
    );
    return status;
  }
}
