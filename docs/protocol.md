# GrandMeister 36 MIDI protocol

Use the [GM36 controller chart](gm36-parameters.md), [frame reference](gm36-protocol.md) and [session rules](gm36-session.md) together. The manufacturer documents the CC assignments. SysEx evidence combines [official app inspection](research.md#installed-app-inspection), published reports and independent editor observations. No physical GM36 trace has been verified by this project.

## Read boundary

The GM36 read forms cover the panel, a stored slot, the bank and settings. The universal identity inquiry is separate. A firmware reply or incoming channel message alone cannot authorize a write. Incoming CC and Program Change lack a model identifier. An armed amp can treat Program Change as Store. Use [command limits](commands.md) to distinguish preview, live control and persistent writes. Test commands with synthetic input.

### Factory read (beta)

The [catalogue](gm36-catalog.md) has a separate factory request for an idle, verified wired GM36. Only an explicit tap requests it. The ordinary read allowlist excludes it. The response must be a GM36 `51` report with all 128 valid records. A user-bank `41` report cannot satisfy it. The [synthetic tests](../test/gm36_factory_test.dart) check the sender gate, invalid frames, route replacement, deduplication and persistence. No physical GM36 observation is available.

## Stored and live data

The candidate preset is 32 MIDI data bytes. Offsets are zero-based. Every continuous value uses two bytes with the high bit first, then seven low bits.

| Bytes | Candidate content |
| --- | --- |
| 0–13 | Gain, Bass, Mid, channel Volume, Treble, Resonance, Presence |
| 14–25 | Reverb, Delay Level, Delay Time, Feedback, Modulation Intensity, combined modulation type and rate |
| 26–29 | Reserved, preserve exactly |
| 30 | Noise Gate at bit 0, other bits reserved |
| 31 | Channel in bits 0–1, Boost in bit 2, FX Loop in bit 3, Power Soak ordinal in bits 4–6 |

The combined modulation byte uses two high bits for type and six low bits for rate. The stored Power Soak ordinal selects Silent, 1 W, 5 W, 18 W or 36 W. A live report can use different values. Preserve full original records for backups and compare at native resolution. The [file formats](gm36-libraries.md) have separate rules for metadata and precision.

## Official MIDI field inspection

Static observations from [GM36Remote 1.1.0 (25020601)](research.md#installed-app-inspection). Addresses are from the installed ARM64 executable. A message builder establishes app behavior. Hardware acceptance requires a separate measurement.

- `getPresetDumpParametersFromData:` at `0x10000b938` skips offsets 26–29. The single-preset builder at `0x10000a9a0` initializes those bytes to zero. Offset 30 carries only bit 7 of the combined channel value in its low bit (Noise Gate). No other bits there have an assigned control in the inspected codec. Preserve the original bytes on round trips.
- `midiControllerMap` and `midiKeyMap` contain no entry for 36. Delay uses field 4. Modulation type and rate share field 12. The app maps Store to 16 and MIDI Learn to 80. These are native parameter IDs, distinct from standard MIDI CC assignments.
- `sendPresetChange:` at `0x10002f9ac` pairs Program Change with a SysEx `04` message for decimal field 90 carrying the preset number. It uses the app message builder (family member bytes `00 05`). This does not establish a second recall command for the amp.
- `appMsgFactoryPresetRequest` at `0x100009f94` constructs command `11` hex. The dictionary decoder expects a 4,096-byte payload for `51` hex and labels it as factory presets. The normal user bank uses `01` and `41`. This request is available only through the explicit catalogue action.

See the [four-byte configuration map](gm36-protocol.md#four-byte-configuration). No physical GM36 was used.

## Automatic Speaker Off

The [GM36 manual, page 6](https://hughes-and-kettner.com/wp-content/uploads/2023/12/BDA_GrandMeister_1_4_7spr.pdf#page=6) describes the same protection as the [Deluxe 40 manual](https://hughes-and-kettner.com/?jet_download=6597e80fcd465910fef674245bfd514291840795). Removing the plug from the amp’s Speaker Out jack automatically engages Speaker Off. The Red Box output remains available. This hardware behavior is independent of MIDI mute and does not require a global Power Soak mode.

The GM36 decoder interprets bit 0 of the fourth configuration byte as a speaker jack indication. That mapping still needs GM36 hardware verification. A plug in the jack cannot establish that a suitable cabinet is attached at the other end.

## Evidence limits

[Protocol fixtures](../test/gm36_protocol_test.dart) cover published examples and synthetic data. [Session tests](../test/gm36_session_test.dart) cover route changes, stale reports and paired bank reads. A matching checksum tests consistency only. See [verification](verification.md) before drawing conclusions about real devices.
