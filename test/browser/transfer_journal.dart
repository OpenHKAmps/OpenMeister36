@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;
import 'package:openmeister36/protocol/transfer.dart';
import 'package:openmeister36/storage/storage_web.dart';
import 'package:openmeister36/storage/transfer_journal.dart';

void main() {
  test(
    'IndexedDB retains interrupted and completed transfers independently',
    () async {
      final journalStore = LocalStore('gm36-transfers');
      expect(
        (await journalStore.database).name,
        'org.openhkamp.openmeister36.transfers',
      );
      final other = LocalStore('transfers');
      final otherBefore = await other.readAll();
      final route = 'Synthetic route ${DateTime.now().microsecondsSinceEpoch}';
      final before = List.generate(
        128,
        (slot) => GmPreset.fromBytes(List.filled(32, 0)..[1] = slot),
      );
      final plan = TransferPlan(
        before: Gm36Sysex.reportBank(before),
        target: Gm36Sysex.reportBank(before.toList()..[127] = before[0]),
      );
      for (final interrupt in [true, false]) {
        final bank = before.toList();
        late BankTransfer transfer;
        transfer = BankTransfer(
          plan,
          checkpoint: TransferJournal().start(route),
          isCurrent: () => true,
          send: (bytes) async {
            final frame = Gm36Sysex.decode(bytes);
            switch (frame.command) {
              case 1:
                transfer.receive(Gm36Sysex.reportBank(bank));
              case 0:
                transfer.receive(
                  Gm36Sysex.reportPreset(frame.slot, bank[frame.slot]),
                );
              case 0x40:
                bank[frame.slot] = frame.preset;
                if (interrupt) {
                  transfer.cancel();
                } else {
                  transfer.receive(Gm36Sysex.reportAck(true));
                }
              default:
                throw StateError('Unexpected test request');
            }
          },
        );
        final result = await transfer.run();
        expect(result.success, !interrupt, reason: result.error);
        final history = await TransferJournal().history(route);
        expect(history.length, interrupt ? 1 : 2);
        expect(history.first.complete, !interrupt);
        expect(history.first.verified, interrupt ? [] : [127]);
        expect(history.last.uncertainSlot, 127);
        expect(history.last.plan.before, plan.before);
        expect(history.last.plan.target, plan.target);
        expect(
          history.last.plan.compareRecovery(Gm36Sysex.reportBank(bank)).applied,
          [127],
        );
      }
      expect(await other.readAll(), otherBefore);
    },
  );
}
