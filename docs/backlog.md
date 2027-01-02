# GM36 verification backlog

The beta includes wired writes. [Automated and simulated checks](verification.md) cover the editor, reconnects, command limits and transfer recovery. The remaining checks below use the [parity matrix](parity.md) IDs. Keep physical GM36 findings separate from Deluxe 40 results.

## Hardware and interoperability

1. **H01, H03, H14** — Begin with [authorized read-only reports](verification.md#physical-read-plan). Check firmware, current address, settings flags, timing, two complete raw banks and invalidation on reconnect. Stop on ambiguity or mismatch.
2. **H03–H07, H15** — On a real GM36, establish the Store and jack indications, then verify each separately authorized command, its readback and audible result. Check effect bypass, mute clearing, pedal response and conditional Global Power Soak against the installed firmware.
3. **H08–H13, H16** — Use a verified original and explicit overwrite authorization for physical Store and restore. Include a change to stored Power Soak and check current output separately. Compare all 128 records including reserved bits. Practice lost acknowledgements with the [offline rehearsal](probe.md#rehearse-a-restore-offline).
4. **H02, H04, H17** — Check WMI-1, FSM-432 and expression pedal behavior on the actual equipment. Measure echoes, buffering and connection loss. Leave network provisioning to the companion product.
5. **L05–L08** — Check a manual GM36Remote export and re-import on a physical iPad with MIDI disconnected. Compare names, author credits, saved slot, protection and fractional precision. Verify any manufacturer GM36 packs separately from community banks.

## Platform checks

- **E01–E13, L01–L04** — Compare conditional views and rounded values against the official app. Check physical touch input, screen readers, native sharing, large exports and recovery from interrupted saves on target devices.
- **D01–D05** — Verify installation and upgrades with real profiles. Outstanding checks include native Windows and Intel Mac launches, a Linux desktop with ALSA MIDI, mobile file providers and real Web MIDI permissions. See [platform coverage](verification.md#historical-platform-evidence) for earlier builds.
