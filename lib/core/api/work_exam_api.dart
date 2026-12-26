import 'package:flutter/foundation.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/net/cx_client.dart';
import 'package:study_app/core/net/cx_http.dart';

/// 作业 / 考试红点（课程维度的未处理提醒数）。
///
/// 接口：`GET mooc1-api.chaoxing.com/api/workexam/redpoint?courseId&classId&cpi`
/// 响应：`{"result":1,"msg":"…","data":{"redpoint":N}}`（失败时给 `errorMsg`）。
///
/// 官方解析在 6.2.3 `com.chaoxing.mobile.course.persistence.l0.m(Result)`：
/// 读 `result / msg / data.redpoint / errorMsg`，只认 `result==1` 才取 `data.redpoint`。
/// 7.0.6 的同一接口在 `ri0.D(courseId, classId, cpi)`，参数不变。
@immutable
class WorkExamRedpoint {
  const WorkExamRedpoint({this.redpoint = 0, this.error});

  /// 红点数（服务端原始整数，负数按 0 处理）。
  final int redpoint;

  /// 失败原因（成功为 null）。
  final String? error;

  bool get ok => error == null;

  static const WorkExamRedpoint none = WorkExamRedpoint();
}

/// 作业 / 考试红点接口。
class WorkExamService {
  WorkExamService._();

  static const CxClient _client =
      CxClient(referer: 'https://i.chaoxing.com/');

  static const String host = 'https://mooc1-api.chaoxing.com';
  static const String path = '/api/workexam/redpoint';

  /// 红点地址（`cpi` 即课程的 personId）。
  static Uri redpointUri(CourseIdentity item, {String? cpi}) {
    final String person = (cpi ?? item.personId).trim();
    final Map<String, String> q = <String, String>{
      'courseId': '${item.courseId}',
      'classId': '${item.clazzId}',
      if (person.isNotEmpty) 'cpi': person,
    };
    return Uri.parse('$host$path').replace(queryParameters: q);
  }

  /// 解析响应（纯函数）。
  static WorkExamRedpoint parseRedpoint(String body) {
    final Map<String, Object?>? json = CxHttp.asMap(body);
    if (json == null) return const WorkExamRedpoint(error: '响应不是 JSON');
    if (CxHttp.intOf(json['result']) != 1) {
      final String err = CxHttp.str(json['errorMsg']);
      final String msg = CxHttp.str(json['msg']);
      final String detail = err.isNotEmpty ? err : msg;
      return WorkExamRedpoint(
        error: detail.isEmpty ? '接口返回失败（result≠1）' : detail,
      );
    }
    final Object? data = json['data'];
    if (data is! Map) return const WorkExamRedpoint(error: '响应缺少 data');
    final int n = CxHttp.intOf(data['redpoint']);
    return WorkExamRedpoint(redpoint: n < 0 ? 0 : n);
  }

  /// 取某门课的红点数；未登录不发请求。
  static Future<WorkExamRedpoint> fetchRedpoint(
    CourseIdentity item, {
    String? cookie,
    TextGet? get,
  }) async {
    final CxResult r = await _client.text(
      redpointUri(item),
      cookie: cookie,
      get: get,
    );
    if (!r.ok) {
      return WorkExamRedpoint(error: r.errorWith('红点接口没响应'));
    }
    return parseRedpoint(r.body!);
  }
}
