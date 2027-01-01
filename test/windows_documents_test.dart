@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/storage/gm36_catalog.dart';
import 'package:openmeister36/storage/gm36_exchange.dart';

import '../tool/windows_documents.dart';

void main() {
  late Directory root;
  late Directory inputs;
  late Directory support;

  setUp(() {
    root = Directory.systemTemp.createTempSync('openmeister-test ');
    inputs = Directory('${root.path}/startup files');
    support = Directory('${root.path}/profile');
    createInputs(inputs);
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('Refuses an existing directory and notices changed input bytes', () {
    expect(() => createInputs(inputs), throwsStateError);
    verifyInputs(inputs);
    final sysex = inputs.listSync().whereType<File>().first;
    final bytes = sysex.readAsBytesSync();
    bytes.last ^= 1;
    sysex.writeAsBytesSync(bytes);
    expect(() => verifyInputs(inputs), throwsStateError);
  });

  test(
    'GM36 accepts its own protected report and detects a damaged record',
    () async {
      final catalog = Gm36Catalog(root: support);
      addTearDown(catalog.dispose);
      await catalog.open();
      for (final entry in documentInputs().entries) {
        try {
          if (entry.key.startsWith('05 ')) {
            expect(() => verifyDocuments(inputs, support), throwsStateError);
          }
          final memory = decodeGm36Document(entry.value, name: entry.key);
          await catalog.add(memory.library, activate: false, dump: memory.dump);
        } on FormatException {
          continue;
        }
      }
      verifyDocuments(inputs, support);
      final catalogPath = Directory('${support.path}/gm36-memories');
      final file = catalogPath.listSync().whereType<File>().firstWhere(
        (file) => file.path.endsWith('.g36'),
      );
      file.writeAsStringSync('damaged');
      expect(() => verifyDocuments(inputs, support), throwsFormatException);
    },
  );
}
