import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/net/cx_http.dart';

/// 「我教的课」与学生课同在一条 APK 接口里下发
/// （`mycourse/backclazzdata?view=json&getTchClazzType=1&needSection=1`），
/// 教师条目的形态是 `key=tea_<courseId>` + `content.dtype=Course` + `content.clazz[]`。
void main() {
  const String body = '''
{"result":1,"msg":"获取成功","channelList":[
  {"cfid":-1,"content":{"cfid":11,"folderName":"公选课"}},
  {"cfid":11,"content":{"id":5001,"name":"班级甲","cpi":3001,"studentcount":20,"isstart":1,
    "course":{"data":[{"id":9001,"name":"课程甲","teacherfactor":"李老师","schools":"某大学",
      "imageurl":"https://p.ananas.chaoxing.com/star3/origin/aaa.jpg","belongSchoolId":"1"}]}}},
  {"cfid":-1,"key":"tea_9002","content":{"dtype":"Course","name":"课程乙","id":9002,"roletype":1,
    "teacherfactor":"测试","cpi":3002,"belongSchoolId":"0",
    "imageurl":"https://p.ananas.chaoxing.com/star3/origin/bbb.png",
    "clazz":[{"clazzId":5002,"clazzName":"默认班级","clazzStudentCount":1,"state":0}]}}
]}
''';

  group('parse：我教的课（APK JSON）', () {
    test('教师条目进 teaching，学生条目照旧进 courses', () {
      final CourseListResult r = CourseService.parse(body, fetchedAt: 7);
      expect(r.ok, isTrue);
      expect(r.courses.length, 1);
      expect(r.teaching.length, 1);

      final CourseItem s = r.courses.single;
      expect(s.courseName, '课程甲');
      expect(s.clazzId, 5001);
      expect(s.folderName, '公选课');
      expect(s.isTeaching, isFalse);

      final CourseItem t = r.teaching.single;
      expect(t.courseId, 9002);
      // 教师条目 content.id 是课程 id，班级在 clazz[0]
      expect(t.clazzId, 5002);
      expect(t.courseName, '课程乙');
      expect(t.className, '默认班级');
      expect(t.teacher, '测试');
      expect(t.personId, '3002');
      expect(t.studentCount, 1);
      expect(t.isTeaching, isTrue);
      expect(t.openUrl, contains('/course/phone/tchclazzlist'));
      expect(t.openUrl, contains('courseId=9002'));
      expect(t.openUrl, contains('cpi=3002'));
    });

    test('文件夹条目不会被当成教师课', () {
      final CourseListResult r = CourseService.parse(body);
      expect(r.folders, <String>['公选课']);
      expect(r.teaching.length, 1);
    });

    test('没有教师条目时 teaching 为空', () {
      const String studentOnly = '''
{"result":1,"channelList":[
  {"cfid":-1,"content":{"id":5001,"name":"班级甲",
    "course":{"data":[{"id":9001,"name":"课程甲"}]}}}
]}
''';
      final CourseListResult r = CourseService.parse(studentOnly);
      expect(r.courses.length, 1);
      expect(r.teaching, isEmpty);
    });

    test('接口地址是 APK 口径（带 getTchClazzType）', () {
      final Uri u = CourseService.listUri();
      expect(u.path, contains('/mycourse/backclazzdata'));
      expect(u.queryParameters['getTchClazzType'], '1');
      expect(u.queryParameters['needSection'], '1');
    });
  });

  group('缓存与序列化', () {
    test('teaching 能写入缓存再读回（学生课可以为空）', () {
      final CourseListResult r =
          CourseService.parse(body, fetchedAt: 123).copyWith(courses: const <CourseItem>[]);
      expect(r.isEmpty, isFalse);
      final CourseListResult? back = CourseListResult.decode(r.encode());
      expect(back, isNotNull);
      expect(back!.courses, isEmpty);
      expect(back.teaching.single.courseName, '课程乙');
      expect(back.teaching.single.isTeaching, isTrue);
      expect(back.teaching.single.openUrl, contains('tchclazzlist'));
      expect(back.fetchedAt, 123);
    });

    test('旧缓存（没有 teaching 字段）照常读回', () {
      const String legacy =
          '{"v":1,"at":9,"folders":[],"courses":[{"clazzId":1,"courseId":2,"courseName":"旧课"}]}';
      final CourseListResult? back = CourseListResult.decode(legacy);
      expect(back, isNotNull);
      expect(back!.courses.single.courseName, '旧课');
      expect(back.courses.single.isTeaching, isFalse);
      expect(back.teaching, isEmpty);
    });
  });

  group('CxHttp.sanitizeCookie', () {
    test('去掉非 ASCII（含日志/聊天里粘进来的省略号）与换行', () {
      const String raw = 'a=1; uf=dead…beef; b=\u0000x\n; c=中文';
      final String clean = CxHttp.sanitizeCookie(raw);
      expect(clean, 'a=1; uf=deadbeef; b=x; c=');
      expect(clean.codeUnits.every((int c) => c >= 0x20 && c <= 0x7E), isTrue);
    });

    test('正常 cookie 原样返回', () {
      const String raw = '_uid=1; vc3=abc%2B; p_auth_token=x.y.z';
      expect(CxHttp.sanitizeCookie(raw), raw);
    });
  });
}
