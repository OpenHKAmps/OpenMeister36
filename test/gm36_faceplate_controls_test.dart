import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openmeister36/amp/gm36.dart';
import 'package:openmeister36/amp/parameters.dart' show nativeLevelFields;
import 'package:openmeister36/ui/amp_control.dart';
import 'package:openmeister36/ui/amp_display.dart';
import 'package:openmeister36/ui/amp_hardware.dart';
import 'package:openmeister36/ui/gm36_editor.dart';
import 'package:openmeister36/ui/preset_menu.dart';

Finder _cc(int id) => find.byKey(ValueKey('cc-$id'));
Finder _control(String label) => find.byWidgetPredicate(
  (widget) => widget is AmpControl && widget.label == label,
);

/// A synthetic host with a native APP buffer or a CC-only route.
class _Panel {
  final raw = <int, int>{
    for (final field in nativeLevelFields) field: 126,
    4: 106,
    12: 17,
    29: 1,
  };
  final native = <(int, int)>[];
  final controllers = <(int, int)>[];
  final actions = <EditorAction>[];
  final selections = <int>[];
  int slot = 2;
  bool comparing = false;
  bool storing = false;
  int reviews = 0;
  late StateSetter update;

  void setCode(int id, int code) => update(() {
    native.add((id, code));
    raw[id] = code;
  });

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1024, 748),
    bool ccOnly = false,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return Gm36Editor(
              hardware: ccOnly,
              libraryName: ccOnly ? 'AMP' : 'APP',
              names: List.filled(128, 'Empty preset'),
              editableName: '',
              slot: slot,
              comparing: comparing,
              storing: storing,
              speakerConnected: true,
              changed: const {56, 30, 54},
              values: {...gm36DefaultValues, ...gm36SysexToCc(raw)},
              rawValues: {...raw},
              onChange: (id, value) => update(() {
                controllers.add((id, value));
                raw.addAll(gm36CcToSysex({id: value}, original: raw));
              }),
              onDelayTime: ccOnly ? null : (code) => setCode(4, code),
              onNativeLevel: ccOnly ? null : setCode,
              onReviewPower: ccOnly ? () => reviews++ : null,
              onRevert: () => fail('Unexpected Revert'),
              onRename: (_) => fail('Unexpected rename'),
              onAction: (action) => update(() {
                actions.add(action);
                if (action == EditorAction.store) storing = !storing;
              }),
              onSelect: (next) => update(() {
                selections.add(next);
                slot = next;
              }),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('BANK previews wrap without recalling or storing a GM36 tone', (
    tester,
  ) async {
    final panel = _Panel();
    await panel.open(tester);
    Future<void> tap(String label) async {
      await tester.tap(_control(label));
      await tester.pumpAndSettle();
    }

    String state() => tester.semantics.find(_control('Preset C')).value;
    await tap('BANK DOWN');
    expect(state(), 'Pending, bank 32');
    expect(tester.widget<AmpDisplay>(find.byType(AmpDisplay).first).number, 3);
    final hold = await tester.startGesture(tester.getCenter(_control('STORE')));
    await tester.pump(const Duration(seconds: 3));
    await hold.up();
    await tester.pumpAndSettle();
    expect(panel.actions, isEmpty);
    expect(panel.selections, isEmpty);
    await tap('Preset name');
    expect(tester.widget<PresetMenu>(find.byType(PresetMenu)).slot, 126);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(state(), 'Selected');
    await tap('BANK DOWN');
    await tap('Preset D');
    await tap('PRESET UP');
    await tap('PRESET DOWN');
    await tap('BANK UP');
    await tap('PRESET DOWN');
    expect(panel.selections, [127, 0, 127, 2]);
    expect(state(), 'Selected');
    await tap('BANK UP');
    await tap('STORE');
    expect(find.bySemanticsLabel('Store to preset 3'), findsOneWidget);
    await tap('PRESET DOWN');
    expect(find.bySemanticsLabel('Store to preset 2'), findsOneWidget);
    await tap('STORE');
    expect(panel.slot, 2);
    expect(state(), 'Selected');
  });

  testWidgets('All 13 GM36 dials reset independently on double-tap', (
    tester,
  ) async {
    final panel = _Panel();
    await panel.open(tester);
    const ids = {1, 4, 21, 22, 23, 24, 25, 26, 27, 28, 29, 56, 57};
    expect(
      tester
          .widgetList<AmpControl>(find.byType(AmpControl))
          .where((control) => control.onReset != null)
          .map((control) => control.key),
      unorderedEquals(ids.map((id) => ValueKey('cc-$id'))),
    );
    for (final id in ids) {
      final edits = id == 26 ? panel.controllers : panel.native;
      final count = edits.length;
      await tester.tap(_cc(id));
      await tester.pump(const Duration(milliseconds: 80));
      expect(edits, hasLength(count));
      await tester.tap(_cc(id));
      await tester.pump();
      expect(edits, hasLength(count + 1));
      expect(edits.last, (id, 0));
    }
    // Let Flutter's last double-tap debounce timer expire before teardown.
    await tester.pump(kDoubleTapTimeout);
    expect(tester.widget<AmpControl>(_cc(4)).value, '51 ms');
    expect(panel.actions, isEmpty);
  });

  for (final ccOnly in [false, true]) {
    testWidgets(
      'Home and step input preserve GM36 resolution (CC only $ccOnly)',
      (tester) async {
        final panel = _Panel();
        await panel.open(tester, ccOnly: ccOnly);
        final gain = _cc(56);
        Focus.of(
          tester.element(
            find.descendant(of: gain, matching: find.byType(Listener)).last,
          ),
        ).requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.home);
        await tester.pump();
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: tester.getCenter(_cc(4)),
            scrollDelta: const Offset(0, -1),
          ),
        );
        await tester.pump();
        tester.semantics.increase(find.semantics.byLabel('Mod speed'));
        await tester.pump();
        expect(panel.native, ccOnly ? isEmpty : [(56, 127), (56, 0), (4, 107)]);
        expect(panel.controllers, [
          if (ccOnly) ...[(56, 64), (56, 0), (4, 54)],
          (26, 36),
        ]);
        expect(tester.widget<AmpControl>(_cc(26)).value, '29%');
        if (!ccOnly) {
          expect(tester.semantics.find(_cc(29)).value, '0.4%, 1 of 255');
          expect(
            tester.semantics.find(_cc(29)).decreasedValue,
            '0.0%, 0 of 255',
          );
        }
      },
    );
  }

  for (final size in [const Size(1024, 748), const Size(390, 844)]) {
    testWidgets('Stored GM36 values remain readable and inert at $size', (
      tester,
    ) async {
      final panel = _Panel()..comparing = true;
      await panel.open(tester, size: size, ccOnly: true);
      for (final target in [
        for (final id in [...nativeLevelFields, 4, 26, 12, 31, 30]) _cc(id),
        for (final label in [
          'BOOST',
          'NOISE GATE',
          'FX LOOP',
          'MODULATION',
          'DELAY',
          'REVERB',
          'Speaker off',
          'TAP TEMPO',
          'Beats per minute',
          'REVERT',
        ])
          _control(label),
      ]) {
        final control = tester.widget<AmpControl>(target);
        expect(
          [
            control.onTap,
            control.onHold,
            control.onReset,
            control.onAdjust,
            control.onDrag,
            control.onDragEnd,
            control.stepDescription,
          ],
          everyElement(isNull),
          reason: control.label,
        );
        expect(
          find.descendant(of: target, matching: find.byType(CallbackShortcuts)),
          findsNothing,
        );
      }
      final data = tester.semantics.find(_cc(56)).getSemanticsData();
      expect(data.value, '49%');
      for (final action in [
        SemanticsAction.tap,
        SemanticsAction.increase,
        SemanticsAction.decrease,
        SemanticsAction.customAction,
      ]) {
        expect(data.hasAction(action), isFalse);
      }
      final gainCap = tester
          .widgetList<CustomPaint>(
            find.descendant(of: _cc(56), matching: find.byType(CustomPaint)),
          )
          .map((widget) => widget.painter)
          .whereType<AmpHardware>()
          .single;
      expect(gainCap.changed, isTrue);
      expect(tester.widget<AmpControl>(_control('Speaker off')).value, 'On');
      expect(tester.widget<AmpControl>(_control('Preset name')).onHold, isNull);
      if (size.width > 400) {
        for (final label in ['18 W', '36 W', 'ULTRA', 'PH']) {
          await tester.tapAt(tester.getCenter(find.text(label)));
        }
        for (final label in [
          'Memory selector',
          'Preset B',
          'STORE',
          'GLOBAL MUTE',
          'COMPARE',
        ]) {
          await tester.tap(_control(label));
        }
        expect(panel.selections, [1]);
        expect(panel.actions, [
          EditorAction.memory,
          EditorAction.store,
          EditorAction.mute,
          EditorAction.compare,
        ]);
      }
      expect(panel.reviews, 0);
      expect(panel.native, isEmpty);
      expect(panel.controllers, isEmpty);
    });
  }

  testWidgets('Old gestures and typed BPM expire across a Compare round trip', (
    tester,
  ) async {
    final panel = _Panel();
    await panel.open(tester);
    final old = tester.widget<AmpControl>(_cc(56));
    await tester.tap(_control('Beats per minute'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '120');
    for (final comparing in [true, false]) {
      panel.update(() => panel.comparing = comparing);
      await tester.pump();
      old.onAdjust!(1);
      old.onDrag!(30);
      old.onReset!();
    }
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(panel.native, isEmpty);
    expect(panel.controllers, isEmpty);
    tester.widget<AmpControl>(_cc(56)).onAdjust!(1);
    expect(panel.native, [(56, 127)]);
  });

  testWidgets('An unnamed APP tone opens with an empty editable title', (
    tester,
  ) async {
    await _Panel().open(tester);
    final lcd = tester.widget<AmpControl>(_control('Preset name'));
    expect(lcd.value, 'Empty preset');
    lcd.onHold!();
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });
}
