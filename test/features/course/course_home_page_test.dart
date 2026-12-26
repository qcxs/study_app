import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/work_exam_api.dart';
import 'package:study_app/features/course/chapter_page.dart';
import 'package:study_app/features/course/course_home_page.dart';
import 'package:study_app/features/course/course_materials_page.dart';
import 'package:study_app/features/course/course_more_view.dart';
import 'package:study_app/features/course/course_tasks_page.dart';

CourseItem _item() => const CourseItem(
      clazzId: 1,
      courseId: 2,
      courseName: '示例课程',
      className: '示例班级2301',
      teacher: '张老师',
      school: '示例大学',
      studentCount: 68,
      beginDate: '2026-03-31 00:00',
    );

Future<void> _pump(
  WidgetTester tester,
  Size size, {
  Future<WorkExamRedpoint> Function(CourseIdentity item)? redpointFetcher,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: CourseHomePage(item: _item(), redpointFetcher: redpointFetcher),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('三 Tab 版式：顶部只留课程名；旧课程卡片 / 资料 / 通知 / 课程首页入口都移除', (WidgetTester tester) async {
    await _pump(tester, const Size(1280, 800));

    expect(find.text('示例课程'), findsOneWidget);
    expect(find.byType(TabBar), findsOneWidget);
    expect(find.text('任务'), findsOneWidget);
    expect(find.text('章节'), findsOneWidget);
    expect(find.text('更多'), findsOneWidget);

    // 旧的左侧/顶部课程信息卡不再显示
    expect(find.text('示例班级2301'), findsNothing);
    expect(find.text('张老师'), findsNothing);
    expect(find.text('示例大学'), findsNothing);
    expect(find.text('68'), findsNothing);
    expect(find.text('2026-03-31'), findsNothing);

    // 旧的网格入口 / 通知 / 课程首页卡片移除；课程首页进顶栏菜单
    expect(find.text('通知'), findsNothing);
    expect(find.text('资料'), findsNothing);
    expect(find.text('课程首页'), findsNothing);
    expect(find.byTooltip('在浏览器中打开课程首页'), findsOneWidget);

    // 默认 Tab = 任务：固定作业 / 考试 + 内嵌任务页
    expect(find.text('作业'), findsOneWidget);
    expect(find.text('考试'), findsOneWidget);
    expect(find.byType(CourseTasksPage), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('懒加载：未切到章节 / 更多前不创建对应页面；首次切换才创建，切回不重复创建', (WidgetTester tester) async {
    await _pump(tester, const Size(1280, 800));
    expect(find.byType(ChapterPage), findsNothing);
    expect(find.byType(CourseMoreView), findsNothing);

    await tester.tap(find.text('章节'));
    await tester.pumpAndSettle();
    expect(find.byType(ChapterPage), findsOneWidget);
    expect(find.byType(CourseMoreView), findsNothing);
    final State<ChapterPage> chapterState =
        tester.state<State<ChapterPage>>(find.byType(ChapterPage));

    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    expect(find.byType(CourseMoreView), findsOneWidget);
    final State<CourseMoreView> moreState =
        tester.state<State<CourseMoreView>>(find.byType(CourseMoreView));

    // 切回任务再切回来：KeepAlive 保持同一个 State（不重新 init / 不重新发请求）
    await tester.tap(find.text('任务'));
    await tester.pumpAndSettle();
    expect(find.byType(CourseTasksPage), findsOneWidget);
    await tester.tap(find.text('章节'));
    await tester.pumpAndSettle();
    expect(
      identical(tester.state<State<ChapterPage>>(find.byType(ChapterPage)), chapterState),
      isTrue,
    );
    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    expect(
      identical(tester.state<State<CourseMoreView>>(find.byType(CourseMoreView)), moreState),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('章节 Tab：内嵌章节页面（没有自己的 AppBar）', (WidgetTester tester) async {
    await _pump(tester, const Size(1280, 800));
    await tester.tap(find.text('章节'));
    await tester.pumpAndSettle();
    expect(find.byType(ChapterPage), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget, reason: '只有课程页的 AppBar');
    expect(find.byTooltip('刷新'), findsNothing, reason: '内嵌章节页不画独立刷新按钮');
    expect(tester.takeException(), isNull);
  });

  testWidgets('更多 Tab：固定资料入口 + 班级成员 / 学习记录 + 用网页打开课程首页；点资料进原生资料页', (WidgetTester tester) async {
    await _pump(tester, const Size(1280, 800));
    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();

    expect(find.byType(CourseMoreView), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget, reason: '只有课程页的 AppBar');
    expect(find.text('资料'), findsOneWidget);
    expect(find.text('班级成员'), findsOneWidget);
    expect(find.text('学习记录'), findsOneWidget);
    expect(find.text('用网页打开课程首页'), findsOneWidget);
    expect(find.text('通知'), findsNothing);

    await tester.tap(find.text('资料'));
    await tester.pumpAndSettle();
    expect(find.byType(CourseMaterialsPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('任务 Tab：任务列表在固定按钮下方（同一个 Tab 内）', (WidgetTester tester) async {
    await _pump(tester, const Size(1280, 800));
    final double yWork = tester.getTopLeft(find.text('作业')).dy;
    final double yExam = tester.getTopLeft(find.text('考试')).dy;
    final double yList = tester.getTopLeft(find.byType(CourseTasksPage)).dy;
    expect(yWork, lessThan(yExam));
    expect(yExam, lessThan(yList));
    expect(find.byTooltip('刷新任务'), findsNothing, reason: '内嵌任务页不再画自己的 AppBar');
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏 390：AppBar / 三 Tab / 固定按钮不溢出', (WidgetTester tester) async {
    await _pump(tester, const Size(390, 844));
    expect(find.text('示例课程'), findsOneWidget);
    expect(find.text('任务'), findsOneWidget);
    expect(find.text('章节'), findsOneWidget);
    expect(find.text('更多'), findsOneWidget);
    expect(find.byTooltip('在浏览器中打开课程首页'), findsOneWidget);
    expect(find.text('作业'), findsOneWidget);
    expect(find.text('考试'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('作业 / 考试红点：有未读数时两个入口都带角标', (WidgetTester tester) async {
    await _pump(
      tester,
      const Size(1280, 800),
      redpointFetcher: (CourseIdentity item) async =>
          const WorkExamRedpoint(redpoint: 3),
    );
    await tester.pumpAndSettle();
    expect(find.text('3'), findsNWidgets(2));
    expect(find.byTooltip('作业 / 考试红点'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('作业 / 考试红点：为 0 或取数失败时不显示角标', (WidgetTester tester) async {
    await _pump(
      tester,
      const Size(1280, 800),
      redpointFetcher: (CourseIdentity item) async =>
          const WorkExamRedpoint(error: '模拟失败'),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('作业 / 考试红点'), findsNothing);
    expect(find.text('0'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
