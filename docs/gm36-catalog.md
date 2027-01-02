# GrandMeister 36 libraries

The standalone GM36 editor keeps its own local libraries. Opening and managing them sends no MIDI. New libraries contain 128 unnamed slots. Each starts with the amp dials at 50%, effects off, Delay Time at 51 ms and Speaker Off. The editor shows **Empty preset** or **No name** without saving that text as a title. Factory presets and Apple app resources are not included.

## Use Libraries

- Tap a title to open its stored active slot. In **Edit** mode, tap a title to select it while keeping the list visible.
- Tap **+** to create a blank 128-preset library or import a file. On desktop and web use **Share** to export the selected library. On mobile select the format first, then use the native share sheet.
- **Edit** reveals drag handles and row menus for rename, duplicate, move and delete. For an editable library, choose **Manage presets** from its row menu or select it and tap **Manage** on the bottom bar. In the [two-pane editor](preset-manager.md), tap **Manage** at the top on wide screens to reveal additional tools. The GM36 comparison uses the 18 W and 36 W settings.
- A lock marks a protected library. Duplicate it for editing. Backing up a protected copy replaces the generated date suffix on the new copy so timestamps do not accumulate. Confirming deletion saves a protected recovery copy first. To restore that copy locally, duplicate it.
- Choose **Select**, check several libraries, then choose **Export** or **Delete**. The desktop and browser export multiple memories together as a ZIP of numbered `.gm36memory` files. Extract them before import. Mobile uses the system share sheet. A protected library, the editor’s starting library and the active selection are export-only in this view.
- Imported titles receive a number when the title is already used. External documents open in the background. A file picked in Libraries becomes active unless APP has edits or undo history to preserve.
- On AMP, an exact match at the same slot in APP supplies a name. Otherwise a unique protected reference can supply it. Conflicts, an unread bank or an unmatched slot show the bank and letter. The display name cannot establish the current program.

## Preset catalogue

Choose **Libraries → + → Preset catalogue**.

**Read factory presets from amp** requires a verified wired GM36. This beta feature still needs a physical GM36 tester. It saves a read-only **Factory presets (GM36)** reference and preserves the original factory report separately from user backups. The current library and the amp’s stored presets stay unchanged. Reading the same report again adds no duplicate. Choose **Duplicate** to edit a copy.

The pinned `factory.gm36` is a [community file](gm36-libraries.md#verification-on-december-27-2026). No verified GM36 manufacturer pack is bundled. Use **Copy link** for the external URL. **Download** checks the file against the pinned SHA-256 before adding it as a reference. The [manufacturer’s Deluxe 40 packs](https://hughes-and-kettner.com/presets/) are for another model.

Use **Choose bank** for a local `.gm36`, `.gm36memory` or complete GM36 `.syx`. Valid files are added immediately. The catalogue checks the SHA-256 digest and flags unverified sources. A matching digest identifies the pinned bytes, without authenticating the original author. The catalogue keeps a protected reference and avoids adding the same content twice. It leaves the current library selected. Duplicate a reference to edit it.

## Compare all 128 slots

With an amplifier or simulator connected, hold **Compare** for three seconds. The editor reads the entire bank once and compares it with the saved APP library. It sends no writes and creates no backup.

To compare the **last received snapshot** without sending MIDI, open **Global Settings → Compare stored bank with APP**. Use **Read GM36 bank** first if there is no snapshot. Read again if someone changed a stored preset after the snapshot arrived. For a single changed slot after reconnecting, see [which backup Compare uses](backup-fidelity.md#which-backup-does-compare-use).

Offline, holding **COMPARE** offers a second saved library. You can also open **Libraries → Edit** and choose **Compare with active** on another row, including a protected backup. Both paths leave the active library and any unsaved panel edits alone. Save edits first to include them.

**Compare Memories** keeps both memory names above their columns as you scroll. The active library appears on the left and the other library on the right. When checking a bank, AMP or Simulator appears on the left and the APP library or transfer target on the right.

The view is read-only. Each slot shows how many fields differ. Expand it to compare the right column with the left.

- A green up arrow means the value on the right is higher. A red down arrow means lower. Hover or press and hold for the difference. Levels are compared at native precision even when percentages match. **Show exact values** is on by default. Turn it off to hide the stored steps beside the percentages.
- Noise Gate, Boost and FX loop show **Off** in gray and **On** in blue. Channel changes and switches to or from **Silent** have no direction.
- **All changes** filters by **Increased**, **Decreased** or **Other**. **All controls** groups fields under **Amp** (including Boost and Noise Gate), **EQ**, **Effects** (including FX loop), **Power Soak** and **Details** (names, authors and reserved bits). A field must match both filters.

Search the remaining slots by preset name, author, control, value, bank and letter (`32D`) or exact slot (`#128`). A single match opens automatically. **Expand all** and **Collapse all** apply only to matching slots.

Use the info button to see what the comparison includes. [The report](../lib/library/gm36_comparison.dart) detects single steps hidden by MIDI CCs. It compares names and authors only between libraries, and opaque record bits only when both sides have original bank reports. Fractional archive differences that round to the same wire value are outside the report. The simulator transfer check compares raw records and can also flag opaque bits absent from an editable library.

[Comparison tests](../test/gm36_comparison_test.dart) use synthetic records. [Remote tests](../test/gm36_remote_test.dart) verify a single fresh read on hold and no extra requests when comparing the cached bank. Physical hardware and agreement with the official app remain unverified.

## File compatibility

See the [GM36 serialization evidence](gm36-libraries.md) before exchanging files with other software. Keyed `.gm36memory` export is experimental. [Official app re-import on Mac](verification.md#official-app-re-import-on-mac) passed for one writable bank. File exchange on a physical iPad remains untested. Text `.gm36` and single-preset `.gmp` records do not identify their model. Confirm the source before importing. A single preset goes into slot 1 of a new library. Under **Share → Active preset (.gmp)** check **Saved slot** before exporting. The library open in APP uses the slot selected on entry. Other libraries use their own saved index. Store edits first to include them.

A complete GM36 `.syx` device report creates a protected library and retains the exact received bytes. Use **Original backup** to export them. A duplicate is an editable conversion and carries no original dump. A saved file proves neither that it came from a particular physical device nor that the hardware accepts a restore.

The [native receiver](../lib/storage/gm36_incoming.dart) accepts self-identifying GM36 keyed archives and SysEx reports. An OS integration must also supply the filename to identify text files. Use the picker if a platform only supplies bytes. The native receiver rejects foreign keyed archives, GM40 SysEx and filenames ending in `.gm40` or `.gm40memory`. Use [Library → + → Import](editor.md#import-a-deluxe-40-library) for a `.gm40memory` conversion.

## Persistence and verification

[The catalog](../lib/storage/gm36_catalog.dart) uses the `gm36-memories` namespace under application support or a separate IndexedDB database. Every `.g36` record stores a versioned, model-tagged payload and a SHA-256 digest. This detects accidental corruption without authenticating provenance. Malformed records stay on disk. Stale-window writes are rejected. Names can repeat because order and active selection use independent record IDs. Protected additions are read back before success is reported.

The [automated checks](../test/gm36_catalog_test.dart) use temporary storage, synthetic reports and a mocked OS channel. They cover restart, concurrent edits, corruption, recovery copies, exact backup retention, format separation, draft commits, incoming document batches, and tablet and phone layouts.

The visual reference is [GrandMeister 36 Remote 1.1.0, screenshot 3](https://apps.apple.com/us/app/id821492063). A 1024 × 748 local render excluded the system status bar. The list uses a 15-point leading inset, 44-point rows, a check mark, Edit, and bottom share, delete and add controls. The system share sheet, font metrics, extra management actions and platform-specific layouts can differ. Private reference images and test renders are excluded from Git.

[The browser test](../test/browser/gm36_catalog.dart) exercises a separate Chrome IndexedDB origin. It verifies reload through a second catalog instance, active slot, order, exact raw bytes and stale edits. The test passed with a lifecycle-channel warning after completion. File dialogs, share sheets and official application compatibility require separate checks.

```sh
flutter test --no-pub test/gm36_catalog_test.dart test/gm36_comparison_test.dart test/gm36_remote_test.dart
flutter test --no-pub --platform chrome test/browser/gm36_catalog.dart
```
