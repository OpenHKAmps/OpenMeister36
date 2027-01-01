/// Public source metadata only. See docs/gm36-libraries.md for provenance.
library;

import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'gm36.dart';

/// This identifies the community editor's example, not proven factory tones.
abstract final class CommunityBank {
  static final url = Uri.parse(
    'https://raw.githubusercontent.com/fredzo/Hughes-KettnerRemote/'
    'e3cc8535f6580f92db546e56bc423d550449660d/'
    'Hughes%26KettnerRemote/resources/factory.gm36',
  );
  static const digest =
      'fbca86eb30e4f2734a795f44c55b2d47fdeb49c98fb0e61bda428c27abaa45f0';
  static const title = 'Factory presets (community)';

  /// Fetch only on user request. The caller owns and closes the client.
  static Future<Gm36Library> download(
    http.Client client,
    void Function(int) onBytes,
  ) async {
    const timeout = Duration(seconds: 20);
    final request = http.Request('GET', url)..followRedirects = false;
    final response = await client.send(request).timeout(timeout);
    if (response.statusCode != 200) {
      throw StateError('Download failed (HTTP ${response.statusCode}).');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(timeout)) {
      if (bytes.length + chunk.length > 4 * 1024 * 1024) {
        throw const FormatException('Community bank exceeds 4 MiB');
      }
      bytes.add(chunk);
      onBytes(bytes.length);
    }
    final data = bytes.takeBytes();
    if (sha256.convert(data).toString() != digest) {
      throw const FormatException('Community bank SHA-256 mismatch');
    }
    return Gm36TextBank.decode(data, name: title);
  }
}
