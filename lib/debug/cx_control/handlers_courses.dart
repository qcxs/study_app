import 'dart:developer' as developer;

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/course_info_api.dart';
import 'package:study_app/core/api/course_more.dart';
import 'package:study_app/debug/cx_control/cx_handler.dart';

/// 课程类扩展：courses / courseMore / courseInfo。
final List<CxHandlerEntry> cxCourseHandlers = <CxHandlerEntry>[
  CxHandlerEntry('courses', _onCourses),
  CxHandlerEntry('courseMore', _onCourseMore),
  CxHandlerEntry('courseInfo', _onCourseInfo),
];

/// 取课程列表：优先用上一次抓的结果，没有再抓。
Future<CourseListResult> _courseList() async =>
    CourseService.lastResult ?? await CourseService.fetch();

/// 按 `clazzId` 选课；缺省/找不到时回第一门。
CourseItem? _pickCourse(CourseListResult list, int clazzId) {
  if (list.courses.isEmpty) return null;
  if (clazzId == 0) return list.courses.first;
  return list.courses.firstWhere(
    (CourseItem c) => c.clazzId == clazzId,
    orElse: () => list.courses.first,
  );
}

/// `ext.cxapp.courses`：抓一次课程列表并回摘要（不依赖 UI）。
Future<developer.ServiceExtensionResponse> _onCourses(
    Map<String, String> params) async {
  final CourseListResult r = await CourseService.fetch();
  return cxJson(<String, Object?>{
    'ok': r.ok,
    'count': r.courses.length,
    'folders': r.folders,
    'error': r.error,
    'sample': r.courses.take(5).map((CourseItem c) => c.toJson()).toList(),
  });
}

/// `ext.cxapp.courseMore`：解析某门课的「更多」导航（不依赖 UI）。
///
/// 参数：`clazzId`（可选，缺省用课程列表的第一门）。
Future<developer.ServiceExtensionResponse> _onCourseMore(
    Map<String, String> params) async {
  final int clazzId = int.tryParse((params['clazzId'] ?? '').trim()) ?? 0;
  final CourseListResult list = await _courseList();
  final CourseItem? item = _pickCourse(list, clazzId);
  if (item == null) {
    return cxJson(<String, Object?>{
      'ok': false,
      'error': list.error ?? '没有课程',
    });
  }
  final CourseMoreResult r = await CourseMoreService.fetch(item);
  return cxJson(<String, Object?>{
    'ok': r.ok,
    'course': item.title,
    'clazzId': item.clazzId,
    'v2Base': r.v2Base,
    'error': r.error,
    'entries': r.entries.map((CourseMoreEntry e) => e.toJson()).toList(),
    'firstDeepUrl': r.entries.isEmpty
        ? ''
        : CourseMoreService.deepUrl(r.v2Base, r.entries.first.pageHeader),
  });
}

/// `ext.cxapp.courseInfo`：课程简介/考核标准 + 班级成员（原生接口）。
///
/// 参数：`clazzId`（可选，缺省用课程列表的第一门）。
Future<developer.ServiceExtensionResponse> _onCourseInfo(
    Map<String, String> params) async {
  final int clazzId = int.tryParse((params['clazzId'] ?? '').trim()) ?? 0;
  final CourseListResult list = await _courseList();
  final CourseItem? item = _pickCourse(list, clazzId);
  if (item == null) {
    return cxJson(<String, Object?>{'ok': false, 'error': list.error ?? '没有课程'});
  }
  final List<Object?> both = await Future.wait<Object?>(<Future<Object?>>[
    CourseInfoService.fetchDetails(item),
    CourseInfoService.fetchMembers(item),
  ]);
  final CourseInfoResult info = both[0] as CourseInfoResult;
  final ClassMembersResult mem = both[1] as ClassMembersResult;
  return cxJson(<String, Object?>{
    'ok': info.ok || mem.ok,
    'course': item.title,
    'clazzId': item.clazzId,
    'detailsError': info.error,
    'sections': info.sections.map((CourseInfoSection s) => s.toJson()).toList(),
    'membersError': mem.error,
    'teachers': mem.teachers.map((ClassMember m) => m.toJson()).toList(),
    'studentCount': mem.students.length,
    'studentPages': mem.pageCount,
    'studentsSample': mem.students.take(3).map((ClassMember m) => m.toJson()).toList(),
  });
}
