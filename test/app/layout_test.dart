import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:study_app/app/app_shell.dart';
import 'package:study_app/app/study_app.dart';
import 'package:study_app/core/ua/cx_target.dart';
import 'package:study_app/core/ua/ua_presets.dart';
import 'package:study_app/features/course/course_tab.dart';
import 'package:study_app/features/profile/profile_tab.dart';
import 'package:study_app/features/settings/settings_page.dart';
import 'package:study_app/features/console/favorites.dart';
import 'package:study_app/features/console/web_console_page.dart';
import 'package:study_app/web/host_stub.dart';

/// 布局自检：**看渲染树，不截图**。
///
/// 1. `tester.takeException()` 必须为空 —— RenderFlex overflow 会以异常冒出，
///    等于「没有溢出」的硬断言；
/// 2. 断言关键 RenderObject 的矩形（导航形态、栏宽、网格列数），比截图可回归。
void main() {
  const List<Size> sizes = <Size>[
    Size(360, 740),
    Size(600, 960),
    Size(880, 620),
    Size(1280, 800),
    Size(1680, 1000),
  ];

  /// 网页控制台需要宿主；测试里注入空宿主（不拉真 WebView）。
  WebConsolePage console({String? url}) => WebConsolePage(
        title: '网页',
        initialUrl: url ?? 'https://i.chaoxing.com',
        embedded: true,
        hostOverride: StubWebHost(reason: 'widget test'),
      );

  Future<void> pumpAt(WidgetTester tester, Widget home, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(theme: StudyApp.buildTheme(Brightness.light), home: home),
    );
    await tester.pumpAndSettle();
  }

  void expectNoOverflow(WidgetTester tester, String where) {
    final Object? error = tester.takeException();
    expect(error, isNull, reason: '$where 出现布局异常（通常是 overflow）：$error');
  }

  group('各页面在所有尺寸下都不溢出', () {
    for (final Size size in sizes) {
      testWidgets('网页控制台 @${size.width.toInt()}x${size.height.toInt()}',
          (WidgetTester tester) async {
        await pumpAt(tester, console(), size);
        expectNoOverflow(tester, 'WebConsole');
        expect(find.byType(WebConsolePage), findsOneWidget);
      });

      testWidgets('我的 @${size.width.toInt()}x${size.height.toInt()}',
          (WidgetTester tester) async {
        await pumpAt(tester, const ProfileTab(), size);
        expectNoOverflow(tester, 'ProfileTab');
      });

      testWidgets('设置 @${size.width.toInt()}x${size.height.toInt()}',
          (WidgetTester tester) async {
        await pumpAt(tester, const SettingsPage(), size);
        expectNoOverflow(tester, 'SettingsPage');
      });

      testWidgets('课程 @${size.width.toInt()}x${size.height.toInt()}',
          (WidgetTester tester) async {
        await pumpAt(tester, const CourseTab(), size);
        expectNoOverflow(tester, 'CourseTab');
      });
    }
  });

  group('外壳导航形态（渲染树）', () {
    List<ShellTab> fakeTabs() => <ShellTab>[
          ShellTab(
            label: '一',
            icon: Icons.one_k_outlined,
            selectedIcon: Icons.one_k,
            builder: () => const Center(child: Text('页一')),
          ),
          ShellTab(
            label: '二',
            icon: Icons.two_k_outlined,
            selectedIcon: Icons.two_k,
            builder: () => const Center(child: Text('页二')),
          ),
        ];

    testWidgets('竖屏：底栏贴底', (WidgetTester tester) async {
      await pumpAt(tester, AppShell(tabs: fakeTabs()), const Size(420, 900));
      expectNoOverflow(tester, 'AppShell 竖屏');
      final Rect nav = tester.getRect(find.byType(NavigationBar));
      expect(nav.bottom, 900);
      expect(nav.height, inInclusiveRange(56, 90));
      expect(find.byType(NavigationRail), findsNothing);
    });

    testWidgets('宽屏：侧栏 88 宽，内容区在它右边', (WidgetTester tester) async {
      await pumpAt(tester, AppShell(tabs: fakeTabs()), const Size(1280, 800));
      expectNoOverflow(tester, 'AppShell 宽屏');
      final Rect rail = tester.getRect(find.byType(NavigationRail));
      expect(rail.width, inInclusiveRange(72, 92));
      final Rect stack = tester.getRect(find.byType(IndexedStack));
      expect(stack.left, greaterThanOrEqualTo(rail.right));
      expect(find.byType(NavigationBar), findsNothing);
    });
  });

  group('控制台顶栏（标题即地址 + 更多菜单）', () {
    testWidgets('不再有折叠的地址行；点标题弹地址对话框（默认当前地址）', (WidgetTester tester) async {
      await pumpAt(tester, console(), const Size(1280, 800));
      expectNoOverflow(tester, '控制台顶栏');
      expect(find.byType(TextField), findsNothing, reason: '默认没有地址行');

      await tester.tap(find.text('网页'));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, '地址对话框');
      expect(find.text('网页链接'), findsOneWidget);
      final TextField field = tester.widget(find.byType(TextField));
      expect(field.controller?.text, 'https://i.chaoxing.com', reason: '默认填当前地址');
      expect(find.text('跳转'), findsOneWidget);
    });

    testWidgets('「更多」常驻：收藏夹 / 历史记录 / 退出', (WidgetTester tester) async {
      await pumpAt(tester, console(), const Size(1280, 800));
      expect(find.byIcon(Icons.refresh), findsOneWidget);
      expect(find.byIcon(Icons.info_outline), findsOneWidget);
      expect(find.byIcon(Icons.more_vert), findsOneWidget, reason: '更多常驻');

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text('收藏夹'), findsOneWidget);
      expect(find.text('历史记录'), findsOneWidget);
      expect(find.text('退出'), findsOneWidget);
    });

    testWidgets('信息面板能打开（状态从顶栏搬进来了）', (WidgetTester tester) async {
      await pumpAt(tester, console(), const Size(1280, 900));
      await tester.tap(find.byIcon(Icons.info_outline));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, '信息面板');
      expect(find.text('状态'), findsOneWidget);
      expect(find.textContaining('桥'), findsWidgets);
    });
  });

  group('我的 / 设置 布局', () {
    testWidgets('「我的」两端都单列（设置已抽成独立页）', (WidgetTester tester) async {
      await pumpAt(tester, const ProfileTab(), const Size(1280, 800));
      final double wide = tester.getRect(find.byType(ListView).first).width;
      expect(wide, lessThan(1280));
      expect(wide, lessThanOrEqualTo(760), reason: 'PageBody 限宽 760');

      await pumpAt(tester, const ProfileTab(), const Size(420, 900));
      final double narrow = tester.getRect(find.byType(ListView).first).width;
      expect(narrow, lessThan(420));
    });

    testWidgets('设置页宽屏是「280 左栏 + 右栏内容」双栏', (WidgetTester tester) async {
      await pumpAt(tester, const SettingsPage(), const Size(1280, 800));
      final Finder lists = find.byType(ListView);
      expect(lists, findsWidgets);
      expect(tester.getRect(lists.first).width, 280);
      expect(tester.getRect(lists.at(1)).left,
          greaterThanOrEqualTo(tester.getRect(lists.first).right));
    });

    testWidgets('设置页窄屏是分组入口列表', (WidgetTester tester) async {
      await pumpAt(tester, const SettingsPage(), const Size(420, 900));
      expect(find.text('设置'), findsOneWidget);
      expect(find.text('客户端身份（UA）'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsWidgets);
    });
  });

  group('收藏与默认页（数据层回归）', () {
    test('内置收藏：首页 + 手机端网页 + 桥测试页', () {
      final List<WebFavorite> items = WebFavorites.defaults();
      expect(items.length, 3);
      expect(
        items.map((WebFavorite f) => f.id),
        <String>['home', 'phone-list', 'bridge-test'],
      );
      // 「手机端网页」必须锁定手机 App UA（page 是带桥的手机版，PC UA 会被判成别的端）
      final WebFavorite phone =
          items.firstWhere((WebFavorite f) => f.id == 'phone-list');
      expect(phone.title, '手机端网页');
      expect(phone.url, contains('/course/phone/courselisthead'));
      expect(phone.policy, UaPolicy.mobile);
      expect(phone.fixed, isTrue);
    });

    test('课程列表两端链接成对（UA 与链接一起切）', () {
      expect(CxTargets.courseList.paired, isTrue);
      expect(CxTargets.courseList.urlFor(CxSurface.pc), 'https://i.chaoxing.com');
      expect(
        CxTargets.courseList.urlFor(CxSurface.mobile),
        contains('/course/phone/courselisthead'),
      );
    });
  });
}
