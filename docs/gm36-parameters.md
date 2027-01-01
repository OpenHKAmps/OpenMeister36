# GrandMeister 36 controls

[Manual 1.4, page 10, §8.2](https://hughes-and-kettner.com/wp-content/uploads/2023/12/BDA_GrandMeister_1_4_7spr.pdf#page=10) defines 25 MIDI controllers. GM36 §8.3 describes **factory reset**, which erases presets. Use §8.2 for the MIDI chart. This profile was developed offline. No physical GM36 has been operated.

The [GM36 definition](../lib/amp/gm36.dart) defines its own controller list and labels. Use `gm36ByCc` and `gm36Parameters` for GM36 labels. The power levels differ even where numbers coincide. `gm36DefaultValues` supplies a synthetic starting point for sessions. A blank APP slot instead follows the [official app’s initializer](research.md#editor-behavior-from-this-build). Its seven amp dials start at exactly 50% (native code 128), with Clean, Speaker Off, effects off and 51 ms delay.

## Controller map

Live edits affect the sounding tone. Saving a preset is a separate operation. See [command limits](commands.md) before enabling any hardware output.

| CC | Documented function | Editor treatment |
|---|---|---|
| 1, 12, 26 | Modulation intensity, type and active speed | Level zero bypasses modulation. Type and speed share one preset byte |
| 4, 27, 28 | Delay time, feedback and level | CC 4 has 128 positions from 51 to 1360 ms. Native field 4 has 256. Level zero bypasses delay |
| 7, 20 | Soft volume and gain | Separate pedal commands outside Live edits. No assumed conversion curve to CC57 or CC56 |
| 9 | Mute | Separate Global Mute command. An amp channel change, volume change or restart can clear it |
| 21–23 | Bass, mid, treble | Per-preset EQ |
| 24, 25 | Resonance, presence | Power amp EQ can be global or per preset |
| 29 | Reverb level | Zero bypasses reverb. Higher levels also extend the decay |
| 30 | Power Soak | Five settings, including Speaker Off. Distinct from mute |
| 31 | Channel | Clean, Crunch, Lead, Ultra. Separate from MIDI routing |
| 52–54 | Modulation, delay and reverb switches | Live switches. No independent bits in the candidate preset layout |
| 55 | Serial effects loop | Stored switch |
| 56, 57 | Direct gain and channel volume | Stored values. The physical Master is separate |
| 63, 64 | Noise gate and boost | Stored switches. Rear Hard/Soft response has no CC assignment |

[Manual §§3–6](https://hughes-and-kettner.com/wp-content/uploads/2023/12/BDA_GrandMeister_1_4_7spr.pdf#page=5) describes each effect and the physical controls. §3 calls the second channel Drive in English. §8.1 identifies its LED as Crunch. This editor uses Crunch. The manual documents global Resonance and Presence. The [installed GM36Remote 1.1.0 app](research.md#installed-app-inspection) separately exposes Global Power Soak from firmware 1.0. See [settings](settings.md) for the additional checks. No GM40-specific status or delay extension is assumed for CC16, CC36 or CC80.

The official app interprets setup byte 1 bits 0–3 as global, modulation, delay and reverb mute, respectively. Byte 2 bit 5 selects Global Power Soak. Byte and bit indices start at zero. This is static evidence from build 25020601. Physical behavior remains unverified.

## Power Soak evidence

| GM36 output | Provisional CC30 range | Reported live SysEx value | Preset representative |
|---|---:|---:|---:|
| Speaker Off (Silent) | 0–25 | 0 | 0 |
| 1 W | 26–51 | 32 | 31 |
| 5 W | 52–77 | 64 | 62 |
| 18 W | 78–101 | 95 | 93 |
| 36 W (attenuation off) | 102–127 | 127 | 124 |

The output names come from the manual. [Reported GM36 hardware messages](https://handkusers.forumotion.com/t55-trying-to-make-a-remote-control-app-for-reaper-jsfx-plugin) give one live value per position. These examples establish neither exact sector boundaries nor safe command values. [H&K’s MIDI guide](https://hughes-and-kettner.com/news/blog-of-tone-128-ways-midi-will-change-your-life-as-a-live-guitarist/) names 20 W and 40 W in its table. The provisional GM36 mapping uses its boundaries with the GM36 wattages. The internal representatives follow [fredzo’s editor](https://github.com/fredzo/Hughes-KettnerRemote/tree/e3cc8535f6580f92db546e56bc423d550449660d), where a stored ordinal is expanded in multiples of 31. Do not probe a connection by changing power.

## Shared conversions and limitations

- CC31 and CC12 use quarters starting at 0, 32, 64 and 96. Modulation order is Chorus, Flanger, Phaser and Tremolo. A type quarter holds 32 rates on CC12. The assumed stored byte uses two type bits and six speed bits, with separate CC26 speed projected onto that six-bit scale.
- Switches use 0–63 off and 64–127 on. This is provisional. The manufacturer MIDI guide reverses CC52 in its prose relative to its table and overlaps the CC53 and CC64 ranges at 64.
- The editor keeps fractional tap intervals until it rounds to a [native code](gm36-protocol.md#live-parameters). A 500 ms tap selects code 87, displayed as 498 ms. The nearest CC 4 position is 44, equivalent to 505 ms on the seven-bit scale. Physical timing remains unverified. The manual says FSM-432 tapping requires an active delay.
- `gm36SysexToCc` projects a raw field map onto seven-bit controls. Continuous values use the upper seven bits. `gm36CcToSysex` merges edits into an optional original map, retaining unedited low bits and unknown fields. A changed continuous input expands over the full 0–255 range. Keep original records separately for reserved bytes. A raw map cannot establish model identity or substitute for a validated GM36 frame.

Run `flutter test test/gm36_parameters_test.dart`. The fixtures include the reported Power Soak values and exhaustive software checks over selector inputs, delay steps and packed modulation. They do not verify a physical amplifier.

The prior private archive under `.research/gm36-parameters/` includes the original manual, response headers, derived text, source manifest and checksums from December 27, 2026. Manual SHA-256 is `7ffe63df1f4d9611a20e87fda2fca8dbfa96c528062ff139dff01f37cbc88893`.
