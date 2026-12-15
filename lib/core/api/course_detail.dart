import 'package:flutter/foundation.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/net/cx_client.dart';
import 'package:study_app/core/net/cx_http.dart';

/// 班级详情（`mobilelearn.chaoxing.com/v2/apis/class/getClassDetail`）。
///
/// 课程列表接口只给**教师名字**（`teacherfactor`），没有 puid、也没有头像；
/// 这个接口才有，返回：
/// ```json
/// {"result":1,"data":{"studentcount":68,"name":"算法分析与设计-0001A",
///   "creatoruserid":"46088544",
///   "course":{"data":[{"imageurl":"https://p.ananas.chaoxing.com/star3/origin/xxx.jpg",
///                      "name":"算法分析与设计","id":262422498}]},
///   "courseid":262422498}}
/// ```
/// `creatoruserid` 就是**授课教师的 puid**，头像 = `photo.chaoxing.com/p/<puid>_120`
@immutable
class CourseClassDetail {
  const CourseClassDetail({
    required this.clazzId,
    this.teacherPuid = '',
    this.studentCount = 0,
    this.className = '',
    this.coverUrl = '',
    this.fetchedAt = 0,
  });

  final int clazzId;

  /// 教师 puid（建课人）。空串表示接口没给。
  final String teacherPuid;

  final int studentCount;
  final String className;
  final String coverUrl;
  final int fetchedAt;

  bool get hasTeacher => teacherPuid.isNotEmpty;

  /// 教师头像地址（没有 puid 返回空串）。
  String get teacherAvatar =>
      teacherPuid.isEmpty ? '' : CourseDetailService.avatarUrlFor(teacherPuid);

  static const CourseClassDetail none = CourseClassDetail(clazzId: 0);
}

/// 班级详情的取数 + 缓存 + 限流。
///
/// 为什么限流：课程 tab 一次能出 100+ 张卡片，每张都要详情的话并发会很难看。
/// 这里用一个 3 并发的信号量 + 按 clazzId 去重，卡片滚到才发请求。
class CourseDetailService extends ChangeNotifier {
  CourseDetailService._();

  static final CourseDetailService instance = CourseDetailService._();

  static const CxClient _client =
      CxClient(referer: 'https://mooc1.chaoxing.com/');

  /// 头像/图片都要 Referer（`p.ananas` 裸请求 403）。
  static const Map<String, String> imageHeaders = <String, String>{
    'Referer': 'https://i.chaoxing.com/',
  };

  /// 头像地址：`photo.chaoxing.com/p/<puid>_<size>`（与 PC 客户端 `pic` 同源）。
  static String avatarUrlFor(String puid, {int size = 120}) =>
      puid.isEmpty ? '' : 'https://photo.chaoxing.com/p/${puid}_$size';

  static const int maxConcurrent = 3;

  /// 最近一次失败的原始响应（排查用；正常为 null）。
  static String? lastFailureBody;


  final Map<int, CourseClassDetail> _cache = <int, CourseClassDetail>{};
  final Set<int> _inflight = <int>{};
  int _active = 0;

  CourseClassDetail? of(int clazzId) => _cache[clazzId];

  int get cachedCount => _cache.length;

  static Uri detailUri(CourseIdentity item) => Uri.parse(
        'https://mobilelearn.chaoxing.com/v2/apis/class/getClassDetail'
        '?fid=${item.schoolId}&courseId=${item.courseId}&classId=${item.clazzId}',
      );

  /// 解析 `getClassDetail` 响应（纯函数）。
  static CourseClassDetail? parse(String body, {required int clazzId}) {
    final Map<String, Object?>? json = CxHttp.asMap(body);
    if (json == null || CxHttp.intOf(json['result']) != 1) return null;
    final Object? data = json['data'];
    if (data is! Map) return null;
    String cover = '';
    final Object? course = data['course'];
    if (course is Map && course['data'] is List) {
      final List<Object?> l = course['data']! as List;
      if (l.isNotEmpty && l.first is Map) {
        cover = CxHttp.str((l.first! as Map)['imageurl']);
      }
    }
    return CourseClassDetail(
      clazzId: clazzId,
      teacherPuid: CxHttp.str(data['creatoruserid']),
      studentCount: CxHttp.intOf(data['studentcount']),
      className: CxHttp.str(data['name']),
      coverUrl: cover,
      fetchedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 保证某门课的详情已取过（去重 + 限流）。返回详情，失败返回 null。
  Future<CourseClassDetail?> ensure(
    CourseIdentity item, {
    TextGet? get,
    String? cookie,
    bool force = false,
  }) async {
    final int id = item.clazzId;
    if (!force) {
      final CourseClassDetail? hit = _cache[id];
      if (hit != null) return hit;
    }
    if (_inflight.contains(id)) return _cache[id];
    _inflight.add(id);
    try {
      // 简单信号量：满了就等 80ms 再看
      for (int i = 0; i < 60 && _active >= maxConcurrent; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      _active++;
      try {
        // cookie 由 [CxClient] 默认取当前登录态；漏了会回登录页（200 的 HTML），
        // 解析就拿不到 data。
        final CxResult r =
            await _client.text(detailUri(item), cookie: cookie, get: get);
        final String? body = r.body;
        final CourseClassDetail? d = body == null
            ? null
            : parse(body, clazzId: id);
        if (d != null) {
          _cache[id] = d;
          lastFailureBody = null;
          notifyListeners();
        } else {
          lastFailureBody = body;
          // 排查用：接口挂了/返回失败时不缓存，但要能在 flutter run 日志里看见
          debugPrint('CourseDetailService: ${item.clazzId} 详情失败'
              '（${body == null ? '无响应' : '解析失败'}，fid=${item.schoolId}）'
              '${body == null ? '' : ' body=${body.length > 220 ? body.substring(0, 220) : body}'}');
        }
        return d;
      } finally {
        _active--;
      }
    } finally {
      _inflight.remove(id);
    }
  }

  @visibleForTesting
  void debugReset() {
    _cache.clear();
    _inflight.clear();
    _active = 0;
  }
}
