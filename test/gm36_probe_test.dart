import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/midi/driver.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;

import '../tool/gm36_probe.dart' show recordProbe;
import '../tool/gm36_replay.dart' hide main;

const _port = MidiPort(
  'test-id',
  'Test interface',
  canReceive: true,
  canSend: true,
  wired: true,
);
const _revision = '0000000000000000000000000000000000000000';
final _bank = List.generate(
  128,
  (slot) => GmPreset.fromBytes(List.filled(32, 0)..[1] = slot),
);
final _panel = Gm36Sysex.reportPreset(9, _bank[0], editBuffer: true);
final _settings = Gm36Sysex.reportConfig([0, 0, 0, 0]);
final _dump = Gm36Sysex.reportBank(_bank);

/// Generated in memory. No physical capture, plugin or port is needed.
class _Driver implements MidiDriver {
  final packets = StreamController<MidiInput>.broadcast(sync: true);
  final topology = StreamController<void>.broadcast(sync: true);
  List<MidiPort> ports = [_port];
  final requests = <List<int>>[];
  final replies = <List<int>>[_panel, _settings, _dump, _dump];
  int opens = 0, closes = 0;
  bool unplug = false;
  bool silent = false;

  _Driver() {
    addTearDown(packets.close);
    addTearDown(topology.close);
  }

  @override
  Stream<void> get changes => topology.stream;
  @override
  Stream<MidiInput> get input => packets.stream;
  @override
  Future<List<MidiPort>> discover() async => ports;
  @override
  Future<void> open(String id) async {
    expect(id, _port.id);
    opens++;
  }

  @override
  void close(String id) {
    expect(id, _port.id);
    closes++;
  }

  @override
  Future<void> write(String id, List<int> message) async {
    expect(id, _port.id);
    expect(Gm36Sysex.isReadRequest(message), isTrue);
    final bytes = replies[requests.length];
    requests.add(message);
    packets.add((id: 'unselected', bytes: message));
    if (silent) return;
    packets.add((id: id, bytes: bytes.sublist(0, 5)));
    if (unplug) topology.add(null);
    packets.add((id: id, bytes: [0xf8, ...bytes.skip(5)]));
  }

  Future<Map<String, Object>> run() => recordProbe(
    this,
    id: _port.id,
    name: _port.name,
    revision: _revision,
    timeout: const Duration(milliseconds: 100),
  );
}

void main() {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('gm36-synthetic-');
    addTearDown(() => root.deleteSync(recursive: true));
  });

  test(
    'exactly four fixed reads, fragmented replies and redacted offline CLI',
    () async {
      final driver = _Driver();
      final run = saveProbe(root, await driver.run());
      expect((driver.opens, driver.closes), (1, 1));
      expect(driver.requests, [
        Gm36Sysex.requestEditBuffer(),
        Gm36Sysex.requestConfig(),
        Gm36Sysex.requestBank(),
        Gm36Sysex.requestBank(),
      ]);
      final report = replayProbe(run);
      expect(report, {
        'source': 'synthetic',
        'model': 'GM36',
        'identicalBanks': true,
        'slots': 128,
        'roundTripUs': {
          for (final step in ProbeStep.values) step.name: isNonNegative,
        },
      });
      final result = await Process.run('dart', [
        'tool/gm36_replay.dart',
        run.path,
      ]);
      expect(result.exitCode, 0);
      expect(jsonDecode(result.stdout), report);
      expect(result.stderr, isEmpty);
      File.fromUri(run.uri.resolve('capture.json'))
          .writeAsStringSync(' ', mode: FileMode.append);
      expect(() => replayProbe(run), throwsFormatException);
    },
  );

  test(
    'offline rehearsal restores every slot and reconciles a lost ACK',
    () async {
      final driver = _Driver();
      final rich = Gm36Sysex.reportBank([
        for (final (index, preset) in _bank.indexed)
          GmPreset.fromBytes(
            preset.bytes.toList()
              ..[0] = 1
              ..[26] = index
              ..[30] = 126
              ..[31] = (index % 5) << 4,
          ),
      ]);
      driver.replies.setAll(2, [rich, rich]);
      final run = saveProbe(root, await driver.run());
      final file = File.fromUri(run.uri.resolve('capture.json'));
      final original = file.readAsBytesSync();
      Future<ProcessResult> cli() => Process.run('dart', [
        'tool/gm36_replay.dart',
        '--rehearse',
        run.path,
      ]);
      final result = await cli();
      expect(result.stderr, isEmpty);
      expect(result.exitCode, 0);
      expect(jsonDecode(result.stdout), {
        ...replayProbe(run),
        'simulation': {
          'verifiedSlots': 128,
          'interruptedAtSlot': 64,
          'verifiedBeforeLoss': 63,
          'appliedAfterRead': 64,
          'unchangedAfterRead': 64,
          'conflicts': 0,
        },
      });
      expect(run.listSync(), hasLength(2));
      expect(file.readAsBytesSync(), original);
      file.writeAsStringSync(' ', mode: FileMode.append);
      final invalid = await cli();
      expect(invalid.exitCode, 1);
      expect(invalid.stdout, isEmpty);
      expect(invalid.stderr, isNot(contains(run.path)));
    },
  );

  test('missing, ambiguous or changed port fails before opening', () async {
    for (final ports in <List<MidiPort>>[
      [],
      [_port, _port],
      [
        const MidiPort(
          'test-id',
          'Other',
          canReceive: true,
          canSend: true,
          wired: true,
        ),
      ],
      [
        const MidiPort(
          'test-id',
          'Test interface',
          canReceive: true,
          canSend: false,
          wired: true,
        ),
      ],
      [
        const MidiPort(
          'test-id',
          'Test interface',
          canReceive: true,
          canSend: true,
          wireless: true,
        ),
      ],
    ]) {
      final driver = _Driver()..ports = ports;
      await expectLater(driver.run(), throwsStateError);
      expect(driver.opens, 0);
      expect(driver.requests, isEmpty);
    }
  });

  test('unexpected report, host echo, corruption or route change stops all further reads', () async {
    final foreign = _panel.toList();
    // Deliberately unknown endpoint. Keep XOR valid to test model filtering.
    foreign[7] ^= 0x40;
    foreign[foreign.length - 2] ^= 0x40;
    for (final first in [
      foreign,
      Gm36Sysex.writeEditBuffer(_bank.first),
      Gm36Sysex.reportPreset(0, _bank.first),
      Gm36Sysex.requestEditBuffer(),
      _panel.toList()..[14] ^= 1,
      [..._panel, ..._panel],
    ]) {
      final driver = _Driver()..replies.first = first;
      await expectLater(driver.run(), throwsStateError);
      expect(driver.requests, hasLength(1));
      expect(driver.closes, 1);
    }
    final lost = _Driver()..unplug = true;
    await expectLater(lost.run(), throwsStateError);
    expect(lost.requests, hasLength(1));
    final silent = _Driver()..silent = true;
    await expectLater(silent.run(), throwsA(isA<TimeoutException>()));
    expect(silent.requests, hasLength(1));
    expect(silent.closes, 1);
  });

  test('recomputed manifest cannot hide direction, timing, command or frame errors', () async {
    final original = await _Driver().run();
    final rows = original['events']! as List<Map<String, Object>>;
    final valid = [
      for (final (i, row) in rows.indexed) {...row, 'us': i * 100},
    ];
    void reject(List<Map<String, Object>> events) {
      final run = saveProbe(root, {...original, 'events': events});
      expect(() => replayProbe(run), throwsFormatException);
    }

    reject(valid.sublist(0, 6));
    reject([...valid, valid.last]);
    reject([...valid]..[5] = {...valid[5], 'direction': 'out'});
    reject([...valid]..[4] = {...valid[4], 'us': 299});
    reject([...valid]..[7] = {...valid[7], 'us': 8000601});
    reject([...valid]..[1] = {...valid[1], 'sha256': ''});
    reject(
      [...valid]
        ..[1] = probeEvent(100, 'in', Gm36Sysex.writeEditBuffer(_bank.first)),
    );
    reject([...valid]..[0] = probeEvent(0, 'out', Gm36Sysex.requestPreset(0)));
    reject(
      [...valid]
        ..[2] = probeEvent(200, 'out', Gm36Sysex.writeEditBuffer(_bank.first)),
    );
    reject([...valid]..[5] = probeEvent(500, 'in', _dump.toList()..[50] ^= 1));
  });

  test(
    'a reserved byte difference in the final slot fails the comparison',
    () async {
      final changed = [..._bank];
      changed.last = GmPreset.fromBytes(changed.last.bytes.toList()..[29] = 1);
      final driver = _Driver()..replies.last = Gm36Sysex.reportBank(changed);
      final run = saveProbe(root, await driver.run());
      expect(() => replayProbe(run), throwsFormatException);
    },
  );
}
