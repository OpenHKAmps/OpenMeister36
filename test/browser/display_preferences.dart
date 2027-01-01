@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/storage/display_preferences.dart';
import 'package:openmeister36/storage/storage.dart';

void main() {
  test('GM36 IndexedDB display choices stay separate from libraries', () async {
    final catalog = LocalStore('gm36-memories');
    final other = LocalStore('preferences');
    final before = await catalog.readAll();
    final otherBefore = await other.readAll();
    final prefs = DisplayPreferences();
    await prefs.open();
    final initial = prefs.showValues;
    await prefs.setShowValues(!initial);
    final reopened = DisplayPreferences();
    await reopened.open();
    expect(reopened.showValues, !initial);
    expect(await catalog.readAll(), before);
    expect(await other.readAll(), otherBefore);
  });
}
