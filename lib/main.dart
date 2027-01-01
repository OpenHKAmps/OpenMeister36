import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'licenses.dart';
import 'ui/browser_shell_stub.dart'
    if (dart.library.js_interop) 'ui/browser_shell_web.dart';
import 'session/gm36_workstation.dart';
import 'storage/display_preferences.dart';
import 'storage/gm36_catalog.dart';
import 'ui/gm36_remote.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  registerProjectLicenses();
  runApp(const OpenMeister36());
}

/// Standalone GM36 entry point. Opening the catalog never discovers MIDI or
/// mounts the Deluxe application's document handler.
class OpenMeister36 extends StatefulWidget {
  const OpenMeister36({super.key, this.open});

  final Future<Gm36Workstation> Function()? open;

  @override
  State<OpenMeister36> createState() => _OpenMeister36State();
}

class _OpenMeister36State extends State<OpenMeister36> {
  // Injected workstations use their own temporary catalogs and must never
  // access the user's display settings.
  late final DisplayPreferences? _preferences = widget.open == null
      ? DisplayPreferences()
      : null;
  late Future<Gm36Workstation> _ready;

  @override
  void initState() {
    super.initState();
    // The web shell stays visible until the real library has opened. A
    // separate availability probe would miss private-mode and quota errors.
    if (kIsWeb && widget.open == null) {
      final binding = WidgetsBinding.instance;
      binding.deferFirstFrame();
      _ready = _open().whenComplete(binding.allowFirstFrame);
    } else {
      _ready = _open();
    }
  }

  Future<Gm36Workstation> _open() async {
    if (widget.open case final factory?) return factory();
    final catalog = Gm36Catalog();
    try {
      await catalog.open();
    } catch (_) {
      catalog.dispose();
      reportLibraryFailure();
      rethrow;
    }
    try {
      await _preferences?.open();
    } catch (_) {
      catalog.warnings.add(
        'Using display defaults. Saved preferences could not be read.',
      );
    }
    return Gm36Workstation(catalog);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'OpenMeister · GM36 Beta',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      colorSchemeSeed: const Color(0xff35aeda),
      scaffoldBackgroundColor: Colors.black,
      appBarTheme: const AppBarTheme(backgroundColor: Color(0xff141414)),
    ),
    home: FutureBuilder(
      future: _ready,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SelectableText(
                      kIsWeb
                          ? 'Couldn’t load the editor. Please try again.'
                          : 'Cannot open GM36 libraries.\n${snapshot.error}',
                    ),
                    TextButton(
                      onPressed: () => setState(() => _ready = _open()),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        if (snapshot.data case final studio?) {
          return Gm36Remote(studio: studio, preferences: _preferences);
        }
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      },
    ),
  );
}
