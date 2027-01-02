# GrandMeister 36 backup and library fidelity

**Keep the original SysEx file for exact recovery.** A GM36 bank contains all 128 stored presets. Unsaved panel edits, global settings, names, authors and the sounding program are outside the bank. No physical GM36 restore or file exchange on a physical iPad has been verified.

## Make a backup

- In **AMP**, tap **Backup selected memory** to start both reads immediately. Two matching bank reports create a protected library containing the original 4,108 bytes and a conversion of all 128 presets. The simulator also uses two reads of its own bank.
- In **APP**, store any draft first. **Backup selected memory** protects a copy of the selected saved library without switching to it. If the source already has an original report, the copy retains those bytes.
- In **Library**, select the protected backup and choose **Share → Original backup (.syx)**. Keep this file outside the app before clearing browser storage or changing installations. Duplicate the library for editing. A duplicate carries the converted presets only.

## Choose an export

| Format | What survives | Limits |
| --- | --- | --- |
| Original backup (`.syx`) | Complete report including reserved bits, framing and checksum | Only available when the original report is retained. Route and capture history stay local. |
| Memory (`.gm36memory`) | 128 presets, fractional archive values, names, credits, saved active index and read-only flag | Experimental. Excludes the raw bank and route history. |
| Select → Export | One saved `.gm36memory` per library, including protected selections | Extract a multi-library ZIP before importing. Export raw reports separately. |
| Text bank (`.gm36`) | Known settings at device resolution and supported text labels | Unnamed slots receive fallback labels. Archive fractions, saved selection, protection and reserved bits are lost. |
| Active preset (`.gmp`) | One saved text record | Check the saved slot before exporting. Import places it in slot 1 of a new library. |

The [catalog](../lib/storage/gm36_catalog.dart) checks the local record digest and verifies that a retained report agrees with all 128 converted presets when writing and reopening a backup. Unreadable records are preserved with a warning. These checks cannot authenticate the source. See [format limits](gm36-libraries.md) and [document handling](documents.md).

## Which backup does Compare use?

When reconnecting, the editor selects the newest explicit AMP backup recorded for that route. The route is based on the selected ports and any network endpoint. Simulator has its own history. Check the actual amplifier each time because another device can use the same interface.

Capture time and route are separate from the title. Imported files, APP copies, automatic pre-write backups and records without capture metadata cannot replace this reference. If a connection has no reference, its first explicit AMP backup supplies one. Later backups become candidates on reconnection.

The editor needs a known slot and a current stored bank to detect changes. Use **Read GM36 bank** if necessary and **Preview** to select a stored slot. When its known settings differ from the reference, **Compare** shows the earlier saved tone. With Store unarmed, holding **Store** for three seconds offers different actions.

| State | Source → destination |
| --- | --- |
| Compare off | Current stored AMP slot → same numbered slot in the writable APP library. The editor backs up APP first and preserves the destination name and credit. Unsaved panel edits are excluded. |
| Compare on | Earlier backup slot → same AMP slot. A physical write requires a fresh review. Simulator restores the slot immediately. |

To save an edited draft instead, leave Compare off, tap Store once and [choose the destination](editor.md#choose-a-store-destination). Once synchronized, the slot stays clear until its stored settings change again. If the route, stored tone or destination changes during confirmation, review the slot again. Hold Compare for a separate bank-wide comparison against APP.

## After a transfer

The [wired review](device-controls.md#store-or-restore) preserves each destination's reserved bits for individual Store and ordinary APP banks. A full raw backup supplies its own reserved bits. A mismatch in those bits blocks the whole physical transfer. The editor saves the source Power Soak levels and lists any changes in the confirmation. A successful simulator restore cannot qualify a wired transfer.

Use [Transfer history](device-controls.md#interruption) on the same route after an interruption. If progress is unreadable, the original and intended snapshots can still support a fresh comparison. An unreadable plan makes that entry unavailable. Keep the protected library and external report. If all slots matched but the final history update failed, repeating the write can overwrite newer changes.

## Offline rehearsal

To practice from a verified capture without opening the editor, use [offline restore rehearsal](probe.md#rehearse-a-restore-offline). To inspect two original exports, use the [raw bank comparison](probe.md#compare-two-original-reports).

Select [Simulator](midi.md), back up AMP and export the original. Change a synthetic slot and **Store** it. Open the protected backup in Library, use **Compare** to review differences, then choose **Transfer APP memory to AMP** to replace the simulator bank immediately. The simulator reads back the complete bank and checks every byte. This exercise replaces the synthetic bank and discards unsaved simulator changes.

The [backup tests](../test/gm36_backup_fidelity_test.dart) check export precision and reject an archive that differs from its report by one bit. [Reconnection tests](../test/gm36_drift_test.dart) cover both copy directions. [Bank workflow tests](../test/gm36_bank_workflow_test.dart) use synthetic endpoints for review, interruption and recovery. See the [verification record](verification.md) for platform results.
