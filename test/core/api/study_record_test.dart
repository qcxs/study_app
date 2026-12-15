import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/study_record_api.dart';

/// 学习记录的解析回归。夹具是真机登录态下的**真实响应**
/// （`phone/moocAnalysis/stu/study-record-v3`，979 字节，原样保存）。
const String _realBody = '''
{"result":1,"msg":"success","data":[
 {"image":"http://mooc1-api.chaoxing.com/images/statistic/phone/zy_11.png","left":"分数 0","right":"","type":"奖励"},
 {"image":"http://mooc1-api.chaoxing.com/images/statistic/phone/zy_04.png","left":"完成 67/67","right":"","type":"章节视频",
  "url":"http://mooc1-api.chaoxing.com/phone/moocAnalysis/stu-video-progress?courseId=930000003&classId=920000002"},
 {"image":"http://mooc1-api.chaoxing.com/images/statistic/phone/zy_05.png","left":"完成 67/67","right":"平均分 100","type":"章节测验",
  "url":"http://mooc1-api.chaoxing.com/phone/moocAnalysis/stu-chaptwork?courseId=930000003&classId=920000002"},
 {"image":"http://mooc1-api.chaoxing.com/images/statistic/phone/zy_06.png","left":"本月 0","right":"共计 161","type":"访问量",
  "url":"http://mooc1-api.chaoxing.com/phone/moocAnalysis/visitStatistic_user?courseId=930000003&classId=920000002&personId=910000001"},
 {"image":"http://mooc1-api.chaoxing.com/images/statistic/phone/zy_07.png","left":"发话题 0","right":"回复 0","type":"讨论"}
]}
''';

const CourseItem _item = CourseItem(
  clazzId: 920000002,
  courseId: 930000003,
  courseName: '人力资源招聘与选拔',
  personId: '910000001',
);

void main() {
  group('StudyRecordService.parse', () {
    test('五条记录全解析，顺序与接口一致', () {
      final StudyRecordResult r = StudyRecordService.parse(_realBody);
      expect(r.ok, isTrue);
      expect(r.items.map((StudyRecordItem i) => i.type).toList(), <String>[
        '奖励', '章节视频', '章节测验', '访问量', '讨论',
      ]);
    });

    test('左右两列数字保留原样（left 是主数字，right 是副说明）', () {
      final StudyRecordResult r = StudyRecordService.parse(_realBody);
      final StudyRecordItem video = r.items[1];
      expect(video.left, '完成 67/67');
      expect(video.right, isEmpty);
      final StudyRecordItem visit = r.items[3];
      expect(visit.left, '本月 0');
      expect(visit.right, '共计 161');
      expect(video.image, contains('zy_04.png'));
    });

    test('有 url 的才算可下钻', () {
      final StudyRecordResult r = StudyRecordService.parse(_realBody);
      expect(r.items[0].hasDetail, isFalse, reason: '奖励没有明细页');
      expect(r.items[1].hasDetail, isTrue);
      expect(r.items[4].hasDetail, isFalse);
      expect(r.items[3].url, contains('visitStatistic_user'));
    });

    test('result≠1 / 非 JSON / 缺 data 都当错误', () {
      expect(StudyRecordService.parse('{"result":0}').error, isNotNull);
      expect(StudyRecordService.parse('<html>').error, isNotNull);
      expect(StudyRecordService.parse('{"result":1}').error, isNotNull);
      expect(StudyRecordService.parse('{"result":1,"data":[]}').error, contains('没有'));
    });
  });

  group('URL 与取数', () {
    test('只带 courseId/classId（不需要 enc/openc）', () {
      final Uri u = StudyRecordService.uri(_item);
      expect(u.path, '/phone/moocAnalysis/stu/study-record-v3');
      expect(u.queryParameters['courseId'], '930000003');
      expect(u.queryParameters['classId'], '920000002');
      expect(u.queryParameters.containsKey('enc'), isFalse);
    });

    test('未登录不发请求', () async {
      bool called = false;
      final StudyRecordResult r = await StudyRecordService.fetch(
        _item,
        cookie: '',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
          called = true;
          return null;
        },
      );
      expect(called, isFalse);
      expect(r.error, contains('未登录'));
    });

    test('fetch 正常解析', () async {
      final StudyRecordResult r = await StudyRecordService.fetch(
        _item,
        cookie: '_uid=900000001',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
          expect(uri.toString(), contains('study-record-v3'));
          return _realBody;
        },
      );
      expect(r.items.length, 5);
    });
  });
}