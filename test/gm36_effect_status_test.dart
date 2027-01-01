import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/session/gm36_session.dart';
import 'package:openmeister36/session/gm36_simulator.dart';

/// Synthetic GM36 replies only. The query callback records every handoff,
/// so a CC, write or unnecessary second read also fails the assertions.
void main() {
  late Gm36Session amp;
  late List<List<int>> requests;
  late bool permitted;
  late bool hold;
  late int mask;
  final query = Gm36Sysex.requestConfig();

  void reply() => amp.receive(Gm36Sysex.reportConfig([16, mask, 0, 1]));
  void level(int id, int value) =>
      amp.receive(Gm36Sysex.reportParameter(id, value));
  void bypass(int id) => amp.receive([0xb0, id, 0]);

  setUp(() async {
    final peer = Gm36Simulator();
    permitted = true;
    hold = false;
    mask = 0;
    requests = [];
    amp = Gm36Session(canReadEffectStatus: () => permitted);
    amp.connect((bytes) async {
      requests.add(bytes);
      if (Gm36Sysex.decode(bytes).command == 0x10) {
        if (!hold) reply();
      } else {
        amp.receive(peer.exchange(bytes));
      }
    });
    await amp.refresh();
    requests.clear();
  });
  tearDown(() => amp.dispose());

  testWidgets('a prior setup bypass requires new evidence before relighting', (
    tester,
  ) async {
    mask = 8;
    reply();
    level(29, 101);
    expect(amp.values[54], 0);
    mask = 0;
    await tester.pump(const Duration(milliseconds: 250));
    expect(requests, [query]);
    expect(amp.values[54], 127);
    expect(amp.rawValues[29], 101);
  });

  testWidgets('three native sweeps share a read and honor the GM36 mask', (
    tester,
  ) async {
    mask = 4;
    for (final (knob, toggle) in [(1, 52), (28, 53), (29, 54)]) {
      bypass(toggle);
      level(knob, 1);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 149));
    expect(requests, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    expect(requests, [query]);
    expect(amp.values[52], 127);
    expect(amp.values[53], 0);
    expect(amp.values[54], 127);
    expect(amp.rawValues[28], 1);
  });

  testWidgets('newer switches supersede only their own queued or sent read', (
    tester,
  ) async {
    hold = true;
    for (final (knob, toggle) in [(1, 52), (28, 53), (29, 54)]) {
      bypass(toggle);
      level(knob, 90);
    }
    bypass(52);
    await tester.pump(const Duration(milliseconds: 250));
    expect(requests, [query]);
    amp.receive(Gm36Sysex.reportParameter(54, 0));
    reply();
    await tester.pump();
    expect(amp.values[52], 0);
    expect(amp.values[53], 127);
    expect(amp.values[54], 0);
    expect(requests, [query]);
  });

  for (final poll in [true, false]) {
    testWidgets('sweep waits for a previous read, ordinary poll=$poll', (
      tester,
    ) async {
      hold = true;
      bypass(52);
      amp.receive([0xb0, 28, 20]);
      bypass(53);
      if (poll) {
        unawaited(amp.requestConfig());
      } else {
        level(1, 30);
        level(28, 40);
        await tester.pump(const Duration(milliseconds: 250));
      }
      level(1, 50);
      await tester.pump(const Duration(milliseconds: 300));
      expect(requests, [query]);
      reply();
      expect(amp.values[52], 0);
      expect(amp.values[53], 127);
      hold = false;
      await tester.pump();
      expect(requests, [query, query]);
      expect(amp.values[52], 127);
    });
  }

  testWidgets('ordinary CCs and a cancelled sweep do not request settings', (
    tester,
  ) async {
    bypass(52);
    amp.receive([0xb0, 1, 71]);
    bypass(53);
    level(28, 10);
    bypass(53);
    await tester.pump(const Duration(milliseconds: 300));
    expect(requests, isEmpty);
    expect(amp.values[52], 0);
    expect(amp.values[53], 0);
  });

  for (final interruption in ['draft', 'route', 'program', 'hold']) {
    testWidgets('pending sweep retired by $interruption', (tester) async {
      bypass(54);
      level(29, 80);
      switch (interruption) {
        case 'draft':
          amp.edit(56, 70);
        case 'route':
          amp.disconnect();
          amp.connect((bytes) async => requests.add(bytes));
        case 'program':
          amp.receive([0xc0, 3]);
        case 'hold':
          permitted = false;
      }
      await tester.pump(const Duration(milliseconds: 300));
      expect(requests, isEmpty);
    });
  }

  testWidgets('a pending Live handoff blocks feedback reads', (tester) async {
    final gate = Completer<void>();
    final live = <List<int>>[];
    amp.enableLive((bytes) {
      live.add(bytes);
      return gate.future;
    });
    amp.edit(56, 70);
    bypass(54);
    level(29, 80);
    await tester.pump(const Duration(milliseconds: 300));
    gate.complete();
    await tester.pump();
    expect(live, [
      [0xb0, 56, 70],
    ]);
    expect(requests, isEmpty);
  });
}
