# GrandMeister 36 memory exchange

The GM36 editor uses [Gm36Library and Gm36Preset](../lib/library/gm36.dart).
These types project controls through the [GM36 definitions](gm36-parameters.md).
The [archive fields](../lib/library/archive.dart) preserve precision separately from
[plain text records](../lib/library/text_records.dart). The keyed decoder
checks model tags and rejects mixed arrays. No importer sends MIDI.

## Saving in the official GM36 app

After opening a library in GM36Remote, **select the preset from the red name display before editing**. Check that the lower preset number matches. If it differs, avoid Store. In a [test on Mac](verification.md#first-store-in-gm36remote), holding Store while the numbers differed replaced the selected tone with an empty preset. Selecting the slot first preserved the tone and saved the edit.

## Deluxe 40 import

Open **Library → + (Add library) → Import** and select a `.gm40memory` file. **Import copy** adds all 128 presets as a separate GM36 library. **Cancel** adds nothing. Neither action changes the original file or the amp.

The review shows the two Power Soak settings that change. Speaker Off, 1 W and 5 W stay the same.

| Deluxe 40 | GM36 copy |
| --- | --- |
| 20 W | 18 W |
| 40 W | 36 W |

If you have unsaved APP edits, undo history or an armed Store, the current library stays open. Otherwise the copy becomes active. Names, credits, fractional settings, the active slot and read-only status carry over.

Export the copy as `.gm36memory`. OpenMeister40 can convert it back through its own **Library → Import**. Automatic file opening, catalogue recovery and raw SysEx backups remain model-specific. Identical settings can sound different on the two amps.

## Source and format limits

| Format | Supported behavior | Evidence and gaps |
|---|---|---|
| `.gm36` | Read and write 128 numbered UTF-8 blocks. Accept the legacy `treeble` alias. Emit `treble`. | The [community example](https://github.com/fredzo/Hughes-KettnerRemote/blob/e3cc8535f6580f92db546e56bc423d550449660d/Hughes%26KettnerRemote/resources/factory.gm36) and a [2016 user discussion](https://handkusers.forumotion.com/t244-share-attach-gm-36-presets-here) describe text files. No embedded model identity. Select only files known to match the amp. |
| `.gm36memory` | Read and write keyed archive v1 with `GM36Memory`, `GM36Preset` and `readonly`. Preserve author, nil names, active index, fractional values and speaker state. | [Official app re-import on Mac](verification.md#official-app-re-import-on-mac) passed for one synthetic bank. Physical iPad exchange remains untested. |
| `.gm36` with one JSON object per line | Import 128 complete objects with zero-based integer `nr`, boolean switches and canonical selector positions. Export in standard text blocks. | [Ctrlr parser](https://github.com/fredzo/Hughes-KettnerRemote/blob/e3cc8535f6580f92db546e56bc423d550449660d/Hughes%26KettnerRemote/lua/loadData.lua) supplies the field mapping. Only synthetic JSON fixtures tested. The originating application and its file extension remain unknown. |
| `.gmp` | Read and write one text record. | Additional OpenMeister compatibility path based on the single-record [text format](../lib/library/text_records.dart). No official GM36 support established. |

Complete text banks require unique numbers 1–128. JSON input requires 0–127.
Partial banks are rejected to avoid synthesizing missing tones. The text
format cannot retain archive-only metadata and fractional steps. Ctrlr can
drop authors, truncate names containing equals signs and interpret Unicode
differently. Preserve the original file. The two Power Soak selectors above
5 W correspond to 18 W and 36 W on this model. For exact reserved bytes
retain the original [GM36 SysEx dump](gm36-protocol.md).

[Cloud of Tone](https://hughes-and-kettner.com/presets/) identifies its
GrandMeister banks as Deluxe 40 files. No GM36 manufacturer catalogue or
verified factory download was located. No GM40 artist presets are offered
as GM36 data. No preset content or third-party code was incorporated.

## Text banks and presets

Use **Library → + (Add library) → Import** for a `.gm36` bank or a single `.gmp`. A single preset opens in slot 1 of a new library. Use [Manage presets](preset-manager.md) to move it elsewhere. Store pending edits before exporting. The [backup guide](backup-fidelity.md#choose-an-export) explains which format to use for original reports or full archive precision.

The [text parser](../lib/library/text_records.dart) accepts UTF-8 files up to 4 MiB with one `[preset]` section per record. Write one `key=value` per line. Order is flexible. Blank lines and whole-line comments beginning with `#` or `;` are ignored. In a bank, `number` must cover 1–128 exactly once. In a single preset, a valid number is optional and does not choose the destination.

Every section needs a nonempty `name` of up to 64 UTF-16 units and all 18 numeric fields below. An optional `author` can have 1–1,024 units. Outer whitespace is trimmed. Embedded control characters, repeated keys, unknown keys and incomplete records are rejected. Export gives unnamed slots a fallback name and omits blank credits.

| Fields | Decimal values from 0 to 255 |
| --- | --- |
| `gain`, `volume`, `bass`, `mid`, `treble`, `presence`, `resonance` | Native level. The legacy spelling `treeble` is accepted. |
| `reverb`, `delayLevel`, `delayFeedback`, `modIntensity`, `delayTime` | Native level or time code. Use the [time conversion](gm36-parameters.md) for milliseconds. |
| `modType` | Effect index × 64 plus speed 0–63. |
| `channelType`, `powerSoak` | Round to the nearest channel index × 42 or output index × 31. The maximum indices are 3 and 4. |
| `channelBoost`, `noiseGate`, `fxLoop` | Zero means off. Other inputs mean on. Export uses 0 or 127. |

These are file values. Consult the [controller chart](gm36-parameters.md) for live MIDI. The [archive tests](../test/gm36_archive_test.dart) cover both text and binary paths.

## GM36Remote 1.1.0 (build 25020601)

The [installed app](research.md#installed-app-inspection) declares `.gm36memory` as
`com.de.synergetik.GM36Remote.gm36memory` with MIME type
`application/gm36remote`. Its archive encoder uses the lowercase
`readonly` Boolean. Earlier OpenMeister files and the
[community serializer](https://github.com/fredzo/Hughes-KettnerRemote/blob/e3cc8535f6580f92db546e56bc423d550449660d/Hughes%26KettnerRemote/lua/saveData.lua)
use `readOnly`. OpenMeister accepts either spelling, rejects a record
containing both, and writes `readonly`. Model class checks still apply.
The [schema test](../test/gm36_archive_test.dart) covers the integer,
Boolean, object and float keys observed in the v1 encoders. These checks
do not establish how the official app interprets each parameter value. See [opening documents](documents.md) for platform support.

## Verification on December 27, 2026

These checks predate the switch to lowercase `readonly`. They do not verify current exports with the community reader.

The original community text resource at revision `e3cc8535f6580f92db546e56bc423d550449660d`
has SHA-256 `fbca86eb30e4f2734a795f44c55b2d47fdeb49c98fb0e61bda428c27abaa45f0`.
There was no identified project-wide license. A private local compatibility
check ran the original Lua serializer and parser under Lua 5.5.1 with
adapters for the legacy math, bit and in-memory byte access APIs. The
test did not run the full Ctrlr application. The earlier private archive recorded inputs, scripts, outputs,
versions and hashes under `.research/gm36-libraries/` and `.research/protocol/`.

1. The Lua serializer converted the community text example to a keyed bank.
   Both imports in OpenMeister yielded identical names and all 18 raw
   control values across all 128 slots.
2. The original Lua reader loaded both OpenMeister re-exports. All 2,560
   fields per file matched the source, including slot number and name.
3. Apple Foundation decoded both binary archives with local surrogate
   classes. This check did not use GM36Remote or a physical amp. See the later [GM36Remote tests on Mac](verification.md#official-app-re-import-on-mac).

Run the public synthetic fixtures with
`flutter test test/gm36_archive_test.dart`.
They cover cross-model rejection, full resolution, metadata, text aliases,
malformed records and JSON validation.
