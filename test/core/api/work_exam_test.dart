import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/work_exam_api.dart';

/// 作业 / 考试红点（`api/workexam/redpoint`）的解析与取数回归。
/// 响应形状来自 6.2.3 `course.persistence.l0.m(Result)`：`data.redpoint`。
const CourseItem _item = CourseItem(
  clazzId: 920000001,
  courseId: 930000001,
  courseName: '示例课程',
  personId: '910000001',
);

void main() {
  group('URL', () {
    test('只带 courseId / classId / cpi', () {
      final Uri u = WorkExamService.redpointUri(_item);
      expect(u.scheme, 'https');
      expect(u.host, 'mooc1-api.chaoxing.com');
      expect(u.path, '/api/workexam/redpoint');
      expect(u.queryParameters['courseId'], '930000001');
      expect(u.queryParameters['classId'], '920000001');
      expect(u.queryParameters['cpi'], '910000001');
      expect(u.queryParameters.length, 3);
      expect(u.queryParameters.containsKey('enc'), isFalse);
    });

    test('没有 personId 时省略 cpi', () {
      const CourseRef noCpi = CourseRef(clazzId: 920000001, courseId: 930000001);
      final Uri u = WorkExamService.redpointUri(noCpi);
      expect(u.queryParameters.containsKey('cpi'), isFalse);
    });
  });

  group('parseRedpoint', () {
    test('result=1 取 data.redpoint', () {
      final WorkExamRedpoint r = WorkExamService.parseRedpoint(
        '{"result":1,"msg":"success","data":{"redpoint":3}}',
      );
      expect(r.ok, isTrue);
      expect(r.error, isNull);
      expect(r.redpoint, 3);
    });

    test('redpoint 为 0 / 字符串数字 / 负数', () {
      expect(
        WorkExamService.parseRedpoint('{"result":1,"data":{"redpoint":0}}').redpoint,
        0,
      );
      expect(
        WorkExamService.parseRedpoint('{"result":1,"data":{"redpoint":"12"}}').redpoint,
        12,
      );
      expect(
        WorkExamService.parseRedpoint('{"result":1,"data":{"redpoint":-2}}').redpoint,
        0,
      );
    });

    test('缺 redpoint 字段按 0 处理（result=1 且 data 是对象）', () {
      final WorkExamRedpoint r = WorkExamService.parseRedpoint(
        '{"result":1,"data":{}}',
      );
      expect(r.ok, isTrue);
      expect(r.redpoint, 0);
    });

    test('result≠1：errorMsg 优先，其次 msg；空给通用文案', () {
      expect(
        WorkExamService.parseRedpoint(
          '{"result":0,"msg":"参数错误","errorMsg":"课程不存在"}',
        ).error,
        '课程不存在',
      );
      expect(
        WorkExamService.parseRedpoint('{"result":0,"msg":"参数错误"}').error,
        '参数错误',
      );
      expect(
        WorkExamService.parseRedpoint('{"result":0}').error,
        '接口返回失败（result≠1）',
      );
    });

    test('非 JSON / 缺 data / data 不是对象 → 错误', () {
      expect(WorkExamService.parseRedpoint('<html>').error, '响应不是 JSON');
      expect(
        WorkExamService.parseRedpoint('{"result":1}').error,
        '响应缺少 data',
      );
      expect(
        WorkExamService.parseRedpoint('{"result":1,"data":[]}').error,
        '响应缺少 data',
      );
    });
  });

  group('fetchRedpoint', () {
    test('未登录不发请求', () async {
      bool called = false;
      final WorkExamRedpoint r = await WorkExamService.fetchRedpoint(
        _item,
        cookie: '',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
          called = true;
          return null;
        },
      );
      expect(called, isFalse);
      expect(r.ok, isFalse);
      expect(r.redpoint, 0);
    });

    test('正常取数：请求头走 APK 档，解析红点数', () async {
      Uri? seen;
      Map<String, String>? seenHeaders;
      final WorkExamRedpoint r = await WorkExamService.fetchRedpoint(
        _item,
        cookie: '_uid=900000001',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
          seen = uri;
          seenHeaders = headers;
          return '{"result":1,"data":{"redpoint":5}}';
        },
      );
      expect(r.ok, isTrue);
      expect(r.redpoint, 5);
      expect(seen!.path, '/api/workexam/redpoint');
      expect(seenHeaders!['Referer'], 'https://i.chaoxing.com/');
      expect(seenHeaders!['User-Agent'], isNotEmpty);
    });

    test('接口无响应 → 错误文案', () async {
      final WorkExamRedpoint r = await WorkExamService.fetchRedpoint(
        _item,
        cookie: '_uid=900000001',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async => null,
      );
      expect(r.ok, isFalse);
      expect(r.error, '红点接口没响应');
      expect(r.redpoint, 0);
    });
  });
}
