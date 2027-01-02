import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openmeister36/midi/transport.dart';
import 'package:openmeister36/protocol/gm36.dart';
import 'package:openmeister36/session/gm36_session.dart';
import 'package:openmeister36/session/gm36_simulator.dart';
import 'package:openmeister36/ui/connection.dart';
import 'package:openmeister36/ui/connection_bar.dart';

import 'support/fake_midi_driver.dart';

void main() {
  late FakeMidiDriver driver;
  late MidiTransport midi;
  setUp(() {
    driver = FakeMidiDriver();
    midi = MidiTransport.gm36(driver: driver);
  });
  tearDown(() async {
    midi.dispose();
    await driver.sources.close();
    await driver.setup.close();
  });

  testWidgets(
    'Only one duplex port is suggested and never opened by discovery',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AlertDialog(
              scrollable: true,
              content: ConnectionPanel(
                transport: midi,
                onSimulate: () {},
                onDisconnect: () {},
              ),
            ),
          ),
        ),
      );
      FilledButton connect() => tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Connect MIDI'),
      );
      final scan = find.text('Find MIDI devices');
      await tester.tap(scan);
      await tester.pumpAndSettle();
      expect(connect().onPressed, isNull);
      driver.names.removeWhere((id, _) => id != 'A');
      await tester.ensureVisible(scan);
      await tester.tap(scan);
      await tester.pumpAndSettle();
      expect(connect().onPressed, isNotNull);
      expect(driver.opened, isEmpty);
      expect(driver.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('The centered GM36 lettering leaves the MIDI controls usable', (
    tester,
  ) async {
    final amp = Gm36Session();
    addTearDown(amp.dispose);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var connections = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: ConnectionBar(
            midi: midi,
            amp: amp,
            onConnect: () => connections++,
            finding: false,
            onRetry: null,
          ),
        ),
      ),
    );
    for (final width in [1024.0, 720.0, 719.0, 320.0]) {
      tester.view.physicalSize = Size(width, 640);
      await tester.pumpAndSettle();
      final badge = find.bySemanticsLabel('OpenMeister 36');
      if (width >= 720) {
        expect(badge, findsOneWidget);
        final bounds = tester.getRect(badge);
        expect(bounds.size, const Size(214, 50));
        expect(bounds.center.dx, closeTo(width / 2, 0.1));
        expect(
          bounds.left,
          greaterThan(tester.getTopRight(find.text('Amp offline')).dx),
        );
        expect(
          bounds.right,
          lessThan(tester.getTopLeft(find.text('Connect amp')).dx),
        );
      } else {
        expect(badge, findsNothing);
      }
      await tester.tap(find.text('Connect amp'));
      expect(tester.takeException(), isNull);
    }
    expect(connections, 4);
    expect(driver.opened, isEmpty);
    expect(driver.writes, isEmpty);
  });

  testWidgets(
    'An unsolicited panel on an unknown port cannot verify the model',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final amp = Gm36Session();
      addTearDown(amp.dispose);
      var connections = 0;

      Future<void> render() => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: ConnectionBar(
              midi: midi,
              amp: amp,
              onConnect: () => connections++,
              finding: false,
              onRetry: null,
            ),
          ),
        ),
      );
      await render();
      await tester.tap(find.text('Connect amp'));
      expect(connections, 1);
      await midi.refresh();
      await midi.connect('A', 'A');
      amp.connect(midi.send);
      await render();
      expect(find.text('Amp unconfirmed'), findsOneWidget);
      await tester.tap(find.text('MIDI settings'));
      expect(connections, 2);
      expect(driver.writes, isEmpty);
      amp.receive(Gm36Simulator().exchange(Gm36Sysex.requestEditBuffer()));
      await render();
      expect(find.text('Amp unconfirmed'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(driver.writes, isEmpty);
    },
  );

  testWidgets('Bar shows the retry clock and stops after the third failure', (
    tester,
  ) async {
    final amp = Gm36Session();
    addTearDown(amp.dispose);
    await midi.refresh();
    await midi.connect('A', 'A');
    driver.broken = 'A';
    driver.sources.addError(StateError('lost'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: ConnectionBar(
            midi: midi,
            amp: amp,
            finding: false,
            onConnect: () {},
            onRetry: midi.reconnect,
          ),
        ),
      ),
    );
    expect(find.text('Retry 1/3 in 5s'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Retry 1/3 in 4s'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(find.text('Retry 2/3 in 5s'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.text('Retry 3/3 in 5s'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.text('Connection lost'), findsOneWidget);
    driver.broken = null;
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(midi.connected, isTrue);
    expect(midi.allowsLive, isFalse);
    expect(driver.writes, isEmpty);
  });
}
