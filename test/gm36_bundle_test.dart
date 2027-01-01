import 'dart:convert';

import 'package:archive/archive.dart' show ZipDecoder;
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/library/gm36.dart';
import 'package:openmeister36/storage/gm36_catalog.dart';
import 'package:openmeister36/storage/gm36_exchange.dart';

void main() {
  test(
    'single-library selection keeps the standard document and MIME type',
    () {
      final bank = emptyGm36Library('Solo');
      expect(() => encodeGm36Selection([]), throwsArgumentError);
      final one = encodeGm36Bundle([bank]);
      expect(one.name, 'Solo.gm36memory');
      expect(one.bytes, encodeGm36Document(bank).bytes);
      expect(gm36ExportFile(one).mimeType, 'application/gm36remote');
    },
  );

  test(
    'ZIP and mobile files preserve native precision, credits and saved slots',
    () async {
      final bank = emptyGm36Library('Twin');
      final preset = Gm36Preset.fromSysex(
        {...bank.presets.first.toSysex(), 4: 179},
        name: 'Solo',
        author: 'Test author',
      );
      final libraries = [
        bank,
        bank.copyWith(
          presets: [...bank.presets.take(127), preset],
          readOnly: true,
          activePresetNumber: 127,
        ),
        emptyGm36Library('../set/file'),
        emptyGm36Library(r'..\set/file'),
        emptyGm36Library('音楽🎸' * 70),
      ];
      final selection = encodeGm36Selection(libraries);
      final bundle = await compute(encodeGm36Bundle, libraries);
      expect(gm36ExportFile(bundle).mimeType, 'application/zip');
      final files = ZipDecoder().decodeBytes(bundle.bytes, verify: true);
      expect(files.map((e) => e.name), selection.map((e) => e.name));
      expect(files.length, libraries.length);
      for (final (i, file) in files.indexed) {
        expect(file.name, startsWith('0${i + 1} - '));
        expect(file.name, endsWith('.gm36memory'));
        expect(file.name, isNot(contains(RegExp(r'[/\\]'))));
        expect(utf8.encode(file.name).length, lessThanOrEqualTo(255));
        expect(file.content, libraries[i].encode());
        expect(file.content, selection[i].bytes);
        final copy = decodeGm36Document(file.content, name: file.name);
        expect(copy.library.name, libraries[i].name);
        expect(copy.library.readOnly, libraries[i].readOnly);
        expect(copy.dump, isNull);
        if (i == 1) {
          expect(copy.library.activePresetNumber, 127);
          expect(copy.library.presets.last.author, 'Test author');
          expect(copy.library.presets.last.toSysex()[4], 179);
        }
      }
    },
  );
}
