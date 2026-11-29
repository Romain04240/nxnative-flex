#!/bin/zsh
set -euo pipefail

root=$(cd -- "${0:A:h}/.." && pwd)
cd -- "$root"
swift build --configuration release
bin=$(swift build --configuration release --show-bin-path)
app="$root/.build/NXNative Flex.app"
contents="$app/Contents"
mkdir -p -- "$contents/MacOS" "$contents/Resources"
iconwork="$root/.build/IconWork"
iconset="$iconwork/Flex.iconset"
mkdir -p -- "$iconset"
trap 'rm -rf -- "$iconwork"' EXIT
swift "$root/Scripts/make-icon.swift" "$iconwork/Flex.png"
for size in 16 32 128 256 512; do
    /usr/bin/sips -z "$size" "$size" "$iconwork/Flex.png" \
        --out "$iconset/icon_${size}x${size}.png" >/dev/null
    retina=$((size * 2))
    /usr/bin/sips -z "$retina" "$retina" "$iconwork/Flex.png" \
        --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
/usr/bin/iconutil -c icns "$iconset" -o "$contents/Resources/Flex.icns"
install -m 755 "$bin/Flex" "$contents/MacOS/NXNative Flex"
install -m 644 "$root/Resources/Info.plist" "$contents/Info.plist"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"
print -r -- "$app"
