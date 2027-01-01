import 'dart:convert';

import 'storage.dart';

/// GM36 display choices only. MIDI access is always session-scoped.
class DisplayPreferences {
  DisplayPreferences({Object? root})
    : _store = LocalStore('gm36-preferences', root: root);

  final LocalStore _store;
  static const _key = 'display.json';
  static const _version = 1;
  Map<String, dynamic> _fields = {};
  Future<void> _pending = Future.value();
  bool _writable = false;
  String? _persisted;

  bool get showValues => _fields['showValues'] != false;

  /// Unsupported or unreadable records stay intact while defaults are used.
  Future<void> open() async {
    _writable = false;
    await _pending;
    _fields = {};
    final text = (await _store.readAll())[_key];
    if (text != null) {
      final data = jsonDecode(text);
      if (data is! Map<String, dynamic> ||
          data['version'] != _version ||
          (data.containsKey('showValues') && data['showValues'] is! bool)) {
        throw const FormatException('Unsupported display preferences.');
      }
      _fields = data;
    }
    _persisted = text;
    _writable = true;
  }

  /// Serialize rapid toggles while preserving other fields of this version.
  Future<void> setShowValues(bool enabled) {
    if (!_writable) {
      return Future.error(StateError('Display preferences are read-only.'));
    }
    _fields['showValues'] = enabled;
    final text = jsonEncode({..._fields, 'version': _version});
    final save = _pending.then((_) async {
      final prior = _persisted;
      final saved = prior == null
          ? await _store.insert(_key, text)
          : await _store.replaceIfUnchanged(_key, prior, text);
      if (!saved) {
        throw StateError('Display preferences changed. Reopen to save.');
      }
      _persisted = text;
    });
    _pending = save.catchError((Object _) {});
    return save;
  }
}
