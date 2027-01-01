import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openmeister36/amp/gm36.dart';
import 'package:openmeister36/ui/library_view.dart';

LibrarySource _bank(String title, {int? index}) => LibrarySource(
  title: title,
  index: index,
  names: List.generate(128, (i) => '$title ${i + 1}'),
  presets: List.generate(128, (i) => {56: (i + (index ?? 0)) % 128, 4: 53}),
);

void main() {
  final destination = _bank('Live');
  final source = _bank('Jazz', index: 1);

  late List<LibraryEntry>? saved;
  late int closes;

  Future<void> start(
    WidgetTester tester, {
    Size size = const Size(1024, 768),
    LibrarySource? leftBank,
    LibrarySource? rightBank,
    Future<bool> Function(LibrarySave)? onCommit,
  }) async {
    saved = null;
    final initial = rightBank ?? destination;
    closes = 0;
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark().copyWith(platform: TargetPlatform.macOS),
        home: Scaffold(
          body: LibraryView(
            parameterDefinitions: gm36ByCc,
            names: initial.names,
            originalNames: initial.originalNames,
            emptySlots: initial.emptySlots,
            authors: rightBank == null
                ? const ['Guest artist']
                : initial.authors,
            title: initial.title,
            presets: initial.presets,
            nativeValues: initial.nativeValues,
            sources: [leftBank ?? source],
            activeIndex: onCommit == null ? null : 0,
            onCommit: onCommit,
            selected: 0,
            onSelect: (_) {},
            onSave: (items) async {
              saved = items;
              return true;
            },
            onClose: () => closes++,
            onImport: () {},
            onExport: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder row(String pane, int slot) => find.byKey(ValueKey('$pane-$slot'));

  Future<void> undo(WidgetTester tester) async {
    if (find.byTooltip('Undo').evaluate().isEmpty) {
      await tap(tester, find.byTooltip('Show library tools'));
    }
    await tap(tester, find.byTooltip('Undo'));
  }

  testWidgets(
    'Back reviews the overwrite once and closes only after a successful save',
    (tester) async {
      final requests = <LibrarySave>[];
      await start(
        tester,
        onCommit: (request) async {
          requests.add(request);
          return requests.length > 1;
        },
      );
      await tap(tester, row('source', 2));
      await tap(tester, row('destination', 0));
      expect(find.byType(AlertDialog), findsNothing);

      // Standalone Save still requires confirmation, and Cancel keeps the draft.
      await tap(tester, find.text('Save'));
      expect(find.text('Save local memories?'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(requests, isEmpty);

      for (var attempt = 1; attempt <= 2; attempt++) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Save changes?'), findsOneWidget);
        expect(find.textContaining('Update #1 “Live”'), findsOneWidget);
        expect(
          find.textContaining('replace their stored presets'),
          findsOneWidget,
        );
        await tap(
          tester,
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Save'),
          ),
        );
        expect(find.byType(AlertDialog), findsNothing);
        expect(requests, hasLength(attempt));
        expect(requests.last.index, 0);
        expect(requests.last.entries.first.name, 'Jazz 3');
        expect(closes, attempt - 1);
      }
    },
  );

  testWidgets('Undo restores an occupied slot before copying to another slot', (
    tester,
  ) async {
    await start(
      tester,
      rightBank: LibrarySource(
        title: 'Set',
        names: ['Empty preset', 'Empty preset'],
        originalNames: [null, null],
        authors: ['Guest', null],
        emptySlots: {1},
        presets: [
          {56: 63},
          {56: 63},
        ],
      ),
    );
    await tap(tester, row('source', 2));
    await tap(tester, row('destination', 0));
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('1. Jazz 3'), findsOneWidget);
    await undo(tester);
    await tap(tester, row('source', 2));
    await tap(tester, row('destination', 1));
    expect(find.text('Replace'), findsNothing);
    expect(find.text('2. Jazz 3'), findsOneWidget);
    await tap(tester, find.text('Save'));
    expect(saved!.first.author, 'Guest');
    expect(saved!.last.source, same(source));
  });

  testWidgets(
    'cross-memory drag copies, destination drag moves and save commits once',
    (tester) async {
      await start(tester);
      Future<void> drag(Finder from, Finder to) async {
        final gesture = await tester.startGesture(tester.getCenter(from));
        await gesture.moveBy(const Offset(25, 0));
        await tester.pump();
        await gesture.moveTo(tester.getCenter(to));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
      }

      await drag(row('source', 0), row('destination', 1));
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('2. Jazz 1'), findsOneWidget);
      await drag(row('destination', 1), row('destination', 3));
      expect(find.text('4. Jazz 1'), findsOneWidget);
      expect(find.text('2. Live 3'), findsOneWidget);
      expect(saved, isNull);
      await tap(tester, find.text('Save'));
      expect(saved![3].source, same(source));
      expect(saved![3].slot, 0);
      expect(closes, 1);
    },
  );

  LibrarySource snapshot(
    String title,
    List<Map<int, int>> raw, {
    bool native = true,
  }) => LibrarySource(
    title: title,
    names: List.generate(raw.length, (i) => '$title $i'),
    presets: [for (final fields in raw) gm36SysexToCc(fields)],
    nativeValues: native ? raw : null,
  );

  testWidgets(
    'Compare exposes all eleven low bits, exact delay and modulation speed',
    (tester) async {
      const levels = [1, 21, 22, 23, 24, 25, 27, 28, 29, 56, 57];
      // Both levels map to CC value 51 and 40%. The modulation bytes differ
      // only in rate. A field outside the preset controls is ignored.
      final left = {for (final id in levels) id: 102, 4: 106, 12: 74, 901: 0};
      final right = {for (final id in levels) id: 103, 4: 107, 12: 75, 901: 1};
      await start(
        tester,
        size: const Size(390, 760),
        leftBank: snapshot('Left', [left]),
        rightBank: snapshot('Right', [right]),
      );
      await tap(tester, find.byTooltip('Preset 1 actions'));
      await tap(tester, find.text('Compare'));
      for (final id in levels) {
        expect(
          find.text('${gm36ByCc[id]!.label}   40% (102/255) → 40% (103/255)'),
          findsOneWidget,
        );
      }
      expect(find.textContaining('595 ms → 600 ms'), findsOneWidget);
      expect(find.text('Mod speed   20 → 22'), findsOneWidget);
      expect(find.textContaining('Modulation type'), findsNothing);
      expect(find.textContaining('CC 901'), findsNothing);
    },
  );

  testWidgets('Compare follows copied native levels and modulation type', (
    tester,
  ) async {
    final a = {56: 126, 12: 64};
    final b = {56: 127, 12: 128};
    await start(
      tester,
      size: const Size(390, 760),
      leftBank: snapshot('Left', [a, b]),
      rightBank: snapshot('Right', [a, a]),
    );
    await tap(tester, find.byTooltip('Source'));
    await tap(tester, row('source', 1));
    await tap(tester, row('destination', 0));
    expect(find.byType(AlertDialog), findsNothing);
    await tap(tester, find.byTooltip('Preset 1 actions'));
    await tap(tester, find.text('Compare'));
    expect(find.text('Gain   49% (126/255) → 50% (127/255)'), findsOneWidget);
    expect(find.textContaining('Flanger (32) → Phaser (64)'), findsOneWidget);
    expect(find.textContaining('Mod speed'), findsNothing);
  });

  testWidgets(
    'Compare uses common CC precision if one side lacks native values',
    (tester) async {
      await start(
        tester,
        size: const Size(390, 760),
        leftBank: snapshot('Left', [
          {56: 102, 57: 104},
        ]),
        rightBank: snapshot('Right', [
          {56: 103, 57: 106},
        ], native: false),
      );
      await tap(tester, find.byTooltip('Preset 1 actions'));
      await tap(tester, find.text('Compare'));
      expect(find.textContaining('Gain'), findsNothing);
      expect(find.text('Volume   52 → 53'), findsOneWidget);
    },
  );
  testWidgets('credit-only Rename and Duplicate preserve a missing title', (
    tester,
  ) async {
    final bank = LibrarySource(
      title: 'Unlabelled',
      names: ['No name', 'Empty preset'],
      originalNames: [null, ''],
      authors: [null, ''],
      presets: [
        {56: 63},
        {56: 63},
      ],
      nativeValues: [
        {56: 126},
        {56: 127},
      ],
    );
    await start(tester, size: const Size(320, 350), rightBank: bank);
    await tap(tester, find.byTooltip('Preset 1 actions'));
    await tap(tester, find.text('Rename'));
    final fields = find.byType(TextFormField);
    expect(tester.widget<TextFormField>(fields.first).initialValue, '');
    expect(
      tester.widget<AlertDialog>(find.byType(AlertDialog)).scrollable,
      isTrue,
    );
    await tester.ensureVisible(fields.last);
    await tester.enterText(fields.last, 'Artist');
    await tap(tester, find.text('Apply'));
    expect(find.text('1. No name - Artist'), findsOneWidget);
    await tap(tester, find.byTooltip('Preset 1 actions'));
    await tap(tester, find.text('Duplicate'));
    expect(find.byType(AlertDialog), findsNothing);
    await tap(tester, find.text('Save'));
    for (final entry in saved!) {
      expect(entry.nameOverride, isNull);
      expect(entry.storedName, isNull);
      expect(entry.authorOverride, 'Artist');
      expect(entry.nativeValues, {56: 126});
      expect(entry.slot, 0);
    }
  });

  testWidgets(
    'Rename validates UTF-16 limits and Duplicate retains both edits',
    (tester) async {
      await start(tester);
      await tap(tester, find.byTooltip('Preset 1 actions'));
      await tap(tester, find.text('Rename'));
      final fields = find.byType(TextFormField);
      expect(
        tester.widget<TextFormField>(fields.last).initialValue,
        'Guest artist',
      );
      final name = '🎸' * 512;
      final author = 'a' * 1024;
      await tester.enterText(fields.first, '${name}x');
      await tester.enterText(fields.last, '${author}x');
      await tap(tester, find.text('Apply'));
      expect(find.textContaining('1,024 UTF-16 units'), findsNWidgets(2));
      await tester.enterText(fields.first, name);
      await tester.enterText(fields.last, author);
      await tap(tester, find.text('Apply'));
      await tap(tester, find.byTooltip('Preset 1 actions'));
      await tap(tester, find.text('Duplicate'));
      expect(find.byType(AlertDialog), findsNothing);
      await tap(tester, find.text('Save'));
      expect(saved!.first.name, name);
      expect(saved![1].name, '${'🎸' * 508}… - Copy');
      expect(saved![1].name.length, 1024);
      expect(saved![1].authorOverride, author);
      expect(saved![1].source, same(saved!.first.source));
    },
  );

  testWidgets('clearing a credit leaves the name unchanged and is undoable', (
    tester,
  ) async {
    await start(tester, size: const Size(390, 700));
    await tap(tester, find.byTooltip('Preset 1 actions'));
    await tap(tester, find.text('Rename'));
    await tester.enterText(find.byType(TextFormField).last, '');
    await tap(tester, find.text('Apply'));
    expect(find.text('1. Live 1'), findsOneWidget);
    await undo(tester);
    expect(find.text('1. Live 1 - Guest artist'), findsOneWidget);
  });

  testWidgets(
    'Duplicate, Empty and Delete apply immediately and undo independently',
    (tester) async {
      await start(tester);
      Future<void> action(String text) async {
        await tap(tester, find.byTooltip('Preset 2 actions'));
        await tap(tester, find.text(text));
      }

      await action('Duplicate');
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('3. Live 2 - Copy'), findsOneWidget);
      await action('Empty');
      expect(find.text('2. Empty preset'), findsOneWidget);
      await action('Delete');
      expect(find.text('2. Live 2 - Copy'), findsOneWidget);
      await undo(tester);
      expect(find.text('2. Empty preset'), findsOneWidget);
      await undo(tester);
      expect(find.text('2. Live 2'), findsOneWidget);
      await undo(tester);
      expect(find.text('3. Live 3'), findsOneWidget);
      await action('Duplicate');
      await action('Empty');
      await action('Delete');
      await tap(tester, find.text('Save'));
      expect(saved![1].name, 'Live 2 - Copy');
      expect(saved![2].name, 'Live 3');
      expect(saved!.last.source, isNull);
    },
  );

  testWidgets('Copy to replaces an occupied slot and Undo restores it', (
    tester,
  ) async {
    await start(tester, size: const Size(390, 760));
    Future<void> copyTo(int slot) async {
      await tap(tester, find.byTooltip('Preset 1 actions'));
      await tap(tester, find.text('Copy to…'));
      await tester.enterText(find.byType(TextFormField), '$slot');
      await tap(tester, find.text('Apply'));
    }

    await copyTo(1);
    expect(find.text('Replace'), findsNothing);
    await copyTo(2);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('2. Live 1 - Guest artist'), findsOneWidget);
    await undo(tester);
    expect(find.text('2. Live 2'), findsOneWidget);
    await copyTo(3);
    expect(find.byType(AlertDialog), findsNothing);
    await tap(tester, find.text('Save'));
    expect(saved![1].name, 'Live 2');
    expect(saved![2].label, 'Live 1 - Guest artist');
    expect(saved![2].slot, 0);
  });

  testWidgets(
    'Undo restores a displaced credit in an otherwise empty last slot',
    (tester) async {
      final bank = LibrarySource(
        title: 'New',
        names: ['Solo', 'Empty preset'],
        originalNames: ['Solo', null],
        emptySlots: {1},
        presets: [
          {56: 18},
          {56: 63},
        ],
      );
      await start(tester, rightBank: bank);
      await tap(tester, find.byTooltip('Preset 2 actions'));
      await tap(tester, find.text('Rename'));
      await tester.enterText(find.byType(TextFormField).last, 'Artist');
      await tap(tester, find.text('Apply'));
      await tap(tester, find.byTooltip('Preset 1 actions'));
      await tap(tester, find.text('Insert above'));
      expect(find.byType(AlertDialog), findsNothing);
      await undo(tester);
      await tap(tester, find.text('Save'));
      expect(saved!.last.storedName, isNull);
      expect(saved!.last.author, 'Artist');
    },
  );
}
