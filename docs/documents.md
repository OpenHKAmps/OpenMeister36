# Opening GM36 documents

The [incoming receiver](../lib/storage/gm36_incoming.dart) validates documents after the catalog opens. An external open adds a local record and preserves the current draft. Choose it under Libraries. An explicit in-app import selects the new record. Keep the original file.

The picker supports [GM36 memory, text and preset formats](gm36-libraries.md) plus complete GM36 SysEx bank reports. A valid raw report becomes a protected backup with its original bytes. Imports must be nonempty and at most 4 MiB. Text imports need the filename extension `.gm36` for a bank or `.gmp` for a single preset in slot 1 of a new library. Text formats have no dependable model tag. Use only known GM36 text files. To [convert a Deluxe 40 library](gm36-libraries.md#deluxe-40-import), select a .gm40memory file in Library → Import. File delivery never triggers MIDI.

## Apple hosts

macOS and iOS import the [official app’s declared type](research.md#installed-app-inspection) for `.gm36memory`, UTI `com.de.synergetik.GM36Remote.gm36memory` and MIME type `application/gm36remote`. Matching metadata alone cannot verify an official round trip. For other formats use the in-app picker. iOS opens a copy. Native handoff is separate from the share sheet.

## Windows

The [Windows runner](windows.md) accepts local files on startup and drag and drop. Use `.gm36memory`, `.gm36`, `.gmp` or a complete GM36 bank in `.syx`. Launching another process differs from dropping files onto the current window. Use a local copy for cloud documents and see [Windows smoke tests](windows-smoke.md).

## Android, Linux and web

Android accepts VIEW and SEND from compatible providers, including `application/gm36remote` and legacy `application/x-gm36memory`. The [Linux runner](linux.md) accepts local documents. Android and Linux can supply a display name with bytes for text format detection. Web uses the app picker. Availability depends on the platform and MIME information.

Exports use the native share sheet on Android and iOS, and a save dialog or browser download elsewhere. The editor labels `.gm36memory` exports as `application/gm36remote` and other files as `application/octet-stream`.

Verify new imports with synthetic files. Check active selection, the original bytes and the stored record independently. See [catalog tests](../test/gm36_catalog_test.dart) and [historical platform evidence](verification.md#historical-platform-evidence).
