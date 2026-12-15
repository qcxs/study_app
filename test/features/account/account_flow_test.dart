import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/app/app_tabs.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/settings/app_paths.dart';
import 'package:study_app/core/settings/app_store.dart';
import 'package:study_app/core/ui/user_avatar.dart';
import 'package:study_app/features/account/account_switcher_dialog.dart';
import 'package:study_app/features/account/login_page.dart';
import 'package:study_app/features/profile/profile_tab.dart';

/// 账号入口：新增账号直接进统一「登录」页；账号切换/删除/退出收在头像弹窗。
void main() {
  late Directory tmp;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('study_app_account_flow');
    AppPaths.debugSetDataDir(tmp.path);
    await AppStore.instance.init();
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
    AppTabs.selectProfile();
  });

  String cookie(String uid, {String name = '', String token = 'a'}) {
    final String uname = name.isEmpty ? '' : '_uname=${Uri.encodeComponent(name)}; ';
    return '_uid=$uid; $uname'
        'p_auth_token=$token; vc3=$token';
  }

  Future<void> setSize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  /// 打开账号弹窗的宿主页面（弹窗必须挂在 Navigator 上，`_openLogin` 会先 pop）。
  Future<void> pumpSwitcherHost(WidgetTester tester, Size size) async {
    await setSize(tester, size);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext ctx) => Center(
              child: ElevatedButton(
                onPressed: () => showAccountSwitcher(ctx),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('未登录：我的 → 登录和账号管理 直接进统一「登录」页，成功后跳课程 tab', (WidgetTester tester) async {
    await setSize(tester, const Size(360, 740));
    await tester.pumpWidget(const MaterialApp(home: ProfileTab()));
    await tester.pumpAndSettle();

    expect(find.text('登录和账号管理'), findsOneWidget);
    await tester.tap(find.text('登录和账号管理'));
    // 默认落在扫码 tab（取码会发 HTTP，测试环境 400 且 FakeAsync 下不阻塞路由动画），
    // 这里只推进路由动画帧，不做 pumpAndSettle。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(LoginPage), findsOneWidget);

    // 模拟登录成功：统一登录页以 true 返回。
    final NavigatorState nav = Navigator.of(tester.element(find.byType(LoginPage)));
    nav.pop(true);
    await tester.pumpAndSettle();

    expect(find.byType(LoginPage), findsNothing);
    expect(AppTabs.index.value, AppTabs.courses, reason: '登录成功后自动跳课程 tab');
  });

  testWidgets('已登录：我的入口打开账号弹窗（不再有账号管理页）', (WidgetTester tester) async {
    await tester.runAsync(() async {
      await Account.instance.save(cookie('900000001', name: '张老师', token: 'a'));
    });

    await setSize(tester, const Size(360, 740));
    await tester.pumpWidget(const MaterialApp(home: ProfileTab()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('登录和账号管理'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountSwitcherDialog), findsOneWidget);
    expect(find.byType(LoginPage), findsNothing);
    expect(find.text('添加账号'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('账号弹窗：「添加账号」进统一「登录」页', (WidgetTester tester) async {
    await pumpSwitcherHost(tester, const Size(360, 740));
    expect(find.byType(AccountSwitcherDialog), findsOneWidget);

    await tester.tap(find.text('添加账号'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AccountSwitcherDialog), findsNothing);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('账号弹窗：其它已保存账号可删除（有确认弹窗）', (WidgetTester tester) async {
    await tester.runAsync(() async {
      await Account.instance.save(cookie('900000001', name: '张老师', token: 'a'));
      await Account.instance.save(cookie('900000002', name: '李同学', token: 'b'));
    });

    await pumpSwitcherHost(tester, const Size(360, 740));
    expect(find.text('张老师'), findsOneWidget);
    expect(find.byTooltip('删除'), findsOneWidget);

    await tester.tap(find.byTooltip('删除'));
    await tester.pumpAndSettle();
    expect(find.text('删除账号'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('张老师'), findsOneWidget, reason: '取消后账号仍在');
    expect(tester.takeException(), isNull);
  });
}
