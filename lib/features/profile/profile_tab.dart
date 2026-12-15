import 'package:flutter/material.dart';

import 'package:study_app/app/app_tabs.dart';
import 'package:study_app/app/open_page.dart';
import 'package:study_app/app/shell_actions.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/ua/cx_target.dart';
import 'package:study_app/core/ui/ui_kit.dart';
import 'package:study_app/core/ui/user_avatar.dart';
import 'package:study_app/core/ua/ua_presets.dart';
import 'package:study_app/core/model/user_profile.dart';
import 'package:study_app/features/account/account_switcher_dialog.dart';
import 'package:study_app/features/account/login_page.dart';
import 'package:study_app/features/console/favorites.dart';
import 'package:study_app/features/console/history.dart';
import 'package:study_app/features/console/web_console/console_bookmarks_sheet.dart';
import 'package:study_app/features/settings/settings_page.dart';
import 'package:study_app/features/settings/widgets/settings_shell.dart';

/// 「我的」：**头像 + 登录态 + 入口**（设置已抽成独立页面，见 `settings_page.dart`）。
///
/// 版式：顶部一张用户卡，下面一组 ListTile 入口，
/// 最后是版本信息。设置项**不在这里平铺**——窄屏下平铺 8 个分组会让「我的」
/// 变成第二个设置页，找不到"设置"这个动作本身。
///
/// 冷启动没登录时 app 落在这里（见 `AppTabs.applyStartIndex`）：
/// 先登录，登录成功后自动跳到「课程」。
class ProfileTab extends StatefulWidget {
  const ProfileTab({super.key});

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  Future<void> _login() async {
    final bool? ok = await LoginPage.open(context);
    // 登录成功 → 直接去看课程（用户本来就想干这个）
    if (ok == true) AppTabs.selectCourses();
  }

  /// 「登录和账号管理」入口：有账号就打开账号弹窗（切换/删除/添加），
  /// 没登录也没保存账号则直接进统一「登录」页。
  Future<void> _accounts() async {
    if (Account.instance.loggedIn || Account.instance.accounts.isNotEmpty) {
      await showAccountSwitcher(context);
      return;
    }
    await _login();
  }

  Future<void> _logout() async {
    final bool ok = await Account.instance.logoutCurrent();
    if (!mounted) return;
    settingsToast(
      context,
      !ok
          ? '当前没有登录'
          : Account.instance.loggedIn
              ? '已退出，当前账号：${Account.instance.activeName}'
              : '已退出登录',
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
    );
  }

  void _openBrowser() {
    openCxTarget(context, CxTargets.home);
  }

  /// 收藏夹：点一项就按它的 UA 策略新开一页（考试手机版 / PC 版 / 登录页都能直达）。
  Future<void> _openFavorites() async {
    await showConsoleFavoritesSheet(
      context,
      currentUrl: '',
      currentTitle: '',
      onOpenFavorite: (WebFavorite f) {
        if (f.url.trim().isEmpty) {
          settingsToast(context, '这一项还没有地址：先在网页控制台里打开后收藏');
          return;
        }
        openWebPage(context, title: f.title, url: f.url, policy: f.policy);
      },
      onToast: (String message) => settingsToast(context, message),
    );
  }

  /// 历史：按**当时那一端**重开（记录里存了 `surface`：mobile / pc）；
  /// 老数据没有 surface 时跟当前设置。一次性考试入口由 `openWebPage` 拦下并引导去考试列表。
  Future<void> _openHistory() async {
    await showConsoleHistorySheet(
      context,
      onLoadUrl: (String url) {
        final String surface = WebHistory.all()
            .firstWhere(
              (WebHistoryEntry e) => e.url == url,
              orElse: () => WebHistoryEntry(
                url: url,
                title: '',
                visitedAt: DateTime.now(),
              ),
            )
            .surface;
        openWebPage(
          context,
          title: '',
          url: url,
          policy: surface == 'mobile' ? UaPolicy.mobile : UaPolicy.follow,
        );
      },
      onToast: (String message) => settingsToast(context, message),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        Account.instance,
        AppSettings.instance,
        UserProfileStore.instance,
      ]),
      builder: (BuildContext context, Widget? child) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('我的'),
            actions: <Widget>[
              IconButton(
                tooltip: '打开学习通网页（新页面）',
                icon: const Icon(Icons.open_in_browser),
                onPressed: _openBrowser,
              ),
              // 固定入口：扫一扫 + 账号头像（与侧栏同名入口行为一致）
              const ShellScanButton(),
              const ShellAccountButton(),
            ],
          ),
          body: PageBody(
            maxWidth: 760,
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: <Widget>[
                _ProfileCard(
                  onLogin: _login,
                  onLogout: _logout,
                ),
                const SizedBox(height: 8),
                _Entries(
                  onAccounts: _accounts,
                  onSettings: _openSettings,
                  onBrowser: _openBrowser,
                  onFavorites: _openFavorites,
                  onHistory: _openHistory,
                ),
                const SettingsFooter(),
                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 顶部用户卡：头像 + 昵称 / 学校 + 登录或退出动作。
class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.onLogin, required this.onLogout});

  final Future<void> Function() onLogin;
  final Future<void> Function() onLogout;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final bool loggedIn = Account.instance.loggedIn;
    final UserProfile p = UserProfileStore.instance.profile;

    final String name = loggedIn ? UserProfileStore.instance.displayName : '未登录';

    final List<String> bits = <String>[];
    if (loggedIn) {
      if (p.school.trim().isNotEmpty) bits.add(p.school.trim());
      if (p.uname.trim().isNotEmpty) bits.add(p.uname.trim());
      if (bits.isEmpty) bits.add('UID ${Account.instance.uid}');
    } else {
      bits.add('登录后可看课程、作业与考试');
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          UserAvatar(
            url: loggedIn ? UserProfileStore.instance.avatarUrl : null,
            name: name,
            size: 56,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  bits.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (loggedIn)
            TextButton(
              onPressed: () => onLogout(),
              style: TextButton.styleFrom(foregroundColor: cs.error),
              child: const Text('退出'),
            )
          else
            FilledButton(
              onPressed: () => onLogin(),
              child: const Text('登录'),
            ),
        ],
      ),
    );
  }
}

/// 入口列表：登录和账号管理 / 收藏 / 历史 / 设置 / 打开网页。
///
/// 未登录时也给「设置」——UA、注入脚本这些是登录前就该能改的。
class _Entries extends StatelessWidget {
  const _Entries({
    required this.onAccounts,
    required this.onSettings,
    required this.onBrowser,
    required this.onFavorites,
    required this.onHistory,
  });

  final VoidCallback onAccounts;
  final VoidCallback onSettings;
  final VoidCallback onBrowser;
  final VoidCallback onFavorites;
  final VoidCallback onHistory;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool mobile = AppSettings.instance.uaSurface == CxSurface.mobile;
    final int accountCount = Account.instance.accounts.length;
    final int favoriteCount = WebFavorites.all().length;
    final int historyCount = WebHistory.all().length;
    // 用 Material 而不是带背景色的 Container：ListTile 的底色与水波纹
    // 画在最近的 Material 上，被 DecoratedBox 盖住会触发框架断言。
    return Material(
      color: cs.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: cs.outlineVariant),
      ),
      child: Column(
        children: <Widget>[
          ListTile(
            leading: const Icon(Icons.manage_accounts_outlined),
            title: const Text('登录和账号管理'),
            subtitle: Text(
              Account.instance.loggedIn
                  ? '${Account.instance.activeName} · 已保存 $accountCount 个账号'
                  : '扫码 / 密码 / 网页 / Cookie 登录 · 多账号切换',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: onAccounts,
          ),
          Divider(height: 1, indent: 56, color: cs.outlineVariant),
          ListTile(
            leading: const Icon(Icons.bookmarks_outlined),
            title: const Text('收藏'),
            subtitle: Text(
              '共 $favoriteCount 项（含内置）· 点一下直接打开',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: onFavorites,
          ),
          Divider(height: 1, indent: 56, color: cs.outlineVariant),
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('历史'),
            subtitle: Text(
              historyCount == 0 ? '还没有浏览记录' : '共 $historyCount 条 · 点一下重新打开',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: onHistory,
          ),
          Divider(height: 1, indent: 56, color: cs.outlineVariant),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('设置'),
            subtitle: const Text(
              '账号 · 客户端身份 · 网页与登录 · 外观 · 注入 · 环境',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: onSettings,
          ),
          Divider(height: 1, indent: 56, color: cs.outlineVariant),
          ListTile(
            leading: const Icon(Icons.open_in_browser),
            title: const Text('打开学习通网页'),
            subtitle: Text('新页面打开 · 当前 ${mobile ? '手机端' : 'PC 端'}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onBrowser,
          ),
        ],
      ),
    );
  }
}
