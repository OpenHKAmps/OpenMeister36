import 'package:material_ui/material_ui.dart';

import '../midi/transport.dart';
import '../protocol/gm36.dart';
import '../session/gm36_session.dart';
import 'connection_retry.dart';
import 'midi_access.dart';
import 'wordmark.dart';

/// The GM36 app names these report flags. Show the most urgent one first
/// when more than one is active. The transport enforces its own write policy.
extension Gm36MonitorStatus on Gm36Config {
  ({String title, String action})? get monitorStatus {
    if (powerFail) {
      return (title: 'Amp power failure', action: 'Check amp power');
    }
    if (testMode) {
      return (title: 'Amp test mode', action: 'Exit test mode');
    }
    if (globalMenu) {
      return (title: 'Amp global menu open', action: 'Exit menu on amp');
    }
    if (midiMenu) {
      return (title: 'Amp MIDI menu open', action: 'Exit menu on amp');
    }
    return null;
  }
}

/// Cross-platform connection status. An open port alone is never a verified amplifier.
/// The editor rebuilds this bar when the workstation reports a change.
class ConnectionBar extends StatelessWidget implements PreferredSizeWidget {
  const ConnectionBar({
    super.key,
    required this.midi,
    required this.amp,
    required this.finding,
    required this.onConnect,
    required this.onRetry,
  });

  final MidiTransport midi;
  final Gm36Session amp;
  final bool finding;
  final VoidCallback? onConnect;
  final VoidCallback? onRetry;

  // Scaffold uses this as an upper bound. The bar stays at 62 points unless
  // the user's text size needs more space for the two status lines.
  @override
  Size get preferredSize => const Size.fromHeight(160);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: midi.retryProgress,
    builder: (context, progress, _) => _bar(context, progress),
  );

  Widget _bar(BuildContext context, RetryProgress? progress) {
    final identity = midi.verifiedIdentity;
    final monitor = amp.config?.monitorStatus;
    final firmware = identity?.firmware ?? 'unknown';
    final offline =
        !amp.connected && midi.inputId == null && midi.wmiHost == null;
    final access = finding || amp.connected ? null : midi.accessIssue;
    final recovery = finding || amp.simulated || access != null
        ? null
        : progress;
    final failed =
        amp.connected &&
        !amp.simulated &&
        !amp.panelCurrent &&
        !amp.foregroundReading &&
        amp.error != null;
    final retry =
        recovery?.exhausted ??
        (failed ||
            (amp.connected &&
                !amp.simulated &&
                midi.canCheckIdentity &&
                !midi.verifiedModel &&
                !midi.checkingIdentity &&
                !amp.foregroundBusy));
    const warning = Color(0xffffbf65);
    const disconnected = Color(0xffff8888);
    const neutral = Color(0xffb9c9de);
    final (status, detail, color) = switch (true) {
      _ when finding => (
        'Finding MIDI devices…',
        'Checking available interfaces',
        neutral,
      ),
      _ when amp.simulated => ('Simulator', 'No physical MIDI output', neutral),
      _ when access != null => (access.message, access.detail, warning),
      _ when recovery != null => (
        recovery.retryStatus,
        recovery.retryDetail,
        recovery.exhausted ? disconnected : warning,
      ),
      _ when offline && midi.noDevicesFound => (
        'No MIDI devices found',
        'Check the USB interface and try again.',
        warning,
      ),
      _ when offline => (
        'Amp offline',
        'Edit presets offline or connect via MIDI',
        disconnected,
      ),
      _ when !amp.connected => (
        'Reconnecting…',
        'Waiting for MIDI interface',
        warning,
      ),
      _ when monitor != null => (
        monitor.title,
        'Monitor only · ${monitor.action}',
        amp.config!.powerFail ? disconnected : warning,
      ),
      _ when failed => (
        amp.error!.startsWith('Timed out') ? 'No amp reply' : 'Amp read failed',
        'Check MIDI IN and OUT',
        warning,
      ),
      _ when midi.verifiedModel && amp.recoveredDraft => (
        'GM36 connected',
        'Local draft kept · Live off',
        warning,
      ),
      _ when midi.verifiedModel && midi.needsOutputCheck => (
        'Speaker jack changed',
        amp.hasLocalDraft
            ? 'Draft kept · Read current tone in Settings'
            : 'Output power unconfirmed',
        warning,
      ),
      _ when midi.verifiedModel => (
        'GM36 connected',
        'Firmware $firmware · ${amp.live ? "Live" : "Live off"}',
        const Color(0xff69e6ae),
      ),
      _ when amp.foregroundReading || midi.checkingIdentity => (
        'Waiting for amp…',
        'MIDI interface open',
        neutral,
      ),
      _ => (
        'Amp unconfirmed',
        retry
            ? midi.identityIssue ?? 'Retry to identify the amp'
            : 'Monitor only · Check MIDI settings',
        warning,
      ),
    };

    // Permission retries run discovery. Recovering an existing route uses
    // the explicit retry callback only after automatic attempts have ended.
    final (label, onPressed) = switch (access) {
      MidiAccessIssue.unsupported => (
        'Learn more',
        () => MidiAccessIssue.unsupported.showHelp(context),
      ),
      MidiAccessIssue.denied ||
      MidiAccessIssue.unavailable => ('Retry', onConnect),
      null when retry => ('Retry', onRetry),
      null => (offline ? 'Connect amp' : 'MIDI settings', onConnect),
    };
    const padding = EdgeInsets.symmetric(horizontal: 14);
    return Material(
      color: const Color(0xff101b2b),
      child: SafeArea(
        bottom: false,
        child: Container(
          constraints: const BoxConstraints(minHeight: 62),
          padding: padding,
          child: LayoutBuilder(
            builder: (context, box) {
              final showBrand =
                  box.maxWidth + padding.horizontal >=
                  MeisterWordmark.minBarWidth;
              final statusBlock = Row(
                children: [
                  Icon(Icons.circle, size: 11, color: color),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: color,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xffb9c9de),
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
              final actions = Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (access == MidiAccessIssue.denied)
                    if (showBrand &&
                        MediaQuery.textScalerOf(context).scale(14) <= 20)
                      TextButton(
                        onPressed: () =>
                            MidiAccessIssue.denied.showHelp(context),
                        child: const Text('How to allow'),
                      )
                    else
                      IconButton(
                        tooltip: 'How to allow',
                        onPressed: () =>
                            MidiAccessIssue.denied.showHelp(context),
                        icon: const Icon(Icons.help_outline),
                      ),
                  if (retry)
                    IconButton(
                      tooltip: 'MIDI settings',
                      onPressed: onConnect,
                      icon: const Icon(Icons.settings),
                    ),
                  Flexible(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: retry
                            ? warning
                            : const Color(0xff65caff),
                        foregroundColor: const Color(0xff031424),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        minimumSize: const Size(88, 46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      onPressed: finding ? null : onPressed,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(label),
                      ),
                    ),
                  ),
                ],
              );
              return Row(
                children: [
                  Expanded(child: statusBlock),
                  const SizedBox(width: 8),
                  if (showBrand) ...[
                    const MeisterWordmark(),
                    const SizedBox(width: 8),
                  ],
                  Expanded(child: actions),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
