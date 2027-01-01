#!/usr/bin/env bash
# Package a trusted Flutter release bundle on native Debian 13.
set -euo pipefail
export LC_ALL=C
umask 022
repo=$(cd "$(dirname "$0")/.." && pwd)
gate=()
paths=()
for arg in "$@"; do
  case "$arg" in
    --distribution) gate=(--distribution) ;;
    -*) echo "Unknown option: $arg" >&2; exit 2 ;;
    *) paths+=("$arg") ;;
  esac
done
if (( ${#paths[@]} != 2 )); then
  echo "Usage: $0 [--distribution] BUNDLE OUTPUT_DIRECTORY" >&2
  exit 2
fi
bundle=$(realpath "${paths[0]}")
out=${paths[1]}
arch=$(dpkg --print-architecture)
version=$(python3 -B "$repo/tool/app_version.py" --debian)
id=org.openhkamp.openmeister36
name="openmeister36_${version}_${arch}.deb"
[[ $(cat /etc/debian_version) == 13.* ]]
[[ -x "$bundle/openmeister36" && -s "$bundle/data/icudtl.dat" ]]
[[ -s "$bundle/data/flutter_assets/NOTICES.Z" ]]
# Apply the portable package's asset, license and file allowlist before
# copying anything from the bundle into the staging directory.
python3 -B "$repo/tool/package_linux_archive.py" "$bundle" "${arch/amd64/x86_64}" --check-only "${gate[@]}"
deps=$(python3 -B "$repo/tool/linux_deb_dependencies.py" "$bundle")
mkdir -p "$out"
work=$(mktemp -d "$out/.deb-package.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
root="$work/root"
app="$root/usr/lib/openmeister36"
doc="$root/usr/share/doc/openmeister36"
mkdir -p "$app" "$doc" "$root/usr/bin" "$root/DEBIAN"
cp -R "$bundle"/{openmeister36,data,lib} "$app/"
ln -s ../lib/openmeister36/openmeister36 "$root/usr/bin/openmeister36"

# Require the exact desktop metadata distributed with this product.
for file in "applications/$id.desktop" "mime/packages/$id.xml" "icons/hicolor/512x512/apps/$id.png"; do
  cmp "$repo/linux/desktop/${file##*/}" "$bundle/share/$file"
  install -Dm644 "$bundle/share/$file" "$root/usr/share/$file"
done
cp "$repo/LICENSE" "$doc/copyright"
cp "$repo/lib/storage/LICENSE" "$doc/storage-LICENSE"
cp "$repo/docs/capture-notice.txt" "$doc/"
find "$root" -type d -exec chmod 755 {} +
find "$root" -type f -exec chmod 644 {} +
chmod 755 "$app/openmeister36"
(
  cd "$root"
  find usr -type f -print0 | sort -z | xargs -0 md5sum > DEBIAN/md5sums
)
cat > "$root/DEBIAN/control" <<EOF
Package: openmeister36
Version: $version
Architecture: $arch
Maintainer: OpenMeister contributors <local@openmeister.invalid>
Section: sound
Priority: optional
Installed-Size: $(du -sk "$root/usr" | cut -f1)
Depends: $deps
Recommends: desktop-file-utils, hicolor-icon-theme, libgl1-mesa-dri
Description: Independent GrandMeister 36 Beta editor
 Edit and organize presets and open memory libraries or SysEx banks.
EOF
# Clamp input timestamps for repeatable builds even after copying the bundle.
export SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-1767225600}
find "$root" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
dpkg-deb --root-owner-group --threads-max=1 -Zxz -z3 --build "$root" "$work/$name"
# Keep the finished file without replacing a previous build.
chmod 644 "$work/$name"
ln -T "$work/$name" "$out/$name"
sha256sum "$out/$name"
