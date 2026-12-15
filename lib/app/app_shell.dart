import 'package:flutter/material.dart';

import 'package:study_app/app/app_tabs.dart';
import 'package:study_app/app/shell_actions.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/ui/screen_size_ext.dart';
import 'package:study_app/core/model/user_profile.dart';
import 'package:study_app/features/course/course_tab.dart';
import 'package:study_app/features/profile/profile_tab.dart';

/// 一个主模块。
class ShellTab {
  const ShellTab({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.builder,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget Function() builder;
}

/// 应用外壳：**两个模块（课程 / 我的）** + 宽窄屏自适应导航。
///
///   * 「网页」不占 tab —— 需要一个浏览器时从入口压新页面打开
///     （`app/open_page.dart` 的 `openCxTarget`），UA 与链接在打开时一起定；
///   * 「消息」暂不提供入口；
///   * 「设置」并进「我的」，登录入口也在「我的」—— 冷启动没登录时先落在那里。
///
/// 两条布局约定：
///   1. 导航形态只由 `MediaQuery.sizeOf(context).isPortrait` 决定 ——
///      竖屏用底部 [NavigationBar]，横屏/宽窗口用 [NavigationRail] 侧栏；
///      这样「竖着拿的平板」不会出现侧栏 + 单列内容的矛盾组合。
///   2. **Tab 页面懒创建 + 永久缓存**（`IndexedStack` 保活）：课程 tab 里的
///      WebView 不该在启动时就被建出来。
class AppShell extends StatefulWidget {
  const AppShell({super.key, this.tabs});

  /// 主模块列表；默认 [defaultTabs]。测试用注入替身避免拉起真 WebView。
  final List<ShellTab>? tabs;

  static const List<ShellTab> defaultTabs = <ShellTab>[
    ShellTab(
      label: '课程',
      icon: Icons.school_outlined,
      selectedIcon: Icons.school,
      builder: CourseTab.new,
    ),
    ShellTab(
      label: '我的',
      icon: Icons.person_outline,
      selectedIcon: Icons.person,
      builder: ProfileTab.new,
    ),
  ];

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  /// 当前 tab 的**真源在 [AppTabs]**（debug 控制面要能从外部切），这里只订阅。
  int get _index => AppTabs.index.value.clamp(0, _tabs.length - 1);

  /// 已创建的 Tab 页面（懒创建，创建后不再销毁）。
  final Map<int, Widget> _pageCache = <int, Widget>{};

  /// 上次构建 tab 树时的账号：换号要整棵树重建（见 [_onAccountChanged]）。
  String _accountUid = '';

  List<ShellTab> get _tabs => widget.tabs ?? AppShell.defaultTabs;

  @override
  void initState() {
    super.initState();
    // 冷启动把上次 Web 登录保存的会话注入 CookieManager
    // 账号资料要在 cookie 之后读：它依赖 `_uid` 判断是不是同一个账号。
    Account.instance.load().then((_) {
      UserProfileStore.instance.load();
      // 只有默认模块才按登录态决定落点；测试注入的替身 tab 不掺和。
      if (widget.tabs == null && mounted) {
        AppTabs.applyStartIndex(loggedIn: Account.instance.loggedIn);
      }
    });
    AppTabs.index.addListener(_onTabChanged);
    // 换号 / 退出登录：已建页面都按旧账号构建过（课程列表、资料卡…），直接丢掉重建，
    // 否则 `IndexedStack` 会把旧账号的页面一直保活。
    _accountUid = Account.instance.uid;
    Account.instance.addListener(_onAccountChanged);
  }

  void _onAccountChanged() {
    if (!mounted) return;
    final String uid = Account.instance.uid;
    if (uid == _accountUid) return;
    _accountUid = uid;
    setState(_pageCache.clear);
  }

  void _onTabChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    AppTabs.index.removeListener(_onTabChanged);
    Account.instance.removeListener(_onAccountChanged);
    super.dispose();
  }

  void _selectTab(int i) {
    if (AppTabs.index.value == i) {
      // 外部已经改过就只需重建；这里保持与原行为一致
      setState(() {});
      return;
    }
    AppTabs.index.value = i;
  }

  Widget _pageAt(int index) =>
      _pageCache.putIfAbsent(index, () => _tabs[index].builder());

  @override
  Widget build(BuildContext context) {
    final bool sideNav = context.useSideNav;
    // 懒创建：未访问过的 tab 用 SizedBox.shrink 占位（IndexedStack 会保留已建页面）
    final List<Widget> pages = List<Widget>.generate(
      _tabs.length,
      (int i) => _pageCache[i] ?? const SizedBox.shrink(),
    );
    // 先确保当前页在树里（占位符不创建 WebView）
    _pageAt(_index);
    pages[_index] = _pageCache[_index]!;

    return sideNav ? _buildSideNav(context, pages) : _buildBottomNav(context, pages);
  }

  Widget _buildBottomNav(BuildContext context, List<Widget> pages) {
    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _selectTab,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: <Widget>[
          for (final ShellTab t in _tabs)
            NavigationDestination(
              icon: Icon(t.icon),
              selectedIcon: Icon(t.selectedIcon),
              label: t.label,
            ),
        ],
      ),
    );
  }

  Widget _buildSideNav(BuildContext context, List<Widget> pages) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: Row(
        children: <Widget>[
          SizedBox(
            width: 88,
            child: SafeArea(
              child: NavigationRail(
                selectedIndex: _index,
                onDestinationSelected: _selectTab,
                labelType: NavigationRailLabelType.all,
                minWidth: 72,
                leading: const _RailLeading(),
                destinations: <NavigationRailDestination>[
                  for (final ShellTab t in _tabs)
                    NavigationRailDestination(
                      icon: Icon(t.icon),
                      selectedIcon: Icon(t.selectedIcon),
                      label: Text(t.label),
                    ),
                ],
              ),
            ),
          ),
          VerticalDivider(width: 1, thickness: 1, color: cs.outlineVariant),
          Expanded(
            child: SafeArea(
              left: false,
              child: IndexedStack(index: _index, children: pages),
            ),
          ),
        ],
      ),
    );
  }
}

/// 侧栏顶部：**固定的两个入口** —— 账号头像（弹账号弹窗）+ 扫一扫。
///
/// 宽屏没有 AppBar，这两个入口只能放在侧栏；窄屏由各 tab 的 AppBar 承载
/// （同样用 [ShellAccountButton] / [ShellScanButton]，行为一致）。
class _RailLeading extends StatelessWidget {
  const _RailLeading();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(top: 8, bottom: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ShellAccountButton(size: 36),
          ShellScanButton(),
        ],
      ),
    );
  }
}
