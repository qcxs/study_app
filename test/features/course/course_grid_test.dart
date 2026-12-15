import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/features/course/course_card.dart';
import 'package:study_app/features/course/course_grid.dart';

/// 课程瀑布流的版式回归：**看渲染树，不截图**
/// （沿用 `layout_test.dart` 的做法：overflow 会以异常冒出，`takeException()` 即硬断言）。
void main() {
  setUp(() => CourseCard.networkEnabled = false);
  tearDown(() => CourseCard.networkEnabled = true);

  CourseItem item(
    int i, {
    String folder = '',
    String className = '',
    String beginDate = '2026-03-31 15:51',
    int students = 68,
    bool isStart = true,
  }) =>
      CourseItem(
        clazzId: 1000 + i,
        courseId: 2000 + i,
        courseName: '课程 $i',
        className: className,
        teacher: '教师 $i',
        school: '示例大学',
        folderName: folder,
        beginDate: beginDate,
        studentCount: students,
        isStart: isStart,
      );

  List<CourseItem> sample() => <CourseItem>[
        item(1, folder: '软件工程', className: '示例课程-0001A'),
        item(2, folder: '软件工程'),
        item(3, folder: '公选课', students: 0, beginDate: ''),
        item(4, folder: '公选课', className: '马克思主义基本原理-0003B'),
        item(5, isStart: false),
      ];

  Future<void> pumpGrid(
    WidgetTester tester,
    Size size, {
    List<CourseItem>? courses,
    List<String> folders = const <String>['软件工程', '公选课'],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CourseGrid(courses: courses ?? sample(), folders: folders),
      ),
    ));
    await tester.pumpAndSettle();
  }

  void expectNoOverflow(WidgetTester tester, String where) {
    final Object? error = tester.takeException();
    expect(error, isNull, reason: '$where 出现布局异常（通常是 overflow）：$error');
  }

  group('列数与断点（600 / 900）', () {
    test('columnsFor / spacingFor', () {
      expect(CourseGrid.columnsFor(360), 1);
      expect(CourseGrid.columnsFor(599), 1);
      expect(CourseGrid.columnsFor(600), 2);
      expect(CourseGrid.columnsFor(899), 2);
      expect(CourseGrid.columnsFor(900), 3);
      expect(CourseGrid.columnsFor(1680), 3);
      expect(CourseGrid.spacingFor(360), 0);
      expect(CourseGrid.spacingFor(600), 8);
      expect(CourseGrid.spacingFor(1680), 8);
    });

    testWidgets('360 宽 = 单列：卡片铺满一行', (WidgetTester tester) async {
      await pumpGrid(tester, const Size(360, 740));
      expectNoOverflow(tester, '单列');
      final Finder cards = find.byType(CourseCard);
      expect(cards, findsWidgets);
      final Rect first = tester.getRect(cards.first);
      expect(first.width, greaterThan(300), reason: '单列卡片应接近整宽');
    });

    testWidgets('1280 宽 = 三列：同一行三张卡都不重叠', (WidgetTester tester) async {
      await pumpGrid(tester, const Size(1280, 900));
      expectNoOverflow(tester, '三列');
      final List<Rect> rects = find
          .byType(CourseCard)
          .evaluate()
          .take(3)
          .map((Element e) => tester.getRect(find.byWidget(e.widget)))
          .toList();
      expect(rects.length, 3);
      // 三列并排：y 相同、x 递增
      expect(rects[0].top, rects[1].top);
      expect(rects[1].top, rects[2].top);
      expect(rects[0].right, lessThanOrEqualTo(rects[1].left + 0.01));
      expect(rects[1].right, lessThanOrEqualTo(rects[2].left + 0.01));
      expect(rects[2].width, greaterThan(150));
    });

    testWidgets('880 宽 = 两列（中间档走 2 列）', (WidgetTester tester) async {
      await pumpGrid(tester, const Size(880, 620));
      expectNoOverflow(tester, '两列');
      final List<Rect> rects = find
          .byType(CourseCard)
          .evaluate()
          .take(2)
          .map((Element e) => tester.getRect(find.byWidget(e.widget)))
          .toList();
      expect(rects[0].top, rects[1].top);
    });
  });

  group('文件夹筛选（取代原来的分组标题）', () {
    testWidgets('默认「全部」显示所有课程，胶囊带数量', (WidgetTester tester) async {
      await pumpGrid(tester, const Size(1280, 2000));
      expectNoOverflow(tester, '全部');
      expect(find.text('全部 5'), findsOneWidget);
      expect(find.text('软件工程 2'), findsOneWidget);
      expect(find.text('公选课 2'), findsOneWidget);
      expect(find.text('课程 1'), findsOneWidget);
      expect(find.text('课程 5'), findsOneWidget);
    });

    testWidgets('点文件夹只留该组课程', (WidgetTester tester) async {
      await pumpGrid(tester, const Size(1280, 1200));
      await tester.tap(find.text('公选课 2'));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, '筛选后');
      expect(find.text('课程 3'), findsOneWidget);
      expect(find.text('课程 4'), findsOneWidget);
      expect(find.text('课程 1'), findsNothing);
      expect(find.text('课程 5'), findsNothing);
    });

    testWidgets('没有文件夹时不显示筛选条', (WidgetTester tester) async {
      await pumpGrid(tester, const Size(1280, 900), folders: const <String>[]);
      expectNoOverflow(tester, '无文件夹');
      expect(find.textContaining('全部 '), findsNothing);
      expect(find.byType(CourseCard), findsWidgets);
    });
  });

  group('卡片内容（导读卡片的字段映射）', () {
    testWidgets('教师 / 学校 / 状态章 / 班级名 / 人数 / 日期都在（入口已搬到详情页）',
        (WidgetTester tester) async {
      await pumpGrid(tester, const Size(1280, 2000));
      expect(find.textContaining('教师 1'), findsWidgets);
      expect(find.textContaining('示例大学'), findsWidgets, reason: '学校与教师同一行');
      expect(find.text('进行中'), findsWidgets);
      expect(find.text('已结束'), findsOneWidget, reason: '课程 5 已结课');
      expect(find.text('示例课程-0001A'), findsOneWidget, reason: '班级名作摘要');
      expect(find.text('68'), findsWidgets, reason: '人数统计');
      expect(find.text('2026-03-31'), findsWidgets, reason: '开课日期');
      // 作业/考试/资料/章节/更多在 CourseHomePage 中，卡片上没有按钮
      expect(find.text('作业'), findsNothing);
      expect(find.text('考试'), findsNothing);
      expect(find.text('资料'), findsNothing);
    });

    testWidgets('课程名与班级名相同时不重复显示摘要', (WidgetTester tester) async {
      await pumpGrid(
        tester,
        const Size(1280, 900),
        courses: <CourseItem>[item(9)], // className 为空
        folders: const <String>[],
      );
      expect(find.text('课程 9'), findsOneWidget);
    });
  });

  group('封面在左侧（渲染树断言，不看截图）', () {
    for (final Size size in <Size>[
      const Size(360, 740),
      const Size(600, 960),
      const Size(1280, 900),
    ]) {
      testWidgets('封面 80² 且在标题左边 @${size.width.toInt()}',
          (WidgetTester tester) async {
        await pumpGrid(tester, size, courses: <CourseItem>[item(1)], folders: const <String>[]);
        expectNoOverflow(tester, '封面 @${size.width.toInt()}');

        final Rect cover = tester.getRect(find.byKey(const ValueKey<String>('course_cover_1001')));
        final Rect title = tester.getRect(find.text('课程 1'));

        // 1) 尺寸固定 80²（瀑布流里卡片高矮可以有别，封面不能失控）
        expect(cover.width, 80);
        expect(cover.height, 80);
        // 2) 在标题左侧，且垂直方向与标题同一行（顶部对齐）
        expect(cover.right, lessThan(title.left), reason: '封面必须在正文左边');
        expect(cover.top, lessThanOrEqualTo(title.top));
        expect(cover.bottom, greaterThan(title.top + 10), reason: '两者应在同一横排');
        // 3) 封面贴卡片左边：左边距 = 卡片内边距 12
        final Rect card = tester.getRect(find.byType(CourseCard).first);
        expect(cover.left - card.left, 12);
      });
    }
  });

  group('骨架屏', () {
    testWidgets('同一列数下不溢出', (WidgetTester tester) async {
      for (final Size size in <Size>[
        const Size(360, 740),
        const Size(600, 960),
        const Size(1280, 900),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(const MaterialApp(
          home: Scaffold(body: CourseGridSkeleton()),
        ));
        await tester.pump();
        expectNoOverflow(tester, '骨架屏 @${size.width.toInt()}');
      }
    });
  });
}