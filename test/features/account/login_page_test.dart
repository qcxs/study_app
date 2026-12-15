import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/settings/app_paths.dart';
import 'package:study_app/core/settings/app_store.dart';
import 'package:study_app/core/ui/user_avatar.dart';
import 'package:study_app/features/account/login_methods.dart';
import 'package:study_app/features/account/login_page.dart';
import 'package:study_app/features/account/tabs/cookie_login_panel.dart';
import 'package:study_app/features/account/tabs/password_login_panel.dart';
import 'package:study_app/features/account/tabs/qr_login_panel.dart';
import 'package:study_app/features/account/tabs/web_login_tab.dart';

/// 统一「登录」页：宽/窄屏 TabBar、Tab 保活、面板懒构建。
void main() {
  late Directory tmp;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('study_app_login_page');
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
  });

  Finder tabWithText(String text) =>
      find.byWidgetPredicate((Widget w) => w is Tab && w.text == text);

  Future<void> pumpLogin(
    WidgetTester tester,
    Size size, {
    LoginMethod initial = LoginMethod.cookie,
    bool webPc = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: LoginPage(initial: initial, webPc: webPc)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('窄屏 360x740：标题登录 + AppBar.bottom TabBar + Cookie 面板', (WidgetTester tester) async {
    await pumpLogin(tester, const Size(360, 740));

    expect(find.text('登录'), findsOneWidget);
    final TabBar bar = tester.widget<TabBar>(find.byType(TabBar));
    expect(bar.isScrollable, isFalse, reason: '窄屏四等分不滚动');
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.byType(TabBar)),
      findsOneWidget,
    );
    expect(find.byType(CookieLoginPanel), findsOneWidget);
    expect(find.text('注入并登录'), findsOneWidget);
    expect(find.byType(QrLoginPanel), findsNothing, reason: '未选中扫码 tab 不构建、不取码');
    expect(tester.takeException(), isNull, reason: '窄屏不应溢出');
  });

  testWidgets('宽屏 1200x800：TabBar 在标题行右侧且可滚动', (WidgetTester tester) async {
    await pumpLogin(tester, const Size(1200, 800));

    expect(find.text('登录'), findsOneWidget);
    final TabBar bar = tester.widget<TabBar>(find.byType(TabBar));
    expect(bar.isScrollable, isTrue, reason: '宽屏 TabBar 放标题行右侧');
    expect(tester.takeException(), isNull);
  });

  testWidgets('320x640 切换密码/网页 tab 不溢出', (WidgetTester tester) async {
    await pumpLogin(tester, const Size(320, 640));

    await tester.tap(tabWithText('密码'));
    await tester.pumpAndSettle();
    expect(find.byType(PasswordLoginPanel), findsOneWidget);
    expect(find.text('手机号 / 学号'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(tabWithText('网页'));
    await tester.pumpAndSettle();
    expect(find.byType(WebLoginTab), findsOneWidget);
    expect(find.text('网页登录'), findsOneWidget);
    expect(find.text('PC 账号密码登录'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('切走再切回，Cookie 输入保留（面板保活）', (WidgetTester tester) async {
    await pumpLogin(tester, const Size(360, 740));

    await tester.enterText(find.byType(TextField), '_uid=900000001; vc3=a');
    await tester.pump();

    await tester.tap(tabWithText('密码'));
    await tester.pumpAndSettle();
    expect(find.byType(PasswordLoginPanel), findsOneWidget);

    await tester.tap(tabWithText('Cookie'));
    await tester.pumpAndSettle();
    expect(find.byType(CookieLoginPanel), findsOneWidget);
    expect(find.text('_uid=900000001; vc3=a'), findsOneWidget);
  });

  testWidgets('进入扫码 tab 才构建 QrLoginPanel（未选中不取码）', (WidgetTester tester) async {
    await pumpLogin(tester, const Size(360, 740));
    expect(find.byType(QrLoginPanel), findsNothing);

    await tester.tap(tabWithText('扫码'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(QrLoginPanel), findsOneWidget);
    // 测试环境无网络：取码失败会显示错误提示，但不应该抛到框架。
    expect(tester.takeException(), isNull);
  });

  testWidgets('webPc=true 时网页 tab 高亮 PC 项', (WidgetTester tester) async {
    await pumpLogin(tester, const Size(360, 740), initial: LoginMethod.web, webPc: true);
    expect(find.byType(WebLoginTab), findsOneWidget);
    expect(find.text('PC 账号密码登录'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
