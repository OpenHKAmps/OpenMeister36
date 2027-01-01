import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../library/gm36_catalogue.dart';
import '../storage/gm36_catalog.dart';
import '../storage/gm36_exchange.dart';

/// Only the explicit factory read contacts an amp. Imports never activate a bank.
class Gm36Catalogue extends StatefulWidget {
  const Gm36Catalogue({super.key, required this.catalog, this.readFactory});
  final Future<List<int>> Function()? readFactory;
  final Gm36Catalog catalog;

  @override
  State<Gm36Catalogue> createState() => _Gm36CatalogueState();
}

class _Gm36CatalogueState extends State<Gm36Catalogue> {
  bool _busy = false;
  int _bytes = 0;
  http.Client? _client;

  @override
  void dispose() {
    _client?.close();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _bytes = 0;
    });
    String? result;
    try {
      result = await action();
    } catch (error) {
      result = error.toString();
    } finally {
      _client?.close();
      _client = null;
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && result != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(result)));
    }
  }

  Future<String?> _download() async {
    final client = _client = http.Client();
    final bank = await CommunityBank.download(client, (count) {
      if (mounted) setState(() => _bytes = count);
    });
    if (!mounted) return null;
    await widget.catalog.addReference(bank, CommunityBank.digest);
    return 'Added ${bank.name} to Libraries.';
  }

  Future<String?> _factory() async {
    final report = await widget.readFactory!();
    if (!mounted) return null;
    final added = await widget.catalog.addFactoryReference(report);
    return added
        ? 'Factory presets (GM36) added to Libraries.'
        : 'This reference is already in Libraries.';
  }

  Future<String?> _choose() async {
    final file = await openFile();
    if (file == null || !mounted) return null;
    if (await file.length() > gm36ImportLimit) {
      throw const FormatException('GM36 bank exceeds 4 MiB');
    }
    final extension = file.name.toLowerCase().split('.').last;
    if (!const {'gm36', 'gm36memory', 'syx'}.contains(extension)) {
      throw const FormatException(
        'Choose a complete .gm36, .gm36memory or .syx bank.',
      );
    }
    final bytes = await file.readAsBytes();
    if (!mounted) return null;
    final digest = sha256.convert(bytes).toString();
    if (widget.catalog.hasReference(digest)) {
      return 'This reference is already in Libraries.';
    }
    final known = digest == CommunityBank.digest;
    final document = decodeGm36Document(bytes, name: file.name);
    final library = known
        ? document.library.copyWith(name: CommunityBank.title)
        : document.library;
    if (!mounted) return null;
    await widget.catalog.addReference(library, digest, dump: document.dump);
    final note = known ? '' : ' Source unverified.';
    return 'Added ${library.name} to Libraries.$note';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Preset catalogue')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (widget.readFactory != null) ...[
          Text(
            'Factory presets',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const Text(
            'Adds a read-only library from a verified wired GM36. Beta feature awaiting hardware testing.',
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _busy ? null : () => _run(_factory),
              icon: const Icon(Icons.download),
              label: const Text('Read factory presets from amp'),
            ),
          ),
          const Divider(),
        ],
        Text(
          'Community example',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const Text(
          'The factory.gm36 file comes from fredzo’s Hughes-KettnerRemote on GitHub. Factory authenticity is unverified. Download checks the file against the recorded SHA-256.',
        ),
        SelectableText(CommunityBank.digest),
        Wrap(
          children: [
            if (widget.catalog.hasReference(CommunityBank.digest))
              const Text('Already in Libraries')
            else
              TextButton.icon(
                onPressed: _busy ? null : () => _run(_download),
                icon: const Icon(Icons.download),
                label: const Text('Download'),
              ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      await Clipboard.setData(
                        ClipboardData(text: CommunityBank.url.toString()),
                      );
                      return 'Community link copied.';
                    }),
              child: const Text('Copy link'),
            ),
          ],
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_busy && _bytes > 0) Text('$_bytes bytes received'),
        const Divider(),
        Text('Local reference', style: Theme.of(context).textTheme.titleLarge),
        const Text(
          'Choose a complete .gm36, .gm36memory or .syx bank. References stay read-only. Use Duplicate to edit a copy.',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _busy ? null : () => _run(_choose),
            icon: const Icon(Icons.file_open_outlined),
            label: const Text('Choose bank'),
          ),
        ),
      ],
    ),
  );
}
