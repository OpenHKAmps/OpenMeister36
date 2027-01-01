# OpenMeister 36 Beta for Linux

OpenMeister36 is an independent editor for the Hughes & Kettner GrandMeister 36. This portable archive targets Debian 13 on ARM64 or x86-64. Use the archive for your processor.

## Run the editor

Extract the archive, keep the directory together and run `./openmeister36` from inside it. The editor uses GTK 3, OpenGL, EGL, GLES 2 and ALSA. On Debian 13, check for `libgtk-3-0t64`, `libgl1`, `libegl1`, `libgles2` and `libasound2t64`. MIDI requires ALSA sequencer access.

The editor starts offline. Use APP to edit your local libraries. The desktop launcher accepts `.gm36memory` and `.gm36` libraries and complete GM36 SysEx banks. A second launch requests the existing window. Allow imports to finish before ending your desktop session. The portable archive includes desktop metadata in `share/` and does not change system registration.

## Beta limits

Start with the simulator to practice storing and restoring presets. No physical GrandMeister 36, WMI-1 or file exchange on a physical iPad has been verified. Keep original banks intact. On eligible wired interfaces the beta can send commands to a real amp. To monitor only, leave Live edits disabled and avoid mute, recall, Store, settings changes and transfers.

See `LICENSE` and `notices/` for project and third-party terms. The license page in Global Settings lists bundled dependency notices. OpenHKAmp is unaffiliated with Hughes & Kettner.
