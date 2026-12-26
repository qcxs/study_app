import 'dart:developer' as developer;

import 'package:study_app/app/app_navigator.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/course_materials.dart';
import 'package:study_app/core/api/course_tasks.dart';
import 'package:study_app/core/api/work_exam_api.dart';
import 'package:study_app/core/net/cx_http.dart';
import 'package:study_app/core/api/notice_api.dart';
import 'package:study_app/debug/cx_control/cx_handler.dart';
import 'package:study_app/features/course/course_home_page.dart';
import 'package:study_app/features/course/course_tasks_page.dart';

/// 侦察类扩展：notices / http / materials / redpoint / tasks / openTasks / openCourse。
final List<CxHandlerEntry> cxProbeHandlers = <CxHandlerEntry>[
  CxHandlerEntry('notices', _onNotices),
  CxHandlerEntry('http', _onHttp),
  CxHandlerEntry('materials', _onMaterials),
  CxHandlerEntry('redpoint', _onRedpoint),
  CxHandlerEntry('tasks', _onTasks),
  CxHandlerEntry('openTasks', _onOpenTasks),
  CxHandlerEntry('openCourse', _onOpenCourse),
];

/// `ext.cxapp.notices`：抓一次通知列表并回摘要。
Future<developer.ServiceExtensionResponse> _onNotices(
    Map<String, String> params) async {
  final NoticeResult r = await NoticeService.fetch();
  return cxJson(<String, Object?>{
    'ok': r.ok,
    'count': r.notices.length,
    'errorCode': r.errorCode,
    'error': r.error,
    'sample': r.notices
        .take(3)
        .map((NoticeItem n) => <String, Object?>{
              'id': n.id,
              'title': n.title,
              'sender': n.senderName,
              'read': n.read,
              'url': n.detailUrl,
            })
        .toList(),
  });
}

/// `ext.cxapp.http`：用当前登录态发一次 GET，回 body 片段（**只读侦察用**）。
///
/// 为什么要它：反编译能拿到接口路径，但**拿不到响应结构**；有了这个探针，
/// 静态清单 + 一条 vm_call 就能确认 JSON 形状，再写解析函数。
///
/// 参数：`path`（如 `phone/moocAnalysis/workList`，或完整 `url`）、`query`（`a=1&b=2`）、
/// `host`（默认 `https://mooc1-api.chaoxing.com`）、`take`（回多少字符，默认 1200）。
Future<developer.ServiceExtensionResponse> _onHttp(
    Map<String, String> params) async {
  final String raw = (params['url'] ?? '').trim();
  final String path = (params['path'] ?? '').trim();
  final String query = (params['query'] ?? '').trim();
  final String host = (params['host'] ?? 'https://mooc1-api.chaoxing.com').trim();
  final int take = int.tryParse((params['take'] ?? '').trim()) ?? 1200;
  String url;
  if (raw.isNotEmpty) {
    url = raw;
  } else if (path.isNotEmpty) {
    url = '$host/${path.startsWith('/') ? path.substring(1) : path}'
        '${query.isEmpty ? '' : '?$query'}';
  } else {
    return cxJson(<String, Object?>{'ok': false, 'error': '缺 path 或 url'});
  }
  final String? body = await CxHttp.get(
    Uri.parse(url),
    cookie: Account.instance.cookie,
    headers: <String, String>{'Referer': 'https://i.chaoxing.com/'},
  );
  String? head;
  if (body != null) {
    head = body.substring(0, body.length > take ? take : body.length);
  }
  return cxJson(<String, Object?>{
    'ok': body != null,
    'url': url,
    'len': body?.length ?? 0,
    'head': head,
  });
}

CourseRef? _courseRefOf(Map<String, String> params) {
  final int courseId = int.tryParse((params['courseId'] ?? '').trim()) ?? 0;
  final int clazzId =
      int.tryParse((params['classId'] ?? params['clazzId'] ?? '').trim()) ?? 0;
  if (courseId == 0 || clazzId == 0) return null;
  return CourseRef(
    courseId: courseId,
    clazzId: clazzId,
    personId: (params['cpi'] ?? '').trim(),
  );
}

/// `ext.cxapp.materials`：抓一页课程资料并回摘要（只读侦察用）。
///
/// 参数：`courseId`、`classId`（或 `clazzId`）、`cpi`（可空）、`rootId`（可空）、
/// `keyword`（可空）、`page`（可空，默认 1）。
Future<developer.ServiceExtensionResponse> _onMaterials(
    Map<String, String> params) async {
  final CourseRef? item = _courseRefOf(params);
  if (item == null) {
    return cxJson(<String, Object?>{'ok': false, 'error': '缺 courseId / classId'});
  }
  final MaterialsPageResult r = await CourseMaterialsService.fetch(
    item,
    rootId: (params['rootId'] ?? '').trim(),
    keyword: (params['keyword'] ?? '').trim(),
    pageNum: int.tryParse((params['page'] ?? '').trim()) ?? 1,
  );
  return cxJson(<String, Object?>{
    'ok': r.ok,
    'error': r.error,
    'count': r.items.length,
    'total': r.total,
    'page': r.page,
    'from': r.from,
    'sample': r.items
        .take(5)
        .map((MaterialItem m) => <String, Object?>{
              'dataId': m.dataId,
              'dataName': m.dataName,
              'cataid': m.cataid,
              'cataName': m.cataName,
              'isFolder': m.isFolder,
              'folderRootId': m.isFolder ? m.folderRootId : null,
              'openUrl': m.openUrl,
              'contentKeys': m.content.keys.toList(),
            })
        .toList(),
  });
}

/// `ext.cxapp.redpoint`：取一门课的作业 / 考试红点数。
Future<developer.ServiceExtensionResponse> _onRedpoint(
    Map<String, String> params) async {
  final CourseRef? item = _courseRefOf(params);
  if (item == null) {
    return cxJson(<String, Object?>{'ok': false, 'error': '缺 courseId / classId'});
  }
  final WorkExamRedpoint r = await WorkExamService.fetchRedpoint(item);
  return cxJson(<String, Object?>{
    'ok': r.ok,
    'redpoint': r.redpoint,
    'error': r.error,
  });
}

/// `ext.cxapp.tasks`：取一门课的动态任务列表（签到 / 分组任务…）并回摘要（只读侦察用）。
///
/// 参数：`courseId`、`classId`（或 `clazzId`）、`cpi`（即课程 personId；同时用作 `uid` / `cpi`）。
Future<developer.ServiceExtensionResponse> _onTasks(
    Map<String, String> params) async {
  final CourseRef? item = _courseRefOf(params);
  if (item == null) {
    return cxJson(<String, Object?>{'ok': false, 'error': '缺 courseId / classId'});
  }
  final CourseTaskList r = await CourseTaskService.fetch(item);
  return cxJson(<String, Object?>{
    'ok': r.ok,
    'error': r.error,
    'count': r.tasks.length,
    'total': r.total,
    'groups': r.groups.length,
    'from': r.from,
    'sample': r.tasks
        .take(6)
        .map((CourseTask t) => <String, Object?>{
              'id': t.id,
              'activeType': t.activeType,
              'typeLabel': t.typeLabel,
              'groupId': t.groupId,
              'groupName': t.groupName,
              'status': t.status,
              'isLook': t.isLook,
              'nameOne': t.nameOne,
              'nameTwo': t.nameTwo,
              'nameFour': t.nameFour,
              'picUrl': t.picUrl,
              'url': t.url,
              'startTime': t.startTime,
            })
        .toList(),
  });
}

/// `ext.cxapp.openTasks`：直接用 Flutter 导航压入原生「任务」页（真机/Windows 实机调试用，免 UI 翻课程）。
///
/// 参数：`courseId`、`classId`（或 `clazzId`）、`cpi`（课程 personId）、`courseName`（可选，仅标题展示）。
Future<developer.ServiceExtensionResponse> _onOpenTasks(
    Map<String, String> params) async {
  final CourseRef? ref = _courseRefOf(params);
  if (ref == null) {
    return cxJson(<String, Object?>{'ok': false, 'error': '缺 courseId / classId'});
  }
  final String name = (params['courseName'] ?? '').trim();
  final CourseItem item = CourseItem(
    clazzId: ref.clazzId,
    courseId: ref.courseId,
    courseName: name.isEmpty ? '课程' : name,
    personId: ref.personId,
  );
  final Future<void>? pushed = AppNavigator.push<void>(CourseTasksPage(item: item));
  return cxJson(<String, Object?>{
    'ok': pushed != null,
    'courseId': ref.courseId,
    'classId': ref.clazzId,
  });
}

/// `ext.cxapp.openCourse`：直接用 Flutter 导航压入重构后的三 Tab 课程页（真机/Windows 实机验证用）。
///
/// 参数同 `openTasks`：`courseId`、`classId`（或 `clazzId`）、`cpi`、`courseName`（可选）。
Future<developer.ServiceExtensionResponse> _onOpenCourse(
    Map<String, String> params) async {
  final CourseRef? ref = _courseRefOf(params);
  if (ref == null) {
    return cxJson(<String, Object?>{'ok': false, 'error': '缺 courseId / classId'});
  }
  final String name = (params['courseName'] ?? '').trim();
  final CourseItem item = CourseItem(
    clazzId: ref.clazzId,
    courseId: ref.courseId,
    courseName: name.isEmpty ? '课程' : name,
    personId: ref.personId,
  );
  final Future<void>? pushed = AppNavigator.push<void>(CourseHomePage(item: item));
  return cxJson(<String, Object?>{
    'ok': pushed != null,
    'courseId': ref.courseId,
    'classId': ref.clazzId,
  });
}
