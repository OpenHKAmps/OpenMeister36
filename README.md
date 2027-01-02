# [OpenMeister36](https://github.com/OpenHKAmps/OpenMeister36)

A free, open-source editor for the Hughes & Kettner GrandMeister 36. Build 128-preset libraries offline, compare sounds and practice transfers with a simulated amp. No account or official app is required.

> **We haven’t tested OpenMeister36 on a real GrandMeister 36 yet.**
>
> We’re looking for an owner to help with a [read-only check](docs/verification.md#physical-read-plan) of the current tone and amp settings. To [volunteer on GitHub](https://github.com/OpenHKAmps/OpenMeister36/issues/new?title=I%20can%20help%20test%20OpenMeister36), just tell us which operating system and MIDI interface you use. You can sign up before connecting your amp.

**[Open the web editor](https://openhkamps.github.io/OpenMeister36/)** · **[Install the desktop app](#install)** · [Run from source](#run-from-source) · [User guides](docs/README.md) · [When the editor asks for confirmation](docs/editor.md#when-the-editor-asks-for-confirmation) · [Contribute](CONTRIBUTING.md) · [Agent instructions](AGENTS.md)

Use desktop Chrome for MIDI. The web editor keeps its desktop layout on small screens. Scroll or zoom to reach all controls. Libraries stay in your browser profile. Export them before clearing site data. See [browser help](docs/midi.md#browser-messages) for connection and permission errors.

**[0.1.0-beta.3](CHANGELOG.md) hardware support is experimental.** The beta can change the sound, power, settings and stored presets. Use APP or Simulator to try the editor without touching an amplifier. Tests on a Deluxe 40 cannot establish GM36 compatibility. The [official iPad app running on a Mac](docs/verification.md#official-app-re-import-on-mac) opened, edited and exported one writable test library. OpenMeister36 read the export. We haven’t tested file exchange on a physical iPad.

Choose **Info → Feedback** to [open an issue](https://github.com/OpenHKAmps/OpenMeister36/issues/new/choose). Use the [private reporting channel](SECURITY.md) for security concerns.

## Install

Desktop beta [0.1.0-beta.3](https://github.com/OpenHKAmps/OpenMeister36/releases/tag/v0.1.0-beta.3) runs without Flutter. Choose [macOS](#macos) or [Linux](#linux).

### macOS

[Download the universal ZIP](https://github.com/OpenHKAmps/OpenMeister36/releases/download/v0.1.0-beta.3/OpenMeister36-0.1.0-beta.3-macOS-universal.zip) for macOS 12 or later (Apple silicon or Intel). Unzip it and drag **OpenMeister 36 Beta.app** to Applications. Alternatively, install from our [Homebrew tap](https://github.com/OpenHKAmps/homebrew-tap).

```sh
brew install --cask openhkamps/tap/openmeister36
```

The beta is ad hoc signed and Apple has not notarized it. If macOS blocks the first launch, verify the download and follow [Apple’s guidance](https://support.apple.com/en-us/102445) only if you trust the app. Homebrew uses the same ZIP.

### Linux

On **Ubuntu 24.04 or Debian 13**, run this command as your regular user, without `sudo`.

```sh
curl -fsSL https://openhkamps.github.io/OpenMeister36/install.sh | sh
```

The [installer](web/install.sh) selects the x86-64 or ARM64 AppImage, verifies the downloads with SHA-256 and adds **OpenMeister 36 Beta** to your applications menu. You can also run `~/.local/bin/openmeister36`. To update, quit the app and rerun the command.

[Requirements and removal](docs/linux.md#desktop-downloads) · [Manual installation](#manual-installation)

#### Manual installation

| System | Download |
| --- | --- |
| Linux, Intel or AMD 64-bit | [Debian / Ubuntu](https://github.com/OpenHKAmps/OpenMeister36/releases/download/v0.1.0-beta.3/OpenMeister36-0.1.0-beta.3-Linux-amd64.deb) · [AppImage](https://github.com/OpenHKAmps/OpenMeister36/releases/download/v0.1.0-beta.3/OpenMeister36-0.1.0-beta.3-Linux-x86_64.AppImage) |
| Linux, ARM64 | [Debian / Ubuntu](https://github.com/OpenHKAmps/OpenMeister36/releases/download/v0.1.0-beta.3/OpenMeister36-0.1.0-beta.3-Linux-arm64.deb) · [AppImage](https://github.com/OpenHKAmps/OpenMeister36/releases/download/v0.1.0-beta.3/OpenMeister36-0.1.0-beta.3-Linux-arm64.AppImage) |

[Verify the download](docs/desktop.md#download-checks-and-updates) against [SHA256SUMS](https://github.com/OpenHKAmps/OpenMeister36/releases/download/v0.1.0-beta.3/SHA256SUMS). Run `uname -m` to check your processor. Choose Intel or AMD for `x86_64` and ARM64 for `aarch64`. From the download folder on **Ubuntu 24.04 or Debian 13**, install the matching package.

```sh
sudo apt install "./OpenMeister36-0.1.0-beta.3-Linux-$(dpkg --print-architecture).deb"
```

For the **AppImage**, make the file executable and open it. Replace `x86_64` with `arm64` on ARM.

```sh
chmod +x OpenMeister36-0.1.0-beta.3-Linux-x86_64.AppImage
./OpenMeister36-0.1.0-beta.3-Linux-x86_64.AppImage
```

See [Linux requirements and troubleshooting](docs/linux.md#desktop-downloads) for graphics, MIDI and FUSE. [Verify a download or update the app](docs/desktop.md#download-checks-and-updates). Windows, iOS/iPadOS and Android downloads are planned. This beta has no installer for those platforms.

## Run from source

Install Git and [Flutter](https://docs.flutter.dev/get-started/install) 3.50.4 with its bundled Dart 3.14.4. From the OpenMeister36 repository root, check the target tools and fetch the locked packages. First setup requires network access.

```sh
flutter doctor -v
flutter pub get --enforce-lockfile
```

| Target | Install first | Run |
| --- | --- | --- |
| macOS | Xcode and its command-line tools | `flutter run -d macos` |
| Linux | [GTK, ALSA and build tools](docs/linux.md) | `flutter run -d linux` |
| [Windows](docs/windows.md) | Visual Studio with Desktop development with C++, CMake tools and Windows SDK | `flutter run -d windows` |
| Web | Desktop Chrome | `flutter run -d chrome` |

Build desktop targets on the matching operating system. For Android or iOS, install the platform SDK, start an emulator or simulator, or connect a development device. Run `flutter devices` followed by `flutter run -d DEVICE_ID` with its listed ID. iOS requires macOS and Xcode. See the [verification record](docs/verification.md) for platform limits.

For a local web build, run `flutter build web --release --no-web-resources-cdn` and serve `build/web` on localhost or HTTPS. Scroll or use browser zoom to reach the full desktop layout. Use the same browser profile, host and port to keep access to your local libraries. Export them before clearing site data. See [browser troubleshooting](docs/midi.md#browser-messages).

## Try it without an amp

**APP** edits a library on this device. **AMP** uses the selected simulator or physical route. Offline editing and simulation produce no audio.

1. Select **Library** to open the **Libraries** screen. Tap **+** to create a library or import a file. To convert a Deluxe 40 bank, choose **Import** and select a [`.gm40memory` file](docs/gm36-libraries.md#deluxe-40-import). Duplicate a locked library before editing.
2. In **APP**, choose a slot on the red display and drag a knob. Tap **Compare** for the current slot. Hover over or hold **Revert** to preview changes, then tap **Revert** or **Redo**. **Store edits before changing slots.** Check the slot first. Holding **Store** for three seconds saves the current APP slot immediately. See [controls and shortcuts](docs/editor.md).
3. Choose **Library → Edit**, then **Manage presets** from a writable library’s row menu to [copy or move presets](docs/preset-manager.md). Hold **Compare** for three seconds to [compare whole libraries](docs/gm36-catalog.md#compare-all-128-slots).
4. Open **MIDI connection** in **Global Settings**. Type `simsim` and press Enter outside a text field to reveal **Simulator**. Select it and switch to **AMP** to rehearse backups and transfers. **Transfer** replaces the simulated bank immediately. Hold **Compare** first to review changes.

![OpenMeister36 comparing synthetic presets](test/goldens/gm36_compare.png)

## Connect a GM36

Start with [MIDI setup](docs/midi.md), [device controls](docs/device-controls.md) and [backup and recovery](docs/backup-fidelity.md). Connecting can send read requests. Verify the model, input and output independently. In Chrome allow MIDI and SysEx access. A port name alone cannot identify the amp. Start with reads and keep a verified export of the original bank before considering any writes. A bank excludes unsaved panel edits and global settings.

**[PRESET and A–D](docs/editor.md#browse-banks-and-presets) can change the amp even with Live off.** BANK stages a selection. Tap the top red display and choose **Preview** to browse locally. Before recall, check the cabinet and make sure the physical Store light is off.

On an eligible wired route, **Audition APP slot**, mute and Global EQ act directly. Check the staged routing or pedal value before sending. Power Soak, Speaker Off and supported Global Power Soak changes apply directly.

[Store and Restore](docs/device-controls.md#store-or-restore) save the source Power Soak level. On a wired amp, review all changes to stored levels in one confirmation. Reserved bits must still match.

**FSM-432 foot controller** (optional). OpenMeister handles incoming MIDI preset changes in [simulated tests](docs/research.md#program-change-and-the-footswitch). We haven’t tested a physical GM36, FSM-432 or expression pedal.

The [GM36 profile](docs/gm36-parameters.md) uses 36 W, 18 W, 5 W, 1 W and Speaker Off. Power Soak is stored per preset. The beta also offers [Global Power Soak](docs/settings.md) when a matching GM36 reports firmware 1.0 or later. That option follows the official app and awaits physical verification. Global EQ affects Presence and Resonance. Master stays under physical control.

[Library formats](docs/gm36-libraries.md) · [Earlier libraries](docs/desktop.md#bringing-over-an-earlier-library) · [Parity](docs/parity.md) · [Backlog](docs/backlog.md) · [Security](SECURITY.md) · [Changes](CHANGELOG.md)

OpenMeister36 is independent of Hughes & Kettner. Product names identify the equipment. The [MIT license](LICENSE) permits commercial use under its terms. Retain the [storage license](lib/storage/LICENSE) and [third-party notices](docs/source-audit.md). No official artwork, manuals, app binaries or preset banks are included.
