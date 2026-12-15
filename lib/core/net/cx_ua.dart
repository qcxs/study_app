import 'package:study_app/core/settings/app_settings.dart';

/// 请求 UA 的归属。
///
/// PC 客户端是纯网页壳，原生行为来自 APK。
/// 因此：
///   * [browser] —— 「网页」tab / 浏览器收藏项，跟随全局 UA 档位；
///   * [apk]     —— 源自 APK 的原生接口与内置页面，**固定手机 App UA**。
enum CxUaScope {
  browser,
  apk,
}

/// UA 选择器：把「用哪档 UA」从各 API 里收口，避免再出现硬编码字符串。
class CxUa {
  CxUa._();

  /// 纯函数版本（单测用）。
  static String pick(
    CxUaScope scope, {
    required String apk,
    required String browser,
  }) =>
      scope == CxUaScope.apk ? apk : browser;

  /// 手机 App 档 UA（含 `(schild:)`），**与全局 UA 设置无关**。
  static String apk() => AppSettings.instance.buildMobileAppUa();

  /// 浏览器档 UA（跟随全局档位）。
  static String browser() => AppSettings.instance.resolveUserAgent();

  static String of(CxUaScope scope) =>
      pick(scope, apk: apk(), browser: browser());
}
