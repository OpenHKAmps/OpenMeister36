@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/storage/storage_native.dart';

void main() {
  test('Windows upgrades keep the previous GM36 catalog unless a current one exists', () async {
    final root = await Directory.systemTemp.createTemp(
      'openmeister36-profile-',
    );
    addTearDown(() => root.delete(recursive: true));
    final support = Directory(
      '${root.path}/OpenHKAmp contributors/OpenMeister 36 Beta',
    );
    const namespace = 'gm36-memories';
    final current = Directory('${support.path}/$namespace');
    Future<String> selected() async =>
        (await windowsCatalogDirectory(support, namespace)).path;
    expect(await selected(), current.path);
    final previous = await Directory(
      '${root.path}/Glasshead contributors/OpenMeister 36 Beta/$namespace',
    ).create(recursive: true);
    expect(await selected(), previous.path);
    expect(await current.exists(), isFalse);
    expect(
      (await windowsCatalogDirectory(support, 'memories')).path,
      '${support.path}/memories',
    );
    await current.create(recursive: true);
    expect(await selected(), current.path);
    await File('${previous.path}/older.g36').writeAsString('old');
    await File('${current.path}/.records.lock').create();
    expect(await selected(), previous.path);
    await File('${current.path}/new.g36').writeAsString('new');
    expect(await selected(), current.path);
    expect(await previous.exists(), isTrue);
  });
}
