# Offline GM36 command replay

Use this check on generated events or an authorized private GM36 recording. It reads local files only. It never opens a MIDI port, sends a command or repairs an incomplete recording. The [read-only probe](probe.md) keeps its own format and cannot record command runs.

```sh
dart tool/gm36_command_replay.dart CAPTURE_DIRECTORY
flutter test --no-pub test/gm36_command_replay_test.dart
```

Exit 0 means the recording met the selected profile. Exit 1 means the evidence was missing, unsupported or inconsistent. Exit 64 means incorrect arguments. The JSON result gives the declared source, model, profile and number of commands with matching readbacks. **Pedal is observation only** and has no matched command count. The summary omits paths, timestamps, tones and hashes. Use `--help` to list the profiles.

## Preparing the evidence

Keep the original recording, revision, hashes and permissions private. Use a separate private directory for each run. Preserve event order, directions and exact messages. Never remove unexpected replies or fill gaps with generated data. The [synthetic tests](../test/gm36_command_replay_test.dart) show how to build examples with the existing probe helpers.

Use UTF-8 `capture.json` up to 512 KiB. The file `SHA256SUMS` contains the lowercase SHA-256 of those exact bytes, two spaces, `capture.json` and a newline. Use regular files.

| JSON field | Required value |
| --- | --- |
| `format` | `openmeister36-command-v1` |
| `source` | `synthetic` for generated events or `wired` for an authorized wired recording |
| `revision` | Recording or fixture revision as 40 lowercase hexadecimal digits, with optional `-dirty` suffix |
| `startedUtc` | UTC ISO 8601 timestamp in Dart format, such as `2026-12-31T12:00:00.000Z` |
| `profile` | `controls`, `mute`, `pedal`, `settings`, `recall`, `soak`, `store` or `restore` |
| `events` | Up to 782 objects with nondecreasing integer microseconds `us` since start, `direction` of `out` or `in`, standard base64 `frame` for one complete MIDI message, and lowercase `sha256` of the decoded bytes |
| `targetBank` | For Store and restore, standard base64 of the independently reviewed full GM36 bank report expected after the transfer. Include unchanged destinations. Never derive the target from the recorded result. |

## Checks

Each profile begins with an optional identity inquiry and matching reply, then a requested edit buffer and requested settings. Both GM36 reports must be present. MIDI Learn must be off and the settings fields recognized. Each reply has the probe’s eight-second deadline. This is a diagnostic limit. The verifier rejects extra messages, even timing traffic, so it only accepts isolated exchanges.

### Live controls

Include one or more distinct [native fields](gm36-protocol.md#live-parameters) or Live switches. CC 31 may appear first to select a channel. Use canonical MIDI values for CC 31, 52–55, 63 and 64 on the reported receiver or Omni. Each command can have one immediate matching parameter report or an exact CC echo. Finish with another requested panel and settings pair. Each edited field must match, including all eight modulation bits. The settings flags supply effects bypass.

The verifier rejects unrelated changes to panel bytes, reserved bits, bypasses, address, receiver, global modes, mute or speaker indication. After a voice change the [GM36 simulator](../lib/session/gm36_simulator.dart) can recover local Gain, Volume, Boost and EQ. The verifier allows those differences for untouched controls only. With Global EQ active, untouched Resonance and Presence must still match. This exception models the simulator and needs physical verification.

### Performance and settings

These profiles check one command per capture. Except for `pedal`, include a second requested settings report identical to the baseline immediately before the command, then a fresh requested settings report after any panel reads. An optional immediate response cannot replace those reads. Channel commands must match the receiver unless Omni is on. The speaker indication must stay stable and cannot establish a safe cabinet load. Modified and FX access flags may change.

| Profile | Required evidence |
| --- | --- |
| `mute` | The faceplate may make one extra settings read before the command preflight. Both must agree with the baseline. CC 9 must change only bit 0 in the mute and bypass byte. An exact CC echo or matching parameter report is optional. |
| `pedal` | CC 7 or 20 with an optional exact echo. The summary gives `observedCommands`, `echoObserved` and `positionReadback: false`. A Gain or Volume report cannot establish pedal position or a conversion curve. |
| `settings` | One setup change covering channel and Omni, Global EQ or Global Power Soak. An immediate settings report, if present, must also match. Global Power Soak requires a speaker indication and [eligible firmware reply](gm36-protocol.md#identity-and-firmware) at the start. |
| `recall` | Program Change with speaker indication, then two identical requested edit buffers at the requested address. One preceding matching program echo or addressed slot report is optional. The final mute state must match the baseline. This checks repeatability and address only. |
| `soak` | CC 30 with 0, 31, 62, 93 or 124. Nonzero steps need a speaker indication. An exact echo or matching parameter report is optional. Require one requested panel with the same address and only the requested output step changed. |

The [command checks](../tool/gm36_command_profiles.dart) follow the GM36 [session](../lib/session/gm36_operation.dart). They do not infer physical delivery, speaker output, interrupted-command recovery or changes to unobserved state.

### Persistent transfers

**Store and restore.** Include two identical full bank reads and a third matching preflight. The original and reviewed banks determine which slots must change, in ascending order. Store requires one changed slot and restore accepts one through 128. Stored Power Soak may differ from the original and must match the reviewed target. Reserved bits must match the original. For each change include the original addressed read, exact write, positive GM36 acknowledgement and exact addressed readback. End with a complete bank read matching the reviewed target byte for byte.

The verifier checks consistency. It cannot authenticate a source label, prove the backup was saved, establish user approval or distinguish every delayed duplicate. A match does not establish hardware behavior, audible results or interoperability with the official app.
