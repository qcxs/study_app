import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'package:study_app/core/settings/app_paths.dart';
import 'package:study_app/web/web_host_registry.dart';
import 'package:study_app/web/web_host.dart';

/// 统一的 WebView 后端：`flutter_inappwebview`（Android / iOS / macOS / Windows）。
///
/// 为什么用 `flutter_inappwebview`：
///   * `webview_windows 0.4.0` 是 **composition + Texture** 架构，鼠标滚轮要由 Flutter
///     经 `SendMouseInput(WHEEL)` 转发；这条链在部分环境静默失效 —— 页面能点、能渲染，
///     就是滚不动（`Listener.onPointerSignal` 里再怎么兜底也没用，因为事件压根没到）。
///   * `flutter_inappwebview` 的 Windows 实现（`third_party/flutter_inappwebview_windows`）
///     以**原生子窗口**方式嵌入 WebView2，滚轮/触摸由 WebView2 自己处理。
///
/// 顺带解决的两件事：
///   * cookie：`CookieManager.instance().getCookies(url:)` 有真实实现（fork 里
///     `WindowsCookieManager.getCookies`），不需要再借 CDP 调试端口；
///   * 只有一个后端：Android 与 Windows 走同一份代码，行为一致，少一半分支。
class InAppWebViewHost implements WebHost {
  InAppWebViewHost({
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

  final GlobalKey _key = GlobalKey();
  InAppWebViewController? _controller;
  String _initScript = '';
  String _userAgent = '';

  /// 已经 `addUserScript` 进 WebView 的那一份（改注入脚本时先移除旧的）。
  ///
  /// 为什么不能只靠 `initialUserScripts`：它是**建 WebView 那一刻**的快照，
  /// 而 `cx_bridge.js` 是 initState 之后异步加载、再 `setInitScript` 的 ——
  /// 那时 WebView 已经建好，那次 `evaluateJavascript` 只作用于当时文档（about:blank），
  /// 真正导航过去的页面里**一条注入都没有**（Android 端桥全失效、`window.jsBridge`
  /// undefined 就是这个）。`addUserScript` 是持久的，之后每个新文档都会在
  /// AT_DOCUMENT_START 跑到它。
  UserScript? _userScript;

  /// 待注入的内置页面 HTML（loadHtml 用；配合 shouldInterceptRequest 造出 https 源，
  /// 否则 bout:blank 是不透明源，crypto.subtle 不可用 → 签名测试会失败）。
  String? _pendingHtml;
  String? _pendingHtmlHost;

  /// WebView2 的 **user data folder**（profile）。
  ///
  /// 不显式指定时会落到「exe 同目录」或 `%LOCALAPPDATA%` 的默认位置 —— 而 debug 版
  /// exe 在 `build\windows\...` 下，`flutter clean` / 重新构建就把 profile 一起删了，
  /// cookie 自然「重启就没了」。这里固定到 App 数据目录：
  /// `%APPDATA%\study_app\webview2`（Android 无此概念，恒为 null）。
  WebViewEnvironment? _env;
  Future<void>? _envFuture;

  /// [buildView] 里 FutureBuilder 用的 future（必须跨 rebuild 复用，见那里的注释）。
  Future<void>? _envReady;

  Future<void> _ensureEnv() {
    if (defaultTargetPlatform != TargetPlatform.windows) return Future<void>.value();
    return _envFuture ??= () async {
      try {
        final String dir = await AppPaths.dataDir();
        if (dir.isEmpty) return;
        final String folder = '$dir${Platform.pathSeparator}webview2';
        final Directory d = Directory(folder);
        if (!d.existsSync()) d.createSync(recursive: true);
        _env = await WebViewEnvironment.create(
          settings: WebViewEnvironmentSettings(userDataFolder: folder),
        );
        debugPrint('webview2 profile: $folder');
      } catch (e) {
        debugPrint('WebViewEnvironment.create failed: $e');
      }
    }();
  }

  /// 等待「控制器就绪」用：`buildView` 返回后要过一帧才有 controller。
  final List<Future<void> Function(InAppWebViewController)> _pending =
      <Future<void> Function(InAppWebViewController)>[];

  InAppWebViewController? get controller => _controller;

  InAppWebViewSettings _settings({bool intercept = false}) => InAppWebViewSettings(
        userAgent: _userAgent.isEmpty ? null : _userAgent,
        javaScriptEnabled: true,
        // 滚轮 / 触摸交给 WebView 自己（这正是换引擎的目的）
        supportZoom: true,
        verticalScrollBarEnabled: true,
        horizontalScrollBarEnabled: false,
        useShouldOverrideUrlLoading: true,
        useOnDownloadStart: false,
        mediaPlaybackRequiresUserGesture: false,
        // JS -> Dart 的 callHandler 需要它
        useHybridComposition: true,
        // 只有内置页面需要拦截（用 https 伪源喂 HTML）；正常浏览时关掉，少一层回调
        useShouldInterceptRequest: intercept,
        allowFileAccess: false,
        // 允许 https 页面里混入 http 资源（学习通的老页面还有 http 图片）
        mixedContentMode: MixedContentMode.MIXED_CONTENT_COMPATIBILITY_MODE,
        thirdPartyCookiesEnabled: true,
        sharedCookiesEnabled: false,
        transparentBackground: false,
      );

  @override
  Widget buildView(BuildContext context) {
    WebHostRegistry.register(this, shutdown);
    // Android/iOS 不需要预建环境：直接给 WebView。
    //
    // 曾经这里对所有平台都用 FutureBuilder(future: _ensureEnv())，而 `_ensureEnv()`
    // 在非 Windows 上每次返回一个**新的** `Future.value()`：父级一 setState
    // （进度 / URL 回调都会 setState），`FutureBuilder` 就把自己重置成 waiting，
    // 先渲染成 loading、把 **platform view 从树上摘掉（WebView 被销毁）**，
    // 下一帧再建一个新的 —— 结果就是页面永远停在 about:blank（白屏）。
    // 现象：`_buildWebView` 被调用两次，第二次的 controller 是新的。
    if (defaultTargetPlatform != TargetPlatform.windows) {
      return _buildWebView(context);
    }
    // Windows 需要先建好 WebViewEnvironment（带固定 profile 目录）再建 WebView，
    // 否则会用默认目录 —— 那正是「重启后登录态丢失」的原因。
    // future 必须**缓存**：每次 build 生成新实例会让 FutureBuilder 重置并重建 WebView。
    return FutureBuilder<void>(
      future: _envReady ??= _ensureEnv(),
      builder: (BuildContext context, AsyncSnapshot<void> snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        return _buildWebView(context);
      },
    );
  }

  Widget _buildWebView(BuildContext context) {
    return InAppWebView(
      key: _key,
      webViewEnvironment: _env,
      initialSettings: _settings(),
      onWebViewCreated: (InAppWebViewController controller) {
        _controller = controller;
        controller.addJavaScriptHandler(
          handlerName: 'cxBridge',
          callback: (List<dynamic> args) {
            if (args.isNotEmpty) onMessage('${args.first}');
            return null;
          },
        );
        for (final Future<void> Function(InAppWebViewController) task in _pending) {
          task(controller);
        }
        _pending.clear();
        if (_initScript.isNotEmpty) {
          // 持久注册（之后每个新文档都会在 AT_DOCUMENT_START 跑到）+ 当前文档兜底。
          _applyUserScript(controller);
          controller.evaluateJavascript(source: _initScript);
        }
      },
      onLoadStart: (InAppWebViewController controller, WebUri? url) {
        if (url != null) onUrl('$url');
        onProgress(0.15);
      },
      onLoadStop: (InAppWebViewController controller, WebUri? url) {
        if (url != null) onUrl('$url');
        onProgress(1);
      },
      onProgressChanged: (InAppWebViewController controller, int progress) {
        onProgress(progress / 100);
      },
      onReceivedError: (InAppWebViewController controller, WebResourceRequest request,
          WebResourceError error) {
        // 只报主框架错误，子资源 404 不刷屏
        if (request.isForMainFrame ?? false) {
          onError('${error.description} (${request.url})');
        }
      },
      shouldInterceptRequest: (InAppWebViewController controller,
          WebResourceRequest request) async {
        // 只服务内置页面（`https://<host>/bridge-test`）；同 host 的其它请求
        // （视频页会对 mooc1-api 发子资源/接口请求）必须放行给网络，
        // 否则会被替换成本地 HTML。
        final String? html = _pendingHtml;
        final String? host = _pendingHtmlHost;
        if (html == null || host == null) return null;
        final WebUri uri = request.url;
        if (uri.host != host || uri.path != '/bridge-test') return null;
        return WebResourceResponse(
          data: Uint8List.fromList(utf8.encode(html)),
          contentType: 'text/html',
          contentEncoding: 'utf-8',
          headers: <String, String>{'Cache-Control': 'no-store'},
        );
      },
      shouldOverrideUrlLoading:
          (InAppWebViewController controller, NavigationAction action) async {
        final WebUri? uri = action.request.url;
        if (uri == null) return NavigationActionPolicy.ALLOW;
        final String url = '$uri';
        if (url.startsWith('http://') || url.startsWith('https://')) {
          return NavigationActionPolicy.ALLOW;
        }
        // cxstudy:// / intent:// / mailto: 等交给宿主记一笔，不让 WebView 报错
        onScheme(url);
        return NavigationActionPolicy.CANCEL;
      },
    );
  }

  /// 控制器可能还没建好（首帧之前），排进队列。
  Future<void> _withController(
      Future<void> Function(InAppWebViewController) task) async {
    final InAppWebViewController? c = _controller;
    if (c != null) {
      await task(c);
    } else {
      _pending.add(task);
    }
  }

  /// 带返回值的版本：控制器没就绪就排队等（最多 8s）。
  Future<T?> _using<T>(Future<T?> Function(InAppWebViewController) task) async {
    final InAppWebViewController? c = _controller;
    if (c != null) return task(c);
    final Completer<T?> completer = Completer<T?>();
    _pending.add((InAppWebViewController c2) async {
      try {
        completer.complete(await task(c2));
      } catch (_) {
        completer.complete(null);
      }
    });
    return completer.future
        .timeout(const Duration(seconds: 8), onTimeout: () => null);
  }

  @override
  Future<void> load(String url) async {
    // 正常导航：清掉内置页面并关掉拦截（否则每个资源都过一次 Dart 回调）
    if (_pendingHtml != null) {
      _pendingHtml = null;
      _pendingHtmlHost = null;
      await _withController((InAppWebViewController c) async {
        await c.setSettings(settings: _settings());
      });
    }
    if (url.startsWith('cxstudy://') || url.startsWith('intent://')) {
      onScheme(url);
      return;
    }
    await _withController((InAppWebViewController c) async {
      await c.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
    });
  }

  /// 直接喂一段 HTML（内置测试页）。
  ///
  /// 不用 `loadData`：那会让页面跑在 `about:blank`（不透明源），
  /// `window.isSecureContext=false` → `crypto.subtle` 不可用，签名就没法测了。
  /// 这里使用「导航到 https://<伪域名>/ + shouldInterceptRequest 返回 HTML」，
  /// 页面就有一个正常的 https 源（cookie、WebCrypto、localStorage 都跟真页面一致）。
  @override
  Future<void> loadHtml(String html, {String? baseUrl}) async {
    final String host =
        Uri.tryParse(baseUrl ?? 'https://cx.local/')?.host ?? 'cx.local';
    _pendingHtml = html;
    _pendingHtmlHost = host;
    await _withController((InAppWebViewController c) async {
      await c.setSettings(settings: _settings(intercept: true));
      await c.loadUrl(
        urlRequest: URLRequest(url: WebUri('https://$host/bridge-test')),
      );
    });
  }

  @override
  Future<void> setUserAgent(String userAgent) async {
    _userAgent = userAgent;
    await _withController((InAppWebViewController c) async {
      await c.setSettings(settings: _settings());
    });
  }

  @override
  Future<void> runJs(String javascript) async {
    await _withController((InAppWebViewController c) async {
      try {
        await c.evaluateJavascript(source: javascript);
      } catch (e) {
        debugPrint('runJs failed: $e');
      }
    });
  }

  @override
  Future<String> runJsResult(String javascript) async {
    if (_controller == null) return 'null';
    try {
      final Object? result = await _controller!.evaluateJavascript(source: javascript);
      if (result == null) return 'null';
      if (result is String) return result;
      return jsonEncode(result);
    } catch (e) {
      return 'null';
    }
  }

  @override
  Future<void> setInitScript(String javascript) async {
    _initScript = javascript;
    await _withController((InAppWebViewController c) async {
      await _applyUserScript(c);
      try {
        // 当前文档立即生效（用户脚本开关等设置变更走这条）
        await c.evaluateJavascript(source: javascript);
      } catch (_) {
        // 文档还没就绪时忽略：新文档靠 addUserScript 注入
      }
    });
  }

  /// 把注入脚本**持久**挂到 WebView 上（跨导航、跨新文档）。
  Future<void> _applyUserScript(InAppWebViewController c) async {
    if (_initScript.isEmpty) return;
    try {
      final UserScript? old = _userScript;
      if (old != null) {
        try {
          await c.removeUserScript(userScript: old);
        } catch (_) {
          // 移除失败不致命：cx_bridge.js 开头有 `__CX_SHELL__.version` 守卫，不会重复初始化
        }
      }
      final UserScript script = UserScript(
        source: _initScript,
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
      );
      await c.addUserScript(userScript: script);
      _userScript = script;
    } catch (e) {
      debugPrint('addUserScript failed: $e');
    }
  }

  @override
  Future<void> reload() async {
    await _withController((InAppWebViewController c) => c.reload());
  }

  @override
  Future<void> goBack() async {
    await _withController((InAppWebViewController c) async {
      if (await c.canGoBack()) await c.goBack();
    });
  }

  @override
  Future<bool> canGoBack() async {
    bool can = false;
    await _withController((InAppWebViewController c) async {
      can = await c.canGoBack();
    });
    return can;
  }

  @override
  Future<void> goForward() async {
    await _withController((InAppWebViewController c) async {
      if (await c.canGoForward()) await c.goForward();
    });
  }

  @override
  Future<void> setCookie(String url, String cookie) async {
    if (cookie.isEmpty) return;
    final Uri? uri = Uri.tryParse(url);
    final String host = uri?.host ?? '';
    if (host.isEmpty) return;

    // Windows：CookieManager.setCookie 与 getCookies 同属一个 C++ 模块，
    // getCookies 会崩（0xC0000005），写也一律走 CDP，稳且能写 HttpOnly。
    if (defaultTargetPlatform == TargetPlatform.windows) {
      await _using<void>((InAppWebViewController c) async {
        await _writeCookiesViaCdp(c, url, cookie);
      });
      return;
    }

    final CookieManager manager = CookieManager.instance();
    // 只写可注册父域（`.chaoxing.com`）。早先 host-only + 父域各写一遍，
    // 会产生两条同名 cookie（document.cookie 里重复），服务端读哪条不可控。
    final List<String> domains = <String>[_registrableDomain(host)];
    for (final String part in cookie.split(';')) {
      final int eq = part.indexOf('=');
      if (eq <= 0) continue;
      final String name = part.substring(0, eq).trim();
      final String value = part.substring(eq + 1).trim();
      if (name.isEmpty) continue;
      for (final String domain in domains) {
        try {
          await manager.setCookie(
            url: WebUri(url),
            name: name,
            value: value,
            domain: domain,
            path: '/',
          );
        } catch (e) {
          debugPrint('setCookie $name @$domain failed: $e');
        }
      }
    }
  }

  /// 清空 cookie：Windows 走 CDP，其余走 CookieManager。
  ///
  /// 为什么 Windows 不能用 `CookieManager.deleteAllCookies`：它和 `getCookies`
  /// 同属 fork 里那个会崩（0xC0000005）的 C++ 模块。
  @override
  Future<void> clearCookies() async {
    if (defaultTargetPlatform == TargetPlatform.windows) {
      await _using<void>((InAppWebViewController c) async {
        try {
          await c.callDevToolsProtocolMethod(
            methodName: 'Network.clearBrowserCookies',
          );
        } catch (e) {
          debugPrint('clearCookies(cdp) failed: $e');
        }
      });
      return;
    }
    try {
      await CookieManager.instance().deleteAllCookies();
    } catch (e) {
      debugPrint('clearCookies failed: $e');
    }
  }

  /// 只清 [urls] 适用的 cookie（Android 上 `deleteCookie` 按 domain 匹配）。
  ///
  /// `getCookies(url)` 在多数设备上拿不到 domain（依赖 `GET_COOKIE_INFO`），
  /// 所以每条 cookie 把三种存储形态都试一遍：`null`（host-only）、父域
  /// `.chaoxing.com`、平台回填的 domain。删不存在的 cookie 是无副作用的空操作。
  @override
  Future<void> clearCookiesForUrls(Iterable<String> urls) async {
    final CookieManager manager = CookieManager.instance();
    for (final String url in urls) {
      final Uri? uri = Uri.tryParse(url);
      final String host = uri?.host ?? '';
      if (host.isEmpty) continue;
      try {
        final List<Cookie> cookies = await manager.getCookies(url: WebUri(url));
        final Set<String> names = <String>{};
        for (final Cookie c in cookies) {
          if (c.name.isEmpty || !names.add(c.name)) continue;
          final List<String?> domains = <String?>[
            null,
            _registrableDomain(host),
            if ((c.domain ?? '').trim().isNotEmpty) c.domain!.trim(),
          ];
          for (final String? domain in domains) {
            try {
              await manager.deleteCookie(
                url: WebUri(url),
                name: c.name,
                path: c.path ?? '/',
                domain: domain,
              );
            } catch (e) {
              debugPrint('deleteCookie ${c.name} @$domain failed: $e');
            }
          }
        }
      } catch (e) {
        debugPrint('clearCookiesForUrls($url) failed: $e');
      }
    }
  }

  /// Windows：`Network.setCookie` 逐条写（含 HttpOnly），同样只写父域。
  Future<void> _writeCookiesViaCdp(
      InAppWebViewController c, String url, String cookie) async {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return;
    final List<String> domains = <String>[_registrableDomain(uri.host)];
    for (final String part in cookie.split(';')) {
      final int eq = part.indexOf('=');
      if (eq <= 0) continue;
      final String name = part.substring(0, eq).trim();
      final String value = part.substring(eq + 1).trim();
      if (name.isEmpty) continue;
      for (final String domain in domains) {
        try {
          await c.callDevToolsProtocolMethod(
            methodName: 'Network.setCookie',
            parameters: <String, dynamic>{
              'name': name,
              'value': value,
              'domain': domain,
              'path': '/',
              'httpOnly': false,
              'secure': uri.scheme == 'https',
            },
          );
        } catch (e) {
          debugPrint('setCookie(cdp) $name @$domain failed: $e');
        }
      }
    }
  }

  /// 读 cookie（**含 HttpOnly**）。
  ///
  /// 平台差异：
  ///   * Android/iOS/macOS：`CookieManager.instance().getCookies(url:)` 正常；
  ///   * Windows：fork 的 `WindowsCookieManager.getCookies` 会**直接崩**（0xC0000005，
  ///     故障模块 `flutter_inappwebview_windows_plugin.dll`，已在事件日志里确认）。
  ///     所以 Windows 改走插件自带的 `callDevToolsProtocolMethod('Network.getAllCookies')`
  ///     —— 同样是 WebView2 的 cookie store，能读到 HttpOnly，且不用开调试端口。
  @override
  Future<String> readCookies(String url) async {
    if (defaultTargetPlatform == TargetPlatform.windows) {
      final String? viaCdp = await _using<String>((InAppWebViewController c) async {
        return _readCookiesViaCdp(c, url);
      });
      return viaCdp ?? '';
    }
    try {
      final List<Cookie> cookies =
          await CookieManager.instance().getCookies(url: WebUri(url));
      if (cookies.isEmpty) return '';
      return cookies.map((Cookie c) => '${c.name}=${c.value}').join('; ');
    } catch (e) {
      debugPrint('readCookies failed: $e');
      return '';
    }
  }

  /// Windows：`Network.getAllCookies` → 按 host 过滤。
  Future<String> _readCookiesViaCdp(
      InAppWebViewController c, String url) async {
    try {
      final Object? raw = await c.callDevToolsProtocolMethod(
        methodName: 'Network.getAllCookies',
        parameters: <String, dynamic>{},
      );
      final Object? decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! Map) return '';
      final Object? cookies = decoded['cookies'];
      if (cookies is! List) return '';
      final String host = Uri.tryParse(url)?.host ?? '';
      final List<String> parts = <String>[];
      for (final Object? item in cookies) {
        if (item is! Map) continue;
        final Object? name = item['name'];
        final Object? value = item['value'];
        final Object? domain = item['domain'];
        if (name is! String || name.isEmpty) continue;
        if (host.isNotEmpty && domain is String && domain.isNotEmpty) {
          final String d = domain.startsWith('.') ? domain.substring(1) : domain;
          // 只要「发往这个 host」的 cookie（父域 + host-only）
          if (!(host == d || host.endsWith('.$d'))) continue;
        }
        parts.add('$name=${value is String ? value : ''}');
      }
      return parts.join('; ');
    } catch (e) {
      debugPrint('readCookies(cdp) failed: $e');
      return '';
    }
  }

  @override
  Future<void> dispose() async {
    await shutdown();
  }

  /// 真正把 WebView 交还给插件销毁。
  ///
  /// 为什么不能只把 `_controller` 置空：进程退出时插件的析构顺序是
  /// `WebViewEnvironment` 先释放、`CookieManager` 最后释放，于是后面那些
  /// `UserContentController`/`InAppWebView` 的析构会撞上已失效的环境，报
  /// `-2147019873 (invalid state)` 甚至带崩进程。
  /// 正确做法是**退出前主动、按序**销毁：停加载 → 销毁 controller → 摘掉 JS handler。
  Future<void> shutdown() async {
    WebHostRegistry.unregister(this);
    final InAppWebViewController? c = _controller;
    _controller = null;
    _pending.clear();
    if (c == null) return;
    try {
      await c.stopLoading();
    } catch (_) {
      // 已经在停止/销毁中
    }
    try {
      c.dispose();
    } catch (e) {
      debugPrint('controller.dispose failed: $e');
    }
  }

  /// `passport2.chaoxing.com` → `.chaoxing.com`（cookie 写到父域，全站共享）。
  static String _registrableDomain(String host) {
    final List<String> labels = host.split('.');
    if (labels.length <= 2) return host;
    return '.${labels.sublist(labels.length - 2).join('.')}';
  }
}
