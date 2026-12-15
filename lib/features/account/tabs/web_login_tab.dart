import 'package:flutter/material.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/features/account/tabs/login_tab_body.dart';
import 'package:study_app/features/account/web_login_page.dart';

/// 「网页」tab：网页登录的两个入口（普通网页登录 / PC 客户端账号密码登录）。
///
/// 登录页本身是完整 WebView（[WebLoginPage]），不嵌在 tab 里：
/// 它会清空 WebView cookie、有自己的顶栏与轮询逻辑，push 成子页最稳。
class WebLoginTab extends StatefulWidget {
  const WebLoginTab({
    super.key,
    this.initialPc = false,
    required this.onSuccess,
  });

  /// 从「PC 账号密码登录」入口进来时，高亮 PC 选项。
  final bool initialPc;

  /// 登录成功回调：参数是一句给 UI 展示的消息。
  final ValueChanged<String> onSuccess;

  @override
  State<WebLoginTab> createState() => _WebLoginTabState();
}

class _WebLoginTabState extends State<WebLoginTab>
    with AutomaticKeepAliveClientMixin<WebLoginTab> {
  bool _busy = false;

  @override
  bool get wantKeepAlive => true;

  Future<void> _open({required bool pc}) async {
    if (_busy) return;
    final int beforeCount = Account.instance.accounts.length;
    final String beforeUid = Account.instance.uid;
    final String beforeCookie = Account.instance.cookie;
    setState(() => _busy = true);
    try {
      await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => WebLoginPage(
            initialUrl: pc ? WebLoginPage.pcLoginUrl : null,
            title: pc ? 'PC 账号密码登录' : '账号登录（网页）',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    // 只按「账号/会话真的变了」判断成功：用户点「完成」但没登录时不该算成功。
    final bool changed = Account.instance.accounts.length != beforeCount ||
        Account.instance.uid != beforeUid ||
        Account.instance.cookie != beforeCookie;
    if (changed) {
      widget.onSuccess('已保存登录态：${Account.instance.describe()}');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool highlightPc = widget.initialPc;
    return LoginTabBody(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '网页登录会打开学习通登录页，验证码、短信、双因子都能在页面里走完；'
            '登录成功后自动读回 cookie 并保存。',
            style: TextStyle(fontSize: 12, height: 1.5, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          _LoginEntryCard(
            icon: Icons.public,
            title: '网页登录',
            description: '普通登录页（passport2.chaoxing.com），适合扫码或账号密码登录。',
            highlighted: !highlightPc,
            enabled: !_busy,
            onTap: () => _open(pc: false),
          ),
          const SizedBox(height: 10),
          _LoginEntryCard(
            icon: Icons.desktop_windows_outlined,
            title: 'PC 账号密码登录',
            description: '与电脑客户端同一个登录页（pcxxtpage=2），页面自己发 /fanyalogin。',
            highlighted: highlightPc,
            enabled: !_busy,
            onTap: () => _open(pc: true),
          ),
          if (_busy) ...<Widget>[
            const SizedBox(height: 14),
            const Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 网页登录选项卡片（整卡可点）。
class _LoginEntryCard extends StatelessWidget {
  const _LoginEntryCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.highlighted,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final bool highlighted;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Material(
      color: highlighted ? cs.primaryContainer.withValues(alpha: 0.35) : cs.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: highlighted ? cs.primary : cs.outlineVariant,
          width: highlighted ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 24, color: cs.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: TextStyle(fontSize: 11, height: 1.4, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, size: 20, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
