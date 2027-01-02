# Linux desktop build and document handling

## Desktop downloads

On Ubuntu 24.04 or Debian 13, open a terminal and run the following as your regular user. You need `curl` and GNU coreutils. If you already installed a `.deb`, keep using the package manager or remove that package first.

```sh
curl -fsSL https://openhkamps.github.io/OpenMeister36/install.sh | sh
```

This runs the [installer](../web/install.sh) from GitHub Pages. It selects x86-64 or ARM64, checks the AppImage and icon against the SHA-256 hashes in the script and installs them under `~/.local/opt/openmeister36`. It adds a menu entry for **OpenMeister 36 Beta** and leaves shell profiles and file associations unchanged.

Launch from the menu or run `~/.local/bin/openmeister36`. If FUSE or its mount helper is missing, the launcher uses extraction mode. To force it, run `APPIMAGE_EXTRACT_AND_RUN=1 ~/.local/bin/openmeister36`.

### Update or remove

Quit the editor. Run the install command again to update. To remove this installation and its launchers while keeping your libraries and settings, run

```sh
curl -fsSL https://openhkamps.github.io/OpenMeister36/install.sh | sh -s -- --uninstall
```

### Manual installation

[Download a Debian package or standalone AppImage](../README.md#manual-installation). The `.deb` registers the app and supported file types. A standalone AppImage leaves desktop registration unchanged.

The AppImage needs a compatible glibc, GTK 3, OpenGL, EGL and GLES 2. Other distributions have not been verified. On supported Debian or Ubuntu desktops with missing dependencies, install them with `sudo apt install libgtk-3-0t64 libgl1 libegl1 libgles2 libgl1-mesa-dri libasound2t64`.

For normal AppImage launch, the system needs FUSE support and a mount helper such as `fusermount3` from the `fuse3` package. If mounting is unavailable, run `./OpenMeister36-0.1.0-beta.3-Linux-x86_64.AppImage --appimage-extract-and-run` from the download directory. Substitute `arm64` on ARM. Run the editor as your regular user. Physical MIDI requires the ALSA sequencer and access to `/dev/snd/seq`. The [MIDI guide](midi.md) explains how to choose ports and confirm a reply. Linux hardware MIDI remains unverified.

The [AppImage launcher source and notices](https://github.com/OpenHKAmps/OpenMeister36/releases/download/v0.1.0-beta.3/AppImage-runtime-fedfad5-source.tar.gz) cover both architectures. The editor source and packaging tools are in [the version tag](https://github.com/OpenHKAmps/OpenMeister36/tree/v0.1.0-beta.3).

## Build and run OpenMeister 36 Beta

Use Flutter 3.50.4 with Dart 3.14.4. The ARM64 test environment was a disposable Debian 13.8 container with Clang 19 and GTK 3.24. The app opens the ALSA sequencer through the Linux MIDI plugin at runtime. A successful link alone does not demonstrate access to a MIDI device.

In a development environment with Flutter on PATH, install the following Debian packages or equivalents. The second line supplies test tools.

```sh
sudo apt-get install clang g++ cmake ninja-build pkg-config libgtk-3-dev libasound2-dev libgl1-mesa-dri
sudo apt-get install python3 desktop-file-utils shared-mime-info dbus-x11 xvfb xauth xdotool x11-utils
flutter pub get --enforce-lockfile
flutter build linux --release --no-pub
flutter test --no-pub
```

Keep the entire release bundle together. Replace `arm64` with `x64` for a native x64 build.

```sh
bundle=build/linux/arm64/release/bundle
ldd "$bundle/openmeister36"
"$bundle/openmeister36"
```

The executable and supporting libraries must stay together. Test local document delivery with a synthetic `.gm36memory`, `.gm36` or GM36 `.syx` bank. Check launch with a file and delivery to an already running window. Verify the imported record in Libraries without changing the active selection. Avoid registering a handler on a user's desktop during tests. See [document handling](documents.md) and [verification](verification.md).

## Reopening the app

A second launch asks GTK to present the original window. The `openmeister36` launcher uses the Linux abstract Unix socket `org.openhkamp.openmeister36.<uid>`. The suffix is the effective user ID. Both endpoints verify the peer’s user ID. Within the same Linux network namespace this also works across different session buses or without D-Bus. A new HOME or X display does not isolate the endpoint. The kernel releases the socket when the process exits. Window managers can restrict focus changes.

The launcher resolves relative paths before sending them to the running editor. One activation packet can carry up to 128 local paths within 64 KiB. The editor applies its ordinary file checks and import queue.

If the first process has reserved its endpoint but is still starting, the launcher retries the connection for up to one second. If the endpoint remains unavailable it exits with an error. It never retries a sent request or starts a competing window on failure.

## Package a local release

Use a trusted release bundle built for the current host. Both tools check the [version](versioning.md), architecture, file inventory, license notices and desktop metadata. The portable archive includes [user instructions](linux-readme.md). Run the following from the project root on Ubuntu 24.04 or Debian 13 with Python 3.10 or newer, binutils, dpkg-dev, desktop-file-utils and shared-mime-info installed.

```sh
case "$(dpkg --print-architecture)" in
  arm64) target=arm64; arch=arm64 ;;
  amd64) target=x64; arch=x86_64 ;;
  *) exit 1 ;;
esac
bundle="build/linux/$target/release/bundle"
out="build/packages"
python3 -B tool/package_linux_archive.py "$bundle" "$arch" --check-only
python3 -B tool/package_linux_archive.py "$bundle" "$arch" "$out"
tool/package_linux_deb.sh "$bundle" "$out"
deb="$out/openmeister36_$(python3 -B tool/app_version.py --debian)_$(dpkg --print-architecture).deb"
tool/test_linux_deb.sh "$bundle" "$deb"
```

The last command compares extracted files with the bundle and tests architecture rejection without installing or launching the app. For an authorized distribution, add `--distribution` to each packaging command to require a clean checkout and matching release tag. Confirm installation, upgrades and document handling separately on both architectures. See [verification](verification.md) for package and launch checks.

## Test in an isolated environment

Run these commands in a disposable container without an existing copy of the app. The smoke test starts a temporary desktop, places another window in front, and verifies that a second launch restores focus to the original window. The second run disables the session bus.

```sh
LIBGL_ALWAYS_SOFTWARE=1 xvfb-run -a tool/linux_open_test.sh "$bundle"
WITHOUT_BUS=1 LIBGL_ALWAYS_SOFTWARE=1 xvfb-run -a tool/linux_open_test.sh "$bundle"
```

### Closing during startup and document imports

The smoke test hands off twelve distinct 128-slot banks, immediately requests a normal window close with X11 `WM_DELETE_WINDOW`, checks for a successful exit, and verifies every stored bank byte for byte. It also checks that the active library did not change. The test needs Python 3, libX11 and GNU coreutils.

A close request waits for Dart to acknowledge each queued document. Reactivating the application cancels that close request. If no document makes progress for 15 seconds after the request, the launcher logs a warning and quits. An unfinished import may then be missing. The timer runs on GTK’s main loop and cannot recover a frozen UI thread. A normal close has no timer delay.

Flutter 3.50.4 detaches the GTK window at quit. The runner now hides it and disposes the engine at application shutdown, so rendering can finish before process teardown. The software renderer can take additional time to finish after the window disappears. Recheck this behavior when updating Flutter, particularly `fl_platform_handler.cc` and `fl_engine.cc`.

### Historical results

In a Debian 13 ARM64 Xvfb test using Mesa Gallium 25.0.7, LLVM 19 and a fresh home for each launch, immediately closing the first visible window caused 10 segmentation faults in 12 trials before the change. After the change all 12 exits succeeded. A separate Flutter counter application with stock Linux launcher code also completed all 12 trials. This test exercises software rendering and gives no hardware GPU coverage.

The queued-bank check passed with and without D-Bus. In a separate 48-bank trial, reactivation during a pending close kept the original window open and all 48 banks were preserved byte for byte. A temporary runner with the document-ready signal suppressed exited after approximately 15 seconds with a warning and no imported banks. That fixture simulates a stalled document channel while GTK still processes events.

See [desktop release packaging](desktop-release.md) for the published AppImage and Debian build steps, runtime source and attribution.
