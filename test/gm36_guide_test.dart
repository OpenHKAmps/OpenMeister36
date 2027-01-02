import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/amp/gm36.dart';
import 'package:openmeister36/ui/gm36_guide.dart';

Future<void> _search(WidgetTester tester, String query) async {
  await tester.enterText(
    find.descendant(
      of: find.byType(SearchBar),
      matching: find.byType(EditableText),
    ),
    query,
  );
  await tester.pumpAndSettle();
}

String _body(WidgetTester tester) =>
    tester.widget<SelectableText>(find.byType(SelectableText)).data!;

// A workflow search can also return a related controller or another topic.
// Only an exact controller lookup must return a single row.
Future<void> _expectTopics(
  WidgetTester tester,
  Map<String, String> queries,
) async {
  for (final entry in queries.entries) {
    await _search(tester, entry.key);
    expect(find.textContaining(entry.value), findsOneWidget, reason: entry.key);
  }
}

void main() {
  testWidgets('GM36 numeric lookup returns only its manual chart', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Gm36Guide()));
    expect(find.text('GrandMeister 36'), findsOneWidget);
    for (final control in gm36Parameters) {
      await _search(tester, '${control.cc}');
      expect(find.text('CC ${control.cc} · ${control.label}'), findsOneWidget);
      expect(find.byType(SelectableText), findsOneWidget);
      expect(find.textContaining('§8.2'), findsOneWidget);
      for (final choice in control.choices) {
        expect(_body(tester), contains(choice));
      }
    }
    for (final unsupported in ['CC 16', '#36', 'cc80']) {
      await _search(tester, unsupported);
      expect(find.text('No matching topics'), findsOneWidget);
    }
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('GrandMeister 36'), findsOneWidget);
  });

  testWidgets(
    'power, delay and modulation distinguish evidence from estimates',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: Gm36Guide()));
      await _search(tester, 'cc #030');
      expect(_body(tester), contains('78–101  18 W\n102–127  36 W'));
      expect(_body(tester), contains('inferred'));
      expect(_body(tester), isNot(contains('40 W')));
      await _search(tester, 'cc4');
      expect(_body(tester), contains('51–1360 ms'));
      expect(_body(tester), contains('linear estimate'));
      await _search(tester, 'Tremolo CC12');
      expect(_body(tester), contains('96–127  Tremolo'));
    },
  );

  testWidgets(
    'GM36 beta risks, backup and footswitch guidance are searchable',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: Gm36Guide()));
      await _search(tester, 'beta physical MIDI verified');
      expect(_body(tester), contains('No real GM36 has been verified'));
      await _search(tester, 'AMP backup restore');
      expect(find.textContaining('two matching reads'), findsOneWidget);
      expect(find.textContaining('overwrite many slots'), findsOneWidget);
      await _search(tester, '.gm36memory');
      expect(_body(tester), contains('.syx'));
      await _search(tester, '.gm40memory');
      expect(_body(tester), contains('Library → + (Add library) → Import'));
      expect(
        _body(tester),
        contains('20 W becomes 18 W and 40 W becomes 36 W'),
      );
      expect(
        _body(tester),
        contains('Import copy to add the library or Cancel'),
      );
      await _search(tester, 'FSM-432 bank');
      expect(_body(tester), contains('125–128'));
      await _search(tester, 'factory reset');
      expect(_body(tester), contains('erase all 128 presets'));
    },
  );

  testWidgets('Guide explains offline and wired workflows separately', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Gm36Guide()));
    await _expectTopics(tester, const {
      'simsim': 'press Enter',
      'Revert Redo': 'between Store and Compare',
      'Chrome Web MIDI': 'Allow MIDI including SysEx',
      'WMI-1': 'unavailable in the browser',
      'Live audition': 'physical Store light',
      'expression pedal': 'CC 20',
      'pedal soft controls': 'Tapping Send 64',
      'MIDI channel and Omni': 'tap Apply changes',
      'Live controls and audition': 'can change channel volume immediately',
      'Power Soak and speaker output': 'applies it immediately',
      'AMP backup restore': 'then tap Restore',
      'preset catalogue': 'community bank',
      'read factory presets from amp': 'only been tested in simulation',
      'MIDI menu power failure': 'Live turns off',
      'FSM-432 bank': 'simulated MIDI messages',
      'global power soak firmware': 'firmware 1.0 or later',
      'review amp defaults': 'Channel 1 with Omni on',
      'delay tap tempo': 'averages up to four intervals',
      'delay 256': '500 ms tap displays as 498 ms',
      'banks dials': 'choose A–D',
      'libraries ZIP': 'Extract the ZIP',
      'Omni outgoing': 'selects the outgoing channel',
    });
    await _search(tester, 'global power soak Omni');
    expect(find.text('MIDI channel and Omni'), findsOneWidget);
    await _search(tester, 'global power soak firmware');
    expect(find.textContaining('firmware 1.0 or later'), findsOneWidget);
  });

  testWidgets(
    'Compare distinguishes the source, freshness and Store direction',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: Gm36Guide()));
      await _search(tester, 'Compare two banks');
      final banks = _body(tester);
      expect(banks, contains('reads the bank once'));
      expect(
        banks,
        contains('Compare stored bank with APP reuses the last snapshot'),
      );
      expect(banks, contains('Offline, choose another library'));
      expect(banks, contains('Compare Memories'));
      expect(banks, contains('#128'));
      expect(banks, contains('32D'));
      await _search(tester, 'Show exact values');
      final comparison = _body(tester);
      expect(comparison, contains('read-only'));
      expect(comparison, contains('native precision'));
      expect(comparison, contains('Show exact values is on by default'));
      expect(comparison, contains('Increased, Decreased and Other'));
      expect(comparison, contains('Expand all and Collapse all'));

      await _search(tester, 'Compare orange rings');
      expect(_body(tester), contains('tempo editing are locked'));
      expect(_body(tester), contains('cannot confirm the sounding preset'));
      expect(_body(tester), contains('Store is disabled'));
      await _search(tester, 'Compare Store drift');
      expect(_body(tester), contains('Compare off copies the stored AMP tone'));
      expect(_body(tester), contains('immediately in Simulator'));
      expect(_body(tester), contains('A physical restore requires review'));
      expect(_body(tester), contains('restores the earlier slot'));
    },
  );

  testWidgets('Search finds connection recovery and output limits', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Gm36Guide()));
    await _expectTopics(tester, const {
      'connection lost draft': 'without repeating writes',
      'slot unknown': 'cannot establish the slot',
      'preview recall': 'PRESET and A–D recall immediately',
      'Live disabled': 'Turn off MIDI Learn',
      'Global Mute unmute': 'no confirmation dialog',
      'jack firmware': 'change the output immediately',
      'transfer blocked': 'reserved bits blocks the whole plan',
      'transfer Power Soak change': 'each Power Soak change by slot',
      'Transfer history': 'Opening a record never retries',
    });
  });

  testWidgets(
    'Editor gestures and local library management stay discoverable',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: Gm36Guide()));
      await _expectTopics(tester, const {
        'keyboard shortcuts': 'Shift + Enter',
        'dials Home': 'rounded percentage unchanged',
        'speed modulation': '64 speed steps',
        'tempo BPM': '44–1176 BPM',
        'Store bypassed': 'at zero',
        'Store unknown slot': 'holding Store requires a known slot',
        'Store MIDI Learn backup': 'tap Store to overwrite that slot',
        'simulator overwrite many slots':
            'replaces the simulator bank immediately',
        'manage presets drafts': 'also saves other pending destinations',
        'delete libraries': 'protected recovery copy',
      });
    },
  );

  testWidgets('narrow screen with large text can search, scroll and reset', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 440));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: Gm36Guide(),
        ),
      ),
    );
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    await _search(tester, 'cc30');
    expect(find.text('CC 30 · Power Soak'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -260));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('GrandMeister 36'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
