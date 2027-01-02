# GrandMeister 36 faceplate

Start in **APP** to edit a local library without MIDI. **AMP** targets the selected amplifier or simulator. The GM36 beta can send real commands. [Physical behavior remains unverified](verification.md).

## Edit a tone

1. Open **Library** and choose a writable memory. Duplicate a locked memory to edit it. Tap either text display to open the preset list. In APP, hold the name or author display for three seconds to edit that text.
2. Choose Clean, Crunch, Lead or Ultra. Adjust Gain and channel Volume, then EQ, Boost and effects. Master stays under physical control. See the [GM36 controls](gm36-parameters.md) for the full chart.
3. Drag a dial up or right to increase the value. Double-tap or double-click to turn it down to its minimum. The mouse wheel adjusts a dial when the panel fits. In a scrolling view the wheel scrolls the page.
4. Toggle **Show Values** for percentages and Delay Time in milliseconds. Levels have 256 positions, so one step can leave the rounded percentage unchanged. Each modulation type has 64 speed positions.
5. Tap the red BPM display to enter 44–1176 BPM, or press **Tap Tempo** at least twice. The editor averages up to four intervals. A pause of two seconds starts a new series. It rounds to an available delay position between 51 and 1360 ms, so the displayed tempo may differ from your entry.

Moving Modulation Intensity, Delay Level or Reverb above zero enables that effect. Moving it to zero disables it. The effect switch can bypass it while keeping its dial position in the draft. **A single Store saves a bypassed effect at zero.** Enable it before saving to retain its level.

## Browse banks and presets

**In AMP, PRESET and A–D can change the sound even with Live off.** Save any edits you want to keep. On an eligible wired connection these controls recall directly after the [output checks](device-controls.md#recall-and-power-soak), without another prompt. Recall ends Live and can replace unsaved edits or change volume and power. APP navigation stays local. Switching presets never transfers a library.

- **BANK** stages the same letter in another bank. The pending letter blinks and the sounding preset stays put.
- **A–D** selects that letter in the displayed bank.
- **PRESET** steps one slot from the displayed position, including a staged one. For example, from 1C, BANK up stages 2C. PRESET up then selects 2D. Banks and presets wrap at both ends.

Tap the top red display to open the list. Choose **Preview** to inspect a stored preset locally. Preview stops Live and keeps subsequent steps and letter selections local. Choose **Global Settings → Read current tone** to return to the amp. Where available, **Recall N** in the list loads that preset on the amp.

An identified amp can report a position such as **AMP 24B** (preset 94). You can navigate from it even after editing the tone. Holding Store cannot overwrite a slot based on that hint alone. Without a usable position, the controls open the list.

The amp bank contains no text. [AMP labels](gm36-catalog.md#use-libraries) come from matching local presets. A name cannot confirm what is sounding.

## Compare, Revert and Redo

- Tap **Compare** to inspect the saved values. Orange rings mark differences and gray rings identify shared controls. Tone editing stays locked until you tap **Compare** again to return to your edits. The sound stays unchanged.
- In AMP the editor uses the known slot or the position reported by the identified amp. If neither is available, **Choose a preset to compare** opens a list. The editor uses the cached record when available or requests just that slot. A changed known slot can show the [previous backup](backup-fidelity.md#which-backup-does-compare-use).
- **COMPARE 24B** and **STORED PRESET 94** identify a reference only. A reported or manually chosen reference cannot confirm the sounding preset or select a Store destination.
- Hold **Compare** for three seconds to examine all 128 slots in [Compare Memories](gm36-catalog.md#compare-all-128-slots). Offline, choose another saved library. With AMP or Simulator connected, the editor requests a fresh bank and compares it with saved APP presets. **Global Settings → Compare stored bank with APP** uses the last snapshot. Neither comparison stores anything.
- Hover over or hold **Revert** to preview affected controls. Exit Compare and cancel Store first. Tap **Revert** to undo the group of tone edits, then **Redo** to reapply them before another edit. With Live on, either action can change sound and volume immediately. Revert cannot recover an overwritten preset.

## Choose a Store destination

Hold **Store** for three seconds to overwrite the current slot in a writable APP library. To copy elsewhere, tap **Store** once to capture the tone and turn Live off. Switch between APP and AMP if needed. While Store is armed in the editor, **both BANK and PRESET only stage a destination**. Choose A–D or a list entry to submit it. After staging a destination you can also tap the displayed preset number. An armed physical Store blocks recall. Tap Store again or edit a knob to cancel.

To copy your edits, leave Compare off. With Compare on and a known slot, tapping Store captures the displayed saved tone. **Store is disabled while comparing a reported or manually chosen reference.** Exit Compare first. Check the [copy direction after reconnection](backup-fidelity.md#which-backup-does-compare-use) before holding Store in AMP. For an AMP overwrite, [confirm once after two matching reads](device-controls.md#store-or-restore).

## Import a Deluxe 40 library

Open **Library → + (Add library) → Import** and select a valid `.gm40memory` file. Review the [Power Soak conversion](gm36-libraries.md#deluxe-40-import). Choose **Import copy** to add a GM36 library or **Cancel** to leave your libraries unchanged. Neither action changes the source file or the amp.

## When the editor asks for confirmation

| Action | What you decide |
| --- | --- |
| Choose an AMP preset from the list | **Preview** keeps navigation local. **Recall N** changes the sounding preset after checks. |
| Store to a physical AMP slot | Check the destination and choose **Store** to replace that preset. |
| Restore a physical AMP bank | Review the number of changed slots and choose **Restore**. Unchanged slots are skipped. |
| Hold Store with Compare off when the stored AMP slot differs from the last backup | Choose **Continue** to replace the matching APP slot with the stored AMP tone. Unsaved panel edits are excluded. With Compare on, Store instead offers to restore the earlier tone to the physical amp. |
| [Import a Deluxe 40 library](#import-a-deluxe-40-library) | Review the Power Soak conversion and choose **Import copy** or **Cancel**. |
| Delete one or more libraries | Check the selection. Each deletion leaves a read-only recovery copy. |
| Save changes over existing libraries in Manage presets | Review the local destinations and choose **Save changes**. Saving only a new copy skips this prompt. |
| Leave Manage presets with unsaved edits | Choose **Save**, **Discard** when available, or **Cancel** to keep editing. Saving here skips a second overwrite prompt. |
| Choose Discard with unsaved edits | Confirm **Discard** to drop the pending edits or **Cancel** to keep editing. |

**Direct actions** include AMP faceplate recall, Live edits, Revert, mute, Global EQ and selecting a Power Soak level. Holding Store in a writable APP slot also saves immediately. Deleting a preset row in Manage presets supports Undo. Deleting a whole library asks first.

In **Simulator**, choosing a Store destination or starting Transfer applies the change immediately. Hold **Compare** first to review bank differences.

If a stored level will change, the [AMP confirmation](device-controls.md#store-or-restore) lists each affected slot under **Power Soak changes**. For example, **#2 · 1B** shows **5 W → 18 W**. A reserved data mismatch blocks the whole transfer. No confirmation requires typing.

## Keyboard and help

Tab to a control. Arrows adjust a dial, Home sets its minimum, and Enter or Space activates a button. Shift+Enter performs a supported hold action. In the preset list, use Up, Down, Page Up, Page Down, Home or End and select with Enter or Space. Escape closes help or the list. Use Store itself to cancel a pending copy.

Choose **Info → Search amplifier documentation** to look up a feature or an exact controller such as `CC31`. On a large offline display, choose **Global Settings → MIDI channel** for the full [MIDI settings](midi.md). For local drag-and-drop editing across libraries, see [Preset manager](preset-manager.md).
