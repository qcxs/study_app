import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';

import 'package:study_app/core/settings/app_paths.dart';
import 'package:study_app/web/web_host.dart';
import 'package:study_app/web/web_host_registry.dart';
import 'package:study_app/web/web_progress.dart';

/// Windows 专用后端：`webview_flutter_windows`（WebView2 离屏合成 + 键盘焦点）。
///
/// 为什么选 `webview_flutter_windows`：
///   * `flutter_inappwebview_windows` 的 Windows 实现**只转发鼠标**（`SendMouseInput`），
///     从不把键盘交给页面 —— 没有 `WM_KEYDOWN` 处理、也没有 `MoveFocus`。症状：点进网页
///     输入框光标在，但输入框不变色、打字和 `Ctrl+V` 全部无效。
///   * 它的 `get_ParentWindow()` 是 WebView2 自己进程里的隐藏窗口，点击后会抢走前台，
///     Flutter 窗口变灰。
///   * `webview_flutter_windows 1.3.2` 修了这两点：点击不夺走窗口激活、
///     键盘焦点双向回收（`focus()` / `releaseFocus()` / `onFocusChanged`）。
///
/// 平台定位：只在 Windows 用；Android/iOS/macOS 继续走 [InAppWebViewHost]
/// （`createWebHost()` 里选）。
class WindowsWebviewHost implements WebHost {
  WindowsWebviewHost({
    required this.onMessage,
    required this.onUrl,
    required this.onProgress,
    required this.onError,
    required this.onScheme,
  });

  final HostMessageCallback onMessage;
  final HostUrlCallback onUrl;
  final HostProgressCallback onProgress;
  final HostErrorCallback onError;
  final HostUrlCallback onScheme;

  final WebviewController _controller = WebviewController();

  final List<StreamSubscription<Object?>> _subs = <StreamSubscription<Object?>>[];

  /// 只初始化一次（环境 + 控制器 + 事件订阅）。
  Future<void>? _init;

  /// 当前注册的 document-start 脚本（换脚本时要先摘旧的，否则会叠着跑）。
  ScriptID? _initScriptId;

  String? _lastUrl;

  /// 最近一次导航历史状态（`historyChanged` 事件缓存）。
  bool _canGoBack = false;

  WebviewController get controller => _controller;

  /// 页面此刻是否真的握着键盘（排查焦点问题用）。
  bool get hasNativeFocus => _controller.hasNativeFocus;

  /// WebView2 环境只需创建一次（多窗口/多 controller 共享）。
  static Future<void>? _envFuture;

  Future<void> _ensureEnvironment() {
    return _envFuture ??= () async {
      final String dir = await AppPaths.dataDir();
      final String profile = dir.isEmpty
          ? ''
          : '$dir${Platform.pathSeparator}webview2';
      if (profile.isNotEmpty) {
        final Directory d = Directory(profile);
        if (!d.existsSync()) d.createSync(recursive: true);
      }
      try {
        await WebviewController.initializeEnvironment(
          // 固定 profile 目录：登录态（cookie）持久化
          userDataPath: profile.isEmpty ? null : profile,
          // 保持 CDP 调试端口，供外部调试工具连接
          additionalArguments: '--remote-debugging-port=9223',
        );
        debugPrint('webview2(flutter_windows) profile: $profile');
      } catch (e) {
        debugPrint('initializeEnvironment failed: $e');
      }
    }();
  }

  Future<void> _start() {
    return _init ??= () async {
      await _ensureEnvironment();
      await _controller.initialize();
      // 新窗口不弹 WebView2 自带浏览器窗口。
      //
      // 这里用 `deny` 而不是 `sameWindow`：真正「开新页面」由注入脚本做
      // （`cx_bridge.js` 拦 `target=_blank` / `window.open` → `host.openWindow` →
      // 宿主压一个新的 `WebConsolePage`，独立 WebView + 独立历史）。
      // 用 sameWindow 会把新页面塞进当前历史，学习通一层层点下去就退不回来了。
      try {
        await _controller.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      } catch (e) {
        debugPrint('setPopupWindowPolicy failed: $e');
      }
      _subscribe();
      onProgress(0);
      debugPrint('WebView2 就绪：${await WebviewController.getWebViewVersion()}');
    }();
  }

  void _subscribe() {
    _subs.add(_controller.url.listen((String url) {
      _lastUrl = url;
      onUrl(url);
    }) as StreamSubscription<Object?>);
    _subs.add(_controller.loadingState.listen((LoadingState state) {
      // 没有 progress 百分比，只有状态：none → 0 / loading → 0.15 /
      // navigationCompleted → 1（之前按 loaded/finish 匹配不到枚举名，卡在 0.15）。
      onProgress(progressForWindowsLoadingStateName(state.name));
    }) as StreamSubscription<Object?>);
    _subs.add(_controller.onLoadError.listen((WebErrorStatus status) {
      onError(status.toString());
    }) as StreamSubscription<Object?>);
    _subs.add(_controller.historyChanged.listen((HistoryChanged h) {
      _canGoBack = h.canGoBack;
    }) as StreamSubscription<Object?>);
    _subs.add(_controller.webMessage.listen((Object? message) {
      // 页面 `chrome.webview.postMessage(x)`：Dart 侧拿到的是 JSON 解码后的值。
      // 桥的协议是「一个 JSON 字符串」，所以字符串原样转发、其余再编码回字符串。
      if (message is String) {
        onMessage(message);
      } else {
        try {
          onMessage(jsonEncode(message));
        } catch (e) {
          debugPrint('webMessage encode failed: $e');
        }
      }
    }) as StreamSubscription<Object?>);
  }

  @override
  Widget buildView(BuildContext context) {
    WebHostRegistry.register(this, dispose);
    // 失败不阻塞 UI：错误写进日志，页面区域显示占位
    unawaited(_start().catchError((Object e) {
      debugPrint('WebView2 initialize failed: $e');
      onError('WebView2 启动失败：$e');
    }));
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        if (!_controller.value.isInitialized) {
          return const Center(child: Text('WebView2 启动中…'));
        }
        return Webview(_controller);
      },
    );
  }

  @override
  Future<void> load(String url) async {
    await _start();
    await _controller.loadUrl(url);
  }

  /// 内置页面：写临时文件 + 虚拟域名映射。
  ///
  /// 用 `https://cx.local/...` 而不是 data:/string 载入，是为了拿到**安全上下文**
  /// （`crypto.subtle` 只有在 https/secure origin 才可用，签名自检页依赖它）。
  @override
  Future<void> loadHtml(String html, {String? baseUrl}) async {
    await _start();
    try {
      final String dir = await AppPaths.dataDir();
      if (dir.isNotEmpty) {
        final String folder = '$dir${Platform.pathSeparator}virtualhost';
        final Directory d = Directory(folder);
        if (!d.existsSync()) d.createSync(recursive: true);
        final File f = File('$folder${Platform.pathSeparator}bridge-test.html');
        f.writeAsStringSync(html);
        await _controller.addVirtualHostNameMapping(
          'cx.local',
          folder,
          WebviewHostResourceAccessKind.allow,
        );
        await _controller.loadUrl('https://cx.local/bridge-test.html');
        return;
      }
    } catch (e) {
      debugPrint('loadHtml(virtual host) failed: $e');
    }
    await _controller.loadStringContent(html);
  }

  @override
  Future<void> setUserAgent(String userAgent) async {
    await _start();
    try {
      await _controller.setUserAgent(userAgent);
    } catch (e) {
      debugPrint('setUserAgent failed: $e');
    }
  }

  @override
  Future<void> runJs(String javascript) async {
    await _start();
    try {
      await _controller.executeScript(javascript);
    } catch (e) {
      debugPrint('runJs failed: $e');
    }
  }

  @override
  Future<String> runJsResult(String javascript) async {
    try {
      await _start();
      final Object? result = await _controller.executeScript(javascript);
      if (result == null) return 'null';
      if (result is String) return result;
      return jsonEncode(result);
    } catch (e) {
      return 'null';
    }
  }

  @override
  Future<void> setInitScript(String javascript) async {
    await _start();
    final ScriptID? old = _initScriptId;
    if (old != null) {
      try {
        await _controller.removeScriptToExecuteOnDocumentCreated(old);
      } catch (e) {
        debugPrint('removeScript failed: $e');
      }
      _initScriptId = null;
    }
    if (javascript.isEmpty) return;
    try {
      _initScriptId =
          await _controller.addScriptToExecuteOnDocumentCreated(javascript);
    } catch (e) {
      debugPrint('addScript failed: $e');
    }
  }

  @override
  Future<void> reload() async {
    await _start();
    await _controller.reload();
  }

  @override
  Future<void> goBack() async {
    await _start();
    await _controller.goBack();
  }

  /// 网页历史里是否还能后退（用于左返回的分流）。
  ///
  /// 这里用 `historyChanged` 流缓存的值：`goBack()` 在历史为空时是静默无操作，
  /// 靠它才知道「该退网页」还是「该退出页面」。
  @override
  Future<bool> canGoBack() async {
    await _start();
    return _canGoBack;
  }

  @override
  Future<void> goForward() async {
    await _start();
    await _controller.goForward();
  }

  /// 写 cookie（`k=v; k2=v2`）—— 直接进 WebView2 cookie store，`isHttpOnly` 也能写。
  @override
  Future<void> setCookie(String url, String cookie) async {
    if (cookie.isEmpty) return;
    await _start();
    final Uri? uri = Uri.tryParse(url);
    final String host = uri?.host ?? '';
    if (host.isEmpty) return;
    final String domain = _registrableDomain(host);
    for (final String part in cookie.split(';')) {
      final int eq = part.indexOf('=');
      if (eq <= 0) continue;
      final String name = part.substring(0, eq).trim();
      final String value = part.substring(eq + 1).trim();
      if (name.isEmpty) continue;
      try {
        await _controller.setCookie(
          WebviewCookie(
            name: name,
            value: value,
            domain: domain,
            path: '/',
            isSecure: uri!.scheme == 'https',
          ),
        );
      } catch (e) {
        debugPrint('setCookie $name @$domain failed: $e');
      }
    }
  }

  @override
  Future<void> clearCookies() async {
    await _start();
    try {
      await _controller.clearCookies();
    } catch (e) {
      debugPrint('clearCookies failed: $e');
    }
  }

  /// 只清 [urls] 适用到的 cookie：逐个 URL 读出适用 cookie，再按名字 + URI 删除。
  ///
  /// WebView2 的 `DeleteCookies(name, uri)` 会删掉域名/路径匹配该 URI 的同名
  /// cookie；失败只记日志，不连累后面的注入。
  @override
  Future<void> clearCookiesForUrls(Iterable<String> urls) async {
    try {
      await _start();
    } catch (e) {
      debugPrint('clearCookiesForUrls start failed: $e');
      return;
    }
    for (final String url in urls) {
      if (Uri.tryParse(url)?.host.isEmpty ?? true) continue;
      try {
        final List<WebviewCookie> cookies = await _controller.getCookies(url);
        final Set<String> names = <String>{};
        for (final WebviewCookie c in cookies) {
          if (c.name.isEmpty || !names.add(c.name)) continue;
          try {
            await _controller.deleteCookies(c.name, uri: url);
          } catch (e) {
            debugPrint('deleteCookies ${c.name} failed: $e');
          }
        }
      } catch (e) {
        debugPrint('clearCookiesForUrls($url) failed: $e');
      }
    }
  }

  /// 读 cookie（**含 HttpOnly**）：WebView2 cookie store 直接给全量，按 host 过滤。
  @override
  Future<String> readCookies(String url) async {
    try {
      await _start();
      final String host = Uri.tryParse(url)?.host ?? '';
      final List<WebviewCookie> cookies = await _controller.getCookies(
        host.isEmpty ? '' : url,
      );
      final List<String> parts = <String>[];
      for (final WebviewCookie c in cookies) {
        if (c.name.isEmpty) continue;
        final String d = c.domain.startsWith('.') ? c.domain.substring(1) : c.domain;
        if (host.isNotEmpty && d.isNotEmpty) {
          if (!(host == d || host.endsWith('.$d'))) continue;
        }
        parts.add('${c.name}=${c.value}');
      }
      return parts.join('; ');
    } catch (e) {
      debugPrint('readCookies failed: $e');
      return '';
    }
  }

  /// 让页面真正拿到键盘焦点（自动点焦点之外的手动入口，也给调试用）。
  Future<void> focusPage() async {
    await _start();
    await _controller.focus();
  }

  /// 把键盘还给 Flutter。
  Future<void> releaseFocus() async {
    await _start();
    await WebviewController.releaseFocus();
  }

  @override
  Future<void> dispose() async {
    WebHostRegistry.unregister(this);
    for (final StreamSubscription<Object?> s in _subs) {
      try {
        await s.cancel();
      } catch (_) {
        // 已经关掉了
      }
    }
    _subs.clear();
    try {
      await _controller.dispose();
    } catch (e) {
      debugPrint('controller.dispose failed: $e');
    }
  }

  /// 最近一次导航到的地址（调试/日志用）。
  String? get lastUrl => _lastUrl;

  static String _registrableDomain(String host) {
    final List<String> labels = host.split('.');
    if (labels.length <= 2) return host;
    return '.${labels.sublist(labels.length - 2).join('.')}';
  }
}
