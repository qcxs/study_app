import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:study_app/web/host_inappwebview.dart';
import 'package:study_app/web/host_stub.dart';
import 'package:study_app/web/host_webview_windows.dart';

typedef HostMessageCallback = void Function(String message);
typedef HostUrlCallback = void Function(String url);
typedef HostProgressCallback = void Function(double value);
typedef HostErrorCallback = void Function(String message);

/// 平台无关的 WebView 宿主抽象。桥接层只依赖这层接口，
/// 具体后端由工厂决定（目前统一是 `flutter_inappwebview`）。
abstract class WebHost {
  Widget buildView(BuildContext context);
  Future<void> load(String url);

  /// 直接把一段 HTML 塞进 WebView（内置测试页用；不经过 URL 与网络）。
  Future<void> loadHtml(String html, {String? baseUrl});
  Future<void> setUserAgent(String userAgent);
  Future<void> runJs(String javascript);

  /// 执行并取回结果（统一转成字符串，调用方自行解包 JSON）。
  Future<String> runJsResult(String javascript);

  /// 设置“每个文档开始时”注入的脚本（页面刷新/跳转后仍然生效）。
  Future<void> setInitScript(String javascript);
  Future<void> reload();

  /// 后退（历史栈为空时无操作）。
  Future<void> goBack();

  /// 网页历史里是否还能后退。
  ///
  /// 左返回按它分流：能退 → 退网页；不能退 → 退出当前页面（`Navigator.pop`）。
  Future<bool> canGoBack();

  /// 前进。
  Future<void> goForward();

  Future<void> setCookie(String url, String cookie);

  /// 清空本 WebView 的全部 cookie（登录页必须无状态的场景用）。
  ///
  /// Windows 走 CDP `Network.clearBrowserCookies`（CookieManager 那套会崩），
  /// Android/iOS 走 `CookieManager.deleteAllCookies`。
  Future<void> clearCookies();

  /// 只清 [urls] 适用的 cookie（换账号 / 清理重复项时用），尽量不动其它站点。
  ///
  /// 实现应"尽力而为、不抛异常"：这是注入前的清理步骤，失败只记日志。
  Future<void> clearCookiesForUrls(Iterable<String> urls);

  /// 读某个 URL 下的 cookie（**含 HttpOnly**）。
  ///
  /// 统一走 `CookieManager.getCookies`：Android 用原生 CookieManager，
  /// Windows 用 fork 里的 `WindowsCookieManager`（内部是 WebView2 的 cookie manager）。
  Future<String> readCookies(String url);

  Future<void> dispose();
}

/// 本平台是否具备真实 WebView 后端。
bool get webHostSupported {
  if (kIsWeb) return false;
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
    case TargetPlatform.iOS:
    case TargetPlatform.macOS:
    case TargetPlatform.windows:
      return true;
    default:
      return false;
  }
}

String get webHostBackendName {
  if (kIsWeb) return 'none (web)';
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
    case TargetPlatform.iOS:
    case TargetPlatform.macOS:
      return 'flutter_inappwebview';
    case TargetPlatform.windows:
      return useLegacyWindowsBackend
          ? 'flutter_inappwebview (WebView2, legacy)'
          : 'webview_flutter_windows (WebView2)';
    default:
      return 'none';
  }
}

/// Windows 后端开关：默认用 `webview_flutter_windows`（键盘焦点可用）。
///
/// 可切换回另一个后端（`flutter_inappwebview_windows`，只转发鼠标）：
/// `flutter run -d windows --dart-define=WIN_WEBVIEW=legacy`
const String _winBackend =
    String.fromEnvironment('WIN_WEBVIEW', defaultValue: 'flutter_windows');

bool get useLegacyWindowsBackend =>
    !kIsWeb &&
    defaultTargetPlatform == TargetPlatform.windows &&
    _winBackend == 'legacy';

/// 按平台创建宿主；不支持的平台返回 [StubWebHost]（页面仍可跑，只是没有 WebView）。
WebHost createWebHost({
  required HostMessageCallback onMessage,
  required HostUrlCallback onUrl,
  required HostProgressCallback onProgress,
  required HostErrorCallback onError,
  required HostUrlCallback onScheme,
}) {
  if (!webHostSupported) {
    return StubWebHost(reason: '当前平台（$defaultTargetPlatform）暂无 WebView 后端');
  }
  if (defaultTargetPlatform == TargetPlatform.windows &&
      !useLegacyWindowsBackend) {
    return WindowsWebviewHost(
      onMessage: onMessage,
      onUrl: onUrl,
      onProgress: onProgress,
      onError: onError,
      onScheme: onScheme,
    );
  }
  return InAppWebViewHost(
    onMessage: onMessage,
    onUrl: onUrl,
    onProgress: onProgress,
    onError: onError,
    onScheme: onScheme,
  );
}