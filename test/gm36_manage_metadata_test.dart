import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/library/binary_plist.dart';
import 'package:openmeister36/library/draft.dart';
import 'package:openmeister36/library/gm36.dart';
import 'package:openmeister36/storage/gm36_catalog.dart';

typedef _Record = Map<String, Object>;

_Record _firstSlot(_Record archive) => (archive[r'$objects'] as List<Object>)
    .whereType<_Record>()
    .singleWhere((row) => row['presetNumber'] == 0);

LibrarySource _snapshot(Gm36Library bank, int index) => LibrarySource(
  index: index,
  title: bank.name,
  names: [for (final p in bank.presets) p.displayName],
  originalNames: [for (final p in bank.presets) p.name],
  authors: [for (final p in bank.presets) p.author],
  presets: [for (final p in bank.presets) p.values],
  nativeValues: [for (final p in bank.presets) p.toSysex()],
  emptySlots: {
    for (final (slot, p) in bank.presets.indexed)
      if (p.isEmptyPreset) slot,
  },
  readOnly: bank.readOnly,
);

void main() {
  test('Manage preserves fractional source data, nil labels and distinct credit edits after reopening', () async {
    final root = await Directory.systemTemp.createTemp('gm36-credits-');
    addTearDown(() => root.delete(recursive: true));
    final catalog = Gm36Catalog(root: root);
    addTearDown(catalog.dispose);
    await catalog.open();

    final blank = emptyGm36Preset();
    final tone = blank.withRaw({...blank.toSysex(), 56: 93, 4: 107});
    final archive = BinaryPlistReader.decode(
      Gm36Library(
        name: 'Protected',
        readOnly: true,
        presets: [
          tone,
          tone.copyWith(name: '', author: ''),
          tone.copyWith(name: '  Intro  ', author: 'Old credit'),
          tone.copyWith(name: 'Bridge', author: '  Credit  '),
          ...List.generate(124, (_) => emptyGm36Preset()),
        ],
      ).encode(),
    ) as _Record;
    // Keep a fractional value that cannot survive a native-code round trip.
    const precise = 36.47123456789;
    _firstSlot(archive)['gain'] = const PlistReal(precise, wide: true);
    final source = Gm36Library.decode(BinaryPlistWriter.encode(archive));
    await catalog.add(source, activate: false);
    final original = catalog.items;
    final workspace = DraftWorkspace(_snapshot(original.first, 0));
    final other = _snapshot(original.last, 1);
    final draft = workspace.current;
    draft.replace(0, other.entry(0).renamed(null, author: 'Guest'));
    draft.replace(1, other.entry(1).renamed(null, author: 'New credit'));
    draft.replace(2, other.entry(2).renamed(null, author: ''));
    draft.replace(3, other.entry(3).renamed('Chorus'));
    draft.replace(4, draft.entries.first.renamed('Intro'));
    draft.replace(
      5,
      const LibraryEntry.empty().renamed(null, author: 'Composer'),
    );
    draft.replace(6, other.entry(1));
    expect(draft.entries[5].isVacant, isFalse);
    expect(draft.entries[7].isVacant, isTrue);
    await catalog.commit(workspace.plan().single.request, original);

    final reopened = Gm36Catalog(root: root);
    addTearDown(reopened.dispose);
    await reopened.open();
    final saved = reopened.library.presets;
    expect(saved[0].name, isNull);
    expect(saved[0].author, 'Guest');
    expect(saved[1].name, '');
    expect(saved[1].author, 'New credit');
    expect(saved[2].name, '  Intro  ');
    expect(saved[2].author, '');
    expect(saved[3].name, 'Chorus');
    expect(saved[3].author, '  Credit  ');
    expect(saved[4].name, 'Intro');
    expect(saved[4].author, 'Guest');
    expect(saved[5].name, isNull);
    expect(saved[5].author, 'Composer');
    expect(saved[6].name, '');
    expect(saved[6].author, '');
    final graph =
        BinaryPlistReader.decode(reopened.library.encode()) as _Record;
    final gain = _firstSlot(graph)['gain'] as PlistReal;
    expect(gain.wide, isTrue);
    expect(gain.value, precise);
    for (final slot in [0, 1, 2, 3, 4, 6]) {
      expect(saved[slot].toSysex(), tone.toSysex());
    }
    expect(reopened.items.last.encode(), source.encode());
  });
}
