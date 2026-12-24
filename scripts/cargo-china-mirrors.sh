#!/usr/bin/env bash
# Write $CARGO_HOME/config.toml to a mainland China crates.io sparse index.
# Self-hosted only. Usage: tuna (default) or ustc.
write_cargo_china_source() {
  local which="${1:-tuna}"
  local home="${CARGO_HOME:-${SWIFTDESK_BUILD_ROOT:-$HOME/swiftdesk-build}/cargo}"
  local name registry
  case "$which" in
    tuna)
      name="tuna-sparse"
      registry="sparse+https://mirrors.tuna.tsinghua.edu.cn/crates.io-index/"
      ;;
    ustc)
      name="ustc-sparse"
      registry="sparse+https://mirrors.ustc.edu.cn/crates.io-index/"
      ;;
    *)
      echo "::error::unknown cargo china source: $which" >&2
      return 1
      ;;
  esac
  mkdir -p "$home"
  cat >"$home/config.toml" <<EOF
[source.crates-io]
replace-with = '${name}'

[source.${name}]
registry = "${registry}"

[net]
git-fetch-with-cli = true
retry = 8

[http]
multiplexing = false
timeout = 120
check-revoke = false
EOF
  echo "cargo registry: ${name} (${registry})"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  set -euo pipefail
  write_cargo_china_source "${1:-tuna}"
fi
