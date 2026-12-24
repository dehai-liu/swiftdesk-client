#!/usr/bin/env bash
# Rebrands a rustdesk/rustdesk source tree (written against tag 1.5.5) as SwiftDesk for macOS.
#
# Usage: scripts/apply-swiftdesk-branding.sh <rustdesk-source-dir>
#
# Optional environment:
#   RENDEZVOUS_SERVER     host or host:port of your own ID server
#                         (default: SwiftDesk built-in node 118.25.127.91)
#   RS_PUB_KEY            that server's public key, the contents of id_ed25519.pub
#   SWIFTDESK_SOURCE_URL  where the source of this build is published
#
# Every edit states how many matches it expects and fails otherwise, so an upstream
# change stops the build instead of producing a half-branded app. Run it once on a
# clean checkout. The Rust crate and dylib names stay "rustdesk": Xcode and
# build.py link against liblibrustdesk.dylib.
set -euo pipefail

if [[ $# -ne 1 || ! -d "$1" ]]; then
  echo "usage: $0 <rustdesk-source-dir>" >&2
  exit 2
fi

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source_url="${SWIFTDESK_SOURCE_URL:-https://github.com/dehai-liu/swiftdesk-client}"
rendezvous_server="${RENDEZVOUS_SERVER:-118.25.127.91}"
rs_pub_key="${RS_PUB_KEY:-8vSpupu+f9ZCOVTXvMj8imd2m9rd+YrSdr3QrCJQT5M=}"

die() {
  echo "apply-swiftdesk-branding: $*" >&2
  exit 1
}

# These values are written into Rust and Dart string literals.
if [[ -n "$rendezvous_server" && ! "$rendezvous_server" =~ ^[A-Za-z0-9._-]+(:[0-9]{1,5})?$ ]]; then
  die "RENDEZVOUS_SERVER must be host or host:port, got '$rendezvous_server'"
fi
if [[ -n "$rs_pub_key" && ! "$rs_pub_key" =~ ^[A-Za-z0-9+/]{43}=$ ]]; then
  die "RS_PUB_KEY must be a 44-character base64 ed25519 public key"
fi
if [[ ! "$source_url" =~ ^https://[A-Za-z0-9._/-]+$ ]]; then
  die "SWIFTDESK_SOURCE_URL must be a plain https URL, got '$source_url'"
fi

cd "$1"
[[ -f build.py && -d flutter/macos ]] || die "$1 is not a rustdesk source tree"
[[ -f libs/hbb_common/src/config.rs ]] || die "libs/hbb_common is empty: clone with submodules"

# replace <file> <old> <new> <expected-count>
replace() {
  python3 - "$@" <<'PY'
import sys

path, old, new, expected = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
with open(path, encoding="utf-8", newline="") as handle:
    data = handle.read()
found = data.count(old)
if found != expected:
    sys.exit(
        f"apply-swiftdesk-branding: {path}: expected {expected} match(es) of {old!r}, found {found}"
    )
with open(path, "w", encoding="utf-8", newline="") as handle:
    handle.write(data.replace(old, new))
PY
}

icon_dir="$(mktemp -d)"
trap 'rm -rf "$icon_dir"' EXIT
"$repo_dir/scripts/generate-swiftdesk-icons.sh" "$icon_dir"

# Xcode project
xcconfig=flutter/macos/Runner/Configs/AppInfo.xcconfig
replace "$xcconfig" 'PRODUCT_NAME = RustDesk' 'PRODUCT_NAME = SwiftDesk' 1
replace "$xcconfig" 'PRODUCT_BUNDLE_IDENTIFIER = com.carriez.flutterHbb' \
  'PRODUCT_BUNDLE_IDENTIFIER = dev.swiftdesk.client' 1
# No URLs here: xcconfig treats "//" as the start of a comment.
replace "$xcconfig" 'Purslane Tech Pte. Ltd. All rights reserved.' \
  'Purslane Tech Pte. Ltd. SwiftDesk is a modified version of RustDesk, licensed under AGPL-3.0.' 1

pbxproj=flutter/macos/Runner.xcodeproj/project.pbxproj
replace "$pbxproj" 'RustDesk.app' 'SwiftDesk.app' 4
replace "$pbxproj" 'PRODUCT_BUNDLE_IDENTIFIER = com.carriez.rustdesk;' \
  'PRODUCT_BUNDLE_IDENTIFIER = dev.swiftdesk.client;' 3

replace flutter/macos/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme \
  'BuildableName = "RustDesk.app"' 'BuildableName = "SwiftDesk.app"' 4
replace flutter/macos/Runner/Base.lproj/MainMenu.xib \
  'customModule="RustDesk"' 'customModule="SwiftDesk"' 2

plist=flutter/macos/Runner/Info.plist
replace "$plist" '<string>com.carriez.rustdesk</string>' '<string>dev.swiftdesk.client</string>' 1
replace "$plist" '<string>rustdesk</string>' '<string>swiftdesk</string>' 1
replace "$plist" '<key>CFBundleName</key>' \
  $'<key>CFBundleDisplayName</key>\n\t<string>SwiftDesk</string>\n\t<key>CFBundleName</key>' 1

# build.py copies the service binary into the bundle by name
replace build.py 'RustDesk.app' 'SwiftDesk.app' 13

replace Cargo.toml $'name = "RustDesk"\nidentifier = "com.carriez.rustdesk"' \
  $'name = "SwiftDesk"\nidentifier = "dev.swiftdesk.client"' 1

# Runtime identity: config and log directories, URL scheme, IPC paths, in-app strings
config_rs=libs/hbb_common/src/config.rs
replace "$config_rs" 'RwLock::new("com.carriez".to_owned())' 'RwLock::new("dev.swiftdesk".to_owned())' 1
replace "$config_rs" 'RwLock::new("RustDesk".to_owned())' 'RwLock::new("SwiftDesk".to_owned())' 1
replace src/auth_2fa.rs 'const ISSUER: &str = "RustDesk";' 'const ISSUER: &str = "SwiftDesk";' 1

# launchd labels must agree with the ORG and APP_NAME set above, or the
# installed service is never detected. At runtime the app rewrites "RustDesk"
# in these templates to APP_NAME.
macos_rs=src/platform/macos.rs
replace "$macos_rs" '/Library/LaunchDaemons/com.carriez.{}_service.plist' \
  '/Library/LaunchDaemons/dev.swiftdesk.{}_service.plist' 2
replace "$macos_rs" '/Library/LaunchAgents/com.carriez.{}_server.plist' \
  '/Library/LaunchAgents/dev.swiftdesk.{}_server.plist' 2
replace "$macos_rs" 'format!("com.carriez.{}_service", app_name)' \
  'format!("dev.swiftdesk.{}_service", app_name)' 1
replace "$macos_rs" 'format!("com.carriez.{}_server", app_name)' \
  'format!("dev.swiftdesk.{}_server", app_name)' 1

scripts_dir=src/platform/privileges_scripts
replace "$scripts_dir/daemon.plist" 'com.carriez.rustdesk' 'dev.swiftdesk.client' 1
replace "$scripts_dir/daemon.plist" 'com.carriez.RustDesk' 'dev.swiftdesk.RustDesk' 1
replace "$scripts_dir/agent.plist" 'com.carriez.rustdesk' 'dev.swiftdesk.client' 1
replace "$scripts_dir/agent.plist" 'com.carriez.RustDesk' 'dev.swiftdesk.RustDesk' 1
replace "$scripts_dir/install.scpt" 'com.carriez.RustDesk' 'dev.swiftdesk.RustDesk' 11
replace "$scripts_dir/uninstall.scpt" 'com.carriez.RustDesk' 'dev.swiftdesk.RustDesk' 3
replace "$scripts_dir/update.scpt" 'com.carriez.RustDesk' 'dev.swiftdesk.RustDesk' 3

# Visible attribution in Settings > About. Not passed through translate(), which
# would rewrite "RustDesk" to the app name.
replace flutter/lib/desktop/pages/desktop_setting_page.dart \
  "'Copyright © \${DateTime.now().toString().substring(0, 4)} Purslane Tech Pte. Ltd.\\n\$license'," \
  "'SwiftDesk is a modified version of RustDesk (github.com/rustdesk/rustdesk), licensed under AGPL-3.0.\\nSource: ${source_url#https://}\\nCopyright © \${DateTime.now().toString().substring(0, 4)} Purslane Tech Pte. Ltd.\\n\$license'," \
  1

if [[ -n "$rendezvous_server" ]]; then
  replace "$config_rs" 'pub const RENDEZVOUS_SERVERS: &[&str] = &["rs-ny.rustdesk.com"];' \
    "pub const RENDEZVOUS_SERVERS: &[&str] = &[\"$rendezvous_server\"];" 1
  [[ -n "$rs_pub_key" ]] ||
    echo "warning: RENDEZVOUS_SERVER set without RS_PUB_KEY; the built-in key will not match your server" >&2
fi
if [[ -n "$rs_pub_key" ]]; then
  replace "$config_rs" 'pub const RS_PUB_KEY: &str = "OeVuKk5nlHiXp+APNn0Y3pC1Iwpwn44JGqrQCsWqmBw=";' \
    "pub const RS_PUB_KEY: &str = \"$rs_pub_key\";" 1
fi

# Icons: app bundle, in-app logo, and menu bar (tray.rs embeds the "dark" file)
for target in flutter/macos/Runner/AppIcon.icns flutter/assets/icon.svg \
  res/mac-tray-dark-x2.png res/mac-tray-light-x2.png; do
  [[ -f "$target" ]] || die "expected upstream asset $target is missing"
done
cp "$icon_dir/AppIcon.icns" flutter/macos/Runner/AppIcon.icns
cp "$repo_dir/assets/swiftdesk-icon.svg" flutter/assets/icon.svg
cp "$repo_dir/assets/tray/mac-tray-dark-x2.png" res/mac-tray-dark-x2.png
cp "$repo_dir/assets/tray/mac-tray-light-x2.png" res/mac-tray-light-x2.png

python3 "$repo_dir/scripts/apply-swiftdesk-v02.py" "$PWD"

echo "SwiftDesk branding applied to $PWD"
