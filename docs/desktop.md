# Desktop use

OpenMeister 36 Beta uses `org.openhkamp.openmeister36`. Earlier development builds used `org.openmeister.gm36`. The old catalog stays in place. A physical GrandMeister 36 has not been verified. Start with [MIDI setup](midi.md) and review [command limits](commands.md).

Windows uses the existing GM36 catalog under the previous publisher directory when there is no current catalog. The browser keeps its original IndexedDB key. Neither change copies or merges libraries.

## Download checks and updates

On Linux, the [one-line installer](linux.md#desktop-downloads) verifies its downloads. Quit the editor and rerun the same command to update, or follow the [removal instructions](linux.md#update-or-remove).

For [manual downloads](../README.md#install), get [SHA256SUMS](https://github.com/OpenHKAmps/OpenMeister36/releases/download/v0.1.0-beta.3/SHA256SUMS) from the same [release](https://github.com/OpenHKAmps/OpenMeister36/releases/tag/v0.1.0-beta.3) as your file. Open a terminal in the download folder.

- **macOS** — Run `shasum -a 256 OpenMeister36-0.1.0-beta.3-macOS-universal.zip` and compare all 64 characters with the line for the ZIP. Homebrew also checks its pinned SHA-256.
- **Linux** — Run `sha256sum --ignore-missing --check SHA256SUMS`. Check that the exact file you plan to use appears with `OK`.

A mismatch means you should discard the download. The checksum checks the file against the release manifest. It does not identify the publisher or establish that Apple has approved the app.

Quit the editor before updating. Homebrew users can run `brew update` then `brew upgrade --cask openhkamps/tap/openmeister36`. For direct downloads, replace the app in Applications or the AppImage, or install the newer Debian package with `sudo apt install ./FILENAME.deb`. Use one install method at a time. To remove a Homebrew installation, run `brew uninstall --cask openhkamps/tap/openmeister36`. For a Debian installation, use `sudo apt remove openmeister36`. For a ZIP or standalone AppImage, remove the application file. Keep the library data directory if you want to reuse your presets.

## Bringing over an earlier library

1. Close the earlier editor. Finish any pending work there first.
2. In **Libraries** choose **Add library → Import earlier libraries**. Select the old `gm36-memories` directory with `.g36` files.
3. Review the imported, duplicate and skipped counts. Select a library explicitly to activate it. Check the result before retiring any earlier installation.

| System | Typical old catalog |
| --- | --- |
| macOS | `~/Library/Containers/org.openmeister.gm36/Data/Library/Application Support/org.openmeister.gm36/gm36-memories` |
| Linux | `~/.local/share/org.openmeister.gm36/gm36-memories` |

Use **Shift-Command-G** in the macOS picker or **Ctrl-L** on Linux. A custom `XDG_DATA_HOME` replaces `~/.local/share`. Check the `openmeister36` subdirectory on older Linux installations if needed. For inaccessible directories, export and import individual memory files.

The [folder importer](../lib/storage/legacy_import.dart) reads a directory only after selection. It skips damaged, deleted, incompatible and identical records. It appends entries without activating them and preserves protection, raw data and ordering where available. It leaves originals in place. Select a trusted, inactive folder and retry unchanged input if interrupted. Only regular files directly inside the selected directory are supported. Limits are 4,096 matching files, 5 MiB per record and 64 MiB total. Unsaved edits, connection state and transfer journals are excluded.

## One instance

On macOS a [per-user lock](../macos/Runner/MacInstance.swift) prevents a second engine from starting. A new open request can return to the running application. The [Linux runner](linux.md) uses a same-user socket. OpenMeister 36 Beta can run alongside OpenMeister40 and OpenWMI. Earlier IDs are distinct installations. Use [document handling](documents.md) to verify file scope.

```sh
work=$(mktemp -d)
swiftc macos/Runner/MacInstance.swift tool/test_macos_instance.swift -o "$work/locks"
"$work/locks"
```

This test uses temporary folders only. The [verification record](verification.md) describes observed platform coverage.
