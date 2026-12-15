import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/course_info_api.dart';

/// 「更多」页原生接口的解析回归。
///
/// 夹具是从真机（Android 13 / 学习通 7.0.6）抓包拿到的**真实响应**，
/// 只删了部分成员条目以控制长度。
const String _detailsBody = '''
{"data":[
 {"subtitle":[{"describe":"示例师范大学","needStyle":""}],"right":"","title":"课程简介"},
 {"subtitle":[
   {"describe":"章节任务点：25%","needStyle":"按视频，音频类型任务点的完成个数计分，全部完成得满分"},
   {"describe":"章节测验: 30%","needStyle":"所有章节测验类型任务点的平均分"},
   {"describe":"考试: 40%","needStyle":"按在线考试的平均分计分"},
   {"describe":"阅读: 5%","needStyle":"按阅读课程中阅读材料的时长计分"}],
  "right":96.4,"title":"考核标准"},
 {"subtitle":[{"describe":"开始时间: 2024-02-26 00:00","needStyle":""},
              {"describe":"结束时间: 2024-06-09 23:59","needStyle":""}],
  "right":"","title":"课程时间"},
 {"subtitle":[{"finishStandard":"考试要求：完成任务点80%","describe":"",
               "needStyle":"考试时间：2024-06-10 00:00至2024-06-16 23:59"}],
  "right":"","title":"考试安排"}],
 "retire":0,"status":true}
''';

const String _teachersBody = '''
{"result":1,"data":{"teamAssistantData":[],"clazzId":920000002,"count":2,
 "teamTeacherData":[
  {"img":"https://photo.chaoxing.com/p/910000102_80","role":1,"loginName":"","name":"2024春","personId":910000103,"userId":"910000102"},
  {"img":"https://photo.chaoxing.com/p/910000101_80","role":1,"loginName":"","name":"李老师","personId":910000006,"userId":"910000101"}],
 "courseId":930000003}}
''';

const String _studentsBody = '''
{"result":1,"data":{"pageCount":3,"lastClazzPersonId":910000007,"pageSize":20,"page":1,
 "list":[
  {"uid":"900000002","averageWork":0,"img":"https://photo.chaoxing.com/p/900000002_80","role":4,"integral":"0.0","isGroupLeader":false,"name":"王超","personId":910000003,"url":"https://mobilelearn.chaoxing.com/widget/userStudyInfo/studyInfo?courseId=930000003&classId=920000002&uid=900000002"},
  {"uid":"900000003","img":"https://photo.chaoxing.com/p/900000003_80","role":4,"integral":"12.5","name":"杨婷钰","personId":910000005,"url":"https://mobilelearn.chaoxing.com/widget/userStudyInfo/studyInfo?courseId=930000003&classId=920000002&uid=900000003"},
  {"uid":"900000004","img":"","role":4,"integral":0,"name":"郭嘉渲","personId":910000004,"url":""}]}}
''';

const CourseItem _item = CourseItem(
  clazzId: 920000002,
  courseId: 930000003,
  courseName: '人力资源招聘与选拔',
  personId: '910000001',
);

void main() {
  group('课程信息（coursedetails-std-client）', () {
    test('四块全解析：简介 / 考核标准 / 课程时间 / 考试安排', () {
      final CourseInfoResult r = CourseInfoService.parseDetails(_detailsBody);
      expect(r.ok, isTrue);
      expect(r.sections.map((CourseInfoSection s) => s.title).toList(), <String>[
        '课程简介', '考核标准', '课程时间', '考试安排',
      ]);
      expect(r.sections[0].lines.single.text, '示例师范大学');
    });

    test('考核标准带右侧得分（right 是数字也要取到）', () {
      final CourseInfoResult r = CourseInfoService.parseDetails(_detailsBody);
      final CourseInfoSection score = r.sections[1];
      expect(score.right, '96.4');
      expect(score.lines.length, 4);
      expect(score.lines.first.text, '章节任务点：25%');
      expect(score.lines.first.hint, contains('完成个数计分'));
    });

    test('考试安排里 describe 为空、只有 needStyle 时也不丢块', () {
      final CourseInfoResult r = CourseInfoService.parseDetails(_detailsBody);
      final CourseInfoSection exam = r.sections[3];
      expect(exam.lines.length, 1);
      expect(exam.lines.single.text, isEmpty);
      expect(exam.lines.single.hint, contains('2024-06-10'));
    });

    test('坏响应给错误，不返回半成品', () {
      expect(CourseInfoService.parseDetails('<html>').error, isNotNull);
      expect(CourseInfoService.parseDetails('{"data":[]}').error, contains('没有'));
    });

    test('URL 三个参数齐全（courseId / classId / cpi）', () {
      final Uri u = CourseInfoService.detailsUri(_item);
      expect(u.path, '/phone/moocAnalysis/coursedetails-std-client');
      expect(u.queryParameters['courseId'], '930000003');
      expect(u.queryParameters['classId'], '920000002');
      expect(u.queryParameters['cpi'], '910000001');
      expect(u.queryParameters['view'], 'json');
    });
  });

  group('班级成员（getallteacher_stu / getclassperson）', () {
    test('教师：userId 当 uid，role=1', () {
      final List<ClassMember> t = CourseInfoService.parseTeachers(_teachersBody);
      expect(t.length, 2);
      expect(t.first.uid, '910000102');
      expect(t.first.name, '2024春');
      expect(t.first.isTeacher, isTrue);
      expect(t.last.name, '李老师');
    });

    test('学生：名字/头像/积分/学习页 URL 都带出来', () {
      final ClassMembersResult r = CourseInfoService.parseStudents(_studentsBody);
      expect(r.ok, isTrue);
      expect(r.students.length, 3);
      expect(r.pageCount, 3);
      expect(r.lastClazzPersonId, 910000007);
      final ClassMember a = r.students[1];
      expect(a.uid, '900000003');
      expect(a.name, '杨婷钰');
      expect(a.score, '12.5');
      expect(a.studyUrl, contains('widget/userStudyInfo/studyInfo'));
      expect(r.students[2].score, '0', reason: '数字 0 也要能取');
      expect(r.students[2].studyUrl, isEmpty);
    });

    test('hasMore 看 page < pageCount', () {
      final ClassMembersResult r = CourseInfoService.parseStudents(_studentsBody);
      expect(r.hasMore, isTrue);
      expect(r.copyWith(page: 3).hasMore, isFalse);
    });

    test('result≠1 / 非 JSON 都当错误', () {
      expect(CourseInfoService.parseStudents('{"result":0}').error, isNotNull);
      expect(CourseInfoService.parseStudents('<html>').error, isNotNull);
      expect(CourseInfoService.parseTeachers('<html>'), isEmpty);
    });

    test('两个 URL 的参数与抓包一致', () {
      final Uri t = CourseInfoService.teachersUri(_item);
      expect(t.path, '/teachingClassPhoneManage/phone/getallteacher_stu');
      expect(t.queryParameters['courseId'], '930000003');
      expect(t.queryParameters['clazzId'], '920000002');

      final Uri s = CourseInfoService.studentsUri(_item, page: 2, pageSize: 20, lastClazzPersonId: 910000007);
      expect(s.path, '/teachingClassPhoneManage/phone/getclassperson');
      expect(s.queryParameters['innerGroupId'], '-1');
      expect(s.queryParameters['isStudent'], '1');
      expect(s.queryParameters['page'], '2');
      expect(s.queryParameters['pageSize'], '20');
      expect(s.queryParameters['lastClazzPersonId'], '910000007');
    });

    test('fetchMembers：未登录不发请求', () async {
      bool called = false;
      final ClassMembersResult r = await CourseInfoService.fetchMembers(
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

    test('fetchMembers：教师 + 第一页学生合并', () async {
      int calls = 0;
      final ClassMembersResult r = await CourseInfoService.fetchMembers(
        _item,
        cookie: '_uid=900000001',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
          calls++;
          if (uri.path.endsWith('getallteacher_stu')) return _teachersBody;
          return _studentsBody;
        },
      );
      expect(calls, 2);
      expect(r.ok, isTrue);
      expect(r.teachers.length, 2);
      expect(r.students.length, 3);
      expect(r.hasMore, isTrue);
    });

    test('fetchStudentsPage：追加而非替换，并带上一页的 lastClazzPersonId', () async {
      final ClassMembersResult first = CourseInfoService.parseStudents(_studentsBody);
      int seenLast = -1;
      final ClassMembersResult r = await CourseInfoService.fetchStudentsPage(
        _item,
        page: 2,
        current: first,
        cookie: '_uid=1',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
          seenLast = int.tryParse(uri.queryParameters['lastClazzPersonId'] ?? '') ?? -1;
          return _studentsBody.replaceFirst('"page":1', '"page":2');
        },
      );
      expect(seenLast, 910000007);
      expect(r.students.length, 6, reason: '追加，不是替换');
      expect(r.page, 2);
    });
  });
}