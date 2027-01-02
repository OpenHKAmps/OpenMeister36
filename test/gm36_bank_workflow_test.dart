@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openmeister36/midi/transport.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;
import 'package:openmeister36/protocol/transfer.dart';
import 'package:openmeister36/session/gm36_simulator.dart';
import 'package:openmeister36/session/gm36_workstation.dart';
import 'package:openmeister36/storage/gm36_catalog.dart';
import 'package:openmeister36/ui/gm36_transfer_history.dart';

import 'support/fake_midi_driver.dart';

class _Dialogs extends NavigatorObserver {
  Completer<void>? opened;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) opened?.complete();
  }
}

/// Exercises the production wired transport gate with synthetic input only.
class _WiredFixture extends FakeMidiDriver {
  final peer = Gm36Simulator();

  _WiredFixture() {
    onWrite = (data) => sources.add((id: 'A', bytes: peer.exchange(data)));
  }

  @override
  Future<List<MidiPort>> discover() async => [
    MidiPort(
      'A',
      'Test fixture',
      canReceive: true,
      canSend: true,
      wired: true,
      connected: opened.contains('A'),
    ),
  ];

  Iterable<List<int>> get commands => writes
      .map((e) => e.bytes)
      .where((m) => !Gm36Sysex.isReadRequest(m) && !Gm36Identity.isRequest(m));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Gm36Catalog catalog;
  late Gm36Workstation studio;
  late _WiredFixture driver;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('gm36-bank-test-');
    catalog = Gm36Catalog(root: root);
    await catalog.open();
    driver = _WiredFixture();
    studio = Gm36Workstation(catalog, driver: driver, root: root);
  });

  tearDown(() async {
    studio.dispose();
    catalog.dispose();
    await driver.sources.close();
    await driver.setup.close();
    await root.delete(recursive: true);
  });

  Future<void> connect() async {
    await studio.midi.refresh();
    await studio.midi.connect('A', 'A');
    for (
      var i = 0;
      i < 100 && (studio.amp.busy || !studio.midi.verifiedModel);
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(studio.amp.simulated, isFalse);
    expect(studio.midi.verifiedModel, isTrue);
    expect(studio.midi.allowsStore, isTrue);
    driver.writes.clear();
  }

  test('Compare reads the panel hint without changing Live or Store', () async {
    driver.peer.exchange(Gm36Midi.program(1, 93));
    await connect();
    expect(studio.panelSlotHint, 93);
    expect(studio.slotKnown, isFalse);
    studio.enableLive();
    final before = studio.amp.rawValues;
    await studio.compareStored();
    expect(driver.writes.map((w) => w.bytes), [Gm36Sysex.requestPreset(93)]);
    expect(studio.comparisonSlot, 93);
    expect(studio.comparing, isTrue);
    expect(studio.slotKnown, isFalse);
    expect(studio.amp.bankDump, isNull);
    expect(studio.amp.live, isTrue);
    expect(studio.arm, throwsStateError);
    await studio.compareStored();
    expect(studio.comparing, isFalse);
    expect(studio.comparisonSlot, isNull);
    expect(studio.original, isNull);
    expect(studio.raw, before);
    expect(studio.amp.live, isTrue);
    expect(driver.commands, isEmpty);
  });

  test('Compare uses the bank cache and leaves Monitor edits intact', () async {
    await connect();
    await studio.amp.requestBank();
    studio.edit(56, 98);
    final before = studio.raw;
    driver.writes.clear();
    await studio.compareStored();
    expect(studio.comparisonSlot, 0);
    expect(studio.raw, studio.amp.rawBank[0]);
    expect(studio.values[56], 0);
    expect(studio.amp.rawValues, before);
    await studio.compareStored();
    expect(studio.raw, before);
    expect(studio.amp.hasLocalDraft, isTrue);
    expect(driver.writes, isEmpty);
    await studio.compareStored();
    studio.amp.receive(Gm36Midi.program(1, 6));
    expect(studio.comparing, isFalse);
    expect(studio.comparisonSlot, isNull);
  });

  test(
    'Known AMP slot uses an addressed read without a temporary label',
    () async {
      await connect();
      studio.amp.receive(driver.peer.exchange(Gm36Sysex.requestPreset(17)));
      expect(studio.slotKnown, isTrue);
      expect(studio.slot, 17);
      await studio.compareStored();
      expect(studio.comparing, isTrue);
      expect(studio.comparisonSlot, isNull);
      expect(studio.values[56], 17);
      expect(driver.writes.map((w) => w.bytes), [Gm36Sysex.requestPreset(17)]);
      await studio.compareStored();
      expect(studio.slot, 17);
      expect(studio.slotKnown, isTrue);
      expect(studio.amp.rawBank, isEmpty);
    },
  );

  for (final action in ['exit', 'switch', 'edit', 'program', 'disconnect']) {
    test('Pending comparison ignores late replies after $action', () async {
      await connect();
      final issued = Completer<List<int>>();
      driver.onWrite = (bytes) => issued.complete(driver.peer.exchange(bytes));
      final pending = studio.compareStored();
      final reply = await issued.future;
      switch (action) {
        case 'exit':
          await studio.compareStored();
        case 'switch':
          studio.switchMemory();
          studio.switchMemory();
        case 'edit':
          studio.edit(56, 77);
        case 'program':
          studio.amp.receive(Gm36Midi.program(1, 6));
        case 'disconnect':
          await studio.connection(false);
      }
      driver.sources.add((id: 'A', bytes: reply));
      await pending;
      if (action == 'edit') expect(studio.values[56], 77);
      expect(studio.comparing, isFalse);
      expect(studio.comparisonSlot, isNull);
      expect(driver.commands, isEmpty);
    });
  }

  /// Change raw gain by one step without touching any reserved or power bits.
  Future<BankReview> reviewSlots(Set<int> slots) async {
    final before = Gm36Sysex.decode(
      driver.peer.exchange(Gm36Sysex.requestBank()),
    );
    final target = Gm36Sysex.reportBank([
      for (final (slot, record) in before.bank.indexed)
        if (slots.contains(slot))
          GmPreset.fromBytes(record.bytes.toList()..[1] ^= 1)
        else
          record,
    ]);
    await catalog.add(gm36Backup(target, 'Wired fixture'), dump: target);
    final review = await studio.reviewBank();
    expect(review.plan.slots, slots.toList());
    expect(review.plan.changesOpaque, isFalse);
    expect(review.plan.changesPower, isFalse);
    return review;
  }

  for (final echoFirst in [true, false]) {
    test(
      'wired verification tolerates sensing, clock and an echo ${echoFirst ? "before" : "after"} the reply',
      () async {
        await connect();
        studio.midi.resetCounts();
        void receive(List<int> bytes) =>
            driver.sources.add((id: 'A', bytes: bytes));
        driver.onWrite = (message) {
          receive([0xfe]);
          if (echoFirst) receive(message.toList());
          receive([0xf8, 0xfa, 0xfb, 0xfc, 0xfe]);
          receive(driver.peer.exchange(message));
          if (!echoFirst) receive(message.toList());
          receive([0xf8]);
        };
        final review = await reviewSlots({2, 47});
        receive([0xfe]);
        await review.commit((_) {});
        expect(driver.commands, review.plan.messages);
        expect(studio.amp.bankDump, review.plan.target);
        expect(studio.midi.verifiedModel, isTrue);
        expect(studio.midi.counts.value.received, driver.writes.length * 5 + 1);
      },
    );
  }

  for (final (label, interruption) in [
    ('System Reset', [0xff]),
    ('mixed clock and control', [0xf8, 0xb0, 56, 1]),
    ('another host request', Gm36Sysex.requestPreset(8)),
    ('a repeated echo', Gm36Sysex.requestPreset(7)),
  ]) {
    test('a real interruption still blocks the wired Store • $label', () async {
      await connect();
      final review = await reviewSlots({7});
      driver.onWrite = (message) {
        if (Gm36Sysex.decode(message).command == 0) {
          driver.sources.add((id: 'A', bytes: message.toList()));
          driver.sources.add((id: 'A', bytes: interruption));
        }
        driver.sources.add((id: 'A', bytes: driver.peer.exchange(message)));
      };
      await expectLater(review.commit((_) {}), throwsStateError);
      expect(driver.commands, isEmpty);
    });
  }

  test(
    'synthetic wired bank advances only after 128 exact readbacks',
    () async {
      await connect();
      final review = await reviewSlots({for (var i = 0; i < 128; i++) i});
      final progress = <TransferProgress>[];
      await review.commit(progress.add);
      expect(driver.commands, review.plan.messages);
      expect(driver.writes, hasLength(128 * 3 + 4));
      expect(progress.last.verified, review.plan.slots);
      expect(studio.amp.bankDump, review.plan.target);
      expect((await studio.history()).single.complete, isTrue);
      final identical = await studio.reviewBank();
      expect(identical.plan.slots, isEmpty);
      await expectLater(identical.commit((_) {}), throwsStateError);
      expect(driver.commands, hasLength(128));
    },
  );

  test(
    'interrupted wired bank retains the uncertain slot without replay',
    () async {
      await connect();
      final review = await reviewSlots({3, 47, 54});
      driver.onWrite = (message) {
        final frame = Gm36Sysex.decode(message);
        final reply = driver.peer.exchange(message);
        // The simulated head accepted the record. Its ACK is corrupted in transit.
        if (frame.command == 0x40 && frame.slot == 47) reply[11] ^= 1;
        driver.sources.add((id: 'A', bytes: reply));
      };
      await expectLater(review.commit((_) {}), throwsStateError);
      expect(driver.commands, review.plan.messages.take(2));
      expect(studio.amp.bankDump, isNull);
      final record = (await studio.history()).single;
      expect(record.complete, isFalse);
      expect(record.verified, [3]);
      expect(record.uncertainSlot, 47);
      final observed = await studio.inspectTransfer(record);
      expect(observed.applied, [3, 47]);
      expect(observed.unchanged, [54]);
      expect(observed.conflicts, isEmpty);
      expect(driver.commands, hasLength(2));
    },
  );

  /// A stored power change travels only in an addressed record. Verify the
  /// complete transcript against the fixture, independently of the plan.
  Future<void> commitStoredPower(
    BankReview review,
    List<GmPreset> original,
    List<GmPreset> desired,
    List<int> slots,
  ) async {
    final before = Gm36Sysex.reportBank(original);
    final target = Gm36Sysex.reportBank(desired);
    final panel = driver.peer.exchange(Gm36Sysex.requestEditBuffer());
    expect(review.plan.slots, slots);
    expect(review.plan.changesPower, isTrue);
    expect(review.plan.powerChanges, {
      for (final slot in slots)
        if (original[slot].values[30] != desired[slot].values[30])
          slot: (
            before: original[slot].values[30]!,
            after: desired[slot].values[30]!,
          ),
    });
    expect(review.plan.changesOpaque, isFalse);
    expect(review.plan.target, target);
    expect(catalog.items.last.readOnly, isTrue);
    expect(catalog.dumpAt(catalog.items.length - 1), before);
    expect(driver.writes.map((w) => w.bytes), [
      Gm36Sysex.requestBank(),
      Gm36Sysex.requestBank(),
    ]);

    final replies = <List<int>>[];
    driver.onWrite = (message) {
      final reply = driver.peer.exchange(message);
      replies.add(reply);
      driver.sources.add((id: 'A', bytes: reply));
    };
    final progress = <TransferProgress>[];
    await review.commit(progress.add);
    expect(driver.writes.skip(2).map((w) => w.bytes), [
      Gm36Sysex.requestBank(),
      for (final slot in slots) ...[
        Gm36Sysex.requestPreset(slot),
        Gm36Sysex.writePreset(slot, desired[slot]),
        Gm36Sysex.requestPreset(slot),
      ],
      Gm36Sysex.requestBank(),
    ]);
    expect(replies, [
      before,
      for (final slot in slots) ...[
        Gm36Sysex.reportPreset(slot, original[slot]),
        Gm36Sysex.reportAck(true),
        Gm36Sysex.reportPreset(slot, desired[slot]),
      ],
      target,
    ]);
    expect(progress.last.phase, TransferPhase.complete);
    expect(progress.last.verified, slots);
    expect(studio.amp.bankDump, target);
    expect(driver.peer.exchange(Gm36Sysex.requestEditBuffer()), panel);
    expect(catalog.dumpAt(catalog.items.length - 1), before);
    expect((await studio.history()).single.complete, isTrue);
  }

  for (final (from, to) in [(0, 124), (124, 0)]) {
    test(
      'Store changes only the saved power from $from to $to without CC30',
      () async {
        const destination = 127;
        final records = Gm36Sysex.decode(
          driver.peer.exchange(Gm36Sysex.requestBank()),
        ).bank.toList();
        final bytes = records[destination].bytes.toList()
          ..[26] = 77
          ..[30] |= 0x5a
          ..[31] = (from ~/ 31 << 4) | 0x0f;
        records[destination] = GmPreset.fromBytes(bytes);
        driver.peer.restore(records);
        driver.peer.load({...records[destination].values, 30: to});
        await connect();
        studio.arm();
        final review = await studio.reviewBank(destination: destination);
        final desired = records.toList()
          ..[destination] = GmPreset.fromBytes(
            bytes.toList()..[31] = (to ~/ 31 << 4) | 0x0f,
          );
        await commitStoredPower(review, records, desired, [destination]);
      },
    );
  }

  test(
    'Restore verifies all 128 mixed records and preserves reserved bits',
    () async {
      final bank = Gm36Sysex.decode(
        driver.peer.exchange(Gm36Sysex.requestBank()),
      ).bank;
      final records = [
        for (final (slot, record) in bank.indexed)
          GmPreset.fromBytes(
            record.bytes.toList()
              ..[26] = slot
              ..[29] = 127 - slot
              ..[30] |= 0x5a
              ..[31] = ((slot % 5) << 4) | (slot & 15),
          ),
      ];
      driver.peer.restore(records);
      await connect();
      // Include gain-only, power-only and combined changes across all five
      // power ordinals, including both directions across Speaker Off.
      final desired = <GmPreset>[];
      for (final (slot, record) in records.indexed) {
        final bytes = record.bytes.toList();
        if (slot % 3 != 0) bytes[1] ^= 1;
        if (slot % 3 != 1) {
          bytes[31] = (((slot + 1) % 5) << 4) | (bytes[31] & 15);
        }
        desired.add(GmPreset.fromBytes(bytes));
      }
      final target = Gm36Sysex.reportBank(desired);
      await catalog.add(gm36Backup(target, 'Mixed bank'), dump: target);
      final review = await studio.reviewBank();
      await commitStoredPower(
        review,
        records,
        desired,
        List.generate(128, (i) => i),
      );
    },
  );

  for (final power in [false, true]) {
    test(
      'reserved data blocks the whole bank (also changes power $power)',
      () async {
        await connect();
        final dump = driver.peer.exchange(Gm36Sysex.requestBank());
        final stored = Gm36Sysex.decode(dump).bank;
        final second = stored[1].bytes.toList()..[26] ^= 1;
        if (power) {
          // Choose a different valid ordinal while keeping all other flags.
          second[31] = (second[31] & 15) | ((second[31] >> 4) == 0 ? 16 : 0);
        }
        final target = Gm36Sysex.reportBank(
          stored.toList()
            ..[0] = GmPreset.fromBytes(stored[0].bytes.toList()..[1] ^= 1)
            ..[1] = GmPreset.fromBytes(second),
        );
        await catalog.add(gm36Backup(target, 'Mixed bank'), dump: target);
        final review = await studio.reviewBank();
        expect(review.plan.slots, [0, 1]);
        expect(review.plan.changesPower, power);
        expect(review.plan.changesOpaque, isTrue);
        await expectLater(review.commit((_) {}), throwsStateError);
        expect(catalog.dumpAt(catalog.items.length - 1), dump);
        expect(driver.commands, isEmpty);
        expect(await studio.history(), isEmpty);
      },
    );
  }

  test('simulator comparison has no writes or automatic backup', () async {
    await studio.connection(true);
    final before = studio.amp.bankDump;
    final count = catalog.items.length;
    final review = await studio.reviewBank(compareOnly: true);
    expect(review.plan.slots, isNotEmpty);
    await expectLater(review.commit((_) {}), throwsStateError);
    expect(studio.amp.bankDump, before);
    expect(catalog.items, hasLength(count));
    expect(await studio.history(), isEmpty);
    expect(driver.writes, isEmpty);
  });

  test(
    'an overlapping bank review is refused and the lock releases on error',
    () async {
      await studio.connection(true);
      final first = studio.reviewBank(compareOnly: true);
      await expectLater(studio.backupBank(), throwsStateError);
      (await first).cancel();
      await expectLater(studio.reviewBank(destination: 128), throwsRangeError);
      await studio.backupBank();
      expect(catalog.latestCapture('Simulator'), isNotNull);
      expect(driver.writes, isEmpty);
    },
  );

  test(
    'editing the APP source or changing libraries voids a wired review',
    () async {
      await connect();
      final edited = await reviewSlots({5});
      studio.app.edit(56, 8);
      await expectLater(edited.commit((_) {}), throwsStateError);
      final changed = await reviewSlots({9});
      await catalog.add(emptyGm36Library('Replacement'));
      await expectLater(changed.commit((_) {}), throwsStateError);
      expect(driver.commands, isEmpty);
      expect(await studio.history(), isEmpty);
    },
  );

  test('simulator restores all 128 byte-exact records and keeps a protected original', () async {
    await studio.connection(true);
    final before = studio.amp.bankDump!;
    final first = Gm36Sysex.decode(before).bank;
    final target = Gm36Sysex.reportBank([
      for (final record in first)
        GmPreset.fromBytes(record.bytes.toList()..[26] ^= 1),
    ]);
    await catalog.add(gm36Backup(target, 'Test bank'), dump: target);
    final review = await studio.reviewBank();
    expect(review.plan.slots, hasLength(128));
    expect(review.plan.changesOpaque, isTrue);
    expect(catalog.dump, target);
    expect(catalog.dumpAt(catalog.items.length - 1), before);
    expect(catalog.items.last.readOnly, isTrue);
    expect(catalog.latestCapture('Simulator'), isNull);
    final progress = <TransferProgress>[];
    await review.commit(progress.add);
    expect(progress.last.phase, TransferPhase.complete);
    expect(studio.amp.bankDump, target);
    expect(review.journalError, isNull);
    await expectLater(review.commit(progress.add), throwsStateError);
    final record = (await studio.history()).single;
    expect(record.complete, isTrue);
    expect(record.plan.before, before);
    expect(record.plan.target, target);
    final report = await studio.inspectTransfer(record);
    expect(report.applied, review.plan.slots);
    expect(report.conflicts, isEmpty);
    await studio.backupBank();
    expect(catalog.latestCapture('Simulator'), isNotNull);
    expect(driver.writes, isEmpty);
  });

  test('reviewed Store folds a bypass into one slot without editing the APP source', () async {
    await connect();
    studio.openLibrary();
    final original = {...studio.app.rawValues, 1: 1, 28: 155, 29: 171};
    studio.app.loadRaw(original);
    studio.edit(53, 0);
    studio.arm();
    final review = await studio.reviewBank(destination: 7);
    expect(review.plan.slots, [7]);
    final target = Gm36Sysex.decode(review.plan.target).bank[7].values;
    expect(target[1], 1);
    expect(target[28], 0);
    expect(target[29], 171);
    expect(studio.app.rawValues, original);
    await review.commit((_) {});
    expect(studio.amp.bankDump, review.plan.target);
    expect(catalog.dumpAt(catalog.items.length - 1), review.plan.before);
  });

  test('wired Store uses the reviewed tone, preflight, exact readbacks and single-use permit', () async {
    await connect();
    const destination = 127;
    final review = await studio.reviewBank(destination: destination);
    expect(review.plan.slots, [destination]);
    expect(driver.commands, isEmpty);
    expect(catalog.items.last.readOnly, isTrue);
    expect(catalog.dumpAt(catalog.items.length - 1), review.plan.before);
    expect(driver.writes.map((event) => event.bytes), [
      Gm36Sysex.requestBank(),
      Gm36Sysex.requestBank(),
    ]);
    await review.commit((_) {});
    expect(driver.commands, review.plan.messages);
    expect(driver.writes.skip(2).map((event) => event.bytes), [
      Gm36Sysex.requestBank(),
      Gm36Sysex.requestPreset(destination),
      review.plan.messages.single,
      Gm36Sysex.requestPreset(destination),
      Gm36Sysex.requestBank(),
    ]);
    expect(studio.amp.bankDump, review.plan.target);
    await expectLater(review.commit((_) {}), throwsStateError);
    final entry = (await studio.history()).single;
    expect((await studio.inspectTransfer(entry)).applied, [destination]);
    expect(driver.commands, hasLength(1));
    await studio.connection(true);
    await expectLater(studio.inspectTransfer(entry), throwsStateError);
  });

  test(
    'cancelled review and replaced route cannot send the frozen Store',
    () async {
      await connect();
      final cancelled = await studio.reviewBank(destination: 1);
      cancelled.cancel();
      await expectLater(cancelled.commit((_) {}), throwsStateError);
      final stale = await studio.reviewBank(destination: 1);
      await studio.connection(true);
      await expectLater(stale.commit((_) {}), throwsStateError);
      expect(driver.commands, isEmpty);
      expect(await studio.history(), isEmpty);
    },
  );

  test(
    'external controller invalidates pending Store even if value is restored',
    () async {
      await connect();
      final review = await studio.reviewBank(destination: 2);
      for (final value in [21, 0]) {
        driver.sources.add((id: 'A', bytes: Gm36Midi.control(1, 56, value)));
      }
      await Future<void>.delayed(Duration.zero);
      await expectLater(review.commit((_) {}), throwsStateError);
      expect(driver.commands, isEmpty);
      expect(await studio.history(), isEmpty);
    },
  );

  test(
    'mismatched paired reads never publish a backup or arm a write',
    () async {
      await connect();
      final count = catalog.items.length;
      var reads = 0;
      driver.onWrite = (message) {
        final answer = driver.peer.exchange(message);
        if (Gm36Sysex.decode(message).command == 1 && ++reads == 1) {
          driver.peer.exchange(Gm36Midi.control(1, 56, 93));
          driver.peer.store(0);
        }
        driver.sources.add((id: 'A', bytes: answer));
      };
      await expectLater(studio.reviewBank(destination: 2), throwsStateError);
      expect(reads, 2);
      expect(driver.commands, isEmpty);
      expect(catalog.items, hasLength(count));
    },
  );

  Future<_Dialogs> openHistory(WidgetTester tester) async {
    final dialogs = _Dialogs();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [dialogs],
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showTransferHistory(context, studio),
            child: const Text('History'),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      dialogs.opened = Completer<void>();
      await tester.tap(find.text('History'));
      await dialogs.opened!.future.timeout(const Duration(seconds: 3));
    });
    await tester.pumpAndSettle();
    return dialogs;
  }

  testWidgets('history discloses an empty route and closes without sending', (
    tester,
  ) async {
    await tester.runAsync(() => studio.connection(true));
    await openHistory(tester);
    expect(find.text('No transfers on this route.'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Transfer history'), findsNothing);
    expect(driver.writes, isEmpty);
  });

  testWidgets('history shows fresh conflicts without replaying a write', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await studio.connection(true);
      final review = await studio.reviewBank(destination: 21);
      await review.commit((_) {});
      studio.edit(56, 77);
      studio.amp.store(24);
    });
    final dialogs = await openHistory(tester);
    expect(find.text('Slots 22'), findsOneWidget);
    await tester.runAsync(() async {
      dialogs.opened = Completer<void>();
      await tester.tap(find.text('Slots 22'));
      await dialogs.opened!.future.timeout(const Duration(seconds: 3));
    });
    await tester.pumpAndSettle();
    expect(find.text('Recovery comparison'), findsOneWidget);
    expect(find.textContaining('Applied • 22'), findsOneWidget);
    expect(find.textContaining('Conflicts • 25'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(driver.writes, isEmpty);
  });
}
