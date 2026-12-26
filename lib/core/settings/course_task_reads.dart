import 'dart:convert';

import 'package:study_app/core/settings/app_store.dart';

/// 课程动态任务的**本地已读记录**（按账号 + 课程 + 班级隔离）。
///
/// 对应官方 6.2.3 `StudentMissionFragment.H8` → `TaskRedCountDatabase`：
/// 点击未读任务时把 `read=1` 写进本地库（**只写本地，不调服务端接口**），
/// 之后 `M8` / `v8` 重算未读时以本地 read 为准。
///
/// 存储用 [AppStore] 的 kv（sembast）：键 `course.tasks.read.<scope>`，
/// 值为任务 id 的 JSON 数组（按加入顺序，最多保留最近 [maxIds] 个）。
class CourseTaskReads {
  CourseTaskReads({required this.scope, AppStore? store})
      : _store = store ?? AppStore.instance;

  /// 内存实现（测试用，不读写 AppStore）。
  CourseTaskReads.memory([this.scope = 'memory']) : _store = null;

  /// 作用域：通常 `'<账号 uid>:<courseId>:<clazzId>'`。
  final String scope;

  final AppStore? _store;
  final Set<String> _mem = <String>{};

  static const String keyPrefix = 'course.tasks.read.';
  static const int maxIds = 300;

  String get key => '$keyPrefix$scope';

  /// 读出已读任务 id 集合（返回副本）。
  Set<String> load() {
    final AppStore? store = _store;
    if (store == null) return Set<String>.of(_mem);
    final Set<String> out = <String>{};
    final String raw = store.getString(key, '');
    if (raw.isEmpty) return out;
    try {
      final Object? v = jsonDecode(raw);
      if (v is List) {
        for (final Object? e in v) {
          final String s = e is String ? e : '$e';
          if (s.isNotEmpty) out.add(s);
        }
      }
    } catch (_) {
      // 坏数据当空，不阻塞任务列表。
    }
    return out;
  }

  bool isRead(String id) => id.isNotEmpty && load().contains(id);

  /// 标记一条任务已读（幂等；id 为空或已读直接返回 false）。
  Future<bool> markRead(String id) async {
    if (id.isEmpty) return false;
    final Set<String> ids = load();
    if (!ids.add(id)) return false;
    if (ids.length > maxIds) {
      final List<String> keep =
          ids.toList(growable: false).sublist(ids.length - maxIds);
      ids
        ..clear()
        ..addAll(keep);
    }
    final AppStore? store = _store;
    if (store == null) {
      _mem
        ..clear()
        ..addAll(ids);
    } else {
      await store.set(key, jsonEncode(ids.toList()));
    }
    return true;
  }
}
