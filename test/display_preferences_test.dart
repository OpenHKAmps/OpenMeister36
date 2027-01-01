@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/storage/display_preferences.dart';
import 'package:openmeister36/storage/storage.dart';

void main() {
  late Directory root;
  late LocalStore store;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('openmeister36-settings-');
    addTearDown(() => root.delete(recursive: true));
    store = LocalStore('gm36-preferences', root: root);
  });

  test('values default on and the latest choice survives a restart', () async {
    final prefs = DisplayPreferences(root: root);
    await prefs.open();
    expect(prefs.showValues, isTrue);
    await Future.wait([prefs.setShowValues(true), prefs.setShowValues(false)]);
    final next = DisplayPreferences(root: root);
    await next.open();
    expect(next.showValues, isFalse);
    expect(await LocalStore('preferences', root: root).readAll(), isEmpty);
    expect(await LocalStore('gm36-memories', root: root).readAll(), isEmpty);
  });

  test('other preferences in the same version survive a toggle', () async {
    await store.put('display.json', '{"version":1,"anotherOption":1}');
    final prefs = DisplayPreferences(root: root);
    await prefs.open();
    await prefs.setShowValues(false);
    expect(jsonDecode((await store.readAll())['display.json']!), {
      'version': 1,
      'anotherOption': 1,
      'showValues': false,
    });
  });

  test('another window cannot overwrite a new or upgraded record', () async {
    final first = DisplayPreferences(root: root);
    final second = DisplayPreferences(root: root);
    await first.open();
    await second.open();
    await first.setShowValues(false);
    await expectLater(second.setShowValues(true), throwsStateError);
    await second.open();
    expect(second.showValues, isFalse);
    const newer = '{"version":2,"anotherOption":true}';
    await store.put('display.json', newer);
    await expectLater(first.setShowValues(true), throwsStateError);
    expect((await store.readAll())['display.json'], newer);
  });

  test('malformed or future records remain untouched', () async {
    for (final record in [
      '{"version":2,"anotherOption":1}',
      '{"version":1,"showValues":"off"}',
      '{',
    ]) {
      await store.put('display.json', record);
      final prefs = DisplayPreferences(root: root);
      await expectLater(prefs.open(), throwsFormatException);
      expect(prefs.showValues, isTrue);
      await expectLater(prefs.setShowValues(false), throwsStateError);
      expect((await store.readAll())['display.json'], record);
    }
  });
}
