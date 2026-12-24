#!/usr/bin/env bash
# Point a GitHub Actions job at the persistent toolchain in ~/swiftdesk-build.
# Writes GITHUB_ENV / GITHUB_PATH. Does not sudo and does not reinstall tools
# that are already present.
set -euo pipefail

envfile="${GITHUB_ENV:?GITHUB_ENV is not set}"
pathfile="${GITHUB_PATH:?GITHUB_PATH is not set}"

if [[ -x /opt/homebrew/bin/brew ]]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
  echo "/opt/homebrew/bin" >>"$pathfile"
  echo "/opt/homebrew/sbin" >>"$pathfile"
fi

ROOT="${SWIFTDESK_BUILD_ROOT:-$HOME/swiftdesk-build}"
DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

need() {
  local path="$1" label="$2"
  if [[ ! -e "$path" ]]; then
    echo "::error::Missing $label at $path" >&2
    echo "Expected a persistent SwiftDesk toolchain under $ROOT." >&2
    exit 1
  fi
}

need "$ROOT/rustup" "RUSTUP_HOME"
need "$ROOT/cargo" "CARGO_HOME"
need "$ROOT/flutter/bin/flutter" "Flutter 3.44.9"
need "$ROOT/cargo-tools/bin/flutter_rust_bridge_codegen" "flutter_rust_bridge_codegen"
need "$ROOT/vcpkg" "vcpkg"
need "$DEVELOPER_DIR" "Xcode"

mkdir -p "$ROOT/target" "$ROOT/pub-cache" "$ROOT/vcpkg-bincache" "$ROOT/bin" "$ROOT/bridge-cache"

# rustdesk build.py hardcodes target/release/{liblibrustdesk.dylib,service}.
# Keep cargo's incremental dir on the persistent disk and expose it as ./target.
if [[ -n "${GITHUB_WORKSPACE:-}" ]]; then
  if [[ -e "$GITHUB_WORKSPACE/target" && ! -L "$GITHUB_WORKSPACE/target" ]]; then
    rm -rf "$GITHUB_WORKSPACE/target"
  fi
  ln -sfn "$ROOT/target" "$GITHUB_WORKSPACE/target"
fi

if [[ ! -x "$ROOT/vcpkg/vcpkg" ]]; then
  echo "::error::vcpkg binary missing at $ROOT/vcpkg/vcpkg" >&2
  exit 1
fi

# Mainland China mirrors. Only this script runs on the self-hosted Mac;
# the macos-26 fallback never sources it, so hosted builds keep upstream registries.
{
  echo "DEVELOPER_DIR=$DEVELOPER_DIR"
  echo "RUSTUP_HOME=$ROOT/rustup"
  echo "CARGO_HOME=$ROOT/cargo"
  echo "CARGO_TARGET_DIR=$ROOT/target"
  echo "CARGO_INCREMENTAL=1"
  echo "VCPKG_ROOT=$ROOT/vcpkg"
  echo "VCPKG_DEFAULT_BINARY_CACHE=$ROOT/vcpkg-bincache"
  echo "VCPKG_BINARY_SOURCES=clear;files,$ROOT/vcpkg-bincache,readwrite"
  echo "PUB_CACHE=$ROOT/pub-cache"
  echo "SWIFTDESK_BUILD_ROOT=$ROOT"
  echo "PUB_HOSTED_URL=https://pub.flutter-io.cn"
  echo "FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn"
  echo "RUSTUP_DIST_SERVER=https://mirrors.tuna.tsinghua.edu.cn/rustup"
  echo "RUSTUP_UPDATE_ROOT=https://mirrors.tuna.tsinghua.edu.cn/rustup/rustup"
  # HTTP/2 multiplexing against China mirrors often 504s (cargo reports 127.0.0.1).
  echo "CARGO_HTTP_MULTIPLEXING=false"
  echo "CARGO_NET_RETRY=8"
  echo "CARGO_HTTP_TIMEOUT=120"
} >>"$envfile"

export PUB_HOSTED_URL="https://pub.flutter-io.cn"
export FLUTTER_STORAGE_BASE_URL="https://storage.flutter-io.cn"
export RUSTUP_DIST_SERVER="https://mirrors.tuna.tsinghua.edu.cn/rustup"
export RUSTUP_UPDATE_ROOT="https://mirrors.tuna.tsinghua.edu.cn/rustup/rustup"
export CARGO_HOME="$ROOT/cargo"
export CARGO_TARGET_DIR="$ROOT/target"
export CARGO_HTTP_MULTIPLEXING=false
export CARGO_NET_RETRY=8
export CARGO_HTTP_TIMEOUT=120

# Dedicated CARGO_HOME for this toolchain, not ~/.cargo. Safe to pin the registry.
# Default: Tsinghua TUNA sparse index. generate-or-restore-bridge.sh falls back to USTC.
mkdir -p "$ROOT/cargo"
# shellcheck source=cargo-china-mirrors.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/cargo-china-mirrors.sh"
write_cargo_china_source tuna

echo "$ROOT/flutter/bin" >>"$pathfile"
echo "$ROOT/cargo-tools/bin" >>"$pathfile"
echo "$ROOT/cargo/bin" >>"$pathfile"
echo "$ROOT/bin" >>"$pathfile"

export RUSTUP_HOME="$ROOT/rustup"
export CARGO_HOME="$ROOT/cargo"
export PATH="$ROOT/flutter/bin:$ROOT/cargo-tools/bin:$ROOT/cargo/bin:$ROOT/bin:$PATH"
export DEVELOPER_DIR

# cidre (macOS screen capture) needs rustc 1.81. Keep it in the persistent
# rustup home so the download happens at most once. Skip rustup network if
# the toolchain and Darwin target are already installed.
if ! rustup toolchain list | grep -qE '^1\.81(\.|-|$| )'; then
  echo "Installing rustc 1.81 into $ROOT/rustup (required for cidre; 1.75 stays for codegen)"
  rustup toolchain install 1.81 --profile minimal --component rustfmt
fi
if ! rustup target list --installed --toolchain 1.81 | grep -qx 'aarch64-apple-darwin'; then
  rustup target add aarch64-apple-darwin --toolchain 1.81
fi
echo "RUSTUP_TOOLCHAIN=1.81" >>"$envfile"
export RUSTUP_TOOLCHAIN=1.81

if command -v cargo-expand >/dev/null; then
  true
elif [[ -x "$ROOT/cargo-tools/bin/cargo-expand" ]]; then
  true
else
  echo "::warning::cargo-expand not on PATH; flutter_rust_bridge_codegen may fail"
fi

# Homebrew llvm is optional; Xcode's libclang is enough for bindgen.
if command -v brew >/dev/null && brew --prefix llvm >/dev/null 2>&1; then
  llvm_prefix="$(brew --prefix llvm)"
  if [[ -d "$llvm_prefix/lib" ]]; then
    echo "LIBCLANG_PATH=$llvm_prefix/lib" >>"$envfile"
  fi
  if [[ -d "$llvm_prefix/bin" ]]; then
    echo "$llvm_prefix/bin" >>"$pathfile"
  fi
fi

xcode_libclang="$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain/usr/lib"
if [[ -z "${LIBCLANG_PATH:-}" && -d "$xcode_libclang" ]]; then
  echo "LIBCLANG_PATH=$xcode_libclang" >>"$envfile"
fi

ensure_gnused() {
  local gnubin=""
  if command -v brew >/dev/null; then
    gnubin="$(brew --prefix gnu-sed 2>/dev/null)/libexec/gnubin"
  fi
  if [[ -n "$gnubin" && -x "$gnubin/sed" ]]; then
    echo "$gnubin" >>"$pathfile"
    return
  fi
  if command -v brew >/dev/null; then
    brew install gnu-sed
    echo "$(brew --prefix gnu-sed)/libexec/gnubin" >>"$pathfile"
    return
  fi
  if command -v gsed >/dev/null; then
    ln -sfn "$(command -v gsed)" "$ROOT/bin/sed"
    return
  fi
  echo "::error::gnu-sed is required to patch RustDesk sources" >&2
  exit 1
}
ensure_gnused

if ! command -v create-dmg >/dev/null; then
  command -v brew >/dev/null || { echo "::error::create-dmg missing and Homebrew is not available" >&2; exit 1; }
  brew install create-dmg
fi

if ! command -v pkg-config >/dev/null; then
  command -v brew >/dev/null || { echo "::error::pkg-config missing and Homebrew is not available" >&2; exit 1; }
  brew install pkg-config
fi

nasm_ok() {
  command -v nasm >/dev/null || return 1
  local ver
  ver="$(nasm -v 2>/dev/null | awk '{print $3}')"
  [[ "$ver" == 2.* ]]
}

if ! nasm_ok; then
  if [[ -x "$ROOT/bin/nasm" ]]; then
    true
  else
    echo "Installing NASM 2.16.03 into $ROOT/bin (Homebrew ships 3.x, which the codecs reject)"
    tmp="$(mktemp -d)"
    curl -fsSL "https://www.nasm.us/pub/nasm/releasebuilds/2.16.03/macosx/nasm-2.16.03-macosx.zip" -o "$tmp/nasm.zip"
    echo "0d29bcd8a5fc617333f4549c7c1f93d1866a4a0915c40359e0a8585bb1a5aa75  $tmp/nasm.zip" | shasum -a 256 -c -
    unzip -q "$tmp/nasm.zip" -d "$tmp"
    cp "$tmp/nasm-2.16.03/nasm" "$ROOT/bin/nasm"
    chmod +x "$ROOT/bin/nasm"
    rm -rf "$tmp"
  fi
fi

echo "=== SwiftDesk self-hosted toolchain ==="
echo "ROOT=$ROOT"
echo "rustc $(rustc --version)"
echo "cargo $(cargo --version)"
echo "flutter $(flutter --version 2>/dev/null | head -n 1)"
echo "flutter_rust_bridge_codegen $(command -v flutter_rust_bridge_codegen)"
echo "vcpkg $ROOT/vcpkg/vcpkg"
echo "nasm $(command -v nasm) $($(command -v nasm) -v 2>/dev/null | head -n 1)"
echo "xcodebuild $(xcodebuild -version 2>/dev/null | head -n 1)"
echo "CARGO_TARGET_DIR=$ROOT/target"
echo "VCPKG_DEFAULT_BINARY_CACHE=$ROOT/vcpkg-bincache"
echo "PUB_HOSTED_URL=$PUB_HOSTED_URL"
echo "RUSTUP_DIST_SERVER=$RUSTUP_DIST_SERVER"
echo "cargo config: $ROOT/cargo/config.toml"
