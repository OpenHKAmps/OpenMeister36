@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/library/gm36.dart';
import 'package:openmeister36/library/gm36_amp_labels.dart';
import 'package:openmeister36/storage/gm36_catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final empty = Gm36Preset.empty();
  final tone = {...empty.toSysex(), 29: 38, 56: 42, 57: 80, 30: 0};
  Gm36Library bank(String name, {String? author, bool protected = false}) =>
      Gm36Library(
        name: 'Sounds',
        readOnly: protected,
        presets: List.filled(128, empty)
          ..[0] = Gm36Preset.fromSysex(tone, name: name, author: author),
      );
  final active = bank('Day', author: 'Ada');
  final reference = bank('Night', author: 'Ed', protected: true);

  test('APP titles require the same slot and every native control', () {
    final labels = Gm36AmpLabels(active: active, references: const []);
    expect(labels.forSlot(0, tone), (name: 'Day', credit: 'APP match • Ada'));
    expect(labels.forSlot(0, null), (name: 'AMP 1A', credit: ''));
    expect(labels.forSlot(127, tone), (name: 'AMP 32D', credit: ''));
    expect(labels.forSlot(1, empty.toSysex()).name, 'AMP 1B');
    for (final different in [
      {...tone, 29: 39},
      {...tone, 57: 81},
      {...tone, 30: 31},
    ]) {
      expect(labels.forSlot(0, different), (name: 'AMP 1A', credit: ''));
    }
  });

  test('APP takes priority over a unique protected cross-slot title', () {
    final labels = Gm36AmpLabels(
      active: active,
      references: [reference, reference, bank('Editable')],
    );
    expect(labels.forSlot(0, tone).name, 'Day');
    expect(labels.forSlot(93, tone), (
      name: 'Night',
      credit: 'Reference match • Ed',
    ));
    expect(labels.forSlot(93, {...tone, 57: 82}).name, 'AMP 24B');
    expect(labels.forSlot(93, null), (name: 'AMP 24B', credit: ''));
    expect(active.presets[93].name, empty.name);
  });

  test('unnamed APP slots and conflicting reference credits never guess', () {
    final labels = Gm36AmpLabels(
      active: bank('  '),
      references: [
        reference,
        bank('Night', author: 'Ari', protected: true),
        reference,
      ],
    );
    expect(labels.forSlot(0, tone), (name: 'AMP 1A', credit: ''));
    expect(labels.forSlot(1, tone), (name: 'AMP 1B', credit: ''));
    final noCredit = Gm36AmpLabels(
      active: bank(''),
      references: [bank('Night', protected: true)],
    );
    expect(noCredit.forSlot(0, tone), (
      name: 'Night',
      credit: 'Reference match',
    ));
  });

  test('only explicit references supply names after reopening', () async {
    final root = await Directory.systemTemp.createTemp('gm36-labels-');
    addTearDown(() => root.delete(recursive: true));
    final catalog = Gm36Catalog(root: root);
    addTearDown(catalog.dispose);
    await catalog.open();
    await catalog.add(active.copyWith(readOnly: true), activate: false);
    expect(catalog.references, isEmpty);
    await catalog.addReference(reference, List.filled(64, 'a').join());
    expect(catalog.references.single.readOnly, isTrue);
    final reopened = Gm36Catalog(root: root);
    addTearDown(reopened.dispose);
    await reopened.open();
    expect(reopened.references.single.presets.first.name, 'Night');
    expect(reopened.library.readOnly, isFalse);
  });
}
