#!/usr/bin/env bash
# Generate flutter_rust_bridge sources, or restore them from a content-addressed
# cache on the self-hosted Mac. UI-only Dart/Flutter edits do not change the
# hash, so later incremental builds skip cargo-expand.
set -euo pipefail

KIND="${RUNNER_KIND:-self-hosted}"
ROOT="${SWIFTDESK_BUILD_ROOT:-$HOME/swiftdesk-build}"
FRB_VER="${FLUTTER_RUST_BRIDGE_VERSION:-1.80.1}"

BRIDGE_FILES=(
  src/bridge_generated.rs
  src/bridge_generated.io.rs
  flutter/lib/generated_bridge.dart
  flutter/lib/generated_bridge.freezed.dart
  flutter/macos/Runner/bridge_generated.h
  flutter/ios/Runner/bridge_generated.h
)

# FFI surface rustdesk 1.5.5 feeds to flutter_rust_bridge. Do not hash the
# rest of src/ — overlay UI patches must not bust this cache.
INTERFACE_FILES=(
  src/flutter_ffi.rs
  src/flutter.rs
  src/ui_interface.rs
)

generate() {
  flutter_rust_bridge_codegen --rust-input ./src/flutter_ffi.rs \
    --dart-output ./flutter/lib/generated_bridge.dart \
    --c-output ./flutter/macos/Runner/bridge_generated.h
  mkdir -p flutter/ios/Runner
  cp ./flutter/macos/Runner/bridge_generated.h ./flutter/ios/Runner/bridge_generated.h
}

if [[ "$KIND" != "self-hosted" ]]; then
  echo "Hosted runner: generating flutter_rust_bridge sources without a local cache"
  generate
  exit 0
fi

key="$(
  {
    echo "frb=$FRB_VER"
    echo "tag=${RUSTDESK_TAG:-}"
    for f in "${INTERFACE_FILES[@]}"; do
      printf '%s ' "$f"
      if [[ -f "$f" ]]; then
        shasum -a 256 "$f"
      else
        echo "MISSING"
      fi
    done
  } | shasum -a 256 | awk '{print $1}'
)"
cache="$ROOT/bridge-cache/$key"
echo "Bridge cache key $key"
echo "Bridge cache dir $cache"

required=(
  src/bridge_generated.rs
  src/bridge_generated.io.rs
  flutter/lib/generated_bridge.dart
  flutter/macos/Runner/bridge_generated.h
)

hit=1
for f in "${required[@]}"; do
  if [[ ! -f "$cache/$f" ]]; then
    hit=0
    break
  fi
done

if [[ "$hit" == 1 ]]; then
  echo "Bridge cache hit; skipping flutter_rust_bridge_codegen"
  for f in "${BRIDGE_FILES[@]}"; do
    if [[ -f "$cache/$f" ]]; then
      mkdir -p "$(dirname "$f")"
      cp "$cache/$f" "$f"
    fi
  done
  exit 0
fi

echo "Bridge cache miss; running flutter_rust_bridge_codegen"
generate
mkdir -p "$cache"
for f in "${BRIDGE_FILES[@]}"; do
  if [[ -f "$f" ]]; then
    mkdir -p "$cache/$(dirname "$f")"
    cp "$f" "$cache/$f"
  fi
done
echo "Bridge cache stored at $cache"
