import 'dart:io' show Directory, File, FileSystemEntity, FileSystemException, Platform;

import 'package:file/file.dart' as pkg;
import 'package:file/local.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import 'package:study_app/core/settings/app_paths.dart';

/// 图片磁盘缓存：**使用成熟依赖**，不自行实现下载/落盘/淘汰。
///
/// [flutter_cache_manager] 负责存储/元数据/淘汰与并发去重，
/// [cached_network_image] 负责 widget 层与内存 ImageCache 的联动。
///
/// 依赖：`flutter_cache_manager` + `cached_network_image`（见 `pubspec.yaml`）。
///
/// 平台差异（决定 Windows 上能不能用）：
///   * Android / iOS / macOS：元数据走 sqflite（`CacheObjectProvider`，插件原生支持）；
///   * **Windows / Linux：默认就是 `JsonCacheInfoRepository`**（JSON 文件），
///     不需要 sqflite，也不需要 `sqflite_common_ffi`。
///     这是 3.4.x 的行为，升级前重新确认 `_config_io.dart` 的 `_createRepo`。
///
/// 存储位置：默认落在系统临时目录（会被系统清理、"清理垃圾"误删）。
/// 这里使用项目数据目录（`AppPaths` 里的 `imgcache`），与
/// `cx_session.json`、课程缓存放在一起，卸载/清理能一起走。
class CxImageCache {
  CxImageCache._();

  /// 缓存目录名（同时是 flutter_cache_manager 的 `cacheKey`）。
  static const String cacheKey = 'imgcache';

  /// 多久算过期（过期后**先用旧图**、后台再取新的，即 stale-while-revalidate）。
  static const Duration stalePeriod = Duration(days: 7);

  /// 最多保留多少个对象（课程封面约 3–10KB/张，800 张 ≈ 8MB 上限）。
  static const int maxObjects = 800;

  /// 测试开关：关掉后 `CxImage` 直接显示 fallback，不发任何请求。
  static bool networkEnabled = true;

  static const LocalFileSystem _fs = LocalFileSystem();

  static CacheManager? _manager;

  /// 启动时调用一次（`main()` 里，`runApp` 之前）。
  ///
  /// 做两件默认实现做不到的事：
  ///   1. 缓存文件落到 App 数据目录（默认是系统临时目录）；
  ///   2. 元数据（`meta.json`）也放同一目录 —— 否则
  ///      `JsonCacheInfoRepository` 会去问 path_provider 的
  ///      `getApplicationSupportDirectory()`，那既不在我们的清理范围、
  ///      测试环境里也没有实现。
  ///
  /// 拿不到数据目录时保留默认行为（图片照样能显示，只是位置在临时目录）。
  static Future<void> init() async {
    final String? dir = await AppPaths.filePath(cacheKey);
    final FileSystem fs = _DataDirFileSystem(cacheKey);
    if (dir == null) {
      _manager = CacheManager(
        Config(
          cacheKey,
          stalePeriod: stalePeriod,
          maxNrOfCacheObjects: maxObjects,
          fileSystem: fs,
        ),
      );
      return;
    }
    _manager = CacheManager(
      Config(
        cacheKey,
        stalePeriod: stalePeriod,
        maxNrOfCacheObjects: maxObjects,
        repo: JsonCacheInfoRepository(
            path: '$dir${Platform.pathSeparator}meta.json'),
        fileSystem: fs,
      ),
    );
  }

  /// 全 App 共用一个管理器：同一个 key → 文件与元数据共用，不会重复下载。
  ///
  /// 没调 [init] 时按默认配置构造（临时目录 + path_provider 的元数据目录），
  /// 保证图片不会因为漏了初始化就完全不显示。
  static CacheManager get manager => _manager ??= CacheManager(
        Config(
          cacheKey,
          stalePeriod: stalePeriod,
          maxNrOfCacheObjects: maxObjects,
          fileSystem: _DataDirFileSystem(cacheKey),
        ),
      );

  /// 清空磁盘缓存（设置页「清空图片缓存」用）。
  static Future<void> clear() async {
    await manager.emptyCache();
  }

  /// 缓存占用（设置页显示 / 测试断言用）。
  static Future<({int files, int bytes})> stats() async {
    final Directory? dir = await _DataDirFileSystem(cacheKey).resolveOrNull();
    if (dir == null || !dir.existsSync()) {
      return (files: 0, bytes: 0);
    }
    int files = 0;
    int bytes = 0;
    await for (final FileSystemEntity e in dir.list(followLinks: false)) {
      if (e is! File) continue;
      files++;
      try {
        bytes += await e.length();
      } on FileSystemException {
        // 正在被写/删的文件跳过：统计不需要精确到字节
      }
    }
    return (files: files, bytes: bytes);
  }

  /// 缓存目录绝对路径（测试/调试用）。
  static Future<String?> directoryPath() async =>
      (await _DataDirFileSystem(cacheKey).resolveOrNull())?.path;
}

/// 把 flutter_cache_manager 的文件落点从「系统临时目录」搬到 App 数据目录。
///
/// 只做路径解析，**其余全部交给 flutter_cache_manager**
/// （命名、TTL、LRU 淘汰、元数据、并发去重都是它的事）。
class _DataDirFileSystem implements FileSystem {
  _DataDirFileSystem(this._key);

  final String _key;
  Future<Directory?>? _dir;

  Future<Directory?> resolveOrNull() => _dir ??= _resolve();

  Future<Directory?> _resolve() async {
    final String? path = await AppPaths.filePath(_key);
    if (path == null || path.isEmpty) return null;
    try {
      final Directory dir = Directory(path);
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return dir;
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<pkg.File> createFile(String name) async {
    final Directory? dir = await resolveOrNull();
    // 数据目录不可用（极端情况）时回落系统临时目录，别让图片直接不显示
    final String base = dir?.path ??
        '${Directory.systemTemp.path}${Platform.pathSeparator}$_key';
    if (dir == null) {
      Directory(base).createSync(recursive: true);
    }
    return CxImageCache._fs.file('$base${Platform.pathSeparator}$name');
  }
}
