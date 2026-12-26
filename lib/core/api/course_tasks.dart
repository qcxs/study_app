import 'package:flutter/foundation.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/net/cx_client.dart';
import 'package:study_app/core/net/cx_http.dart';

/// 活动类型：签到（真实响应 `activeType=2`，含位置签到 / GPS 签到 / 二维码签到等）。
const int kTaskActiveSignIn = 2;

/// 活动类型：分组任务（真实响应 `activeType=35`，例如「习题讲解」）。
const int kTaskActiveGroup = 35;

/// 官方 `M8` 的未读窗口：只把「进行中且 `startTime` 在最近 7 天内」的任务当作可能未读
/// （`StudentMissionFragment.o8()` 用 `Calendar.DAY_OF_YEAR - 7` 算截止时间）。
const int kTaskUnreadWindowMs = 7 * 24 * 60 * 60 * 1000;

/// 服务端下发的任务分组（`groupList` 的一项，例如「进行中(2)」「已结束(14)」）。
@immutable
class CourseTaskGroup {
  const CourseTaskGroup({
    required this.id,
    this.name = '',
    this.sort = 0,
    this.type = 0,
  });

  final int id;
  final String name;
  final int sort;
  final int type;

  static CourseTaskGroup? parse(Object? raw) {
    if (raw is! Map) return null;
    final Map<Object?, Object?> m = raw;
    return CourseTaskGroup(
      id: CxHttp.intOf(m['id']),
      name: CxHttp.str(m['name']),
      sort: CxHttp.intOf(m['sort']),
      type: CxHttp.intOf(m['type']),
    );
  }
}

/// 一条课程动态任务（签到 / 分组任务 / 其它课堂活动）。
///
/// 字段与官方 `com.chaoxing.fanya.common.model.StudentMission` 对齐（6.2.3 与 7.0.6 同名）：
/// `id / activeType / groupId / nameOne / nameTwo / nameFour / picUrl / url /
/// status / isLook / startTime / releaseNum / attendNum`。
/// `nameOne` 是主标题，`nameTwo` 是副标题（签到类直接给「结束时间：MM-dd HH:mm」），
/// `nameFour` 非空时是第三行补充说明。
@immutable
class CourseTask {
  const CourseTask({
    required this.id,
    this.activeType = 0,
    this.groupId = 0,
    this.status = 0,
    this.isLook = 0,
    this.nameOne = '',
    this.nameTwo = '',
    this.nameFour = '',
    this.picUrl = '',
    this.url = '',
    this.startTime = 0,
    this.releaseNum = 0,
    this.attendNum = 0,
    this.extraInfo = '',
    this.groupName = '',
  });

  /// 活动主键（服务端给的是数字，统一转字符串）。
  final String id;

  /// 活动类型：`2` 签到、`35` 分组任务；其它值按通用活动展示（图标用服务端 [picUrl]）。
  final int activeType;

  /// 所属分组 id；分组名在 [groupName]。
  final int groupId;

  /// 活动状态：实测 `1` 进行中、`2` 已结束（灰色图标）。
  final int status;

  /// 服务端原始 `isLook`：实测 `1` 已读、`0` 未读。
  /// 注意官方 6.2.3 `M8` 对「进行中且在最近 7 天内」的任务**不直接采用**该值，
  /// 而是以本地已读库为准；见 [isUnreadAt]。
  final int isLook;

  /// 主标题。
  final String nameOne;

  /// 副标题（签到类为「结束时间：…」）。
  final String nameTwo;

  /// 第三行补充文案（可为空）。
  final String nameFour;

  /// 官方活动图标（`.../newActiveIcon80/active_type_<N>[_gray].png`，图里自带类型文字）。
  final String picUrl;

  /// 点击后打开的活动页（签到 `newsign/preSign`、分组任务 `widget/renwu/attendRenwu` 等），
  /// 参数已由服务端拼全。
  final String url;

  /// 开始时间（毫秒时间戳）。
  final int startTime;

  /// 发布资源数（服务端原始字段，未在列表展示）。
  final int releaseNum;

  /// 参与人数（服务端原始字段，未在列表展示）。
  final int attendNum;

  /// 原始 `extraInfo` 字符串（可能为空；当前列表不展示）。
  final String extraInfo;

  /// 所属分组名（来自 `groupList` 匹配 `groupId`，可能为空）。
  final String groupName;

  bool get isSignIn => activeType == kTaskActiveSignIn;
  bool get isGroupTask => activeType == kTaskActiveGroup;

  /// 已结束（官方在已结束活动上用灰色图标）。
  bool get isEnded => status == 2;

  /// 服务端原始 `isLook` 是否未读（仅诊断用；实际红点按 [isUnreadAt] 算）。
  bool get serverUnread => isLook != 1;

  /// 官方 `M8` 的未读口径（纯函数，方便测试）：
  ///   * 只有 `status == 1`（进行中）且 `startTime >= nowMs - 7 天` 的任务才可能未读；
  ///     其余（已结束 / 更早的任务）一律已读、不显示红点；
  ///   * 符合条件时看本地已读记录 [localRead]：没点过 = 未读，点过（`H8` 写 read=1）= 已读。
  ///
  /// 服务端 `isLook` 在这条路径里不参与判断（官方会改写 `StudentMission.isLook`）。
  bool isUnreadAt({required int nowMs, bool localRead = false}) {
    if (status != 1) return false;
    if (startTime < nowMs - kTaskUnreadWindowMs) return false;
    return !localRead;
  }

  /// 类型短标签：用于兜底图标 / 无障碍文案。
  String get typeLabel {
    if (isSignIn) return '签到';
    if (isGroupTask) return '分组任务';
    return '活动';
  }

  /// 兜底图标里的文字（分组任务两行排，和官方图标一致）。
  String get badgeText => isGroupTask ? '分组\n任务' : typeLabel;

  /// 服务端是否给了可直接打开的 http(s) 地址。
  bool get hasOpenUrl {
    final String lower = url.trim().toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  /// 单条解析（纯函数）。
  static CourseTask parseItem(Map<Object?, Object?> raw) {
    final Map<Object?, Object?> m = raw;
    return CourseTask(
      id: CxHttp.str(m['id']),
      activeType: CxHttp.intOf(m['activeType']),
      groupId: CxHttp.intOf(m['groupId']),
      status: CxHttp.intOf(m['status']),
      isLook: CxHttp.intOf(m['isLook']),
      nameOne: CxHttp.str(m['nameOne']),
      nameTwo: CxHttp.str(m['nameTwo']),
      nameFour: CxHttp.str(m['nameFour']),
      picUrl: CxHttp.str(m['picUrl']),
      url: CxHttp.str(m['url']),
      startTime: CxHttp.intOf(m['startTime']),
      releaseNum: CxHttp.intOf(m['releaseNum']),
      attendNum: CxHttp.intOf(m['attendNum']),
      extraInfo: CxHttp.str(m['extraInfo']),
    );
  }

  /// 只换分组名（归并 `groupList` 时用）。
  CourseTask withGroupName(String name) => CourseTask(
        id: id,
        activeType: activeType,
        groupId: groupId,
        status: status,
        isLook: isLook,
        nameOne: nameOne,
        nameTwo: nameTwo,
        nameFour: nameFour,
        picUrl: picUrl,
        url: url,
        startTime: startTime,
        releaseNum: releaseNum,
        attendNum: attendNum,
        extraInfo: extraInfo,
        groupName: name,
      );
}

/// 一次任务列表请求的结果（[tasks] 已按官方分组顺序排好）。
@immutable
class CourseTaskList {
  const CourseTaskList({
    this.tasks = const <CourseTask>[],
    this.groups = const <CourseTaskGroup>[],
    this.total = 0,
    this.from = '',
    this.error,
  });

  final List<CourseTask> tasks;
  final List<CourseTaskGroup> groups;

  /// 服务端 `count`（异常时退回 [tasks] 长度）。
  final int total;

  /// `ext._from_`（官方会把它带在后续上报里；这里只留作诊断）。
  final String from;

  final String? error;

  bool get ok => error == null;

  static const CourseTaskList empty = CourseTaskList();
}

/// 课程动态任务列表接口（学生视角）。
///
/// 官方调用链（6.2.3 可读 smali；7.0.6 混淆后的等价类见注释）：
///   `StudentMissionFragment.G8` 取 `courseId / classId / joinClazzTime`
///   → `course.persistence.l0.i(...)`（7.0.6：`bch.i`）
///   → `wi.e.o(account.uid, classId)` 从本地 `tb_res_course` 取该课程的 `personId` 作为 `uid`
///   → Retrofit `mc.d.s(courseId, classId, uid, Account.getPuid(), map)`（7.0.6：`qm0.u`）
///   → `GET mobilelearn.chaoxing.com/ppt/activeAPI/taskactivelist`。
///
/// 响应解析 `j0.f(String)`（7.0.6：`zbh.f`）：
///   `status==1` 才读 `activeList`（`StudentMission[]`）与 `groupList`（`StudentMissionGroup[]`），
///   `j0.a` 按 `groupList` 顺序把 `activeList` 里 `groupId == group.id` 的任务归到各组；
///   `StudentMissionFragment.M8` 再把每组展开成列表。
///
/// 实测（7.0.6 真机 + 当前登录态）：
///   `{status:1, result:1, count:N, groupList:[...], activeList:[...], ext:{_from_:...}}`；
///   `activeList` 里签到是 `activeType=2`（已结束时 `status=2`、灰色 `picUrl`、`nameTwo="结束时间：…"`），
///   分组任务是 `activeType=35`；7.0.6 的页面只平铺展示任务行（不显示 `groupList` 的分组标题）。
class CourseTaskService {
  CourseTaskService._();

  static const CxClient _client =
      CxClient(referer: 'https://mooc1.chaoxing.com/');

  static const String host = 'https://mobilelearn.chaoxing.com';

  /// 内存缓存：任务状态会变，只缓存 [cacheTtl]，且只在「默认真实取数」时启用。
  static const Duration cacheTtl = Duration(seconds: 60);
  static final Map<String, _TaskCacheEntry> _cache = <String, _TaskCacheEntry>{};

  static String cacheKey(CourseIdentity item) =>
      '${Account.instance.uid}:${item.courseId}:${item.clazzId}:${item.personId}';

  /// 命中且未过期的内存缓存；不发起请求。
  static CourseTaskList? cached(CourseIdentity item, {int? nowMs}) {
    final _TaskCacheEntry? e = _cache[cacheKey(item)];
    if (e == null) return null;
    final int now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    if (now - e.at > cacheTtl.inMilliseconds) return null;
    return e.result;
  }

  /// 作废某门课的缓存（下拉刷新 / 顶栏刷新 / 换号时用）。
  static void invalidate(CourseIdentity item) {
    _cache.remove(cacheKey(item));
  }

  static void clearCache() => _cache.clear();
  static const String path = '/ppt/activeAPI/taskactivelist';

  /// 任务列表地址。
  ///
  /// [uid] 官方传该课程的 `personId`（即课程列表里的 `cpi`）；[cpi] 官方传 `Account.getPuid()`。
  /// `study_app` 的账号模型没有 `puid`，默认两者都用 [CourseIdentity.personId]；
  /// 实测这样与传 `sso_puid` / 账号 `_uid` 返回完全一致，服务端当前并不严格校验这两个参数。
  /// [joinClazzTime] 官方从页面参数取，空串时不带 `joinclasstime`（实测可正常返回）。
  static Uri listUri(
    CourseIdentity item, {
    String? uid,
    String? cpi,
    String joinClazzTime = '',
  }) {
    final String person = item.personId.trim();
    final String u = (uid ?? person).trim();
    final String c = (cpi ?? person).trim();
    final String join = joinClazzTime.trim();
    final Map<String, String> q = <String, String>{
      'courseId': '${item.courseId}',
      'classId': '${item.clazzId}',
      'uid': u,
      'cpi': c,
      if (join.isNotEmpty) 'joinclasstime': join,
    };
    return Uri.parse('$host$path').replace(queryParameters: q);
  }

  /// 解析响应（纯函数）。
  static CourseTaskList parse(String body) {
    final Map<String, Object?>? json = CxHttp.asMap(body);
    if (json == null) return const CourseTaskList(error: '响应不是 JSON');
    final int status = json.containsKey('status')
        ? CxHttp.intOf(json['status'])
        : CxHttp.intOf(json['result']);
    if (status != 1) {
      final String errMsg = CxHttp.str(json['errorMsg']);
      final String msg = CxHttp.str(json['msg']);
      final String detail = errMsg.isNotEmpty ? errMsg : msg;
      return CourseTaskList(
        error: detail.isEmpty || detail == 'success'
            ? '接口返回失败（status≠1）'
            : detail,
      );
    }

    final List<CourseTaskGroup> groups = <CourseTaskGroup>[];
    final Object? rawGroups = json['groupList'];
    if (rawGroups is List) {
      for (final Object? row in rawGroups) {
        final CourseTaskGroup? g = CourseTaskGroup.parse(row);
        if (g != null) groups.add(g);
      }
    }
    final Map<int, String> groupNames = <int, String>{
      for (final CourseTaskGroup g in groups) g.id: g.name,
    };

    final List<CourseTask> rawTasks = <CourseTask>[];
    final Object? rawActive = json['activeList'];
    if (rawActive is List) {
      for (final Object? row in rawActive) {
        if (row is! Map) continue;
        final CourseTask t = CourseTask.parseItem(row);
        rawTasks.add(t.withGroupName(groupNames[t.groupId] ?? ''));
      }
    }

    // 官方 j0.a：按 groupList 顺序把 activeList 归到各组；这里保留未匹配到任何组的条目（追加在末尾），
    // 避免服务端 groupList 缺一项时整条任务消失。
    final List<CourseTask> ordered = <CourseTask>[];
    if (groups.isEmpty) {
      ordered.addAll(rawTasks);
    } else {
      final List<bool> used = List<bool>.filled(rawTasks.length, false);
      for (final CourseTaskGroup g in groups) {
        for (int i = 0; i < rawTasks.length; i++) {
          if (!used[i] && rawTasks[i].groupId == g.id) {
            used[i] = true;
            ordered.add(rawTasks[i].withGroupName(g.name));
          }
        }
      }
      for (int i = 0; i < rawTasks.length; i++) {
        if (!used[i]) ordered.add(rawTasks[i]);
      }
    }

    int total = CxHttp.intOf(json['count']);
    if (total < ordered.length) total = ordered.length;

    String from = '';
    final Object? ext = json['ext'];
    if (ext is Map) from = CxHttp.str(ext['_from_']);

    return CourseTaskList(
      tasks: List<CourseTask>.unmodifiable(ordered),
      groups: List<CourseTaskGroup>.unmodifiable(groups),
      total: total,
      from: from,
    );
  }

  /// 取一门课的动态任务列表；未登录不发请求。
  static Future<CourseTaskList> fetch(
    CourseIdentity item, {
    String? cookie,
    TextGet? get,
    String? uid,
    String? cpi,
    String joinClazzTime = '',
    bool force = false,
  }) async {
    // 注入了 get / cookie 或覆盖参数（单测、探针、临时账号）时完全绕过缓存，避免相互污染。
    final bool useCache = get == null &&
        cookie == null &&
        uid == null &&
        cpi == null &&
        joinClazzTime.isEmpty;
    if (useCache && !force) {
      final CourseTaskList? hit = cached(item);
      if (hit != null) return hit;
    }
    final CxResult r = await _client.text(
      listUri(item, uid: uid, cpi: cpi, joinClazzTime: joinClazzTime),
      cookie: cookie,
      get: get,
    );
    if (!r.ok) {
      return CourseTaskList(error: r.errorWith('任务接口没响应'));
    }
    final CourseTaskList parsed = parse(r.body!);
    if (useCache && parsed.ok) {
      _cache[cacheKey(item)] = _TaskCacheEntry(
        parsed,
        DateTime.now().millisecondsSinceEpoch,
      );
    }
    return parsed;
  }
}

class _TaskCacheEntry {
  const _TaskCacheEntry(this.result, this.at);

  final CourseTaskList result;
  final int at;
}
