#!/usr/bin/env bash
# Temporary headless debug host, separate from the editor and its catalog.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
case "${1:-}" in
  ""|--help)
    echo 'Usage: bash tool/gm36_probe.sh --check-build | --list | --read ID NAME'
    exit 0 ;;
  --list|--check-build) [[ $# == 1 ]] || exit 64 ;;
  --read) [[ $# == 3 && -n $2 && -n $3 ]] || exit 64 ;;
  *) exit 64 ;;
esac

products="$PWD/build/macos/Build/Products/Debug"
plugin="$products/flutter_midi_command_darwin.o"
if [[ ! -f $plugin ]]; then
  echo 'Run flutter build macos --debug first.' >&2
  exit 1
fi
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
contents="$temp/Probe.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Probe</string>
<key>CFBundleName</key><string>Probe</string>
<key>CFBundleIdentifier</key><string>org.openhkamp.openmeister36.probe</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
xcrun swiftc -I "$products" -F "$products" -Xlinker -rpath -Xlinker "$products" \
  tool/gm36_probe.swift "$plugin" -o "$contents/MacOS/Probe"
flutter build bundle --no-pub --debug --target-platform darwin \
  --target tool/gm36_probe.dart --asset-dir "$contents/Resources/flutter_assets" \
  --depfile "$temp/assets.d"
if [[ $1 == --check-build ]]; then exit 0; fi

if [[ $1 == --read ]]; then
  private="$HOME/Library/Application Support/OpenMeister36/Research"
  export GM36_PROBE_ROOT="${OPENMEISTER_RESEARCH:-$private}/probe"
  [[ $GM36_PROBE_ROOT == /* ]] || { echo 'Use an absolute research root.' >&2; exit 64; }
  GM36_PROBE_REVISION=$(git rev-parse HEAD)
  if [[ -n "$(git status --porcelain -- tool/gm36_* lib pubspec.lock)" ]]; then
    GM36_PROBE_REVISION="$GM36_PROBE_REVISION-dirty"
  fi
  export GM36_PROBE_REVISION
fi
"$contents/MacOS/Probe" "$@"
