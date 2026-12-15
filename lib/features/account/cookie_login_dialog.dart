import 'package:flutter/material.dart';

import 'package:study_app/features/account/tabs/cookie_login_panel.dart';

/// 「Cookie 登录」对话框（薄壳）：内容是 [CookieLoginPanel]。
///
/// 返回值 = 实际写入的字段数；用户取消或没解析出 `k=v` 时返回 null。
/// 设置页 / WebConsole 信息面板继续用这个对话框；统一登录页直接用 tab。
Future<int?> showCookieLoginDialog(BuildContext context) {
  return showDialog<int>(
    context: context,
    builder: (BuildContext ctx) => AlertDialog(
      title: Row(
        children: <Widget>[
          Icon(Icons.vpn_key_outlined, size: 20, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          const Text('Cookie 登录'),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: CookieLoginPanel(
          onSuccess: (int n) => Navigator.of(ctx).pop(n),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('取消'),
        ),
      ],
    ),
  );
}
