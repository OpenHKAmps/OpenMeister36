import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Native records live under the application support directory.
class LocalStore {
  final String namespace;
  final Object? root;
  LocalStore(this.namespace, {this.root});

  Future<Directory> _directory() async {
    _validate(namespace);
    final parent = root as Directory? ?? await getApplicationSupportDirectory();
    final location = root == null && Platform.isWindows
        ? await windowsCatalogDirectory(parent, namespace)
        : Directory('${parent.path}/$namespace');
    return location.create(recursive: true);
  }

  void _validate(String key) {
    if (!RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9_.-]*$').hasMatch(key)) {
      throw ArgumentError.value(key, 'key');
    }
  }

  /// Directory errors still propagate. Only opt into partial results when
  /// individual files can be reported and preserved by the caller.
  Future<Map<String, String>> readAll({
    void Function(String key)? onUnreadable,
  }) async {
    final entries = <String, String>{};
    await for (final file in (await _directory()).list(followLinks: false)) {
      if (file is! File) continue;
      final key = file.uri.pathSegments.last;
      if (key.startsWith('.') || key.endsWith('.tmp')) continue;
      try {
        entries[key] = await file.readAsString();
      } on FileSystemException {
        if (onUnreadable == null) rethrow;
        onUnreadable(key);
      } on FormatException {
        if (onUnreadable == null) rethrow;
        onUnreadable(key);
      }
    }
    return entries;
  }

  /// Publish only complete records. Reserving the final name with an empty
  /// file can leave a corrupt memory if the OS destroys the activity mid-save.
  Future<bool> insert(String key, String value) => _withLock(key, (file) async {
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type != FileSystemEntityType.notFound) return false;
    await put(key, value);
    return true;
  });

  Future<void> put(String key, String value) async {
    _validate(key);
    final path = '${(await _directory()).path}/$key';
    final file = File('$path.${DateTime.now().microsecondsSinceEpoch}.tmp');
    await file.writeAsString(value, flush: true);
    await file.rename(path);
  }

  // OS locks can be process-scoped. Also reject overlapping actions in the
  // same isolate before touching the shared lock file.
  static final _busy = <String>{};

  /// Serialize inserts and edits with other OpenMeister windows.
  /// A separate lock survives the atomic rename in put. The OS releases it
  /// if a process exits. External editors do not participate in this lock.
  Future<T> _withLock<T>(String key, Future<T> Function(File) action) async {
    _validate(key);
    final path = (await _directory()).path;
    if (!_busy.add(path)) throw StateError('Library busy. Try again.');
    try {
      final handle = await File('$path/.records.lock')
          .open(mode: FileMode.append);
      try {
        await handle.lock(FileLock.exclusive);
        return await action(File('$path/$key'));
      } finally {
        await handle.close();
      }
    } finally {
      _busy.remove(path);
    }
  }

  Future<bool> replaceIfUnchanged(String key, String expected, String value) =>
      _withLock(key, (file) async {
        if (!await file.exists() || await file.readAsString() != expected) {
          return false;
        }
        await put(key, value);
        return true;
      });

  Future<void> remove(String key) => _withLock(key, (file) async {
    if (await file.exists()) await file.delete();
  });
}

/// Windows path_provider builds the support path from CompanyName/ProductName.
/// Keep an existing catalog in place without merging or copying user data.
Future<Directory> windowsCatalogDirectory(
  Directory support,
  String namespace,
) async {
  final current = Directory('${support.path}/$namespace');
  if (namespace != 'gm36-memories') return current;
  final roaming = support.parent.parent;
  final legacy = Directory(
    '${roaming.path}/Glasshead contributors/OpenMeister 36 Beta/gm36-memories',
  );
  // A launch can create an empty support directory before the first save.
  // Prefer actual GM36 records and ignore temporary files and lock files.
  for (final folder in [current, legacy]) {
    if (!await folder.exists()) continue;
    await for (final entry in folder.list(followLinks: false)) {
      if (entry is File && entry.path.endsWith('.g36')) return folder;
    }
  }
  return await current.exists() || !await legacy.exists() ? current : legacy;
}
