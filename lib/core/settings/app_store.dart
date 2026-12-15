import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sembast/sembast_io.dart';

import 'package:study_app/core/settings/app_paths.dart';

/// 全 App 的持久化层：**sembast 单库**。
///
/// 设计考虑：
///   * sembast 是纯 Dart 的嵌入式 NoSQL，`databaseFactoryIo` 直接读写单文件，
///     不需要任何平台插件（Android/Windows/macOS/Linux 同一套代码）；
///   * 按 store 隔离：设置项（`kv`）、网页收藏（`favorites`）、会话（`session`）互不干扰，
///     不会因为一个字段写坏就把整份设置读不出来；
///   * 单条记录级写入（`record.put`），改一个 UA 档位不用重写整个文件。
///
/// 兼容性：对外仍是**同步读**（`get/getString/...`），因为 UI 里到处直接取值；
/// 启动时 `init()` 一次性把 `kv` 读进内存，写入时同时更新内存与库。
///
/// 旧数据：首次启动若发现上一版的 `settings.json`，会把里面的键导入 `kv` store，
/// 然后把文件改名为 `settings.json.migrated`（不删，便于回滚）。
class AppStore {
  AppStore._();

  static final AppStore instance = AppStore._();

  /// 数据库文件名（与旧的 settings.json 同目录）。
  static const String dbFileName = 'study_app.db';

  /// 设置项的 store 名。
  static const String kvStoreName = 'kv';

  Database? _db;
  bool _initialized = false;

  /// 内存镜像（同步读）。
  final Map<String, Object?> _cache = <String, Object?>{};

  final StoreRef<String, Object?> _kv =
      stringMapStoreFactory.store(kvStoreName);

  bool get initialized => _initialized;

  /// 是否真的落盘（false = 内存态，例如拿不到数据目录）。
  bool get persistent => _db != null;

  /// 数据库文件路径（内存态为 null）。
  String? get filePath => _db?.path;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    if (!await AppPaths.ensureDataDir()) return;
    final String? path = await AppPaths.filePath(dbFileName);
    if (path == null) return;
    try {
      _db = await databaseFactoryIo.openDatabase(path);
      final List<RecordSnapshot<String, Object?>> rows = await _kv.find(_db!);
      _cache.clear();
      for (final RecordSnapshot<String, Object?> r in rows) {
        _cache[r.key] = r.value;
      }
      _initialized = true;
    } catch (e) {
      debugPrint('AppStore.init failed: $e');
      _db = null;
    }
  }

  // ---------------------------------------------------------------------------
  // 读（同步）
  // ---------------------------------------------------------------------------
  T? get<T>(String key) {
    final Object? v = _cache[key];
    return v is T ? v : null;
  }

  String getString(String key, String fallback) => get<String>(key) ?? fallback;

  bool getBool(String key, bool fallback) => get<bool>(key) ?? fallback;

  int getInt(String key, int fallback) {
    final Object? v = _cache[key];
    if (v is int) return v;
    if (v is double) return v.toInt();
    if (v is String) return int.tryParse(v) ?? fallback;
    return fallback;
  }

  Map<String, Object?> snapshot() => Map<String, Object?>.unmodifiable(_cache);

  // ---------------------------------------------------------------------------
  // 写
  // ---------------------------------------------------------------------------
  Future<void> set(String key, Object? value) async {
    if (value == null) {
      _cache.remove(key);
      if (_db != null) {
        try {
          await _kv.record(key).delete(_db!);
        } catch (e) {
          debugPrint('AppStore.delete failed: $e');
        }
      }
      return;
    }
    _cache[key] = value;
    await _put(key, value);
  }

  Future<void> setAll(Map<String, Object?> values) async {
    for (final MapEntry<String, Object?> e in values.entries) {
      if (e.value == null) {
        _cache.remove(e.key);
      } else {
        _cache[e.key] = e.value;
      }
    }
    if (_db != null) {
      try {
        await _db!.transaction((Transaction txn) async {
          for (final MapEntry<String, Object?> e in values.entries) {
            final RecordRef<String, Object?> ref = _kv.record(e.key);
            if (e.value == null) {
              await ref.delete(txn);
            } else {
              await ref.put(txn, e.value);
            }
          }
        });
      } catch (e) {
        debugPrint('AppStore.setAll failed: $e');
      }
    }
  }

  Future<void> _put(String key, Object? value) async {
    final Database? db = _db;
    if (db == null) return;
    try {
      await _kv.record(key).put(db, value);
    } catch (e) {
      debugPrint('AppStore.put failed: $e');
    }
  }

  /// sembast 每次写都会落盘，这个方法只为兼容旧调用点。
  Future<void> flush() async {}

  Future<void> clear() async {
    _cache.clear();
    final Database? db = _db;
    if (db == null) return;
    try {
      await _kv.delete(db);
    } catch (e) {
      debugPrint('AppStore.clear failed: $e');
    }
  }

  /// 关库（测试/退出用）。
  Future<void> close() async {
    final Database? db = _db;
    _db = null;
    _initialized = false;
    if (db != null) {
      try {
        await db.close();
      } catch (_) {
        // 忽略
      }
    }
  }

  /// 把上一版 `settings.json` 里的键导进 `kv`（一次性）。
  ///
  /// 由 `AppSettings.load()` 调用一次；文件不存在时无操作。
  Future<void> migrateLegacyJson() async {
    if (_db == null) return;
    final String? jsonPath = await AppPaths.filePath('settings.json');
    if (jsonPath == null) return;
    final File file = File(jsonPath);
    if (!file.existsSync()) return;
    try {
      final Object? json = jsonDecode(file.readAsStringSync());
      if (json is Map) {
        final Map<String, Object?> migrated = <String, Object?>{};
        for (final MapEntry<Object?, Object?> e in json.entries) {
          final Object? k = e.key;
          if (k is String && e.value != null) {
            _cache[k] = e.value;
            migrated[k] = e.value;
          }
        }
        await setAll(migrated);
        debugPrint('AppStore: migrated ${migrated.length} keys from settings.json');
      }
      file.renameSync('$jsonPath.migrated');
    } catch (e) {
      debugPrint('AppStore.migrateLegacyJson failed: $e');
    }
  }
}