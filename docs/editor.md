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

There are 32 banks of four presets. Bank 1 holds slots 1–4, and 32D is slot 128. **Bank** arrows stage a bank change without loading a tone. Choose **A–D** to select the letter. **Preset** arrows step one slot from the displayed position. Both wrap at the ends. Save any edits you want to keep before changing slots.

On a physical AMP, choose **Preview** to inspect the stored tone locally. The editor can request the bank if it is missing. Preview stops Live. [Recall N](device-controls.md#recall-and-power-soak) can change the sounding tone and output power.

An AMP position hint can appear while the actual slot remains unknown. In that case, the arrows open the picker and holding Store cannot overwrite the hinted slot. The amp bank contains no text. [AMP labels](gm36-catalog.md#use-libraries) come from matching local presets. A name cannot confirm what is sounding.

## Compare, Revert and Redo

- Tap **Compare** to inspect the saved values. Orange rings mark differences and gray rings identify shared controls. Tone editing stays locked until you tap **Compare** again to return to your edits. The sound stays unchanged.
- In AMP the editor uses the known slot or the position reported by the identified amp. If neither is available, **Choose a preset to compare** opens a list. The editor uses the cached record when available or requests just that slot. A changed known slot can show the [previous backup](backup-fidelity.md#which-backup-does-compare-use).
- **COMPARE 24B** and **STORED PRESET 94** identify a reference only. A reported or manually chosen reference cannot confirm the sounding preset or select a Store destination.
- Hold **Compare** for three seconds to examine all 128 slots. Offline, choose another saved library. With AMP or Simulator connected, the editor requests a fresh bank and compares it with saved APP presets. **Global Settings → Compare stored bank with APP** uses the last snapshot. Neither comparison stores anything.
- Hover over or hold **Revert** to preview affected controls. Exit Compare and cancel Store first. Tap **Revert** to undo the group of tone edits, then **Redo** to reapply them before another edit. With Live on, either action can change sound and volume immediately. Revert cannot recover an overwritten preset.

## Choose a Store destination

Check the selected slot before holding **Store** for three seconds in a writable APP memory. This saves immediately without a second prompt. To copy elsewhere, tap **Store** once to capture the source and turn Live off. Switch APP or AMP if needed. Use the arrows to stage a destination, then choose a letter, a list entry or the displayed preset number. Tap Store again or move a knob to cancel.

When copying a draft, leave Compare off. With Compare on, Store takes the displayed saved tone. Check the [copy direction after reconnection](backup-fidelity.md#which-backup-does-compare-use) before holding Store in AMP. For an AMP overwrite, [confirm once after two matching reads](device-controls.md#store-or-restore).

## When the editor asks for confirmation

| Action | What you decide |
| --- | --- |
| Select a physical AMP slot | **Preview** keeps the current sound. **Recall** switches the amp immediately and can replace unsaved edits. The slot picker is the only prompt. |
| Store to a physical AMP slot | Check the destination and choose **Store** to replace that preset. |
| Restore a physical AMP bank | Review the number of changed slots and choose **Restore**. Unchanged slots are skipped. |
| Hold Store with Compare off when the stored AMP slot differs from the last backup | Choose **Continue** to replace the matching APP slot with the stored AMP tone. Unsaved panel edits are excluded. With Compare on, Store instead offers to restore the earlier tone to the physical amp. |
| Import a `.gm40memory` library from the other model | Review the Power Soak conversion and choose **Import copy**. The source file stays intact. |
| Delete one or more libraries | Check the selection. Each deletion leaves a read-only recovery copy. |
| Save changes over existing libraries in Manage presets | Review the local destinations and choose **Save changes**. Saving only a new copy skips this prompt. |
| Leave Manage presets with unsaved edits | Choose **Save**, **Discard** when available, or **Cancel** to keep editing. Saving here skips a second overwrite prompt. |
| Choose Discard with unsaved edits | Confirm **Discard** to drop the pending edits or **Cancel** to keep editing. |

**Direct actions** include Live edits, Revert, mute, Global EQ and selecting a Power Soak level. Holding Store in a writable APP slot also saves immediately. Deleting a preset row in Manage presets supports Undo. Deleting a whole library asks first.

The [transfer checks](device-controls.md#store-or-restore) can show backup progress or block a write because of a Power Soak or reserved data mismatch. These messages never offer an override. No confirmation requires typing.

## Keyboard and help

Tab to a control. Arrows adjust a dial, Home sets its minimum, and Enter or Space activates a button. Shift+Enter performs a supported hold action. In the preset list, use Up, Down, Page Up, Page Down, Home or End and select with Enter or Space. Escape closes help or the list. Use Store itself to cancel a pending copy.

Choose **Info → Search amplifier documentation** to look up a feature or an exact controller such as `CC31`. On a large offline display, choose **Global Settings → MIDI channel** for the full [MIDI settings](midi.md). For local drag-and-drop editing across libraries, see [Preset manager](preset-manager.md).
