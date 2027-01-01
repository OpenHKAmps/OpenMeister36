# GrandMeister 36 device controls and recovery

**Beta.** OpenMeister36 can change the sounding tone, output power, settings and stored presets. [Verification](verification.md) covers software and synthetic MIDI. No physical GM36 has been tested. Practice with the [simulator](midi.md) first.

## Read-only session

1. Check the model and [connect both MIDI directions](midi.md#wired-setup). Select **AMP**. For writes, use one eligible wired duplex interface. **GM36 connected** means the amp answered the tone and settings requests. Two units can share a port and report the same model.
2. Leave **Live edits** off. Avoid **Global Mute** and all commands that change the amp, including Audition and transfers. Mute can operate with Live off. Keep other controllers idle.
3. In **Global Settings**, use **Read current tone** for the sounding edit buffer and settings, **Read amp settings** for configuration alone, or **Read GM36 bank** for the stored presets. Save local Monitor edits before refreshing the tone.
4. Choose **Backup selected memory → Read twice** in AMP for a protected copy. Export the [original report](backup-fidelity.md) before making changes. A single read or comparison never creates this backup.
5. Pick an AMP slot and choose **Preview** to browse without recalling it. Use **Read current tone** to return to the sounding tone.

## Sound and settings

Before sending commands, turn down Master, check that the physical Store light is off and leave MIDI Learn off. A MIDI report cannot confirm the Store light. Review the [command limits](commands.md) for each action.

- **Live edits** in Global Settings requires AMP and a current tone. Exit Compare and cancel Store. Match the APP channel to the AMP channel unless AMP Omni is on. Enabling Live discards unsent Monitor changes. Save them to APP first. Further supported edits, Revert and Redo go straight to the amp.
- **Audition APP slot** uses the current APP draft. Prepare it in APP, switch to AMP, enable Live and confirm Audition in Global Settings. The editor reads settings, sends the channel first and skips Presence and Resonance when Global EQ is on. It sends no power, pedal, mute or Store command. It refreshes the tone afterward and turns Live off. An interruption can leave some changes in effect.
- **Global Mute** takes one tap in AMP. There is no confirmation dialog. Turn down Master before unmuting. The app reads settings and requests the opposite of the displayed state only if needed. Sending the command stops Live. If the result is uncertain, read amp settings again before tapping. In APP the switch is local.
- **Edit amplifier settings** reviews the AMP MIDI channel and Omni together. After successful readback the APP routing follows the change. **Review amp defaults** offers separate reviews for channel 1 with Omni on, Global EQ off and, on eligible firmware, Global Power Soak off. See [settings](settings.md#on-the-amplifier).

## Expression pedals

Open **Global Settings → Expression pedals**. Last input shows a received CC 7 or CC 20 value. It can include an echo. Changing APP channel or Omni clears the readings. In Simulator, drag to try a position. On a verified wired route, stage one value, review the channel and type the displayed phrase. Other routes offer monitoring.

Delivery cannot confirm pedal position. Volume and Gain are separate from the pedal inputs. Sending 127 does not guarantee restoration of the starting tone.

## Recall and Power Soak

Save unsent changes first. Return to a current AMP tone and exit Compare and Store. An armed physical Store can turn a Program Change into a preset overwrite.

- To recall, select an AMP slot and choose **Review recall**. Check both the slot number and bank letter. A preset can change volume and power.
- For a single output change, choose **Global Settings → Set amplifier Power Soak** or use the AMP faceplate. The GM36 positions are Speaker Off, 1 W, 5 W, 18 W and 36 W. **Global Power Soak** controls whether that selection is shared across presets.

Keep Speaker Off without a suitable cabinet. Recall and powered output require a positive jack indication and your confirmation of the actual cabinet connection. A plug alone cannot establish this. After a jack change, choose **Recheck speaker jack** and refresh the current tone. Speaker Off still requires review.

Check the destination and output acknowledgement, then type the phrase shown. The editor checks settings before sending and again afterward. Recall requires two matching panel replies at the selected address. A Power Soak change requires a panel reply showing the selected step. If a check fails, verify the amp before deciding what to do next.

## Store or restore

1. For one preset, [select a Store destination](editor.md#choose-a-store-destination) in AMP. For a bank, select the saved library or protected backup and choose **Transfer APP memory to AMP**. Store APP edits locally before transferring a bank.
2. The editor saves two matching reads as one protected backup. Review the changed slots. With no differences, it shows a comparison and sends no write. Canceling review leaves the backup intact.
3. A Power Soak or reserved-data mismatch blocks the entire wired operation. Choose **Compare changes**. Match Power Soak to the destination and save locally. For reserved data, use a compatible backup or Store individual tones, which retain the destination’s reserved bits.
4. Check **Review individual changes** and type the displayed phrase. **STORE** uses the destination slot number. **RESTORE** uses the count of changed slots. Choose **Send to AMP** only after verifying the direction.
5. The editor rechecks the bank and each destination before writing, then requires an acknowledgement and exact slot readback. Completion requires all 128 slots to match. Read the current tone again before editing.

## Interruption

**Stop transfer** stops further writes. A command already sent may have reached the amp. Keep the original backup and check the same amplifier and ports before reconnecting.

Open **Global Settings → Transfer history** and select the attempt. The app reads all 128 slots without replaying commands. **Applied** slots match the target. **Unchanged** slots in the plan match the original. **Conflicts** differ from both and include unexpected changes outside the plan.

Review conflicts against the [original backup](backup-fidelity.md#after-a-transfer) before starting another operation. There is no automatic retry, continuation or rollback. If all slots matched but saving history failed, **do not repeat the transfer to update history**.
