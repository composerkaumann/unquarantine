#!/bin/zsh
set -euo pipefail

root_dir="${0:A:h}"
derived_data_dir="$root_dir/build/XcodeDerivedData"
app_dir="$derived_data_dir/Build/Products/Release/Unquarantine.app"

xcodebuild \
    -project "$root_dir/Unquarantine.xcodeproj" \
    -scheme Unquarantine \
    -configuration Release \
    -derivedDataPath "$derived_data_dir" \
    build

echo "$app_dir"
