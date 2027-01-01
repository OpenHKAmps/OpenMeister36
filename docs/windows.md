# OpenMeister 36 Beta on Windows

This checkout builds `openmeister36.exe` from `lib/main.dart`. See the
[Windows smoke test](windows-smoke.md) for source and native validation.

## Optional cross-compile checks

After resolving local Flutter dependencies, use a Unix host with Python 3,
MinGW-w64, a C++17 compiler and a Flutter SDK containing the engine sources.

```sh
python3 -B tool/check_windows_runner.py
c++ -std=c++17 tool/check_windows_documents.cpp -o /tmp/document-policy
/tmp/document-policy
```

These checks compile runner objects and resources and exercise the local
document policy. Windows linking, launch and device behavior require
separate verification.

## Dependencies

Install Flutter and a licensed Visual Studio installation with the Desktop
development with C++ workload, MSVC, CMake tools and a Windows SDK. The
MIDI plugin requires CMake 3.15 or newer. See the [Flutter Windows setup
guide](https://docs.flutter.dev/platform-integration/windows/setup).
The IDE, Windows SDK and operating system have separate vendor terms.
OpenMeister source uses the [MIT license](../LICENSE).

The Windows plugin resolution below was checked against the package LICENSE
files in the local cache. All six carry BSD three-clause terms. Retain their
notices for source and binary distribution, along with Flutter and all
other shipped dependency notices. Recheck when pubspec.lock changes.

| Windows package | Version | Native role |
| --- | --- | --- |
| flutter_midi_command_windows | 1.4.0 | WinMM via Dart FFI plus C++ topology notifications |
| file_selector_windows | 0.9.3+6 | Native open/save dialogs |
| path_provider_windows | 2.3.1 | Data paths via Dart and Windows APIs |
| share_plus | 13.3.1 | Windows share UI |
| url_launcher_windows | 3.1.7 | Registered transitively through share_plus |
| jni | 1.3.0 | Transitive Android dependency, optional on Windows |

The generated Windows plugin list includes jni through path_provider_android.
OpenMeister has no Windows JVM feature. The Windows project disables CMake's
[optional JNI discovery](https://cmake.org/cmake/help/latest/variable/CMAKE_DISABLE_FIND_PACKAGE_PackageName.html)
to avoid acquiring a runtime dependency on developer machines with a JDK.
A local CMake probe with a simulated JVM library path generated the plugin
target with discovery enabled and skipped it with discovery disabled.
Reassess if Windows ever needs Java.
