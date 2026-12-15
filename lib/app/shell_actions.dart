import 'package:flutter/material.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/ui/user_avatar.dart';
import 'package:study_app/core/model/user_profile.dart';
import 'package:study_app/features/account/account_switcher_dialog.dart';
import 'package:study_app/features/scan/scan_entry.dart';

/// 外壳固定入口：**扫一扫**（顶栏 actions / 侧栏 leading 共用）。
///
/// 不放业务逻辑：识别完的结果交给 `scan_entry.dart` 决定「打开 / 复制」。
class ShellScanButton extends StatelessWidget {
  const ShellScanButton({super.key, this.iconSize = 22});

  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: '扫一扫',
      iconSize: iconSize,
      icon: const Icon(Icons.qr_code_scanner),
      onPressed: () => openQuickScan(context),
    );
  }
}

/// 外壳固定入口：**账号头像**（点开 [AccountSwitcherDialog]）。
///
/// 未登录也显示（退化成首字/人形图标），点开可以直接登录。
class ShellAccountButton extends StatelessWidget {
  const ShellAccountButton({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        Account.instance,
        UserProfileStore.instance,
      ]),
      builder: (BuildContext context, Widget? child) {
        final bool loggedIn = Account.instance.loggedIn;
        final UserProfileStore store = UserProfileStore.instance;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Tooltip(
            message: loggedIn
                ? '${store.displayName}\n${Account.instance.describe()}'
                : '未登录，点击登录 / 切换账号',
            // 头像本身只有 30~36，这里用不透明点击区把可点范围补到 ~44（触屏好按）。
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => showAccountSwitcher(context),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: UserAvatar(
                  url: loggedIn ? store.avatarUrl : '',
                  name: loggedIn ? store.displayName : '',
                  size: size,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
