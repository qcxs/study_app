import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:study_app/core/platform/native_channel.dart';
import 'package:study_app/core/settings/app_paths.dart';

/// `cx_session.json`（只存一条 cookie 的镜像）的读写。
///
/// 新数据在 `AppStore` 的 `account.list` / `account.active`；这个文件只作兼容层：
/// 首次启动迁移成第一个账号，并继续镜像当前会话给旧脚本/外部工具。
class AccountStorage {
  AccountStorage._();

  static Future<File?> _file() async {
    // Android 用原生私有目录（cx/native）；桌面用 AppPaths（%APPDATA%\study_app 等）。
    final String dir = NativeChannel.supported
        ? await NativeChannel.filesDir()
        : await AppPaths.dataDir();
    if (dir.isEmpty) return null;
    try {
      final Directory d = Directory(dir);
      if (!d.existsSync()) d.createSync(recursive: true);
    } catch (_) {
      return null;
    }
    return File('$dir${Platform.pathSeparator}cx_session.json');
  }

  /// 读旧会话的 cookie；文件不存在 / 格式不对返回 null。
  static Future<String?> readLegacyCookie() async {
    final File? f = await _file();
    if (f == null || !f.existsSync()) return null;
    try {
      final Object? obj = jsonDecode(f.readAsStringSync());
      if (obj is! Map) return null;
      final String cookie = '${obj['cookie'] ?? ''}'.trim();
      return cookie.isEmpty ? null : cookie;
    } catch (e) {
      debugPrint('AccountStorage.readLegacyCookie failed: $e');
      return null;
    }
  }

  /// 只镜像**当前账号**的 cookie（旧格式）；cookie 为空时删掉旧文件。
  static Future<void> mirrorLegacy(String cookie) async {
    try {
      final File? f = await _file();
      if (f == null) return;
      if (cookie.isEmpty) {
        if (f.existsSync()) f.deleteSync();
        return;
      }
      f.writeAsStringSync(jsonEncode(<String, Object?>{
        'cookie': cookie,
        'savedAt': DateTime.now().toIso8601String(),
      }));
    } catch (e) {
      debugPrint('AccountStorage.mirrorLegacy failed: $e');
    }
  }
}
