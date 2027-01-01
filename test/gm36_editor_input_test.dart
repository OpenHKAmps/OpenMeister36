import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/amp/gm36.dart';
import 'package:openmeister36/ui/amp_control.dart';
import 'package:openmeister36/ui/gm36_editor.dart';
import 'package:openmeister36/ui/amp_display.dart';
import 'package:openmeister36/ui/preset_menu.dart';
import 'package:material_ui/material_ui.dart';

class _EditorHost {
  final changes = <int, int>{};
  final actions = <EditorAction>[];
  int slot = 0;
  bool storing = false;
  String name = 'Studio Clean';

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1024, 748),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, update) => Gm36Editor(
            values: {...gm36DefaultValues, ...changes},
            onChange: (cc, raw) => update(() => changes[cc] = raw),
            slot: slot,
            storing: storing,
            names: List.generate(128, (i) => i == 0 ? name : 'Patch ${i + 1}'),
            onSelect: (i) => update(() => slot = i),
            libraryName: 'My presets',
            hardware: false,
            onAction: (action) {
              actions.add(action);
              if (action == EditorAction.store) {
                update(() => storing = !storing);
              }
            },
            onRename: (text) => update(() => name = text),
            author: 'Studio A',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  for (final size in [const Size(1024, 748), const Size(320, 568)]) {
    testWidgets('Info and preset picker isolate faceplate input at $size', (
      tester,
    ) async {
      final host = _EditorHost();
      await host.open(tester, size: size);
      final dial = find.byKey(const ValueKey('cc-56'));
      final focus = Focus.of(
        tester.element(
          find.descendant(of: dial, matching: find.byType(Listener)).last,
        ),
      );
      for (final opener in [find.text('Info'), find.byType(AmpDisplay).first]) {
        focus.requestFocus();
        await tester.pumpAndSettle();
        expect(focus.hasFocus, isTrue);
        await tester.tap(opener);
        await tester.pumpAndSettle();
        expect(focus.canRequestFocus, isFalse);
        expect(find.semantics.byLabel('GLOBAL MUTE'), findsNothing);
        for (var i = 0; i < 12; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          expect(
            FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<AmpControl>(),
            isNull,
          );
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(focus.canRequestFocus, isTrue);
      }
      expect(host.changes, isEmpty);
    });

    testWidgets('Armed picker uses the stepped destination at $size', (
      tester,
    ) async {
      final host = _EditorHost()..storing = true;
      await host.open(tester, size: size);
      final step = find.text('UP').first;
      await tester.ensureVisible(step);
      await tester.pumpAndSettle();
      await tester.tap(step);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Store to preset 5'), findsOneWidget);
      final name = find.byType(AmpDisplay).first;
      await tester.ensureVisible(name);
      await tester.pumpAndSettle();
      await tester.tap(name);
      await tester.pumpAndSettle();
      expect(tester.widget<PresetMenu>(find.byType(PresetMenu)).slot, 4);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(host.slot, 4);
    });
  }

  testWidgets('Wheel over gain scrolls compact controls without editing', (
    tester,
  ) async {
    final host = _EditorHost();
    await host.open(tester, size: const Size(320, 568));
    final gain = find.byKey(const ValueKey('cc-56'));
    final before = tester.getCenter(gain);
    await tester.sendEventToBinding(
      PointerScrollEvent(position: before, scrollDelta: const Offset(0, 120)),
    );
    await tester.pumpAndSettle();
    expect(host.changes, isEmpty);
    expect(tester.getCenter(gain).dy, lessThan(before.dy));
  });

  testWidgets('Large text uses scrollable help without activating a dial', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final host = _EditorHost();
    await host.open(tester);
    await tester.tap(find.text('Info'));
    await tester.pumpAndSettle();
    final list = find.byType(ListView);
    expect(list, findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('each preset has its own Power Soak setting'),
      300,
      scrollable: find.descendant(of: list, matching: find.byType(Scrollable)),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(list, findsNothing);
    expect(host.changes, isEmpty);
    expect(host.actions, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Knob drag, sector switch, direct BPM and value overlay', (
    tester,
  ) async {
    final host = _EditorHost();
    await host.open(tester);
    await tester.drag(
      find.byKey(const ValueKey('cc-56')),
      const Offset(0, -90),
    );
    await tester.pumpAndSettle();
    expect(host.changes[56], greaterThan(gm36ByCc[56]!.initial));
    await tester.tap(find.byKey(const ValueKey('cc-31')));
    await tester.pumpAndSettle();
    expect(gm36ByCc[31]!.indexFor(host.changes[31]!), 1);
    await tester.tap(find.text('BOOST'));
    await tester.pumpAndSettle();
    expect(host.changes[64], 127);
    await tester.tap(find.byType(AmpDisplay).at(2));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '100');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(host.changes[4], gm36DelayRawForMs(600));
    await tester.pumpAndSettle();
    final values = tester.widgetList<SegmentText>(find.byType(SegmentText));
    expect(
      values.map((segment) => segment.text),
      contains('${gm36DelayMsForRaw(host.changes[4]!)}'),
    );
  });

  testWidgets(
    'Name tap selects and three second hold renames without opening menu',
    (tester) async {
      final host = _EditorHost();
      await host.open(tester);
      final name = find.byType(AmpDisplay).first;
      final gesture = await tester.startGesture(tester.getCenter(name));
      await tester.pump(const Duration(milliseconds: 2900));
      expect(find.byType(TextField), findsNothing);
      await tester.pump(const Duration(milliseconds: 101));
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Revised');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(host.name, 'Revised');
      expect(find.byType(PresetMenu), findsNothing);
      await tester.tap(name);
      await tester.pumpAndSettle();
      await tester.tap(find.text('4. PATCH 4'));
      await tester.pumpAndSettle();
      expect(host.slot, 3);
      await tester.tap(find.text('UP').first);
      await tester.pumpAndSettle();
      expect(host.slot, 3);
      await tester.tap(find.bySemanticsLabel('Preset D'));
      await tester.pumpAndSettle();
      expect(host.slot, 7);
    },
  );

  testWidgets('Keyboard steps gain and long Store is a single action', (
    tester,
  ) async {
    final host = _EditorHost();
    await host.open(tester);
    final dial = find.byKey(const ValueKey('cc-56'));
    Focus.of(
      tester.element(
        find.descendant(of: dial, matching: find.byType(Listener)).last,
      ),
    ).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(host.changes[56], gm36ByCc[56]!.initial + 1);
    final touch = await tester.startGesture(
      tester.getCenter(find.text('STORE')),
    );
    await tester.pump(const Duration(seconds: 3));
    await touch.up();
    expect(host.actions, [EditorAction.storeHold]);
  });

  testWidgets(
    'Armed bank browsing waits for a letter and cancellation clears the destination',
    (tester) async {
      final host = _EditorHost();
      await host.open(tester);
      Future<void> tap(String label) async {
        await tester.tap(find.text(label).first);
        await tester.pumpAndSettle();
      }

      await tap('STORE');
      await tap('UP');
      expect(host.slot, 0);
      await tap('STORE');
      expect(host.storing, isFalse);
      await tap('STORE');
      await tap('UP');
      await tap('UP');
      expect(host.slot, 0);
      await tester.tapAt(const Offset(446, 632)); // Held destination C, bank 3.
      await tester.pumpAndSettle();
      expect(host.slot, 10);
    },
  );

  testWidgets('Store ignores secondary buttons and canceled holds', (
    tester,
  ) async {
    final host = _EditorHost();
    await host.open(tester);
    final point = tester.getCenter(find.text('STORE'));
    final right = await tester.startGesture(
      point,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pump(const Duration(seconds: 4));
    await right.up();
    final drag = await tester.startGesture(point);
    await drag.moveBy(const Offset(100, 0));
    await tester.pump(const Duration(seconds: 4));
    await drag.up();
    final interrupted = await tester.startGesture(point);
    await tester.pump(const Duration(seconds: 2));
    await interrupted.cancel();
    await tester.pump(const Duration(seconds: 2));
    expect(host.actions, isEmpty);
  });

  testWidgets('Armed STORE consumes a hold or Shift+Enter once', (
    tester,
  ) async {
    final host = _EditorHost()..storing = true;
    await host.open(tester);
    await tester.tap(find.bySemanticsLabel('BANK UP'));
    await tester.pumpAndSettle();
    final store = find.byWidgetPredicate(
      (widget) => widget is AmpControl && widget.label == 'STORE',
    );
    final hold = await tester.startGesture(tester.getCenter(store));
    await tester.pump(const Duration(seconds: 3));
    await hold.up();
    await tester.pumpAndSettle();
    Future<void> shiftEnter() async {
      Focus.of(
        tester.element(
          find.descendant(of: store, matching: find.byType(Listener)).last,
        ),
      ).requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
    }

    await shiftEnter();
    expect(host.actions, isEmpty);
    expect(host.slot, 0);
    expect(find.bySemanticsLabel('Store to preset 5'), findsOneWidget);
    await tester.tap(store);
    await tester.pumpAndSettle();
    await shiftEnter();
    expect(host.actions, [EditorAction.store, EditorAction.storeHold]);
  });

  testWidgets('Keyboard browsing waits for Enter and can dismiss with Escape', (
    tester,
  ) async {
    final host = _EditorHost();
    await host.open(tester);
    Future<void> key(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    Future<void> open() async {
      await tester.tap(find.byType(AmpDisplay).first);
      await tester.pumpAndSettle();
    }

    await open();
    await key(LogicalKeyboardKey.end);
    expect(host.slot, 0);
    expect(find.text('128. PATCH 128'), findsOneWidget);
    await key(LogicalKeyboardKey.escape);
    expect(find.byType(PresetMenu), findsNothing);
    expect(host.slot, 0);
    await open();
    await key(LogicalKeyboardKey.end);
    await key(LogicalKeyboardKey.arrowUp);
    await key(LogicalKeyboardKey.enter);
    expect(host.slot, 126);
  });

  testWidgets(
    'Selector labels jump to a channel or effect without stepping through others',
    (tester) async {
      final host = _EditorHost();
      await host.open(tester);
      await tester.tap(find.text('ULTRA'));
      await tester.pumpAndSettle();
      expect(gm36ByCc[31]!.indexFor(host.changes[31]!), 3);
      await tester.tap(find.text('PH'));
      await tester.pumpAndSettle();
      expect(gm36ByCc[12]!.indexFor(host.changes[12]!), 2);
      await tester.tap(find.text('AMP'));
      expect(host.actions, [EditorAction.memory]);
    },
  );
}
