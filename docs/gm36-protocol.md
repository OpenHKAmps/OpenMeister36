# GrandMeister 36 protocol

The [GM36 codec](../lib/protocol/gm36.dart) validates the GM36 endpoint
before interpreting a packed 32-byte preset. It rejects GM40 frames. The reference app was inspected statically. No physical GM36 has been verified.

## Evidence

* [GM36Remote 1.1.0, build 25020601](research.md#installed-app-inspection)
  supplies independent evidence for the startup sequence, identity parser,
  parameter messages, preset packing, transfer acknowledgements and settings
  bit order. These describe the app's expectations. Device timing, firmware
  behavior and physical MIDI remain untested. [Official app re-import on Mac](verification.md#official-app-re-import-on-mac) was tested separately.

* Hughes & Kettner [GrandMeister 36 manual 1.4](https://hughes-and-kettner.com/wp-content/uploads/2023/12/BDA_GrandMeister_1_4_7spr.pdf#page=10),
  sections 8.1–8.2, documents channel selection, Omni and 25 MIDI
  controllers. See [GM36 parameters](gm36-parameters.md) for conversions.
  The manual does not establish the manufacturer-specific SysEx layout.
* [User reports from 2014](https://handkusers.forumotion.com/t55-trying-to-make-a-remote-control-app-for-reaper-jsfx-plugin)
  include parameter, startup configuration and edit-buffer messages.
  The reported frames use endpoint 06. Device revision, original raw MIDI
  logs and the method of transcription remain unverified. Historical private snapshot
  under `.research/gm36-protocol/`, with SHA256SUMS and SOURCES.
* [Ctrlr editor revision e3cc853](https://github.com/fredzo/Hughes-KettnerRemote/tree/e3cc8535f6580f92db546e56bc423d550449660d)
  supplies the request shapes in generateMidi.lua and candidate receive
  semantics in onMidiMessage.lua. That third-party repository has no identified
  project-wide license. No editor code or assets were incorporated.

## Wire checks

The frame prefix in hex is `F0 00 20 44 00 10 00 dd 00`. The endpoint
dd is 05 for requests and 06 for amp reports. The command follows, then
its data, a seven-bit XOR check and F7. XOR starts with F0 and ends after
the last payload byte. Mask the result with 7F. A conflicting published
Presence example for raw value 130 contains 3C instead of computed 1C.
The decoder rejects it. No correction is silently applied.

| Command hex | Endpoint | Total bytes | Meaning and status |
| --- | --- | ---: | --- |
| 00 | 05 | 15 | Editor request for 00 00 ss (stored slot) or 7F 7F 00 (edit buffer) |
| 01 | 05 | 12 | Editor request for all 128 slots |
| 10 | 05 | 12 | Editor request for configuration |
| 04 | 05 / 06 | 15 | Parameter ID and two seven-bit bytes, high first. Published examples include Presence and Power Soak. |
| 40 | 05 / 06 | 47 | Three address bytes and one packed record. Published startup report uses 7F 7F 42. |
| 41 | 06 | 4108 | Editor model of a bank with 128 consecutive 32-byte records. Synthetic round trip only. |
| 4F | 06 | 13 | The official transfer advances on status 7F. OpenMeister also verifies the addressed record and complete final bank. |
| 50 | 05 / 06 | 16 | Four configuration bytes. Published startup example has 10 00 00 01. |

Only the four manufacturer read forms pass `Gm36Sysex.isReadRequest`.
A universal identity inquiry uses a separate, restricted path. The decoder
excludes the GM40 short configuration and unchecked ACK variants. Ordinary
CC and Program Change have no product identifier. Program Change can store
a preset if the head is armed. See [command limits](commands.md).

## Live parameters

The [installed GM36Remote build](research.md#editor-behavior-from-this-build) constructs a single-parameter request with command `04`. For OpenMeister36 Live, the payload is the decimal field number followed by `value >> 7` and `value & 0x7f`. The code must fit in one byte. The [wired grant](../lib/midi/live_permit.dart) accepts only these outgoing fields.

| Decimal field | Meaning | Code |
| --- | --- | --- |
| 1, 21–25, 27–29, 56, 57 | Modulation intensity, EQ, feedback, Delay level, Reverb, Gain and Volume | Nearest integer to percentage × 255 / 100 |
| 4 | Delay Time | Nearest integer to (milliseconds − 51) × 255 / 1309 |
| 12 | Modulation type and rate together | Type × 64 + nearest integer to rate percentage × 63 / 100 |

Field 12 needs permission for both type and rate. CC 26 has no separate outgoing native field here. The editor sends direct Gain and Volume on fields 56 and 57. Incoming aliases 20 and 7 do not authorize pedal writes. The [fixtures](../test/gm36_native_permit_test.dart) test the encoder and route restrictions. Actual GM36 acceptance and timing remain unverified.

## Identity and firmware

The official `GM36Access.sendInitialRequests` queues universal identity
(`F0 7E 7F 06 01 F7`), configuration and the current edit buffer. The
observed 50 ms queue timer is an app implementation detail. It cannot
establish an amplifier response deadline.

The official receive path recognizes manufacturer `00 20 44`, family
`10 00`, device ID 00 and member `05 00`. A third-party receiver instead
checks for `06 00`. Keep the four version bytes. For Global Power Soak,
require a solicited official-path identity with a decimal firmware version
of at least 1.0, matching `hideGlobalPowerSoakCell`. Member 06 alone cannot
enable that setting. A firmware reply cannot substitute for the requested
panel and configuration reports.

## Interpreting reports

Treat 7F 7F as live state even when its final address byte is nonzero.
The three-byte stored address uses a zero-based slot. The packed record
uses [candidate field offsets](protocol.md#stored-and-live-data) based
on the common GrandMeister editor branches. One early forum description
reverses Presence and Resonance compared with the later editor. The codec
uses resonance first. Compare individual amp reports with paired edit
buffers before treating that order as physically verified.

Stored selectors use channel × 42 and soak × 31 in the shared preset
model. Live reports can differ. The thread lists Power Soak codes 0, 32,
64, 95 and 127. For the GM36 the positions denote silent, 1 W, 5 W, 18 W
and 36 W. A reported soft-volume CC7 of 124 returned parameter 57 at 249.
One observation cannot establish a complete transfer curve.

## Four-byte configuration

Bit numbers start at zero. The official app’s packing and unpacking agree
on this layout. Earlier community interpretations of byte 1 conflict with it.

| Byte | Flags |
| --- | --- |
| 0 | Bits 0–3 receive channel minus one, 4 Omni |
| 1 | 0 global mute, 1 modulation bypass, 2 delay bypass, 3 reverb bypass |
| 2 | 0 MIDI Learn, 1 MIDI menu, 2 Global EQ, 3 global menu, 4 test mode, 5 Global Power Soak |
| 3 | 0 speaker jack, 1 modified, 2 FX access, 3 power failure |

Keep the entire report. The official packer includes status fields.
OpenMeister preserves the mute mask, zeros the outgoing status byte and
blocks settings edits during Learn, menu, test, power failure or unknown
states. The jack indication cannot establish a cabinet connection.

## Transfers and verification

A stored write uses `40 00 00 ss` followed by the 32-byte record,
checksum and terminator. The official app's bulk transfer advances on
`4F 7F`. Its factory-bank request and parser are separate from normal
user-bank transfer. Only the [catalogue](gm36-catalog.md#preset-catalogue) requests a factory bank on a verified wired GM36. A
parameter number inside SysEx `04` need not have the same meaning as a CC.
Keep Store and MIDI Learn outside the Live list.

Use the [offline checks](verification.md#reproduce-offline-checks) and
[read-only recorder](probe.md). The [codec tests](../test/gm36_protocol_test.dart)
and [write fixtures](../test/gm36_write_codec_test.dart) exercise model
separation, framing and rejection. A passing fixture does not prove wire
compatibility.
