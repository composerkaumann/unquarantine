#!/bin/zsh
set -euo pipefail

root_dir="${0:A:h}"
build_dir="$root_dir/build"
app_dir="$build_dir/Unquarantine.app"
contents_dir="$app_dir/Contents"
iconset_dir="$build_dir/AppIcon.iconset"

mkdir -p "$contents_dir/MacOS" "$contents_dir/Resources" "$iconset_dir"

xcrun swiftc \
    -swift-version 5 \
    -parse-as-library \
    -O \
    -module-cache-path "$build_dir/ModuleCache" \
    -target arm64-apple-macosx26.0 \
    -framework AppKit \
    -framework UniformTypeIdentifiers \
    -framework UserNotifications \
    "$root_dir/Sources/main.swift" \
    -o "$contents_dir/MacOS/Unquarantine"

cp "$root_dir/Info.plist" "$contents_dir/Info.plist"

for size in 16 32 128 256 512; do
    x2=$((size * 2))
    /usr/bin/sips -s format png -z "$size" "$size" "$root_dir/Assets/AppIcon.png" --out "$iconset_dir/icon_${size}x${size}.png" >/dev/null
    /usr/bin/sips -s format png -z "$x2" "$x2" "$root_dir/Assets/AppIcon.png" --out "$iconset_dir/icon_${size}x${size}@2x.png" >/dev/null
done

/usr/bin/iconutil -c icns "$iconset_dir" -o "$contents_dir/Resources/AppIcon.icns"
/usr/bin/codesign --force --deep --sign - "$app_dir"

echo "$app_dir"
