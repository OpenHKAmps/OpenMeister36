import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/amp/gm36.dart';
import 'package:openmeister36/amp/parameters.dart' show delayMsForCode;
import 'package:openmeister36/ui/amp_control.dart';
import 'package:openmeister36/ui/amp_display.dart';
import 'package:openmeister36/ui/amp_faceplate.dart';
import 'package:openmeister36/ui/amp_hardware.dart';
import 'package:openmeister36/ui/gm36_editor.dart';
import 'package:openmeister36/ui/preset_menu.dart';
import 'package:material_ui/material_ui.dart';

class _Host {
  final changes = <int, int>{};
  final actions = <EditorAction>[];

  Future<void> open(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, update) => Gm36Editor(
            values: {...gm36DefaultValues, 30: 127, ...changes},
            onChange: (cc, raw) => update(() => changes[cc] = raw),
            changed: changes.keys.toSet(),
            slot: 26,
            delayRaw8: 85,
            names: List.generate(128, (i) => 'Sound ${i + 1}'),
            onSelect: (_) {},
            libraryName: 'GrandMeister36',
            hardware: false,
            onAction: actions.add,
            onRename: (_) {},
            author: 'Studio',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  test('GM36 Delay Time curve is continuous across all native positions', () {
    const faceplate = AmpFaceplate();
    // Independent GM36Remote joins plus midpoints on all three segments.
    for (final (time, travel) in const [
      (-.01, 0.0),
      (0.0, 0.0),
      (.2665, .410),
      (.533, .820),
      (.749, .906),
      (.965, .992),
      (.9825, .996),
      (1.0, 1.0),
      (1.01, 1.0),
    ]) {
      expect(faceplate.delayPosition(51 + time * 1309), closeTo(travel, 1e-10));
    }
    var last = -1.0;
    for (var code = 0; code <= 255; code++) {
      final travel = faceplate.delayPosition(delayMsForCode(code));
      expect(travel, greaterThan(last), reason: 'native step $code');
      expect(travel, inInclusiveRange(0.0, 1.0));
      last = travel;
    }
  });

  testWidgets('GM36 faceplate uses its own level map and LCD indicators', (
    tester,
  ) async {
    final host = _Host();
    await host.open(tester, const Size(1024, 748));
    expect(find.text('40 W'), findsNothing);
    expect(find.text('20 W'), findsNothing);
    AmpDisplay preset() =>
        tester.widget<AmpDisplay>(find.byType(AmpDisplay).first);
    expect(preset().marker, isFalse);
    expect(preset().number, 27);
    for (final index in [3, 4]) {
      final label = index == 3 ? '18 W' : '36 W';
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(gm36ByCc[30]!.display(host.changes[30]!), label);
    }
    expect(preset().marker, isTrue);
    final readouts = tester.widgetList<SegmentText>(find.byType(SegmentText));
    expect(readouts.map((e) => e.text), containsAll(['123', '487']));
    final pointer = tester
        .widgetList<CustomPaint>(
          find.descendant(
            of: find.byKey(const ValueKey('cc-4')),
            matching: find.byType(CustomPaint),
          ),
        )
        .map((paint) => paint.painter)
        .whereType<AmpHardware>()
        .single;
    // Raw 85 is a third of the time range. Neither rounded 487 ms nor
    // the 7-bit CC approximation should feed back into the angle.
    expect(
      pointer.angle * 180 / math.pi,
      closeTo(270 * (.820 / (3 * .533) - .5), 1e-8),
    );
    await tester.drag(
      find.byKey(const ValueKey('cc-56')),
      const Offset(0, -80),
    );
    await tester.pumpAndSettle();
    expect(host.changes[56], greaterThan(gm36DefaultValues[56]!));
  });

  for (final size in const [
    Size(320, 568),
    Size(1024, 748),
    Size(1366, 1024),
  ]) {
    testWidgets('GM36 beta help and model-specific controls at $size', (
      tester,
    ) async {
      final host = _Host();
      await host.open(tester, size);
      await tester.tap(find.text('Info'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('GM36 hardware writes are in beta'),
        findsOneWidget,
      );
      expect(find.textContaining('read-only'), findsNothing);
      await tester.tap(find.text('Search amplifier documentation'));
      await tester.pumpAndSettle();
      expect(host.actions, [EditorAction.info]);
      await tester.ensureVisible(find.text('18 W'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('18 W'));
      expect(host.changes[30], gm36ByCc[30]!.rawFor(3));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Power review controls never step the output by drag or wheel', (
    tester,
  ) async {
    var reviews = 0;
    final changes = <(int, int)>[];
    Future<void> show(int power, {bool? jack}) => tester.pumpWidget(
      MaterialApp(
        home: Gm36Editor(
          values: {...gm36DefaultValues, 30: gm36ByCc[30]!.rawFor(power)},
          onChange: (cc, value) => changes.add((cc, value)),
          onReviewPower: () => reviews++,
          speakerConnected: jack,
          hardware: true,
          slot: 0,
          names: List.filled(128, 'Stored'),
          libraryName: 'AMP',
          onAction: (_) => fail('Unexpected action'),
          onSelect: (_) => fail('Unexpected recall'),
        ),
      ),
    );
    await show(0);
    final dial = find.byKey(const ValueKey('cc-30'));
    final speaker = find.bySemanticsLabel('Speaker off');
    final control = tester.widget<AmpControl>(dial);
    expect(control.onDrag, isNull);
    expect(control.onAdjust, isNull);
    await tester.drag(dial, const Offset(0, -70));
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(dial),
        scrollDelta: const Offset(0, -120),
      ),
    );
    expect(changes, isEmpty);
    expect(reviews, 0);
    await tester.tap(dial);
    await tester.tap(speaker);
    expect(reviews, 2);
    expect(changes, isEmpty);
    await tester.tap(find.text('18 W'));
    await tester.tap(find.text('36 W'));
    await show(4);
    await tester.tap(speaker);
    expect(changes, [
      for (final index in [3, 4, 0]) (30, gm36ByCc[30]!.rawFor(index)),
    ]);
    await show(0, jack: false);
    await tester.tap(find.text('36 W'));
    expect(changes, hasLength(3));
  });

  testWidgets(
    'A provisional slot can label the display but never select a preset',
    (tester) async {
      Future<void> show({bool waiting = false, bool storing = false}) =>
          tester.pumpWidget(
            MaterialApp(
              home: Gm36Editor(
                values: gm36DefaultValues,
                slot: 0,
                slotKnown: false,
                panelSlotHint: 93,
                awaitingPanel: waiting,
                storing: storing,
                hardware: true,
                names: List.filled(128, 'Tone'),
                libraryName: 'AMP',
                onChange: (_, _) => fail('Unexpected edit'),
                onAction: (_) => fail('Unexpected action'),
                onSelect: (_) => fail('Unexpected recall'),
              ),
            ),
          );
      Iterable<String> displays() => tester
          .widgetList<AmpDisplay>(find.byType(AmpDisplay))
          .map((w) => w.text);
      await show();
      expect(displays(), containsAll(['CURRENT TONE', 'AMP 24B', '24', '94']));
      await tester.tap(find.bySemanticsLabel('Preset B'));
      await tester.pumpAndSettle();
      expect(tester.widget<PresetMenu>(find.byType(PresetMenu)).slot, isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await show(storing: true);
      expect(displays(), containsAll(['CURRENT TONE', 'SLOT UNKNOWN']));
      await show(waiting: true);
      expect(
        displays(),
        unorderedEquals(['AWAITING PANEL', 'SLOT UNKNOWN', '--', '--', '--']),
      );
      expect(find.byKey(const ValueKey('cc-56')), findsNothing);
    },
  );

  testWidgets('Tap tempo pairs stay on the same tone and edit mode', (
    tester,
  ) async {
    final edits = <(int, int)>[];
    Future<void> show({
      int slot = 0,
      bool live = false,
      bool connected = true,
      bool waiting = false,
      bool storing = false,
      bool comparing = false,
      bool hardware = true,
      int? hint,
    }) => tester.pumpWidget(
      MaterialApp(
        home: Gm36Editor(
          createTapClock: tester.binding.clock.stopwatch,
          values: {...gm36DefaultValues, 4: 0},
          onChange: (cc, value) => edits.add((cc, value)),
          slot: slot,
          panelSlotHint: hint,
          slotKnown: hint == null,
          awaitingPanel: waiting,
          hardware: hardware,
          connected: connected,
          comparing: comparing,
          storing: storing,
          names: List.filled(128, 'Tone'),
          libraryName: live ? 'AMP • Live' : 'AMP • Monitor',
          onAction: (_) => fail('Unexpected action'),
          onSelect: (_) {},
        ),
      ),
    );
    Future<void> tap([int milliseconds = 600]) async {
      await tester.pump(Duration(milliseconds: milliseconds));
      await tester.tap(find.text('TAP TEMPO'));
    }

    await show();
    await tap();
    await show(live: true);
    await tap();
    await show();
    await tap();
    await show(slot: 1);
    await tap();
    await show(slot: 1, waiting: true);
    await show(slot: 1);
    await tap();
    await show(slot: 1, comparing: true);
    await tap();
    await show(slot: 1, comparing: true, storing: true);
    await tap();
    await show(hardware: false);
    await tap();
    await show(hardware: false, connected: false);
    await tap();
    await show(hint: 1);
    await tap();
    await show(hint: 2);
    await tap();
    await tap(2000);
    await tap(2100);
    expect(edits, isEmpty);
    // A rebuild with the same target must not interrupt a valid gesture.
    await show(hint: 2);
    await tap();
    await tap(500);
    expect(edits, [(4, gm36DelayRawForMs(600)), (4, gm36DelayRawForMs(550))]);
  });
}
