import 'package:flutter/foundation.dart';

import 'package:study_app/core/auth/cookie_codec.dart';
import 'package:study_app/web/web_host.dart';

/// 网页宿主的 cookie 同步策略（按 host，而不是"注入一次就完事"）。
///
/// 规则：
///   * 只处理超星各域（`*.chaoxing.com`）；外部站点不碰；
///   * cookie 只写父域 `.chaoxing.com` 一份，不再 host-only + 父域各写一遍；
///   * 进入页面前先读一次现有 cookie：**身份不同（`_uid` 不同）或已经存在
///     同名重复项**时，先清掉超星各域旧 cookie 再写活跃账号的 cookie；身份一致
///     则保留页面现有的会话 cookie，只补齐/更新活跃账号字段；
///   * 活跃账号为空（未登录）而页面里还留着带 `_uid` 的旧会话时，清掉它。
class WebCookieSync {
  WebCookieSync._();

  /// 超星主域（cookie 写在这个父域下，全子域共享）。
  static const String rootDomain = 'chaoxing.com';

  static bool isChaoxingHost(String host) =>
      host == rootDomain || host.endsWith('.$rootDomain');

  /// 把 [cookie] 同步进 [host] 的 cookie store，用于打开 [url] 之前 / 页内换 host。
  ///
  /// [forceClear] 为 true 时无条件先清超星各域（例如调用方已知要换会话）。
  static Future<void> sync(
    WebHost host,
    String url,
    String cookie, {
    bool forceClear = false,
  }) async {
    final String hostName = Uri.tryParse(url)?.host ?? '';
    if (!isChaoxingHost(hostName)) return;

    final String normalized = CookieCodec.normalize(cookie);
    String existing = '';
    try {
      existing = await host.readCookies(url);
    } catch (e) {
      debugPrint('WebCookieSync readCookies failed: $e');
    }
    final bool hasExisting = existing.trim().isNotEmpty;
    final String existingUid = CookieCodec.value(existing, '_uid')?.trim() ?? '';

    if (normalized.isEmpty) {
      // 未登录：页面里还留着上一个会话就先清掉，别把旧登录态带出来。
      if (existingUid.isNotEmpty) await _clearChaoxing(host);
      return;
    }

    final String activeUid = CookieCodec.value(normalized, '_uid')?.trim() ?? '';
    final bool sameIdentity = existingUid.isNotEmpty && existingUid == activeUid;
    final bool duplicated = hasDuplicateNames(existing);
    if (forceClear || (hasExisting && !sameIdentity) || duplicated) {
      await _clearChaoxing(host);
    }
    try {
      await host.setCookie(url, normalized);
    } catch (e) {
      debugPrint('WebCookieSync setCookie failed: $e');
    }
  }

  /// 清掉超星各域在 WebView 里的 cookie（父域与 host-only 两种形态都清）。
  static Future<void> clearChaoxing(WebHost host) => _clearChaoxing(host);

  static Future<void> _clearChaoxing(WebHost host) async {
    try {
      await host.clearCookiesForUrls(CookieCodec.cookieUrls);
    } catch (e) {
      debugPrint('WebCookieSync clearCookiesForUrls failed: $e');
    }
  }

  /// cookie 串里是否存在同名重复项（比如 host-only 与父域各存了一份）。
  static bool hasDuplicateNames(String cookie) {
    final Set<String> seen = <String>{};
    for (final String part in cookie.split(';')) {
      final int eq = part.indexOf('=');
      if (eq <= 0) continue;
      final String name = part.substring(0, eq).trim();
      if (name.isEmpty) continue;
      if (!seen.add(name)) return true;
    }
    return false;
  }
}
