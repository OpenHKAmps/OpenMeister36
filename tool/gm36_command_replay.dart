// Offline transcript checks only. No Flutter, driver, process or port access.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:openmeister36/amp/midi.dart';
import 'package:openmeister36/amp/parameters.dart' show gm36NativeFields;
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/settings.dart' show Gm36Settings;
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;
import 'package:openmeister36/protocol/transfer.dart' show TransferPlan;

import 'gm36_replay.dart' show ProbeError, probeDeadline;

part 'gm36_command_profiles.dart';

const commandFormat = 'openmeister36-command-v1';
const _profiles = {
  'controls',
  'mute',
  'pedal',
  'settings',
  'recall',
  'soak',
  'store',
  'restore',
};
typedef _Bytes = List<int>;

// Errors returned to the caller never quote paths, metadata, frames or hashes.
void _check(bool ok, String message) {
  if (!ok) throw ProbeError(message);
}

_Bytes _read(Directory directory, String name, int limit) {
  final file = File.fromUri(directory.uri.resolve(name));
  _check(
    FileSystemEntity.typeSync(file.path, followLinks: false) ==
        FileSystemEntityType.file,
    'Expected a regular evidence file.',
  );
  final input = file.openSync();
  try {
    final data = input.readSync(limit + 1);
    _check(data.length <= limit, 'Evidence file too large.');
    return data;
  } finally {
    input.closeSync();
  }
}

_Bytes _decode(Object? encoded) {
  const maxEncodedLength = ((Gm36Sysex.maxLength + 2) ~/ 3) * 4;
  if (encoded is! String || encoded.length > maxEncodedLength) {
    throw const ProbeError('Invalid encoded frame.');
  }
  final bytes = base64Decode(encoded);
  _check(
    bytes.isNotEmpty &&
        bytes.length <= Gm36Sysex.maxLength &&
        base64Encode(bytes) == encoded,
    'Invalid frame size or encoding.',
  );
  return bytes;
}

bool _equal(_Bytes a, _Bytes b) =>
    a.length == b.length && a.indexed.every((e) => e.$2 == b[e.$1]);

/// Consume the whole trace in order. Never search ahead for a better match.
class _Trace {
  _Trace(this.events);
  final List<dynamic> events;
  int next = 0;
  int last = 0;
  bool get done => next == events.length;
  bool get hasReply => !done && events[next]['direction'] == 'in';

  _Bytes take(String direction) {
    _check(!done, 'Interrupted exchange.');
    final event = events[next++];
    if (event is! Map || event['direction'] != direction) {
      throw const ProbeError('Unexpected event direction.');
    }
    final time = event['us'];
    if (time is! int ||
        time < last ||
        (direction == 'in' && time - last > probeDeadline.inMicroseconds)) {
      throw const ProbeError('Invalid event order or late reply.');
    }
    last = time;
    final bytes = _decode(event['frame']);
    _check(
      event['sha256'] == sha256.convert(bytes).toString(),
      'Event digest mismatch.',
    );
    return bytes;
  }

  _Bytes exchange(_Bytes request) {
    _check(_equal(take('out'), request), 'Unexpected request or write.');
    return take('in');
  }

  Gm36Identity? optionalIdentity() {
    final inquiry = Gm36Identity.request();
    if (!done && events[next]['frame'] == base64Encode(inquiry)) {
      return Gm36Identity.tryDecode(exchange(inquiry)) ??
          (throw const ProbeError('Unexpected identity reply.'));
    }
    return null;
  }

  Gm36Frame panel() {
    final frame = Gm36Sysex.decode(exchange(Gm36Sysex.requestEditBuffer()));
    _check(
      frame.fromAmp && frame.command == 0x40 && frame.isEditBuffer,
      'Missing GM36 panel.',
    );
    return frame;
  }

  Gm36Config settings() {
    final frame = Gm36Sysex.decode(exchange(Gm36Sysex.requestConfig()));
    _check(
      frame.fromAmp &&
          frame.command == 0x50 &&
          frame.config.hasKnownFields &&
          !frame.config.midiLearn,
      'Unsupported GM36 settings.',
    );
    return frame.config;
  }

  /// A distinct command per control lets the final reads check every edit.
  /// A parameter report alone cannot substitute for those requested reads.
  int controls(Gm36Frame before, Gm36Config config) {
    final expected = <int, int>{};
    // Reserve the last four events for the panel and settings exchanges.
    while (events.length - next > 4) {
      final command = take('out');
      final cc = Gm36Midi.decode(command);
      final int field, value;
      if (cc is ControlChange) {
        field = cc.cc;
        value = cc.value;
        _check(
          config.omni || config.midiChannel == cc.channel,
          'Control on wrong MIDI channel.',
        );
        _check(
          field == 31
              ? expected.isEmpty && const {0, 42, 84, 126}.contains(value)
              : const {52, 53, 54, 55, 63, 64}.contains(field) &&
                    (value == 0 || value == 127),
          'Unsupported switch or channel selection.',
        );
      } else {
        final frame = Gm36Sysex.decode(command);
        _check(
          !frame.fromAmp && frame.command == 4,
          'Expected a GM36 Live edit.',
        );
        field = frame.parameterId;
        value = frame.value;
        _check(gm36NativeFields.contains(field), 'Unsupported native control.');
      }
      if (hasReply) {
        final feedback = take('in');
        _check(
          (cc is ControlChange && _equal(feedback, command)) ||
              _equal(feedback, Gm36Sysex.reportParameter(field, value)),
          'Control feedback mismatch.',
        );
      }
      _check(!expected.containsKey(field), 'Repeated control before readback.');
      expected[field] = value;
    }
    _check(expected.isNotEmpty, 'No controls to verify.');
    final after = panel();
    final status = settings();
    _check(
      after.slot == before.slot &&
          after.preset.values[30] == before.preset.values[30] &&
          status.bytes[0] == config.bytes[0] &&
          status.bytes[2] == config.bytes[2] &&
          status.globalMute == config.globalMute &&
          status.speakerConnected == config.speakerConnected,
      'Panel address, routing, mute or output changed.',
    );
    _checkTone(before, after, config, status, expected);
    return expected.length;
  }

  /// The reviewed target is separate from the observed writes. Deriving
  /// it from the final bank would silently accept missing or extra edits.
  /// Stored Power Soak values must match that target on every readback.
  int transfer(_Bytes target, {required bool single}) {
    final bank = Gm36Sysex.requestBank();
    final before = exchange(bank);
    _check(_equal(exchange(bank), before), 'Paired backups differ.');
    final plan = TransferPlan(before: before, target: target);
    _check(
      plan.slots.isNotEmpty &&
          (!single || plan.slots.length == 1) &&
          !plan.changesOpaque,
      'Invalid transfer scope or reserved bits.',
    );
    _check(_equal(exchange(bank), before), 'Bank preflight mismatch.');
    final original = Gm36Sysex.decode(before).bank;
    final desired = Gm36Sysex.decode(target).bank;
    for (final (index, slot) in plan.slots.indexed) {
      final read = Gm36Sysex.requestPreset(slot);
      _check(
        _equal(exchange(read), Gm36Sysex.reportPreset(slot, original[slot])),
        'Slot preflight mismatch.',
      );
      _check(
        _equal(exchange(plan.messages[index]), Gm36Sysex.reportAck(true)),
        'Missing or negative acknowledgement.',
      );
      _check(
        _equal(exchange(read), Gm36Sysex.reportPreset(slot, desired[slot])),
        'Slot readback mismatch.',
      );
    }
    _check(_equal(exchange(bank), target), 'Final bank mismatch.');
    return plan.slots.length;
  }
}

/// Validate the private evidence and return only a redacted summary.
Map<String, Object> replayCommands(Directory directory) {
  try {
    _check(
      FileSystemEntity.typeSync(directory.path, followLinks: false) ==
          FileSystemEntityType.directory,
      'Expected a capture directory.',
    );
    final data = _read(directory, 'capture.json', 512 * 1024);
    _check(
      ascii.decode(_read(directory, 'SHA256SUMS', 128)) ==
          '${sha256.convert(data)}  capture.json\n',
      'Capture digest mismatch.',
    );
    final capture = jsonDecode(utf8.decode(data)) as Map;
    final profile = capture['profile'];
    final events = capture['events'];
    final start = capture['startedUtc'] as String;
    _check(
      capture['format'] == commandFormat &&
          const {'wired', 'synthetic'}.contains(capture['source']) &&
          _profiles.contains(profile) &&
          RegExp(r'^[0-9a-f]{40}(-dirty)?$')
              .hasMatch(capture['revision'] as String) &&
          DateTime.parse(start).toUtc().toIso8601String() == start &&
          events is List &&
          events.length <= 782,
      'Invalid command metadata.',
    );
    final trace = _Trace(events as List);
    final identity = trace.optionalIdentity();
    final panel = trace.panel();
    final settings = trace.settings();
    final summary = switch (profile) {
      'controls' => {'matchedCommands': trace.controls(panel, settings)},
      'store' || 'restore' => {
        'matchedCommands': trace.transfer(
          _decode(capture['targetBank']),
          single: profile == 'store',
        ),
      },
      _ => trace.performance(profile as String, panel, settings, identity),
    };
    _check(trace.done, 'Extra events after verification.');
    return {
      'model': 'GM36',
      'declaredSource': capture['source'],
      'profile': profile,
      ...summary,
      'offlineOnly': true,
    };
  } on ProbeError {
    rethrow;
  } catch (_) {
    throw const ProbeError('Invalid or incomplete GM36 evidence.');
  }
}

void main(List<String> args) {
  if (args.length != 1 || args.single.startsWith('-')) {
    final help = args.length == 1 && args.single == '--help';
    (help ? stdout : stderr).writeln(
      'Usage: dart tool/gm36_command_replay.dart CAPTURE_DIRECTORY',
    );
    if (help) stdout.writeln('Profiles: ${_profiles.join(', ')}');
    exitCode = help ? 0 : 64;
    return;
  }
  try {
    stdout.writeln(jsonEncode(replayCommands(Directory(args.single))));
  } on ProbeError catch (error) {
    stderr.writeln(error.message);
    exitCode = 1;
  }
}
