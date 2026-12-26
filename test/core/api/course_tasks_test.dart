import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/course_tasks.dart';

/// 课程动态任务（`ppt/activeAPI/taskactivelist`）的 URL / 解析 / 取数回归。
///
/// 夹具按 7.0.6 真机实测响应的字段形状合成（数字 id 全部用 9 开头合成号段）：
///   `{status, result, count, groupList:[…], activeList:[…], ext:{_from_}}`
/// 以及 `j0.f`（7.0.6：`zbh.f`）读取的 `status / errorMsg / activeList / groupList`。
const CourseItem _item = CourseItem(
  clazzId: 920000001,
  courseId: 930000001,
  courseName: '示例课程',
  personId: '910000001',
);

Map<String, Object?> _signIn({
  required String id,
  required String title,
  String subtitle = '结束时间：09-01 10:15',
  int groupId = 2,
  int status = 2,
  int isLook = 1,
  String picUrl = '',
  String url = '',
  String nameFour = '',
  int startTime = 9100000001000,
  int attendNum = 30,
}) =>
    <String, Object?>{
      'id': id,
      'activeType': kTaskActiveSignIn,
      'groupId': groupId,
      'nameOne': title,
      'nameTwo': subtitle,
      'nameFour': nameFour,
      'picUrl': picUrl,
      'url': url,
      'status': status,
      'isLook': isLook,
      'startTime': startTime,
      'releaseNum': 0,
      'attendNum': attendNum,
    };

Map<String, Object?> _groupTask({
  required String id,
  required String title,
  int groupId = 1,
  int status = 1,
}) =>
    <String, Object?>{
      'id': id,
      'activeType': kTaskActiveGroup,
      'groupId': groupId,
      'nameOne': title,
      'nameTwo': '',
      'nameFour': '',
      'picUrl':
          'https://mobilelearn.chaoxing.com/front/mobile/common/images/newActiveIcon80/active_type_35.png?v=4',
      'url': 'https://mobilelearn.chaoxing.com/widget/renwu/attendRenwu'
          '?courseId=930000001&classId=920000001&activeId=$id',
      'status': status,
      'isLook': 1,
      'startTime': 9100000000000,
      'releaseNum': 6,
      'attendNum': 0,
    };

String _body() => jsonEncode(<String, Object?>{
      'status': 1,
      'result': 1,
      'count': 3,
      'groupList': <Object?>[
        <String, Object?>{
          'id': 1,
          'name': '进行中(1)',
          'sort': 0,
          'type': 0,
          'classId': '',
          'courseId': '',
        },
        <String, Object?>{'id': 0, 'name': '未开始(0)', 'sort': 0, 'type': 0},
        <String, Object?>{'id': 2, 'name': '已结束(2)', 'sort': 0, 'type': 0},
      ],
      'activeList': <Object?>[
        _groupTask(id: '9100000000001', title: '分组任务示例'),
        _signIn(
          id: '9100000000002',
          title: '示例签到',
          picUrl:
              'https://mobilelearn.chaoxing.com/front/mobile/common/images/newActiveIcon80/active_type_2_gray.png?v=4',
          url: 'https://mobilelearn.chaoxing.com/newsign/preSign'
              '?courseId=930000001&classId=920000001&activePrimaryId=9100000000002',
        ),
        _signIn(id: '9100000000003', title: '示例签到二', isLook: 0, attendNum: 0),
      ],
      'ext': <String, Object?>{'_from_': 'course_930000001_920000001'},
    });

void main() {
  group('URL', () {
    test('mobilelearn + taskactivelist；uid / cpi 默认取课程 personId，不带 joinclasstime', () {
      final Uri u = CourseTaskService.listUri(_item);
      expect(u.scheme, 'https');
      expect(u.host, 'mobilelearn.chaoxing.com');
      expect(u.path, '/ppt/activeAPI/taskactivelist');
      expect(u.queryParameters['courseId'], '930000001');
      expect(u.queryParameters['classId'], '920000001');
      expect(u.queryParameters['uid'], '910000001');
      expect(u.queryParameters['cpi'], '910000001');
      expect(u.queryParameters.containsKey('joinclasstime'), isFalse);
      expect(u.queryParameters.containsKey('enc'), isFalse);
      expect(u.queryParameters.length, 4);
    });

    test('uid / cpi / joinClazzTime 可覆盖；personId 为空时两个键仍在（值为空）', () {
      final Uri u = CourseTaskService.listUri(
        _item,
        uid: 'uid-x',
        cpi: 'cpi-y',
        joinClazzTime: ' 2026-03-01 10:00:00 ',
      );
      expect(u.queryParameters['uid'], 'uid-x');
      expect(u.queryParameters['cpi'], 'cpi-y');
      expect(u.queryParameters['joinclasstime'], '2026-03-01 10:00:00');

      const CourseRef bare = CourseRef(clazzId: 920000001, courseId: 930000001);
      final Uri v = CourseTaskService.listUri(bare);
      expect(v.queryParameters.containsKey('uid'), isTrue);
      expect(v.queryParameters['uid'], '');
      expect(v.queryParameters.containsKey('cpi'), isTrue);
      expect(v.queryParameters['cpi'], '');
      expect(v.queryParameters.containsKey('joinclasstime'), isFalse);
    });
  });

  group('parse', () {
    test('status=1：读出 activeList / groupList / count / ext._from_', () {
      final CourseTaskList r = CourseTaskService.parse(_body());
      expect(r.ok, isTrue);
      expect(r.error, isNull);
      expect(r.total, 3);
      expect(r.groups.length, 3);
      expect(r.from, 'course_930000001_920000001');
      expect(r.tasks.length, 3);

      final CourseTask first = r.tasks[0];
      expect(first.id, '9100000000001');
      expect(first.activeType, 35);
      expect(first.isGroupTask, isTrue);
      expect(first.isSignIn, isFalse);
      expect(first.typeLabel, '分组任务');
      expect(first.badgeText, '分组\n任务');
      expect(first.nameOne, '分组任务示例');
      expect(first.nameTwo, '');
      expect(first.groupId, 1);
      expect(first.groupName, '进行中(1)');
      expect(first.status, 1);
      expect(first.isEnded, isFalse);
      expect(first.serverUnread, isFalse);
      expect(first.hasOpenUrl, isTrue);
      expect(first.url, contains('/widget/renwu/attendRenwu?'));
      expect(first.picUrl, contains('active_type_35.png'));
      expect(first.startTime, 9100000000000);
      expect(first.releaseNum, 6);
      expect(first.attendNum, 0);
    });

    test('签到：activeType=2、已结束 status=2、副标题直接展示 nameTwo、可未读', () {
      final CourseTaskList r = CourseTaskService.parse(_body());
      final CourseTask second = r.tasks[1];
      expect(second.activeType, kTaskActiveSignIn);
      expect(second.isSignIn, isTrue);
      expect(second.isGroupTask, isFalse);
      expect(second.typeLabel, '签到');
      expect(second.badgeText, '签到');
      expect(second.nameOne, '示例签到');
      expect(second.nameTwo, '结束时间：09-01 10:15');
      expect(second.groupName, '已结束(2)');
      expect(second.status, 2);
      expect(second.isEnded, isTrue);
      expect(second.serverUnread, isFalse);
      expect(second.picUrl, contains('active_type_2_gray.png'));
      expect(second.hasOpenUrl, isTrue);
      expect(second.url, contains('/newsign/preSign?'));
      expect(second.attendNum, 30);

      final CourseTask third = r.tasks[2];
      expect(third.serverUnread, isTrue);
      expect(third.hasOpenUrl, isFalse);
      expect(second.serverUnread, isFalse);
    });

    test('isUnreadAt：官方 M8 口径（status=1 且在最近 7 天内，看本地已读、不看服务端 isLook）', () {
      const int now = 9100000005000;
      CourseTask task({int status = 1, int? startTime, int isLook = 1}) => CourseTask(
            id: '9100000000099',
            status: status,
            startTime: startTime ?? now,
            isLook: isLook,
          );

      expect(task().isUnreadAt(nowMs: now), isTrue);
      expect(task(isLook: 1).isUnreadAt(nowMs: now), isTrue,
          reason: '服务端 isLook=1 不压过本地未读');
      expect(task(isLook: 0).isUnreadAt(nowMs: now), isTrue);
      expect(task().isUnreadAt(nowMs: now, localRead: true), isFalse);
      expect(task(isLook: 0).isUnreadAt(nowMs: now, localRead: true), isFalse);

      // 恰好 7 天前仍算未读（官方是 startTime >= now - 7 天）；再早 1ms 就不算。
      expect(task(startTime: now - kTaskUnreadWindowMs).isUnreadAt(nowMs: now), isTrue);
      expect(
        task(startTime: now - kTaskUnreadWindowMs - 1).isUnreadAt(nowMs: now),
        isFalse,
      );
      // 已结束 / 未开始（status!=1）一律不算未读。
      expect(task(status: 2).isUnreadAt(nowMs: now), isFalse);
      expect(task(status: 0).isUnreadAt(nowMs: now), isFalse);
    });

    test('按 groupList 顺序归并（组内保持 activeList 原顺序）；未匹配任何组的追加在末尾', () {
      final CourseTaskList r = CourseTaskService.parse(jsonEncode(<String, Object?>{
        'status': 1,
        'count': 4,
        'groupList': <Object?>[
          <String, Object?>{'id': 1, 'name': '进行中(1)'},
          <String, Object?>{'id': 2, 'name': '已结束(2)'},
        ],
        'activeList': <Object?>[
          _signIn(id: '9100000000011', title: 'A-组2-先'),
          _groupTask(id: '9100000000012', title: 'B-组1'),
          _signIn(id: '9100000000013', title: 'C-组2-后'),
          _groupTask(id: '9100000000014', title: 'D-孤儿组', groupId: 99),
        ],
      }));
      expect(r.ok, isTrue);
      expect(r.tasks.map((CourseTask t) => t.nameOne).toList(),
          <String>['B-组1', 'A-组2-先', 'C-组2-后', 'D-孤儿组']);
      expect(r.tasks.map((CourseTask t) => t.groupName).toList(),
          <String>['进行中(1)', '已结束(2)', '已结束(2)', '']);
      expect(r.total, 4);
    });

    test('groupList 缺失 / 为空：按 activeList 原顺序返回，groupName 为空', () {
      final CourseTaskList r = CourseTaskService.parse(jsonEncode(<String, Object?>{
        'status': 1,
        'activeList': <Object?>[
          _signIn(id: '9100000000021', title: '第一条'),
          _groupTask(id: '9100000000022', title: '第二条'),
        ],
      }));
      expect(r.ok, isTrue);
      expect(r.tasks.map((CourseTask t) => t.nameOne).toList(), <String>['第一条', '第二条']);
      expect(r.tasks.every((CourseTask t) => t.groupName.isEmpty), isTrue);
      expect(r.total, 2, reason: 'count 缺失时退回任务条数');
      expect(r.from, '');
    });

    test('activeList / groupList 缺失或不是数组：成功且为空', () {
      final CourseTaskList a = CourseTaskService.parse('{"status":1}');
      expect(a.ok, isTrue);
      expect(a.tasks, isEmpty);
      expect(a.groups, isEmpty);
      expect(a.total, 0);

      final CourseTaskList b = CourseTaskService.parse(
        '{"status":1,"activeList":{"oops":1},"groupList":"x","count":0}',
      );
      expect(b.ok, isTrue);
      expect(b.tasks, isEmpty);
      expect(b.total, 0);
    });

    test('宽松解析：数字字段可为字符串、id 数字转字符串、跳过非对象行', () {
      final CourseTaskList r = CourseTaskService.parse(jsonEncode(<String, Object?>{
        'status': 1,
        'count': 9,
        'groupList': <Object?>[
          'not-a-map',
          <String, Object?>{'id': '1', 'name': '进行中(1)', 'sort': '0', 'type': '0'},
        ],
        'activeList': <Object?>[
          'skip-me',
          null,
          <String, Object?>{
            'id': 9100000000031,
            'activeType': '2',
            'groupId': '1',
            'status': '2',
            'isLook': '0',
            'nameOne': '字符串数字字段',
            'nameTwo': '结束时间：09-03 10:15',
            'nameFour': '补充说明',
            'startTime': '9100000003000',
            'attendNum': '7',
            'releaseNum': '3',
          },
        ],
        'ext': <String, Object?>{'_from_': 'loose-1'},
      }));
      expect(r.ok, isTrue);
      expect(r.groups.length, 1);
      expect(r.groups.single.name, '进行中(1)');
      expect(r.tasks.length, 1);
      final CourseTask t = r.tasks.single;
      expect(t.id, '9100000000031');
      expect(t.activeType, 2);
      expect(t.groupId, 1);
      expect(t.groupName, '进行中(1)');
      expect(t.status, 2);
      expect(t.isLook, 0);
      expect(t.serverUnread, isTrue);
      expect(t.nameFour, '补充说明');
      expect(t.startTime, 9100000003000);
      expect(t.attendNum, 7);
      expect(t.releaseNum, 3);
      expect(r.total, 9, reason: 'count 比条目多时以 count 为准');
      expect(r.from, 'loose-1');
    });

    test('未知 activeType / 无 picUrl：兜底为「活动」，仍可打开 http(s) 地址', () {
      final CourseTaskList r = CourseTaskService.parse(jsonEncode(<String, Object?>{
        'status': 1,
        'activeList': <Object?>[
          <String, Object?>{
            'id': 9100000000041,
            'activeType': 999,
            'nameOne': '其它课堂活动',
            'url': 'https://mobilelearn.chaoxing.com/example/active?id=9100000000041',
          },
        ],
      }));
      final CourseTask t = r.tasks.single;
      expect(t.typeLabel, '活动');
      expect(t.badgeText, '活动');
      expect(t.isSignIn, isFalse);
      expect(t.isGroupTask, isFalse);
      expect(t.hasOpenUrl, isTrue);
    });

    test('status≠1：errorMsg 优先，其次 msg；空给通用文案', () {
      expect(
        CourseTaskService.parse(
          '{"status":0,"result":1,"msg":"参数错误","errorMsg":"课程不存在"}',
        ).error,
        '课程不存在',
      );
      expect(
        CourseTaskService.parse('{"status":2,"msg":"活动已下线"}').error,
        '活动已下线',
      );
      expect(
        CourseTaskService.parse('{"status":0}').error,
        '接口返回失败（status≠1）',
      );
      expect(
        CourseTaskService.parse('{"status":0,"msg":"success"}').error,
        '接口返回失败（status≠1）',
      );
    });

    test('非 JSON → 错误；status 缺失时退回看 result；status 优先于 result', () {
      expect(CourseTaskService.parse('<html>').error, '响应不是 JSON');
      final CourseTaskList fallback =
          CourseTaskService.parse('{"result":1,"activeList":[]}');
      expect(fallback.ok, isTrue);
      final CourseTaskList statusWins =
          CourseTaskService.parse('{"result":0,"status":1,"activeList":[]}');
      expect(statusWins.ok, isTrue);
    });
  });

  group('fetch', () {
    test('注入 get：带 cookie + 任务接口 Referer；URL 参数正确；解析成功', () async {
      Uri? seen;
      String? seenCookie;
      Map<String, String>? seenHeaders;
      final CourseTaskList r = await CourseTaskService.fetch(
        _item,
        cookie: '_uid=900000001',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
          seen = uri;
          seenCookie = cookie;
          seenHeaders = headers;
          return _body();
        },
      );
      expect(r.ok, isTrue);
      expect(r.tasks.length, 3);
      expect(seen!.host, 'mobilelearn.chaoxing.com');
      expect(seen!.queryParameters['uid'], '910000001');
      expect(seen!.queryParameters['cpi'], '910000001');
      expect(seenCookie, '_uid=900000001');
      expect(seenHeaders!['Referer'], 'https://mooc1.chaoxing.com/');
      expect(seenHeaders!['User-Agent'], isNotEmpty);
    });

    test('未登录不发请求；接口无响应 → 统一错误文案', () async {
      int calls = 0;
      final CourseTaskList noLogin = await CourseTaskService.fetch(
        _item,
        cookie: '',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
          calls++;
          return _body();
        },
      );
      expect(noLogin.ok, isFalse);
      expect(noLogin.error, contains('未登录'));
      expect(calls, 0);

      final CourseTaskList empty = await CourseTaskService.fetch(
        _item,
        cookie: '_uid=900000001',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async => null,
      );
      expect(empty.ok, isFalse);
      expect(empty.error, '任务接口没响应');
      expect(empty.tasks, isEmpty);
    });
  });
}
