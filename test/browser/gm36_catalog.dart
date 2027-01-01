@TestOn('browser')
library;

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart' show GmPreset;
import 'package:openmeister36/storage/gm36_catalog.dart';
import 'package:openmeister36/storage/gm36_exchange.dart';
import 'package:openmeister36/storage/storage.dart';

void main() {
  test(
    'GM36 IndexedDB retains edits, exact raw reports and separate order',
    () async {
      final other = LocalStore('memories');
      final before = await other.readAll();
      final catalog = Gm36Catalog();
      await catalog.open();
      final id = DateTime.now().microsecondsSinceEpoch;
      final title = 'Rehearsal $id';
      await catalog.add(emptyGm36Library(title));
      await catalog.store(127, emptyGm36Preset().copyWith(name: 'Encore $id'));
      final dump = Gm36Sysex.reportBank([
        for (final preset in catalog.library.presets)
          GmPreset.fromValues(preset.toSysex()),
      ]);
      await catalog.add(
        gm36Backup(dump, 'Backup $id'),
        activate: false,
        dump: dump,
      );
      await catalog.reorder(catalog.items.length - 1, 0);
      final reopened = Gm36Catalog();
      await reopened.open();
      expect(reopened.library.name, title);
      expect(reopened.library.activePresetNumber, 127);
      expect(reopened.library.presets.last.name, 'Encore $id');
      expect(reopened.items.first.readOnly, isTrue);
      expect(reopened.dumpAt(0), dump);
      final report = encodeGm36Document(
        reopened.items.first,
        dump: reopened.dumpAt(0),
      );
      final file = XFile.fromData(report.bytes, name: report.name);
      expect(file.name, endsWith('.syx'));
      expect(await file.readAsBytes(), dump);
      report.bytes[0] = 0;
      expect(reopened.dumpAt(0), dump);
      expect(await other.readAll(), before);
      await catalog.store(0, emptyGm36Preset().copyWith(name: 'Updated'));
      await expectLater(reopened.store(0, emptyGm36Preset()), throwsStateError);
    },
  );
}
