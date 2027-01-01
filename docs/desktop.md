# Desktop use

OpenMeister 36 Beta uses `org.openhkamp.openmeister36`. Earlier development builds used `org.openmeister.gm36`. The old catalog stays in place. A physical GrandMeister 36 has not been verified. Start with [MIDI setup](midi.md) and review [command limits](commands.md).

Windows uses the existing GM36 catalog under the previous publisher directory when there is no current catalog. The browser keeps its original IndexedDB key. Neither change copies or merges libraries.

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
