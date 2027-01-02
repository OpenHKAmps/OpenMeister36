# GM36 command limits

**Beta.** No physical GrandMeister 36 has been tested. The [manual chart](gm36-parameters.md) describes MIDI controls. The [official app](research.md#installed-app-inspection) and [frame reference](gm36-protocol.md) explain the message formats. Our safety checks and confirmation prompts are OpenMeister36 features.

## Before a command

Connect in Monitor. Opening a MIDI port only identifies the adapter. The editor must request and receive the GM36 panel and settings on the same single-input, single-output wired interface. Firmware discovery is separate. An identity reply alone cannot enable commands. Split, network and recognized wireless routes support monitoring and reads. A disconnect or conflicting model cancels permission. Automatic retries never replay writes.

Check that the physical Store light is off. MIDI cannot establish this. An armed head can interpret a program selection as a request to overwrite a preset. A jack signal says nothing about the cabinet at the other end. Keep a suitable load connected and other controllers idle during output tests.

## What each action sends

CC numbers are decimal. Wire commands in hexadecimal are labeled SysEx.

| Action | Message | Action and result |
| --- | --- | --- |
| APP edit or Monitor preview | No tone command | Edits a local draft. Save before replacing it. |
| [Compare in AMP](editor.md#compare-revert-and-redo) | Read only | Tap uses a cached reference or requests one stored slot (SysEx `00`). Hold requests the full bank (SysEx `01`). Neither sends a Program Change. |
| Live, Revert and Redo | SysEx `04` for levels, delay time and packed modulation. CC 31, 52–55, 63 and 64 for channel and switches. | Opt in for this connection. These 21 controls change the sounding tone. [Native field list](gm36-protocol.md#live-parameters). |
| Audition | A sequence from the Live list | Starts immediately with Live enabled, without storing. An interruption can leave partial edits. |
| Pedals | CC 7 or 20 | Stage the position and tap **Send** with the displayed value. Delivery gives no pedal readback. |
| AMP mute | CC 9 | One tap, no dialog. Read settings and skip an already satisfied request. Sending stops Live. Verify global mute changed and the three effect bypass flags stayed unchanged. |
| [Recall](editor.md#browse-banks-and-presets) | Program Change 0–127 | PRESET and A–D act directly in AMP. The list offers **Recall N**. Local Preview and armed Store block direct recall. Check settings before and after. Require two matching panel replies at the requested slot. |
| Power Soak | CC 30 | Selecting a step applies it directly. Verify panel and settings. Powered output and recall require a current jack signal. Verify the cabinet yourself. |
| AMP routing, Global EQ or Global Power Soak | SysEx `50` | Routing uses **Apply changes**. Global EQ and routing or EQ defaults apply directly. Global Power Soak applies directly after the [firmware check](gm36-protocol.md#identity-and-firmware) and jack check. Check settings before and after each write. |
| Store or restore | Addressed SysEx `40` for each changed slot | Confirm once with **Store** or **Restore** after two matching bank reads. No unattended retry. |

The [Live list](../lib/midi/live_controllers.dart) and [final transport checks](../lib/midi/guarded_write.dart) are independent of the list of decodable messages. SysEx `04` parameter numbers and ordinary CC numbers belong to different message formats. Never promote an internal Store, Learn or factory command to a Live control based on a matching number.

A deliberate change to Modulation Intensity, Delay Level or Reverb can also send its paired switch. Repeating the same value preserves bypass. Incoming level reports never trigger a switch write. If a native level conflicts with its switch, the editor waits 250 ms after the last change and requests settings when the route is idle. A full configuration report supplies the current bypass flags. The [workstation tests](../test/gm36_workstation_test.dart) use local drafts and a simulated amp.

[Native grants](../test/gm36_native_permit_test.dart) restrict each edit to the current wired route. A CC-only test session can use CC 1, 4, 12, 21–29, 31, 52–57, 63 and 64. Such a session can lose a low bit. It cannot pass arbitrary SysEx through the CC sender.

## Store and MIDI Learn in the official app

[GM36Remote 1.1.0 (25020601)](research.md#installed-app-inspection) uses decimal field IDs inside SysEx command `04` hex. These findings come from static ARM64 inspection. Standard CC16 and CC80 use separate messages.

- **Hold Store.** The AMP branch of `storeEditPreset` calls `sendStorePreset` (`0x10002fad4`) which constructs field 16 with value 127. The outgoing payload contains no slot address. In the opposite direction, the receive handler at `0x100031728` compares a Store report’s value with the edit preset number. A received slot number cannot be reused as an outgoing Store value.
- **Tap Store.** The Store button sets the configuration’s MIDI Learn flag. The field 80 getter `midiCtrlMidiLearn` (`0x10002ad20`) encodes off as 0 and on as 127. Its setter treats values above 126 as on. The settings report separately carries Learn in byte 2, bit 0. This is part of Store destination selection. It provides no evidence of assignable knob mappings.

OpenMeister uses [incoming Store guards](../test/gm36_wired_test.dart) and conservatively treats field 80 or CC80 values of 64 and above as armed. Store uses addressed records (`40` hex) with explicit destinations and readback. Neither native field is enabled for output. No physical GM36 acceptance or slot behavior has been verified.

To verify the distinction, capture tap, cancel and hold separately against an isolated simulated peer. Record both directions and check for Program Change and configuration messages. A hardware check would need a known expendable slot, a verified original bank and a full comparison after restoration. An armed amp can overwrite a slot on Program Change.

## Stored presets

A single Store saves a bypassed effect at zero because the preset has no independent on/off field. Enable Modulation, Delay or Reverb before saving to keep its level. Arming Store leaves the draft intact. Compare copies the saved tone and a raw restore keeps every original level.

1. Read the entire bank twice and require an exact match. Preserve the original bytes in a protected local backup before writing.
2. Compare the reviewed source against all 128 records. Skip identical records. Show each changed Power Soak level by slot in the confirmation. The addressed `40` record carries the source level. A reserved-bit change blocks the whole plan. The write sends no CC30, Program Change, panel edit or global settings command.
3. After approval, recheck the whole bank once. Read each destination again immediately before writing it. Require the expected acknowledgement and an exact slot readback. Check the entire resulting bank before reporting success.
4. If interrupted, use transfer history to compare the device with the original and intended results. Resolve uncertain slots before planning another transfer. Restarting never resumes writes automatically.

For an existing recording, use [offline command replay](command-replay.md) or [read-only diagnostics](probe.md) according to its format. The [session tests](../test/gm36_wired_test.dart), [transfer tests](../test/gm36_transfer_test.dart) and [bank workflow tests](../test/gm36_bank_workflow_test.dart) use synthetic data. See [device controls and recovery](device-controls.md) for the user workflow. Physical response, audible results and official file interoperability remain unverified.
