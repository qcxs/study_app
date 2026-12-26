/// 网页加载进度：Windows / Android 共用的归一化。
///
/// Windows `webview_flutter_windows` 只给 `LoadingState` 状态（无百分比）：
///   * `none` → 还没有文档，进度 0（不显示条）
///   * `loading` → 文档加载中，给一个小的起始进度
///   * `navigationCompleted` → **主文档已完成**（插件底层是 WebView2 的
///     `NavigationCompleted`，DOM 可用即触发，不等待慢字体 / 统计脚本），进度必须到 1
///
/// 之前宿主按 `name.contains('loaded') || name.contains('finish')` 判断，
/// 而插件枚举名是 `navigationCompleted`，永远匹配不上 → 进度条卡在 0.15 不消失。
double progressForWindowsLoadingStateName(String name) {
  final String n = name.toLowerCase();
  if (n.contains('navigationcompleted') ||
      n.contains('completed') ||
      n.contains('loaded') ||
      n.contains('finish')) {
    return 1.0;
  }
  if (n.contains('loading')) return 0.15;
  return 0.0;
}

/// 进度值归一化：夹到 0..1；Android 的 99% / 99.5% 视为已加载完成（1.0，进度条隐藏）。
double normalizeWebProgress(double value) {
  if (value.isNaN) return 0.0;
  final double v = value.clamp(0.0, 1.0).toDouble();
  return v >= 0.99 ? 1.0 : v;
}
