# GrandMeister 36 settings

Use **Global Settings** for display options, [MIDI connection](midi.md) and amp reports. Start in **APP** if you only want to edit a local library.

## On this device

- **Show Values** starts on. The editor remembers the display choice locally. On the web, a different origin or browser profile has separate preferences.
- **APP MIDI channel** sets the send channel. With **APP Omni mode** off, the editor also receives channel messages only on this channel. Turn it on to listen on all 16. Changing either option stops Live without programming the amp. Match the AMP channel unless AMP Omni is on. Clean, Crunch, Lead and Ultra are preamp channels, independent of MIDI routing.
- **Keep EQ across presets** in APP and Simulator carries Resonance and Presence across preset changes. Bass, Mid and Treble still belong to the preset. Read the amplifier’s settings separately before relying on its Global EQ state.

## On the amplifier

Open **Global Settings → Edit amplifier settings → Review amp defaults**. The [official app](research.md#editor-behavior-from-this-build) selects channel 1 with Omni on, Global EQ off and Global Power Soak off. Selecting a routing or EQ default applies that group immediately. For Global Power Soak, confirm once with **Turn off**. Matching groups are disabled. The editor checks each change by reading settings back. This preserves stored presets. **Reset APP defaults** only resets local options.

Use **Read current tone** to refresh the panel and settings on a wired GM36. Choose **Apply changes** for the AMP MIDI channel and Omni. **Global power amp EQ** applies immediately and shares Resonance and Presence across presets. Changing the amp’s receive channel can interrupt MIDI control. Check the [command limits](commands.md) before writing.

**Global Power Soak** holds one output level across presets. Turning it off restores per-preset selection and may change output immediately. [GM36Remote 1.1.0 (25020601)](research.md#installed-app-inspection) hides this option below firmware 1.0. OpenMeister shows it only with settings and a matching wired firmware reply reporting 1.0 or later. Physical support remains unverified.

Changing Global Power Soak requires a positive jack indication. Check Store is off and a suitable cabinet is connected before choosing **Turn on** or **Turn off**. A plug signal alone cannot confirm a cabinet. After a jack change, use **Read current tone** to refresh output status. The editor models Speaker Off, 1 W, 5 W, 18 W and 36 W. **Mute** is a separate performance control. A volume or channel change or a restart can clear it.

Master and the rear gate Hard/Soft control have no documented MIDI assignments. See the [25-controller chart](gm36-parameters.md) and [speaker status limits](protocol.md#automatic-speaker-off).

## Find a missing Revert button

Look between **Store** and **Compare**, below A–D. **Revert** is disabled when there are no reversible edits. Try changing a knob on an editable APP preset. Hover or hold to preview the affected controls. After reverting, **Redo** restores the edits while they remain available. Switching presets changes the comparison target. Revert cannot undo a library deletion or restore an overwritten hardware bank.
