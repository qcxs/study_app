import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/ui/async_view.dart';

Widget _content(BuildContext context) => const Text('内容');
void _noop() {}

void main() {
  group('AsyncView', () {
    Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

    testWidgets('loading 显示进度圈', (WidgetTester tester) async {
      await tester.pumpWidget(wrap(AsyncView(
        loading: true,
        isEmpty: false,
        onRetry: _noop,
        builder: _content,
      )));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('error 显示文案与重试', (WidgetTester tester) async {
      int retries = 0;
      await tester.pumpWidget(wrap(AsyncView(
        loading: false,
        isEmpty: false,
        error: '请求失败',
        onRetry: () => retries++,
        builder: _content,
      )));
      expect(find.text('请求失败'), findsOneWidget);
      await tester.tap(find.text('重试'));
      expect(retries, 1);
    });

    testWidgets('empty 与内容态', (WidgetTester tester) async {
      await tester.pumpWidget(wrap(AsyncView(
        loading: false,
        isEmpty: true,
        emptyTitle: '空空如也',
        onRetry: _noop,
        builder: _content,
      )));
      expect(find.text('空空如也'), findsOneWidget);

      await tester.pumpWidget(wrap(AsyncView(
        loading: false,
        isEmpty: false,
        onRetry: _noop,
        builder: _content,
      )));
      expect(find.text('内容'), findsOneWidget);
    });
  });

  test('CourseRef 只保留接口层需要的字段', () {
    const CourseItem item = CourseItem(
      clazzId: 920000001,
      courseId: 930000001,
      courseName: '示例课程',
      personId: '910000001',
      schoolId: '900000009',
    );
    final CourseRef ref = CourseRef.of(item);
    expect(ref.clazzId, 920000001);
    expect(ref.courseId, 930000001);
    expect(ref.personId, '910000001');
    expect(ref.schoolId, '900000009');
  });
}
