import 'package:material_ui/material_ui.dart';

import '../amp/gm36.dart';
import '../amp/parameters.dart';
import 'amp_editor.dart';
import 'amp_faceplate.dart';
import 'amp_help.dart';

export 'amp_editor.dart' show EditorAction;

/// The GM36 Remote layout shares the control grid and gestures with the Deluxe.
/// The host owns the active model, authorization and destination of each edit.
class Gm36Editor extends AmpEditor {
  const Gm36Editor({
    super.key,
    required super.values,
    required super.onChange,
    required super.slot,
    super.createTapClock,
    super.slotKnown,
    super.panelSlotHint,
    super.comparisonSlot,
    super.onCompareSlot,
    super.awaitingPanel,
    required super.names,
    required super.onSelect,
    super.onPanelSelect,
    required super.libraryName,
    required super.hardware,
    required super.onAction,
    super.onRename,
    super.editableName,
    super.onNativeLevel,
    super.onDelayTime,
    super.onReviewPower,
    super.initialShowValues,
    super.onShowValues,
    super.revertPreview,
    super.redo,
    super.onRevert,
    super.author,
    super.authors,
    super.onAuthor,
    super.globalEq,
    super.globalSoak,
    super.muted,
    super.comparing,
    super.storing,
    super.connected,
    super.changed,
    super.speakerConnected,
    super.delayMs,
    super.delayRaw8,
    super.rawValues,
  }) : super(faceplate: const _Gm36Faceplate());
}

/// Geometry and colors follow Apple listing 821492063, images 1 and 2.
/// The asterisk on the name display is interpreted as a local edit marker.
class _Gm36Faceplate extends AmpFaceplate {
  const _Gm36Faceplate();

  @override
  Map<int, AmpParameter> get controls => gm36ByCc;
  @override
  int delayValue(int ms) => gm36DelayRawForMs(ms);
  @override
  int delayTime(int raw) => gm36DelayMsForRaw(raw);

  @override
  Color get ink => const Color(0xff35aeda);
  @override
  Color get rule => const Color(0xff2597c6);
  @override
  Gradient get background => const LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Colors.black, Color(0xff00010d), Color(0xff010322)],
  );
  @override
  bool get bottomRules => false;
  @override
  bool get showJackAtRest => false;
  @override
  bool get showChangeMarker => true;
  @override
  bool get grainyDisplay => true;
  @override
  AmpHelpCopy get help => const AmpHelpCopy(
    transfer: 'Transfer the saved APP library to AMP. Review the backup and changed slots before confirming. GM36 hardware writes are in beta.',
    memory: 'APP edits your library. In AMP, Monitor keeps tone edits local. Live changes the sound. GLOBAL MUTE can affect the amp even with Live off.',
    store: 'Hold STORE for three seconds to save the current slot. To copy, tap STORE once, choose APP or AMP and select a destination. Tap STORE again or move a knob to cancel. Enable bypassed effects before saving to keep their levels.\n\nHover or hold REVERT to preview changes. Tap to undo, then REDO to reapply.',
    compare: 'Tap COMPARE to see saved values. Orange rings mark differences. Tap again to edit. Hold COMPARE to read and compare the connected bank.\n\nIf a stored AMP slot differs from its earlier backup, hold STORE with COMPARE off to copy the stored AMP tone to APP. With COMPARE on, review restoring the earlier tone to AMP.',
    settings: 'Choose MIDI and Live options here. Gray rings mark shared EQ controls. Normally each preset has its own Power Soak setting. The global option needs a firmware reply of 1.0 or later.',
  );
}
