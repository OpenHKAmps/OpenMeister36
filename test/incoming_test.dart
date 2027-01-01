@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeister36/library/gm36.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/protocol/sysex.dart';
import 'package:openmeister36/storage/gm36_catalog.dart';
import 'package:openmeister36/storage/gm36_incoming.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('org.openhkamp.openmeister36/documents');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Future<void> deliver(String method, Object arguments) async {
    final payload = channel.codec.encodeMethodCall(
      MethodCall(method, arguments),
    );
    await messenger.handlePlatformMessage(channel.name, payload, null);
  }

  for (final host in [
    TargetPlatform.iOS,
    TargetPlatform.macOS,
    TargetPlatform.linux,
    TargetPlatform.android,
  ]) {
    test(
      '${host.name} delivers each import in order and preserves selection',
      () async {
        final root = await Directory.systemTemp.createTemp('gm36-incoming-');
        addTearDown(() => root.delete(recursive: true));
        final catalog = Gm36Catalog(root: root);
        addTearDown(catalog.dispose);
        await catalog.open();
        final initial = catalog.library;
        final notices = <String>[];
        final receiver = Gm36Incoming();
        debugDefaultTargetPlatformOverride = host;
        addTearDown(() {
          receiver.dispose();
          messenger.setMockMethodCallHandler(channel, null);
          debugDefaultTargetPlatformOverride = null;
        });
        final calls = <String>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return null;
        });
        receiver.start(catalog, notices.add);

        // Android and Linux include the basename to distinguish GM36 text.
        // Apple runners forward only the bytes of a .gm36memory archive.
        final named =
            host == TargetPlatform.android || host == TargetPlatform.linux;
        Object document(String name, Uint8List bytes) =>
            named ? {'name': name, 'bytes': bytes} : bytes;
        final rhythm = emptyGm36Library('Rhythm');
        final lead = emptyGm36Library('Lead');
        await Future.wait([
          deliver('open', document('Rhythm.gm36memory', rhythm.encode())),
          deliver('open', document('Bad.gm36memory', Uint8List(1))),
          deliver('error', 'File not available'),
          deliver(
            'open',
            document('Large.gm36memory', Uint8List(4 * 1024 * 1024 + 1)),
          ),
          deliver(
            'open',
            named
                ? document('Lead.gm36', Gm36TextBank.encode(lead))
                : lead.encode(),
          ),
        ]);
        expect(calls, ['ready']);
        expect(notices, hasLength(5));
        expect(notices[0], contains('Rhythm'));
        expect(notices[1], contains('Cannot import'));
        expect(notices[2], 'File not available');
        expect(notices[3], contains('4 MiB'));
        expect(notices[4], contains('Lead'));
        expect(catalog.library, same(initial));
        final bank = Gm36Sysex.reportBank(
          List.filled(128, GmPreset.fromBytes(List.filled(32, 0))),
        );
        if (named) await deliver('open', document('Backup.syx', bank));

        // Native close deferral ends when Dart acknowledges the final call.
        // The record must already be durable before any additional frame.
        final reopened = Gm36Catalog(root: root);
        addTearDown(reopened.dispose);
        await reopened.open();
        expect(reopened.library.name, initial.name);
        expect(reopened.items.map((library) => library.name), [
          initial.name,
          'Rhythm',
          'Lead',
          if (named) 'Backup',
        ]);
        if (named) {
          expect(reopened.items.last.readOnly, isTrue);
          expect(reopened.dumpAt(3), bank);
        }
      },
    );
  }
}
