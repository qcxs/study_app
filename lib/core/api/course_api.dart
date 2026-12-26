import 'package:flutter/foundation.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/model/course.dart';
import 'package:study_app/core/net/cx_client.dart';
import 'package:study_app/core/net/cx_http.dart';
import 'package:study_app/core/settings/course_store.dart';

export 'package:study_app/core/model/course.dart';

/// 课程接口。
class CourseService {
  CourseService._();

  static const CxClient _client =
      CxClient(referer: 'https://i.chaoxing.com/');

  /// 最近一次抓取结果（调试探针用；UI 也会拿返回值，不依赖它）。
  static CourseListResult? lastResult;

  /// 图片要带的 Referer：`p.ananas.chaoxing.com` 裸请求回 403，
  /// 带这个头才是 200。
  static const Map<String, String> imageHeaders = <String, String>{
    'Referer': 'https://i.chaoxing.com/',
  };

  /// 已解析过的课程入口（classId → links），进程内缓存。
  static final Map<int, CourseLinks> _linksCache = <int, CourseLinks>{};

  static CourseLinks? cachedLinks(int clazzId) => _linksCache[clazzId];

  /// 课程列表（APK 口径，7.0.6 `MyCourseFragment` → `pi0.B()`）。
  ///
  /// `getTchClazzType=1&needSection=1` 让服务端**同时下发我教的课**：
  /// 学生条目走 `content.course.data[0]`，教师条目走 `key=tea_<courseId>` +
  /// `content.dtype=Course` + `content.clazz[]`（见 [parse]）。
  /// 网页版那套 `course/phone/courselistdata?...&type=` 是 H5 自己拉的 HTML，不用。
  static Uri listUri() => Uri.parse(
      'https://mooc1-api.chaoxing.com/mycourse/backclazzdata'
      '?view=json&getTchClazzType=1&mcode=&needSection=1');

  /// 上次抓到的课程列表（同步读盘；没有缓存返回 null）。
  ///
  /// 课程 tab 冷启动先拿它出内容，再决定要不要打网络（见 [fetch]）。
  static CourseListResult? cached() {
    final String uid = Account.instance.uid;
    final CourseListResult? r = CourseListResult.decode(CourseCacheStore.readBlob(uid));
    if (r == null || r.isEmpty) return null;
    final int at = CourseCacheStore.readAt(uid);
    return at > 0 ? r.copyWith(fetchedAt: at) : r;
  }

  /// 拉课程列表。
  ///
  /// 行为：
  ///   * 有缓存且**未过期**（[CourseListResult.freshFor]）→ 直接返回缓存，不打网络；
  ///   * [force] = true（下拉刷新）→ 必打网络；
  ///   * 打到网络 → 与缓存做 [CourseListResult.diff]，把差异挂在结果上并落盘；
  ///   * 网络失败但手里有缓存 → **保留列表**，只把错误挂上去（别让界面从有变无）。
  static Future<CourseListResult> fetch({
    TextGet? get,
    String? cookie,
    bool force = false,
  }) async {
    final CourseListResult? prev = cached();
    if (!force && prev != null && !prev.isStale) {
      lastResult = prev;
      return prev;
    }

    final int now = DateTime.now().millisecondsSinceEpoch;
    final CxResult r =
        await _client.text(listUri(), cookie: cookie, get: get);
    if (!r.ok) {
      final String msg = r.errorWith('网络错误（接口无响应）');
      if (prev != null) {
        final CourseListResult keep = prev.copyWith(error: msg, fromCache: true);
        lastResult = keep;
        return keep;
      }
      final CourseListResult failed = CourseListResult(error: msg, fetchedAt: now);
      lastResult = failed;
      return failed;
    }
    final CourseListResult parsed = parse(r.body!, fetchedAt: now);
    final CourseListResult withDiff =
        parsed.copyWith(changes: parsed.diff(prev), fromCache: false);
    if (parsed.ok && parsed.isNotEmpty) {
      await CourseCacheStore.write(Account.instance.uid, withDiff.encode(), now);
    }
    lastResult = withDiff;
    return withDiff;
  }

  /// 清掉列表缓存（退出登录 / 换号时用）。
  static Future<void> clearCache({String? uid}) async {
    await CourseCacheStore.clear(uid ?? Account.instance.uid);
    _linksCache.clear();
  }

  /// 解析 `backclazzdata` 的响应体（纯函数，便于单测）。
  static CourseListResult parse(String body, {int fetchedAt = 0}) {
    final Map<String, Object?>? json = CxHttp.asMap(body);
    if (json == null) {
      return CourseListResult(error: '响应不是 JSON', fetchedAt: fetchedAt);
    }
    if (CxHttp.intOf(json['result']) != 1) {
      final String msg = CxHttp.str(json['msg']);
      return CourseListResult(
        error: msg.isEmpty ? '接口返回失败（result≠1）' : msg,
        fetchedAt: fetchedAt,
      );
    }
    final Object? rawList = json['channelList'];
    if (rawList is! List) {
      return CourseListResult(error: '响应缺少 channelList', fetchedAt: fetchedAt);
    }

    final List<CourseItem> courses = <CourseItem>[];
    final List<CourseItem> teaching = <CourseItem>[];
    final List<String> folders = <String>[];
    // 文件夹关系：文件夹条目自己带 `content.cfid`，课程条目靠**频道级 `cfid`** 指向它
    final Map<int, String> folderByCfid = <int, String>{};

    for (final Object? raw in rawList) {
      if (raw is! Map) continue;
      final Object? contentRaw = raw['content'];
      if (contentRaw is! Map) continue;
      final Map<Object?, Object?> content = contentRaw;

      final String folderName = CxHttp.str(content['folderName']);
      final Object? courseRaw = content['course'];
      if (courseRaw is! Map) {
        // 教师条目：没有 `content.course`，课程本体直接摊在 content 上
        // （key=`tea_<courseId>`、dtype=Course、clazz[] 是班级表）
        final CourseItem? t = _teachingOf(raw, content);
        if (t != null) {
          teaching.add(t);
        } else if (folderName.isNotEmpty) {
          final int cfid = CxHttp.intOf(content['cfid']);
          if (cfid != 0) folderByCfid[cfid] = folderName;
          if (!folders.contains(folderName)) folders.add(folderName);
        }
        continue;
      }

      // 课程：course.data[0] 才是课程本体，content 里是"班级"字段
      final Object? dataRaw = courseRaw['data'];
      if (dataRaw is! List || dataRaw.isEmpty) continue;
      final Object? first = dataRaw.first;
      if (first is! Map) continue;

      final int clazzId = CxHttp.intOf(content['id']);
      final int courseId = CxHttp.intOf(first['id']);
      if (clazzId == 0 && courseId == 0) continue;

      final int channelCfid = CxHttp.intOf(raw['cfid']);
      courses.add(CourseItem(
        clazzId: clazzId,
        courseId: courseId,
        courseName: CxHttp.str(first['name']),
        className: CxHttp.str(content['name']),
        teacher: CxHttp.str(first['teacherfactor']),
        school: CxHttp.str(first['schools']),
        coverUrl: CxHttp.str(first['imageurl']),
        folderName: folderByCfid[channelCfid] ?? '',
        personId: CxHttp.str(content['cpi']),
        schoolId: CxHttp.str(first['belongSchoolId']),
        beginDate: CxHttp.str(content['beginDate']),
        endDate: CxHttp.str(content['endDate']),
        studentCount: CxHttp.intOf(content['studentcount']),
        isStart: content.containsKey('isstart')
            ? CxHttp.boolOf(content['isstart'])
            : true,
      ));
    }

    return CourseListResult(
      courses: courses,
      teaching: teaching,
      folders: folders,
      fetchedAt: fetchedAt,
    );
  }

  /// 从一条 `channelList` 里抽「我教的课」；不是教师条目返回 null。
  ///
  /// APK 7.0.6 的真实形态（`backclazzdata?...getTchClazzType=1`）：
  /// ```json
  /// {"cfid":-1,"key":"tea_930000011",
  ///  "content":{"dtype":"Course","name":"示例课程","id":930000011,"roletype":1,
  ///   "teacherfactor":"示例教师","cpi":910000011,
  ///   "imageurl":"https://p.ananas.chaoxing.com/star3/origin/….png",
  ///   "clazz":[{"clazzId":920000011,"clazzName":"示例班级","clazzStudentCount":1}]}}
  /// ```
  /// 注意 `content.id` 是**课程 id**（学生条目那层是班级 id），班级在 `clazz[]` 里。
  static CourseItem? _teachingOf(Object rawChannel, Map<Object?, Object?> content) {
    final String dtype = CxHttp.str(content['dtype']);
    final String key = rawChannel is Map ? CxHttp.str(rawChannel['key']) : '';
    final int courseId = CxHttp.intOf(content['id']);
    if (courseId == 0) return null;
    if (dtype != 'Course' && !key.startsWith('tea_')) return null;

    final Object? clazzRaw = content['clazz'];
    final Map<Object?, Object?> clazz = (clazzRaw is List &&
            clazzRaw.isNotEmpty &&
            clazzRaw.first is Map)
        ? clazzRaw.first as Map<Object?, Object?>
        : const <Object?, Object?>{};
    final int clazzId = CxHttp.intOf(clazz['clazzId']);
    final String personId = CxHttp.str(content['cpi']);
    return CourseItem(
      clazzId: clazzId,
      courseId: courseId,
      courseName: CxHttp.str(content['name']),
      className: CxHttp.str(clazz['clazzName']),
      teacher: CxHttp.str(content['teacherfactor']),
      coverUrl: CxHttp.str(content['imageurl']),
      personId: personId,
      schoolId: CxHttp.str(content['belongSchoolId']),
      studentCount: CxHttp.intOf(clazz['clazzStudentCount']),
      isTeaching: true,
      // 教师课列表页（官方手机版点课程后先选班级），H5 入口，不是数据来源
      openUrl: 'https://mooc1.chaoxing.com/course/phone/tchclazzlist'
          '?courseId=$courseId&cpi=$personId',
    );
  }

  /// 解析课程首页 HTML 里的 `enc` / `openc`（两个 32 位 hex）。
  ///
  /// 例外说明：这两个 token 只在下发的页面 HTML 里（APK 的课程内容走 native，
  /// 不需要它们），本项目课程内容是 H5，所以这一处必须从页面取。
  @visibleForTesting
  static ({String enc, String openc}) parseTokens(String html) {
    String find(String key) {
      final RegExpMatch? m =
          RegExp('$key=([0-9a-fA-F]{32})').firstMatch(html);
      return m?.group(1) ?? '';
    }

    return (enc: find('enc'), openc: find('openc'));
  }

  /// 拿某门课的入口链接（作业/考试/资料…）。
  ///
  /// 做法：GET 一次课程首页（`visit/stucoursemiddle`，会自动 302 到
  /// `mooc-ans/mycourse/studentcourse`），从返回的 HTML 里取 `enc`+`openc`，
  /// 再拼各入口。结果按 classId 缓存，重复点不再发请求。
  static Future<({CourseLinks? links, String? error})> resolveLinks(
    CourseIdentity item, {
    TextGet? get,
    String? cookie,
    bool force = false,
  }) async {
    final CourseLinks? cached = _linksCache[item.clazzId];
    if (!force && cached != null && cached.valid) {
      return (links: cached, error: null);
    }
    final Uri uri = Uri.parse(
        'https://mooc1.chaoxing.com/visit/stucoursemiddle'
        '?courseid=${item.courseId}&clazzid=${item.clazzId}'
        '&personid=${item.personId}&userId=${Account.instance.uid}');
    final CxResult r = await _client.text(uri, cookie: cookie, get: get);
    if (!r.ok) {
      return (
        links: null,
        error: r.errorWith('网络错误（课程首页无响应）')
      );
    }
    final ({String enc, String openc}) tokens = parseTokens(r.body!);
    if (tokens.enc.isEmpty || tokens.openc.isEmpty) {
      return (
        links: null,
        error: '课程首页里没找到 enc/openc（页面结构可能变了，或没有该课权限）'
      );
    }
    final CourseLinks links = CourseLinks(
      courseId: item.courseId,
      clazzId: item.clazzId,
      cpi: item.personId,
      enc: tokens.enc,
      openc: tokens.openc,
      fetchedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _linksCache[item.clazzId] = links;
    return (links: links, error: null);
  }

  /// 清空入口缓存（退出登录 / 换账号时用）。
  static void clearLinksCache() => _linksCache.clear();
}
