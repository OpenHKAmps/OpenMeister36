// Offline only. Keep this file independent of Flutter and MIDI drivers.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:openmeister36/protocol/gm36.dart';

import 'gm36_rehearse.dart' show rehearseBank;

const probeDeadline = Duration(seconds: 8);

/// Only fixed diagnostics can go to the terminal. Driver and parser errors
/// may embed paths, interface identifiers or portions of the private file.
final class ProbeError extends FormatException {
  const ProbeError(super.message);
}

enum ProbeStep {
  panel,
  settings,
  bank1,
  bank2;

  List<int> get request => switch (this) {
    panel => Gm36Sysex.requestEditBuffer(),
    settings => Gm36Sysex.requestConfig(),
    bank1 || bank2 => Gm36Sysex.requestBank(),
  };

  /// Host writes can have the same opcode and length as an amp report.
  /// Decode the endpoint and the address before accepting the reply.
  bool accepts(List<int> bytes) {
    try {
      final frame = Gm36Sysex.decode(bytes);
      return frame.fromAmp &&
          switch (this) {
            panel => frame.command == 0x40 && frame.isEditBuffer,
            settings => frame.command == 0x50,
            bank1 || bank2 => frame.command == 0x41 && frame.bank.length == 128,
          };
    } on FormatException {
      return false;
    }
  }
}

const _format = 'openmeister36-probe-v1';

/// A transcript contains private tones. Only [replayProbe] returns data
/// suitable for a diagnostic summary. Never log this map or a parser error.
Map<String, Object> transcript({
  required bool synthetic,
  required String revision,
  required DateTime start,
  required List<Map<String, Object>> events,
}) => {
  'format': _format,
  'source': synthetic ? 'synthetic' : 'wired',
  'revision': revision,
  'startedUtc': start.toUtc().toIso8601String(),
  'events': events,
};

Map<String, Object> probeEvent(int us, String direction, List<int> bytes) => {
  'us': us,
  'direction': direction,
  'frame': base64Encode(bytes),
  'sha256': sha256.convert(bytes).toString(),
};

String _manifest(List<int> bytes) => '${sha256.convert(bytes)}  capture.json\n';

/// Write to a new private directory. An interrupted run has no valid manifest.
Directory saveProbe(Directory parent, Map<String, Object> capture) {
  final run = parent.createTempSync('gm36-');
  final bytes = utf8.encode(jsonEncode(capture));
  File.fromUri(run.uri.resolve('capture.json'))
      .writeAsBytesSync(bytes, flush: true);
  File.fromUri(run.uri.resolve('SHA256SUMS'))
      .writeAsStringSync(_manifest(bytes), flush: true);
  return run;
}

List<int> _read(Directory run, String name, int limit) {
  final file = File.fromUri(run.uri.resolve(name));
  if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
      FileSystemEntityType.file) {
    throw const ProbeError('Missing regular file');
  }
  final input = file.openSync();
  try {
    final bytes = input.readSync(limit + 1);
    if (bytes.length > limit) throw const ProbeError('Oversized capture');
    return bytes;
  } finally {
    input.closeSync();
  }
}

/// Verify the exact request sequence and the reports independently of the
/// recorder. No metadata from the input can select a file or a MIDI command.
Map<String, Object> replayProbe(Directory run) => _verify(run).summary;

/// Retain the exact validated bytes for rehearsal. Reopening a capture after
/// checking it could substitute unverified records or a different revision.
({Map<String, Object> summary, List<int> bank}) _verify(Directory run) {
  final bytes = _read(run, 'capture.json', 32768);
  if (ascii.decode(_read(run, 'SHA256SUMS', 128)) != _manifest(bytes)) {
    throw const ProbeError('Capture digest mismatch');
  }
  final capture = jsonDecode(utf8.decode(bytes));
  if (capture is! Map ||
      capture['format'] != _format ||
      !const {'wired', 'synthetic'}.contains(capture['source']) ||
      capture['revision'] is! String ||
      !RegExp(r'^[0-9a-f]{40}(-dirty)?$').hasMatch(capture['revision']) ||
      capture['startedUtc'] is! String ||
      DateTime.tryParse(capture['startedUtc'])?.toUtc().toIso8601String() !=
          capture['startedUtc']) {
    throw const ProbeError('Invalid probe metadata');
  }
  final events = capture['events'];
  if (events is! List || events.length != ProbeStep.values.length * 2) {
    throw const ProbeError('Incomplete or extra events');
  }
  var last = 0;
  var index = 0;
  List<int> read(String direction) {
    final item = events[index++];
    if (item is! Map ||
        item['direction'] != direction ||
        item['frame'] is! String) {
      throw const ProbeError('Unexpected event');
    }
    final timestamp = item['us'];
    if (timestamp is! int || timestamp < last || timestamp > 90000000) {
      throw const ProbeError('Invalid event time');
    }
    last = timestamp;
    final frame = base64Decode(item['frame']);
    if (frame.length > Gm36Sysex.maxLength ||
        item['frame'] != base64Encode(frame) ||
        item['sha256'] != sha256.convert(frame).toString()) {
      throw const ProbeError('Invalid frame or digest');
    }
    return frame;
  }

  final elapsed = <String, int>{};
  List<int>? bank;
  for (final step in ProbeStep.values) {
    final request = read('out');
    final sent = last;
    final reply = read('in');
    if (!Gm36Sysex.isReadRequest(request) ||
        base64Encode(request) != base64Encode(step.request) ||
        !step.accepts(reply)) {
      throw ProbeError('Unexpected ${step.name} exchange');
    }
    if (last - sent > probeDeadline.inMicroseconds) {
      throw ProbeError('${step.name} reply exceeded the time limit');
    }
    elapsed[step.name] = last - sent;
    if (step == ProbeStep.bank1) bank = reply;
    if (step == ProbeStep.bank2 && base64Encode(reply) != base64Encode(bank!)) {
      throw const ProbeError('Bank reports differ');
    }
  }
  return (
    summary: <String, Object>{
      'source': capture['source'],
      'model': 'GM36',
      'identicalBanks': true,
      'slots': 128,
      'roundTripUs': elapsed,
    },
    bank: bank!,
  );
}

Future<void> main(List<String> args) async {
  final rehearse = args.length == 2 && args.first == '--rehearse';
  if ((!rehearse && args.length != 1) || args.last.startsWith('-')) {
    final help = args.length == 1 && args.single == '--help';
    (help ? stdout : stderr).writeln(
      'Usage: dart tool/gm36_replay.dart [--rehearse] CAPTURE_DIRECTORY',
    );
    exitCode = help ? 0 : 64;
    return;
  }
  try {
    final probe = _verify(Directory(args.last));
    stdout.writeln(
      jsonEncode({
        ...probe.summary,
        if (rehearse) 'simulation': await rehearseBank(probe.bank),
      }),
    );
  } on ProbeError catch (error) {
    stderr.writeln(error.message);
    exitCode = 1;
  } catch (_) {
    stderr.writeln('Invalid, incomplete or inconsistent GM36 evidence.');
    exitCode = 1;
  }
}
