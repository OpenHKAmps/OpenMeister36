@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openmeister36/main.dart';
import 'package:openmeister36/midi/transport.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;
import 'package:openmeister36/session/gm36_session.dart';
import 'package:openmeister36/session/gm36_simulator.dart';
import 'package:openmeister36/session/gm36_workstation.dart';
import 'package:openmeister36/storage/gm36_catalog.dart';
import 'package:openmeister36/ui/gm36_editor.dart';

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

  for (final (mode, status, title, instruction) in [
    (2, 0, 'Amp MIDI menu open', 'Exit menu on amp'),
    (8, 0, 'Amp global menu open', 'Exit menu on amp'),
    (16, 0, 'Amp test mode', 'Exit test mode'),
    (0, 8, 'Amp power failure', 'Check amp power'),
    (26, 8, 'Amp power failure', 'Check amp power'),
  ]) {
    testWidgets('Monitor only for GM36 mode $mode, status $status', (
      tester,
    ) async {
      await connect(tester, ui: true);
      final amp = studio.amp;
      final midi = studio.midi;
      final base = amp.config!.bytes;
      studio.enableLive();
      expect(amp.live, isTrue);
      cable.silent = true;
      await tester.pump(tick);
      cable.receive(
        Gm36Sysex.reportConfig([
          base[0],
          base[1],
          base[2] | mode,
          base[3] | status,
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      expect(find.text('Monitor only · $instruction'), findsOneWidget);
      expect(midi.verifiedModel, isTrue);
      expect(amp.live, isFalse);
      expect(studio.enableLive, throwsStateError);
      expect(() => amp.preparePedal(7, 100), throwsStateError);
      expect([
        midi.allowsLive,
        midi.allowsMute,
        midi.allowsPedals,
        midi.allowsAudition,
        midi.allowsRecall,
        midi.allowsSetup,
        midi.allowsStore,
        midi.allowsPower,
        midi.allowsSpeakerOff,
      ], everyElement(isFalse));

      await tester.tap(find.text('GLOBAL SETTINGS'));
      await tester.pumpAndSettle();
      expect(find.text('$title. $instruction.'), findsOneWidget);
      expect(find.text('Live edits'), findsNothing);
      cable.receive(Gm36Sysex.reportConfig(base));
      await tester.pumpAndSettle();
      expect(find.text(title), findsNothing);
      expect(find.text('Live edits'), findsOneWidget);
      expect(amp.live, isFalse);
      expect(cable.commands, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a delayed heartbeat preserves Live undo and queues one revert', (
    tester,
  ) async {
    await connect(tester);
    try {
      studio.enableLive();
      final initial = studio.raw[56]!;
      studio.editNative(56, initial ^ 1);
      await tester.pump();
      final plan = studio.toneRevert!;
      cable.writes.clear();
      cable.silent = true;
      await tester.pump(tick);
      expect(cable.sent, [Gm36Sysex.requestConfig()]);
      expect(studio.amp.busy, isTrue);
      expect(studio.amp.foregroundBusy, isFalse);
      expect(studio.toneRevert, same(plan));
      final revert = studio.revertTone(plan);
      await tester.pump();
      expect(cable.commands, isEmpty);
      cable.silent = false;
      cable.receive(cable.model.exchange(Gm36Sysex.requestConfig()));
      await tester.pump();
      await revert;
      expect(cable.commands, [Gm36Sysex.writeParameter(56, initial)]);
      expect(studio.raw[56], initial);
    } finally {
      studio.dispose();
    }
  });

  testWidgets(
    'a changed heartbeat applies mute and routing and refuses pending undo',
    (tester) async {
      await connect(tester);
      try {
        studio.enableLive();
        studio.editNative(56, studio.raw[56]! ^ 1);
        await tester.pump();
        cable.silent = true;
        cable.writes.clear();
        await tester.pump(tick);
        final rejected = expectLater(
          studio.revertTone(studio.toneRevert!),
          throwsStateError,
        );
        cable.receive(Gm36Sysex.reportConfig([1, 1, 0, 1]));
        await tester.pump();
        await rejected;
        expect(studio.amp.live, isFalse);
        expect(studio.amp.reportedMute, isTrue);
        expect(studio.amp.config?.midiChannel, 2);
        expect(cable.commands, isEmpty);
      } finally {
        studio.dispose();
      }
    },
  );

  testWidgets(
    'quiet checks leave settings enabled and Live taps await the response',
    (tester) async {
      await connect(tester, ui: true);
      await tester.tap(find.text('GLOBAL SETTINGS'));
      await tester.pumpAndSettle();
      final live = find.text('Live edits');
      await tester.ensureVisible(live);
      final focus = Focus.of(tester.element(live));
      focus.requestFocus();
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isTrue);
      final editor = tester.widget<Gm36Editor>(find.byType(Gm36Editor));
      cable.silent = true;
      var changes = 0;
      studio.addListener(() => changes++);
      await tester.pump(tick);
      expect(studio.amp.pendingHeartbeat, isNotNull);
      expect(changes, 0);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('Checking speaker jack…'), findsNothing);
      expect(
        tester
            .widget<TextButton>(
              find.widgetWithText(TextButton, 'Read current tone'),
            )
            .onPressed,
        isNotNull,
      );
      cable.receive(cable.model.exchange(Gm36Sysex.requestConfig()));
      await tester.pump();
      expect(changes, 0);
      expect(focus.hasFocus, isTrue);
      expect(tester.widget<Gm36Editor>(find.byType(Gm36Editor)), same(editor));
      await tester.pump(tick);
      await tester.tap(live);
      await tester.pump();
      expect(studio.amp.live, isFalse);
      cable.receive(cable.model.exchange(Gm36Sysex.requestConfig()));
      await tester.pump();
      expect(studio.amp.live, isTrue);
      expect(cable.commands, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'an explicit settings read keeps the whole editor under the indicator',
    (tester) async {
      await connect(tester, ui: true);
      await tester.pumpAndSettle();
      final editor = find.byType(Gm36Editor);
      final bounds = tester.getRect(editor);
      expect(bounds.height, greaterThan(400));
      cable.silent = true;
      final read = studio.amp.requestConfig();
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(tester.getRect(editor), bounds);
      cable.receive(cable.model.exchange(Gm36Sysex.requestConfig()));
      await tester.pump();
      await read;
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a heartbeat timeout cancels a waiting revert even after recovery',
    (tester) async {
      await connect(tester);
      try {
        studio.enableLive();
        studio.editNative(56, studio.raw[56]! ^ 1);
        await tester.pump();
        cable.silent = true;
        cable.writes.clear();
        await tester.pump(tick);
        final rejected = expectLater(
          studio.revertTone(studio.toneRevert!),
          throwsStateError,
        );
        await tester.pump(timeout);
        await rejected;
        expect(studio.midi.verifiedModel, isFalse);
        cable.silent = false;
        await tester.pump(tick);
        expect(studio.midi.verifiedModel, isTrue);
        expect(studio.amp.live, isFalse);
        expect(cable.commands, isEmpty);
      } finally {
        studio.dispose();
      }
    },
  );

  testWidgets(
    'unchanged heartbeat bytes still resolve uncertain mute feedback',
    (tester) async {
      await connect(tester);
      try {
        cable.receive([0xb0, 9, 127]);
        await tester.pump();
        expect(studio.amp.reportedMute, isNull);
        var changes = 0;
        studio.addListener(() => changes++);
        await tester.pump(tick);
        expect(studio.amp.reportedMute, isFalse);
        expect(changes, 1);
        expect(cable.commands, isEmpty);
      } finally {
        studio.dispose();
      }
    },
  );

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

  Future<void> openSetting(WidgetTester tester, String name) async {
    await tester.tap(find.text('GLOBAL SETTINGS'));
    await tester.pumpAndSettle();
    final label = find.text(name);
    await tester.ensureVisible(label);
    await tester.pumpAndSettle();
    await tester.tap(label);
    await tester.pumpAndSettle();
  }

  void expectSinglePrompt(String title) {
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(title), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(cable.commands, isEmpty);
  }

  testWidgets('Global Power Soak applies directly with matching readback', (
    tester,
  ) async {
    await connect(tester, ui: true);
    await openSetting(tester, 'Global Power Soak');
    expect(find.byType(AlertDialog), findsNothing);
    expect(cable.commands, hasLength(1));
    expect(Gm36Sysex.decode(cable.commands.single).payload, [16, 0, 32, 0]);
    expect(studio.amp.config?.globalSoak, isTrue);
    expect(studio.amp.error, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Global EQ writes once on tap and checks the result', (
    tester,
  ) async {
    await connect(tester, ui: true);
    await openSetting(tester, 'Global power amp EQ');
    expect(find.byType(AlertDialog), findsNothing);
    expect(Gm36Sysex.decode(cable.commands.single).payload, [16, 0, 4, 0]);
    expect(studio.amp.config?.globalEq, isTrue);
    expect(studio.amp.error, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final stale in [false, true]) {
    testWidgets('Apply changes checks for newer amp settings (stale $stale)', (
      tester,
    ) async {
      await connect(tester, ui: true);
      await openSetting(tester, 'Edit amplifier settings');
      await tester.tap(find.text('Omni mode'));
      await tester.pumpAndSettle();
      expect(cable.commands, isEmpty);
      if (stale) {
        cable.receive(Gm36Sysex.reportConfig([16, 0, 4, 1]));
        await tester.pump();
      }
      await tester.tap(find.text('Apply changes'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      if (stale) {
        expect(cable.commands, isEmpty);
        expect(studio.amp.config?.globalEq, isTrue);
      } else {
        expect(Gm36Sysex.decode(cable.commands.single).payload, [0, 0, 0, 0]);
        expect(studio.amp.config?.omni, isFalse);
        expect(find.text('AMP readback matched SETTINGS.'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Pedal stages silently and Send transmits one position', (
    tester,
  ) async {
    await connect(tester, ui: true);
    await openSetting(tester, 'Expression pedals');
    tester.widget<Slider>(find.byType(Slider).first).onChanged!(65);
    await tester.pumpAndSettle();
    expect(cable.commands, isEmpty);
    await tester.tap(find.text('Send 65'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(cable.commands, [Gm36Midi.control(1, 7, 65)]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Audition starts directly on a verified Live route', (
    tester,
  ) async {
    await connect(tester, ui: true);
    studio.enableLive();
    await tester.pumpAndSettle();
    await openSetting(tester, 'Audition APP slot 1');
    expect(find.byType(AlertDialog), findsNothing);
    expect(cable.commands, isNotEmpty);
    expect(studio.amp.error, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'A pending reconnect cannot inherit a Global Power Soak decision',
    (tester) async {
      await connect(tester, ui: true);
      // Lose the route while the direct toggle waits for current settings.
      await tester.tap(find.text('GLOBAL SETTINGS'));
      await tester.pumpAndSettle();
      final toggle = find.text('Global Power Soak');
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      cable.writes.clear();
      cable.silent = true;
      await tester.tap(toggle);
      await tester.pump();
      expect(cable.sent, [Gm36Sysex.requestConfig()]);
      expect(studio.amp.busy, isTrue);
      await studio.midi.disconnect();
      final opening = cable.opening = Completer<void>();
      final reconnect = studio.midi.connect('A', 'A');
      await tester.pump();
      expect(studio.midi.connected, isFalse);
      await tester.pumpAndSettle();
      expect(cable.commands, isEmpty);
      cable.silent = false;
      opening.complete();
      await reconnect;
      await tester.pumpAndSettle();
      expect(studio.midi.verifiedModel, isTrue);
      expect(studio.amp.config?.globalSoak, isFalse);
      expect(cable.commands, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  Future<void> press(WidgetTester tester, String label) async {
    await tester.tap(find.bySemanticsLabel(label));
    await tester.pumpAndSettle();
  }

  // Start at 24B so using the unconfirmed buffer's fallback slot (1A)
  // instead of the reported address cannot accidentally pass.
  for (final (bank, button, target) in [
    (null, 'PRESET UP', 94),
    (null, 'PRESET DOWN', 92),
    ('BANK UP', 'Preset D', 99),
    ('BANK DOWN', 'PRESET UP', 90),
  ]) {
    testWidgets('AMP faceplate from 24B: ${bank ?? ""} $button', (
      tester,
    ) async {
      cable.model.exchange(Gm36Midi.program(1, 93));
      await connect(tester, ui: true);
      await tester.pumpAndSettle();
      expect(studio.slotKnown, isFalse);
      expect(studio.panelSlotHint, 93);
      if (bank != null) {
        await press(tester, bank);
        expect(cable.sent, hasLength(3));
        expect(studio.slotKnown, isFalse);
        expect(studio.panelSlotHint, 93);
      }
      await press(tester, button);
      expect(find.byType(AlertDialog), findsNothing);
      expect(cable.commands, [Gm36Midi.program(1, target)]);
      expect(studio.slotKnown, isTrue);
      expect(studio.slot, target);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('AMP faceplate cannot recall with hardware Store armed', (
    tester,
  ) async {
    await connect(tester, ui: true);
    cable.receive([0xb0, 80, 127]);
    await tester.pumpAndSettle();
    expect(studio.storeBlocked, isTrue);
    await press(tester, 'PRESET UP');
    expect(cable.commands, isEmpty);
    expect(studio.slotKnown, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  for (final choice in ['Cancel', 'Preview', 'Recall 7', 'disconnect']) {
    testWidgets('One AMP slot prompt handles $choice', (tester) async {
      await connect(tester, ui: true);
      await tester.pumpAndSettle();
      tester.widget<Gm36Editor>(find.byType(Gm36Editor)).onSelect(6);
      await tester.pumpAndSettle();
      expectSinglePrompt('AMP slot 7');
      expect(find.textContaining('suitable speaker cabinet'), findsOneWidget);
      expect(find.text('Preview'), findsOneWidget);
      expect(find.text('Recall 7'), findsOneWidget);
      if (choice == 'disconnect') {
        await studio.midi.disconnect();
        await tester.pump();
      }
      await tester.tap(find.text(choice == 'disconnect' ? 'Recall 7' : choice));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      if (choice == 'Recall 7') {
        expect(cable.commands, [Gm36Midi.program(1, 6)]);
        expect(studio.amp.slot, 6);
        expect(studio.amp.slotKnown, isTrue);
        expect(studio.amp.error, isNull);
      } else {
        expect(cable.commands, isEmpty);
        if (choice == 'Preview') {
          expect(studio.slot, 6);
          expect(cable.sent.last, Gm36Sysex.requestBank());
          cable.writes.clear();
          await press(tester, 'PRESET UP');
          expect(studio.slot, 7);
          await press(tester, 'BANK UP');
          await press(tester, 'Preset A');
          expect(studio.slot, 8);
          expect(studio.amp.previewing, isTrue);
          expect(cable.sent, isEmpty);
          expect(find.byType(AlertDialog), findsNothing);
        }
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  // The test catalog persists protected backups on the real file system.
  Future<void> startReview(WidgetTester tester, String? destination) async {
    final count = catalog.items.length;
    await tester.runAsync(() async {
      final saved = Completer<void>();
      void changed() {
        if (catalog.items.length > count && !saved.isCompleted) {
          saved.complete();
        }
      }

      catalog.addListener(changed);
      try {
        if (destination == null) {
          tester
              .widget<Gm36Editor>(find.byType(Gm36Editor))
              .onAction(EditorAction.transfer);
        } else {
          await tester.tap(find.bySemanticsLabel(destination));
        }
        await saved.future.timeout(const Duration(seconds: 3));
      } finally {
        catalog.removeListener(changed);
      }
    });
    await tester.pumpAndSettle();
  }

  for (final (restore, action) in [
    (false, 'Cancel'),
    (false, 'Store'),
    (true, 'Restore'),
  ]) {
    testWidgets('Stored Power Soak changes in one review · $action', (
      tester,
    ) async {
      final bank = Gm36Sysex.decode(
        cable.model.exchange(Gm36Sysex.requestBank()),
      ).bank.toList();
      GmPreset atPower(int index, int power) {
        final slot = bank[index];
        return GmPreset.fromValues({...slot.values, 30: power}, base: slot);
      }

      // Test preservation of destination data that APP presets do not contain.
      bank[1] = GmPreset.fromBytes(
        bank[1].bytes.toList()
          ..[26] = 71
          ..[30] |= 0x40,
      );
      bank[1] = atPower(1, 62);
      bank[127] = atPower(127, 93);
      cable.model.restore(bank);
      final before = Gm36Sysex.reportBank(bank);
      final expected = bank.toList();
      if (restore) {
        expected[1] = atPower(1, 93);
        expected[127] = atPower(127, 0);
        final source = Gm36Sysex.reportBank(expected);
        await tester.runAsync(
          () => catalog.add(gm36Backup(source, 'Incoming'), dump: source),
        );
      }
      await connect(tester, ui: true);
      await tester.pumpAndSettle();
      if (!restore) {
        await tester.tap(find.text('APP'));
        await tester.pumpAndSettle();
        expect(studio.hardware, isFalse);
        studio.edit(30, 93);
        await tester.pumpAndSettle();
        expected[1] = GmPreset.fromValues(
          studio.app.storeValues,
          base: bank[1],
        );
        expect(expected[1].values[30], 93);
        await press(tester, 'STORE');
        await tester.tap(find.text('AMP'));
        await tester.pumpAndSettle();
        expect(studio.hardware, isTrue);
        expect(studio.storing, isTrue);
      }
      final count = catalog.items.length;
      await startReview(tester, restore ? null : 'Preset B');
      expectSinglePrompt(
        restore ? 'Restore 2 AMP slots?' : 'Overwrite AMP slot 2?',
      );
      expect(
        find.text('Power Soak changes (${restore ? 2 : 1})'),
        findsOneWidget,
      );
      expect(find.text('#2 · 1B'), findsOneWidget);
      expect(find.text('5 W → 18 W'), findsOneWidget);
      if (restore) {
        expect(find.text('#128 · 32D'), findsOneWidget);
        expect(find.text('18 W → Speaker Off'), findsOneWidget);
      }
      expect(catalog.items.last.readOnly, isTrue);
      expect(catalog.dumpAt(count), before);
      expect(cable.sent.skip(3), [
        Gm36Sysex.requestBank(),
        Gm36Sysex.requestBank(),
      ]);
      cable.writes.clear();
      await tester.tap(find.text(action));
      if (action != 'Cancel') {
        // Catalog and transfer journal I/O run outside the widget clock.
        final done = find.textContaining('All 128 slots match.');
        await tester.pump();
        for (var i = 0; i < 200 && done.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(done, findsOneWidget);
      }
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      if (action == 'Cancel') {
        expect(cable.commands, isEmpty);
        expect(cable.model.exchange(Gm36Sysex.requestBank()), before);
      } else {
        final slots = [1, if (restore) 127];
        expect(cable.sent, [
          Gm36Sysex.requestBank(),
          for (final slot in slots) ...[
            Gm36Sysex.requestPreset(slot),
            Gm36Sysex.writePreset(slot, expected[slot]),
            Gm36Sysex.requestPreset(slot),
          ],
          Gm36Sysex.requestBank(),
        ]);
        final after = Gm36Sysex.reportBank(expected);
        expect(studio.amp.bankDump, after);
        expect(cable.model.exchange(Gm36Sysex.requestBank()), after);
        expect(catalog.dumpAt(count), before);
        expect(studio.storing, isFalse);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final action in ['Store', 'Restore']) {
    testWidgets(
      '$action confirms once after a verified backup and cancels safely',
      (tester) async {
        final restore = action == 'Restore';
        if (restore) {
          final source = cable.model.exchange(Gm36Sysex.requestBank());
          await tester.runAsync(
            () => catalog.add(gm36Backup(source, 'Original'), dump: source),
          );
          // Change only two slots on the simulated peer, preserving power.
          cable.model.store(1);
          cable.model.store(2);
        }
        final before = cable.model.exchange(Gm36Sysex.requestBank());
        await connect(tester, ui: true);
        await tester.pumpAndSettle();
        if (!restore) {
          await press(tester, 'STORE');
          expect(studio.storing, isTrue);
          await press(tester, 'PRESET UP');
          await press(tester, 'BANK UP');
          expect(studio.slotKnown, isFalse);
          expect(cable.sent, hasLength(3));
          expect(find.byType(AlertDialog), findsNothing);
        }
        final count = catalog.items.length;
        await startReview(tester, restore ? null : 'Preset C');
        expectSinglePrompt(
          restore ? 'Restore 2 AMP slots?' : 'Overwrite AMP slot 7?',
        );
        expect(find.text(action), findsOneWidget);
        expect(catalog.items.last.readOnly, isTrue);
        expect(catalog.dumpAt(count), before);
        expect(cable.sent.skip(3), [
          Gm36Sysex.requestBank(),
          Gm36Sysex.requestBank(),
        ]);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(cable.commands, isEmpty);
        expect(cable.model.exchange(Gm36Sysex.requestBank()), before);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final choice in ['Cancel', '5 W', 'Speaker Off', 'disconnect']) {
    testWidgets('Power Soak picker handles $choice without a second prompt', (
      tester,
    ) async {
      await connect(tester, ui: true);
      await openSetting(tester, 'Set amplifier Power Soak');
      expect(cable.commands, isEmpty);
      if (choice == 'disconnect') {
        await studio.midi.disconnect();
        await tester.pump();
      }
      await tester.tap(
        find.widgetWithText(
          SimpleDialogOption,
          choice == 'disconnect' ? '5 W' : choice,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SimpleDialog), findsNothing);
      if (choice == '5 W' || choice == 'Speaker Off') {
        expect(cable.commands, [
          Gm36Midi.control(1, 30, choice == '5 W' ? 62 : 0),
        ]);
        expect(studio.amp.error, isNull);
      } else {
        expect(cable.commands, isEmpty);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
