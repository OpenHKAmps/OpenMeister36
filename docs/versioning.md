# OpenMeister36 versioning

OpenMeister36 has one version across platforms and a separate release history from the other OpenHKAmp apps. The current source version is in [pubspec.yaml](../pubspec.yaml). It does not indicate that a release was published.

See [desktop packaging](desktop-release.md) for beta downloads, verification and Homebrew updates. The [Linux installer](desktop-release.md#linux-installer) tracks the latest published Linux downloads independently of the source version. Keep the current `install.sh` on `gh-pages` when deploying a web build from an older tag.

## Changing the version

1. For the next beta, change only `openmeister_prerelease: beta.N`. To change the base version, edit the three numbers before `+` in `version`.
2. Run `python3 -B tool/app_version.py --write`. It copies the beta counter into the Flutter build field and updates the [Dart label](../lib/app_version.dart) and [Windows fallback](../windows/runner/Runner.rc).
3. Run `python3 -B tool/app_version.py` to verify the files. Review and commit them together. [CI](ci.md) repeats the check.

The generator accepts `dev`, `dev.N`, `beta.N` and `rc.N`. Omit the prerelease field for stable versions. Outside beta, set the numeric build field explicitly. Use positive integers up to 65535. Before an update, check that the native build number satisfies the platform's upgrade rules, particularly if the base version changes. Hardware and official app compatibility remain separate [verification](verification.md) questions.

## Where the version goes

| Destination | Example for the first desktop beta |
| --- | --- |
| Settings, license page and portable archive | `0.1.0-beta.2` |
| Flutter manifest | `0.1.0+2` |
| Apple short version and build number | `0.1.0` and `2` |
| Android version name and code | `0.1.0` and `2` |
| Windows file version | `0.1.0.2` |
| Debian package | `0.1.0~beta2-1` |
| Web editor and Flutter `version.json` | `0.1.0-beta.2` in the editor, `0.1.0` and `2` in the generated file |
| Git tag | `v0.1.0-beta.2` |

## Distribution checks

Normal development and pull requests need no tag. For an authorized distribution, use a clean checkout with the exact public version tag pointing to HEAD. Run `python3 -B tool/release_check.py` before building. It rejects development labels, stale version files, uncommitted changes, untracked files and missing or mismatched tags. Ignored build output is allowed.

After building in that same checkout, run `python3 -B tool/release_check.py TARGET PATH`. Use a bundle directory for `macos`, `ios`, `linux`, `windows` or `web`, and the actual archive for `apk` or `appbundle`. Keep the resulting revision record private. Matching version fields alone cannot establish which source produced a binary.

## macOS package checks

For a locally built universal release, run these commands from the repository root on macOS. Use a fresh output path.

```sh
app="build/macos/Build/Products/Release/OpenMeister 36 Beta.app"
python3 -B tool/check_macos.py "$app"
tool/package_macos.sh "$app" "build/OpenMeister36-$(python3 -B tool/app_version.py)-macOS.zip"
```

The inspector checks the product identity, document types, network disclosure, entitlements, bundled frameworks, signatures, architectures and notices. The ZIP tool repeats the inspection after extraction. Neither command signs or uploads anything. For a Developer ID candidate, `python3 -B tool/check_macos.py "$app" --distribution` also requires the release checks and timestamped Developer ID signatures. Launch tests, notarization and Gatekeeper verification remain separate.

See [Linux packaging](linux.md#package-a-local-release) for the portable archive and Debian package checks.

## Web publishing

The [web editor](https://openhkamps.github.io/OpenMeister36/) runs from the root of `gh-pages`. The [pull request workflow](ci.md) only builds and tests. Merging into `main` does not deploy the site.

### Test the project path locally

Use the [pinned SDK](../CONTRIBUTING.md), Node.js with Playwright available to `require`, and Chrome. Set `CHROME_EXECUTABLE` if Chrome is installed at a custom path. These checks do not upload files or open MIDI devices.

```sh
flutter --no-version-check pub get --enforce-lockfile
flutter --no-version-check build web --release --no-pub --base-href /OpenMeister36/ --no-web-resources-cdn
node tool/test_web_instance.cjs --pages
```

The [browser check](../tool/test_web_instance.cjs) serves the compiled editor inside an isolated browser profile. It checks the [base path](https://docs.flutter.dev/ui/navigation/url-strategies#hosting-a-flutter-app-at-a-non-root-location), manifest, numeric version, startup, duplicate tabs, resizing, MIDI access errors and library downloads. It intercepts requests locally. Use `--built` instead for a local root build.

### Publish an authorized build

1. Run `python3 -B tool/release_check.py` in the clean tagged checkout before building. Run the commands above and then `python3 -B tool/release_check.py web build/web` in that same checkout.
2. Publish only the **contents** of `build/web` and an empty `.nojekyll` at the root of `gh-pages`. Exclude `.last_build_id`, source maps, debug symbols and private files. Review the staged file list before pushing. Use the [branch root as the Pages source](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site).
3. After deployment, check the hosted editor in a fresh browser profile. Verify the version in Settings, reload, open a local memory, and confirm that the app waits for a connection request before asking for MIDI access.
