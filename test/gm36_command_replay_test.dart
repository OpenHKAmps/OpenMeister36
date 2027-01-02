@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;
import 'package:openmeister36/session/gm36_simulator.dart';

import '../tool/gm36_command_replay.dart' hide main;
import '../tool/gm36_replay.dart' hide main;

final _original = GmPreset.fromBytes(List.filled(32, 0)..[28] = 42);
final _bank = List.filled(128, _original);
final _before = Gm36Sysex.reportBank(_bank);

GmPreset _tone(Map<int, int> fields) =>
    GmPreset.fromValues({..._original.values, ...fields}, base: _original);

/// Rehash even broken traces so protocol mismatches exercise the verifier
/// independently of the manifest and event integrity checks.
class _Trace {
  _Trace() {
    read(_original);
  }
  final events = <Map<String, Object>>[];
  late final capture = transcript(
    synthetic: true,
    revision: 'a' * 40,
    start: DateTime.utc(2026),
    events: events,
  )..addAll({'format': commandFormat, 'profile': 'controls'});

  void event(String direction, List<int> bytes) {
    events.add(probeEvent(events.length * 100, direction, bytes));
  }

  void pair(List<int> request, List<int> response) {
    event('out', request);
    event('in', response);
  }

  void replace(int i, List<int> bytes) {
    events[i] = probeEvent(i * 100, events[i]['direction'] as String, bytes);
  }

  void read(GmPreset tone, {int muteBits = 0}) {
    pair(
      Gm36Sysex.requestEditBuffer(),
      Gm36Sysex.reportPreset(17, tone, editBuffer: true),
    );
    pair(
      Gm36Sysex.requestConfig(),
      Gm36Sysex.reportConfig([0, muteBits, 0, 1]),
    );
  }

  void transfer(List<int> slots, {GmPreset? replacement}) {
    final target = _bank.toList();
    for (final slot in slots) {
      target[slot] = replacement ?? _tone({56: slot + 1});
    }
    final after = Gm36Sysex.reportBank(target);
    capture['profile'] = slots.length == 1 ? 'store' : 'restore';
    capture['targetBank'] = base64Encode(after);
    for (var i = 0; i < 3; i++) {
      pair(Gm36Sysex.requestBank(), _before);
    }
    for (final slot in slots) {
      final request = Gm36Sysex.requestPreset(slot);
      pair(request, Gm36Sysex.reportPreset(slot, _original));
      pair(
        Gm36Sysex.writePreset(slot, target[slot]),
        Gm36Sysex.reportAck(true),
      );
      pair(request, Gm36Sysex.reportPreset(slot, target[slot]));
    }
    pair(Gm36Sysex.requestBank(), after);
  }

  // Reproduce one command through the in-memory GM36 fixture, retaining
  // its immediate feedback separately from the requested readbacks.
  void operation(String profile, List<int> bytes, {List<int>? identity}) {
    events.clear();
    capture['profile'] = profile;
    final amp = Gm36Simulator();
    void record(List<int> request) => pair(request, amp.exchange(request));
    if (identity != null) pair(Gm36Identity.request(), identity);
    record(Gm36Sysex.requestEditBuffer());
    record(Gm36Sysex.requestConfig());
    if (profile != 'pedal') record(Gm36Sysex.requestConfig());
    record(bytes);
    if (profile == 'recall') record(Gm36Sysex.requestEditBuffer());
    if (profile == 'recall' || profile == 'soak') {
      record(Gm36Sysex.requestEditBuffer());
    }
    if (profile != 'pedal') record(Gm36Sysex.requestConfig());
  }
}

void main() {
  late Directory root;
  late _Trace trace;
  setUp(() {
    root = Directory.systemTemp.createTempSync('gm36-replay-');
    trace = _Trace();
  });
  tearDown(() => root.deleteSync(recursive: true));
  Map<String, Object> replay() =>
      replayCommands(saveProbe(root, trace.capture));
  final rejected = throwsA(isA<ProbeError>());

  List<int> identity() => [
    240,
    126,
    0,
    6,
    2,
    0,
    32,
    68,
    16,
    0,
    5,
    0,
    ...'1.00'.codeUnits,
    247,
  ];

  test('Optional identity must match and never replaces panel readback', () {
    trace.events.clear();
    trace.pair(Gm36Identity.request(), identity());
    trace.read(_original);
    trace.event('out', Gm36Sysex.writeParameter(4, 193));
    trace.read(_tone({4: 193}));
    expect(replay()['matchedCommands'], 1);
    trace.replace(1, identity()..[10] = 9);
    expect(replay, rejected);
  });

  test('All native fields and Live CCs match exact panel and mute flags', () {
    final edits = <int, int>{};
    trace.event('out', [176, 31, 84]);
    for (final id in [1, 4, 12, 21, 22, 23, 24, 25, 27, 28, 29, 56, 57]) {
      edits[id] = id == 12 ? 255 : 129;
      trace.pair(
        Gm36Sysex.writeParameter(id, edits[id]!),
        Gm36Sysex.reportParameter(id, edits[id]!),
      );
    }
    for (final id in [52, 53, 54, 55, 63, 64]) {
      trace.event('out', [176, id, id == 53 ? 0 : 127]);
    }
    trace.read(
      _tone({...edits, 31: 84, 55: 127, 63: 127, 64: 127}),
      muteBits: 4,
    );
    expect(replay(), {
      'model': 'GM36',
      'declaredSource': 'synthetic',
      'profile': 'controls',
      'matchedCommands': 20,
      'offlineOnly': true,
    });
  });

  test('An exact parameter report cannot hide a one-bit panel difference', () {
    trace.pair(
      Gm36Sysex.writeParameter(12, 255),
      Gm36Sysex.reportParameter(12, 255),
    );
    trace.read(_tone({12: 254}));
    expect(replay, rejected);
  });

  test('Live CC bypass comes from settings, independent of the preset', () {
    trace.pair([176, 54, 0], [176, 54, 0]);
    trace.read(_original);
    expect(replay, rejected);
    trace.replace(9, Gm36Sysex.reportConfig([0, 8, 0, 1]));
    expect(replay()['matchedCommands'], 1);
    trace.replace(5, [176, 54, 127]);
    expect(replay, rejected);
  });

  test('Collateral panel, reserved and bypass changes are detected', () {
    trace.event('out', Gm36Sysex.writeParameter(56, 141));
    trace.read(_tone({56: 141, 29: 1}));
    expect(replay, rejected);
    trace.replace(
      6,
      Gm36Sysex.reportPreset(
        17,
        GmPreset.fromBytes(_tone({56: 141}).bytes.toList()..[28] = 0),
        editBuffer: true,
      ),
    );
    expect(replay, rejected);
    trace.replace(
      6,
      Gm36Sysex.reportPreset(17, _tone({56: 141}), editBuffer: true),
    );
    trace.replace(8, Gm36Sysex.reportConfig([0, 2, 0, 1]));
    expect(replay, rejected);
  });

  test('Channel memory can affect local Gain but cannot change global EQ', () {
    trace.event('out', [176, 31, 42]);
    trace.read(_tone({31: 42, 56: 201, 24: 1}));
    expect(replay()['matchedCommands'], 1);
    trace.replace(3, Gm36Sysex.reportConfig([0, 0, 4, 1]));
    trace.replace(8, Gm36Sysex.reportConfig([0, 0, 4, 1]));
    expect(replay, rejected);
  });

  test('CC9 echo needs explicit matching mute readback, no bypass changes', () {
    trace.operation('mute', [176, 9, 127]);
    expect(replay()['matchedCommands'], 1);
    trace.replace(9, Gm36Sysex.reportConfig([16, 3, 0, 1]));
    expect(replay, rejected);
    trace.events.removeRange(8, 10);
    expect(replay, rejected);
  });

  test('Mute rejects a changed preflight and a wrong receiver', () {
    trace.operation('mute', [176, 9, 127]);
    final changed = Gm36Sysex.reportConfig([1, 0, 0, 1]);
    trace.replace(5, changed);
    expect(replay, rejected);
    trace.replace(3, changed);
    trace.replace(9, Gm36Sysex.reportConfig([1, 1, 0, 1]));
    expect(replay, rejected);
  });

  test('Only one additional identical faceplate mute check is allowed', () {
    trace.operation('mute', [176, 9, 127]);
    void addRefresh() {
      final pair = trace.events.sublist(4, 6);
      trace.events.insertAll(6, pair.map((event) => {...event}));
      // Keep timestamps in order so a rejected trace fails on its content.
      for (final (i, event) in trace.events.indexed) {
        event['us'] = i * 100;
      }
    }

    addRefresh();
    expect(replay()['matchedCommands'], 1);
    trace.replace(7, Gm36Sysex.reportConfig([16, 1, 0, 1]));
    expect(replay, rejected);
    trace.replace(7, Gm36Sysex.reportConfig([16, 0, 0, 1]));
    addRefresh();
    expect(replay, rejected);
  });

  test('CC7 and CC20 are observations even with exact loopback', () {
    for (final cc in [7, 20]) {
      trace.operation('pedal', [176, cc, 83]);
      final result = replay();
      expect(result['positionReadback'], isFalse);
      expect(result['echoObserved'], isTrue);
      expect(result.containsKey('matchedCommands'), isFalse);
      trace.events.removeLast();
      expect(replay()['echoObserved'], isFalse);
      trace.event('in', Gm36Sysex.reportParameter(56, 83));
      expect(replay, rejected);
    }
  });

  final base = Gm36Sysex.decode(Gm36Sysex.reportConfig([16, 0, 0, 1])).config;
  test('Routing and global EQ each need one matching settings change', () {
    for (final command in [
      Gm36Sysex.writeConfig(base, midiChannel: 5, omni: false),
      Gm36Sysex.writeConfig(base, globalEq: true),
    ]) {
      trace.operation('settings', command);
      expect(replay()['matchedCommands'], 1);
      trace.replace(9, Gm36Sysex.reportConfig(base.bytes));
      expect(replay, rejected);
    }
    trace.operation(
      'settings',
      Gm36Sysex.writeConfig(base, midiChannel: 3, globalEq: true),
    );
    expect(replay, rejected);
  });

  test('Global soak requires eligible firmware and speaker indication', () {
    final command = Gm36Sysex.writeConfig(base, globalSoak: true);
    trace.operation('settings', command);
    expect(replay, rejected);
    trace.operation('settings', command, identity: identity());
    expect(replay()['matchedCommands'], 1);
    trace.replace(1, identity()..[10] = 6);
    expect(replay, rejected);
    trace.replace(1, identity());
    for (final index in [5, 7, 9, 11]) {
      trace.replace(
        index,
        Gm36Sysex.reportConfig([16, 0, index < 9 ? 0 : 32, 0]),
      );
    }
    expect(replay, rejected);
  });

  test('Recall requires two identical requested panels for this program', () {
    trace.operation('recall', [192, 71]);
    expect(replay()['matchedCommands'], 1);
    trace.replace(11, Gm36Sysex.reportPreset(71, _original, editBuffer: true));
    expect(replay, rejected);
    trace.events.removeRange(10, 12);
    expect(replay, rejected);
    trace.operation('recall', [192, 71]);
    for (final i in [9, 11]) {
      trace.replace(i, Gm36Sysex.reportPreset(70, _original, editBuffer: true));
    }
    expect(replay, rejected);
  });

  test(
    'Without a speaker indication only the silent output step qualifies',
    () {
      for (final (profile, message) in [
        ('recall', [192, 15]),
        ('soak', [176, 30, 31]),
        ('soak', [176, 30, 0]),
      ]) {
        trace.operation(profile, message);
        for (final i in [3, 5, trace.events.length - 1]) {
          trace.replace(i, Gm36Sysex.reportConfig([16, 0, 0, 0]));
        }
        if (message.last == 0) {
          expect(replay()['matchedCommands'], 1);
        } else {
          expect(replay, rejected);
        }
      }
    },
  );

  test('CC30 needs its exact step, address and unchanged controls', () {
    for (final step in [0, 31, 62, 93, 124]) {
      trace.operation('soak', [176, 30, step]);
      expect(replay()['matchedCommands'], 1);
    }
    trace.replace(
      9,
      Gm36Sysex.reportPreset(0, _tone({30: 124, 56: 7}), editBuffer: true),
    );
    expect(replay, rejected);
    trace.operation('soak', [176, 30, 62]);
    final before = Gm36Sysex.decode(
      base64Decode(trace.events[9]['frame'] as String),
    );
    trace.replace(
      9,
      Gm36Sysex.reportPreset(1, before.preset, editBuffer: true),
    );
    expect(replay, rejected);
    trace.replace(
      9,
      Gm36Sysex.reportPreset(0, _tone({30: 31}), editBuffer: true),
    );
    expect(replay, rejected);
  });

  for (final invalid in [
    [177, 54, 127],
    [176, 30, 31],
    [192, 17],
    Gm36Sysex.writeParameter(26, 1),
    Gm36Sysex.reportParameter(4, 1),
    Gm36Sysex.writeParameter(1, 1)..[13] ^= 1,
  ].indexed) {
    test('Unsupported, misdirected or malformed edit ${invalid.$1}', () {
      trace.event('out', invalid.$2);
      trace.read(_original);
      expect(replay, rejected);
    });
  }

  test('Store and complete restore match an independent reviewed target', () {
    trace.transfer([127]);
    expect(replay()['matchedCommands'], 1);
    trace = _Trace()..transfer(List.generate(128, (i) => i));
    expect(replay()['matchedCommands'], 128);
    trace.capture['profile'] = 'store';
    expect(replay, rejected);
  });

  test(
    'Stored power must match the reviewed target and keep reserved bits',
    () {
      trace.transfer([0], replacement: _tone({30: 31}));
      expect(replay()['matchedCommands'], 1);
      trace.capture['targetBank'] = base64Encode(
        Gm36Sysex.reportBank(_bank.toList()..first = _tone({30: 62})),
      );
      expect(replay, rejected);
      trace = _Trace()..transfer([0, 127], replacement: _tone({30: 124}));
      expect(replay()['matchedCommands'], 2);
      trace = _Trace()
        ..transfer(
          [0],
          replacement: GmPreset.fromBytes(
            _tone({30: 31}).bytes.toList()..[28] = 43,
          ),
        );
      expect(replay, rejected);
    },
  );

  final otherBank = Gm36Sysex.reportBank(_bank.toList()..[0] = _tone({56: 99}));
  for (final (name, index, bytes) in [
    ('backup disagreement', 7, otherBank),
    ('preflight changed', 9, otherBank),
    ('wrong slot address', 11, Gm36Sysex.reportPreset(1, _original)),
    ('unreviewed write', 12, Gm36Sysex.writePreset(0, _tone({56: 18}))),
    ('negative ACK', 13, Gm36Sysex.reportAck(false)),
    ('stale slot reply', 15, Gm36Sysex.reportPreset(0, _original)),
    ('final bank changed', 17, otherBank),
  ]) {
    test('Store rejects $name', () {
      trace.transfer([0]);
      trace.replace(index, bytes);
      expect(replay, rejected);
    });
  }

  test('No gaps, unsolicited extras or late replies', () {
    trace.transfer([0, 1]);
    trace.events.removeRange(16, 22);
    expect(replay, rejected);
    trace = _Trace()..transfer([0]);
    trace.event('in', Gm36Sysex.reportAck(true));
    expect(replay, rejected);
    trace.events.removeLast();
    trace.events.last['us'] = 9000000;
    expect(replay, rejected);
    trace.events.removeLast();
    expect(replay, rejected);
  });

  test('Reject wrong format, unverifiable provenance and stale digests', () {
    trace.transfer([0]);
    final dir = saveProbe(root, trace.capture);
    File.fromUri(dir.uri.resolve('capture.json')).writeAsStringSync('private');
    expect(() => replayCommands(dir), rejected);
    trace.capture['source'] = 'verified';
    expect(replay, rejected);
    trace.capture['source'] = 'wired';
    expect(replay()['declaredSource'], 'wired');
    trace.capture['format'] = 'openmeister36-probe-v1';
    expect(replay, rejected);
    trace.capture['format'] = commandFormat;
    trace.events.first['sha256'] = '0' * 64;
    expect(replay, rejected);
  });
}
