# GM36 verification record

## Compare checks

The full Flutter suite passed. [Synthetic MIDI tests](../test/gm36_bank_workflow_test.dart) checked cached and single-slot reads, edit retention and rejection of late replies. A reported reference left the sounding slot unconfirmed. [Editor tests](../test/gm36_remote_test.dart) checked the comparison picker, one fresh bank read on a three-second hold and reuse of the snapshot from Settings. No physical GM36 was tested.

The [compiled Chrome test](../tool/check_web_poll.cjs) used synthetic MIDI. A tap read slot 1 once. A three-second hold opened **Compare Memories** with a full bank. The test checked both Gain columns for visible text and exact values on first expansion. Hiding and restoring exact values, expanding or collapsing all rows and combining filters caused no further bank reads, writes or recalls.

[Comparison tests](../test/comparison_fields_test.dart) check direction at native precision, including levels that round to the same percentage. They distinguish switch states from numeric changes. [Widget tests](../test/gm36_comparison_test.dart) cover arrows, On/Off badges, search, column alignment while scrolling and 320-pixel layouts with doubled text.

## Deluxe 40 import review

The [picker tests](../test/gm40_memory_import_test.dart) check both wattage rows, screen reader labels and access to both actions at 360 × 480. In Chrome, **Cancel** left the library list unchanged. **Import copy** added a synthetic Deluxe 40 bank as a GM36 library that remained available after reload. Neither action requested MIDI access.

## Official app re-import on Mac

On January 1, 2027, GM36Remote 1.1.0 (build 25020601), the official iPad app running on macOS, opened a synthetic `.gm36memory` file through Launch Services with USB MIDI disconnected. The production codecs generated a GM36 bank, converted it to GM40 and converted that copy back to GM36. Each official app received its own format.

The official app saved a new archive in Documents. Its bytes differed, but resolving the keyed archive references and comparing typed values showed **zero differences** across all 128 slots and library fields. The fixture included named presets, author credits, four channels, all five Power Soak positions, a writable bank and active slot 47. OpenMeister36 decoded the saved file and matched the source tones and metadata.

In headless Chrome, OpenMeister36 also imported the official GM40Remote save through [Library → + → Import](editor.md#import-a-deluxe-40-library). The converted library remained available after reloading.

### Official edit and Share export

With MIDI disconnected, the same official app edited the synthetic bank in APP mode. Slot 48 gained Boost. During the first Store attempt slot 47 changed to an unnamed initialized tone. After another edit it also had Boost enabled. The remaining 126 slots matched the original. The [first Store check](#first-store-in-gm36remote) reproduced the loss and verified a way to avoid it. **Library → Share → Save** produced a file identical byte for byte to the edited archive in Documents.

OpenMeister36 imported this export in headless Chrome and retained the bank after reload. Its production codec independently decoded the Share file and re-encoded it. All typed fields, including the active slot, names, author credits and 128 preset records, matched after resolving object references.

This checks one writable bank on macOS. Exchange on a physical iPad, protected libraries and amplifier behavior remain separate checks. The private evidence folder `reimport-20270101` contains the inputs, official saves, Share exports, comparisons and hashes.

### First Store in GM36Remote

On January 1, 2027, two fresh synthetic banks opened intact in GM36Remote 1.1.0 (25020601) on macOS with MIDI disconnected. Each contained 128 named slots with active index 46. Both initially showed Slot 47 at the top and preset 128 below.

- With the displays out of sync, the upper list still showed Slot 47 after an edit and a visit to Library and Share. Holding Store then changed that record to an unnamed initialized tone. A previous hold had not reproduced the loss.
- In the second bank, selecting Slot 47 from the upper list first aligned the lower display to bank 12, C, preset 47. Enabling Boost produced the modified marker. After visiting Library and Share, holding Store and quitting, the only field that differed from the source was Boost in slot 47.

The mismatch is a warning sign. The tests do not isolate the internal cause in the official app. [OpenMeister36 workstation tests](../test/gm36_workstation_test.dart) start at slot 128, import the same pattern, check the selected tone before editing and verify the first Store across all slots after reopening. No reselection is needed in OpenMeister36.

## Factory bank and status indicators

The [Chrome test](../tool/check_web_poll.cjs) used a simulated MIDI port in the compiled web editor. It read the factory bank twice and verified that the second read detected the duplicate.

[Guide tests](../test/gm36_guide_test.dart) cover factory reads, restricted amp states and separate results for reset and preset searches. [Session tests](../test/gm36_command_session_test.dart) also check all 128 synthetic FSM echoes before a Program Change and two echoes while it is pending.

[Factory tests](../test/gm36_factory_test.dart) cover a separate factory read on a synthetic wired GM36. [Connection tests](../test/gm36_connection_recovery_test.dart) inject the two menu flags, test mode and power failure. The editor reports the condition, disables Live and requires the user to enable it again after recovery. No physical GM36 or footswitch was tested. Deluxe 40 results cannot verify this model.

## Current confirmation workflow

[Compiled Chrome checks](../tool/check_web_poll.cjs) start at a simulated 1B. PRESET UP recalls 1C, BANK UP stages 2C without sending a Program Change, and D recalls 2D. The tests verify the two program numbers, the indicated letter and the absence of a recall prompt. These gestures have not been tested on a physical amp.

See [when the editor asks for confirmation](editor.md#when-the-editor-asks-for-confirmation) for the triggers and choices.

The [browser test](../tool/test_web_instance.cjs) imports a synthetic reference through the catalogue and checks for a source notice without a confirmation dialog. The [simulator test](../test/gm36_remote_test.dart) restores one slot and a full bank directly. Copying a stored tone into APP still requires confirmation.

[Simulated wired tests](../test/gm36_connection_recovery_test.dart) cover direct Power Soak, Speaker Off and Global Power Soak actions, the preset list’s Preview and Recall choices, cancellation, stale connections and protected backups. For Store and Restore they check that one confirmation shows each affected slot and both Power Soak levels. [Manage tests](../test/gm36_manage_presets_test.dart) cover direct draft edits and Undo, including recovery of a displaced final slot. They also check that Save on exit commits the reviewed changes once and keeps failed edits available for retry. The revised controls have not been tested on a physical amplifier.

The [browser test](../tool/check_web_poll.cjs) uses synthetic Web MIDI to store an APP preset in 1B with a change from 5 W to Speaker Off. Cancel writes nothing. Store writes only 1B and verifies all 128 presets without sending a live Power Soak or Program Change command. The [review layout tests](../test/transfer_review_test.dart) cover all 128 changed levels in one scrollable dialog with the actions visible.

On January 1, 2027, static analysis and all 478 host tests passed on macOS, including the updated Compare and preset controls. Release builds compiled for universal macOS, Linux ARM64 and web. The macOS signature check passed. Headless Chrome exercised the compiled editor with synthetic MIDI. The earlier Linux ARM64 run of 69 focused tests predates the direct power controls. The results below describe earlier builds.

## Desktop package checks

### 1.0.0-beta.3

[This beta](https://github.com/OpenHKAmps/OpenMeister36/releases/tag/v1.0.0-beta.3) corrects the version number of 0.1.0-beta.3. The editor features are unchanged. All seven public files matched their local sizes and SHA-256 checksums. Testing on a physical GrandMeister 36 is still pending.

- On **macOS**, the universal ZIP passed signature checks for Intel and Apple silicon. Homebrew upgraded 0.1.0-beta.3 in an isolated directory. The app is ad hoc signed and has no Apple notarization.
- On **Linux**, the Debian packages and extracted AppImages passed launch, file import, single-instance and close checks on Ubuntu 24.04 and Debian 13. The checks used native ARM64 and emulated x86-64. The [installer](linux.md#desktop-downloads) upgraded an existing installation and preserved the test library and settings.
- The [published web editor](https://openhkamps.github.io/OpenMeister36/) showed 1.0.0-beta.3 on launch and reload in Chrome. With synthetic MIDI, Compare Memories showed exact values on first expansion.

### 0.1.0-beta.3

All seven [release downloads](https://github.com/OpenHKAmps/OpenMeister36/releases/tag/v0.1.0-beta.3) matched their local sizes and SHA-256 checksums. No physical GrandMeister 36 has been tested.

- The macOS ZIP passed extraction and ad hoc signature checks for Intel and Apple silicon. Apple has not notarized it. A fresh Homebrew tap installed the published ZIP and removed the app in an isolated directory.
- AppImages and Debian packages built twice with identical bytes. On Ubuntu 24.04 and Debian 13, both formats passed launch, file import, single-instance and close checks. The tests used ARM64, emulated x86-64 and AppImage extraction. The headless desktops lacked the accessibility bus.
- The [Linux installer](linux.md#desktop-downloads) passed upgrade, launch, reinstall and removal checks with downloaded release assets. The synthetic library and settings marker stayed intact. On x86-64 the installed AppImage ran under QEMU. The published installer matched the tested script.
- The [web editor](https://openhkamps.github.io/OpenMeister36/) matched the tagged JavaScript. Chrome showed the expected version on startup and reload. With simulated MIDI, Compare Memories showed exact values on first expansion.

### First desktop beta

[Beta 0.1.0-beta.2](https://github.com/OpenHKAmps/OpenMeister36/releases/tag/v0.1.0-beta.2) is the first desktop download. All seven public downloads matched their local sizes and SHA-256 hashes. See [installation](../README.md#install) and [packaging](desktop-release.md).

- **macOS** — The [Homebrew cask](https://github.com/OpenHKAmps/homebrew-tap/blob/main/Casks/openmeister36.rb) installed the same universal ZIP and uninstalled cleanly in a disposable directory. Both architectures passed signature checks. Test copies opened synthetic files, rejected duplicate launches and ran alongside the other editor on Apple silicon and under Rosetta. The app is ad hoc signed. Apple notarization, Gatekeeper on first download and a physical Intel Mac remain unverified.
- **Linux** — Both formats on ARM64 and emulated x86-64 passed launch, file import, single-instance and exit checks on Ubuntu 24.04 and Debian 13. The Debian packages also passed installation and removal. AppImages ran with extraction in containers and mounted through FUSE in separate QEMU guests. Accessibility, native x86-64 and physical MIDI on Linux remain unverified.
- **Linux installer** — The [one-line command](linux.md#desktop-downloads) passed installation, repeat installation and removal on Ubuntu 24.04 and Debian 13. The menu launcher opened the editor in a virtual display on each system. ARM64 ran directly. The x86-64 launch test used an explicit QEMU invocation in the test launcher because Docker rejected direct execution. [Offline tests](../tool/test_linux_installer.py) cover failed downloads, checksum mismatches, conflicts and preservation of user files.
- **Web** — The [published editor](https://openhkamps.github.io/OpenMeister36/) matched the tagged JavaScript build. Chrome showed the expected version, reloaded without requesting MIDI, imported a synthetic bank and passed the connected editor checks below.

### Connected editor checks

The [compiled Chrome check](../tool/check_web_poll.cjs) uses synthetic Web MIDI ports. It reproduced the previous panel collapse and then passed in 0.1.0-beta.2. A Reverb drag crosses a deliberately delayed five-second settings reply. Global Settings remains usable through the next check. The page stays loaded and sends no MIDI writes.

[Widget tests](../test/gm36_connection_recovery_test.dart) verify that a manual read keeps the panel at full size while showing progress. [Session tests](../test/gm36_startup_topology_test.dart) exercise a simulated connection. A simulated port notification during startup triggers a fresh read only after the same interface is confirmed. The test also covers the first Monitor edit. A physical GrandMeister 36 has not been verified.

The [connection and mute tests](../test/gm36_remote_test.dart) use simulated MIDI. Two empty scans leave the controls clear and the connection bar updates when a device appears. A matching mute readback updates the lamp without a success message. Errors and an interrupted Live session still get a separate notice.

### Earlier unpublished desktop candidates

The following results apply only to local packages from [the 0.1.0-beta.1 source tag](https://github.com/OpenHKAmps/OpenMeister36/tree/v0.1.0-beta.1) using Flutter 3.50.4. Those desktop packages were never published. **No physical GrandMeister 36 has been tested.** See the [read-only plan](#physical-read-plan).

- **Mac** — The extracted universal ZIP passed signature, architecture, metadata, notice and private-path checks. Isolated copies with a test app ID launched on Apple silicon and under Rosetta. Synthetic file imports and duplicate launches kept one instance. Physical Intel Macs, downloaded-file Gatekeeper behavior and notarization were not verified. The beta is ad hoc signed.
- **Linux** — Each AppImage and Debian package was built twice from the same bundle on Ubuntu 24.04 with identical bytes. All eight combinations of format, architecture and Ubuntu 24.04 or Debian 13 passed launch, duplicate-window, synthetic file import and exit checks under Xvfb. Debian install, desktop associations and purge passed. The minimal images needed package documentation enabled. GTK logged accessibility warnings.
- **Limits** — ARM64 ran directly in Linux containers. x86-64 ran under emulation. Docker rejected automatic x86-64 AppImage execution, so the unchanged files ran with explicit QEMU. The Xvfb tests used `--appimage-extract-and-run`. Native x86-64, accessibility and physical Linux MIDI remain unverified.
- **FUSE** — In separate ARM64 and x86-64 QEMU guests running Ubuntu kernel 6.8 and FUSE 3, an unprivileged user mounted each original AppImage with `--appimage-mount`. The mounted executable matched the release bundle by SHA-256. This check covers mounting and reading files, independently of the GUI launch tests.

## GM36 beta, December 31, 2026

The write-enabled beta can be evaluated without a GM36. These local checks cover the editor, synthetic MIDI and offline tools for `0.1.0-beta.1`. See [the 43 acceptance rows](parity.md) for coverage by feature. These checks did not cover physical operation, audible behavior or exchange with the official iPad app. See the later [file tests on Mac](#official-app-re-import-on-mac).

| Area | Result |
| --- | --- |
| Source and tooling | Formatting, analysis, product identity, version sync, lockfile and workflow lint passed. 25 Python tests and 11 Node tests passed. Four PowerShell-dependent tests were skipped. No hosted CI run. |
| Host suite | All 422 tests passed on each of macOS ARM64, Linux ARM64 and emulated Linux x86-64. Linux ran in isolated containers. The [offline CLI test](../test/gm36_probe_test.dart) needs Dart on PATH. |
| Editor | The [Delay dial](../test/gm36_editor_test.dart) covered all 256 positions. [Visual checks](../test/goldens/README.md) covered five views with separate Linux and macOS references at the same tolerance. [Guide](../test/gm36_guide_test.dart) and [faceplate help](../test/gm36_editor_input_test.dart) tests exercised large text and narrow and landscape layouts. |
| Libraries | [Archive](../test/gm36_archive_test.dart) and [metadata](../test/gm36_manage_metadata_test.dart) tests retained names, credits and source precision. [Recovery](../test/gm36_drift_test.dart) covered both Store directions after reconnect, another change to a resolved slot and invalidating stale reviews. [Backup checks](../test/gm36_backup_fidelity_test.dart) covered original bytes, long export names and timestamps. |
| Simulated commands | [Mute and defaults](../test/gm36_remote_test.dart) covered one-tap mute, an already satisfied request and group-specific configuration. [Live permissions](../test/gm36_native_permit_test.dart), [effect status](../test/gm36_effect_status_test.dart), [interruption](../test/gm36_live_recovery_test.dart), [bank workflow](../test/gm36_bank_workflow_test.dart) and [transfer verification](../test/gm36_transfer_test.dart) used synthetic endpoints. |
| Offline diagnostics | [Eight replay profiles](command-replay.md) used generated traffic. A [restore rehearsal](probe.md#rehearse-a-restore-offline) verified all 128 simulated slots. A separate lost acknowledgement at slot 64 left 63 verified. A fresh read found 64 applied and 64 unchanged. The optional macOS progress window compiled and rejected missing arguments. |
| macOS | The universal app passed local signature checks and isolated Finder delivery. Cold, warm and forced opens kept one process and the active library. Three numbered imports retained all 128 records. Developer ID signing, notarization and Intel runtime remain open. |
| Linux | ARM64 and emulated x86-64 release builds passed headless launch and document delivery with and without D-Bus. All twelve queued banks survived normal close. The no-bus test logged ATK warnings. |
| Browser | 84 Chrome checks passed with a Flutter lifecycle warning. The [compiled editor](../tool/test_web_instance.cjs) ran locally under `/OpenMeister36/` with 72 resizes, simulated MIDI permission recovery, offline use, two memories in one ZIP and a byte-identical 4,108-byte backup download after reload. Feedback was intercepted locally. These checks used the local build. |
| Official evidence | [Static inspection of GM36Remote 1.1.0](research.md#installed-app-inspection) informed initialization, bank staging, controller conversions, Delay travel, tap, bypass, configuration flags, firmware visibility and archive schema. No GM36, WMI-1, FSM-432, official re-import, Windows runtime or mobile runtime was tested here. |

Run the [local checks](ci.md#local-checks) before preparing a beta. Keep physical results separate and follow the [read plan](#physical-read-plan) if authorized access becomes available.

## Connection bar lettering

At a 1736 × 900 viewport, local Chrome measured the centered OM36 mark at 214 × 50 and OM40 at 312 × 50 logical pixels. The [widget test](../test/gm36_connection_test.dart) checks the OM36 size at 720 and 1024 pixels and hides the mark below 720.

## Earlier OpenMeister 36 lettering

The web release showed the [lettering](../lib/ui/wordmark.dart) centered at 720, 1024 and 1280 pixels in Chrome. At 719 and 360 pixels the header kept the MIDI button and omitted the lettering. At 360 pixels Global Settings displayed it. The macOS ARM64 debug target compiled. Formatting, analysis, 116 host tests and six Chrome tests passed. Chrome logged a lifecycle warning. The MIDI tests used simulated devices.

## Earlier editor and connection updates

115 host tests and three Chrome tests passed with simulated MIDI and local test storage. Chrome logged a lifecycle warning and required forced shutdown after the tests. The web release and macOS ARM64 debug targets compiled. The macOS check used a temporary derived data directory. No physical GM36 or official iPad interoperability was tested.

## Document channel and publisher rename

The OpenHKAmp document channel passed the product source checks, analysis and all 96 host tests, including synthetic Windows profile selection. The Chrome catalog test passed with a lifecycle warning. The macOS ARM64 debug build compiled using a temporary Xcode derived data directory after a build database I/O failure in the synced checkout. Native Windows upgrades and other platform builds remain unverified for this change.

## Standalone desktop checks, December 29, 2026

Flutter 3.50.4 and Dart 3.14.4. The independent `org.openhkamp.openmeister36` source passed its product check, formatting, analysis, 95 Flutter tests and five Python tests. Four PowerShell-dependent checks were skipped. The [migration tests](../test/legacy_import_test.dart) used synthetic records and a mocked folder picker.

The ad hoc universal macOS build passed strict verification and launched on Apple silicon alongside the two other apps. The original window survived four concurrent duplicate launches and a forced Launch Services launch. Quit and relaunch passed. Linux ARM64 ran under Xvfb with and without D-Bus, including concurrent starts, document handoff and normal window closure during twelve queued synthetic bank imports. [Linux details](linux.md) cover software rendering and test limits. No distribution signing, native Intel test, real GM36 or official app interaction is implied.

**No physical GrandMeister 36 has been verified.** A different amp cannot qualify this protocol. The December checks did not include the official app. [Import and Share export on Mac](#official-edit-and-share-export) were tested on January 1. Exchange on a physical iPad remains untested. The [matrix](parity.md) separates implementation from those checks.

## Reproduce offline checks

Use [contributor setup](../CONTRIBUTING.md) first. The following tests use synthetic fixtures and temporary storage.

```sh
flutter test --no-pub test/gm36_parameters_test.dart test/gm36_protocol_test.dart
flutter test --no-pub test/gm36_transport_test.dart test/gm36_session_test.dart
flutter test --no-pub test/gm36_archive_test.dart test/gm36_catalog_test.dart test/gm36_comparison_test.dart
flutter test --no-pub test/gm36_workstation_test.dart test/gm36_editor_test.dart test/gm36_remote_test.dart test/gm36_guide_test.dart
flutter test --no-pub test/gm36_drift_test.dart test/gm36_backup_fidelity_test.dart test/gm36_bank_workflow_test.dart
flutter test --no-pub test/gm36_probe_test.dart test/gm36_command_replay_test.dart test/editor_visual_test.dart
```

On the web, check desktop scrolling and zoom in a narrow window. Test compact and tablet layouts on native targets. Open two libraries, copy a named preset, save and reopen. In Simulator, change a control, store a slot and compare all 128 entries after restoring the original. Confirm that no physical endpoint opened.

## Historical platform evidence

These are GM36 results from earlier source snapshots. Their revision labels are historical identifiers outside this repository’s Git history. They do not certify this standalone checkout. The development environment included Flutter 3.50.4 and Dart 3.14.4.

| Target | Observed | Still open |
| --- | --- | --- |
| macOS | `613f30e` universal arm64 and x86_64 bundle and extracted ZIP passed strict ad hoc signature checks | Notarization, Intel runtime and physical MIDI |
| Linux | `613f30e` ARM64 release passed dependency checks, Xvfb launch, cold and warm document delivery and GIO launch | Physical ALSA and a desktop installation |
| Android | `613f30e` debug package checks. Earlier `459085b` API 37 ARM64 emulator accepted two synthetic banks by warm VIEW and SEND without changing selection | External provider, restart and device tests |
| iOS | `613f30e` unsigned device build checks. Earlier `459085b` iPad simulator rendered portrait controls with letterboxing | Signed installation, landscape and Files handoff |
| Web | `613f30e` local CanvasKit release rendered in isolated Chrome at 1024 × 748 and 360 × 640. Startup and narrow library screenshots matched `459085b`. An earlier IndexedDB test passed with a lifecycle warning | Real Web MIDI, touch and browser file dialogs |
| Windows | Earlier `8e02e2e` MinGW object and resource compilation | [Native build, launch and integration](windows-smoke.md) |

[Library checks](gm36-libraries.md) used a community reader and surrogate Foundation classes. They establish limited file compatibility. The later [official app test on Mac](#official-app-re-import-on-mac) used one writable test library.

## Physical read plan

Only with explicit authorization, record the model, firmware if known, interface, platform and build. Confirm a wired pair and observe unsolicited traffic before requesting anything. Stop on unexpected output, ambiguous ports or disconnection.

Request panel and settings separately. Check direction, lengths, addresses, checksum and timing. Preserve the original frames and hashes privately. Compare two complete bank reads, including reserved bits. Stop on any mismatch. Retain both originals. Never infer permission to restore from a successful backup. Wireless checks require a separately authorized, already configured network. Do not issue a program change, Store, reset, power adjustment or provisioning command.
