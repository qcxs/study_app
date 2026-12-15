import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:study_app/core/platform/native_channel.dart';

/// 应用数据目录（**零依赖**实现，不引 path_provider）。
///
/// 为什么自己算：本项目坚持「能不加依赖就不加」，而 path_provider 只为拿一个
/// 目录就要带一整套平台实现。各平台约定：
///
/// | 平台 | 目录 |
/// |---|---|
/// | Android | `Context.getFilesDir()`（经 `cx/native` 通道，App 私有） |
/// | Windows | `%APPDATA%\study_app` |
/// | macOS | `~/Library/Application Support/study_app` |
/// | Linux | `$XDG_DATA_HOME/study_app` 或 `~/.local/share/study_app` |
/// | Web | 无（返回空串，调用方退化为内存） |
///
/// 拿不到（通道未实现 / 环境变量缺失）时返回空串，**不抛异常**：
/// 持久化失败的代价只是「重启后设置回到默认」，不该让 App 起不来。
class AppPaths {
  AppPaths._();

  static const String appDirName = 'study_app';

  static String? _cached;

  static String? _override;

  /// 测试用：强制指定数据目录（传 null 恢复自动判定）。
  @visibleForTesting
  static void debugSetDataDir(String? dir) {
    _override = dir;
    _cached = null;
  }

  /// 数据目录的绝对路径；空串表示当前平台没有可用目录。
  static Future<String> dataDir() async {
    final String? override = _override;
    if (override != null) return override;
    final String? cached = _cached;
    if (cached != null) return cached;

    String dir = '';
    if (!kIsWeb) {
      switch (defaultTargetPlatform) {
        case TargetPlatform.android:
          // 与 Account（cx_session.json）用同一个私有目录，便于一起备份/清理。
          final String files = await NativeChannel.filesDir();
          dir = files.isEmpty ? '' : files;
        case TargetPlatform.windows:
          final String appData = Platform.environment['APPDATA'] ?? '';
          dir = appData.isEmpty ? '' : '$appData${Platform.pathSeparator}$appDirName';
        case TargetPlatform.macOS:
          final String home = Platform.environment['HOME'] ?? '';
          dir = home.isEmpty
              ? ''
              : '$home/Library/Application Support/$appDirName';
        case TargetPlatform.linux:
          final String xdg = Platform.environment['XDG_DATA_HOME'] ?? '';
          if (xdg.isNotEmpty) {
            dir = '$xdg/$appDirName';
          } else {
            final String home = Platform.environment['HOME'] ?? '';
            dir = home.isEmpty ? '' : '$home/.local/share/$appDirName';
          }
        case TargetPlatform.fuchsia:
        case TargetPlatform.iOS:
          // iOS 需要一个可写的 Documents 路径，当前没有通道，先留空（内存态）。
          dir = '';
      }
    }
    _cached = dir;
    return dir;
  }

  /// 目录下某个文件的完整路径；目录不可用时返回 null。
  static Future<String?> filePath(String name) async {
    final String dir = await dataDir();
    if (dir.isEmpty) return null;
    return '$dir${Platform.pathSeparator}$name';
  }

  /// 确保目录存在（失败返回 false）。
  static Future<bool> ensureDataDir() async {
    final String dir = await dataDir();
    if (dir.isEmpty) return false;
    try {
      final Directory d = Directory(dir);
      if (!d.existsSync()) d.createSync(recursive: true);
      return true;
    } catch (e) {
      debugPrint('AppPaths.ensureDataDir failed: $e');
      return false;
    }
  }
}