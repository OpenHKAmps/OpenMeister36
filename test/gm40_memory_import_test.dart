import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openmeister36/library/archive.dart';
import 'package:openmeister36/library/gm36.dart';
import 'package:openmeister36/storage/gm36_exchange.dart';
import 'package:openmeister36/ui/import_memory.dart';

// A widget test pumps a virtual clock. Supply the picker's bytes directly
// so no browser FileReader event is needed to display the review dialog.
class _PickerFile extends XFile {
  _PickerFile(this.bytes)
    : super.fromData(
        bytes,
        length: bytes.length,
        path: 'Old.GM40MEMORY',
        name: 'Old.GM40MEMORY',
      );

  final Uint8List bytes;

  @override
  Future<Uint8List> readAsBytes() async => bytes;
}

void main() {
  final bytes = ArchiveBank(
    name: 'Headroom',
    model: ArchiveModel.gm40,
    activePresetNumber: 93,
    presets: List.generate(
      128,
      (i) => Gm36Preset(
        name: 'Tone $i',
        author: 'Écho',
        values: {30: i % 5 * 31, 56: i},
      ),
    ),
    readOnly: true,
  ).encode();

  test('automatic opens do not convert GM40 data', () {
    for (final title in ['Old.gm36memory', 'Old.gm40memory', 'Incoming']) {
      expect(
        () => decodeGm36Document(bytes, name: title),
        throwsFormatException,
      );
    }
  });

  for (final accept in [false, true]) {
    testWidgets('manual import reviews upper power positions, accept $accept', (
      tester,
    ) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      final context = tester.element(find.byType(SizedBox).last);
      final result = chooseMemoryForImport(
        context,
        pick: () async => _PickerFile(bytes),
      );
      await tester.pumpAndSettle();
      expect(find.text('Power Soak changes'), findsOneWidget);
      expect(
        find.textContaining('a read-only library', findRichText: true),
        findsOneWidget,
      );
      expect(find.textContaining('Speaker Off, 1 W and 5 W'), findsOneWidget);
      expect(find.bySemanticsLabel('20 W becomes 18 W'), findsOneWidget);
      expect(find.bySemanticsLabel('40 W becomes 36 W'), findsOneWidget);
      final first = tester.getCenter(find.text('20 W'));
      final second = tester.getCenter(find.text('40 W'));
      final mapped = tester.getCenter(find.text('18 W'));
      expect(first.dy, lessThan(second.dy));
      expect(first.dx, closeTo(second.dx, 1));
      expect(mapped.dy, closeTo(first.dy, 1));
      expect(mapped.dx, greaterThan(first.dx));
      final last = tester.getCenter(find.text('36 W'));
      expect(last.dy, closeTo(second.dy, 1));
      expect(last.dx, closeTo(mapped.dx, 1));
      expect(tester.takeException(), isNull);
      if (!accept) {
        // Even in a short, narrow window the rows scroll above both actions.
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.binding.setSurfaceSize(const Size(360, 480));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('36 W'));
        await tester.pumpAndSettle();
        expect(find.text('Cancel').hitTestable(), findsOneWidget);
        expect(find.text('Import copy').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      await tester.tap(find.text(accept ? 'Import copy' : 'Cancel'));
      await tester.pumpAndSettle();
      final memory = await result;
      if (!accept) {
        expect(memory, isNull);
        return;
      }
      expect(memory!.library.name, 'Headroom');
      expect(memory.library.readOnly, isTrue);
      expect(memory.library.presets, hasLength(128));
      expect(memory.dump, isNull);
      final output = encodeGm36Document(memory.library);
      expect(output.name, 'Headroom.gm36memory');
      final decoded = decodeGm36Document(output.bytes, name: output.name);
      expect(decoded.library.activePresetNumber, 93);
      expect(decoded.library.readOnly, isTrue);
      final original = ArchiveBank.decodeBank(bytes, ArchiveModel.gm40);
      for (var i = 0; i < 128; i++) {
        final preset = decoded.library.presets[i];
        expect(preset.name, 'Tone $i');
        expect(preset.author, 'Écho');
        expect(preset.toSysex(), original.presets[i].toSysex());
      }
      expect(
        () => Gm36Library.fromGm40Memory(output.bytes),
        throwsFormatException,
      );
    });
  }
}
