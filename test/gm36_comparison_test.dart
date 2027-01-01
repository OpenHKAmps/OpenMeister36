import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/amp/gm36.dart';
import 'package:openmeister36/library/gm36.dart';
import 'package:openmeister36/library/gm36_comparison.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;
import 'package:openmeister36/storage/gm36_catalog.dart';
import 'package:openmeister36/ui/gm36_comparison.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final base = gm36CcToSysex(gm36DefaultValues);
  final bank = List.generate(
    128,
    (slot) => GmPreset.fromValues({...base, 56: slot * 2, 30: 93, 12: 64}),
  );
  final original = Gm36Sysex.reportBank(bank);
  final source = gm36Backup(original, 'Morning');
  final edited = source.copyWith(
    name: 'Night',
    presets: [
      for (final (slot, preset) in source.presets.indexed)
        Gm36Preset.fromSysex(
          {
            ...preset.toSysex(),
            56: slot * 2 + 1,
            if (slot == 127) ...{30: 124, 12: 131, 4: 255},
          },
          name: slot == 127 ? 'Encore' : null,
          author: slot == 127 ? 'Álvaro' : null,
        ),
    ],
  );

  Gm36Comparison compare() => Gm36Comparison(
    before: source.name,
    after: edited.name,
    source: source,
    target: edited,
  );

  test(
    'all 128 low-bit differences are visible at identical MIDI resolution',
    () {
      final report = compare();
      expect(report.changes, hasLength(128));
      for (final row in report.changes) {
        final slot = row.slot;
        expect(
          source.presets[slot].values[56],
          edited.presets[slot].values[56],
        );
        expect(row.matches('#${slot + 1}'), isTrue);
        expect(row.matches('#${slot + 2}'), isFalse);
        final gain = row.fields.singleWhere((f) => f.label == 'Gain');
        expect(gain.before, contains('(${slot * 2}/255)'));
        expect(gain.after, contains('(${slot * 2 + 1}/255)'));
      }
      final last = report.changes.last;
      expect(last.address, '32D');
      for (final term in [
        '32d',
        'ÁLVARO',
        'Encore',
        'Power Soak',
        'Flanger',
        '18 W',
        '36 W',
        '1360 ms',
      ]) {
        expect(last.matches(term), isTrue, reason: term);
      }
      expect(last.matches('40 W'), isFalse);
      expect(
        last.fields.where((f) => f.label.startsWith('Modulation')),
        hasLength(2),
      );
      expect(() => report.changes.clear(), throwsUnsupportedError);
      expect(() => last.fields.clear(), throwsUnsupportedError);
    },
  );

  test('monitor skips unavailable metadata but paired catalogs retain it', () {
    final labels = source.copyWith(
      presets: [
        source.presets.first.copyWith(name: 'First', author: 'Artist'),
        ...source.presets.skip(1),
      ],
    );
    final monitor = Gm36Comparison(
      before: 'AMP',
      after: 'APP',
      sourceDump: original,
      target: labels,
    );
    expect(monitor.includeCredits, isFalse);
    expect(monitor.changes, isEmpty);
    final report = Gm36Comparison(
      before: 'Backup',
      after: 'APP',
      source: source,
      target: labels,
    );
    expect(report.changes.single.fields.map((field) => field.label), [
      'Name',
      'Author',
    ]);
  });

  test('reserved bits need two original frames and gate is separate', () {
    final altered = [...bank];
    altered.first = GmPreset.fromBytes(
      [...bank.first.bytes]
        ..[26] = 59
        ..[30] = 7,
    );
    final changed = Gm36Sysex.reportBank(altered);
    final library = gm36Backup(changed, 'New');
    final report = Gm36Comparison(
      before: 'AMP',
      after: 'Backup',
      sourceDump: original,
      target: library,
      targetDump: changed,
    );
    expect(report.includeReserved, isTrue);
    expect(report.changes.single.fields.map((f) => f.label), [
      'Noise gate',
      'Reserved bits at byte 26',
      'Reserved bits at byte 30',
    ]);
    expect(report.changes.single.fields.last.after, '6');
    final projection = Gm36Comparison(
      before: 'AMP',
      after: 'APP',
      sourceDump: original,
      target: library,
    );
    expect(projection.includeReserved, isFalse);
    expect(projection.changes.single.fields.single.label, 'Noise gate');
    expect(
      () => Gm36Comparison(
        before: 'AMP',
        after: 'APP',
        sourceDump: Gm36Sysex.requestBank(),
        target: library,
      ),
      throwsFormatException,
    );
  });

  testWidgets(
    'narrow report finds the last address and clears an empty search',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Gm36ComparisonScreen(report: compare()),
        ),
      );
      expect(find.text('128 of 128 slots differ'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '32d');
      await tester.pumpAndSettle();
      expect(find.textContaining('128 · 32D'), findsOneWidget);
      expect(find.text('Author'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'unrepresented');
      await tester.pumpAndSettle();
      expect(find.text('No matching slots'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(find.textContaining('1 · 1A'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
