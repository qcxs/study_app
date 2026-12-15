import 'package:flutter/foundation.dart';

/// WebView 宿主的关闭钩子表（**不依赖具体宿主类型**，避免循环 import）。
///
/// 用途：进程退出前先把所有 WebView 按序关掉，再让 App 退出。
class WebHostRegistry {
  WebHostRegistry._();

  static final Map<Object, Future<void> Function()> _closers =
      <Object, Future<void> Function()>{};

  /// 注册一个宿主的关闭函数（[token] 用宿主自身即可）。
  static void register(Object token, Future<void> Function() closer) {
    _closers[token] = closer;
  }

  static void unregister(Object token) {
    _closers.remove(token);
  }

  /// 依次执行并清空。
  static Future<void> disposeAll() async {
    final List<Future<void> Function()> closers = _closers.values.toList();
    _closers.clear();
    for (final Future<void> Function() close in closers) {
      try {
        await close();
      } catch (e) {
        debugPrint('WebHostRegistry close failed: $e');
      }
    }
  }
}