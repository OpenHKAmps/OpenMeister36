@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:openmeister36/main.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/session/gm36_simulator.dart';
import 'package:openmeister36/session/gm36_workstation.dart';
import 'package:openmeister36/storage/gm36_catalog.dart';
import 'package:openmeister36/ui/amp_display.dart';
import 'package:openmeister36/ui/amp_hardware.dart';
import 'package:openmeister36/ui/gm36_comparison.dart';
import 'package:openmeister36/ui/gm36_editor.dart';
import 'package:openmeister36/ui/gm36_library.dart';
import 'package:openmeister36/ui/preset_menu.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/gm36_command_replay.dart' show commandFormat, replayCommands;
import '../tool/gm36_replay.dart' show probeEvent, saveProbe, transcript;
import 'support/fake_midi_driver.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Gm36Workstation studio;
  late FakeMidiDriver driver;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('openmeister36-host-');
    final catalog = Gm36Catalog(root: root);
    await catalog.open();
    driver = FakeMidiDriver();
    studio = Gm36Workstation(catalog, driver: driver, root: root);
  });
  tearDown(() async {
    await driver.sources.close();
    await driver.setup.close();
    await root.delete(recursive: true);
  });

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1024, 748),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(OpenMeister36(open: () async => studio));
    await tester.pumpAndSettle();
    expect(find.text('GM36 Beta · My presets'), findsOneWidget);
    expect(find.byType(Gm36Editor), findsOneWidget);
    expect(driver.opened, isEmpty);
    expect(driver.writes, isEmpty);
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label, skipOffstage: false);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Simulator restores directly while copying to APP still needs approval',
    (tester) async {
      await open(tester);

      await tester.runAsync(() async {
        await studio.connection(true);
        studio.edit(56, 90);
        await studio.store(0);
        await studio.backup();
        await studio.connection(true);
      });
      await tester.pumpAndSettle();
      Future<void> act(EditorAction action) async {
        tester.widget<Gm36Editor>(find.byType(Gm36Editor)).onAction(action);
        await tester.pumpAndSettle();
      }

      expect(studio.previous, isNotNull);
      await act(EditorAction.storeHold);
      expect(find.text('Copy stored AMP tone to APP?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await act(EditorAction.compare);
      await act(EditorAction.storeHold);
      expect(find.byType(AlertDialog), findsNothing);
      expect(studio.previous, isNull);
      expect(studio.amp.bank[0]![56], 90);
      expect(studio.amp.compare(studio.transferData), isNotEmpty);
      await act(EditorAction.transfer);
      expect(find.byType(AlertDialog), findsNothing);
      expect(studio.amp.compare(studio.transferData), isEmpty);
      expect(driver.writes, isEmpty);
    },
  );

  testWidgets('Empty MIDI discovery stays in the connection bar', (
    tester,
  ) async {
    await open(tester);
    driver.names.clear();
    expect(find.text('Amp offline'), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Connect amp'));
      await tester.pumpAndSettle();
      expect(find.text('No MIDI devices found'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
    }
    driver.names['A'] = 'USB MIDI';
    await studio.midi.refresh();
    await tester.pumpAndSettle();
    expect(find.text('No MIDI devices found'), findsNothing);
    expect(find.text('Amp offline'), findsOneWidget);
    expect(driver.opened, isEmpty);
    expect(driver.writes, isEmpty);
  });

  testWidgets('standalone GM36 editor, compare and library navigation', (
    tester,
  ) async {
    await open(tester);
    await tester.drag(
      find.byKey(const ValueKey('cc-56')),
      const Offset(0, -72),
    );
    await tester.pumpAndSettle();
    expect(studio.changed, contains(56));
    final changed = studio.values[56];
    await tap(tester, 'REVERT');
    expect(studio.changed, isEmpty);
    await tap(tester, 'REDO');
    expect(studio.values[56], changed);
    await tap(tester, 'COMPARE');
    expect(studio.comparing, isTrue);
    expect(studio.values[56], isNot(changed));
    await tap(tester, 'COMPARE');
    expect(studio.values[56], changed);
    await tap(tester, 'Library');
    expect(find.byType(Gm36LibraryScreen), findsOneWidget);
    await tap(tester, 'My presets');
    expect(find.byType(Gm36Editor), findsOneWidget);
    await tap(tester, 'Info');
    await tap(tester, 'Search amplifier documentation');
    expect(find.text('GM36 guide'), findsOneWidget);
    expect(driver.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('simulator, settings, transfer and APP switching', (
    tester,
  ) async {
    await open(tester);
    expect(find.bySemanticsLabel('OpenMeister 36'), findsOneWidget);
    await tap(tester, 'GLOBAL SETTINGS');
    await tap(tester, 'Keep EQ across presets');
    expect(studio.globalEq, isTrue);
    await tap(tester, 'MIDI channel');
    await tap(tester, 'MIDI connection');
    expect(find.text('Simulator'), findsNothing);
    const sequence = [
      LogicalKeyboardKey.keyS,
      LogicalKeyboardKey.keyI,
      LogicalKeyboardKey.keyM,
    ];
    for (final key in [...sequence, ...sequence, LogicalKeyboardKey.enter]) {
      await tester.sendKeyEvent(key);
    }
    await tester.pumpAndSettle();
    await tap(tester, 'Simulator');
    expect(studio.amp.simulated, isTrue);
    expect(find.text('GM36 Beta · Simulator'), findsOneWidget);
    await tap(tester, 'TRANSFER\nAPP MEMORY\nTO AMP');
    expect(find.byType(AlertDialog), findsNothing);
    expect(studio.amp.compare(studio.transferData), isEmpty);
    await tap(tester, 'APP');
    expect(studio.hardware, isFalse);
    expect(driver.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unclassified MIDI route permits explicit reads, never writes', (
    tester,
  ) async {
    await open(tester);
    final model = Gm36Simulator();
    driver.onWrite = (bytes) {
      expect(Gm36Sysex.isReadRequest(bytes), isTrue);
      driver.sources.add((id: 'A', bytes: model.exchange(bytes)));
    };
    await studio.midi.refresh();
    await studio.midi.connect('A', 'A');
    await tester.pumpAndSettle();
    expect(driver.writes, isEmpty);
    await tap(tester, 'GLOBAL SETTINGS');
    expect(find.text('Monitor only'), findsOneWidget);
    expect(driver.writes, isEmpty);
    await tap(tester, 'Read current tone');
    expect(studio.amp.slotKnown, isFalse);
    expect(studio.amp.hasPanel, isTrue);
    expect(studio.amp.config, isNotNull);
    await tester.ensureVisible(find.text('Recheck speaker jack'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Recheck speaker jack'));
    await tester.pumpAndSettle();
    await tap(tester, 'Read GM36 bank');
    await tap(tester, 'Read amp settings');
    expect(studio.amp.hasPanel, isTrue);
    expect(studio.amp.bank, hasLength(128));
    expect(studio.amp.config, isNotNull);
    await tester.tap(find.byTooltip('Close settings'));
    await tester.pumpAndSettle();
    tester.widget<Gm36Editor>(find.byType(Gm36Editor)).onSelect(6);
    await tester.pumpAndSettle();
    expect(find.text('AMP slot 7'), findsOneWidget);
    expect(find.textContaining('Preview only'), findsOneWidget);
    expect(find.text('Preview'), findsOneWidget);
    expect(find.text('Recall 7'), findsNothing);
    await tap(tester, 'Cancel');
    await tap(tester, 'GLOBAL MUTE');
    await tap(tester, 'TRANSFER\nAPP MEMORY\nTO AMP');
    // A backup starts the paired reads immediately. Simulate a change
    // between reports to ensure no inconsistent backup is saved.
    var reads = 0;
    driver.onWrite = (bytes) {
      expect(bytes, Gm36Sysex.requestBank());
      if (++reads == 2) model.store(1);
      driver.sources.add((id: 'A', bytes: model.exchange(bytes)));
    };
    await tap(tester, 'BACKUP\nSELECTED\nMEMORY');
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.textContaining('GM36 bank reads differ'), findsOneWidget);
    expect(studio.catalog.items, hasLength(1));
    expect(driver.writes.map((m) => m.bytes), [
      Gm36Sysex.requestEditBuffer(),
      Gm36Sysex.requestConfig(),
      Gm36Sysex.requestConfig(),
      Gm36Sysex.requestBank(),
      Gm36Sysex.requestConfig(),
      Gm36Sysex.requestBank(),
      Gm36Sysex.requestBank(),
    ]);
    expect(tester.takeException(), isNull);
  });

  for (final alreadyMuted in [false, true]) {
    testWidgets(
      'One AMP mute tap respects a fresh settings read (already muted $alreadyMuted)',
      (tester) async {
        await open(tester);
        final model = Gm36Simulator();
        final events = <Map<String, Object>>[];
        driver.wired = true;
        driver.onWrite = (bytes) {
          final response = model.exchange(bytes);
          events.add(probeEvent(events.length * 100, 'out', bytes));
          events.add(probeEvent(events.length * 100, 'in', response));
          driver.sources.add((id: 'A', bytes: response));
        };
        await studio.midi.refresh();
        await studio.midi.connect('A', 'A');
        await tester.pumpAndSettle();
        expect(studio.hardware, isTrue);
        expect(studio.midi.allowsMute, isTrue);
        expect(studio.amp.live, isFalse);
        expect(studio.amp.reportedMute, isFalse);
        final prior = studio.amp.config!.bytes;
        if (alreadyMuted) {
          // The panel changed after the last display update. The tap must
          // never invert this into an unexpected unmute.
          model.exchange([0xb0, 9, 127]);
        }
        driver.writes.clear();
        await tap(tester, 'GLOBAL MUTE');
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        expect(studio.amp.reportedMute, isTrue);
        expect(studio.amp.config!.bytes, [
          prior[0],
          prior[1] | 1,
          ...prior.skip(2),
        ]);
        final commands = driver.writes.map((event) => event.bytes);
        expect(commands.first, Gm36Sysex.requestConfig());
        expect(commands.where((bytes) => !Gm36Sysex.isReadRequest(bytes)), [
          if (!alreadyMuted) [0xb0, 9, 127],
        ]);
        expect(commands.last, Gm36Sysex.requestConfig());
        if (!alreadyMuted) {
          // Verify the entire editor exchange, including the first handshake.
          final capture = transcript(
            synthetic: true,
            revision: 'a' * 40,
            start: DateTime.utc(2026),
            events: events,
          )..addAll({'format': commandFormat, 'profile': 'mute'});
          expect(
            replayCommands(saveProbe(root, capture))['matchedCommands'],
            1,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final supported in [false, true]) {
    testWidgets(
      'Amp defaults review follows the GM36 firmware gate (supported $supported)',
      (tester) async {
        await open(tester, size: const Size(360, 640));
        final model = Gm36Simulator();
        final config = [3, 6, 36, 1];
        final sent = <List<int>>[];
        driver.wired = true;
        driver.onWrite = (message) {
          void respond(List<int> bytes) =>
              driver.sources.add((id: 'A', bytes: bytes));
          if (Gm36Identity.isRequest(message)) {
            return respond([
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
              ...(supported ? '1.00' : '0.99').codeUnits,
              247,
            ]);
          }
          final frame = Gm36Sysex.decode(message);
          if (frame.command == 0x50) {
            sent.add(frame.config.bytes);
            config.setRange(0, 3, frame.config.bytes);
          } else if (frame.command == 0x10) {
            respond(Gm36Sysex.reportConfig(config));
          } else {
            respond(model.exchange(message));
          }
        };
        await studio.midi.refresh();
        await studio.midi.connect('A', 'A');
        await tester.pumpAndSettle();
        final power = find.byKey(const ValueKey('cc-30'));
        final rings = tester
            .widgetList<CustomPaint>(
              find.descendant(of: power, matching: find.byType(CustomPaint)),
            )
            .map((paint) => paint.painter)
            .whereType<AmpHardware>();
        expect(rings.single.global, supported);
        Future<void> review() async {
          await tap(tester, 'GLOBAL SETTINGS');
          await tap(tester, 'Edit amplifier settings');
          await tap(tester, 'Review amp defaults');
        }

        await review();
        expect(
          find.text('Global Power Soak off'),
          supported ? findsOneWidget : findsNothing,
        );
        await tap(tester, 'Global EQ off');
        expect(find.byType(AlertDialog), findsNothing);
        expect(sent, [
          [3, 6, 32, 0],
        ]);
        expect(studio.amp.config?.bytes, [3, 6, 32, 1]);
        await review();
        await tap(tester, 'Channel 1 · Omni on');
        expect(find.byType(AlertDialog), findsNothing);
        expect(sent, [
          [3, 6, 32, 0],
          [16, 6, 32, 0],
        ]);
        expect(studio.amp.config?.bytes, [16, 6, 32, 1]);
        if (supported) {
          await review();
          await tap(tester, 'Global Power Soak off');
          expect(find.byType(AlertDialog), findsNothing);
          expect(sent, hasLength(3));
          expect(sent.last, [16, 6, 0, 0]);
          expect(studio.amp.config?.bytes, [16, 6, 0, 1]);
        }
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  }

  testWidgets('small phone supports offline settings and connection dialog', (
    tester,
  ) async {
    await open(tester, size: const Size(320, 568));
    await tap(tester, 'GLOBAL SETTINGS');
    await tester.tap(find.byTooltip('About APP Omni mode'));
    await tester.pumpAndSettle();
    expect(studio.amp.omni, isFalse);
    await tap(tester, 'Got it');
    await tap(tester, 'APP Omni mode');
    expect(studio.amp.omni, isTrue);
    await tap(tester, 'MIDI connection');
    await tap(tester, 'Close');
    expect(tester.takeException(), isNull);
    expect(driver.writes, isEmpty);
  });

  Future<void> hold(WidgetTester tester, String label) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.text(label)),
    );
    await tester.pump(const Duration(milliseconds: 3100));
    await gesture.up();
    await tester.pumpAndSettle();
  }

  for (final change in ['source', 'route', 'library', 'cancel']) {
    testWidgets('A changed-slot copy cancels on $change', (tester) async {
      await open(tester);
      await tester.runAsync(() async {
        await studio.connection(true);
        studio.editNative(56, 1);
        await studio.store(0);
        await studio.backup();
        await studio.connection(true);
      });
      await tester.pumpAndSettle();
      expect(studio.previous, isNotNull);
      await hold(tester, 'STORE');
      expect(find.text('Copy stored AMP tone to APP?'), findsOneWidget);
      expect(find.textContaining('slot 1 in “My presets”'), findsOneWidget);
      switch (change) {
        case 'source':
          studio.amp.loadRaw({...studio.amp.rawValues, 56: 2});
          studio.amp.store(0);
        case 'route':
          await tester.runAsync(() => studio.connection(true));
        case 'library':
          await tester.runAsync(
            () => studio.catalog.add(emptyGm36Library('Other')),
          );
      }
      final before = studio.catalog.items;
      await tap(tester, change == 'cancel' ? 'Cancel' : 'Continue');
      if (change != 'cancel') {
        expect(
          find.textContaining('Selection changed. Compare again.'),
          findsOneWidget,
        );
      }
      expect(studio.catalog.items, before);
      expect(driver.writes, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Unknown AMP Compare selects a reference without recalling it', (
    tester,
  ) async {
    await open(tester);
    final model = Gm36Simulator();
    driver.onWrite = (bytes) {
      driver.sources.add((id: 'A', bytes: model.exchange(bytes)));
    };
    await studio.midi.refresh();
    await studio.midi.connect('A', 'A');
    await tester.pumpAndSettle();
    await studio.amp.refresh();
    await tester.pumpAndSettle();
    final before = studio.raw;
    driver.writes.clear();
    await tap(tester, 'COMPARE');
    expect(find.text('Choose a preset to compare'), findsOneWidget);
    tester.widget<PresetMenu>(find.byType(PresetMenu)).onSelect(93);
    await tester.pumpAndSettle();
    expect(studio.comparisonSlot, 93);
    expect(
      tester.widgetList<AmpDisplay>(find.byType(AmpDisplay)).map((w) => w.text),
      containsAll(['COMPARE 24B', 'STORED PRESET 94']),
    );
    expect(studio.values[56], 93);
    expect(studio.slotKnown, isFalse);
    expect(studio.amp.rawValues, before);
    await tap(tester, 'COMPARE');
    expect(studio.raw, before);
    expect(studio.comparisonSlot, isNull);
    expect(driver.writes.map((w) => w.bytes), [Gm36Sysex.requestPreset(93)]);
  });

  testWidgets('Holding Compare requests one fresh bank without writing', (
    tester,
  ) async {
    await open(tester);
    final model = Gm36Simulator();
    driver.onWrite = (bytes) {
      expect(bytes, Gm36Sysex.requestBank());
      driver.sources.add((id: 'A', bytes: model.exchange(bytes)));
    };
    await studio.midi.refresh();
    await studio.midi.connect('A', 'A');
    await tester.pumpAndSettle();
    await studio.amp.requestBank();
    driver.writes.clear();
    await hold(tester, 'COMPARE');
    expect(find.byType(Gm36ComparisonScreen), findsOneWidget);
    expect(driver.writes.map((m) => m.bytes), [Gm36Sysex.requestBank()]);
    expect(studio.catalog.items, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'monitor compares the captured bank without requesting a fresh read',
    (tester) async {
      await open(tester);
      final model = Gm36Simulator();
      driver.onWrite = (bytes) {
        expect(bytes, Gm36Sysex.requestBank());
        driver.sources.add((id: 'A', bytes: model.exchange(bytes)));
      };
      await studio.midi.refresh();
      await studio.midi.connect('A', 'A');
      await tester.pumpAndSettle();
      await tap(tester, 'GLOBAL SETTINGS');
      expect(find.text('Compare stored bank with APP'), findsNothing);
      await tap(tester, 'Read GM36 bank');
      final captured = studio.amp.bankDump;
      await tap(tester, 'Compare stored bank with APP');
      expect(find.byType(Gm36ComparisonScreen), findsOneWidget);
      expect(find.text('Compare Memories'), findsOneWidget);
      expect(find.text('AMP snapshot'), findsOneWidget);
      expect(find.text('My presets'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '#128');
      await tester.pumpAndSettle();
      expect(find.text('32D'), findsOneWidget);
      expect(find.text('Gain'), findsOneWidget);
      expect(studio.amp.bankDump, captured);
      expect(driver.writes.map((m) => m.bytes), [Gm36Sysex.requestBank()]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'offline Compare hold and protected library menu keep the active draft',
    (tester) async {
      await tester.runAsync(() async {
        final library = studio.catalog.library;
        await studio.catalog.add(
          library.copyWith(
            name: 'Backup',
            readOnly: true,
            presets: [
              library.presets.first.copyWith(name: 'Old name'),
              ...library.presets.skip(1),
            ],
          ),
          activate: false,
        );
      });
      await open(tester);
      studio.edit(56, 104);
      await tester.pumpAndSettle();
      final held = await tester.startGesture(
        tester.getCenter(find.text('COMPARE')),
      );
      await tester.pump(const Duration(milliseconds: 3100));
      await held.up();
      await tester.pumpAndSettle();
      await tap(tester, '2. Backup');
      expect(find.text('1 of 128 slots differs'), findsOneWidget);
      expect(find.text('Name'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, 'Library');
      await tap(tester, 'Edit');
      await tester.tap(find.byTooltip('Library 2 actions'));
      await tester.pumpAndSettle();
      await tap(tester, 'Compare with active');
      expect(find.text('1. My presets'), findsOneWidget);
      expect(find.text('2. Backup'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, 'GrandMeister36');
      expect(studio.catalog.index, 0);
      expect(studio.values[56], 104);
      expect(studio.comparing, isFalse);
      expect(driver.opened, isEmpty);
      expect(driver.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
