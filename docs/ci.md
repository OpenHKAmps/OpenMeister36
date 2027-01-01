# OpenMeister 36 Beta pull request checks

[The workflow](../.github/workflows/pull-request.yml) checks this repository directly. It runs on pull requests to a public GitHub repository with Actions enabled. There is no push, dispatch, signing, upload or publishing step. This file describes the configuration only. Hosted results require a separate run.

The product check expects package and desktop executable name `openmeister36` and application ID `org.openhkamp.openmeister36`. The [Apple document type](documents.md) is `com.de.synergetik.GM36Remote.gm36memory`.

## Jobs

Five independent jobs each have a 45-minute timeout. A newer run cancels pending checks for the same pull request. Each build uses `lib/main.dart` from the merge commit.

| Job | Hosted runner | Checks |
| --- | --- | --- |
| tests | Ubuntu 24.04 | Product identity, [version sync](versioning.md), Python and Node tests, formatting, analysis, Flutter host and Chrome suites |
| web | Ubuntu 24.04 | Debug web compilation and presence of `build/web/main.dart.js` |
| linux | Ubuntu 24.04 | Install GTK, ALSA and C++ dependencies, compile the debug editor and test headless document forwarding |
| macos | macOS 26 | Compare editor images, check process locking and document delivery, build a universal release and inspect the local app bundle |
| windows | Windows Server 2022 | Compile and link the x64 debug runner and check for `openmeister36.exe` |

Chrome runs the browser storage, display and simulated MIDI tests. It also runs the archive, protocol, transfer and Live permission tests against the browser runtime. The WMI test checks that the browser refuses direct TCP connections. No job accesses a physical amplifier.

Builds stay on the temporary runner. The Linux forwarding check runs the launcher against a synthetic owner. macOS checks use local Swift test programs. No job requires connected equipment, Developer ID credentials or release tags. Compilation and automated tests provide no evidence of physical or official application interoperability.

## Trust and provenance

- Jobs request no repository token permissions and use no third-party actions or repository secrets. They fetch `GITHUB_SHA` anonymously and verify the checked-out commit. This requires a public repository. Treat proposed changes as untrusted and use disposable GitHub-hosted runners.
- Each job checks Flutter tag `3.50.4` against the top-level revision in [project metadata](../.metadata), `fd84ba6db81a704a5cc59ea539c3ecc244c930b3`, before executing the SDK. Review both files and `pubspec.lock` together during upgrades. Each job enforces the lockfile.
- Hosted checks need network access for Git, Flutter artifacts, packages and Linux dependencies. Runner images and downloads may change. Successful checks do not guarantee reproducible binaries.

## Local checks

Run from the repository root with the pinned Flutter SDK, Python 3 and Chrome available.

```bash
python3 -B tool/check_product.py
python3 -B tool/app_version.py
python3 -B -m unittest discover -s tool -p 'test_*.py'
node --test tool/web_instance.test.cjs
flutter --no-version-check pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test tool
flutter --no-version-check analyze --no-pub
flutter --no-version-check test --no-pub -j 2
flutter --no-version-check test --no-pub --platform chrome \
  test/browser/*.dart test/gm36_archive_test.dart test/gm36_protocol_test.dart \
  test/gm36_transfer_test.dart test/gm36_transport_test.dart \
  test/gm36_native_permit_test.dart test/gm36_effect_status_test.dart \
  test/gm36_live_recovery_test.dart test/gm36_write_codec_test.dart
```

For offline workflow review, run `actionlint .github/workflows/pull-request.yml` with ShellCheck on PATH.

For a local release-mode browser check, use the [Pages path test](versioning.md#test-the-project-path-locally). The hosted web job only compiles the debug editor.
