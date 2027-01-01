import 'document_receiver.dart';
import 'gm36_catalog.dart';
import 'gm36_exchange.dart';

/// Native file receiver for the standalone GM36 application. Shares the host
/// contract with Deluxe 40 but only uses GM36 decoders and storage.
class Gm36Incoming {
  final _receiver = DocumentReceiver();

  void start(Gm36Catalog catalog, void Function(String) notice) {
    _receiver.start(
      gm36: true,
      notice: notice,
      onOpen: (document) async {
        final result = decodeGm36Document(document.bytes, name: document.name);
        final imported = await catalog.addImported(
          result.library,
          activate: false,
          dump: result.dump,
        );
        return 'Imported “${imported.name}” into Libraries.';
      },
    );
  }

  void dispose() => _receiver.dispose();
}
