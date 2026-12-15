import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:study_app/app/app_shell.dart';
import 'package:study_app/app/app_tabs.dart';
import 'package:study_app/core/ui/screen_size_ext.dart';

/// 外壳的宽窄屏自适应 + 懒加载行为。
///
/// 注入替身 tab（不拉起真 WebView），只验证导航形态与创建时机。
void main() {
  /// 记录每个 tab 被创建的次数。
  final List<int> created = <int>[0, 0, 0];

  List<ShellTab> fakeTabs() => <ShellTab>[
        ShellTab(
          label: '一',
          icon: Icons.one_k_outlined,
          selectedIcon: Icons.one_k,
          builder: () {
            created[0]++;
            return const Center(child: Text('页一'));
          },
        ),
        ShellTab(
          label: '二',
          icon: Icons.two_k_outlined,
          selectedIcon: Icons.two_k,
          builder: () {
            created[1]++;
            return const Center(child: Text('页二'));
          },
        ),
        ShellTab(
          label: '三',
          icon: Icons.three_k_outlined,
          selectedIcon: Icons.three_k,
          builder: () {
            created[2]++;
            return const Center(child: Text('页三'));
          },
        ),
      ];

  setUp(() {
    AppTabs.index.value = 0;
    for (int i = 0; i < created.length; i++) {
      created[i] = 0;
    }
  });

  Future<void> pumpAt(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: AppShell(tabs: fakeTabs())),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('竖屏（400x800）用底部导航，首屏只创建第一个 tab', (WidgetTester tester) async {
    await pumpAt(tester, const Size(400, 800));

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.text('页一'), findsOneWidget);
    expect(created, <int>[1, 0, 0], reason: 'IndexedStack 懒创建：未访问的 tab 不该被建');
  });

  testWidgets('宽屏（1200x800）换成侧栏导航，内容区仍在', (WidgetTester tester) async {
    await pumpAt(tester, const Size(1200, 800));

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('页一'), findsOneWidget);
  });

  testWidgets('切 tab 后才创建，且切回来不重建（IndexedStack 保活）', (WidgetTester tester) async {
    await pumpAt(tester, const Size(400, 800));

    await tester.tap(find.text('二'));
    await tester.pumpAndSettle();
    expect(find.text('页二'), findsOneWidget);
    expect(created, <int>[1, 1, 0]);

    await tester.tap(find.text('一'));
    await tester.pumpAndSettle();
    expect(created, <int>[1, 1, 0], reason: '切回来不该重建（WebView 不能重建）');
  });

  group('ScreenSizeExt 语义', () {
    test('竖屏 / 宽屏 / 窄档的边界', () {
      expect(const Size(400, 800).isPortrait, isTrue);
      expect(const Size(400, 800).isCompact, isTrue);
      expect(const Size(400, 800).isWide, isFalse);

      // 600 宽以上、但仍高>宽 → 竖屏（平板竖拿）
      expect(const Size(800, 1200).isPortrait, isTrue);
      expect(const Size(800, 1200).isWide, isFalse);

      // 横屏但不够宽（横屏手机/窄窗口）→ 侧栏但对齐单列
      expect(const Size(800, 500).isLandscape, isTrue);
      expect(const Size(800, 500).isWide, isFalse);

      // 横屏且 >= 900 → 宽屏双栏
      expect(const Size(1000, 700).isWide, isTrue);
    });
  });
}