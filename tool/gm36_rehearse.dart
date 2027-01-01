// In-memory rehearsal only. No input files, MIDI endpoints or app storage.
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;
import 'package:openmeister36/protocol/transfer.dart';
import 'package:openmeister36/session/gm36_simulator.dart';

/// Exercise the real transfer protocol against two independent simulators.
/// Flip one Gain bit in each simulated destination so restoring the verified
/// bank requires all 128 writes, even when the original slots are identical.
Future<Map<String, Object>> rehearseBank(List<int> report) async {
  final original = Gm36Sysex.decode(report).bank;
  final changed = [
    for (final preset in original)
      GmPreset.fromValues({
        ...preset.values,
        56: preset.values[56]! ^ 1,
      }, base: preset),
  ];
  final plan = TransferPlan(
    before: Gm36Sysex.reportBank(changed),
    target: report,
  );
  if (plan.slots.length != 128 || plan.changesOpaque || plan.changesPower) {
    throw const FormatException('Invalid simulated restore plan.');
  }

  Future<TransferResult> run(Gm36Simulator amp, {int? interruptAt}) {
    amp.restore(changed);
    late final BankTransfer transfer;
    transfer = BankTransfer(
      plan,
      isCurrent: () => true,
      send: (message) async {
        final reply = amp.exchange(message);
        if (interruptAt != null &&
            !Gm36Sysex.isReadRequest(message) &&
            Gm36Sysex.decode(message).slot == interruptAt) {
          // The simulated destination accepted the slot, but its ACK was
          // lost. Stop immediately and let a fresh read settle the outcome.
          transfer.cancel();
          return;
        }
        transfer.receive(reply);
      },
    );
    return transfer.run();
  }

  final complete = await run(Gm36Simulator());
  if (!complete.success || complete.verified.length != 128) {
    throw const FormatException('Simulated restore verification failed.');
  }

  const stop = 63; // Zero-based slot 64.
  final interrupted = Gm36Simulator();
  final partial = await run(interrupted, interruptAt: stop);
  final fresh = interrupted.exchange(Gm36Sysex.requestBank());
  final recovery = plan.compareRecovery(fresh);
  if (partial.success ||
      partial.uncertainSlot != stop ||
      partial.verified.length != stop ||
      recovery.applied.length != stop + 1 ||
      recovery.applied.last != stop ||
      recovery.unchanged.length != 127 - stop ||
      recovery.conflicts.isNotEmpty) {
    throw const FormatException('Simulated recovery verification failed.');
  }
  return {
    'verifiedSlots': complete.verified.length,
    'interruptedAtSlot': stop + 1,
    'verifiedBeforeLoss': partial.verified.length,
    'appliedAfterRead': recovery.applied.length,
    'unchangedAfterRead': recovery.unchanged.length,
    'conflicts': recovery.conflicts.length,
  };
}
