// Optional headless Flutter host. Run explicitly via gm36_probe.sh.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:openmeister36/midi/driver.dart';
import 'package:openmeister36/midi/wmi.dart' show WmiDecoder;
import 'package:openmeister36/protocol/gm36.dart';

import 'gm36_replay.dart' hide main;

bool _duplex(MidiPort port) =>
    port.wired && !port.wireless && port.canReceive && port.canSend;

/// Only a unique, explicitly selected, single-input/single-output route.
/// No app session, reconnect, heartbeat, controller or write path is involved.
Future<Map<String, Object>> recordProbe(
  MidiDriver driver, {
  required String id,
  required String name,
  required String revision,
  Duration timeout = probeDeadline,
}) async {
  if (id.trim().isEmpty || name.trim().isEmpty) {
    throw const FormatException('Select an exact interface');
  }
  Future<void> verifyPort() async {
    final ports = await driver.discover();
    final port = ports.where((port) => port.id == id).singleOrNull;
    if (port == null || port.name != name || !_duplex(port)) {
      throw StateError('Selected wired interface unavailable');
    }
  }

  await verifyPort();
  final start = DateTime.now().toUtc();
  final watch = Stopwatch()..start();
  final events = <Map<String, Object>>[];
  final decoder = WmiDecoder();
  var invalid = false;
  ProbeStep? expected;
  Completer<void>? waiting;
  void abort() {
    invalid = true;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
  }

  void receive(MidiInput packet) {
    if (packet.id != id || invalid) return;
    for (final frame in decoder.add(packet.bytes)) {
      final step = expected;
      if (step == null || !step.accepts(frame)) return abort();
      events.add(probeEvent(watch.elapsedMicroseconds, 'in', frame));
      expected = null;
      waiting!.complete();
    }
  }

  StreamSubscription<MidiInput>? input;
  StreamSubscription<void>? changes;
  try {
    await driver.open(id);
    changes = driver.changes.listen((_) => abort(), onError: (_) => abort());
    input = driver.input.listen(
      receive,
      onError: (_) => abort(),
      onDone: abort,
    );
    for (final step in ProbeStep.values) {
      await verifyPort();
      final request = step.request;
      if (invalid || !Gm36Sysex.isReadRequest(request)) {
        throw StateError('Route changed or invalid read');
      }
      final ready = waiting = Completer<void>();
      expected = step;
      events.add(probeEvent(watch.elapsedMicroseconds, 'out', request));
      await Future.wait([
        driver.write(id, request),
        ready.future,
      ], eagerError: true).timeout(timeout);
      if (invalid || expected != null) {
        throw StateError('Unexpected MIDI input');
      }
    }
    return transcript(
      synthetic: driver is! PluginDriver,
      revision: revision,
      start: start,
      events: events,
    );
  } finally {
    driver.close(id);
    await input?.cancel();
    await changes?.cancel();
  }
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (args.length == 1 && args.single == '--list') {
      final ports = await PluginDriver().discover();
      stdout.writeln(
        jsonEncode([
          for (final port in ports.where(_duplex))
            {'id': port.id, 'name': port.name},
        ]),
      );
    } else if (args.length == 3 && args.first == '--read') {
      final root = Directory(Platform.environment['GM36_PROBE_ROOT']!);
      final revision = Platform.environment['GM36_PROBE_REVISION']!;
      root.createSync(recursive: true);
      final data = await recordProbe(
        PluginDriver(),
        id: args[1],
        name: args[2],
        revision: revision,
      );
      final run = saveProbe(root, data);
      stdout.writeln('Private capture in ${run.path}');
      stdout.writeln(jsonEncode(replayProbe(run)));
    } else {
      exitCode = 64;
    }
  } on ProbeError catch (error) {
    stderr.writeln(error.message);
    exitCode = 1;
  } on TimeoutException {
    stderr.writeln('The GM36 did not complete a read within the time limit.');
    exitCode = 1;
  } catch (_) {
    stderr.writeln(
      'GM36 check failed. Check the selection and any saved evidence.',
    );
    exitCode = 1;
  }
  await stdout.flush();
  await stderr.flush();
  exit(exitCode);
}
