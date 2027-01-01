# Contributing to OpenMeister36

This repository builds only the GrandMeister 36 editor. Start with the [documentation index](docs/README.md) and [architecture](docs/architecture.md).

For optional reverse engineering, follow the [installed GM36Remote workflow](docs/research.md#installed-app-inspection).

Use [read-only replay and restore rehearsal](docs/probe.md) or [command replay](docs/command-replay.md) to investigate existing evidence without connecting to a device.

## Report a problem

Use the [defect form](.github/ISSUE_TEMPLATE/defect.yml) for reproducible problems. Include the revision, platform, steps and expected and actual behavior. Try to reproduce it offline. For existing equipment observations, use the [hardware form](.github/ISSUE_TEMPLATE/hardware.yml). Separate device discovery, valid replies, persistent state and audible behavior. Never repeat a risky operation to demonstrate a problem.

Report unexpected output, unsafe imports and privacy issues [privately](SECURITY.md). Omit raw traffic, user banks, serial numbers, network details and local paths.

## Prepare a change

1. Start a focused branch from `main`. Identify the [acceptance row](docs/parity.md), [evidence](docs/verification.md) and [backlog item](docs/backlog.md) if applicable. Follow [repository conventions](AGENTS.md).
2. Add synthetic fixtures and a regression test for behavior changes. Preserve unedited raw bytes. Use the simulator and fake drivers, including for write paths. Physical work needs explicit authorization for the operation. Start with the [read plan](docs/verification.md#physical-read-plan) and [command limits](docs/commands.md).
3. Check narrow and landscape layouts, touch targets, keyboard focus and large text. Review [rendering fixtures](test/goldens/README.md) before updating expectations. Verify documentation against actual commands, labels and links.
4. Run the checks below and build affected targets. Use the [pull request checklist](.github/PULL_REQUEST_TEMPLATE.md) for review against `main`. Report platform, commands, results and skips. Distinguish simulated, physical and official app results. A merge into `main` does not publish a release.

## Local checks

Use the [platform setup](README.md#run-from-source), Python 3, Node.js 20 or newer and desktop Chrome. From the repository root run the [CI checks](docs/ci.md#local-checks). To run only the guide checks after setup:

```sh
dart analyze lib/ui/gm36_guide.dart test/gm36_guide_test.dart
flutter test --no-pub test/gm36_guide_test.dart
```

For version changes, follow the [versioning policy](docs/versioning.md). Update [pubspec.yaml](pubspec.yaml) and regenerate the labels instead of editing generated files.

## License and privacy

Contribute work you can share under the [MIT license](LICENSE). Record the source, revision, SHA-256 and license of third-party materials. Preserve [required notices](docs/source-audit.md). Keep proprietary art, manuals, app binaries, artist libraries and private evidence outside commits and attachments. Use independently drawn controls.
