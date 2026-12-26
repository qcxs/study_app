import 'package:flutter/foundation.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/net/cx_client.dart';
import 'package:study_app/core/net/cx_http.dart';

/// 课程「更多」页的**原生**数据。
///
/// 三组接口，都只认 cookie：
///
/// ```
/// # 课程简介 / 考核标准 / 课程时间 / 考试安排（"更多"页下半屏那几块）
/// GET mooc1-api.chaoxing.com/phone/moocAnalysis/coursedetails-std-client
///     ?courseId&classId&cpi&view=json
///   → {"data":[{"title":"考核标准","right":96.4,
///                "subtitle":[{"describe":"章节任务点：25%","needStyle":"按…计分"}]}, …]}
///
/// # 班级成员：教师
/// GET mooc1-api.chaoxing.com/teachingClassPhoneManage/phone/getallteacher_stu?courseId&clazzId
///   → {"data":{"count":2,"teamTeacherData":[{"userId","name","img","personId","role"}]}}
///
/// # 班级成员：学生（分页）
/// GET mooc1-api.chaoxing.com/teachingClassPhoneManage/phone/getclassperson
///     ?classId&courseId&innerGroupId=-1&page&pageSize&lastClazzPersonId&isStudent=1&view=json
///   → {"data":{"pageCount","lastClazzPersonId","list":[{"uid","name","img","role","integral","url"}]}}
/// ```
///
/// APK 的「更多」页由这三组接口 + 本地菜单拼成，这里采用同样的取数方式。
@immutable
class CourseInfoLine {
  const CourseInfoLine({required this.text, this.hint = ''});

  /// 主体（例：`章节任务点：25%`）。
  final String text;

  /// 说明（例：`按视频，音频类型任务点的完成个数计分…`，可能为空）。
  final String hint;

  Map<String, Object?> toJson() =>
      <String, Object?>{'text': text, 'hint': hint};
}

/// 「更多」页的一块：课程简介 / 考核标准 / 课程时间 / 考试安排。
@immutable
class CourseInfoSection {
  const CourseInfoSection({
    required this.title,
    this.right = '',
    this.lines = const <CourseInfoLine>[],
  });

  final String title;

  /// 右侧那列（考核标准里是「当前得分：96.4」）。
  final String right;

  final List<CourseInfoLine> lines;

  Map<String, Object?> toJson() => <String, Object?>{
        'title': title,
        'right': right,
        'lines': lines.map((CourseInfoLine l) => l.toJson()).toList(),
      };
}

@immutable
class CourseInfoResult {
  const CourseInfoResult({this.sections = const <CourseInfoSection>[], this.error});

  final List<CourseInfoSection> sections;
  final String? error;

  bool get ok => error == null && sections.isNotEmpty;

  static const CourseInfoResult empty = CourseInfoResult();
}

/// 一个班级成员（教师或学生，字段并集）。
@immutable
class ClassMember {
  const ClassMember({
    required this.uid,
    required this.name,
    this.avatar = '',
    this.role = 0,
    this.score = '',
    this.studyUrl = '',
    this.personId = '',
  });

  final String uid;
  final String name;
  final String avatar;

  /// 1 = 教师，4 = 学生（服务端 `role`）。
  final int role;

  /// 学生的积分（`integral`，服务端可能是字符串或数字）。
  final String score;

  /// 点人打开的学习详情页（服务端直接给全 URL）。
  final String studyUrl;

  final String personId;

  bool get isTeacher => role == 1;

  Map<String, Object?> toJson() => <String, Object?>{
        'uid': uid,
        'name': name,
        'avatar': avatar,
        'role': role,
        'score': score,
        'studyUrl': studyUrl,
      };
}

@immutable
class ClassMembersResult {
  const ClassMembersResult({
    this.teachers = const <ClassMember>[],
    this.students = const <ClassMember>[],
    this.pageCount = 1,
    this.page = 1,
    this.lastClazzPersonId = 0,
    this.error,
  });

  final List<ClassMember> teachers;
  final List<ClassMember> students;
  final int pageCount;
  final int page;
  final int lastClazzPersonId;
  final String? error;

  bool get ok => error == null;
  bool get hasMore => page < pageCount;

  ClassMembersResult copyWith({
    List<ClassMember>? teachers,
    List<ClassMember>? students,
    int? pageCount,
    int? page,
    int? lastClazzPersonId,
    String? error,
  }) =>
      ClassMembersResult(
        teachers: teachers ?? this.teachers,
        students: students ?? this.students,
        pageCount: pageCount ?? this.pageCount,
        page: page ?? this.page,
        lastClazzPersonId: lastClazzPersonId ?? this.lastClazzPersonId,
        error: error,
      );

  static const ClassMembersResult empty = ClassMembersResult();
}

/// 「更多」页原生数据的取数 + 解析（解析都是纯函数，可单测）。
class CourseInfoService {
  CourseInfoService._();

  static const CxClient _client =
      CxClient(referer: 'https://i.chaoxing.com/');

  /// 「课程简介 / 考核标准 / 课程时间 / 考试安排」内存缓存（10 分钟）。
  static const Duration detailsCacheTtl = Duration(minutes: 10);
  static final Map<String, _DetailsCacheEntry> _detailsCache =
      <String, _DetailsCacheEntry>{};

  static String detailsCacheKey(CourseIdentity item) =>
      '${Account.instance.uid}:${item.courseId}:${item.clazzId}:${item.personId}';

  static CourseInfoResult? cachedDetails(CourseIdentity item, {int? nowMs}) {
    final _DetailsCacheEntry? e = _detailsCache[detailsCacheKey(item)];
    if (e == null) return null;
    final int now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    if (now - e.at > detailsCacheTtl.inMilliseconds) return null;
    return e.result;
  }

  static void invalidateDetails(CourseIdentity item) {
    _detailsCache.remove(detailsCacheKey(item));
  }

  static void clearCache() => _detailsCache.clear();

  static Uri detailsUri(CourseIdentity item, {String cpi = ''}) => Uri.parse(
        'https://mooc1-api.chaoxing.com/phone/moocAnalysis/coursedetails-std-client'
        '?courseId=${item.courseId}&classId=${item.clazzId}'
        '&cpi=${cpi.isEmpty ? item.personId : cpi}&view=json',
      );

  static Uri teachersUri(CourseIdentity item) => Uri.parse(
        'https://mooc1-api.chaoxing.com/teachingClassPhoneManage/phone/getallteacher_stu'
        '?courseId=${item.courseId}&clazzId=${item.clazzId}',
      );

  static Uri studentsUri(
    CourseIdentity item, {
    int page = 1,
    int pageSize = 30,
    int lastClazzPersonId = 0,
  }) =>
      Uri.parse(
        'https://mooc1-api.chaoxing.com/teachingClassPhoneManage/phone/getclassperson'
        '?classId=${item.clazzId}&courseId=${item.courseId}&innerGroupId=-1'
        '&page=$page&pageSize=$pageSize&lastClazzPersonId=$lastClazzPersonId'
        '&isStudent=1&view=json',
      );

  /// 解析 `coursedetails-std-client`（纯函数）。
  static CourseInfoResult parseDetails(String body) {
    final Map<String, Object?>? json = CxHttp.asMap(body);
    if (json == null) return const CourseInfoResult(error: '响应不是 JSON');
    final Object? data = json['data'];
    if (data is! List) return const CourseInfoResult(error: '响应缺少 data');
    final List<CourseInfoSection> sections = <CourseInfoSection>[];
    for (final Object? raw in data) {
      if (raw is! Map) continue;
      final String title = CxHttp.str(raw['title']);
      if (title.isEmpty) continue;
      final List<CourseInfoLine> lines = <CourseInfoLine>[];
      final Object? subs = raw['subtitle'];
      if (subs is List) {
        for (final Object? s in subs) {
          if (s is! Map) continue;
          final String describe = CxHttp.str(s['describe']);
          final String hint = CxHttp.str(s['needStyle']);
          if (describe.isEmpty && hint.isEmpty) continue;
          lines.add(CourseInfoLine(text: describe, hint: hint));
        }
      }
      sections.add(CourseInfoSection(
        title: title,
        right: CxHttp.str(raw['right']),
        lines: lines,
      ));
    }
    if (sections.isEmpty) return const CourseInfoResult(error: '没有可显示的课程信息');
    return CourseInfoResult(sections: sections);
  }

  /// 解析 `getallteacher_stu`（纯函数）。
  static List<ClassMember> parseTeachers(String body) {
    final Map<String, Object?>? json = CxHttp.asMap(body);
    if (json == null) return const <ClassMember>[];
    final Object? data = json['data'];
    if (data is! Map) return const <ClassMember>[];
    final Object? list = data['teamTeacherData'];
    if (list is! List) return const <ClassMember>[];
    return <ClassMember>[
      for (final Object? raw in list)
        if (raw is Map)
          ClassMember(
            uid: CxHttp.str(raw['userId']),
            name: CxHttp.str(raw['name']),
            avatar: CxHttp.str(raw['img']),
            role: CxHttp.intOf(raw['role']),
            personId: CxHttp.str(raw['personId']),
          ),
    ].where((ClassMember m) => m.name.isNotEmpty).toList();
  }

  /// 解析 `getclassperson`（纯函数）。
  static ClassMembersResult parseStudents(String body, {int page = 1}) {
    final Map<String, Object?>? json = CxHttp.asMap(body);
    if (json == null) {
      return const ClassMembersResult(error: '响应不是 JSON');
    }
    if (CxHttp.intOf(json['result']) != 1) {
      return const ClassMembersResult(error: '接口返回失败（result≠1）');
    }
    final Object? data = json['data'];
    if (data is! Map) return const ClassMembersResult(error: '响应缺少 data');
    final List<ClassMember> list = <ClassMember>[];
    final Object? rows = data['list'];
    if (rows is List) {
      for (final Object? raw in rows) {
        if (raw is! Map) continue;
        list.add(ClassMember(
          uid: CxHttp.str(raw['uid']),
          name: CxHttp.str(raw['name']),
          avatar: CxHttp.str(raw['img']),
          role: CxHttp.intOf(raw['role']),
          score: CxHttp.str(raw['integral']),
          studyUrl: CxHttp.str(raw['url']),
          personId: CxHttp.str(raw['personId']),
        ));
      }
    }
    return ClassMembersResult(
      students: list.where((ClassMember m) => m.name.isNotEmpty).toList(),
      pageCount: CxHttp.intOf(data['pageCount']) == 0 ? 1 : CxHttp.intOf(data['pageCount']),
      page: CxHttp.intOf(data['page']) == 0 ? page : CxHttp.intOf(data['page']),
      lastClazzPersonId: CxHttp.intOf(data['lastClazzPersonId']),
    );
  }

  /// 取「课程简介 / 考核标准 / 课程时间 / 考试安排」。
  static Future<CourseInfoResult> fetchDetails(
    CourseIdentity item, {
    String? cookie,
    TextGet? get,
    bool force = false,
  }) async {
    final bool useCache = cookie == null && get == null;
    if (useCache && !force) {
      final CourseInfoResult? hit = cachedDetails(item);
      if (hit != null) return hit;
    }
    final CxResult r =
        await _client.text(detailsUri(item), cookie: cookie, get: get);
    if (!r.ok) {
      return CourseInfoResult(error: r.errorWith('课程信息接口没响应'));
    }
    final CourseInfoResult parsed = parseDetails(r.body!);
    if (useCache && parsed.ok) {
      _detailsCache[detailsCacheKey(item)] = _DetailsCacheEntry(
        parsed,
        DateTime.now().millisecondsSinceEpoch,
      );
    }
    return parsed;
  }

  /// 取班级成员：教师 + 第一页学生。
  static Future<ClassMembersResult> fetchMembers(
    CourseIdentity item, {
    String? cookie,
    TextGet? get,
    int pageSize = 30,
  }) async {
    final CxResult tr =
        await _client.text(teachersUri(item), cookie: cookie, get: get);
    final CxResult sr = await _client.text(
      studentsUri(item, page: 1, pageSize: pageSize),
      cookie: cookie,
      get: get,
    );
    if (!tr.ok && !sr.ok) {
      return ClassMembersResult(error: tr.errorWith('成员接口没响应'));
    }
    final ClassMembersResult students =
        parseStudents(sr.body ?? '', page: 1);
    if (students.error != null && !sr.ok) {
      return students;
    }
    return students.copyWith(
      teachers: parseTeachers(tr.body ?? ''),
    );
  }

  /// 学生分页：只取下一页。
  static Future<ClassMembersResult> fetchStudentsPage(
    CourseIdentity item, {
    required int page,
    required ClassMembersResult current,
    String? cookie,
    TextGet? get,
    int pageSize = 30,
  }) async {
    final CxResult r = await _client.text(
      studentsUri(
        item,
        page: page,
        pageSize: pageSize,
        lastClazzPersonId: current.lastClazzPersonId,
      ),
      cookie: cookie,
      get: get,
    );
    if (!r.ok) {
      return current.copyWith(error: r.errorWith('成员接口没响应'));
    }
    final ClassMembersResult next = parseStudents(r.body!, page: page);
    if (next.error != null) return current.copyWith(error: next.error);
    return current.copyWith(
      students: <ClassMember>[...current.students, ...next.students],
      page: next.page,
      pageCount: next.pageCount,
      lastClazzPersonId: next.lastClazzPersonId,
      error: null,
    );
  }
}

class _DetailsCacheEntry {
  const _DetailsCacheEntry(this.result, this.at);

  final CourseInfoResult result;
  final int at;
}
