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

# cargo metadata inside codegen downloads crates. China mirrors can 504; retry.
with_retry() {
  local attempt=1
  local max=5
  local delay=8
  while true; do
    if "$@"; then
      return 0
    fi
    if (( attempt >= max )); then
      echo "::error::$* failed after ${max} attempts" >&2
      return 1
    fi
    echo "$* failed (attempt ${attempt}/${max}); retrying in ${delay}s"
    sleep "$delay"
    attempt=$((attempt + 1))
    delay=$((delay * 2))
  done
}

if [[ "$KIND" != "self-hosted" ]]; then
  echo "Hosted runner: generating flutter_rust_bridge sources without a local cache"
  with_retry generate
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
# Warm the crate cache first so codegen's cargo metadata is less likely to 504.
# TUNA first; USTC if that index or crate download fails.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=cargo-china-mirrors.sh
source "$SCRIPT_DIR/cargo-china-mirrors.sh"
fetch_crates() {
  if cargo fetch --locked; then
    return 0
  fi
  echo "TUNA cargo fetch failed; falling back to USTC sparse index"
  write_cargo_china_source ustc
  cargo fetch --locked || cargo fetch
}
with_retry fetch_crates
with_retry generate
mkdir -p "$cache"
for f in "${BRIDGE_FILES[@]}"; do
  if [[ -f "$f" ]]; then
    mkdir -p "$cache/$(dirname "$f")"
    cp "$f" "$cache/$f"
  fi
done
echo "Bridge cache stored at $cache"
