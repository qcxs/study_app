import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/course_tasks.dart';
import 'package:study_app/core/settings/course_task_reads.dart';
import 'package:study_app/core/ui/cx_image.dart';
import 'package:study_app/features/course/course_tasks_page.dart';

const CourseItem _item = CourseItem(
  clazzId: 920000001,
  courseId: 930000001,
  courseName: '示例课程',
  personId: '910000001',
);

CourseTask _groupTask() => const CourseTask(
      id: '9100000000001',
      activeType: kTaskActiveGroup,
      groupId: 1,
      groupName: '进行中(1)',
      nameOne: '分组任务示例',
      picUrl: '',
      url: 'https://mobilelearn.chaoxing.com/widget/renwu/attendRenwu'
          '?courseId=930000001&classId=920000001&activeId=9100000000001',
      status: 1,
      isLook: 1,
      startTime: 9100000000000,
      releaseNum: 6,
    );

CourseTask _signTask({String id = '9100000000002', int isLook = 0}) => CourseTask(
      id: id,
      activeType: kTaskActiveSignIn,
      groupId: 2,
      groupName: '已结束(2)',
      nameOne: '示例签到',
      nameTwo: '结束时间：09-01 10:15',
      picUrl: '',
      url: 'https://mobilelearn.chaoxing.com/newsign/preSign'
          '?courseId=930000001&classId=920000001&activePrimaryId=$id',
      status: 2,
      isLook: isLook,
      startTime: 9100000001000,
      attendNum: 30,
    );

CourseTask _plainTask() => const CourseTask(
      id: '9100000000003',
      activeType: 999,
      nameOne: '无地址活动',
      status: 2,
      isLook: 1,
    );

class _FakeTasksApi {
  int calls = 0;
  bool failFirst = false;
  List<CourseTask> tasks = <CourseTask>[_groupTask(), _signTask(), _plainTask()];

  Future<CourseTaskList> fetch(CourseIdentity item) async {
    calls++;
    if (failFirst) {
      failFirst = false;
      return const CourseTaskList(error: '模拟网络错误');
    }
    return CourseTaskList(tasks: tasks, total: tasks.length);
  }
}

Future<_FakeTasksApi> _pump(
  WidgetTester tester, {
  _FakeTasksApi? api,
  List<CourseTask>? opened,
  CourseTaskReads? reads,
}) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final _FakeTasksApi fake = api ?? _FakeTasksApi();
  await tester.pumpWidget(MaterialApp(
    home: CourseTasksPage(
      item: _item,
      fetch: fake.fetch,
      open: (BuildContext context, CourseTask task) async {
        opened?.add(task);
      },
      reads: reads ?? CourseTaskReads.memory(),
    ),
  ));
  await tester.pumpAndSettle();
  return fake;
}

void main() {
  testWidgets('列表：显示任务标题 / 副标题 / 兜底图标 / 未读点 / 计数', (WidgetTester tester) async {
    final _FakeTasksApi fake = await _pump(tester);
    expect(fake.calls, 1);
    expect(find.text('任务'), findsOneWidget);
    expect(find.text('示例课程'), findsOneWidget);
    expect(find.text('共 3 项任务 · 1 条未读'), findsOneWidget);

    expect(find.text('分组任务示例'), findsOneWidget);
    expect(find.text('示例签到'), findsOneWidget);
    expect(find.text('结束时间：09-01 10:15'), findsOneWidget);
    expect(find.text('无地址活动'), findsOneWidget);
    expect(find.text('分组\n任务'), findsOneWidget);
    expect(find.text('签到'), findsOneWidget);
    expect(find.text('活动'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('task:9100000000001')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('task-unread:9100000000001')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('task-unread:9100000000002')), findsNothing);
    expect(find.byKey(const ValueKey<String>('task-unread:9100000000003')), findsNothing);
    expect(find.textContaining('由老师发布'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('点任务：把服务端 url 原样交给打开回调（签到 / 分组任务）', (WidgetTester tester) async {
    final List<CourseTask> opened = <CourseTask>[];
    final _FakeTasksApi fake = await _pump(tester, opened: opened);

    await tester.tap(find.text('示例签到'));
    await tester.pumpAndSettle();
    expect(opened.length, 1);
    expect(opened.single.id, '9100000000002');
    expect(opened.single.url, contains('/newsign/preSign?'));
    expect(fake.calls, 2, reason: '从活动页返回后自动刷新一次');

    await tester.tap(find.text('分组任务示例'));
    await tester.pumpAndSettle();
    expect(opened.length, 2);
    expect(opened.last.id, '9100000000001');
    expect(opened.last.url, contains('/widget/renwu/attendRenwu?'));
    expect(fake.calls, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('点未读任务：先写本地已读、红点消失，返回后刷新；再次进入仍为已读', (WidgetTester tester) async {
    final CourseTaskReads reads = CourseTaskReads.memory();
    final List<CourseTask> opened = <CourseTask>[];
    final _FakeTasksApi fake = await _pump(tester, opened: opened, reads: reads);
    expect(find.text('共 3 项任务 · 1 条未读'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('task-unread:9100000000001')), findsOneWidget);

    await tester.tap(find.text('分组任务示例'));
    await tester.pumpAndSettle();
    expect(opened.length, 1);
    expect(reads.isRead('9100000000001'), isTrue);
    expect(fake.calls, 2);
    expect(find.byKey(const ValueKey<String>('task-unread:9100000000001')), findsNothing);
    expect(find.text('共 3 项任务'), findsOneWidget);
    expect(find.textContaining('条未读'), findsNothing);

    // 重新进入页面（同一个本地已读库）：刷新后仍不显示红点。
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, opened: opened, reads: reads, api: fake);
    expect(fake.calls, 3);
    expect(find.byKey(const ValueKey<String>('task-unread:9100000000001')), findsNothing);
    expect(find.text('共 3 项任务'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('没有 url 的任务：点击只提示，不调用打开', (WidgetTester tester) async {
    final List<CourseTask> opened = <CourseTask>[];
    await _pump(tester, opened: opened);
    await tester.tap(find.text('无地址活动'));
    await tester.pump();
    expect(find.text('这个任务暂时没有可打开的入口'), findsOneWidget);
    expect(opened, isEmpty);
  });

  testWidgets('首次失败显示错误，重试后恢复列表', (WidgetTester tester) async {
    final _FakeTasksApi api = _FakeTasksApi()..failFirst = true;
    final _FakeTasksApi fake = await _pump(tester, api: api);
    expect(fake.calls, 1);
    expect(find.text('任务没拉下来'), findsOneWidget);
    expect(find.text('模拟网络错误'), findsOneWidget);
    expect(find.text('示例签到'), findsNothing);

    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(fake.calls, 2);
    expect(find.text('任务没拉下来'), findsNothing);
    expect(find.text('示例签到'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('返回成功但没有任务：显示空态', (WidgetTester tester) async {
    final _FakeTasksApi api = _FakeTasksApi()..tasks = <CourseTask>[];
    await _pump(tester, api: api);
    expect(find.text('这门课暂时没有任务'), findsOneWidget);
    expect(find.textContaining('老师发布签到'), findsOneWidget);
    expect(find.textContaining('共 '), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('刷新按钮重新取数', (WidgetTester tester) async {
    final _FakeTasksApi fake = await _pump(tester);
    expect(fake.calls, 1);
    await tester.tap(find.byTooltip('刷新任务'));
    await tester.pumpAndSettle();
    expect(fake.calls, 2);
    expect(find.text('示例签到'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('picUrl 为 http(s) 时用 CxImage 显示服务端图标，加载不可用时回退徽标', (WidgetTester tester) async {
    CxImage.networkEnabled = false;
    addTearDown(() => CxImage.networkEnabled = true);
    final _FakeTasksApi api = _FakeTasksApi()
      ..tasks = <CourseTask>[
        CourseTask(
          id: '9100000000004',
          activeType: kTaskActiveSignIn,
          nameOne: '带服务端图标的签到',
          status: 2,
          isLook: 1,
          picUrl: 'https://mobilelearn.chaoxing.com/front/mobile/common/images/'
              'newActiveIcon80/active_type_2_gray.png?v=4',
        ),
      ];
    await _pump(tester, api: api);
    expect(find.byType(CxImage), findsOneWidget);
    expect(find.text('签到'), findsOneWidget);
    expect(find.text('带服务端图标的签到'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
