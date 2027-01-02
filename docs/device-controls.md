# GrandMeister 36 device controls and recovery

**Beta.** OpenMeister36 can change the sounding tone, output power, settings and stored presets. [Verification](verification.md) covers software and synthetic MIDI. No physical GM36 has been tested. Practice with the [simulator](midi.md) first.

## Read-only session

1. Check the model and [connect both MIDI directions](midi.md#wired-setup). Select **AMP**. For writes, use one eligible wired duplex interface. **GM36 connected** means the amp answered the tone and settings requests. Two units can share a port and report the same model.
2. Leave **Live edits** off. Avoid PRESET and A–D on the AMP panel. These can recall a sound with Live off. Avoid mute, Audition, pedal sends, settings changes and transfers. Keep other controllers idle.
3. In **Global Settings**, use **Read current tone** for the sounding edit buffer and settings, **Read amp settings** for configuration alone, or **Read GM36 bank** for the stored presets. Save local Monitor edits before refreshing the tone.
4. In AMP, **Backup selected memory** starts two bank reads immediately. Matching replies create a protected copy. Export the [original report](backup-fidelity.md) before making changes. A single read or comparison never creates this backup.
5. Tap the top red display, choose an AMP slot and select **Preview**. Subsequent steps stay local. Use **Read current tone** to return to the sounding tone.

## Sound and settings

Before sending commands, turn down Master, check that the physical Store light is off and leave MIDI Learn off. A MIDI report cannot confirm the Store light. Review the [command limits](commands.md) for each action.

- **Live edits** in Global Settings requires AMP and a current tone. Exit Compare and cancel Store. Match the APP channel to the AMP channel unless AMP Omni is on. Enabling Live discards unsent Monitor changes. Save them to APP first. Further supported edits, Revert and Redo go straight to the amp.
- **Audition APP slot** uses the current APP draft. Prepare it in APP, switch to AMP, enable Live and tap **Audition APP slot** in Global Settings. The action starts immediately and can change volume. The editor reads settings, sends the channel first and skips Presence and Resonance when Global EQ is on. It sends no power, pedal, mute or Store command. It refreshes the tone afterward and turns Live off. An interruption can leave some changes in effect.
- **Global Mute** takes one tap in AMP. There is no confirmation dialog. Turn down Master before unmuting. The app reads settings and requests the opposite of the displayed state only if needed. Sending the command stops Live. If the result is uncertain, read amp settings again before tapping. In APP the switch is local.
- **Edit amplifier settings** — Choose **Apply changes** to send the selected AMP MIDI channel and Omni together. After successful readback the APP routing follows those values. **Global EQ** applies immediately. Selecting a routing or EQ default applies it directly. See [settings](settings.md#on-the-amplifier).

## Expression pedals

Open **Global Settings → Expression pedals**. Last input shows a received CC 7 or CC 20 value. It can include an echo. Changing APP channel or Omni clears the readings. In Simulator, drag to try a position. On an eligible wired route, drag to stage a value. Check the channel and tap **Send** with the displayed value, for example **Send 64**. There is no further prompt. Other routes offer monitoring.

Delivery cannot confirm pedal position. Volume and Gain are separate from the pedal inputs. Sending 127 does not guarantee restoration of the starting tone.

## Recall and Power Soak

Save any edits you want to keep. Return to the current AMP tone and exit Compare and Store. Check the physical Store light yourself. The editor blocks Program Change when it detects an armed amp, which could otherwise overwrite a preset.

- **[PRESET and A–D](editor.md#browse-banks-and-presets)** recall directly after checks. BANK only stages a bank. For a manual choice, tap the top red display and select a slot. **Preview** stays local. **Recall N** loads the preset on the amp. Recall ends Live and can replace unsaved edits, change volume and switch output power.
- For a single output change, choose **Global Settings → Set amplifier Power Soak** or use the AMP faceplate. Tap a wattage label to apply it directly, or tap the dial to choose Speaker Off, 1 W, 5 W, 18 W or 36 W. Selecting a level applies it immediately. The **Global Power Soak** switch changes whether presets share one setting.

Keep Speaker Off without a suitable cabinet. Recall, powered output and Global Power Soak changes require a positive jack indication. Verify the cabinet yourself. A plug alone cannot establish this. After a jack change, choose **Recheck speaker jack** and refresh the current tone. Speaker Off applies directly even without a jack signal.

The editor checks settings before sending and again afterward. Recall requires two matching panel replies at the selected address. A Power Soak change requires a panel reply showing the selected step. If a check fails, verify the amp before deciding what to do next.

## Store or restore

These steps apply to a physical GM36. In **Simulator**, choosing a Store destination or starting Transfer applies the change immediately. Hold **Compare** first to review the simulated bank.

1. For one preset, [select a Store destination](editor.md#choose-a-store-destination) in AMP. For a bank, select the saved library or protected backup and choose **Transfer APP memory to AMP**. Store APP edits locally before transferring a bank.
2. The editor saves two matching reads as one protected backup. Review the changed slots. With no differences, it shows a comparison and sends no write. Canceling review leaves the backup intact.
3. Store and ordinary APP transfers keep each destination’s reserved bits. A raw backup with different reserved bits blocks the whole transfer. Choose **Compare changes** to inspect it.
4. **Power Soak changes** lists each affected preset by number, bank and letter with its old and new levels. Check the direction and destination, then choose **Store** for one preset or **Restore** for a bank. This is the only confirmation.
5. The editor rechecks the bank and each destination before writing, then requires an acknowledgement and exact slot readback. Completion requires all 128 slots to match. Read the current tone again before editing.

Store saves the selected tone’s Power Soak level. Restore uses the levels from the saved APP library or backup. The preset write sends no command to change current output, recall a preset or edit global settings. A later recall can use the new level unless Global Power Soak overrides it.

## Interruption

**Stop transfer** stops further writes. A command already sent may have reached the amp. Keep the original backup and check the same amplifier and ports before reconnecting.

Open **Global Settings → Transfer history** and select the attempt. The app reads all 128 slots without replaying commands. **Applied** slots match the target. **Unchanged** slots in the plan match the original. **Conflicts** differ from both and include unexpected changes outside the plan.

Review conflicts against the [original backup](backup-fidelity.md#after-a-transfer) before starting another operation. There is no automatic retry, continuation or rollback. If all slots matched but saving history failed, **do not repeat the transfer to update history**.
