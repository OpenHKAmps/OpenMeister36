# OpenMeister 36 Beta Windows x64 smoke test

## Source checks

With PowerShell 7 on PATH, run from the checkout root.

```sh
pwsh -NoProfile -File tool/windows_smoke.ps1 -CheckSourceOnly
python3 -B tool/test_windows_smoke.py
```

These checks inspect the package, Dart entry point, receiver mode and
Windows runner identity without building the application.

## Native validation

The guest must already have an interactive desktop, Windows PowerShell 5.1 or PowerShell 7, Git, the x64 Flutter 3.50.4 SDK and a usable C++ toolchain. Flutter needs working symbolic links for plugins. If policy prevents script execution or symlink creation, stop and report the provisioning issue. The test does not request elevation or alter policy.

Follow [Flutter's Windows setup guide](https://docs.flutter.dev/platform-integration/windows/setup) for Visual Studio with **Desktop development with C++**, CMake tools and the Windows SDK. Include the MSVC x64/x86 build tools that Flutter checks through Visual Studio Installer. An Arm64-hosted compiler can produce x64 output. Microsoft lists the [available host and target combinations](https://learn.microsoft.com/en-us/visualstudio/install/visual-studio-on-arm-devices#native-arm64-toolset) including `HostARM64\x64`.

Check the distinction between target and host tools. The pinned [Flutter Visual Studio discovery code](https://github.com/flutter/flutter/blob/fd84ba6db81a704a5cc59ea539c3ecc244c930b3/packages/flutter_tools/lib/src/windows/visual_studio.dart) queries Visual Studio Installer for `Microsoft.VisualStudio.Component.VC.Tools.x86.x64` and `Microsoft.VisualStudio.Component.VC.CMake.Project`. Under the x64 override its direct tool lookup expects `Hostx64\x64` and `vcvars64.bat`. The availability of a native Arm64 cross-compiler alone does not prove those paths or the x64 workload are present.

Use a fresh checkout and disposable profile. Cache the pinned Flutter Windows
artifacts and locked dependencies in advance. Disconnect networking and MIDI
hardware before starting the test. Set `FLUTTER_ROOT` or put Flutter on PATH.

```powershell
.\tool\windows_smoke.ps1 -RunTests
```

The script resolves the lockfile offline, analyzes, runs tests and builds
the release. It checks the bundle, opens the application, expects the
second launch to exit successfully while the original window stays
responsive, then requests a normal close.

Add `-TestDocuments` to check synthetic startup inputs and a second valid
document sent to the running editor. The verifier checks both protected
backups, the unchanged active draft and the original input files.

Inspect `build/windows-smoke-gm36-*.log` privately for a final
`PASS Windows smoke test`. This check does not establish device
interoperability or visual accuracy.
