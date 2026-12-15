import 'package:flutter/widgets.dart';

/// 屏幕方向与宽度档位判定（600 / 900 两个断点）。
///
/// 全项目只认这三个语义，避免各处自己写 `width > 800`：
///   * [isPortrait]  —— 竖屏（宽 < 600 或高 >= 宽）：底栏导航、单列内容
///   * [isWide]      —— 宽屏（横屏且宽 >= 900）：侧栏导航、双栏内容
///   * 中间档（600..899 的横屏/平板竖屏）—— 侧栏导航 + 单列内容
///
/// 用「宽高比」而不是纯 `width` 判断，是为了让「竖着拿的平板」不会冒出
/// 侧栏 + 宽屏布局这种矛盾组合。
extension ScreenSizeExt on Size {
  /// 竖屏：宽度 < 600 或高度 >= 宽度。
  bool get isPortrait => width < 600 || height >= width;

  /// 横屏（宽屏）。
  bool get isLandscape => !isPortrait;

  /// 宽屏双栏布局判定：横屏且足够宽（>= 900）。
  bool get isWide => isLandscape && width >= 900;

  /// 窄档：宽度 < 600（手机竖屏、桌面窄窗口）。
  bool get isCompact => width < 600;
}

/// 在 BuildContext 上取判定结果（MediaQuery 变化时会自动重建）。
extension ScreenSizeContext on BuildContext {
  Size get screenSize => MediaQuery.sizeOf(this);

  bool get isPortrait => screenSize.isPortrait;

  bool get isWide => screenSize.isWide;

  /// 侧栏导航判定：非竖屏即用侧栏。
  bool get useSideNav => !screenSize.isPortrait;
}