# GM36 read-only diagnostics

The [offline replay](../tool/gm36_replay.dart) reads a private capture directory. It opens no MIDI device or network connection. The optional macOS recorder below uses a single wired interface. Both paths are **unverified on physical GM36 hardware**.

For a recording that includes writes, use the separate [command replay format](command-replay.md). The recorder here only collects the four read exchanges below.

## Replay a capture

From a checkout with [dependencies installed](../CONTRIBUTING.md), set `CAPTURE` to the directory printed by the recorder.

```sh
dart tool/gm36_replay.dart "$CAPTURE"
```

Replay checks the SHA-256 manifest and each frame digest, then passes all eight frames through the [GM36 codec](../lib/protocol/gm36.dart). It expects these requests and replies in order.

| Read | Required reply |
| --- | --- |
| Panel | GM36 edit buffer. A stored preset cannot substitute for it. |
| Settings | Four-byte GM36 configuration from the amplifier endpoint. |
| Bank 1 and bank 2 | Two complete, byte-identical reports including all 128 slots and reserved fields. |

The JSON summary contains the source label, model, slot count, bank agreement and round-trip times in microseconds. It omits paths, identifiers, hashes and tone data. Exit 0 means the checks passed. Exit 1 means missing, invalid or inconsistent evidence. Exit 64 means incorrect arguments.

Timing includes host and driver work. The recorder allows eight seconds per exchange and 90 seconds for the host. These are tool limits. The protocol has no transaction IDs, so a delayed duplicate may resemble a second reply. Matching hashes cannot establish provenance. A successful replay provides no evidence of a hardware write, restoration or the selected preset number.

To exercise the whole replay with generated tones and a fake driver, run `flutter test --no-pub test/gm36_probe_test.dart`. The test deletes its temporary records.

## Rehearse a restore offline

```sh
dart tool/gm36_replay.dart --rehearse "$CAPTURE"
```

The [rehearsal](../tool/gm36_rehearse.dart) takes the exact bank from the verified read pair. It starts two in-memory simulators with one Gain bit changed in each slot. Power Soak and unknown bits stay intact. The first run restores and verifies all 128 slots. In the second run the simulator accepts slot 64 but drops its acknowledgement. The transfer stops after 63 verified slots. A fresh read should show 64 applied, 64 unchanged and zero conflicts.

The extra JSON field `simulation` describes only those generated runs, even if the original read was wired. No MIDI port, catalog or new backup is involved. The [probe tests](../test/gm36_probe_test.dart) check the summary, original file and a failed integrity check.

## Compare two original reports

```sh
dart tool/compare_banks.dart gm36 FIRST.syx SECOND.syx
```

The [bank comparison](../tool/compare_banks.dart) accepts two 4,108-byte GM36 reports. It lists one-based slots, zero-based byte offsets and changed controller IDs. An empty controller list in a changed slot can indicate reserved data. Keep the output private because it includes both SHA-256 digests. Exit 0 means identical, 2 means different, 1 means invalid or unreadable and 64 means incorrect arguments.

## Optional macOS progress window

The [local viewer](../tool/status/main.swift) displays a JSON file supplied by the operator. Its **View only** badge describes the window. It cannot monitor MIDI or control a test. It refreshes every two seconds. Closing it leaves any independent test running.

```sh
mkdir -p build
swiftc tool/status/main.swift -o build/OM36Checks
build/OM36Checks "$PROGRESS_FILE"
```

Set `PROGRESS_FILE` to a private JSON file with the structure below. Use `pending`, `active`, `pass` or `issue` for each state. Omit raw reports and identifiers.

```json
{
  "title": "GM36 checks",
  "detail": "Simulator",
  "checks": [{"name": "Bank comparison", "state": "pending", "note": "Awaiting readback"}],
  "footer": "Synthetic data only"
}
```

## Optional macOS recorder

Only use this with an identified GrandMeister 36 and explicit permission to read its presets. Follow [wired MIDI setup](midi.md), close other MIDI clients and leave external controllers idle. A listed interface cannot identify the amp connected to it.

```sh
flutter build macos --debug
bash tool/gm36_probe.sh --check-build
bash tool/gm36_probe.sh --list
```

The build check compiles without starting the host. The list command reports eligible interfaces without opening a MIDI route. Set `ID` and `NAME` to the exact values for one duplex interface. **The next command immediately requests the panel, settings and both banks.**

```sh
bash tool/gm36_probe.sh --read "$ID" "$NAME"
```

The [recorder](../tool/gm36_probe.dart) checks the selected interface before each request. It sends no retries, Program Change, controls or writes. A missing reply, unexpected complete message, delivery error or route change stops the run.

After four responses the recorder writes `capture.json` and `SHA256SUMS` to a new private directory under `~/Library/Application Support/OpenMeister36/Research/probe/`, then runs replay. To use another location, set `OPENMEISTER_RESEARCH` to an absolute private directory first.

Keep the originals private even on a bank mismatch. The capture contains the raw presets, start time, source revision and message timing. Keep any separate notes about firmware and the interface private too. Share only the redacted replay summary.
