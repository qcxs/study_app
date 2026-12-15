import 'package:flutter/material.dart';

import 'package:study_app/app/app_tabs.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/model/account_entry.dart';
import 'package:study_app/core/ui/user_avatar.dart';
import 'package:study_app/core/model/user_profile.dart';
import 'package:study_app/features/account/login_page.dart';

/// 「账号」弹窗：顶栏/侧栏头像点开后的一站式账号操作。
///
/// 弹窗结构：
///   * 顶部：标题 + 添加账号（进统一「登录」页）+ 关闭；
///   * 当前账号：头像 / 昵称 / uid，右侧「退出」（未登录时是「登录」）；
///   * 切换账号：其它已保存账号点一下直接切（切完自动关弹窗），右侧可删除；
///   * 底部：「添加账号」进 [LoginPage]（扫码 / 密码 / 网页 / Cookie 四 tab）。
///
/// 多账号与 cookie 替换都由 [Account] 负责，这里只做展示与触发。
Future<void> showAccountSwitcher(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext _) => const AccountSwitcherDialog(),
  );
}

class AccountSwitcherDialog extends StatelessWidget {
  const AccountSwitcherDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 40),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[
            Account.instance,
            UserProfileStore.instance,
          ]),
          builder: (BuildContext context, Widget? child) {
            final bool loggedIn = Account.instance.loggedIn;
            final List<AccountEntry> others = Account.instance.accounts
                .where((AccountEntry e) => e.uid != Account.instance.activeUid)
                .toList();
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _header(context, loggedIn: loggedIn),
                const Divider(height: 20),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _currentRow(context, loggedIn: loggedIn),
                ),
                const Divider(height: 16),
                if (others.isNotEmpty) ...<Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                    child: Text(
                      '切换账号',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                  ),
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: ListView(
                        shrinkWrap: true,
                        children: <Widget>[
                          for (final AccountEntry e in others)
                            _otherTile(context, e),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                ],
                _footer(context),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _header(BuildContext context, {required bool loggedIn}) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final int n = Account.instance.accounts.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 6, 0),
      child: Row(
        children: <Widget>[
          const Expanded(
            child: Text(
              '账号',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ),
          if (n > 0)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Text(
                '已保存 $n 个',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ),
          IconButton(
            tooltip: '添加账号',
            icon: const Icon(Icons.add, size: 20),
            onPressed: () => _openLogin(context),
          ),
          IconButton(
            tooltip: '关闭',
            icon: const Icon(Icons.close, size: 20),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _currentRow(BuildContext context, {required bool loggedIn}) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final UserProfileStore store = UserProfileStore.instance;
    final AccountEntry? active = Account.instance.activeEntry;
    // 资料页推上来的昵称优先；还没推到就用账号记录里的名字（同样来自页面/登录接口）。
    final String profileName = store.profile.name.trim();
    final String name = !loggedIn
        ? '未登录'
        : (profileName.isNotEmpty
            ? profileName
            : (active?.displayName ?? store.displayName));
    final String uid = Account.instance.uid;
    final String school = store.profile.school.trim().isNotEmpty
        ? store.profile.school.trim()
        : (active?.school.trim() ?? '');
    final String sub = !loggedIn
        ? '登录后可看课程、作业与考试'
        : (school.isNotEmpty ? '$school · uid=$uid' : 'uid=$uid');
    final bool expired = active?.expired ?? false;

    return Row(
      children: <Widget>[
        UserAvatar(
          url: loggedIn ? store.avatarUrl : '',
          name: loggedIn ? name : '',
          size: 44,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (expired) ...<Widget>[
                    const SizedBox(width: 6),
                    Text(
                      '已过期',
                      style: TextStyle(fontSize: 11, color: cs.error),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
        if (loggedIn)
          TextButton(
            onPressed: () => _logout(context),
            style: TextButton.styleFrom(foregroundColor: cs.error),
            child: const Text('退出'),
          )
        else
          FilledButton.tonal(
            onPressed: () => _openLogin(context),
            child: const Text('登录'),
          ),
      ],
    );
  }

  Widget _otherTile(BuildContext context, AccountEntry e) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: UserAvatar(
        url: UserProfile.avatarUrlFor(e.uid),
        name: e.displayName,
        size: 32,
      ),
      title: Text(
        e.expired ? '${e.displayName}（已过期）' : e.displayName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 14,
          color: e.expired ? cs.onSurfaceVariant : null,
        ),
      ),
      subtitle: Text(
        e.school.trim().isNotEmpty ? '${e.school.trim()} · uid=${e.uid}' : 'uid=${e.uid}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            tooltip: '删除',
            icon: const Icon(Icons.delete_outline, size: 18),
            visualDensity: VisualDensity.compact,
            onPressed: () => _remove(context, e),
          ),
          Icon(Icons.swap_horiz, size: 18, color: cs.onSurfaceVariant),
        ],
      ),
      onTap: () => _switchTo(context, e),
    );
  }

  Widget _footer(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: Row(
        children: <Widget>[
          TextButton.icon(
            onPressed: () => _openLogin(context),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('添加账号'),
          ),
          const Spacer(),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Future<void> _switchTo(BuildContext context, AccountEntry e) async {
    final NavigatorState nav = Navigator.of(context);
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    nav.pop();
    final bool ok = await Account.instance.switchTo(e.uid);
    messenger?.showSnackBar(
      SnackBar(content: Text(ok ? '已切换到 ${e.displayName}' : '切换失败')),
    );
  }

  Future<void> _remove(BuildContext context, AccountEntry e) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('删除账号'),
        content: Text('从本机删除 ${e.displayName}（uid=${e.uid}）？\n'
            '只会清掉保存的登录态，不影响学习通账号本身。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    await Account.instance.remove(e.uid);
    messenger?.showSnackBar(SnackBar(content: Text('已删除 ${e.displayName}')));
  }

  Future<void> _logout(BuildContext context) async {
    final NavigatorState nav = Navigator.of(context);
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    nav.pop();
    final bool ok = await Account.instance.logoutCurrent();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          !ok
              ? '当前没有登录'
              : Account.instance.loggedIn
                  ? '已退出，当前账号：${Account.instance.activeName}'
                  : '已退出登录',
        ),
      ),
    );
  }

  /// 先关弹窗再压统一「登录」页：弹窗的 context 在 pop 后退场动画期间不可再用。
  /// 登录成功（返回 true）→ 自动跳课程 tab。
  Future<void> _openLogin(BuildContext context) async {
    final NavigatorState nav = Navigator.of(context);
    nav.pop();
    final bool? ok = await nav.push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const LoginPage()),
    );
    if (ok == true) AppTabs.selectCourses();
  }
}
