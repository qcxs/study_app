import 'package:flutter/material.dart';

import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/ua/cx_target.dart';
import 'package:study_app/core/ua/ua_presets.dart';
import 'package:study_app/features/console/web_console_page.dart';

/// 打开一个「APK 原生 / H5」页面（固定手机 App UA、禁用本页 UA 切换）。
///
/// 用于章节、视频这类**只能按 APK 形态取**的页面。
/// 页面里可能发 `CLIENT_*` 通知时，用 [onNotification] 接住。
Future<void> openApkPage(
  BuildContext context, {
  required String title,
  required String url,
  void Function(String name, Map<String, Object?> payload)? onNotification,
  bool rootNavigator = false,
}) {
  final NavigatorState nav = rootNavigator
      ? Navigator.of(context, rootNavigator: true)
      : Navigator.of(context);
  return nav.push(
    MaterialPageRoute<void>(
      builder: (_) => WebConsolePage.apk(
        title: title,
        initialUrl: url,
        onNotification: onNotification,
      ),
    ),
  );
}

/// 打开一个**分端**的网页入口（作业 / 考试 / 资料 / 个人空间…）。
///
/// 这是「UA 与链接一起切」的唯一落地点：
///   * 档位 = 手机端 → 手机 App UA + [CxTarget] 的移动端链接；
///   * 档位 = PC 端   → 当前 PC UA + PC 链接。
///
/// 两者都在**打开这一刻**定下来，所以设置里改档位只影响「下一个打开的页面」，
/// 已经在跑的 WebView 不会中途被换 UA（换 UA 而不换链接只会拿到错页面）。
Future<void> openCxTarget(
  BuildContext context,
  CxTarget target, {
  void Function(String name, Map<String, Object?> payload)? onNotification,
  bool rootNavigator = false,
}) {
  final AppSettings settings = AppSettings.instance;
  final CxSurface surface = settings.uaSurface;
  final String url = target.urlFor(surface);
  final String ua =
      surface.isPc ? settings.resolveUserAgent() : settings.buildMobileAppUa();
  final NavigatorState nav = rootNavigator
      ? Navigator.of(context, rootNavigator: true)
      : Navigator.of(context);
  return nav.push(
    MaterialPageRoute<void>(
      builder: (_) => WebConsolePage(
        title: target.title,
        initialUrl: url,
        userAgentOverride: ua,
        onNotification: onNotification,
      ),
    ),
  );
}
