#!/usr/bin/env python3
"""Apply SwiftDesk v0.2 patches to a rustdesk 1.5.5 source tree.

Copies overlay files, then performs counted string replacements so an upstream
change fails the build instead of producing a half-patched client.
"""
from __future__ import annotations

import shutil
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent


def die(msg: str) -> None:
    print(f"apply-swiftdesk-v02: {msg}", file=sys.stderr)
    sys.exit(1)


def replace(path: Path, old: str, new: str, expected: int) -> None:
    data = path.read_text(encoding="utf-8")
    found = data.count(old)
    if found != expected:
        die(f"{path}: expected {expected} match(es) of {old!r}, found {found}")
    path.write_text(data.replace(old, new), encoding="utf-8")


def insert_after(path: Path, anchor: str, addition: str, expected: int = 1) -> None:
    replace(path, anchor, anchor + addition, expected)


def copy_overlay(src_tree: Path) -> None:
    mapping = {
        REPO / "overlay/src/swiftdesk.rs": src_tree / "src/swiftdesk.rs",
        REPO / "overlay/flutter/lib/swiftdesk_ui.dart": src_tree
        / "flutter/lib/swiftdesk_ui.dart",
        REPO / "config/cluster.json": src_tree / "flutter/assets/swiftdesk-cluster.json",
    }
    for src, dst in mapping.items():
        if not src.is_file():
            die(f"missing overlay file {src}")
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)


def patch_rust(src_tree: Path) -> None:
    lib_rs = src_tree / "src/lib.rs"
    insert_after(lib_rs, "mod custom_server;\n", "mod swiftdesk;\n")

    common_rs = src_tree / "src/common.rs"
    insert_after(
        common_rs,
        "pub fn load_custom_client() {\n",
        "    crate::swiftdesk::apply_builtin_defaults();\n",
    )
    replace(
        common_rs,
        """pub fn using_public_server() -> bool {
    crate::get_custom_rendezvous_server(get_option("custom-rendezvous-server")).is_empty()
}""",
        """pub fn using_public_server() -> bool {
    let custom = crate::get_custom_rendezvous_server(get_option("custom-rendezvous-server"));
    let server = if custom.is_empty() {
        config::RENDEZVOUS_SERVERS.first().copied().unwrap_or_default().to_string()
    } else {
        custom
    };
    server.contains("rustdesk.com")
}""",
        1,
    )

    config_rs = src_tree / "libs/hbb_common/src/config.rs"
    replace(
        config_rs,
        "keys::OPTION_CUSTOM_FPS => self.get_num_string(key, 30.0, 5.0, 120.0),",
        "keys::OPTION_CUSTOM_FPS => self.get_num_string(key, 60.0, 5.0, 120.0),",
        1,
    )

    qos = src_tree / "src/server/video_qos.rs"
    replace(qos, "pub const FPS: u32 = 30;", "pub const FPS: u32 = 60;", 1)
    replace(qos, "pub const INIT_FPS: u32 = 15;", "pub const INIT_FPS: u32 = 30;", 1)

    session = src_tree / "src/ui_session_interface.rs"
    replace(
        session,
        """            if custom_fps.unwrap_or(30) != 30 {
                // non custom quality use 30 fps
                let msg = self.lc.write().unwrap().set_custom_fps(30, false);""",
        """            if custom_fps.unwrap_or(60) != 60 {
                // non custom quality use 60 fps on SwiftDesk
                let msg = self.lc.write().unwrap().set_custom_fps(60, false);""",
        1,
    )

    client = src_tree / "src/client.rs"
    insert_after(
        client,
        """        if hbb_common::is_domain_port_str(peer) {
            return Ok((
                (
                    connect_tcp_local(peer, None, CONNECT_TIMEOUT).await?,
                    true,
                    None,
                    None,
                    "TCP",
                ),
                (0, "".to_owned()),
                false,
            ));
        }
""",
        """
        if let Some(addr) = crate::swiftdesk::lan_direct_addr(peer) {
            log::info!("Trying LAN direct connect for {peer} at {addr}");
            match connect_tcp_local(addr, None, crate::swiftdesk::lan_direct_timeout_ms()).await {
                Ok(stream) => {
                    log::info!("LAN direct connect succeeded for {peer}");
                    return Ok((
                        (stream, true, None, None, "TCP"),
                        (0, "".to_owned()),
                        false,
                    ));
                }
                Err(err) => {
                    log::info!("LAN direct connect failed for {peer}: {err}; using rendezvous");
                }
            }
        }
""",
    )
    replace(
        client,
        "let mut custom_fps = custom_fps.parse().unwrap_or(30);\n                if !allow_more && custom_fps > 30 {\n                    custom_fps = 30;",
        "let mut custom_fps = custom_fps.parse().unwrap_or(60);\n                if !allow_more && custom_fps > 60 {\n                    custom_fps = 60;",
        1,
    )

    mediator = src_tree / "src/rendezvous_mediator.rs"
    replace(
        mediator,
        "        let start_lan_listening = crate::platform::is_installed();",
        "        let start_lan_listening = true;",
        1,
    )


def patch_flutter(src_tree: Path) -> None:
    consts = src_tree / "flutter/lib/consts.dart"
    replace(consts, "const double kDefaultFps = 30;", "const double kDefaultFps = 60;", 1)

    common = src_tree / "flutter/lib/common.dart"
    replace(common, "static const Color grayBg = Color(0xFFEFEFF2);", "static const Color grayBg = Color(0xFFF5F5F7);", 1)
    replace(common, "static const Color accent = Color(0xFF0071FF);", "static const Color accent = Color(0xFF007AFF);", 1)
    replace(common, "static const Color accent50 = Color(0x770071FF);", "static const Color accent50 = Color(0x77007AFF);", 1)
    replace(common, "static const Color accent80 = Color(0xAA0071FF);", "static const Color accent80 = Color(0xAA007AFF);", 1)
    replace(common, "static const Color idColor = Color(0xFF00B6F0);", "static const Color idColor = Color(0xFF007AFF);", 1)
    replace(common, "static const Color button = Color(0xFF2C8CFF);", "static const Color button = Color(0xFF007AFF);", 1)
    replace(
        common,
        "    scaffoldBackgroundColor: Colors.white,",
        "    scaffoldBackgroundColor: Color(0xFFF5F5F7),",
        1,
    )
    replace(
        common,
        "        borderRadius: BorderRadius.circular(18.0),\n        side: BorderSide(\n          width: 1,\n          color: grayBg,",
        "        borderRadius: BorderRadius.circular(12.0),\n        side: BorderSide(\n          width: 1,\n          color: Color(0xFFE5E5EA),",
        1,
    )
    replace(
        common,
        "    scaffoldBackgroundColor: Color(0xFF18191E),",
        "    scaffoldBackgroundColor: Color(0xFF1C1C1E),",
        1,
    )
    replace(
        common,
        "    dialogBackgroundColor: Color(0xFF18191E),",
        "    dialogBackgroundColor: Color(0xFF1C1C1E),",
        1,
    )
    replace(
        common,
        "    border: Color(0xFFCCCCCC),",
        "    border: Color(0xFFE5E5EA),",
        1,
    )
    replace(
        common,
        "    highlight: Color(0xFFE5E5E5),",
        "    highlight: Color(0xFFEEEEF2),",
        1,
    )

    pubspec = src_tree / "flutter/pubspec.yaml"
    replace(pubspec, "version: 1.5.5+73", "version: 0.2.0+2", 1)

    home = src_tree / "flutter/lib/desktop/pages/desktop_home_page.dart"
    insert_after(
        home,
        "import '../widgets/button.dart';\n",
        "import 'package:flutter_hbb/swiftdesk_ui.dart';\n",
    )
    replace(
        home,
        "        width: isIncomingOnly ? 280.0 : 200.0,\n        color: Theme.of(context).colorScheme.background,",
        "        width: isIncomingOnly ? 320.0 : 300.0,\n        color: Theme.of(context).scaffoldBackgroundColor,",
        1,
    )
    replace(
        home,
        """      if (bind.isCustomClient())
        Align(
          alignment: Alignment.center,
          child: loadPowered(context),
        ),
      Align(
        alignment: Alignment.center,
        child: loadLogo(),
      ),""",
        """      Align(
        alignment: Alignment.center,
        child: loadLogo(),
      ),""",
        1,
    )
    replace(
        home,
        """                        Text(
                          translate("ID"),
                          style: TextStyle(
                              fontSize: 14,
                              color: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.color
                                  ?.withOpacity(0.5)),
                        ).marginOnly(top: 5),
                        buildPopupMenu(context)""",
        """                        Text(
                          translate("Your Device"),
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.2,
                              color: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.color
                                  ?.withOpacity(0.55)),
                        ).marginOnly(top: 5),
                        Row(children: [
                          IconButton(
                            tooltip: translate("Copy"),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                            icon: Icon(Icons.copy_rounded, size: 16,
                                color: Theme.of(context).textTheme.titleLarge?.color?.withOpacity(0.55)),
                            onPressed: () => copySwiftDeskId(model.serverId.text),
                          ),
                          buildPopupMenu(context),
                        ])""",
        1,
    )
    replace(
        home,
        """                        style: TextStyle(
                          fontSize: 22,
                        ),""",
        """                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                          height: 1.1,
                        ),""",
        1,
    )
    replace(
        home,
        """                  Container(
                    height: 25,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,""",
        """                  Container(
                    height: 32,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,""",
        1,
    )
    replace(
        home,
        """                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                          height: 1.1,
                        ),
                      ).workaroundFreezeLinuxMint(),
                    ),
                  )
""",
        """                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                          height: 1.1,
                        ),
                      ).workaroundFreezeLinuxMint(),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: swiftDeskHomeStatusLine(context),
                  )
""",
        1,
    )
    replace(
        home,
        """    return Container(
      margin: EdgeInsets.only(left: 20.0, right: 16, top: 13, bottom: 13),
      child: Row(""",
        """    return Container(
      margin: EdgeInsets.only(left: 16.0, right: 16, top: 10, bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: swiftDeskCardDecoration(context),
      child: Row(""",
        1,
    )
    replace(
        home,
        """      padding:
          const EdgeInsets.only(left: 20.0, right: 16, top: 16.0, bottom: 5),""",
        """      padding:
          const EdgeInsets.only(left: 16.0, right: 16, top: 12.0, bottom: 4),""",
        1,
    )
    replace(
        home,
        """    return Container(
      margin: const EdgeInsets.only(left: 20, right: 11),
      height: 57,""",
        """    return Container(
      margin: const EdgeInsets.only(left: 16, right: 16, top: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
      decoration: swiftDeskCardDecoration(context),
      height: 96,""",
        1,
    )
    replace(
        home,
        """        return buildInstallCard("Permissions", "config_screen", "Configure",
            () async {
          bind.mainIsCanScreenRecording(prompt: true);
          // macOS shows the request prompt only once per app, so later
          // presses would do nothing without opening the settings pane.
          launchUrl(Uri.parse(
              'x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture'));
          watchIsCanScreenRecording = true;
        }, help: 'Help', link: translate("doc_mac_permission"));""",
        """        return swiftDeskPermissionCard(
            context: context,
            title: "Permissions",
            content: "swiftdesk_permission_screen",
            btnText: "Configure",
            step: 1,
            total: 3,
            onPressed: () async {
          bind.mainIsCanScreenRecording(prompt: true);
          launchUrl(Uri.parse(
              'x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture'));
          watchIsCanScreenRecording = true;
        }, help: 'Help', link: translate("doc_mac_permission"));""",
        1,
    )
    replace(
        home,
        """        return buildInstallCard("Permissions", "config_acc", "Configure",
            () async {
          bind.mainIsProcessTrusted(prompt: true);
          watchIsProcessTrust = true;
        }, help: 'Help', link: translate("doc_mac_permission"));""",
        """        return swiftDeskPermissionCard(
            context: context,
            title: "Permissions",
            content: "swiftdesk_permission_acc",
            btnText: "Configure",
            step: 2,
            total: 3,
            onPressed: () async {
          bind.mainIsProcessTrusted(prompt: true);
          watchIsProcessTrust = true;
        }, help: 'Help', link: translate("doc_mac_permission"));""",
        1,
    )
    replace(
        home,
        """        return buildInstallCard("Permissions", "config_input", "Configure",
            () async {
          bind.mainIsCanInputMonitoring(prompt: true);
          watchIsInputMonitoring = true;
        }, help: 'Help', link: translate("doc_mac_permission"));""",
        """        return swiftDeskPermissionCard(
            context: context,
            title: "Permissions",
            content: "swiftdesk_permission_input",
            btnText: "Configure",
            step: 3,
            total: 3,
            onPressed: () async {
          bind.mainIsCanInputMonitoring(prompt: true);
          watchIsInputMonitoring = true;
        }, help: 'Help', link: translate("doc_mac_permission"));""",
        1,
    )
    insert_after(
        home,
        """    Get.put<RxBool>(svcStopped, tag: 'stop-service');
    rustDeskWinManager.registerActiveWindowListener(onActiveWindowChanged);
""",
        "    bind.mainDiscover();\n",
    )

    conn = src_tree / "flutter/lib/desktop/pages/connection_page.dart"
    insert_after(
        conn,
        "import '../../desktop/widgets/material_mod_popup_menu.dart' as mod_menu;\n",
        "import 'package:flutter_hbb/swiftdesk_ui.dart';\n",
    )
    replace(
        conn,
        """            offstage: !(!_svcStopped.value &&
                stateGlobal.svcStatus.value == SvcStatus.ready &&
                _svcIsUsingPublicServer.value),""",
        """            offstage: true,""",
        1,
    )
    replace(
        conn,
        """              : translate('Ready'),""",
        """              : translate('swiftdesk_relay_connected'),""",
        1,
    )
    replace(
        conn,
        """    var w = Container(
      width: 320 + 20 * 2,
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
      decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(13)),
          border: Border.all(color: Theme.of(context).colorScheme.background)),""",
        """    var w = Container(
      width: 420,
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
      decoration: swiftDeskCardDecoration(context),""",
        1,
    )
    replace(
        conn,
        """                          style: const TextStyle(
                            fontFamily: 'WorkSans',
                            fontSize: 22,
                            height: 1.4,
                          ),""",
        """                          style: const TextStyle(
                            fontFamily: 'WorkSans',
                            fontSize: 24,
                            fontWeight: FontWeight.w500,
                            height: 1.35,
                            letterSpacing: 0.4,
                          ),""",
        1,
    )
    replace(
        conn,
            """            Padding(
              padding: const EdgeInsets.only(top: 13.0),
              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                SizedBox(
                  height: 28.0,
                  child: ElevatedButton(
                    onPressed: () {
                      onConnect();
                    },
                    child: Text(translate("Connect")),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  height: 28.0,
                  width: 28.0,""",
            """            Padding(
              padding: const EdgeInsets.only(top: 16.0),
              child: Row(children: [
                Expanded(
                  child: SizedBox(
                    height: 40.0,
                    child: ElevatedButton(
                      onPressed: () {
                        onConnect();
                      },
                      child: Text(translate("Connect"),
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  height: 40.0,
                  width: 40.0,""",
        1,
    )
    replace(
        conn,
        """            ).marginOnly(top: 22),
            SizedBox(height: 12),
            Divider().paddingOnly(right: 12),
            Expanded(child: PeerTabPage()),""",
        """            ).marginOnly(top: 16, left: 4, right: 16),
            SizedBox(height: 8),
            Expanded(child: PeerTabPage().paddingOnly(right: 12)),""",
        1,
    )
    replace(
        conn,
        """                    : (stateGlobal.svcStatus.value == SvcStatus.ready
                        ? Color.fromARGB(255, 50, 190, 166)
                        : Color.fromARGB(255, 224, 79, 95)),""",
        """                    : (stateGlobal.svcStatus.value == SvcStatus.ready
                        ? SwiftDeskTokens.success
                        : SwiftDeskTokens.danger),""",
        1,
    )

    settings = src_tree / "flutter/lib/desktop/pages/desktop_setting_page.dart"
    replace(
        settings,
        """              if (!hideServer)
                listTile(
                  icon: Icons.dns_outlined,
                  title: 'ID/Relay Server',
                  onTap: () => showServerSettings(gFFI.dialogManager, setState),
                ),""",
        """              if (!hideServer)
                Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                    childrenPadding: const EdgeInsets.only(bottom: 4),
                    leading: Icon(Icons.tune_outlined, color: _accentColor),
                    title: Text(
                      translate('swiftdesk_advanced_server'),
                      style: TextStyle(fontSize: _kContentFontSize),
                    ),
                    children: [
                      listTile(
                        icon: Icons.dns_outlined,
                        title: 'ID/Relay Server',
                        onTap: () =>
                            showServerSettings(gFFI.dialogManager, setState),
                      ),
                    ],
                  ),
                ),""",
        1,
    )

    toolbar = src_tree / "flutter/lib/desktop/widgets/remote_toolbar.dart"
    insert_after(
        toolbar,
        "import 'package:flutter_hbb/common/widgets/custom_scale_base.dart';\n",
        "import 'package:flutter_hbb/swiftdesk_ui.dart';\n",
    )
    insert_after(
        toolbar,
        "        imageQuality(),\n        codec(),\n",
        """        _SubmenuButton(
          ffi: widget.ffi,
          child: Text(translate('swiftdesk_quality_presets')),
          menuChildren: [
            MenuButton(
                ffi: ffi,
                onPressed: () => SwiftDeskQuality.apply(ffi, SwiftDeskQuality.smooth),
                child: Text(translate('swiftdesk_preset_smooth'))),
            MenuButton(
                ffi: ffi,
                onPressed: () => SwiftDeskQuality.apply(ffi, SwiftDeskQuality.balanced),
                child: Text(translate('swiftdesk_preset_balanced'))),
            MenuButton(
                ffi: ffi,
                onPressed: () => SwiftDeskQuality.apply(ffi, SwiftDeskQuality.original),
                child: Text(translate('swiftdesk_preset_original'))),
          ],
        ),
""",
    )


def patch_i18n(src_tree: Path) -> None:
    en = src_tree / "src/lang/en.rs"
    insert_after(
        en,
        '("desk_tip", "Your desktop can be accessed with this ID and password."),\n',
        """        ("swiftdesk_relay_connected", "Connected to high-speed relay"),
        ("swiftdesk_advanced_server", "Advanced · custom server"),
        ("swiftdesk_quality_presets", "Quality presets"),
        ("swiftdesk_preset_smooth", "Smooth first"),
        ("swiftdesk_preset_balanced", "HD balanced"),
        ("swiftdesk_preset_original", "True color"),
        ("swiftdesk_permission_screen", "Allow Screen Recording so others can see this Mac. Open System Settings, enable SwiftDesk, then return here."),
        ("swiftdesk_permission_acc", "Allow Accessibility so others can control the mouse and keyboard on this Mac."),
        ("swiftdesk_permission_input", "Allow Input Monitoring so keyboard shortcuts work during a remote session."),
        ("Copy", "Copy"),
""",
    )
    replace(
        en,
        '("connecting_status", "Connecting to the RustDesk network..."),',
        '("connecting_status", "Connecting to the SwiftDesk network..."),',
        1,
    )

    cn = src_tree / "src/lang/cn.rs"
    insert_after(
        cn,
        '("desk_tip", "你的桌面可以通过下面的 ID 和密码访问。"),\n',
        """        ("swiftdesk_relay_connected", "已连接高速中继"),
        ("swiftdesk_advanced_server", "高级 · 自定义服务器"),
        ("swiftdesk_quality_presets", "画质预设"),
        ("swiftdesk_preset_smooth", "流畅优先"),
        ("swiftdesk_preset_balanced", "高清均衡"),
        ("swiftdesk_preset_original", "原画真彩"),
        ("swiftdesk_permission_screen", "请允许屏幕录制，以便他人查看此 Mac。打开系统设置启用 SwiftDesk 后回到这里。"),
        ("swiftdesk_permission_acc", "请允许辅助功能，以便他人控制此 Mac 的鼠标和键盘。"),
        ("swiftdesk_permission_input", "请允许输入监控，以便远程会话中的快捷键生效。"),
        ("Copy", "复制"),
""",
    )
    replace(
        cn,
        '("connecting_status", "正在接入 RustDesk 网络..."),',
        '("connecting_status", "正在接入 SwiftDesk 网络..."),',
        1,
    )


def main() -> None:
    if len(sys.argv) != 2:
        die("usage: apply-swiftdesk-v02.py <rustdesk-source-dir>")
    src_tree = Path(sys.argv[1]).resolve()
    if not (src_tree / "build.py").is_file() or not (src_tree / "flutter/macos").is_dir():
        die(f"{src_tree} is not a rustdesk source tree")
    if not (src_tree / "libs/hbb_common/src/config.rs").is_file():
        die("libs/hbb_common is empty: clone with submodules")
    copy_overlay(src_tree)
    patch_rust(src_tree)
    patch_flutter(src_tree)
    patch_i18n(src_tree)
    print(f"SwiftDesk v0.2 patches applied to {src_tree}")


if __name__ == "__main__":
    main()
