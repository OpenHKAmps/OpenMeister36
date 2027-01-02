# GM36 evidence and provenance

The comparison target is [GrandMeister 36 Remote](https://apps.apple.com/us/app/grandmeister-36-remote/id821492063), Apple ID 821492063. The historical visual study used listing screenshots, including the version 1.1.0 library view described in [catalog notes](gm36-catalog.md). An image can establish visible labels and relative positions. Gesture timing, hidden states, physical behavior and file compatibility require separate evidence.

| Source | Scope and limits |
| --- | --- |
| [GrandMeister 36 manual 1.4](https://hughes-and-kettner.com/wp-content/uploads/2023/12/BDA_GrandMeister_1_4_7spr.pdf#page=10) | §8.2 is the 25-controller MIDI chart. §8.3 describes a destructive factory reset. See [profile, conflicts and document hash](gm36-parameters.md). |
| [Published user observations](https://handkusers.forumotion.com/t55-trying-to-make-a-remote-control-app-for-reaper-jsfx-plugin) | Startup, parameter and settings examples. The [frame reference](gm36-protocol.md) records the checksum discrepancy. Source firmware and transcription accuracy remain unknown. |
| [fredzo’s Ctrlr editor](https://github.com/fredzo/Hughes-KettnerRemote/tree/e3cc8535f6580f92db546e56bc423d550449660d) | Candidate message types, field order, text and archive structure. [Interchange notes](gm36-libraries.md) preserve revision, hash and the limited reader experiment. No project-wide license was identified. No code or assets were incorporated. |
| [WMI-1 manual](https://hughes-and-kettner.com/?jet_download=a557e92fee3f850c571b2e31635fbf419291da76) | Network modes and cabling. [Transport observations](midi.md) are provisional. No physical wireless result. |

Physical observations from any other model cannot validate the GM36. Keep evidence categories separate in [parity](parity.md). A listed feature is a research target until tested.

## Installed app inspection

The inspected Mac installation of the iPad app was **GM36Remote 1.1.0 (25020601)**, App Store ID `821492063`, bundle `com.de.synergetik.GM36Remote`. Use an authorized local installation if available. Neither the app nor private records are needed to build or test this project.

1. In REA, call `open_binary` with the inner bundle path `/Applications/GM36Remote.app/Wrapper/GM36Remote.app`. Check `inspect_macho` and run `inspect_plist` on its `Info.plist`. Match the identifier, version, build and executable hash before applying earlier findings.
2. Use `decode_interface_builder` for screen connections and `get_objc_classes` to locate handlers. Use `batch_decompile` only on readable functions. Cross-check method names and selector stubs against `otool -ov "/Applications/GM36Remote.app/Wrapper/GM36Remote.app/GM36Remote"`. Leave inaccessible code unknown. Never bypass protections.
3. Finish with `close_binary`. The private records are `.research/gm36-official/25020601-rea.json` and `25020601-SHA256SUMS` in that same folder. The research root may be in the workspace parent. Keep new builds separate. Publish only independent descriptions and synthetic tests, never binaries, decompiler output or proprietary assets.

**Static findings for this build.** The settings controller shows Global Power Soak for reported firmware 1.0 or later. Trace `GlobalSettingsMenuTVC.hideGlobalPowerSoakCell` for the visibility decision, `GM36Access.sendInitialRequests` for startup requests and `GM36Memory.encodeWithCoder:` for the lowercase `readonly` archive key. These findings describe app code. They cannot establish actual MIDI traffic, amplifier support or successful file exchange.

To check this build locally, run `shasum -a 256 -c 25020601-SHA256SUMS` from the private manifest directory. If a file changed, identify the new build before reusing the notes. Record each finding with its method, evidence type, regression test and remaining device check.

### Program Change and the footswitch

Static inspection shows that `GM36Access.sendPresetChange:` at `0x10002f9ac` passes the same slot to Program Change and the app single-parameter builder. This uses family member `00 05`, also the GM36 editor’s address. Only `00 06` denotes the amplifier in this exchange. The companion message uses SysEx command `04`, field `5A` (decimal 90), with a zero high byte and a zero-based slot. MIDI CC90 is a separate message.

[The independent Ctrlr editor](https://github.com/fredzo/Hughes-KettnerRemote/blob/e3cc8535f6580f92db546e56bc423d550449660d/Hughes%26KettnerRemote/lua/generateMidi.lua#L327-L345) sends this pair in that order and attributes the second message to the FSM. The [GM36 session](../lib/session/gm36_session.dart) filters host frames before processing amplifier reports. A host echo cannot satisfy a pending read. [Synthetic session tests](../test/gm36_command_session_test.dart) cover all 128 companion values and check that an echo cannot replace a pending Program Change. Whether an FSM-432 changes its display or echoes the message remains unverified. Do not infer a second recall from the pair.

### Editor behavior from this build

| Method in `RemoteViewController` | Finding and implementation |
| --- | --- |
| `tapTempoButtonAction:` | Average up to four intervals. A pause of at least two seconds resets the series. A deviation greater than 25% from the mean starts a new series using the latest interval. Clamp to 51–1360 ms. [Tests](../test/tap_tempo_test.dart) cover the boundaries. OpenMeister retains fractional milliseconds until it rounds to a native Delay Time code. |
| `chickenAction:` (0x10001c974), `buttonAction:` (0x10001bd14) | The Power Soak selector and Speaker Off button call the global or preset setter directly. The transfer alert belongs to a separate branch. |
| `checkPresetDifference` | Exclude global Resonance, Presence and Power Soak from the preset change marker when their modes apply. OpenMeister still compares stored banks byte for byte. |
| `knobAction:` | Moving Modulation Intensity, Delay Level or Reverb sets the matching switch on in the app. Rate, type, time and feedback do not do this. OpenMeister follows that behavior above zero and keeps its existing minimum-level bypass convention. The official setter alone cannot establish the audible result or the switch state returned by the amp at zero. |
| `presetBankIUpDownButtonAction:` (0x10001b798), `footSwitchAction:` | BANK stages the same letter in another bank. PRESET steps from the displayed position and activates it unless MIDI Learn is armed. A–D activates a letter in the staged bank. Navigation wraps at 32 banks and 128 presets. |

Static inspection traced `setActivePresetNumber:` to `GM36Access.changePreset:` (`0x10002e008`). The ordinary AMP path calls `sendPresetChange:` directly. No Preview or Recall prompt appeared in the inspected code. The APP path calls `transferEditPreset`. OpenMeister keeps APP browsing local and offers explicit Audition. Its [preset list](editor.md#when-the-editor-asks-for-confirmation) retains Preview. Hardware Store still uses an explicit destination and a verified backup. These are intentional differences.

The official app has a full-bank transfer. The confirmation asks whether to overwrite all presets in the amp. The installed build contains `startActiveMemoryTransfer` (`0x10002f360`) and `sendActiveTransferMemoryPreset` (`0x10002f94c`). These are static observations. They do not establish the wire sequence or how the amp handles a change in stored Power Soak.

`GM36Memory.emptyPresets` and `GM36Preset.setup` initialize 128 slots with unset names and credits. The seven amp dials start at 50%, the channel at Clean and the output at Speaker Off. Effect levels, rate and feedback start at zero and Delay Time at 51 ms. These are [blank APP slots](../test/gm36_workstation_test.dart). The values do not describe factory presets.

`StamerMidiMsg.midiKeyMap`, `GM36Access.sendSingleParameterDumpWithValue:forMidiKey:` and `StamerMidiMsg.setValue:forController:` establish the outgoing field map and high-byte-first packing used by the app. The `GM36Preset` getters for levels, Delay Time and Mod FX supply the [native conversions](gm36-protocol.md#live-parameters). This is static evidence. Neither the messages accepted by a physical head nor its response timing were observed.

`GM36Access.storeEditPreset` at `0x10002e6ec` sets the level of each bypassed effect to zero before choosing the destination memory. This applies to Modulation Intensity, Delay Level and Reverb. The editor applies this rule to an explicit Store of an edited tone. Raw bank restores and copies of the stored side of Compare keep their original records.

`GlobalSettingsMenuTVC.powerSoakGlobalSwitchAction:` at `0x10000d9bc` sets the mode and requests settings directly. Static inspection found no confirmation in these three power controls. This does not verify runtime behavior.

`GlobalSettingsMenuTVC.defaultButtonAction:` at `0x10000da48` selects Omni on, MIDI index 0 (displayed as channel 1), global power amp EQ off and Global Power Soak off. The handler then requests settings (`10`). A separate `parameterUpdate:` path can send configuration. Static inspection cannot establish the order of messages on a connected rig. Verify with `otool -tvV` and the selector references in `__TEXT __objc_stubs` on the same build.

### Delay dial geometry

The GM36Remote 1.1.0 executable inspected here has SHA-256 `723b9de8ba3f17fc3d6937a50e904c2efe98f514d605e7a83cf0109388e047b0`. In `RemoteViewController.setupUserInterface` at `0x1000169f8`, the app assigns a three-point curve to the Delay Time knob. The first two coordinate pairs start at `0x10004e358`. The origin is implicit. The final pair is (1, 1).

`SynRotaryKnob.angleForValue:` at `0x10002238c` uses the second coordinate as normalized time and interpolates the first for pointer travel. `valueForAngle:` at `0x100022580` reverses the mapping. The [faceplate](../lib/ui/amp_faceplate.dart) scales travel to a 270° sweep centered on noon.

| Fraction of 51–1360 ms range | Fraction of dial travel |
| --- | --- |
| 0 | 0 |
| 0.533 | 0.820 |
| 0.965 | 0.992 |
| 1 | 1 |

`setBeats:` computes the interval from 60000 divided by BPM. The curve affects only the display. Keep the [native time conversion](gm36-protocol.md#live-parameters) linear. [Editor tests](../test/gm36_editor_test.dart) check the joins, intermediate points, all 256 positions and the rendered pointer. The knob setup also enables reset and `handleTouch:` checks for at least two taps with reset allowed. These findings come from static inspection of GM36Remote. Neither audio delay nor the exact gesture timing was measured.

## Private records

Keep originals outside source control. For each item record its URL or lawful origin, exact version or commit, retrieval date, SHA-256, license findings, extraction steps and limitations. For authorized captures also retain model, firmware, interface, direction and timing. Preserve originals unchanged and process copies only. Historical research folder names refer to private records from previous development. Public tests use synthetic inputs. See [redistribution notes](source-audit.md).
