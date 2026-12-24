#!/usr/bin/env bash
# Builds AppIcon.icns and an Xcode AppIcon.appiconset from assets/swiftdesk-icon.png.
# macOS only: uses the system tools sips and iconutil.
#
# Usage: scripts/generate-swiftdesk-icons.sh <output-dir>
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: $0 <output-dir>" >&2
  exit 2
fi

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
master="$repo_dir/assets/swiftdesk-icon.png"
out_dir="$1"
iconset="$out_dir/AppIcon.iconset"
appiconset="$out_dir/AppIcon.appiconset"

for tool in sips iconutil; do
  command -v "$tool" >/dev/null || { echo "$0: '$tool' not found (run on macOS)" >&2; exit 1; }
done
[[ -f "$master" ]] || { echo "$0: missing $master" >&2; exit 1; }

mkdir -p "$iconset" "$appiconset"

resize() {
  sips -s format png -z "$1" "$1" "$master" --out "$2" >/dev/null
}

for size in 16 32 128 256 512; do
  resize "$size" "$iconset/icon_${size}x${size}.png"
  resize "$((size * 2))" "$iconset/icon_${size}x${size}@2x.png"
done
iconutil --convert icns --output "$out_dir/AppIcon.icns" "$iconset"

for size in 16 32 64 128 256 512 1024; do
  resize "$size" "$appiconset/app_icon_${size}.png"
done

cat >"$appiconset/Contents.json" <<'JSON'
{
  "images": [
    { "idiom": "mac", "size": "16x16", "scale": "1x", "filename": "app_icon_16.png" },
    { "idiom": "mac", "size": "16x16", "scale": "2x", "filename": "app_icon_32.png" },
    { "idiom": "mac", "size": "32x32", "scale": "1x", "filename": "app_icon_32.png" },
    { "idiom": "mac", "size": "32x32", "scale": "2x", "filename": "app_icon_64.png" },
    { "idiom": "mac", "size": "128x128", "scale": "1x", "filename": "app_icon_128.png" },
    { "idiom": "mac", "size": "128x128", "scale": "2x", "filename": "app_icon_256.png" },
    { "idiom": "mac", "size": "256x256", "scale": "1x", "filename": "app_icon_256.png" },
    { "idiom": "mac", "size": "256x256", "scale": "2x", "filename": "app_icon_512.png" },
    { "idiom": "mac", "size": "512x512", "scale": "1x", "filename": "app_icon_512.png" },
    { "idiom": "mac", "size": "512x512", "scale": "2x", "filename": "app_icon_1024.png" }
  ],
  "info": { "author": "xcode", "version": 1 }
}
JSON

echo "Wrote $out_dir/AppIcon.icns and $appiconset"
