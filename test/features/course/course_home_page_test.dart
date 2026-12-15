import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/features/course/course_home_page.dart';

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

Future<void> _pump(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: CourseHomePage(item: _item())));
  await tester.pump();
}

void main() {
  test('入口分列：按可用宽度自适应（1–4 列）', () {
    expect(CourseHomePage.actionColumns(300), 1);
    expect(CourseHomePage.actionColumns(330), 2);
    expect(CourseHomePage.actionColumns(505), 2);
    expect(CourseHomePage.actionColumns(679), 2);
    expect(CourseHomePage.actionColumns(680), 3);
    expect(CourseHomePage.actionColumns(980), 4);
    expect(CourseHomePage.actionColumns(1600), 4);
  });

  testWidgets('窄窗口（533 宽）：入口一行两个，右侧不留空', (WidgetTester tester) async {
    await _pump(tester, const Size(533, 900));
    final double y1 = tester.getTopLeft(find.text('作业')).dy;
    final double y2 = tester.getTopLeft(find.text('考试')).dy;
    final double y3 = tester.getTopLeft(find.text('资料')).dy;
    expect(y1, y2, reason: '作业/考试应在同一行');
    expect(y3, greaterThan(y1), reason: '资料应换到下一行');
    // 第二个入口在第一个的右侧，右边没有整条空白
    expect(tester.getTopLeft(find.text('考试')).dx,
        greaterThan(tester.getTopLeft(find.text('作业')).dx));
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏单列：课程信息 + 入口都在', (WidgetTester tester) async {
    await _pump(tester, const Size(390, 844));
    expect(find.text('示例课程'), findsWidgets);
    expect(find.text('示例班级2301'), findsOneWidget);
    for (final String label in <String>['作业', '考试', '资料', '章节', '更多']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('宽屏双栏：入口仍然齐全且不溢出', (WidgetTester tester) async {
    await _pump(tester, const Size(1280, 800));
    expect(find.text('示例课程'), findsWidgets);
    for (final String label in <String>['作业', '考试', '资料', '章节', '更多']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(tester.takeException(), isNull);
  });
}
