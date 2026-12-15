import 'package:flutter/material.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/platform/local_env.dart';
import 'package:study_app/core/auth/sso_bootstrap.dart';
import 'package:study_app/features/account/cookie_login_dialog.dart';

/// 设置页统一 snackbar。
void settingsToast(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
  );
}

/// 粘贴 cookie 登录（账号区 / 登录态区共用）。
Future<void> settingsCookieLogin(BuildContext context) async {
  final int? n = await showCookieLoginDialog(context);
  if (!context.mounted || n == null) return;
  if (n == 0) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('没解析出 cookie（需要 `k=v; k2=v2` 形式）')),
    );
    return;
  }
  // Cookie 登录后就地换一次 SSO 签名凭据（与网页登录后的自动刷新对齐）。
  final SsoBootstrapResult sso = await refreshSsoCredential();
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('已写入 $n 个字段 · ${Account.instance.describe()}；${sso.message}')),
  );
}

/// 分组标题（小图标 + 主色标题）。
class SettingsGroupHeader extends StatelessWidget {
  const SettingsGroupHeader({
    super.key,
    required this.title,
    required this.icon,
  });

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 6),
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// 品牌头：logo + 名称。换 logo 见 `tool/gen_icons.py`（源图 `branding/logo.png`）。
class SettingsBrandHeader extends StatelessWidget {
  const SettingsBrandHeader({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final double side = compact ? 28 : 40;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          compact ? 12 : 4, compact ? 0 : 4, 8, compact ? 10 : 12),
      child: Row(
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(side * 0.24),
            child: Image.asset(
              'assets/branding/logo.png',
              width: side,
              height: side,
              filterQuality: FilterQuality.medium,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '学习通 Study',
                  style: TextStyle(
                    fontSize: compact ? 13.5 : 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '非官方客户端 · 网页壳',
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 页脚。
class SettingsFooter extends StatelessWidget {
  const SettingsFooter({super.key});

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      children: <Widget>[
        const SizedBox(height: 8),
        Text(
          'study_app · 学习通跨平台客户端（非官方）',
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.outline,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'HostConfig 默认值来自 ${LocalEnv.enabled ? 'local_env.dart' : '设置里的 UA 档位'}',
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.outline,
          ),
        ),
      ],
    );
  }
}
