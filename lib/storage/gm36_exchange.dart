import 'dart:convert';

import 'package:archive/archive.dart' show Archive, ArchiveFile, ZipEncoder;
import 'package:crypto/crypto.dart' show sha256;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../library/gm36.dart';
import 'gm36_catalog.dart';

const gm36ImportLimit = 4 * 1024 * 1024;
typedef Gm36Import = ({Gm36Library library, Uint8List? dump});

/// Never infer the model of an unlabelled text bank from the first preset.
/// The OS path accepts only self-identifying archives and GM36 bank reports
/// unless a filename explicitly identifies a text file.
Gm36Import decodeGm36Document(Uint8List bytes, {String? name}) {
  if (bytes.isEmpty || bytes.length > gm36ImportLimit) {
    throw const FormatException('Expected a nonempty memory up to 4 MiB');
  }
  final filename = name ?? '';
  final lower = filename.toLowerCase();
  if (lower.endsWith('.gm40') || lower.endsWith('.gm40memory')) {
    throw const FormatException('Open this memory in GrandMeister Deluxe 40.');
  }
  if (bytes.first == 0xf0) {
    final title = lower.endsWith('.syx') && filename.length > 4
        ? filename.substring(0, filename.length - 4)
        : name ?? 'Incoming backup';
    // A picker or document channel may reuse its input buffer while the
    // user reviews an import. Own the same bytes that passed validation.
    final report = Uint8List.fromList(bytes).asUnmodifiableView();
    return (library: gm36Backup(report, title), dump: report);
  }
  if (lower.endsWith('.gm36')) {
    return (
      library: Gm36TextBank.decode(
        bytes,
        name: filename.substring(0, filename.length - 5),
      ),
      dump: null,
    );
  }
  if (lower.endsWith('.gmp')) {
    final blank = emptyGm36Library(filename.substring(0, filename.length - 4));
    return (
      library: blank.copyWith(
        presets: [Gm36TextBank.decodePreset(bytes), ...blank.presets.skip(1)],
      ),
      dump: null,
    );
  }
  return (library: Gm36Library.decode(bytes), dump: null);
}

/// Use the complete result when adding a file to the catalog so a raw backup
/// remains byte-for-byte exportable.
Future<Gm36Import?> pickGm36Document() async {
  final file = await openFile();
  if (file == null) return null;
  if (await file.length() > gm36ImportLimit) {
    throw const FormatException('GM36 memory exceeds 4 MiB');
  }
  return decodeGm36Document(await file.readAsBytes(), name: file.name);
}

Future<Gm36Library?> importGm36Memory() async =>
    (await pickGm36Document())?.library;

/// Keep suggested names within a 255-byte filename component, including
/// the extension. Archive metadata and user-chosen save paths are untouched.
String _suggestion(String title, String suffix) {
  var stem = title.replaceAll(RegExp(r'[\x00-\x1f<>:"/\\|?*]'), '_').trim();
  if (RegExp(
    r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)',
    caseSensitive: false,
  ).hasMatch(stem)) {
    stem = '_$stem';
  }
  if (stem.isEmpty) stem = 'GM36';
  if (stem.startsWith('.')) stem = '_$stem';
  final name = '$stem.$suffix';
  if (utf8.encode(name).length <= 255) return name;

  // Elide the middle so the ZIP index, backup timestamp and copy number
  // remain recognizable. Distinguish names differing only in omitted text.
  final tag = sha256.convert(utf8.encode(title)).toString().substring(0, 10);
  final characters = stem.characters.toList();
  var start = characters.length;
  var trailingBytes = 0;
  while (start > 0) {
    final size = utf8.encode(characters[start - 1]).length;
    if (trailingBytes + size > 64) break;
    trailingBytes += size;
    start--;
  }
  final tail = '…$tag…${characters.skip(start).join()}.$suffix';
  final prefix = StringBuffer();
  var available = 255 - utf8.encode(tail).length;
  for (final character in characters.take(start)) {
    available -= utf8.encode(character).length;
    if (available < 0) break;
    prefix.write(character);
  }
  return '$prefix$tail';
}

typedef Gm36Document = ({Uint8List bytes, String name});

/// Shared byte and filename selection for desktop, mobile and browser saves.
Gm36Document encodeGm36Document(
  Gm36Library library, {
  bool text = false,
  Uint8List? dump,
  int? singleSlot,
}) {
  final (bytes, suffix) = switch ((dump, singleSlot, text)) {
    // The catalog exposes immutable views. Browser Blob construction
    // requires a JS-backed Uint8List, so copy only at the export boundary.
    (final Uint8List data, _, _) => (
      kIsWeb ? Uint8List.fromList(data) : data,
      'syx',
    ),
    (_, final int slot, _) => (
      Gm36TextBank.encodePreset(library.presets[slot]),
      'gmp',
    ),
    (_, _, true) => (Gm36TextBank.encode(library), 'gm36'),
    _ => (library.encode(), 'gm36memory'),
  };
  final title = singleSlot == null
      ? library.name
      : library.presets[singleSlot].name ?? library.name;
  return (bytes: bytes, name: _suggestion(title, suffix));
}

/// Export saved keyed archives directly, preserving the native preset values.
/// No raw backup or capture information is included in the selection.
List<Gm36Document> encodeGm36Selection(List<Gm36Library> libraries) {
  if (libraries.isEmpty) throw ArgumentError('Select a library to export.');
  if (libraries.length == 1) return [encodeGm36Document(libraries.single)];
  // Number before sanitizing or truncating, even when titles look distinct.
  final width = libraries.length.toString().length.clamp(2, 8);
  return [
    for (final (index, library) in libraries.indexed)
      (
        bytes: library.encode(),
        name: _suggestion(
          '${(index + 1).toString().padLeft(width, '0')} - ${library.name}',
          'gm36memory',
        ),
      ),
  ];
}

/// Keep desktop and browser exports to a single save operation.
Gm36Document encodeGm36Bundle(List<Gm36Library> libraries) {
  final documents = encodeGm36Selection(libraries);
  if (documents.length == 1) return documents.single;
  final archive = Archive();
  for (final file in documents) {
    archive.add(ArchiveFile.bytes(file.name, file.bytes));
  }
  return (
    bytes: ZipEncoder().encodeBytes(archive),
    name: 'OpenMeister36 - ${documents.length} libraries.zip',
  );
}

XFile gm36ExportFile(Gm36Document document) => XFile.fromData(
  document.bytes,
  name: document.name,
  mimeType: document.name.endsWith('.gm36memory')
      ? 'application/gm36remote'
      : document.name.endsWith('.zip')
      ? 'application/zip'
      : 'application/octet-stream',
);

bool get _useShareSheet =>
    !kIsWeb &&
    const {
      TargetPlatform.android,
      TargetPlatform.iOS,
    }.contains(defaultTargetPlatform);

Future<bool> _share(BuildContext context, List<Gm36Document> documents) async {
  final box = context.findRenderObject() as RenderBox;
  final result = await SharePlus.instance.share(
    ShareParams(
      files: documents.map(gm36ExportFile).toList(),
      fileNameOverrides: [for (final document in documents) document.name],
      sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
    ),
  );
  return result.status == ShareResultStatus.success;
}

Future<bool> _save(Gm36Document document) async {
  final location = await getSaveLocation(suggestedName: document.name);
  if (location == null) return false;
  await gm36ExportFile(document).saveTo(location.path);
  return true;
}

/// Cancellation or an unknown sharing result keeps the checkboxes selected.
Future<bool> exportGm36Memories(
  BuildContext context,
  List<Gm36Library> libraries,
) async {
  if (_useShareSheet) return _share(context, encodeGm36Selection(libraries));
  final document = libraries.length == 1
      ? encodeGm36Document(libraries.single)
      : await compute(encodeGm36Bundle, libraries);
  return _save(document);
}

/// Share through native OS UI on mobile. On desktop and web leave the file
/// location and overwrite decision to the native save dialog or browser.
Future<void> exportGm36Memory(
  BuildContext context,
  Gm36Library library, {
  bool text = false,
  Uint8List? dump,
  int? singleSlot,
}) async {
  final document = encodeGm36Document(
    library,
    text: text,
    dump: dump,
    singleSlot: singleSlot,
  );
  if (_useShareSheet) {
    await _share(context, [document]);
  } else {
    await _save(document);
  }
}
