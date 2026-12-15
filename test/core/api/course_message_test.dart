import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/course_detail.dart';
import 'package:study_app/core/api/notice_api.dart';

/// 课程列表样本：结构参照 7.0.6 响应（`backclazzdata`），裁到最小。
const String _courseBody = '''
{"result":1,"msg":"获取成功","mcode":"002","createcourse":0,"hasMore":0,
 "channelList":[
  {"cfid":-1,"catalogId":920000031,"cataid":"920000021","key":920000031,"norder":0,
   "content":{"cfid":920000031,"uid":"900000001","createtime":1758253904000,
              "puid":"900000001","pid":0,"folderName":"其他","cpi":910000001,"shareType":10}},
  {"cfid":920000032,"catalogId":920000033,"cataid":"920000022","key":2,"norder":1,
   "content":{"cfid":920000032,"uid":"900000001","puid":"900000001","pid":0,
              "folderName":"2027届","cpi":910000001,"shareType":10}},
  {"cfid":920000032,"catalogId":920000034,"cataid":"920000023","key":3,"norder":2,
   "content":{
     "studentcount":68,"chatid":"950000000000002","isFiled":0,"isthirdaq":0,
     "isstart":true,"isretire":-1,"name":"示例课程-0001A",
     "beginDate":"2026-03-31 15:51","endDate":"2028-03-31 15:51",
     "course":{"data":[{"createtime":1774943489000,"teacherfactor":"示例教师",
       "schools":"示例大学",
       "imageurl":"https://p.ananas.chaoxing.com/star3/origin/90000000.jpg",
       "name":"示例课程","id":930000004}]},
     "roletype":3,"id":920000010,"state":0,"cpi":910000001,
     "bbsid":"90000000000000000000000000000005","isSquare":0}}
 ]}
''';

void main() {
  group('CourseService.parse', () {
    test('文件夹与课程分别解析', () {
      final CourseListResult r = CourseService.parse(_courseBody, fetchedAt: 1);
      expect(r.ok, isTrue);
      expect(r.courses.length, 1, reason: '两个文件夹不算课程');
      expect(r.folders, <String>['其他', '2027届']);
      final CourseItem c = r.courses.single;
      expect(c.clazzId, 920000010);
      expect(c.courseId, 930000004);
      expect(c.courseName, '示例课程');
      expect(c.className, '示例课程-0001A');
      expect(c.teacher, '示例教师');
      expect(c.school, '示例大学');
      expect(c.studentCount, 68);
      expect(c.isStart, isTrue);
      expect(c.personId, '910000001');
      expect(c.beginDate, '2026-03-31 15:51');
      expect(c.hasCover, isTrue);
    });

    test('课程页 URL 用 stucoursemiddle（实测能出课程首页）', () {
      final CourseItem c = CourseService.parse(_courseBody).courses.single;
      final String url = c.pageUrl(userId: '900000001');
      expect(url, contains('mooc1.chaoxing.com/visit/stucoursemiddle'));
      expect(url, contains('courseid=930000004'));
      expect(url, contains('clazzid=920000010'));
      expect(url, contains('personid=910000001'));
      expect(url, contains('userId=900000001'));
      expect(url.contains('studentstudy'), isFalse, reason: '缺 enc 会跳温馨提示');
    });

    test('isstart 可能是 1/"1"/true', () {
      for (final String v in <String>['true', '1', '"1"']) {
        final String body = _courseBody.replaceFirst('"isstart":true', '"isstart":$v');
        expect(CourseService.parse(body).courses.single.isStart, isTrue, reason: v);
      }
      final String off = _courseBody.replaceFirst('"isstart":true', '"isstart":0');
      expect(CourseService.parse(off).courses.single.isStart, isFalse);
    });

    test('分组：课程按频道 cfid 挂到对应文件夹', () {
      final CourseListResult r = CourseService.parse(_courseBody);
      final Map<String, List<CourseItem>> g = r.grouped();
      expect(g.keys.toList(), <String>['2027届']);
      expect(g['2027届']!.length, 1);
    });

    test('result≠1 带回错误信息', () {
      final CourseListResult r = CourseService.parse('{"result":0,"msg":"登录失效"}');
      expect(r.ok, isFalse);
      expect(r.error, '登录失效');
    });

    test('非 JSON / 缺 channelList 不抛异常', () {
      expect(CourseService.parse('<html>').ok, isFalse);
      expect(CourseService.parse('{"result":1}').ok, isFalse);
      expect(CourseService.parse('{"result":1,"channelList":[]}').isEmpty, isTrue);
    });

    test('未登录时 fetch 直接给出原因，不发请求', () async {
      bool called = false;
      final CourseListResult r = await CourseService.fetch(
        cookie: '',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
          called = true;
          return '';
        },
      );
      expect(called, isFalse);
      expect(r.error, contains('未登录'));
    });

    test('fetch 会把 cookie 带上并解析', () async {
      String? seen;
      final CourseListResult r = await CourseService.fetch(
        cookie: '_uid=900000001; UID=900000001',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
          seen = cookie;
          expect(uri.toString(), contains('backclazzdata'));
          return _courseBody;
        },
      );
      expect(seen, contains('_uid=900000001'));
      expect(r.courses.length, 1);
    });
  });

  group('NoticeService', () {
    test('URL 与 PC 端一致（token/_time，无签名）', () {
      final Uri u = NoticeService.listUri(
          puid: '900000001', pageSize: 20, nowMs: 1700000000000);
      expect(u.host, 'notice.chaoxing.com');
      expect(u.path, '/apis/notice/pullNoticeData_v2');
      expect(u.queryParameters['puid'], '900000001');
      expect(u.queryParameters['token'], 'cxxxt1993');
      expect(u.queryParameters['_time'], '1700000000000');
      expect(u.queryParameters['pageSize'], '20');
      expect(u.queryParameters.containsKey('sign'), isFalse);
    });

    test('解析列表（字段名对齐 PC 的 T_Notice）', () {
      const String body = '''
{"result":1,"data":[
 {"id":"1001","idCode":"abc","title":"放假通知","content":"<p>1 月 1 日放假&nbsp;</p>",
  "createrName":"教务处","sendTime":1797130000000,"isread":0,"count_all":10,"count_read":3},
 {"id":"1002","title":"已读的" ,"content":"无","createrName":"辅导员",
  "sendTime":1797000000,"isread":1}
]}
''';
      final NoticeResult r = NoticeService.parse(body);
      expect(r.ok, isTrue);
      expect(r.notices.length, 2);
      final NoticeItem a = r.notices.first;
      expect(a.title, '放假通知');
      expect(a.senderName, '教务处');
      expect(a.read, isFalse);
      expect(a.detailUrl, 'https://notice.chaoxing.com/pc/notice/abc/detail');
      expect(a.summary.contains('<'), isFalse, reason: '摘要要去 HTML 标签');
      expect(a.summary.contains('&nbsp;'), isFalse);
      final NoticeItem b = r.notices.last;
      expect(b.read, isTrue);
      expect(b.sendTime, 1797000000000, reason: '秒级时间戳要 ×1000');
    });

    test('803001 这类错误要带出错误码', () {
      final NoticeResult r =
          NoticeService.parse('{"result":0,"errorMsg":"请求出错[803001]"}');
      expect(r.ok, isFalse);
      expect(r.errorCode, '803001');
      expect(r.error, contains('803001'));
    });

    test('data 为空时不算错', () {
      final NoticeResult r = NoticeService.parse('{"result":1,"data":[]}');
      expect(r.ok, isTrue);
      expect(r.isEmpty, isTrue);
    });

    test('没有 cookie 时不发请求', () async {
      bool called = false;
      final NoticeResult r = await NoticeService.fetch(
        cookie: '',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
          called = true;
          return '';
        },
      );
      expect(called, isFalse);
      expect(r.error, contains('未登录'));
    });

    test('⚠ 本机网络的真实响应（803001）要能诊断出来', () async {
      // 这条是错误响应的原样样本，回归"错误要如实显示"。
      final NoticeResult r = await NoticeService.fetch(
        cookie: '_uid=900000001',
        puid: '900000001',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async =>
            '{"result":0,"errorMsg":"请求出错[803001]"}',
      );
      expect(r.ok, isFalse);
      expect(r.errorCode, '803001');
    });
  });

  group('课程入口链接（enc/openc）', () {
    const String htmlFixture = '''
<html><body>
<a data="/work/getAllWork?classId=920000010&courseId=930000004&isdisplaytable=2&mooc=1&ut=s&enc=90000000000000000000000000000001&cpi=910000001&openc=90000000000000000000000000000002">作业</a>
<a data="/exam-ans/exam/test?classId=920000010&courseId=930000004&ut=s&enc=90000000000000000000000000000001&cpi=910000001&openc=90000000000000000000000000000002">考试</a>
</body></html>
''';

    test('从课程首页 HTML 里取 enc / openc', () {
      final ({String enc, String openc}) t = CourseService.parseTokens(htmlFixture);
      expect(t.enc, '90000000000000000000000000000001');
      expect(t.openc, '90000000000000000000000000000002');
    });

    test('页面里没有 token 时返回空（调用方报错，不猜）', () {
      final ({String enc, String openc}) t = CourseService.parseTokens('<html>温馨提示</html>');
      expect(t.enc, isEmpty);
      expect(t.openc, isEmpty);
    });

    test('各入口 URL 都带 enc + openc（缺一即「温馨提示」）', () {
      final CourseLinks l = CourseLinks(
        courseId: 930000004,
        clazzId: 920000010,
        cpi: '910000001',
        enc: 'e' * 32,
        openc: 'o' * 32,
      );
      expect(l.valid, isTrue);
      for (final String url in <String>[
        l.work, l.exam, l.data, l.discuss, l.notice, l.stats, l.homeV2,
      ]) {
        expect(url, contains('enc=${l.enc}'), reason: url);
        expect(url, contains('openc=${l.openc}'), reason: url);
      }
      expect(l.work, contains('/work/getAllWork'));
      expect(l.exam, contains('/exam-ans/exam/test'));
      expect(l.data, contains('/mooc-ans/coursedata'));
      expect(l.discuss, contains('/mooc-ans/bbscircle/grouptopic'));
      expect(l.notice, contains('/mooc-ans/schoolCourseInfo/getNotifyList'));
      expect(l.stats, contains('/mooc-ans/moocAnalysis/statistics-std'));
    });

    test('homeV2 指向 mooc2 门户（enc 与 v1 不同，别混用）', () {
      const CourseLinks l = CourseLinks(
          courseId: 1, clazzId: 2, cpi: '3', enc: 'a', openc: 'b');
      expect(l.homeV2, contains('mycourse/studentcourse'));
      expect(l.homeV2, contains('v=2'));
      expect(l.homeV2, contains('fromMiddle=1'));
    });

    test('resolveLinks：解析成功并缓存', () async {
      final CourseItem item = CourseService.parse(_courseBody).courses.single;
      CourseService.clearLinksCache();
      int calls = 0;
      final ({CourseLinks? links, String? error}) r =
          await CourseService.resolveLinks(
        item,
        cookie: '_uid=900000001',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
          calls++;
          expect(uri.toString(), contains('visit/stucoursemiddle'));
          expect(uri.toString(), contains('clazzid=920000010'));
          return htmlFixture;
        },
      );
      expect(r.error, isNull);
      expect(r.links!.enc, '90000000000000000000000000000001');
      expect(CourseService.cachedLinks(item.clazzId), isNotNull);

      // 第二次走缓存，不再请求
      await CourseService.resolveLinks(item, cookie: '_uid=1',
          get: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
        calls++;
        return htmlFixture;
      });
      expect(calls, 1);
    });

    test('resolveLinks：页面里没 token 要报错而不是拼坏链接', () async {
      final CourseItem item = CourseService.parse(_courseBody).courses.single;
      CourseService.clearLinksCache();
      final ({CourseLinks? links, String? error}) r =
          await CourseService.resolveLinks(
        item,
        cookie: '_uid=900000001',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async =>
            '<html>温馨提示</html>',
      );
      expect(r.links, isNull);
      expect(r.error, contains('没找到 enc/openc'));
    });

    test('封面小图：star3/origin → star4/<hash>/138_78c', () {
      final CourseItem c = CourseService.parse(_courseBody).courses.single;
      expect(c.coverThumb,
          'https://p.ananas.chaoxing.com/star4/90000000/138_78c.jpg',
          reason: '夹具里 hash 是 90000000');
      const CourseItem real = CourseItem(
        clazzId: 1,
        courseId: 2,
        courseName: 'n',
        coverUrl:
            'https://p.ananas.chaoxing.com/star3/origin/90000000000000000000000000000006.jpg',
      );
      expect(real.coverThumb,
          'https://p.ananas.chaoxing.com/star4/90000000000000000000000000000006/138_78c.jpg');
    });

    test('封面不是 star3 形态时原样返回', () {
      const CourseItem c = CourseItem(
          clazzId: 1, courseId: 2, courseName: 'n', coverUrl: 'https://x/y.png');
      expect(c.coverThumb, 'https://x/y.png');
      expect(const CourseItem(clazzId: 1, courseId: 2, courseName: 'n').coverThumb,
          isEmpty);
    });

    test('图片必须带 Referer（否则 p.ananas 回 403）', () {
      expect(CourseService.imageHeaders['Referer'], isNotNull);
      expect(CourseService.imageHeaders['Referer'], contains('chaoxing.com'));
    });
  });

  group('班级详情（教师 puid / 头像）', () {
    const String body = '''
{"result":1,"msg":"获取成功","data":{"studentcount":68,
 "name":"示例课程-0001A","creatoruserid":"910000104",
 "course":{"data":[{"imageurl":"https://p.ananas.chaoxing.com/star3/origin/90000000.jpg",
                    "name":"示例课程","id":930000004}]},
 "courseid":930000004},"errorMsg":null}
''';

    test('解析出教师 puid / 学生数 / 封面', () {
      final CourseClassDetail? d = CourseDetailService.parse(body, clazzId: 920000010);
      expect(d, isNotNull);
      expect(d!.teacherPuid, '910000104');
      expect(d.hasTeacher, isTrue);
      expect(d.studentCount, 68);
      expect(d.className, '示例课程-0001A');
      expect(d.coverUrl, contains('star3/origin'));
      expect(d.teacherAvatar, 'https://photo.chaoxing.com/p/910000104_120');
    });

    test('result≠1 或非 JSON 返回 null（不猜）', () {
      expect(CourseDetailService.parse('{"result":0}', clazzId: 1), isNull);
      expect(CourseDetailService.parse('<html>', clazzId: 1), isNull);
    });

    test('头像 URL 与 PC 客户端一致（photo.chaoxing.com/p/<puid>_<size>）', () {
      expect(CourseDetailService.avatarUrlFor('910000104', size: 80),
          'https://photo.chaoxing.com/p/910000104_80');
      expect(CourseDetailService.avatarUrlFor(''), isEmpty);
    });

    test('详情接口 URL 带 fid/courseId/classId', () {
      final CourseItem item = CourseService.parse(_courseBody).courses.single;
      final String u = CourseDetailService.detailUri(item).toString();
      expect(u, contains('mobilelearn.chaoxing.com/v2/apis/class/getClassDetail'));
      expect(u, contains('courseId=930000004'));
      expect(u, contains('classId=920000010'));
    });

    test('ensure 会缓存，重复调用只请求一次', () async {
      final CourseItem item = CourseService.parse(_courseBody).courses.single;
      final CourseDetailService svc = CourseDetailService.instance;
      svc.debugReset();
      int calls = 0;
      Future<CourseClassDetail?> run() => svc.ensure(
            item,
            cookie: '_uid=1',
            get: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
              calls++;
              // 请求要带手机 UA（这个接口按移动端形态给数据）
              expect(headers?['User-Agent'], contains('Android'));
              return body;
            },
          );
      final CourseClassDetail? a = await run();
      final CourseClassDetail? b = await run();
      expect(calls, 1);
      expect(a!.teacherPuid, '910000104');
      expect(b!.teacherPuid, '910000104');
      expect(svc.cachedCount, 1);
    });
  });

  test('错误码解析：jsonEncode 往返不是必须的，但 Map 结构要稳', () {
    final Map<String, Object?> m = jsonDecode('{"result":1,"data":[]}') as Map<String, Object?>;
    expect(m['result'], 1);
  });
}