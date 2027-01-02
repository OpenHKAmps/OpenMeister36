# GrandMeister 36 Beta sessions

[Gm36Session](../lib/session/gm36_session.dart) uses a validated 32-byte record type. The outer model-specific frames are checked by the [GM36 codec](gm36-protocol.md). Parameter selection follows the [GM36 chart](gm36-parameters.md), including the 18 W and 36 W positions.

## Route and read state

Use [MIDI setup](midi.md) to choose an input and output. Connection changes invalidate prior evidence. Recheck the endpoint after a loss. The APP MIDI channel selects the send channel and filters incoming channel events unless APP Omni mode is on. Changing either local setting stops Live. Use **Apply changes** to send AMP receive settings.

| Request | Meaning of a matching report |
| --- | --- |
| Panel | Current edit buffer. A stored-slot response cannot satisfy this request. A 7F 7F address alone cannot prove the sounding program. |
| Settings | Four-byte configuration including receiver, mute flags and global modes. See [speaker indication limits](protocol.md#automatic-speaker-off). |
| Stored slot | [Compare](editor.md#compare-revert-and-redo) can request one record when it is missing from the cache. The reply supplies a reference without replacing the panel or confirming the sounding slot. |
| Bank | Complete 128-record snapshot. Holding Compare requests a fresh bank. **Compare stored bank with APP** in Settings uses the last snapshot. |
| Factory bank | The [catalogue](gm36-catalog.md#preset-catalogue) saves a separate read-only reference. This request leaves the user bank and active library unchanged. |
| Paired bank | Two complete reads on one route must agree before a protected backup is accepted. |

On an eligible wired interface, the editor also requests firmware once during the first panel check. Identity alone never qualifies a route. Global Power Soak requires an identity reply within eight seconds of the request, device ID 0, member 05 and a decimal firmware version of at least 1.0. See [settings](settings.md).

A missing response, malformed data or a changed route is a failed check. The wire format has no transaction IDs. A delayed duplicate can look like an independent reply. Equal packets demonstrate consistency of the bytes received. Alone they cannot prove restoration.

## Preview and hardware commands

A stored preview or a matching library sound cannot establish the amplifier’s current preset. Program and controller events have no model identifier. Never treat an incoming control, passive identity or an open port as write permission.

[Panel navigation](editor.md#browse-banks-and-presets) can issue a checked Program Change even with Live off. An identified panel address can anchor an explicit step. It never sets a Store destination on its own. Preview keeps panel steps local until the user returns to the current tone.

The [device guide](device-controls.md) describes how to connect and use each operation. The [command guide](commands.md) describes the separate beta path for an eligible wired pair after solicited GM36 panel and settings reports. Hardware output requires recognized settings with MIDI Learn off, no Store interlock and no held recovery draft. Channel messages must match the AMP channel unless AMP Omni is on. A recovered draft can coexist with **GM36 connected** while output stays blocked.

Keep Live off for local editing. Save Monitor edits before enabling Live. The editor drops unsent Monitor changes and starts from the last known amp tone. Live sends 21 editor controls and never stores a preset automatically. Audition, pedal, mute, power, recall, settings and persistent transfers have different effects. The amp’s physical Store state has no established MIDI indication. Verify it directly before any operation that can change programs. Do not rely on the provisional jack signal as proof of a suitable load.

On a qualified wired connection, [Live](../lib/session/gm36_live.dart) uses [native fields](gm36-protocol.md#live-parameters) for continuous values and CCs for switches and channel. If a connection or permission is lost during a send, the editor discards queued edits and requires a fresh panel before resuming. An eight-second driver timeout retires the route. Handoff to the driver alone cannot confirm the result at the amp.

A native effect level carries no switch bit. [Effect status](../lib/session/gm36_effect_status.dart) groups contradictory reports into one settings request after 250 ms of inactivity. A switch report, new draft or connection change can cancel the check. Incoming levels never cause a switch write.

## Store after reconnection

The [route comparison](backup-fidelity.md#which-backup-does-compare-use) uses an explicit backup and a fresh stored bank. The editor records each resolved slot at native precision. A second change to the same slot reopens the comparison. The earlier snapshot identifies an interface and port pair, never a unique amp.

A pending approval expires if the relevant tone, destination or route changes. Once a local save has completed, a different library may own the APP buffer. The [workstation](../lib/session/gm36_workstation.dart) checks the destination before updating that buffer. [Regression tests](../test/gm36_drift_test.dart) cover mid-save changes and [dialog tests](../test/gm36_remote_test.dart) cover mid-review changes.

## Simulation and automated checks

[Gm36Simulator](../lib/session/gm36_simulator.dart) starts with synthetic records whose gain equals their zero-based slot number. Channel-local gain, volume, EQ and boost persist across synthetic channel changes. Shared effect levels persist until recall. This is a working model. The exact distribution of transient states and channel memory still needs hardware checks.

The simulator preserves unassigned destination bytes during a Store. Restoring a bank validates all records before replacing any slot. The simulator transfer check compares every byte of each original record. The [searchable comparison](gm36-catalog.md#compare-all-128-slots) checks reserved bits only when both sides retain original reports. Keep `bankDump` for exact archival use. Control maps do not carry reserved bytes.

Run `flutter test test/gm36_session_test.dart test/gm36_transport_test.dart`. The fixtures use synthetic replies and an in-memory driver. They cover the controller chart, all 128 slots, route isolation, duplicate reads, mismatch, malformed and missing replies, low-bit preservation, stale requests, cross-model rejection and output restrictions. No real amplifier, interface or official application was exercised.
