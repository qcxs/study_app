import 'package:flutter/material.dart';

import 'package:study_app/core/api/native_login.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/auth/sso_bootstrap.dart';
import 'package:study_app/core/model/user_profile.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/features/account/tabs/login_tab_body.dart';
import 'package:study_app/features/account/web_login_page.dart';

/// 「密码」tab：走 APK 原生接口（不打开网页），与 APK 登录页同一套 AES 加密。
///
/// 流程：`loginregister`（AES-ECB 的 logininfo）→ 核心 cookie →
/// `Account.loginWithCookie`（按 uid 去重）→ SSO 换 `cxcid/cxSecret` + 用户资料。
///
/// PC 网页的账号密码登录不在这里复刻：它本质上就是登录页的一次 AJAX，
/// 走「网页」tab 的「PC 账号密码登录」那条路（验证码/双因子都能完整走）。
class PasswordLoginPanel extends StatefulWidget {
  const PasswordLoginPanel({super.key, required this.onSuccess});

  /// 登录成功回调：参数是一句给 UI 展示的消息。
  final ValueChanged<String> onSuccess;

  @override
  State<PasswordLoginPanel> createState() => _PasswordLoginPanelState();
}

class _PasswordLoginPanelState extends State<PasswordLoginPanel>
    with AutomaticKeepAliveClientMixin<PasswordLoginPanel> {
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  bool _needVerify = false;
  String _verifyUrl = '';
  String _verifyCookies = '';
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _needVerify = false;
      _verifyUrl = '';
      _verifyCookies = '';
    });
    try {
      final NativeLoginResult r = await NativeLoginClient.loginWithPassword(
        username: _username.text,
        password: _password.text,
        userAgent: AppSettings.instance.buildMobileAppUa(),
      );
      if (!r.ok) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _needVerify = r.needVerify;
          _verifyUrl = r.verifyUrl;
          _verifyCookies = r.cookie;
          _error = r.message.isEmpty ? '登录失败' : r.message;
        });
        return;
      }

      final CookieLoginResult login =
          await Account.instance.loginWithCookie(r.cookie);
      if (!login.ok) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = login.message.isEmpty ? '登录态写入失败' : login.message;
        });
        return;
      }

      await UserProfileStore.instance.syncUid();
      // 用刚拿到的 cookie 换 SSO 凭据；响应里同时带用户资料。
      final SsoBootstrapResult sso = await refreshSsoCredential();
      if (!mounted) return;
      widget.onSuccess(
        '${login.message} · ${Account.instance.describe()}；${sso.message}',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '登录失败：$e';
      });
    }
  }

  /// 服务端要求验证时，直接转网页登录（WebView 能完整走短信/滑块/运营商验证）。
  ///
  /// 优先打开服务端下发的 `webUrl`（`tocheckmessage`），并把登录响应里的
  /// `JSESSIONID/route` 写进 WebView，保证验证页接上同一会话；
  /// 没有 `webUrl` 时退回通用登录页。
  Future<void> _goWebLogin() async {
    if (_busy) return;
    final bool? ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => WebLoginPage(
          initialUrl: _verifyUrl.isEmpty ? null : _verifyUrl,
          initialCookies: _verifyCookies,
          title: _verifyUrl.isEmpty ? '账号登录（网页）' : '安全验证',
        ),
      ),
    );
    if (!mounted) return;
    if (ok == true) {
      widget.onSuccess('已保存登录态：${Account.instance.describe()}');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool canSubmit = !_busy;
    return LoginTabBody(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '走学习通 APK 原生登录接口，不打开网页。\n'
            '密码只用于本次请求，不写入任何存储；登录成功后自动换 SSO 签名凭据。\n'
            'PC 端的账号密码登录请用「网页 → PC 账号密码登录」。',
            style: TextStyle(fontSize: 12, height: 1.5, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _username,
            enabled: !_busy,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '手机号 / 学号',
              hintText: '与 APK 登录页一致',
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _password,
            enabled: !_busy,
            obscureText: _obscure,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: '密码',
              isDense: true,
              suffixIcon: IconButton(
                tooltip: _obscure ? '显示密码' : '隐藏密码',
                icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility, size: 18),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(fontSize: 12, color: cs.error),
            ),
          ],
          if (_needVerify) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              '这个账号/设备触发了安全验证（短信/滑块/双因子），接口没有复刻验证流程；'
              '点下面的「${_verifyUrl.isEmpty ? '改用网页登录' : '去完成安全验证'}」'
              '可以在网页里完成验证，完成后会自动保存登录态。',
              style: TextStyle(fontSize: 11, height: 1.45, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _goWebLogin,
                icon: const Icon(Icons.open_in_browser, size: 16),
                label: Text(_verifyUrl.isEmpty ? '改用网页登录' : '去完成安全验证'),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: canSubmit ? _submit : null,
              icon: _busy
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.login, size: 18),
              label: const Text('登录'),
            ),
          ),
        ],
      ),
    );
  }
}
