import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/net/cx_http.dart';

/// 只读课程标识：接口层只依赖这四个字段；展示字段（标题/封面/教师）留在 [CourseItem]。
abstract interface class CourseIdentity {
  int get clazzId;
  int get courseId;
  String get personId;
  String get schoolId;
}

/// 从任意来源构造的课程引用（不带展示字段）。
@immutable
class CourseRef implements CourseIdentity {
  const CourseRef({
    required this.clazzId,
    required this.courseId,
    this.personId = '',
    this.schoolId = '',
  });

  factory CourseRef.of(CourseIdentity c) => CourseRef(
        clazzId: c.clazzId,
        courseId: c.courseId,
        personId: c.personId,
        schoolId: c.schoolId,
      );

  @override
  final int clazzId;
  @override
  final int courseId;
  @override
  final String personId;
  @override
  final String schoolId;
}

/// 一门课（=「课程 + 班级」的一次组合，学习通里叫 clazz）。
///
/// 数据来自 `mooc1-api.chaoxing.com/mycourse/backclazzdata`。JSON 里同一个 `channelList` 混着
/// **文件夹**（只有 `folderName`）和**课程**（有 `course.data[0]`），这里拆成两类。
@immutable
class CourseItem implements CourseIdentity {
  const CourseItem({
    required this.clazzId,
    required this.courseId,
    required this.courseName,
    this.className = '',
    this.teacher = '',
    this.school = '',
    this.coverUrl = '',
    this.folderName = '',
    this.personId = '',
    this.schoolId = '',
    this.beginDate = '',
    this.endDate = '',
    this.studentCount = 0,
    this.isStart = true,
    this.isTeaching = false,
    this.openUrl = '',
  });

  /// 班级 id（学习通的 `clazzid`，同一门课不同班不同值）。
  @override
  final int clazzId;

  /// 课程 id（`courseid`）。
  @override
  final int courseId;

  /// 课程名（`course.data[0].name`，如「算法分析与设计」）。
  final String courseName;

  /// 班级名（`content.name`，如「算法分析与设计-0001A」）。
  final String className;

  final String teacher;
  final String school;
  final String coverUrl;

  /// 所属文件夹（`folderName`，空表示"未分组"）。
  final String folderName;

  /// 学生身份 id（课程页链接里的 `personid`）。
  @override
  final String personId;

  /// 开课单位 fid（`belongSchoolId`，班级详情接口要用）。
  @override
  final String schoolId;

  final String beginDate;
  final String endDate;
  final int studentCount;

  /// `isstart`：课程是否在开课状态。
  final bool isStart;

  /// 是不是「我教的课」（教师视角）。
  ///
  /// 与「我学的课」来自**两个不同接口**，字段形态也不同：
  /// 教师条目只有 `courseId` + `personId`（`clazzId=0`，要先选班级），
  /// 所以不能进课程详情页，只能进网页（[openUrl]）。
  final bool isTeaching;

  /// 直接打开的地址（目前只有教师条目用；空串 = 按 ids 现拼）。
  final String openUrl;

  bool get hasCover => coverUrl.isNotEmpty;

  /// 列表用小图：`star3/origin/<hash>.jpg` → `star4/<hash>/138_78c.jpg`
  /// （约 63KB → 2.5KB）。不匹配就原样返回。
  String get coverThumb {
    if (coverUrl.isEmpty) return '';
    final RegExpMatch? m =
        RegExp(r'/star3/origin/([0-9a-fA-F]+)\.(?:jpg|jpeg|png)$').firstMatch(coverUrl);
    if (m == null) return coverUrl;
    return 'https://p.ananas.chaoxing.com/star4/${m.group(1)}/138_78c.jpg';
  }

  /// 标题：优先课程名，退而用班级名。
  String get title => courseName.isNotEmpty ? courseName : className;

  /// 副标题里的"人"信息。
  String get teacherLine {
    final List<String> parts = <String>[
      if (teacher.isNotEmpty) teacher,
      if (school.isNotEmpty) school,
    ];
    return parts.join(' · ');
  }

  /// 课程首页地址（页面标题为 `<课程名>-首页`）。
  ///
  /// 不用 `courseSquareUrl`（那是"课程广场"页），也不要 `studentstudy`（缺 `enc`
  /// 会跳"温馨提示"）。
  String pageUrl({String? userId}) {
    final String uid = (userId ?? Account.instance.uid).trim();
    return 'https://mooc1.chaoxing.com/visit/stucoursemiddle'
        '?courseid=$courseId&clazzid=$clazzId'
        '&personid=${personId.isEmpty ? uid : personId}'
        '&userId=$uid';
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'clazzId': clazzId,
        'courseId': courseId,
        'courseName': courseName,
        'className': className,
        'teacher': teacher,
        'school': school,
        'coverUrl': coverUrl,
        'folderName': folderName,
        'personId': personId,
        'schoolId': schoolId,
        'beginDate': beginDate,
        'endDate': endDate,
        'studentCount': studentCount,
        'isStart': isStart,
        if (isTeaching) 'isTeaching': true,
        if (openUrl.isNotEmpty) 'openUrl': openUrl,
      };

  @override
  String toString() => 'CourseItem($clazzId, $courseName / $className)';

  /// 从缓存读回（只认自己 [toJson] 写的字段；缺/类型不对一律降级成空值）。
  factory CourseItem.fromJson(Map<Object?, Object?> m) {
    int i(Object? v) => v is int ? v : (int.tryParse('${v ?? ''}') ?? 0);
    String s(Object? v) => v is String ? v : (v == null ? '' : '$v');
    bool b(Object? v) => v is bool ? v : ('$v' == 'true' || v == 1);
    return CourseItem(
      clazzId: i(m['clazzId']),
      courseId: i(m['courseId']),
      courseName: s(m['courseName']),
      className: s(m['className']),
      teacher: s(m['teacher']),
      school: s(m['school']),
      coverUrl: s(m['coverUrl']),
      folderName: s(m['folderName']),
      personId: s(m['personId']),
      schoolId: s(m['schoolId']),
      beginDate: s(m['beginDate']),
      endDate: s(m['endDate']),
      studentCount: i(m['studentCount']),
      isStart: m.containsKey('isStart') ? b(m['isStart']) : true,
      isTeaching: m.containsKey('isTeaching') ? b(m['isTeaching']) : false,
      openUrl: s(m['openUrl']),
    );
  }
}

/// 两次课程列表之间的差异（**客户端增量**：服务端没有 delta 接口，
/// 所以增量体现在「不重建 UI」与「只报变化」）。
@immutable
class CourseDiff {
  const CourseDiff({
    this.added = const <int>[],
    this.removed = const <int>[],
    this.updated = const <int>[],
  });

  /// 新增的 clazzId。
  final List<int> added;

  /// 消失的 clazzId。
  final List<int> removed;

  /// 内容有变的 clazzId（封面/人数/状态等）。
  final List<int> updated;

  int get total => added.length + removed.length + updated.length;

  bool get isEmpty => total == 0;

  bool get isNotEmpty => total > 0;

  String describe() => '新增 ${added.length} · 变更 ${updated.length} · 移除 ${removed.length}';
}

/// 一次课程列表请求的结果。
@immutable
class CourseListResult {
  const CourseListResult({
    this.courses = const <CourseItem>[],
    this.teaching = const <CourseItem>[],
    this.folders = const <String>[],
    this.error,
    this.fetchedAt = 0,
    this.fromCache = false,
    this.changes,
  });

  final List<CourseItem> courses;

  /// 「我教的课」（教师视角）。来自 `course/phone/courselistdata`，与学生课分开存。
  final List<CourseItem> teaching;

  /// 出现过的文件夹名（按返回顺序、去重），用于分组标题。
  final List<String> folders;

  /// 失败原因（成功为 null）。
  final String? error;

  final int fetchedAt;

  /// 这份数据是不是从磁盘缓存读出来的（UI 据此提示"缓存时间"）。
  final bool fromCache;

  /// 与上一次缓存相比的差异（首次抓取为 null）。
  final CourseDiff? changes;

  bool get ok => error == null;

  bool get isEmpty => courses.isEmpty && teaching.isEmpty;

  bool get isNotEmpty => !isEmpty;

  /// 缓存新鲜的时长：这段时间内再进课程 tab 不重复请求。
  static const Duration freshFor = Duration(minutes: 10);

  /// 缓存是否过期（没有 fetchedAt 视为过期）。
  bool get isStale {
    if (fetchedAt <= 0) return true;
    final int age = DateTime.now().millisecondsSinceEpoch - fetchedAt;
    return age > freshFor.inMilliseconds;
  }

  /// 缓存时间的人话（"刚刚 / 12 分钟前 / 3 小时前"）。
  String get ageLabel {
    if (fetchedAt <= 0) return '';
    final int ms = DateTime.now().millisecondsSinceEpoch - fetchedAt;
    if (ms < 60000) return '刚刚';
    if (ms < 3600000) return '${ms ~/ 60000} 分钟前';
    if (ms < 86400000) return '${ms ~/ 3600000} 小时前';
    return '${ms ~/ 86400000} 天前';
  }

  CourseListResult copyWith({
    List<CourseItem>? courses,
    List<CourseItem>? teaching,
    List<String>? folders,
    String? error,
    int? fetchedAt,
    bool? fromCache,
    CourseDiff? changes,
  }) =>
      CourseListResult(
        courses: courses ?? this.courses,
        teaching: teaching ?? this.teaching,
        folders: folders ?? this.folders,
        error: error ?? this.error,
        fetchedAt: fetchedAt ?? this.fetchedAt,
        fromCache: fromCache ?? this.fromCache,
        changes: changes ?? this.changes,
      );

  /// 与 [older] 比较（按 clazzId 对齐，内容用序列化串比）。
  CourseDiff diff(CourseListResult? older) {
    if (older == null || older.courses.isEmpty) {
      return CourseDiff(added: <int>[for (final CourseItem c in courses) c.clazzId]);
    }
    final Map<int, String> before = <int, String>{
      for (final CourseItem c in older.courses) c.clazzId: jsonEncode(c.toJson()),
    };
    final Map<int, String> after = <int, String>{
      for (final CourseItem c in courses) c.clazzId: jsonEncode(c.toJson()),
    };
    final List<int> added = <int>[];
    final List<int> updated = <int>[];
    for (final MapEntry<int, String> e in after.entries) {
      final String? was = before[e.key];
      if (was == null) {
        added.add(e.key);
      } else if (was != e.value) {
        updated.add(e.key);
      }
    }
    final List<int> removed = <int>[
      for (final int id in before.keys)
        if (!after.containsKey(id)) id,
    ];
    return CourseDiff(added: added, removed: removed, updated: updated);
  }

  /// 落盘用（字段少、纯 JSON，不含 error / changes）。
  String encode() => jsonEncode(<String, Object?>{
        'v': 2,
        'at': fetchedAt,
        'folders': folders,
        'courses': <Object?>[for (final CourseItem c in courses) c.toJson()],
        'teaching': <Object?>[for (final CourseItem c in teaching) c.toJson()],
      });

  /// 从缓存读回；格式不对返回 null（调用方当成"没缓存"）。
  static CourseListResult? decode(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final Object? json = jsonDecode(raw);
      if (json is! Map) return null;
      final Object? list = json['courses'];
      // `courses` 可能为空（只有教师课），但字段本身必须存在
      if (list is! List) return null;
      final List<CourseItem> courses = <CourseItem>[
        for (final Object? item in list)
          if (item is Map) CourseItem.fromJson(item),
      ];
      final Object? teachRaw = json['teaching'];
      final List<CourseItem> teaching = <CourseItem>[
        if (teachRaw is List)
          for (final Object? item in teachRaw)
            if (item is Map) CourseItem.fromJson(item),
      ];
      final Object? folders = json['folders'];
      return CourseListResult(
        courses: courses,
        teaching: teaching,
        folders: <String>[
          if (folders is List)
            for (final Object? f in folders)
              if (f is String) f,
        ],
        fetchedAt: json['at'] is int ? json['at']! as int : 0,
        fromCache: true,
      );
    } catch (_) {
      return null;
    }
  }

  /// 按文件夹分组（未分组的挂在空串下）。
  Map<String, List<CourseItem>> grouped() {
    final Map<String, List<CourseItem>> out = <String, List<CourseItem>>{};
    for (final CourseItem c in courses) {
      out.putIfAbsent(c.folderName, () => <CourseItem>[]).add(c);
    }
    return out;
  }

  static const CourseListResult empty = CourseListResult();
}

/// 课程内的入口链接（作业 / 考试 / 资料 …）。
///
/// 这些页面必须同时带 `enc` 与 `openc`，缺一个就跳「温馨提示」：
/// ```
/// /work/getAllWork?…&enc=<32hex>&openc=<32hex>   → <title>算法分析与设计-作业</title>
/// /exam-ans/exam/test?…                          → <title>算法分析与设计-考试</title>
/// （只给 enc、或都不给 → title 温馨提示，780 字节的那个拦截页）
/// ```
/// 两个 token 都由服务端在**渲染课程首页时**下发，所以先 GET 一次课程首页再解析。
@immutable
class CourseLinks {
  const CourseLinks({
    required this.courseId,
    required this.clazzId,
    required this.cpi,
    required this.enc,
    required this.openc,
    this.fetchedAt = 0,
  });

  final int courseId;
  final int clazzId;
  final String cpi;
  final String enc;
  final String openc;
  final int fetchedAt;

  bool get valid => enc.isNotEmpty && openc.isNotEmpty;

  String get _common => 'ut=s&enc=$enc&cpi=$cpi&openc=$openc';

  /// 课程首页（v1，服务端渲染，也是拿 token 的来源）。
  String get home =>
      'https://mooc1.chaoxing.com/visit/stucoursemiddle?courseid=$courseId'
      '&clazzid=$clazzId&personid=$cpi&userId=';
  // 注：userId 由调用方补；见 [CourseItem.pageUrl]。

  /// v2 门户页（mooc2-ans，SPA，enc 与会话里的不同，只用于"要好看的首页"时）。
  String get homeV2 =>
      'https://mooc1.chaoxing.com/mooc-ans/mycourse/studentcourse'
      '?courseId=$courseId&clazzid=$clazzId&ut=s&enc=$enc&cpi=$cpi&openc=$openc'
      '&v=2&fromMiddle=1';

  /// 作业列表。
  String get work =>
      'https://mooc1.chaoxing.com/work/getAllWork?classId=$clazzId'
      '&courseId=$courseId&isdisplaytable=2&mooc=1&$_common';

  /// 考试列表。
  String get exam =>
      'https://mooc1.chaoxing.com/exam-ans/exam/test?classId=$clazzId'
      '&courseId=$courseId&$_common';

  /// 课程资料。
  String get data =>
      'https://mooc1.chaoxing.com/mooc-ans/coursedata?classId=$clazzId'
      '&courseId=$courseId&type=1&$_common';

  /// 讨论区。
  String get discuss =>
      'https://mooc1.chaoxing.com/mooc-ans/bbscircle/grouptopic?courseId=$courseId'
      '&clazzid=$clazzId&showChooseClazzId=$clazzId&$_common';

  /// 课程通知。
  String get notice =>
      'https://mooc1.chaoxing.com/mooc-ans/schoolCourseInfo/getNotifyList'
      '?courseId=$courseId&classId=$clazzId&$_common';

  /// 学习统计。
  String get stats =>
      'https://mooc1.chaoxing.com/mooc-ans/moocAnalysis/statistics-std'
      '?courseId=$courseId&classId=$clazzId&$_common';

  // 注：**「章节」没有可用的 v1 直链**。`/mycourse/studentstudy?…&enc=` 即使带 enc
  // 也回「温馨提示」，章节树是 v2 门户里 SPA 内部路由，只能从首页点进去。
  // 所以 App 里不做「章节」按钮，首页 => 章节 走 v2 页面内点击。

  Map<String, Object?> toJson() => <String, Object?>{
        'courseId': courseId,
        'clazzId': clazzId,
        'cpi': cpi,
        'enc': enc,
        'openc': openc,
        'fetchedAt': fetchedAt,
      };

  factory CourseLinks.fromJson(Map<Object?, Object?> m) => CourseLinks(
        courseId: CxHttp.intOf(m['courseId']),
        clazzId: CxHttp.intOf(m['clazzId']),
        cpi: CxHttp.str(m['cpi']),
        enc: CxHttp.str(m['enc']),
        openc: CxHttp.str(m['openc']),
        fetchedAt: CxHttp.intOf(m['fetchedAt']),
      );
}
