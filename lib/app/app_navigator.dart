import 'package:flutter/material.dart';

/// 全局导航入口。
///
/// 为什么要有：`debug/` 里的控制面（VM service 扩展 `ext.cxapp.*`）要能让外部调试工具
/// 「打开某个页面」而不依赖 UI 点击；它拿不到页面自己的 `BuildContext`，
/// 只能通过挂在 `MaterialApp.navigatorKey` 上的这个 key 找到 [NavigatorState]。
class AppNavigator {
  AppNavigator._();

  static final GlobalKey<NavigatorState> key =
      GlobalKey<NavigatorState>(debugLabel: 'appNavigator');

  static NavigatorState? get state => key.currentState;

  /// 压一个页面；导航器还没起来时返回 null（不抛）。
  static Future<T?>? push<T>(Widget page) {
    final NavigatorState? nav = state;
    if (nav == null) return null;
    return nav.push<T>(MaterialPageRoute<T>(builder: (_) => page));
  }

  /// 回到栈底（外壳）。
  static void popToRoot() {
    state?.popUntil((Route<dynamic> r) => r.isFirst);
  }

  static int get stackDepth => 0; // 占位：需要时用 NavigatorObserver 统计
}