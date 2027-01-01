import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openmeister36/amp/gm36.dart';
import 'package:openmeister36/library/gm36.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;
import 'package:openmeister36/storage/gm36_catalog.dart';
import 'package:openmeister36/ui/gm36_library.dart';

/// Keep file I/O outside the widget clock and expose completion to the test.
class _Catalog extends Gm36Catalog {
  _Catalog(Directory root) : super(root: root);
  final _io = Zone.current;
  late Future<Gm36Library> imported;

  @override
  Future<Gm36Library> addImported(
    Gm36Library source, {
    bool activate = true,
    List<int>? dump,
  }) => imported = _io.run(
    () => super.addImported(source, activate: activate, dump: dump),
  );
}

void main() {
  late Directory root;
  late _Catalog catalog;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('om36-import-');
    catalog = _Catalog(root);
    await catalog.open();
  });
  tearDown(() async {
    catalog.dispose();
    await root.delete(recursive: true);
  });

  test(
    'queued imports allocate free names without changing local duplicates',
    () async {
      final bank = emptyGm36Library('Set');
      await catalog.add(bank);
      await catalog.add(bank.copyWith());
      await catalog.add(bank.copyWith(name: 'Set (2)'), activate: false);
      final imported = await Future.wait([
        catalog.addImported(bank, activate: false),
        catalog.addImported(bank),
        catalog.addImported(bank, activate: false),
      ]);
      expect(imported.map((bank) => bank.name), [
        'Set (1)',
        'Set (3)',
        'Set (4)',
      ]);
      expect(catalog.library, same(imported[1]));
      expect(catalog.items.where((bank) => bank.name == 'Set'), hasLength(2));
      expect(bank.name, 'Set');
    },
  );

  test(
    'a failed import does not poison the queue or alter a later raw backup',
    () async {
      final original = catalog.library;
      final bytes = Gm36Sysex.reportBank([
        for (var i = 0; i < 128; i++)
          GmPreset.fromValues({
            ...gm36CcToSysex(gm36DefaultValues),
            4: i + 128,
          }),
      ]);
      final backup = gm36Backup(bytes, original.name);
      final failed = expectLater(
        catalog.addImported(backup, dump: [1, 2]),
        throwsA(isA<FormatException>()),
      );
      final copy = await catalog.addImported(
        backup,
        activate: false,
        dump: bytes,
      );
      await failed;
      expect(catalog.library, same(original));
      expect(copy.name, '${original.name} (1)');
      final reopened = Gm36Catalog(root: root);
      addTearDown(reopened.dispose);
      await reopened.open();
      expect(reopened.items.last.readOnly, isTrue);
      expect(reopened.items.last.name, copy.name);
      expect(reopened.dumpAt(1), bytes);
    },
  );

  testWidgets(
    'picker adds a distinct inactive copy and Back leaves pending edits intact',
    (t) async {
      final before = catalog.refAt(catalog.index);
      int? result = -1;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await Navigator.push<int>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => Gm36LibraryScreen(
                        catalog: catalog,
                        appSlot: 9,
                        hasPendingEdits: true,
                        pickDocument: () async =>
                            (library: before.library, dump: null),
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Add library'));
      await t.pumpAndSettle();
      await t.tap(find.text('Import'));
      await t.pumpAndSettle();
      await t.runAsync(() => catalog.imported);
      await t.pumpAndSettle();
      expect(result, -1);
      expect(
        find.textContaining('without switching libraries'),
        findsOneWidget,
      );
      expect(find.text('${before.library.name} (1)'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(result, isNull);
      final after = catalog.refAt(catalog.index);
      expect(after.key, before.key);
      expect(after.toneRevision, before.toneRevision);
      expect(after.library, same(before.library));
    },
  );
}
