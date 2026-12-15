import 'package:flutter/material.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/model/user_profile.dart';
import 'package:study_app/features/account/tabs/login_tab_body.dart';

/// 「Cookie」tab：把一段现成的 cookie 粘贴进来直接登录。
///
/// 成功回调参数 = 实际写入的字段数；失败错误显示在表单内。
///
/// 典型来源：
///   * 浏览器 DevTools → Network → 任意 chaoxing.com 请求 → 请求头 `Cookie`；
///   * 浏览器 Application → Cookies → 手动拼；
///   * 外部工具读取后粘贴（也可以直接调桥 op `host.cookie.set`）。
class CookieLoginPanel extends StatefulWidget {
  const CookieLoginPanel({super.key, required this.onSuccess});

  /// 登录成功回调：参数是写入的字段数（`k=v` 的条数）。
  final ValueChanged<int> onSuccess;

  @override
  State<CookieLoginPanel> createState() => _CookieLoginPanelState();
}

class _CookieLoginPanelState extends State<CookieLoginPanel>
    with AutomaticKeepAliveClientMixin<CookieLoginPanel> {
  final TextEditingController _text = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final String raw = _text.text.trim();
    if (Account.parseCookieHeader(raw).isEmpty) {
      setState(() => _error = '没解析出 k=v —— 需要浏览器里那种 `k=v; k2=v2` 的串');
      return;
    }
    final int count = Account.parseCookieHeader(raw).length;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final CookieLoginResult r = await Account.instance.loginWithCookie(raw);
      if (!r.ok) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = r.message.isEmpty ? 'Cookie 登录失败' : r.message;
        });
        return;
      }
      // 换号了：头像/昵称要立刻跟着 uid 换（昵称等页面推一次再补）
      await UserProfileStore.instance.syncUid();
      if (!mounted) return;
      widget.onSuccess(count);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '写入失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ColorScheme cs = Theme.of(context).colorScheme;
    return LoginTabBody(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '把浏览器 DevTools → Network → 请求头里的 `Cookie` 整条粘进来（形如 `k=v; k2=v2`）。\n'
            '同名覆盖、其余保留；写入后回网页 tab 点「重载」即可生效。',
            style: TextStyle(fontSize: 12, height: 1.5, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            enabled: !_busy,
            minLines: 4,
            maxLines: 8,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            decoration: const InputDecoration(
              hintText: '_uid=123456; vc3=...; uf=...; p_auth_token=...',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(fontSize: 12, color: cs.error)),
          ],
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _busy ? null : _submit,
              icon: _busy
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.login, size: 18),
              label: const Text('注入并登录'),
            ),
          ),
        ],
      ),
    );
  }
}
