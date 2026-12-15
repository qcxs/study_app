import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:study_app/web/web_host_registry.dart';

/// 挂在 App 根部：拦截退出请求，先把 WebView 相关原生资源按序放掉。
///
/// 背景：Windows 上直接关窗时，插件的析构顺序是
/// `WebViewEnvironment` → … → `CookieManager`，而 `UserContentController` /
/// `InAppWebView` 的析构还要访问那个环境，于是刷出一串
/// `Error -2147019873（组或资源的状态不是执行请求操作的正确状态）`，
/// 严重时进程被带崩（`flutter run` 显示 `Lost connection to device.`）。
///
/// 这里在 `onExitRequested` 里先 `stopLoading` → `controller.dispose()`，
/// 等宿主清完再放行退出。
class WebViewExitGuard extends StatefulWidget {
  const WebViewExitGuard({super.key, required this.child});

  final Widget child;

  @override
  State<WebViewExitGuard> createState() => _WebViewExitGuardState();
}

class _WebViewExitGuardState extends State<WebViewExitGuard> {
  AppLifecycleListener? _listener;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(
      onExitRequested: () async {
        await WebHostRegistry.disposeAll();
        return ui.AppExitResponse.exit;
      },
    );
  }

  @override
  void dispose() {
    _listener?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}