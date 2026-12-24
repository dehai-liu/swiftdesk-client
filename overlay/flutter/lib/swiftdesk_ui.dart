import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/button.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

/// Visual tokens for the SwiftDesk desktop shell. Keep these in lockstep with
/// the MyTheme overrides applied at build time.
class SwiftDeskTokens {
  SwiftDeskTokens._();

  static const Color accent = Color(0xFF007AFF);
  static const Color accentSoft = Color(0x1A007AFF);
  static const Color success = Color(0xFF34C759);
  static const Color warning = Color(0xFFFF9F0A);
  static const Color danger = Color(0xFFFF3B30);
  static const Color lightCanvas = Color(0xFFF5F5F7);
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color lightHairline = Color(0xFFE5E5EA);
  static const Color darkCanvas = Color(0xFF1C1C1E);
  static const Color darkCard = Color(0xFF2C2C2E);
  static const Color darkHairline = Color(0xFF3A3A3C);
  static const double radius = 12;
  static const double radiusSmall = 8;
}

bool _isDark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

Color swiftDeskCardColor(BuildContext context) =>
    _isDark(context) ? SwiftDeskTokens.darkCard : SwiftDeskTokens.lightCard;

Color swiftDeskHairline(BuildContext context) =>
    _isDark(context) ? SwiftDeskTokens.darkHairline : SwiftDeskTokens.lightHairline;

BoxDecoration swiftDeskCardDecoration(BuildContext context, {Color? color}) {
  return BoxDecoration(
    color: color ?? swiftDeskCardColor(context),
    borderRadius: BorderRadius.circular(SwiftDeskTokens.radius),
    border: Border.all(color: swiftDeskHairline(context), width: 1),
  );
}

Future<void> copySwiftDeskId(String id) async {
  final text = id.replaceAll(' ', '');
  if (text.isEmpty) return;
  await Clipboard.setData(ClipboardData(text: text));
  showToast(translate('Copied'));
}

/// Scene presets used by the session toolbar. Each one sets quality + fps
/// together so users do not have to hunt through nested menus.
class SwiftDeskQuality {
  SwiftDeskQuality._();

  static const smooth = 'smooth';
  static const balanced = 'balanced';
  static const original = 'original';

  static Future<void> apply(FFI ffi, String preset) async {
    final sessionId = ffi.sessionId;
    switch (preset) {
      case smooth:
        await bind.sessionSetImageQuality(sessionId: sessionId, value: 'custom');
        await bind.sessionSetCustomImageQuality(sessionId: sessionId, value: 40);
        await bind.sessionSetCustomFps(sessionId: sessionId, fps: 60);
        break;
      case balanced:
        await bind.sessionSetImageQuality(sessionId: sessionId, value: 'custom');
        await bind.sessionSetCustomImageQuality(sessionId: sessionId, value: 70);
        await bind.sessionSetCustomFps(sessionId: sessionId, fps: 60);
        break;
      case original:
        await bind.sessionSetImageQuality(sessionId: sessionId, value: 'best');
        await bind.sessionSetCustomFps(sessionId: sessionId, fps: 30);
        final current = await bind.sessionGetToggleOption(
            sessionId: sessionId, arg: kOptionI444);
        if (current != true) {
          await bind.sessionToggleOption(
              sessionId: sessionId, value: kOptionI444);
        }
        break;
    }
  }
}

Widget swiftDeskStatusDot(Color color) {
  return Container(
    height: 8,
    width: 8,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(4),
    ),
  );
}

/// Compact live status under the local-device ID. Uses the same service
/// flags as the bottom bar so the two stay in sync.
Widget swiftDeskHomeStatusLine(BuildContext context) {
  final muted = Theme.of(context).textTheme.titleLarge?.color?.withOpacity(0.55);
  return Obx(() {
    final stopped = Get.isRegistered<RxBool>(tag: 'stop-service')
        ? Get.find<RxBool>(tag: 'stop-service').value
        : false;
    final status = stateGlobal.svcStatus.value;
    final Color color;
    final String text;
    if (stopped) {
      color = SwiftDeskTokens.warning;
      text = translate('Service is not running');
    } else if (status == SvcStatus.connecting) {
      color = SwiftDeskTokens.warning;
      text = translate('connecting_status');
    } else if (status == SvcStatus.ready) {
      color = SwiftDeskTokens.success;
      text = translate('swiftdesk_relay_connected');
    } else {
      color = SwiftDeskTokens.danger;
      text = translate('not_ready_status');
    }
    return Row(
      children: [
        swiftDeskStatusDot(color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, height: 1.2, color: muted),
          ),
        ),
      ],
    );
  });
}

/// macOS Screen Recording / Accessibility / Input Monitoring prompt.
Widget swiftDeskPermissionCard({
  required BuildContext context,
  required String title,
  required String content,
  required String btnText,
  required GestureTapCallback onPressed,
  String? help,
  String? link,
  int step = 1,
  int total = 3,
}) {
  final dark = _isDark(context);
  final titleColor = dark ? Colors.white : const Color(0xFF1D1D1F);
  final bodyColor = dark ? const Color(0xFFD1D1D6) : const Color(0xFF6E6E73);
  return Container(
    margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
    decoration: swiftDeskCardDecoration(context, color: SwiftDeskTokens.accentSoft),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: SwiftDeskTokens.accent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$step / $total',
                style: const TextStyle(
                    color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                translate(title),
                style: TextStyle(
                    color: titleColor,
                    fontWeight: FontWeight.w600,
                    fontSize: 14),
              ),
            ),
          ],
        ),
        if (content.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 14),
            child: Text(
              translate(content),
              style: TextStyle(color: bodyColor, height: 1.45, fontSize: 13),
            ),
          ),
        if (btnText.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: FixedWidthButton(
              width: 150,
              padding: 8,
              isOutline: false,
              text: btnText,
              textColor: Colors.white,
              borderColor: SwiftDeskTokens.accent,
              textSize: 15,
              radius: SwiftDeskTokens.radiusSmall,
              onTap: onPressed,
            ),
          ),
        if (help != null && link != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: InkWell(
              onTap: () async => await launchUrl(Uri.parse(link)),
              child: Text(
                translate(help),
                style: const TextStyle(
                    color: SwiftDeskTokens.accent,
                    fontSize: 12,
                    decoration: TextDecoration.underline),
              ),
            ),
          ),
      ],
    ),
  );
}
