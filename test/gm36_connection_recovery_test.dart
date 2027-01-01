@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openmeister36/main.dart';
import 'package:openmeister36/midi/transport.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/session/gm36_session.dart';
import 'package:openmeister36/session/gm36_simulator.dart';
import 'package:openmeister36/session/gm36_workstation.dart';
import 'package:openmeister36/storage/gm36_catalog.dart';

import 'support/fake_midi_driver.dart';

/// A virtual DIN cable can go silent without the USB interface disappearing.
/// Use the production transport, including the optional firmware exchange.
class _Cable extends FakeMidiDriver {
  final model = Gm36Simulator();
  bool silent = false;
  String version = '1.00';

  _Cable() {
    onWrite = (request) {
      if (silent) return;
      if (Gm36Identity.isRequest(request)) {
        receive([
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
          ...version.codeUnits,
          247,
        ]);
        return;
      }
      receive(model.exchange(request));
    };
  }

  void receive(List<int> bytes) => sources.add((id: 'A', bytes: bytes));
  List<List<int>> get sent => [for (final e in writes) e.bytes];
  List<List<int>> get commands => sent
      .where(
        (message) =>
            !Gm36Sysex.isReadRequest(message) &&
            !Gm36Identity.isRequest(message),
      )
      .toList();

  @override
  Future<List<MidiPort>> discover() async => [
    MidiPort(
      'A',
      'Synthetic GM36',
      canReceive: true,
      canSend: true,
      wired: true,
      connected: opened.contains('A'),
    ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Gm36Catalog catalog;
  late Gm36Workstation studio;
  late _Cable cable;
  const tick = Duration(seconds: 5);
  const timeout = Duration(seconds: 2);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('om36-recovery-');
    catalog = Gm36Catalog(root: root);
    await catalog.open();
    cable = _Cable();
  });

  tearDown(() async {
    await cable.sources.close();
    await cable.setup.close();
    catalog.dispose();
    await root.delete(recursive: true);
  });

  Future<void> connect(WidgetTester tester, {bool ui = false}) async {
    studio = Gm36Workstation(catalog, driver: cable, root: root);
    if (ui) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 810);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(OpenMeister36(open: () async => studio));
      await tester.pumpAndSettle();
    }
    expect(cable.sent, isEmpty);
    await studio.midi.refresh();
    await studio.midi.connect('A', 'A');
    await tester.pump();
    expect(cable.sent, [
      Gm36Identity.request(),
      Gm36Sysex.requestEditBuffer(),
      Gm36Sysex.requestConfig(),
    ]);
    expect(studio.midi.verifiedModel, isTrue);
    expect(studio.midi.verifiedIdentity?.firmware, cable.version);
    expect(studio.amp.live, isFalse);
    expect(studio.hardware, isTrue);
  }

  testWidgets('Live uses native GM36 bytes and reverts an adjacent step', (
    tester,
  ) async {
    await connect(tester);
    try {
      studio.enableLive();
      final initial = studio.raw;
      expect(studio.amp.canEditNativeLevels, isTrue);
      final adjacent = initial[56]! ^ 1;
      studio.editNative(56, adjacent);
      await tester.pump();
      expect(studio.raw[56], adjacent);
      expect(cable.commands, [Gm36Sysex.writeParameter(56, adjacent)]);
      await studio.revertTone(studio.toneRevert!);
      expect(studio.raw[56], initial[56]);
      expect(cable.commands.last, Gm36Sysex.writeParameter(56, initial[56]!));
      studio.editNative(4, 103);
      studio.edit(26, 63);
      studio.edit(12, 96);
      await tester.pump();
      expect(studio.raw[4], 103);
      expect(studio.raw[12], 223);
      expect(cable.commands.last, Gm36Sysex.writeParameter(12, 223));
      expect(cable.commands, hasLength(5));
    } finally {
      studio.dispose();
    }
  });

  testWidgets('A synchronous program event cancels a linked bypass edit', (
    tester,
  ) async {
    await connect(tester);
    try {
      studio.enableLive();
      studio.editNative(56, 13);
      await tester.pump();
      expect(studio.toneRevert, isNotNull);
      cable.writes.clear();
      cable.onWrite = (_) => cable.receive([0xc0, 10]);
      studio.editNative(28, 1);
      await tester.pump();
      expect(studio.amp.live, isFalse);
      expect(studio.amp.hasLocalDraft, isFalse);
      expect(studio.toneRevert, isNull);
      expect(cable.commands, [Gm36Sysex.writeParameter(28, 1)]);
    } finally {
      studio.dispose();
    }
  });

  testWidgets(
    'Audition uses a single packed modulation byte and skips output',
    (tester) async {
      await connect(tester);
      try {
        final initialPower = studio.raw[30];
        final target = {
          ...studio.app.rawValues,
          30: 124,
          4: 71,
          29: 133,
          12: 123,
        };
        studio.app.loadRaw(target);
        studio.app.edit(54, 0);
        studio.enableLive();
        await studio.amp.audition(studio.app.values, raw: target);
        await tester.pump();
        final fields = [
          for (final message in cable.commands)
            if (message.first == 0xf0) Gm36Sysex.decode(message),
        ];
        expect(fields.map((f) => f.command), everyElement(4));
        expect(
          fields.map((f) => f.parameterId),
          unorderedEquals([1, 4, 12, 21, 22, 23, 24, 25, 27, 28, 29, 56, 57]),
        );
        for (final frame in fields) {
          expect(frame.value, target[frame.parameterId]);
        }
        expect(
          cable.commands.where((msg) => msg.first != 0xf0).map((msg) => msg[1]),
          orderedEquals([31, 64, 52, 53, 54, 55, 63]),
        );
        expect(studio.raw[30], initialPower);
        expect(studio.raw[29], 133);
        expect(studio.raw[4], 71);
      } finally {
        studio.dispose();
      }
    },
  );

  testWidgets(
    'DIN loss stops Live. Three silent attempts stop until a manual retry',
    (tester) async {
      await connect(tester);
      try {
        studio.enableLive();
        cable.silent = true;
        await tester.pump(tick);
        await tester.pump(timeout);
        expect(studio.amp.live, isFalse);
        expect(studio.midi.verifiedModel, isFalse);
        expect(studio.midi.verifiedIdentity, isNull);
        for (var i = 1; i <= 3; i++) {
          final progress = studio.midi.retryProgress.value!;
          expect(progress.attempt, i);
          expect(progress.secondsRemaining, 5);
          await tester.pump(tick);
          await tester.pump(timeout);
        }
        expect(studio.midi.retryProgress.value?.exhausted, isTrue);
        final count = cable.sent.length;
        await tester.pump(const Duration(seconds: 30));
        expect(cable.sent, hasLength(count));
        cable.silent = false;
        await studio.retryConnection();
        await tester.pump();
        expect(studio.midi.verifiedModel, isTrue);
        expect(studio.midi.verifiedIdentity?.supportsGlobalSoak, isTrue);
        expect(studio.midi.retryProgress.value, isNull);
        expect(studio.amp.live, isFalse);
        expect(cable.commands, isEmpty);
      } finally {
        studio.dispose();
      }
    },
  );

  testWidgets(
    'a lost controller release expires evidence without clearing the latch',
    (tester) async {
      await connect(tester);
      try {
        studio.enableLive();
        cable.receive([0xb0, 80, 127]);
        await tester.pump();
        expect(studio.storeBlocked, isTrue);
        expect(studio.amp.live, isFalse);
        await tester.pump(const Duration(seconds: 21));
        expect(studio.midi.verifiedModel, isFalse);
        expect(cable.sent, hasLength(3));
        expect(studio.storeBlocked, isTrue);
        cable.receive([0xb0, 80, 0]);
        await tester.pump();
        await tester.pump(Duration.zero);
        expect(studio.midi.verifiedModel, isTrue);
        expect(studio.amp.live, isFalse);
        expect(cable.commands, isEmpty);
      } finally {
        studio.dispose();
      }
    },
  );

  testWidgets(
    'a draft survives silence and automatic recovery without transmission',
    (tester) async {
      await connect(tester);
      try {
        studio.edit(29, 69);
        expect(studio.amp.hasLocalDraft, isTrue);
        cable.silent = true;
        await tester.pump(tick);
        await tester.pump(timeout);
        cable.silent = false;
        await tester.pump(tick);
        expect(studio.amp.values[29], 69);
        expect(studio.amp.recoveredDraft, isTrue);
        expect(studio.midi.allowsLive, isFalse);
        expect(cable.commands, isEmpty);
      } finally {
        studio.dispose();
      }
    },
  );

  testWidgets(
    'a fresh panel follows the last program, never an outbound recall',
    (tester) async {
      await connect(tester);
      try {
        studio.enableLive();
        for (final slot in [42, 93]) {
          final program = Gm36Midi.program(1, slot);
          cable.model.exchange(program);
          cable.receive(program);
          await tester.pump(const Duration(milliseconds: 40));
        }
        expect(studio.amp.live, isFalse);
        await tester.pump(const Duration(milliseconds: 205));
        expect(studio.midi.verifiedModel, isTrue);
        expect(studio.amp.slotKnown, isTrue);
        expect(studio.amp.slot, 93);
        expect(cable.sent.skip(3), [
          Gm36Sysex.requestEditBuffer(),
          Gm36Sysex.requestConfig(),
        ]);
        expect(cable.commands, isEmpty);
      } finally {
        studio.dispose();
      }
    },
  );

  testWidgets(
    'an old firmware response hides and blocks the global power command',
    (tester) async {
      cable.version = '0.99';
      await connect(tester, ui: true);
      await tester.tap(find.text('GLOBAL SETTINGS'));
      await tester.pumpAndSettle();
      expect(find.text('Global Power Soak'), findsNothing);
      final plan = studio.amp.prepareSettings(globalSoak: true);
      expect(() => studio.midi.prepareWrite([plan.message]), throwsStateError);
      expect(cable.commands, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Global Power Soak needs review, acknowledgement and matching readback',
    (tester) async {
      await connect(tester, ui: true);
      await tester.tap(find.text('GLOBAL SETTINGS'));
      await tester.pumpAndSettle();
      final label = find.text('Global Power Soak');
      await tester.ensureVisible(label);
      await tester.pumpAndSettle();
      await tester.tap(label);
      await tester.pumpAndSettle();
      expect(find.text('Confirm GLOBAL POWER'), findsOneWidget);
      expect(cable.commands, isEmpty);
      await tester.enterText(find.byType(TextField), 'GLOBAL POWER');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Send to AMP'))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send to AMP'));
      await tester.pumpAndSettle();
      expect(cable.commands, hasLength(1));
      expect(Gm36Sysex.decode(cable.commands.single).payload, [16, 0, 32, 0]);
      expect(studio.amp.config?.globalSoak, isTrue);
      expect(studio.amp.error, isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
