import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/app/shell_actions.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/settings/app_paths.dart';
import 'package:study_app/core/settings/app_store.dart';
import 'package:study_app/core/ui/user_avatar.dart';

/// 顶栏固定入口：扫一扫按钮恒在；头像点开「账号」弹窗（未登录也能开，
/// 多账号时能直接切）。账号全部是 9 开头合成号段。
void main() {
  late Directory tmp;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('study_app_shell_actions');
    AppPaths.debugSetDataDir(tmp.path);
    await AppStore.instance.init();
    // 头像走网络会拖慢 widget 测试，这里统一走首字降级。
    UserAvatar.networkEnabled = false;
  });

  tearDownAll(() {
    UserAvatar.networkEnabled = true;
    AppPaths.debugSetDataDir(null);
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {
      // 忽略
    }
  });

  setUp(() async {
    await Account.instance.debugReset();
  });

  String cookie(String uid, {String name = '', String token = 'a'}) {
    final String uname = name.isEmpty ? '' : '_uname=${Uri.encodeComponent(name)}; ';
    return '_uid=$uid; $uname'
        'p_auth_token=$token; vc3=$token';
  }

  Future<void> pumpShellActions(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: <Widget>[
              ShellScanButton(),
              ShellAccountButton(),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('扫一扫入口固定在顶栏', (WidgetTester tester) async {
    await pumpShellActions(tester, const Size(360, 740));
    expect(find.byTooltip('扫一扫'), findsOneWidget);
    expect(find.byType(ShellAccountButton), findsOneWidget);
  });

  testWidgets('点头像弹出账号弹窗（未登录态）', (WidgetTester tester) async {
    await pumpShellActions(tester, const Size(360, 740));

    await tester.tap(find.byType(UserAvatar));
    await tester.pumpAndSettle();

    expect(find.text('账号'), findsOneWidget);
    expect(find.text('未登录'), findsWidgets);
    expect(find.text('登录'), findsOneWidget);
    expect(find.text('添加账号'), findsOneWidget);
    expect(find.text('登录和账号管理'), findsNothing);
    expect(tester.takeException(), isNull, reason: '窄屏弹窗不应溢出');
  });

  testWidgets('宽屏（1200x800）弹窗也不溢出', (WidgetTester tester) async {
    await pumpShellActions(tester, const Size(1200, 800));

    await tester.tap(find.byType(UserAvatar));
    await tester.pumpAndSettle();

    expect(find.text('账号'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('多账号：弹窗列出其它账号（可切换）', (WidgetTester tester) async {
    // 落盘是真实 IO，FakeAsync 下不会推进，必须放到 runAsync 里跑。
    await tester.runAsync(() async {
      await Account.instance.save(cookie('900000001', name: '张老师', token: 'a'));
      await Account.instance.save(cookie('900000002', name: '李同学', token: 'b'));
    });
    expect(Account.instance.uid, '900000002');

    await pumpShellActions(tester, const Size(360, 740));
    await tester.tap(find.byType(UserAvatar));
    await tester.pumpAndSettle();

    expect(find.text('切换账号'), findsOneWidget);
    expect(find.text('张老师'), findsOneWidget, reason: '当前账号不重复出现在切换列表');
    expect(find.text('李同学'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
