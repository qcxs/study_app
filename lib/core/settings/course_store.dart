import 'package:study_app/core/settings/app_store.dart';

/// 课程列表的**落盘缓存**（只存字符串 + 时间戳，不依赖 course_api，避免循环 import）。
///
/// 为什么单独一层：`CourseService` 负责请求与解析，`CourseCacheStore` 只负责
/// 「上次抓到的原始 JSON + 抓的时间」。这样课程 tab 冷启动能**先出内容**，
/// 再去增量刷新（见 `CourseService.fetch`）。
///
/// 多账号：缓存键带 uid 后缀（`course.list.<uid>`），切号不会看到上一个账号的课。
/// uid 为空时退回旧键（未登录 / 测试）。
class CourseCacheStore {
  CourseCacheStore._();

  /// 存 `CourseListResult.encode()` 的原文。
  static const String keyBlob = 'course.list';

  /// 存 `fetchedAt`（毫秒）。
  static const String keyAt = 'course.list.at';

  static String _blobKey(String uid) => uid.isEmpty ? keyBlob : '$keyBlob.$uid';

  static String _atKey(String uid) => uid.isEmpty ? keyAt : '$keyAt.$uid';

  /// 清掉某个账号的列表缓存（退出登录 / 换号时调用）。
  static Future<void> clear(String uid) async {
    await AppStore.instance.setAll(<String, Object?>{
      _blobKey(uid): null,
      _atKey(uid): null,
    });
  }

  static String readBlob(String uid) =>
      AppStore.instance.getString(_blobKey(uid), '');

  static int readAt(String uid) => AppStore.instance.getInt(_atKey(uid), 0);

  static Future<void> write(String uid, String blob, int atMs) async {
    await AppStore.instance.setAll(<String, Object?>{
      _blobKey(uid): blob,
      _atKey(uid): atMs,
    });
  }
}
