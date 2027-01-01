# [OpenMeister36](https://github.com/OpenHKAmps/OpenMeister36)

A free, open-source editor for the Hughes & Kettner GrandMeister 36. Build 128-preset libraries offline, compare sounds and practice transfers with a simulated amp. No account or official app is required.

> **We haven’t tested OpenMeister36 on a real GrandMeister 36 yet.**
>
> We’re looking for an owner to help with a [read-only check](docs/verification.md#physical-read-plan) of the current tone and amp settings. To [volunteer on GitHub](https://github.com/OpenHKAmps/OpenMeister36/issues/new?title=I%20can%20help%20test%20OpenMeister36), just tell us which operating system and MIDI interface you use. You can sign up before connecting your amp.

**[Open the web editor](https://openhkamps.github.io/OpenMeister36/)** · [Run from source](#run-from-source) · [User guides](docs/README.md) · [Contribute](CONTRIBUTING.md) · [Agent instructions](AGENTS.md)

Use desktop Chrome for MIDI. The web editor keeps its desktop layout on small screens. Scroll or zoom to reach all controls. Libraries stay in your browser profile. Export them before clearing site data. See [browser help](docs/midi.md#browser-messages) for connection and permission errors.

**[0.1.0-beta.1](CHANGELOG.md) hardware support is experimental.** The beta can change the sound, power, settings and stored presets. Use APP or Simulator to try the editor without touching an amplifier. Tests on a Deluxe 40 cannot establish GM36 compatibility. We haven’t verified file exchange with the official iPad app.

Choose **Info → Feedback** to [open an issue](https://github.com/OpenHKAmps/OpenMeister36/issues/new/choose). Use the [private reporting channel](SECURITY.md) for security concerns.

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

1. Select **Library** to open the **Libraries** screen. Tap **+** to create a library or import a file. Duplicate a locked library before editing.
2. In **APP**, choose a slot on the red display and drag a knob. Tap **Compare** for the current slot. Hover over or hold **Revert** to preview changes, then tap **Revert** or **Redo**. **Store edits before changing slots.** Check the slot first. Holding **Store** for three seconds saves the current APP slot immediately. See [controls and shortcuts](docs/editor.md).
3. Use **Libraries → Edit → Manage presets** to [copy or move presets](docs/preset-manager.md). Hold **Compare** for three seconds to [compare whole libraries](docs/gm36-catalog.md#compare-all-128-slots).
4. Open **MIDI connection** in **Global Settings**. Type `simsim` and press Enter outside a text field to reveal **Simulator**. Select it and switch to **AMP** to rehearse backups and transfers.

![OpenMeister36 comparing synthetic presets](test/goldens/gm36_compare.png)

## Connect a GM36

Start with [MIDI setup](docs/midi.md), [device controls](docs/device-controls.md) and [backup and recovery](docs/backup-fidelity.md). Connecting can send read requests. Verify the model, input and output independently. In Chrome allow MIDI and SysEx access. A port name alone cannot identify the amp. Start with reads and keep a verified export of the original bank before considering any writes. A bank excludes unsaved panel edits and global settings.

The [GM36 profile](docs/gm36-parameters.md) uses 36 W, 18 W, 5 W, 1 W and Speaker Off. Power Soak is stored per preset. The beta also offers [Global Power Soak](docs/settings.md) when a matching GM36 reports firmware 1.0 or later. That option follows the official app and awaits physical verification. Global EQ affects Presence and Resonance. Master stays under physical control.

[Library formats](docs/gm36-libraries.md) · [Earlier libraries](docs/desktop.md#bringing-over-an-earlier-library) · [Parity](docs/parity.md) · [Backlog](docs/backlog.md) · [Security](SECURITY.md) · [Changes](CHANGELOG.md)

OpenMeister36 is independent of Hughes & Kettner. Product names identify the equipment. The [MIT license](LICENSE) permits commercial use under its terms. Retain the [storage license](lib/storage/LICENSE) and [third-party notices](docs/source-audit.md). No official artwork, manuals, app binaries or preset banks are included.
