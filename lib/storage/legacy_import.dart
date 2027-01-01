import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../library/gm36.dart';
import 'gm36_catalog.dart';
import 'legacy_import_stub.dart'
    if (dart.library.io) 'legacy_import_native.dart'
    as platform;

const supportsLegacyImport = platform.supportsLegacyImport;

/// A bounded, ordered view of only the folder the user selected.
final class LegacyFolder {
  LegacyFolder(
    this.keys,
    this.journalPresent,
    this.orderIgnored,
    this.foreign,
    this.read,
  );
  final Set<String> keys;
  final bool journalPresent;
  final bool orderIgnored;
  final int foreign;
  final Future<String> Function(String key) read;
}

final class LegacyImportResult {
  LegacyImportResult._(LegacyFolder source)
    : journalPresent = source.journalPresent,
      orderIgnored = source.orderIgnored,
      skipped = source.foreign;
  int imported = 0;
  int duplicates = 0;
  int deleted = 0;
  int skipped;
  final bool journalPresent;
  final bool orderIgnored;

  String get summary => [
    'Imported $imported · Already present $duplicates · Deleted $deleted · Skipped $skipped.',
    if (skipped != 0)
      'Check permissions, file sizes, model and original records.',
    if (orderIgnored) 'Order unreadable. Used filename order.',
    'Active selection unchanged.',
    if (journalPresent) 'Transfer files detected and ignored.',
    'Transfer journals are not checked or migrated. Resolve unfinished transfers in the old app.',
  ].join(' ');
}

// Gm36Catalog keeps _Record private. Mirror only its version-one envelope.
// The catalog's add method independently verifies raw backup/slot agreement
// before insertion. Validate it here too so a bad source cannot stop the batch.
typedef _Memory = ({Gm36Library library, List<int>? dump});

String _payload(_Memory item, {BankCapture? capture, Uint8List? archive}) =>
    jsonEncode({
      'model': 'GM36',
      'version': 1,
      'library': base64Encode(archive ?? item.library.encode()),
      if (item.dump != null) 'sysex': base64Encode(item.dump!),
      if (capture != null) 'capture': capture.toJson(),
    });

_Memory _parse(String text) {
  final payload = text.substring(65);
  if (!text.startsWith('${sha256.convert(utf8.encode(payload))}\n')) {
    throw const FormatException('Invalid GM36 checksum.');
  }
  final row = jsonDecode(payload) as Map<String, dynamic>;
  if (row['model'] != 'GM36' || row['version'] != 1) {
    throw const FormatException('Expected a GM36 memory.');
  }
  final archive = base64Decode(row['library']);
  final library = Gm36Library.decode(archive);
  final dump = row['sysex'] == null ? null : base64Decode(row['sysex']);
  final item = (library: library, dump: dump);
  // Check provenance if present but do not let a migrated record become
  // evidence of a read on this installation's current MIDI route.
  final capture = row['capture'] == null
      ? null
      : BankCapture.fromJson(row['capture']);
  if ((capture != null && dump == null) ||
      !library.matchesCatalogEncoding(archive) ||
      payload != _payload(item, capture: capture, archive: archive)) {
    throw const FormatException('Unexpected GM36 record.');
  }
  if (dump != null) {
    final bank = gm36Backup(dump, library.name);
    if (!library.readOnly ||
        !Iterable<int>.generate(128).every(
          (slot) => mapEquals(
            bank.presets[slot].toSysex(),
            library.presets[slot].toSysex(),
          ),
        )) {
      throw const FormatException('GM36 backup and memory differ.');
    }
  }
  return item;
}

/// Append validated records without changing the current selection. Hash
/// complete canonical content including titles, protection and raw bank bytes.
/// File names, active selection and legacy ordering are never identifiers.
Future<LegacyImportResult> importLegacyFolder(
  Gm36Catalog catalog,
  String path,
) async {
  final source = await platform.openLegacyFolder(path, '.g36');
  final result = LegacyImportResult._(source);
  String digest(_Memory item) =>
      sha256.convert(utf8.encode(_payload(item))).toString();
  final known = <String>{
    for (final item in catalog.items.indexed.map(
      (e) => (library: e.$2, dump: catalog.dumpAt(e.$1)),
    ))
      digest(item),
  };
  for (final key in source.keys) {
    final _Memory item;
    final String hash;
    try {
      final text = await source.read(key);
      if (text == 'deleted') {
        result.deleted++;
        continue;
      }
      item = _parse(text);
      hash = digest(item);
    } catch (_) {
      // Damaged input is isolated to one record. Destination failures below
      // must stop the import, never masquerade as bad source files.
      result.skipped++;
      continue;
    }
    if (!known.add(hash)) {
      result.duplicates++;
      continue;
    }
    try {
      await catalog.add(item.library, dump: item.dump, activate: false);
      result.imported++;
    } catch (_) {
      throw StateError(
        'Import stopped after ${result.imported} additions. '
        'Check available storage, reopen the app and retry. '
        'The original folder was left unchanged.',
      );
    }
  }
  return result;
}
