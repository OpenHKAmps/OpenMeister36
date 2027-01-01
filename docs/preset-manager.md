# Preset manager

The two panes represent **app memories**. You can edit several destinations together on this device. It sends no MIDI. Duplicate a backup or a read-only library to make an editable copy.

## Build a set

1. In Libraries, choose **Edit** and open **Manage presets** on an editable memory. Use **Choose destination…** to switch to another editable memory or **Empty memory** to name a new blank draft. Existing drafts retain their own changes and undo histories. A dot in the destination menu marks unsaved work.
2. Use **Choose source…** on the left. Drag a preset onto a destination row. On a touch screen, hold the row before dragging. A tap on the source followed by a tap on the destination also works. On narrow screens use the **Source** arrow to reach the other list.
3. Change sources to combine presets from several libraries. The manager keeps the copies already staged. A copy replaces just the chosen slot. Edits apply immediately to the draft. Insert and Duplicate shift rows down and remove the previous slot 128 from the draft. Dragging within the destination moves an entry and shifts the intervening entries.
4. For distant slots, use the destination row menu's **Copy to…** or **Move to…**. Slot numbers run from 1 through 128. Use **Rename** to edit the title or credit. Clear an unwanted credit without assigning a name to a blank preset. Search includes the number, preset name and artist credit.
5. Before saving, use **Undo** to reverse one operation in the visible destination, including restoring a displaced slot 128. If Undo is hidden, select **Show library tools**. **Discard** abandons all pending drafts after confirmation. **Save** lists existing destinations before changing them. **Save As** (the disk and pencil button) creates a separate memory from the current destination, leaving its original intact and retaining the saved active slot. Other pending destinations are still included in that save.

The source pane reads original presets from when the manager opened. If two drafts exchange presets, both copies preserve the original records, including their credits and archive precision. Destination names may repeat. The confirmation identifies existing destinations by their one-based position as well as name. When leaving Manage, choose **Save** in that dialog to apply the listed updates immediately. If a save fails, the editor stays open.

The app saves one memory at a time, with the current destination last. If a write fails, earlier saves remain on disk. Retrying writes the remaining drafts. Discarding after a partial failure drops only the pending edits. A stale destination is rejected to protect changes made elsewhere.

Use **Compare** on a destination row to see its differences from the same slot on the left. Tap another source row first to compare against that particular entry. When both records have native data, the comparison includes differences smaller than a MIDI controller step. Fractional archive values that map to the same native code, names, authors and other metadata fall outside this comparison.

For full-resolution comparisons of stored libraries, choose **Compare with active** on another library. See [the GM36 comparison workflow](gm36-catalog.md#compare-all-128-slots).
