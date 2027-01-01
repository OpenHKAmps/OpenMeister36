# Editor regression fixtures

OpenMeister renders a synthetic bank with the Roboto Regular, Roboto Medium
and Material Icons fonts from the Flutter SDK. The fixtures contain no official
screenshots, artwork, app binaries or preset files. They run without a network
connection or MIDI.

Run the comparison from the project root with Flutter 3.50.4.

```sh
flutter test test/editor_visual_test.dart
```

At 1024 × 748 the suite checks the APP editor, Info, preset picker and
simulated AMP Compare. The fixtures exercise both 18 W and 36 W, two parts
of the Delay curve and the changed-control rings. A fifth image checks
the top of the compact native editor at 390 × 844.

Linux uses the images in `linux/`. Other hosts use the macOS images here.
Identical font files produce different glyph edges across hosts. Both sets
use the same tolerance. Each comparison divides the rendered panel into
32 × 32 pixel tiles, including partial edge tiles. Each tile must remain within
3.0 mean absolute RGB levels per channel on a 0–255 scale. This allows small
antialiasing differences while detecting local changes such as a missing lamp.
A mismatch writes the new frame to `build/visual_failures/` for review.

After an intended design change, inspect the failure images and refresh
only the affected fixtures. Each run updates the current host's set. Check
both macOS and Linux before committing a shared design change.

```sh
flutter test --update-goldens test/editor_visual_test.dart
flutter test test/editor_visual_test.dart
```

These checks detect changes to OpenMeister's own rendering. They cannot prove
visual identity with another app or correct operation on physical hardware.
