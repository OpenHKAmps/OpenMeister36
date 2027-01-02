# Changes

## 1.0.0-beta.3

This build corrects the version number of [0.1.0-beta.3](https://github.com/OpenHKAmps/OpenMeister36/releases/tag/v0.1.0-beta.3). Both builds have the same editor features. Testing on a physical GrandMeister 36 is still pending.

The following changes apply to macOS, Linux and the web editor.

- [Store and Restore](docs/device-controls.md#store-or-restore) now save the source Power Soak level even when it differs from the AMP slot. The wired confirmation lists each affected slot and its old and new levels.
- [Compare a single AMP preset](docs/editor.md#compare-revert-and-redo) without losing edits, even when the current slot is unknown. Hold Compare to check all 128 slots.
- [Compare Memories](docs/gm36-catalog.md#compare-all-128-slots) shows increases, decreases and switch states side by side. Filter by change and control group. **Show exact values** is on by default.
- [Read all 128 factory tones](docs/gm36-catalog.md#preset-catalogue) into a protected reference on a verified wired GM36. This beta feature has only been tested in simulation.
- [Import a Deluxe 40 library](docs/gm36-libraries.md#deluxe-40-import) as a separate GM36 copy and review the Power Soak levels side by side. See the [first Store issue in the official GM36 app](docs/verification.md#first-store-in-gm36remote) before editing an imported bank there.
- Show when an amp menu, test mode or power failure blocks Live edits.
- [PRESET and A–D](docs/editor.md#browse-banks-and-presets) now recall directly in AMP after checks, even with Live off. BANK stages a selection. Choose **Preview** from the preset list to browse locally.
- Apply routine controls and Power Soak selections directly. [Confirm AMP overwrites once](docs/editor.md#when-the-editor-asks-for-confirmation). Undo individual preset changes in Manage presets.
- Find factory presets and reset instructions separately in the offline guide.

## 0.1.0-beta.2

- First [desktop downloads](https://github.com/OpenHKAmps/OpenMeister36/releases/tag/v0.1.0-beta.2) for macOS and Linux. The macOS ZIP is universal, ad hoc signed and not notarized. Linux packages include AppImage and Debian builds for x86-64 and ARM64. The [tagged source](https://github.com/OpenHKAmps/OpenMeister36/tree/v0.1.0-beta.2) includes the packaging tools.
- The background MIDI check runs every five seconds without flashing a busy indicator or interrupting controls. Foreground reads show progress while keeping the panel at its normal size.
- A MIDI port notification during the initial handshake now triggers a bounded recheck on the same interface. The first Monitor edit keeps the current drag active.

See [installation](README.md#install) and [package checks](docs/verification.md#desktop-package-checks).

## 0.1.0-beta.1

This beta includes the source code and [web editor](https://openhkamps.github.io/OpenMeister36/).

The Flutter package version is `0.1.0+1`. The beta label indicates outstanding GM36 hardware and official iPad compatibility checks. See [parity](docs/parity.md) and [verification](docs/verification.md).

- Match the GM36Remote Delay Time pointer across all 256 positions without changing stored times or outgoing messages.
- Show a changed AMP slot again if it changes after review. Cancel an outdated Store review when the route, selection, destination or saved tone changes.
- Preserve the original report independently of imported bytes. Keep long export names distinct and avoid adding a second timestamp to numbered backups.
- Search Info for Store directions, Compare, transfer recovery and keyboard controls. See the [editor guide](docs/editor.md) and [backup formats](docs/backup-fidelity.md).
- Edit eleven level and EQ controls and Delay Time in 256 steps. Changing the modulation type keeps all 64 rate positions. Double-tap or press Home on a dial to return to its minimum.
- Browse banks before selecting A–D, wrap around the first or last preset, and lock sound edits while comparing. Display names on AMP for exact stored matches.
- Use GM36Remote blank slot defaults. Keep names unset until you supply one. Edit names and credits in Manage and review occupied destinations before replacing presets.
- Select several libraries to export or delete with recovery copies. Keep imported libraries distinct and preserve the active draft on import.
- Use GM36 native parameter messages on an eligible wired Live connection. On interruption, discard queued edits and request a fresh panel before resuming. Simulator Audition respects bypass, output mute, power and global EQ.
- Export protected SysEx reports from the browser while keeping the saved bytes read-only.
- Open the OpenMeister36 GitHub issue chooser from **Info → Feedback**.
- Follow the installed GM36Remote app for tap averaging, preset change markers, Effect Level behavior, memory registration, the lowercase `readonly` key and the firmware check for Global Power Soak. See [research](docs/research.md#installed-app-inspection).
- Review amp defaults separately for MIDI routing, Global EQ and supported Global Power Soak. Local defaults stay independent.
- Save bypassed effects at zero so they stay off on recall. Preserve the exact active levels and raw backups.
- Edit tones offline, reverse draft changes and compare 128-slot libraries. Manage multiple destinations, import earlier profiles and keep exact SysEx backups.
- Add protected catalogue references and single-preset export for the selected APP slot. The optional community bank is external.
- Connect from the editor header. Reveal Simulator in the MIDI picker with `simsim` and Enter. See [web storage and connection help](docs/midi.md).
- Add guarded wired [beta commands](docs/commands.md) including Live, audition, performance controls, settings, program recall, Power Soak, Store and restore. No physical GM36 has been verified.
- Keep standalone identity `org.openhkamp.openmeister36`, local catalogue namespace `gm36-memories`, independent desktop launch and incoming-document handoff. See [migration](docs/desktop.md).
