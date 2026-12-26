import 'package:flutter/material.dart';

import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/ua/cx_target.dart';
import 'package:study_app/core/ua/ua_presets.dart';
import 'package:study_app/features/console/web_console/console_url_dialog.dart';
import 'package:study_app/features/console/web_console_page.dart';

/// 扫码页的「输入网址」：弹框输入 → 关掉当前页（扫码页）→ 直接打开。
///
/// 与「扫码结果」面板不同，这里不二次确认：用户已经明确输入了要去的地址。
Future<void> openManualUrlPage(BuildContext context) async {
  final NavigatorState nav = Navigator.of(context);
  final String? url = await showConsoleUrlDialog(context, initial: '');
  if (url == null || url.isEmpty) return;
  if (!nav.mounted) return;
  nav.pop();
  if (!nav.mounted) return;
  await openWebPage(nav.context, title: '手动打开', url: url);
}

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
  bool replace = false,
}) {
  final NavigatorState nav = rootNavigator
      ? Navigator.of(context, rootNavigator: true)
      : Navigator.of(context);
  final MaterialPageRoute<void> route = MaterialPageRoute<void>(
    builder: (_) => WebConsolePage.apk(
      title: title,
      initialUrl: url,
      onNotification: onNotification,
    ),
  );
  return replace ? nav.pushReplacement(route) : nav.push(route);
}

/// 是否是**一次性考试入口**（历史/收藏里存了也没用）。
///
/// `exam/phone/task-exam?...&enc_task=…` 与 `examcode/*` 都是「从考试列表点进去」那一瞬有效：
/// `enc_task` 被用过/过期后，服务端统一回落到 `examcode/examnotes` 的 failPage，
/// 文案是写死的「只允许手机APP考试」（看起来像 UA 不对，其实 UA 是对的）。
bool isOneTimeExamEntryUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return false;
  if (!uri.host.endsWith('chaoxing.com')) return false;
  if (uri.path.contains('/exam/phone/task-exam')) return true;
  if (uri.path.contains('/examcode/')) return true;
  return uri.queryParameters.containsKey('enc_task');
}

/// 从一次性考试入口里抠出「考试列表」，让用户重新取票进入。
///
/// 只认手机端列表（`exam-ans/exam/phone/task-list`）；拿不到 `courseId`/`classId` 时返回 null。
String? examListUrlFrom(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return null;
  final String courseId = uri.queryParameters['courseId'] ?? '';
  final String classId = uri.queryParameters['classId'] ?? '';
  if (courseId.isEmpty || classId.isEmpty) return null;
  return 'https://mooc1.chaoxing.com/exam-ans/exam/phone/task-list'
      '?courseId=$courseId&classId=$classId&cpi=0&vx=1&curTop=2';
}

/// 打开一个**带 UA 策略的网页**（收藏 / 历史这类「按地址重进」的入口用）。
///
/// [policy] 来自收藏项：`UaPolicy.mobile` 用手机 App UA、`pcExam` 用电脑客户端 UA，
/// `follow` 跟随设置。链接本身不再改写 —— 存的是什么就开什么。
///
/// 一次性考试入口（见 [isOneTimeExamEntryUrl]）**不直接打开**：弹一句说明，
/// 引导去「考试列表」重新取票，否则只会看到那张误导性的 failPage。
Future<void> openWebPage(
  BuildContext context, {
  required String title,
  required String url,
  UaPolicy policy = UaPolicy.follow,
}) async {
  final String target = url.trim();
  if (target.isEmpty) return;
  if (isOneTimeExamEntryUrl(target)) {
    final String? listUrl = examListUrlFrom(target);
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('这个考试入口已失效'),
        content: const Text(
          '考试入口（task-exam / 考试码）是一次性票据，从历史或收藏直接打开会被服务端判为无效，'
          '只会显示「请用手机 APP 考试」。\n去「考试列表」重新点进去即可。',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          if (listUrl != null)
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('去考试列表'),
            ),
        ],
      ),
    );
    if (go != true || listUrl == null || !context.mounted) return;
    await openWebPage(context, title: '考试', url: listUrl, policy: UaPolicy.mobile);
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => WebConsolePage(
        title: title.trim().isEmpty ? '网页' : title.trim(),
        initialUrl: target,
        uaPolicy: policy,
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
