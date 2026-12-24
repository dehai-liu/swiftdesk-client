# SwiftDesk

SwiftDesk is a branded macOS Apple Silicon (arm64) build of
[RustDesk](https://github.com/rustdesk/rustdesk), the open-source remote desktop client.
This repository holds branding, overlay patches, and the GitHub Actions workflow. The
workflow clones RustDesk tag `1.5.5` and produces `SwiftDesk.app`.

Current release: **v0.2.0** (`v0.2.0-build-2`).

## Download

Get `SwiftDesk-arm64.dmg` from the
[latest release](https://github.com/dehai-liu/swiftdesk-client/releases/latest/download/SwiftDesk-arm64.dmg).
It needs macOS 12.3 or later.

The app is ad-hoc signed and not notarized. After dragging it to Applications, remove the
quarantine flag:

```bash
xattr -dr com.apple.quarantine /Applications/SwiftDesk.app
```

macOS will then ask for Screen Recording and Accessibility permission when you let others
control your Mac. Because each build has a new ad-hoc signature, you may need to grant them
again after an update.

## What v0.2 changes

Open the app and it talks to the built-in ID / relay node automatically. No server fields to
fill in.

| Area | Default |
| --- | --- |
| ID / Rendezvous | `118.25.127.91` |
| Relay | `118.25.127.91` |
| Public key | `8vSpupu+f9ZCOVTXvMj8imd2m9rd+YrSdr3QrCJQT5M=` |
| Same LAN | Discover by ID, then TCP direct on port 21118 |
| Cross-network | UDP P2P hole punch first, then the built-in relay |
| Video | Hardware codec (VideoToolbox on macOS, software fallback), 60 fps, balanced quality |

Custom ID / relay settings live under **Settings → Network → Advanced · custom server**.
The cluster layout in `config/cluster.json` and `overlay/src/swiftdesk.rs` already has
primary / backup nodes, region, weight, and a `fetch_url` slot for a later multi-region
rollout. v0.2 activates a single node.

Session toolbar **Quality presets**: Smooth first / HD balanced / True color.

## Build

`.github/workflows/build-macos-swiftdesk.yml` runs on every push to `main` and
`cursor/swiftdesk-macos-build-40cd`, and can be run by hand from the Actions tab:

| Input | Meaning |
| --- | --- |
| `runner` | `self-hosted` (default): M1 Max runner `m1max-macbook-pro`. `macos-26`: GitHub-hosted fallback. |
| `rustdesk_tag` | Upstream tag. The toolchain pins and branding edits are written for `1.5.5`. |
| `rendezvous_server` | Override the built-in ID server (`host` or `host:port`). |
| `rs_pub_key` | That server's public key (`id_ed25519.pub`). |

Push and `workflow_dispatch` are the only triggers. There is no `pull_request` trigger, so untrusted
fork PRs cannot run on the personal Mac.

The default runner is `[self-hosted, macOS, ARM64, m1max]`. It reuses `~/swiftdesk-build`
(Rust/Cargo, Flutter 3.44.9, flutter_rust_bridge, vcpkg and its binary cache, `CARGO_TARGET_DIR`)
instead of downloading toolchains each time. On that machine it also uses mainland China
mirrors (`pub.flutter-io.cn`, `rsproxy.cn`) and caches generated bridge files under
`~/swiftdesk-build/bridge-cache`. `workflow_dispatch` can still pick `macos-26`, which
keeps the default overseas registries.

## Branding and overlays

- `scripts/apply-swiftdesk-branding.sh <rustdesk-dir>` renames the app to SwiftDesk
  (`dev.swiftdesk.client`, `swiftdesk://` links), replaces the icons, adds attribution to
  Settings > About, then runs the v0.2 overlay. It fails if upstream no longer matches what
  it expects.
- `scripts/apply-swiftdesk-v02.py <rustdesk-dir>` copies `overlay/` and `config/cluster.json`
  and applies counted source patches (LAN-first connect, built-in cluster defaults, 60 fps,
  hardware codec, Flutter UI).
- `scripts/generate-swiftdesk-icons.sh <out-dir>` (macOS) builds `AppIcon.icns` and the Xcode
  AppIcon PNG sizes from `assets/swiftdesk-icon.png`.
- After editing an SVG, re-render its PNG with `rsvg-convert` (from librsvg):

```bash
rsvg-convert -w 1024 -h 1024 assets/swiftdesk-icon.svg -o assets/swiftdesk-icon.png
rsvg-convert -w 60 -h 60 assets/tray/swiftdesk-tray.svg -o assets/tray/mac-tray-dark-x2.png
rsvg-convert -w 48 -h 48 assets/tray/swiftdesk-tray.svg -o assets/tray/mac-tray-light-x2.png
```

## License and attribution

SwiftDesk is a modified version of [RustDesk](https://github.com/rustdesk/rustdesk),
Copyright Purslane Tech Pte. Ltd. and RustDesk contributors. Both are licensed under the
[GNU Affero General Public License v3.0](LICENSE). SwiftDesk is not affiliated with or
endorsed by RustDesk.

If you distribute a build, or let others use a modified version over a network, the AGPL
requires you to offer them the corresponding source.
