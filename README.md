# SwiftDesk

SwiftDesk is a branded macOS Apple Silicon (arm64) build of
[RustDesk](https://github.com/rustdesk/rustdesk), the open-source remote desktop client.
This repository holds only the branding and build scripts. The workflow clones RustDesk
tag `1.5.5` and builds `SwiftDesk.app` from it.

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

## Build

`.github/workflows/build-macos-swiftdesk.yml` runs on every push to `main` and can be run by
hand from the Actions tab with these optional inputs:

| Input | Meaning |
| --- | --- |
| `rustdesk_tag` | Upstream tag. The toolchain pins and branding edits are written for `1.5.5`. |
| `rendezvous_server` | Your own ID server (`host` or `host:port`). |
| `rs_pub_key` | That server's public key (`id_ed25519.pub`). |

Without a server, the app uses RustDesk's public servers. Builds started by a push always do.

The workflow runs on `macos-26`, the runner RustDesk itself uses for arm64. GitHub retired
`macos-14` in November 2026.

## Branding

- `scripts/apply-swiftdesk-branding.sh <rustdesk-dir>` renames the app to SwiftDesk
  (`dev.swiftdesk.client`, `swiftdesk://` links), replaces the icons and adds attribution to
  Settings > About. It fails if upstream no longer matches what it expects.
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
