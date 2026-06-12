#!/bin/bash
# Regenerates Assets/AppIcon.icns from Assets/icon-raw.png (full-bleed 1024px art).
set -euo pipefail
cd "$(dirname "$0")/.."

RAW="Assets/icon-raw.png"
MASKED="Assets/icon-1024.png"
ICONSET="Assets/AppIcon.iconset"

swift Scripts/mask-icon.swift "$RAW" "$MASKED"

rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$MASKED" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$MASKED" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done

iconutil -c icns "$ICONSET" -o "Assets/AppIcon.icns"
rm -rf "$ICONSET"
echo "Built Assets/AppIcon.icns"
