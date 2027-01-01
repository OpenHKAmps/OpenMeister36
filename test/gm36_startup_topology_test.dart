@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/session/gm36_simulator.dart';
import 'package:openmeister36/session/gm36_workstation.dart';
import 'package:openmeister36/storage/gm36_catalog.dart';

import 'support/fake_midi_driver.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Gm36Catalog catalog;
  late FakeMidiDriver driver;
  late Gm36Workstation studio;
  late Gm36Simulator peer;
  final inquiry = Gm36Identity.request();
  const settle = Duration(milliseconds: 250);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('gm36-topology-');
    catalog = Gm36Catalog(root: root);
    await catalog.open();
    driver = FakeMidiDriver()..wired = true;
    peer = Gm36Simulator();
  });
  tearDown(() async {
    await driver.sources.close();
    await driver.setup.close();
    catalog.dispose();
    await root.delete(recursive: true);
  });

  List<List<int>> sent() => [for (final write in driver.writes) write.bytes];
  Future<void> connect(
    WidgetTester tester, {
    Completer<void>? gate,
    bool repeat = false,
  }) async {
    studio = Gm36Workstation(catalog, driver: driver, root: root);
    driver.onWrite = (bytes) async {
      // Web MIDI can notify the already-opened port during the first
      // identity handoff. This request never reached the panel stage.
      if (Gm36Identity.isRequest(bytes) &&
          (driver.writes.length == 1 || repeat)) {
        driver.setup.add(null);
        if (gate != null) await gate.future;
        return;
      }
      driver.sources.add((id: 'A', bytes: peer.exchange(bytes)));
    };
    await studio.midi.refresh();
    await studio.midi.connect('A', 'A');
    await tester.pump();
  }

  for (final slow in [false, true]) {
    testWidgets(
      'one Connect survives setup during identity, slow driver=$slow',
      (tester) async {
        final gate = slow ? Completer<void>() : null;
        await connect(tester, gate: gate);
        try {
          expect(sent(), [inquiry]);
          expect(studio.midi.allowsLive, isFalse);
          driver.setup.add(null);
          await tester.pump(const Duration(milliseconds: 249));
          expect(sent(), [inquiry]);
          await tester.pump(const Duration(milliseconds: 1));
          gate?.complete();
          await tester.pump();
          expect(sent(), [
            inquiry,
            inquiry,
            Gm36Sysex.requestEditBuffer(),
            Gm36Sysex.requestConfig(),
          ]);
          expect(studio.midi.verifiedModel, isTrue);
          expect(studio.amp.panelCurrent, isTrue);
          expect(studio.amp.error, isNull);
          expect(studio.amp.live, isFalse);
        } finally {
          studio.dispose();
        }
      },
    );
  }

  testWidgets('a replacement endpoint cannot inherit the pending startup', (
    tester,
  ) async {
    await connect(tester);
    try {
      driver.names['A'] = 'Replacement';
      await tester.pump(settle);
      expect(sent(), [inquiry]);
      expect(studio.midi.verifiedModel, isFalse);
      expect(studio.midi.connected, isFalse);
    } finally {
      studio.dispose();
    }
  });

  testWidgets('another interruption cannot start an unbounded retry loop', (
    tester,
  ) async {
    await connect(tester, repeat: true);
    try {
      await tester.pump(settle);
      await tester.pump(settle);
      await tester.pump(const Duration(seconds: 2));
      expect(sent(), [inquiry, inquiry]);
      expect(studio.midi.verifiedModel, isFalse);
      expect(studio.midi.allowsStore, isFalse);
    } finally {
      studio.dispose();
    }
  });
}
