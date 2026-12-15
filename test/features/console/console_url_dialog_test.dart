import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/features/console/web_console/console_url_dialog.dart';

/// 地址对话框：宽度跟随窗口、长地址允许折行。
void main() {
  const String longUrl =
      'https://mooc1.chaoxing.com/mooc-ans/work/task-list?courseId=900000001'
      '&classId=920000001&cpi=910000001&enc=90000000000000000000000000000001';

  Future<void> pumpDialog(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                result = await showConsoleUrlDialog(context, initial: longUrl);
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  }

  test('normalizeBrowserUrl：补协议、去掉换行与空白', () {
    expect(normalizeBrowserUrl('  i.chaoxing.com/base  '), 'https://i.chaoxing.com/base');
    expect(normalizeBrowserUrl('https://a.test/x\n?y=1'), 'https://a.test/x?y=1');
    expect(normalizeBrowserUrl('  '), '');
    expect(normalizeBrowserUrl('cx://bridge-test'), 'cx://bridge-test');
  });

  testWidgets('窄窗口：对话框不顶边，输入框可折行', (WidgetTester tester) async {
    await pumpDialog(tester, const Size(360, 800));
    final double width = tester.getSize(find.byType(TextField)).width;
    expect(width, lessThan(360 - 80), reason: '窄屏要留边，不能顶到屏幕边');
    final TextField field = tester.widget(find.byType(TextField));
    expect(field.maxLines, greaterThan(1), reason: '长地址要能折行');
    expect(field.expands, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('宽窗口：对话框有最大宽度（不拉成长条）', (WidgetTester tester) async {
    await pumpDialog(tester, const Size(1600, 900));
    final double width = tester.getSize(find.byType(TextField)).width;
    expect(width, lessThanOrEqualTo(520), reason: '输入框宽度封顶 520');
    expect(tester.takeException(), isNull);
  });
}
