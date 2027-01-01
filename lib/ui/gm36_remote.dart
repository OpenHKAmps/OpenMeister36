import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:material_ui/material_ui.dart';

import '../amp/gm36.dart';
import '../app_version.dart';
import '../protocol/transfer.dart';
import '../session/gm36_session.dart';
import '../library/gm36.dart';
import '../library/gm36_amp_labels.dart';
import '../library/gm36_comparison.dart';
import '../session/gm36_workstation.dart';
import 'midi_access.dart';
import '../storage/display_preferences.dart';
import '../storage/gm36_incoming.dart';
import 'gm36_comparison.dart';
import 'gm36_editor.dart';
import 'gm36_guide.dart';
import 'gm36_library.dart';
import 'gm36_transfer_history.dart';
import 'amp_defaults.dart';
import 'connection.dart';
import 'connection_bar.dart';
import 'pedal_panel.dart';
import 'settings_popover.dart';
import 'setting_help.dart';
import 'wordmark.dart';

part 'gm36_device_dialogs.dart';

class Gm36Remote extends StatefulWidget {
  const Gm36Remote({super.key, required this.studio, this.preferences});
  final DisplayPreferences? preferences;
  final Gm36Workstation studio;
  @override
  State<Gm36Remote> createState() => _RemoteState();
}

List<String> _names(Gm36Library library) => [
  for (final p in library.presets) p.displayName,
];

class _RemoteState extends State<Gm36Remote> {
  final _incoming = Gm36Incoming();
  static final _unread = List<Gm36AmpLabel>.generate(
    128,
    Gm36AmpLabels.fallback,
    growable: false,
  );
  Gm36AmpLabels? _labels;
  Map<int, Map<int, int>>? _namedBank;
  List<Gm36AmpLabel> _slotLabels = const [];

  void _clearLabels() {
    _labels = null;
    _namedBank = null;
    _slotLabels = const [];
  }

  void _catalogChanged() => setState(_clearLabels);

  /// Match immutable stored records, never the live edit buffer. Reuse the
  /// index while controls move and invalidate it when catalog titles change.
  List<Gm36AmpLabel> _ampTitles() {
    final amp = studio.amp;
    final bank = amp.rawBank;
    if (!amp.connected ||
        amp.awaitingRecovery ||
        amp.recoveredDraft ||
        amp.error != null ||
        (!amp.simulated && !studio.midi.verifiedModel) ||
        bank.length != 128) {
      _namedBank = null;
      _slotLabels = const [];
      return _unread;
    }
    final labels = _labels ??= Gm36AmpLabels(
      active: studio.catalog.library,
      references: studio.catalog.references,
    );
    if (!identical(_namedBank, bank)) {
      _slotLabels = List.generate(128, (i) => labels.forSlot(i, bank[i]));
      _namedBank = bank;
    }
    final prior = studio.comparing ? studio.previous : null;
    if (prior == null) return _slotLabels;
    return List.of(_slotLabels)
      ..[studio.slot] = labels.forSlot(studio.slot, prior.toSysex());
  }

  bool _auditionPending = false;
  bool _outputPending = false;
  Gm36Workstation get studio => widget.studio;
  @override
  void initState() {
    super.initState();
    studio.catalog.addListener(_catalogChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _incoming.start(studio.catalog, _notice);
      if (mounted && studio.catalog.warnings.isNotEmpty) {
        _notice(studio.catalog.warnings.join('\n'));
      }
    });
  }

  @override
  void didUpdateWidget(Gm36Remote oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.studio.catalog, studio.catalog)) return;
    oldWidget.studio.catalog.removeListener(_catalogChanged);
    studio.catalog.addListener(_catalogChanged);
    _clearLabels();
  }

  @override
  void dispose() {
    studio.catalog.removeListener(_catalogChanged);
    _incoming.dispose();
    studio.dispose();
    super.dispose();
  }

  void _notice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> _guard(FutureOr<void> Function() operation) async {
    try {
      await operation();
      return true;
    } catch (e) {
      _notice('$e');
      return false;
    }
  }

  String get _ampControlStatus {
    final midi = studio.midi;
    final issue = midi.accessIssue;
    if (!studio.amp.connected && issue != null) {
      return '${issue.message}. ${issue.detail}';
    }
    if (!midi.connected) return 'Disconnected. Select Connect amp.';
    if (!midi.canCheckIdentity) {
      return 'Monitor only on this route. Select the same wired MIDI interface for input and output.';
    }
    if (studio.amp.foregroundReading) return 'Waiting for the amp to reply.';
    if (studio.amp.config?.midiLearn == true) {
      return 'Turn off MIDI Learn on the amplifier.';
    }
    if (studio.amp.recoveredDraft) {
      return 'Save your local draft before reading the current tone.';
    }
    final reason = !midi.verifiedModel
        ? 'GM36 has not confirmed both tone and settings.'
        : 'Current amp tone unavailable.';
    return '$reason Try Global Settings → Read current tone.';
  }

  Future<void> _library() async {
    if (studio.amp.live) studio.amp.disableLive();
    final catalog = studio.catalog;
    final before = catalog.refAt(catalog.index);
    final slot = await Navigator.push<int>(
      context,
      MaterialPageRoute(
        builder: (_) => Gm36LibraryScreen(
          catalog: catalog,
          appSlot: studio.app.slot,
          hasPendingEdits: studio.hasPendingAppEdits,
          fromAmp: studio.hardware,
        ),
      ),
    );
    if (!mounted) return;
    final after = catalog.refAt(catalog.index);
    // A bank rename preserves its contents. Returning to the same memory
    // must not reset an unsaved tone, including its Revert and Redo state.
    if (before.key != after.key ||
        before.toneRevision != after.toneRevision ||
        (slot != null && slot != studio.app.slot)) {
      studio.openLibrary(slot);
    } else if (slot != null && studio.hardware) {
      studio.switchMemory();
    }
  }

  bool _findingAmp = false;

  /// Request browser MIDI access only on a user gesture. Never probe a list
  /// of devices or silently replace an existing or reconnecting route.
  Future<void> _connectAmp() async {
    final midi = studio.midi;
    if (_findingAmp) return;
    if (studio.amp.connected || midi.inputId != null || midi.wmiHost != null) {
      await _connection();
      return;
    }
    setState(() => _findingAmp = true);
    final revision = midi.routeRevision;
    try {
      await midi.refresh();
      if (!mounted ||
          midi.accessIssue != null ||
          ModalRoute.of(context)?.isCurrent != true ||
          revision != midi.routeRevision ||
          studio.amp.connected) {
        return;
      }
      final port = midi.quickConnectPort;
      if (port == null) {
        if (midi.ports.isEmpty && midi.error == null) {
          _notice('No MIDI devices found. Check the USB interface.');
        } else {
          await _connection();
        }
        return;
      }
      await midi.connect(port.id, port.id);
      if (mounted && !midi.connected) await _connection();
    } finally {
      if (mounted) setState(() => _findingAmp = false);
    }
  }

  Future<void> _connection() async {
    await showDialog<void>(
      context: context,
      builder: (dialog) {
        void change(bool simulate) {
          Navigator.pop(dialog);
          _guard(() => studio.connection(simulate));
        }

        return AlertDialog(
          title: const SettingLabel('MIDI connection', SettingHelp.connection),
          scrollable: true,
          content: SizedBox(
            width: 430,
            child: ConnectionPanel(
              transport: studio.midi,
              onRetry: studio.retryConnection,
              simulated: studio.amp.simulated,
              onSimulate: () => change(true),
              onDisconnect: () => change(false),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Widget _settingsGroup(String? heading, List<Widget> rows) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (heading != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Text(
                heading,
                style: const TextStyle(
                  color: Color(0xff456481),
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                  letterSpacing: 1,
                ),
              ),
            ),
          ...rows,
        ],
      ),
    ),
  );

  Future<void> _settings() async {
    final amp = studio.amp;
    final size = MediaQuery.sizeOf(context);
    if (size.width >= 740 &&
        size.height >= 510 &&
        MediaQuery.textScalerOf(context).scale(17) <= 17 &&
        !amp.connected) {
      final choice = await showDialog<String>(
        context: context,
        barrierColor: const Color(0x08000000),
        builder: (_) => SettingsPopover(studio: studio),
      );
      if (!mounted) return;
      setState(() {});
      if (choice != 'more') return;
    }
    final outcome = await showDialog<String>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, update) {
          return ListenableBuilder(
            listenable: studio,
            builder: (dialog, _) {
              Future<void> read(Future<void> Function() request) async {
                if (amp.pendingHeartbeat != null) {
                  await studio.waitForHeartbeat();
                  if (!dialog.mounted) return;
                }
                await request();
              }

              final physical = amp.connected && !amp.simulated;
              final midi = studio.midi;
              final cfg = physical ? amp.config : null;
              final identity = midi.verifiedIdentity;
              final requiredChannel = midi.liveChannelMismatch(amp.channel);
              final canSetPower = midi.allowsPower || midi.allowsSpeakerOff;
              final canReview =
                  midi.allowsSetup &&
                  cfg != null &&
                  amp.panelCurrent &&
                  !amp.foregroundBusy &&
                  !studio.storeBlocked;
              return Theme(
                data: ThemeData.light().copyWith(
                  colorScheme: ColorScheme.fromSeed(
                    seedColor: const Color(0xff006ad4),
                  ),
                ),
                child: Dialog(
                  // Refresh revokes Live and briefly hides identity-dependent
                  // actions. Keep the header and read buttons under the pointer.
                  alignment: physical ? Alignment.topCenter : null,
                  insetPadding: const EdgeInsets.all(12),
                  backgroundColor: const Color(0xfff2f2f7),
                  child: SizedBox(
                    width: 460,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ListTile(
                          title: const Text(
                            'Global Settings',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 19,
                            ),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.close),
                            tooltip: 'Close settings',
                            onPressed: () => Navigator.pop(dialog),
                          ),
                        ),
                        Flexible(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _settingsGroup(null, [
                                  ListTile(
                                    leading: Icon(
                                      Icons.circle,
                                      size: 12,
                                      color: midi.verifiedModel
                                          ? const Color(0xff00855b)
                                          : physical
                                          ? const Color(0xffac6100)
                                          : Colors.blueGrey,
                                    ),
                                    title: const SettingLabel(
                                      'MIDI connection',
                                      SettingHelp.connection,
                                    ),
                                    subtitle: Text(
                                      amp.simulated
                                          ? 'Simulator'
                                          : physical
                                          ? !midi.verifiedModel
                                                ? 'MIDI open · Amp unconfirmed'
                                                : 'GrandMeister 36'
                                          : 'Offline',
                                    ),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () =>
                                        Navigator.pop(dialog, 'connect'),
                                  ),
                                  if (physical) ...[
                                    if (identity != null)
                                      ListTile(
                                        title: const Text('Firmware'),
                                        trailing: Text(
                                          identity.firmware ??
                                              identity.version.join('.'),
                                        ),
                                      ),
                                    if (midi.canCheckIdentity &&
                                        !midi.verifiedModel)
                                      const ListTile(
                                        title: Text(
                                          'Waiting for GM36 tone and settings',
                                        ),
                                      ),
                                    if (midi.allowsLive && !amp.panelCurrent)
                                      const ListTile(
                                        title: Text(
                                          'Read current tone before live editing.',
                                        ),
                                      ),
                                    if (studio.storeBlocked)
                                      const ListTile(
                                        title: Text(
                                          'Store or MIDI Learn signal active. Live edits blocked.',
                                        ),
                                      ),
                                    if (!midi.allowsLive)
                                      ListTile(
                                        title: const SettingLabel(
                                          'Monitor only',
                                          SettingHelp.monitor,
                                        ),
                                        subtitle: Text(_ampControlStatus),
                                      )
                                    else
                                      SwitchListTile.adaptive(
                                        title: const SettingLabel(
                                          'Live edits',
                                          SettingHelp.live,
                                        ),
                                        subtitle: Text(
                                          requiredChannel != null
                                              ? 'Set APP MIDI channel to $requiredChannel to match the amp. AMP Omni is off.'
                                              : !studio.hardware
                                              ? 'Select AMP to enable Live edits.'
                                              : studio.comparing
                                              ? 'Leave Compare to enable Live edits.'
                                              : studio.storing
                                              ? 'Finish or cancel Store before enabling Live edits.'
                                              : amp.hasLocalDraft &&
                                                    amp.panelCurrent
                                              ? 'Live returns to the amp tone and discards unsent Monitor edits. Turn down Master first.'
                                              : 'GM36 beta. Turn down Master and check that Store is off. Edits change the amp sound and volume.',
                                        ),
                                        value: amp.live,
                                        onChanged:
                                            !amp.live &&
                                                (requiredChannel != null ||
                                                    !studio.hardware ||
                                                    studio.comparing ||
                                                    studio.storing ||
                                                    studio.storeBlocked ||
                                                    !amp.panelCurrent ||
                                                    amp.foregroundBusy)
                                            ? null
                                            : (v) => _guard(() async {
                                                if (v) {
                                                  if (amp.pendingHeartbeat !=
                                                      null) {
                                                    await studio
                                                        .waitForHeartbeat();
                                                    if (!dialog.mounted) return;
                                                  }
                                                  studio.enableLive();
                                                } else {
                                                  amp.disableLive();
                                                }
                                              }),
                                      ),
                                    Wrap(
                                      alignment: WrapAlignment.spaceEvenly,
                                      children: [
                                        TextButton(
                                          onPressed: amp.foregroundBusy
                                              ? null
                                              : () => _guard(
                                                  () => read(amp.requestConfig),
                                                ),
                                          child: const Text(
                                            'Read amp settings',
                                          ),
                                        ),
                                        TextButton(
                                          onPressed: amp.foregroundBusy
                                              ? null
                                              : () => _guard(
                                                  studio.readCurrentTone,
                                                ),
                                          child: const Text(
                                            'Read current tone',
                                          ),
                                        ),
                                      ],
                                    ),
                                    Wrap(
                                      alignment: WrapAlignment.spaceEvenly,
                                      children: [
                                        TextButton(
                                          onPressed:
                                              amp.foregroundBusy ||
                                                  studio.storeBlocked
                                              ? null
                                              : () => _guard(
                                                  () => read(amp.requestBank),
                                                ),
                                          child: const Text('Read GM36 bank'),
                                        ),
                                        if (amp.bankDump != null)
                                          TextButton(
                                            onPressed: amp.foregroundBusy
                                                ? null
                                                : () => Navigator.pop(
                                                    dialog,
                                                    'compare',
                                                  ),
                                            child: const Text(
                                              'Compare stored bank with APP',
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (cfg != null)
                                      ListTile(
                                        title: Text(
                                          'AMP MIDI ${cfg.midiChannel} · Omni ${cfg.omni ? "on" : "off"}',
                                        ),
                                        subtitle: Text(
                                          cfg.midiLearn
                                              ? 'MIDI Learn is active. Writes blocked.'
                                              : 'Global Mute ${cfg.globalMute ? "on" : "off"}',
                                        ),
                                      ),
                                    if (amp.error case final error?)
                                      ListTile(title: Text(error)),
                                  ],
                                ]),
                                _settingsGroup('APP MIDI', [
                                  SwitchListTile.adaptive(
                                    title: SettingHelp.appOmni.label,
                                    subtitle: Text(
                                      amp.omni
                                          ? 'Receive on all 16 channels.'
                                          : 'Receive on channel ${amp.channel} only.',
                                    ),
                                    value: amp.omni,
                                    onChanged: (v) => amp.omni = v,
                                  ),
                                  ListTile(
                                    title: SettingLabel(
                                      physical
                                          ? 'APP MIDI channel'
                                          : 'MIDI channel',
                                      SettingHelp.appChannel,
                                    ),
                                    subtitle: const Text(
                                      'Send on this channel.',
                                    ),
                                    trailing: DropdownButton<int>(
                                      value: amp.channel,
                                      items: [
                                        for (var n = 1; n <= 16; n++)
                                          DropdownMenuItem(
                                            value: n,
                                            child: Text('$n'),
                                          ),
                                      ],
                                      onChanged: (n) => amp.channel = n!,
                                    ),
                                  ),
                                ]),
                                _settingsGroup(physical ? 'AMPLIFIER' : 'APP ONLY', [
                                  if (physical &&
                                      cfg == null &&
                                      amp.readingSettings &&
                                      amp.foregroundReading)
                                    const ListTile(
                                      title: Text('Reading amp settings…'),
                                    )
                                  else if (physical && cfg == null)
                                    const ListTile(
                                      title: Text('AMP global EQ unknown'),
                                      subtitle: Text(
                                        'Read amp settings to display them.',
                                      ),
                                    )
                                  else ...[
                                    SwitchListTile.adaptive(
                                      title: physical
                                          ? SettingHelp.eq.label
                                          : SettingHelp.appEq.label,
                                      value: cfg?.globalEq ?? studio.globalEq,
                                      onChanged: physical
                                          ? canReview
                                                ? (v) => Navigator.pop(
                                                    dialog,
                                                    v ? 'eq-on' : 'eq-off',
                                                  )
                                                : null
                                          : (v) => update(
                                              () => studio.globalEq = v,
                                            ),
                                    ),
                                    if (physical &&
                                        identity?.supportsGlobalSoak == true)
                                      SwitchListTile.adaptive(
                                        title: SettingHelp.globalSoak.label,
                                        value: cfg!.globalSoak,
                                        onChanged: canReview && midi.allowsPower
                                            ? (v) => Navigator.pop(
                                                dialog,
                                                v ? 'soak-on' : 'soak-off',
                                              )
                                            : null,
                                      ),
                                    if (physical)
                                      ListTile(
                                        title: const SettingLabel(
                                          'Speaker jack',
                                          SettingHelp.speaker,
                                        ),
                                        subtitle: Text(
                                          !cfg!.speakerConnected
                                              ? 'No jack signal. Keep Speaker Off without a cabinet.'
                                              : midi.needsOutputCheck
                                              ? 'Jack status changed. Read the current tone to check output power.'
                                              : 'Plug signal present. Check the cabinet connection before changing power.',
                                        ),
                                      ),
                                    if (physical)
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: TextButton.icon(
                                          icon: const Icon(Icons.refresh),
                                          label: Text(
                                            amp.readingSettings &&
                                                    amp.foregroundReading
                                                ? 'Checking speaker jack…'
                                                : 'Recheck speaker jack',
                                          ),
                                          onPressed:
                                              amp.foregroundBusy ||
                                                  studio.storeBlocked
                                              ? null
                                              : () => _guard(
                                                  () => read(amp.requestConfig),
                                                ),
                                        ),
                                      ),
                                  ],
                                  if (amp.connected)
                                    ListTile(
                                      title: const Text('Expression pedals'),
                                      onTap: () =>
                                          Navigator.pop(dialog, 'pedals'),
                                    ),
                                  if (amp.simulated ||
                                      (amp.canAudition && midi.allowsAudition))
                                    TextButton(
                                      onPressed: amp.foregroundBusy
                                          ? null
                                          : () => Navigator.pop(
                                              dialog,
                                              'audition',
                                            ),
                                      child: Text(
                                        'Audition APP slot ${studio.app.slot + 1}',
                                      ),
                                    ),
                                  if (physical) ...[
                                    if (midi.allowsSetup)
                                      ListTile(
                                        title: const Text(
                                          'Edit amplifier settings',
                                        ),
                                        subtitle: !amp.panelCurrent
                                            ? const Text(
                                                'Read the current tone first.',
                                              )
                                            : null,
                                        onTap:
                                            amp.foregroundBusy ||
                                                !amp.panelCurrent ||
                                                studio.storeBlocked
                                            ? null
                                            : () => Navigator.pop(
                                                dialog,
                                                'configure',
                                              ),
                                      ),
                                    // Cached settings can keep the row visible,
                                    // but only fresh transport evidence unlocks it.
                                    if (canSetPower ||
                                        (midi.allowsSetup && cfg != null))
                                      ListTile(
                                        enabled: canSetPower,
                                        title: const Text(
                                          'Set amplifier Power Soak',
                                        ),
                                        subtitle: !amp.panelCurrent
                                            ? const Text(
                                                'Read the current tone first.',
                                              )
                                            : canSetPower && !midi.allowsPower
                                            ? const Text(
                                                'Speaker Off only. No speaker jack signal reported.',
                                              )
                                            : null,
                                        onTap:
                                            !canSetPower ||
                                                amp.foregroundBusy ||
                                                !amp.panelCurrent ||
                                                studio.storeBlocked ||
                                                studio.storing ||
                                                studio.comparing ||
                                                _outputPending
                                            ? null
                                            : () => Navigator.pop(
                                                dialog,
                                                'power',
                                              ),
                                      ),
                                    ListTile(
                                      title: const Text('Transfer history'),
                                      onTap: () =>
                                          Navigator.pop(dialog, 'history'),
                                    ),
                                  ],
                                ]),
                                _settingsGroup(null, [
                                  TextButton(
                                    onPressed: () => update(() {
                                      amp.channel = 1;
                                      amp.omni = false;
                                      amp.disableLive();
                                      studio.globalEq = false;
                                    }),
                                    child: Text(
                                      physical
                                          ? 'Reset APP defaults'
                                          : 'Default',
                                      style: const TextStyle(color: Colors.red),
                                    ),
                                  ),
                                  ListTile(
                                    title: const Text('Version'),
                                    subtitle: const Text(appVersion),
                                    onTap: () => showLicensePage(
                                      context: dialog,
                                      applicationName: 'OpenMeister 36',
                                      applicationVersion: appVersion,
                                    ),
                                  ),
                                ]),
                                if (MediaQuery.sizeOf(context).width < 720)
                                  const ColoredBox(
                                    color: Color(0xff101b2b),
                                    child: Padding(
                                      padding: EdgeInsets.all(10),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: MeisterWordmark(),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
    if (!mounted) return;
    setState(() {});
    if (outcome == 'pedals') {
      final choice = await showDialog<({int cc, int value})>(
        context: context,
        builder: (_) => ListenableBuilder(
          listenable: studio.midi,
          builder: (_, _) =>
              PedalPanel(amp: amp, allowSend: studio.midi.allowsPedals),
        ),
      );
      if (choice == null || !mounted) return;
      if (amp.pendingHeartbeat != null) {
        await studio.waitForHeartbeat();
        if (!mounted) return;
      }
      final label = gm36ByCc[choice.cc]!.label;
      return _command(
        amp.preparePedal(choice.cc, choice.value),
        'PEDAL ${choice.value}',
        'Send $label (CC ${choice.cc}) at ${choice.value} of 127 on channel ${amp.channel}. This changes the sounding tone. $pedalWarning',
        power: false,
      );
    }
    if (outcome == 'history') return showTransferHistory(context, studio);
    if (outcome == 'compare') return _compareBanks();
    if (outcome == 'eq-on' || outcome == 'eq-off') {
      return _reviewGlobal(enabled: outcome == 'eq-on');
    }
    if (outcome == 'soak-on' || outcome == 'soak-off') {
      return _reviewGlobal(enabled: outcome == 'soak-on', soak: true);
    }
    if (outcome == 'configure') return _configureAmp();
    if (outcome == 'power') return _reviewOutput();
    if (outcome == 'connect') await _connection();
    if (outcome == 'audition' && mounted) {
      if (amp.simulated) {
        await amp.audition(
          studio.app.values,
          raw: studio.app.rawValues,
          globalEq: studio.globalEq,
        );
      } else {
        final target = studio.midi.verifiedIdentity;
        final route = studio.midi.routeRevision;
        final tone = studio.app.values;
        final native = studio.app.rawValues;
        final accepted = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('Audition the APP tone?'),
            content: const Text(
              'This changes the current sound and channel volume. Turn down Master first. No presets or power settings will be written.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Audition'),
              ),
            ],
          ),
        );
        if (!mounted || accepted != true) return;
        if (amp.pendingHeartbeat != null) {
          await studio.waitForHeartbeat();
          if (!mounted) return;
        }
        void checkRoute() {
          if (!mounted ||
              !studio.midi.allowsAudition ||
              !identical(target, studio.midi.verifiedIdentity) ||
              route != studio.midi.routeRevision ||
              !amp.canAudition) {
            throw StateError('AMP changed. Review the audition again.');
          }
        }

        // Audition skips the two power EQ controls in global mode. Never
        // decide that from a configuration cached before the confirmation.
        setState(() => _auditionPending = true);
        try {
          checkRoute();
          await amp.requestConfig();
          checkRoute();
          if (amp.error != null || amp.config == null) {
            throw StateError('Read full AMP settings before auditioning.');
          }
          await amp.audition(tone, raw: native);
          if (mounted &&
              amp.error == null &&
              amp.panelCurrent &&
              route == studio.midi.routeRevision) {
            await amp.requestConfig();
          }
          if (amp.error != null) throw StateError(amp.error!);
        } finally {
          if (mounted) setState(() => _auditionPending = false);
        }
      }
      if (!studio.hardware) studio.switchMemory();
    }
  }

  Future<void> _compareBanks() async {
    final amp = studio.amp;
    if (!amp.connected) {
      await compareGm36Libraries(context, studio.catalog);
      return;
    }
    if (amp.bankDump == null) {
      _notice('Use Read GM36 bank in Global Settings before comparing.');
      return;
    }
    final report = Gm36Comparison(
      before: amp.simulated ? 'Simulator' : 'AMP snapshot',
      after: studio.catalog.library.name,
      sourceDump: amp.bankDump,
      target: studio.catalog.library,
      targetDump: studio.catalog.dump,
    );
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => Gm36ComparisonScreen(report: report)),
    );
  }

  Future<void> _transfer({bool compareOnly = false}) async {
    final amp = studio.amp;
    if (!amp.connected) {
      if (compareOnly) return _compareBanks();
      return _connection();
    }
    if (!amp.simulated) return _review(compareOnly: compareOnly);
    if (amp.busy) throw StateError('Wait for the current MIDI read.');
    await amp.requestBank();
    if (!mounted) return;
    if (amp.error != null) throw StateError(amp.error!);
    if (compareOnly) return _compareBanks();
    final source = studio.catalog.library;
    final dump = studio.transferData;
    final differences = amp.compare(dump);
    if (differences.isEmpty) return _compareBanks();
    final generation = amp.routeGeneration;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Replace simulator bank?'),
        scrollable: true,
        content: Text(
          'Transfer “${source.name}” to Simulator. ${differences.length} of 128 slots differ. Unsaved simulator edits will be lost.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: _compareBanks,
            child: const Text('Review individual changes'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Transfer'),
          ),
        ],
      ),
    );
    if (!mounted || accepted != true) return;
    if (!amp.simulated ||
        generation != amp.routeGeneration ||
        source != studio.catalog.library) {
      throw StateError('Source or simulator changed. Review again.');
    }
    amp.restore(dump);
    await amp.requestBank();
    if (!mounted || generation != amp.routeGeneration) return;
    if (amp.error != null || !listEquals(amp.bankDump, dump)) {
      throw StateError('Simulator readback mismatch.');
    }
    if (!studio.hardware) studio.switchMemory();
    studio.select(amp.slot);
    _notice('Simulator restored and compared all 128 slots.');
  }

  /// A new bank can arrive while the dialog is visible. Bind approval to
  /// the exact stored tone and destination the player was shown.
  Future<void> _reviewChangedSlot() async {
    final target = studio.slot;
    final restore = studio.comparing;
    if (restore && !studio.amp.simulated) {
      return _review(destination: target);
    }
    final prior = studio.previous;
    final generation = studio.amp.routeGeneration;
    final stored = studio.amp.rawBank[target];
    final destination = studio.catalog.refAt(studio.catalog.index);
    final slot = target + 1;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(
          restore
              ? 'Restore previous backup to simulator?'
              : 'Copy stored AMP tone to APP?',
        ),
        content: Text(
          restore
              ? 'Replace simulator slot $slot with the same slot from the previous backup.'
              : 'Replace slot $slot in “${destination.library.name}” with stored '
                    'AMP slot $slot. The app will back up the library first. '
                    'Unsaved amp edits are excluded.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    final current = studio.catalog.refAt(studio.catalog.index);
    if (generation != studio.amp.routeGeneration ||
        target != studio.slot ||
        restore != studio.comparing ||
        studio.storing ||
        !identical(prior, studio.previous) ||
        !mapEquals(stored, studio.amp.rawBank[target]) ||
        (!restore &&
            (destination.key != current.key ||
                !identical(destination.library, current.library)))) {
      throw StateError('Selection changed. Compare again.');
    }
    await studio.resolveDrift();
    _notice('Slot $slot synchronized.');
  }

  Future<void> _action(
    EditorAction action, {
    required bool displayedMute,
  }) async {
    if (_auditionPending || studio.amp.auditioning) return;
    switch (action) {
      case EditorAction.info:
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const Gm36Guide()),
        );
      case EditorAction.settings:
        await _settings();
      case EditorAction.library:
        await _library();
      case EditorAction.backup:
        if (studio.hardware && !studio.amp.simulated) {
          final generation = studio.amp.routeGeneration;
          final accepted = await showDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
              title: const Text('Back up GM36?'),
              content: const Text(
                'Read all 128 slots twice. Matching reports are kept as a protected library. Unsaved tone edits are excluded.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: const Text('Read twice'),
                ),
              ],
            ),
          );
          if (!mounted || accepted != true) return;
          if (generation != studio.amp.routeGeneration || !studio.hardware) {
            throw StateError('Connection changed. Choose the GM36 again.');
          }
        }
        await studio.backup();
        _notice('Backup saved to Library.');
      case EditorAction.memory:
        if (!studio.amp.connected) {
          await _connection();
          return;
        }
        if (!studio.hardware &&
            studio.storing &&
            !studio.amp.simulated &&
            !studio.midi.allowsStore) {
          _notice(
            'AMP writes are unavailable. Finish or cancel STORE in APP first.',
          );
          return;
        }
        studio.switchMemory();
      case EditorAction.transfer:
        await _transfer();
      case EditorAction.compareHold:
        await _transfer(compareOnly: true);
      case EditorAction.mute:
        if (!studio.hardware) {
          studio.edit(9, displayedMute ? 0 : 127);
          return;
        }
        final amp = studio.amp;
        if (amp.simulated) {
          studio.edit(9, displayedMute ? 0 : 127);
          return;
        }
        if (!studio.midi.allowsMute || !amp.panelCurrent) {
          final issue = studio.midi.identityIssue;
          _notice(
            issue != null && studio.midi.canCheckIdentity
                ? 'AMP mute unavailable. $issue. Select Retry to check the amp.'
                : 'AMP mute unavailable. $_ampControlStatus',
          );
          return;
        }
        if (amp.pendingHeartbeat != null) {
          await studio.waitForHeartbeat();
          if (!mounted) return;
        }
        // Ignore overlapping taps while reading or applying the toggle.
        if (amp.busy || studio.storeBlocked || studio.storing) return;
        final generation = amp.routeGeneration;
        await amp.requestConfig();
        if (!mounted || !studio.hardware || studio.storing) return;
        final current = amp.reportedMute;
        if (generation != amp.routeGeneration ||
            !studio.midi.allowsMute ||
            !amp.panelCurrent ||
            amp.error != null ||
            amp.config == null ||
            current == null ||
            current != amp.config?.globalMute) {
          throw StateError(
            amp.error ?? 'Read the current AMP mute setting again.',
          );
        }
        // The gesture requests the opposite of the displayed state. A fresh
        // read can satisfy it, never reverse it into an unintended unmute.
        final requested = !displayedMute;
        if (current == requested) {
          _notice(
            requested ? 'AMP is already muted.' : 'AMP is already unmuted.',
          );
          return;
        }
        return _command(
          amp.prepareMute(requested),
          requested ? 'MUTE' : 'UNMUTE',
          'Change amplifier output mute.',
        );
      case EditorAction.store:
        if (studio.hardware &&
            !studio.amp.simulated &&
            !studio.storing &&
            !studio.amp.hasStoreSource) {
          _notice('Read the current tone or preview a stored slot first.');
          return;
        }
        studio.arm();
      case EditorAction.storeHold:
        if (studio.storing) {
          _notice('Choose a destination or tap STORE to cancel.');
          return;
        }
        if (!studio.slotKnown) {
          _notice(
            studio.midi.allowsStore
                ? 'AMP slot unknown. Tap STORE and choose a destination.'
                : 'AMP slot unknown. Preview a slot to compare its stored tone.',
          );
          return;
        }
        if (studio.previous != null) return _reviewChangedSlot();
        await _store(studio.slot);
      case EditorAction.compare:
        studio.compare();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: studio,
    builder: (context, _) {
      final lib = studio.catalog.library;
      final amp = studio.amp;
      final hardware = studio.hardware;
      final titles = hardware ? _ampTitles() : null;
      final cfg = hardware && !amp.simulated ? amp.config : null;
      final muted = hardware && !amp.simulated
          ? amp.reportedMute == true
          : studio.values[9] != 0;
      final locked = _auditionPending || amp.auditioning || amp.sendingCommand;
      final buffer = studio.buffer;
      void editPosition(int field, int code) {
        if (_auditionPending ||
            amp.auditioning ||
            amp.sendingCommand ||
            !identical(buffer, studio.buffer)) {
          return;
        }
        _guard(() => studio.editNative(field, code));
      }

      final plan = locked || studio.storing || studio.comparing
          ? null
          : studio.toneRevert;
      final awaitingPanel = hardware && !amp.simulated && !amp.hasStoreSource;
      final missingReply =
          awaitingPanel && !amp.foregroundReading && amp.error != null;
      return Scaffold(
        appBar: ConnectionBar(
          midi: studio.midi,
          amp: amp,
          finding: _findingAmp,
          onConnect: locked ? null : () => _guard(_connectAmp),
          onRetry:
              locked ||
                  amp.foregroundBusy ||
                  studio.storeBlocked ||
                  studio.storing
              ? null
              : () => _guard(studio.retryConnection),
        ),
        body: SafeArea(
          child: ExcludeFocus(
            excluding: locked,
            child: AbsorbPointer(
              absorbing: locked,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Gm36Editor(
                      initialShowValues: widget.preferences?.showValues ?? true,
                      onShowValues: (enabled) {
                        final prefs = widget.preferences;
                        if (prefs != null) {
                          _guard(() => prefs.setShowValues(enabled));
                        }
                      },
                      revertPreview: plan?.preview,
                      redo: plan?.redo ?? false,
                      onRevert: plan == null
                          ? null
                          : () => _guard(() async {
                              if (!identical(buffer, studio.buffer) ||
                                  studio.storing ||
                                  studio.comparing ||
                                  _auditionPending) {
                                return;
                              }
                              await studio.revertTone(plan);
                            }),
                      values: studio.values,
                      delayMs: studio.delayMs,
                      delayRaw8: studio.raw[4],
                      rawValues: studio.raw,
                      onNativeLevel: buffer.canEditNativeLevels
                          ? editPosition
                          : null,
                      onDelayTime: buffer.canEditNative(4)
                          ? (code) => editPosition(4, code)
                          : null,
                      onReviewPower: hardware && !amp.simulated
                          ? () => _guard(() => _reviewOutput())
                          : null,
                      onChange: (cc, raw) {
                        if (_auditionPending ||
                            amp.auditioning ||
                            amp.sendingCommand) {
                          return;
                        }
                        if (cc == 30 && hardware && !amp.simulated) {
                          _guard(() => _reviewOutput(power: raw));
                          return;
                        }
                        _guard(() => studio.edit(cc, raw));
                      },
                      slot: studio.slot,
                      slotKnown: studio.slotKnown,
                      panelSlotHint: hardware && studio.midi.verifiedModel
                          ? amp.panelSlotHint
                          : null,
                      awaitingPanel: awaitingPanel,
                      editableName: hardware ? null : studio.preset.name ?? '',
                      names: titles == null
                          ? _names(lib)
                          : [for (final title in titles) title.name],
                      authors: titles == null
                          ? [for (final p in lib.presets) p.author ?? ""]
                          : [for (final title in titles) title.credit],
                      onSelect: (n) => _guard(() async {
                        if (_auditionPending || amp.auditioning) return;
                        if (studio.storing) {
                          await _store(n);
                        } else if (hardware && !amp.simulated) {
                          await _selectPhysical(n);
                        } else {
                          studio.select(n);
                        }
                      }),
                      libraryName: hardware
                          ? (amp.simulated
                                ? 'GM36 Beta · Simulator'
                                : amp.live
                                ? 'AMP • Live'
                                : studio.storeBlocked
                                ? 'AMP • Store armed'
                                : awaitingPanel
                                ? missingReply
                                      ? 'AMP • Check MIDI'
                                      : 'AMP • Awaiting panel'
                                // A Monitor edit keeps a separate physical panel.
                                // Changing the label here cancels the current drag.
                                : !amp.panelCurrent
                                ? 'AMP • Preview'
                                : 'AMP • Monitor')
                          : 'GM36 Beta · ${lib.name}',
                      hardware: hardware,
                      onAction: (a) =>
                          _guard(() => _action(a, displayedMute: muted)),
                      onRename: hardware
                          ? null
                          : (s) => _guard(() => studio.rename(name: s)),
                      author: titles == null
                          ? studio.preset.author ?? ''
                          : studio.slotKnown
                          ? titles[studio.slot].credit
                          : '',
                      onAuthor: hardware
                          ? null
                          : (s) => _guard(() => studio.rename(author: s)),
                      globalEq: studio.usesGlobalEq,
                      globalSoak: studio.usesGlobalSoak,
                      muted: muted,
                      comparing: studio.comparing,
                      storing: studio.storing,
                      connected: amp.connected,
                      changed: studio.changed,
                      speakerConnected: cfg?.speakerConnected,
                    ),
                  ),
                  // A non-positioned indicator would size the whole Stack
                  // to its own height and collapse the editor underneath.
                  if (amp.foregroundReading || locked)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: LinearProgressIndicator(
                        semanticsLabel: locked
                            ? _auditionPending
                                  ? 'Auditioning APP tone'
                                  : 'Updating AMP tone'
                            : 'Reading AMP',
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
