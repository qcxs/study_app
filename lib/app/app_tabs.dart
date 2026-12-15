import 'package:flutter/foundation.dart';

/// 外壳 tab 的全局状态（唯一真源）。
///
/// 只有两个 tab：**课程 / 我的**（网页按需压新页面打开，设置并进「我的」）。
/// `AppShell` 只订阅它；`debug/` 的控制面可以按名字/序号切 tab，
/// 外部调试工具无需点击 UI 也能切换页面。
class AppTabs {
  AppTabs._();

  /// 课程列表 / 课程详情入口。
  static const int courses = 0;

  /// 我的：登录 + 账号 + 设置。
  static const int profile = 1;

  static const List<String> labels = <String>['课程', '我的'];

  static final ValueNotifier<int> index = ValueNotifier<int>(courses);

  /// 按序号或中文名选中；成功返回 true。
  static bool select(Object? target) {
    final int? i = _resolve(target);
    if (i == null) return false;
    index.value = i;
    return true;
  }

  static void selectCourses() => index.value = courses;

  static void selectProfile() => index.value = profile;

  /// 冷启动落点：没登录先去「我的」（登录入口在那儿），登录了直接看课程。
  static void applyStartIndex({required bool loggedIn}) {
    index.value = loggedIn ? courses : profile;
  }

  static int? _resolve(Object? target) {
    if (target == null) return null;
    if (target is int) return (target >= 0 && target < labels.length) ? target : null;
    final String s = '$target'.trim();
    if (s.isEmpty) return null;
    final int? asInt = int.tryParse(s);
    if (asInt != null) return (asInt >= 0 && asInt < labels.length) ? asInt : null;
    final int byName = labels.indexOf(s);
    return byName >= 0 ? byName : null;
  }

  static String get label => labels[index.value.clamp(0, labels.length - 1)];
}
