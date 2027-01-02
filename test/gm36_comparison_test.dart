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

  Future<void> tap(WidgetTester tester, Finder control) async {
    await tester.ensureVisible(control);
    await tester.pumpAndSettle();
    await tester.tap(control);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String from, String to) async {
    await tap(tester, find.text(from).first);
    await tap(tester, find.text(to).last);
  }

  Future<void> openReport(WidgetTester tester, Gm36Comparison report) async {
    await tester.binding.setSurfaceSize(const Size(1100, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: Gm36ComparisonScreen(report: report)),
    );
  }

  Gm36Comparison withEdits(
    List<Map<int, int>> edits, {
    bool renameLast = false,
  }) {
    final presets = [...source.presets];
    for (final (i, fields) in edits.indexed) {
      presets[i] = Gm36Preset.fromSysex(
        {...presets[i].toSysex(), ...fields},
        name: renameLast && i == edits.length - 1
            ? 'New name'
            : presets[i].name,
        author: presets[i].author,
      );
    }
    return Gm36Comparison(
      before: 'Morning',
      after: 'Night',
      source: source,
      target: source.copyWith(presets: presets),
    );
  }

  test(
    'Filters intersect fields within a slot and treat Silent as a state',
    () {
      final row = withEdits([
        {56: 1, 21: 0, 30: 0},
      ]).changes.single;
      expect(row.filtered(ChangeDirection.increased, ControlGroup.eq), isNull);
      final amp = row.filtered(ChangeDirection.increased, ControlGroup.amp)!;
      expect(amp.fields.single.label, 'Gain');
      expect(amp.matches('Bass'), isFalse);
      final power = row.filtered(
        ChangeDirection.other,
        ControlGroup.powerSoak,
      )!;
      expect(power.fields.single.before, '18 W');
      expect(power.fields.single.after, 'Silent');
      expect(power.fields.single.delta, isNull);
    },
  );

  testWidgets('Switch changes are read-only Off and On pairs', (tester) async {
    await openReport(
      tester,
      withEdits([
        {55: 127, 63: 127, 64: 127},
      ]),
    );
    for (final label in ['Noise gate', 'Boost', 'FX loop']) {
      expect(
        find.textContaining(RegExp(label, caseSensitive: false)),
        findsOneWidget,
      );
    }
    expect(find.text('Off'), findsNWidgets(3));
    expect(find.text('On'), findsNWidgets(3));
    expect(find.byType(Switch), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(find.text('Show exact values'), findsOneWidget);
  });

  testWidgets(
    'Direction filters use native levels and retain nonnumeric changes',
    (tester) async {
      await openReport(
        tester,
        withEdits([
          {56: 1},
          {21: 0},
          {},
        ], renameLast: true),
      );
      await choose(tester, 'All changes', 'Increased');
      expect(find.text('Showing 1 of 3 slots'), findsOneWidget);
      expect(find.text('Gain'), findsOneWidget);
      expect(find.text('Bass'), findsNothing);
      final up = find.byIcon(Icons.arrow_upward);
      expect(tester.widget<Icon>(up).color, const Color(0xff41d89c));
      final arrow = tester.getCenter(up);
      final left = tester.getCenter(find.text('0% (0/255)'));
      final right = tester.getCenter(find.text('0% (1/255)'));
      expect((arrow - right).distance, lessThan((arrow - left).distance));
      await choose(tester, 'Increased', 'Decreased');
      expect(find.text('Showing 1 of 3 slots'), findsOneWidget);
      expect(find.text('Bass'), findsOneWidget);
      expect(find.text('Gain'), findsNothing);
      final down = find.byIcon(Icons.arrow_downward);
      expect(tester.widget<Icon>(down).color, const Color(0xffff747d));
      await choose(tester, 'Decreased', 'Other');
      expect(find.text('Showing 1 of 3 slots'), findsOneWidget);
      expect(find.text('Name'), findsOneWidget);
      expect(find.text('New name'), findsOneWidget);
      expect(up, findsNothing);
      expect(down, findsNothing);
      await choose(tester, 'Other', 'All changes');
      expect(find.text('3 of 128 slots differ'), findsOneWidget);
    },
  );

  testWidgets('Control groups and search filter the same five slots', (
    tester,
  ) async {
    await openReport(
      tester,
      withEdits([
        {56: 1},
        {21: 0},
        {29: 255},
        {30: 124},
        {},
      ], renameLast: true),
    );
    var current = 'All controls';
    for (final (group, address, label) in [
      ('Amp', '1A', 'Gain'),
      ('EQ', '1B', 'Bass'),
      ('Effects', '1C', 'Reverb level'),
      ('Power Soak', '1D', '18 W'),
      ('Details', '2A', 'New name'),
    ]) {
      await choose(tester, current, group);
      expect(find.text('Showing 1 of 5 slots'), findsOneWidget);
      expect(find.text(address), findsOneWidget);
      expect(find.text(label), findsOneWidget);
      current = group;
    }
    await tester.enterText(find.byType(TextField), '#1');
    await tester.pumpAndSettle();
    expect(find.text('No matching slots'), findsOneWidget);
    await choose(tester, current, 'All controls');
    expect(find.text('1A'), findsOneWidget);
    expect(find.text('Showing 1 of 5 slots'), findsOneWidget);
    await tap(tester, find.byTooltip('Clear search'));
    expect(find.text('5 of 128 slots differ'), findsOneWidget);
  });

  testWidgets('Expand and collapse apply to slots built after scrolling', (
    tester,
  ) async {
    await openReport(tester, compare());
    final list = find.byType(CustomScrollView);
    expect(find.text('Gain'), findsNothing);
    await tap(tester, find.text('Expand all'));
    expect(find.text('Gain').hitTestable(), findsWidgets);
    await tester.drag(list, const Offset(0, -1600));
    await tester.pumpAndSettle();
    expect(find.text('1A').hitTestable(), findsNothing);
    expect(find.text('Gain').hitTestable(), findsWidgets);
    await tap(tester, find.text('Collapse all'));
    expect(find.text('Gain'), findsNothing);
    await tester.drag(list, const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(find.text('Gain'), findsNothing);
    expect(find.text('Expand all'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'narrow report finds the last address and clears an empty search',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final report = Gm36Comparison(
        before: 'Morning rehearsal with the original guitar settings',
        after: 'Night performance with the revised guitar settings',
        source: source,
        target: edited,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Gm36ComparisonScreen(report: report),
        ),
      );
      expect(find.text('Compare Memories'), findsOneWidget);
      expect(find.text('128 of 128 slots differ'), findsOneWidget);
      final before = find.text(report.before);
      final after = find.text(report.after);
      expect(tester.getCenter(before).dx, lessThan(tester.getCenter(after).dx));
      await tap(tester, find.text('1A'));
      // Both gains round to 0%. The stored values still differ by one step.
      expect(find.text('0% (0/255)'), findsOneWidget);
      expect(find.text('0% (1/255)'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Show exact values'),
        -155,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tap(tester, find.text('Show exact values'));
      expect(find.text('0%', findRichText: true), findsNWidgets(2));
      expect(find.textContaining('/255', findRichText: true), findsNothing);
      await tap(tester, find.text('Show exact values'));
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      final left = find.textContaining(
        RegExp(r'^0%\s*\(?0/255\)?$'),
        findRichText: true,
      );
      final right = find.textContaining(
        RegExp(r'^0%\s*\(?1/255\)?$'),
        findRichText: true,
      );
      expect(tester.getCenter(left).dx, lessThan(tester.getCenter(right).dx));
      await tester.enterText(find.byType(TextField), '32d');
      await tester.pumpAndSettle();
      expect(find.text('32D'), findsOneWidget);
      expect(find.text('Author'), findsOneWidget);
      expect(before, findsOneWidget);
      expect(after, findsOneWidget);
      await tester.enterText(find.byType(TextField), 'unrepresented');
      await tester.pumpAndSettle();
      expect(find.text('No matching slots'), findsOneWidget);
      await tap(tester, find.byTooltip('Clear search'));
      expect(find.text('1A'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'#1\b')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Names stay aligned when scrolling and filtering a full bank', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1024, 748));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final report = compare();
    await tester.pumpWidget(
      MaterialApp(home: Gm36ComparisonScreen(report: report)),
    );
    final left = find.text(report.before);
    final right = find.text(report.after);
    final heading = tester.getTopLeft(left);
    expect(heading.dx, lessThan(tester.getTopLeft(right).dx));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -630));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(left), heading);
    await tester.enterText(find.byType(TextField), '#128');
    await tester.pumpAndSettle();
    expect(find.text('32D').hitTestable(), findsOneWidget);
    expect(find.text('Gain'), findsOneWidget);
    expect(find.text('1A'), findsNothing);
    await tester.tap(find.byTooltip('Comparison details'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Only differences are shown'), findsOneWidget);
    expect(find.text('32D').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('1A').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Large text and a short viewport keep both values reachable', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final report = compare();
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 480),
            textScaler: TextScaler.linear(2.0),
          ),
          child: Gm36ComparisonScreen(report: report),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.enterText(find.byType(TextField), '#128');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Gain'),
      180,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Gain').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
