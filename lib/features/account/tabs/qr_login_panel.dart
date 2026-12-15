import 'dart:async';

import 'package:flutter/material.dart';

import 'package:study_app/core/api/qr_login.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/auth/sso_bootstrap.dart';
import 'package:study_app/core/model/user_profile.dart';
import 'package:study_app/core/ui/user_avatar.dart';
import 'package:study_app/features/account/tabs/login_tab_body.dart';
import 'package:study_app/features/account/web_login_page.dart';

/// 「扫码」tab：本机出二维码，手机端学习通 App 扫码确认，本机直接拿到登录态。
///
/// 协议见 [QrLoginSession]：取码 → 展示 PNG → 每 3 秒轮询 `getauthstatus/v2`。
/// 成功后走与「Cookie 登录」相同的落库路径（按 uid 去重 + 换 SSO 凭据）。
///
/// 轮询由 [active] 控制：只有本 tab 被选中时才轮询，切走立即停。
class QrLoginPanel extends StatefulWidget {
  const QrLoginPanel({
    super.key,
    required this.active,
    required this.onSuccess,
  });

  /// 当前是否选中本 tab。
  final bool active;

  /// 登录成功回调：参数是一句给 UI 展示的消息。
  final ValueChanged<String> onSuccess;

  @override
  State<QrLoginPanel> createState() => _QrLoginPanelState();
}

class _QrLoginPanelState extends State<QrLoginPanel>
    with AutomaticKeepAliveClientMixin<QrLoginPanel> {
  static const Duration _interval = Duration(seconds: 3);

  /// 二维码失效后自动重取的次数上限（服务端页面是 50 次轮询后置灰）。
  static const int _maxAutoRefresh = 3;

  QrLoginSession? _session;
  QrLoginTicket? _ticket;
  Timer? _timer;
  bool _busy = true;
  bool _polling = false;
  int _autoRefresh = 0;

  QrLoginState _state = QrLoginState.waiting;
  String _message = '正在生成二维码…';
  String _nickname = '';
  String _uid = '';
  String _twoFactorUrl = '';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    if (widget.active) {
      _restart();
    } else {
      _busy = false;
      _message = '切到本页后生成二维码';
    }
  }

  @override
  void didUpdateWidget(covariant QrLoginPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active == oldWidget.active) return;
    if (widget.active) {
      if (_session == null) {
        _restart();
      } else {
        _startPolling();
      }
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _session?.close();
    super.dispose();
  }

  Future<void> _restart() async {
    _timer?.cancel();
    _session?.close();
    final QrLoginSession session = QrLoginSession();
    _session = session;
    _autoRefresh = 0;
    setState(() {
      _busy = true;
      _ticket = null;
      _state = QrLoginState.waiting;
      _nickname = '';
      _uid = '';
      _twoFactorUrl = '';
      _message = '正在生成二维码…';
    });
    try {
      final QrLoginTicket ticket = await session.start();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _ticket = ticket;
        _message = '请用学习通 App 扫码';
      });
      _startPolling();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _state = QrLoginState.error;
        _message = '二维码生成失败：$e';
      });
    }
  }

  /// 只重取二维码（uuid/enc 会变，会话保持不变）。
  Future<void> _refreshTicket() async {
    final QrLoginSession? session = _session;
    if (session == null || _busy) return;
    setState(() {
      _busy = true;
      _message = '正在刷新二维码…';
    });
    try {
      final QrLoginTicket ticket = await session.refresh();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _ticket = ticket;
        _state = QrLoginState.waiting;
        _nickname = '';
        _uid = '';
        _message = '请用学习通 App 扫码';
      });
      _startPolling();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _state = QrLoginState.error;
        _message = '二维码刷新失败：$e';
      });
    }
  }

  void _startPolling() {
    _timer?.cancel();
    if (!widget.active || !mounted) return;
    _timer = Timer.periodic(_interval, (_) => _tick());
  }

  Future<void> _tick() async {
    final QrLoginSession? session = _session;
    if (session == null || _polling || !mounted || !widget.active) return;
    if (_state == QrLoginState.confirmed ||
        _state == QrLoginState.twoFactor ||
        _state == QrLoginState.forbidden ||
        _state == QrLoginState.error) {
      return;
    }
    _polling = true;
    try {
      final QrLoginPoll poll = await session.poll();
      if (!mounted) return;
      await _apply(poll);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _state = QrLoginState.error;
        _message = '轮询失败：$e';
      });
    } finally {
      _polling = false;
    }
  }

  Future<void> _apply(QrLoginPoll poll) async {
    switch (poll.state) {
      case QrLoginState.waiting:
        setState(() {
          _state = poll.state;
          _message = poll.message;
          _nickname = '';
          _uid = '';
        });
      case QrLoginState.scanned:
        setState(() {
          _state = poll.state;
          _message = poll.message;
          _nickname = poll.nickname;
          _uid = poll.uid;
        });
      case QrLoginState.expired:
        if (_autoRefresh < _maxAutoRefresh) {
          _autoRefresh++;
          await _refreshTicket();
        } else {
          _timer?.cancel();
          setState(() {
            _state = poll.state;
            _message = '二维码已失效，请点「刷新二维码」';
          });
        }
      case QrLoginState.canceled:
        setState(() {
          _state = poll.state;
          _message = poll.message;
        });
        _autoRefresh = 0;
        await _refreshTicket();
      case QrLoginState.forbidden:
        _timer?.cancel();
        setState(() {
          _state = poll.state;
          _message = poll.message;
        });
      case QrLoginState.twoFactor:
        _timer?.cancel();
        setState(() {
          _state = poll.state;
          _message = poll.message;
          _twoFactorUrl = poll.twoFactorUrl;
        });
        await _saveLogin(openVerify: true);
      case QrLoginState.confirmed:
        _timer?.cancel();
        setState(() {
          _state = poll.state;
          _message = '登录成功，正在保存…';
        });
        await _saveLogin();
      case QrLoginState.error:
        _timer?.cancel();
        setState(() {
          _state = poll.state;
          _message = poll.message;
        });
    }
  }

  /// 落库：按 uid 去重写入账号 → 同步资料 → 换 SSO 签名凭据。
  ///
  /// [openVerify] 为 true 时（二次验证），先保存 cookie，再打开验证页把它走完。
  Future<void> _saveLogin({bool openVerify = false}) async {
    final QrLoginSession? session = _session;
    if (session == null) return;
    final CookieLoginResult login =
        await Account.instance.loginWithCookie(session.cookie);
    if (!mounted) return;
    if (!login.ok) {
      setState(() {
        _state = QrLoginState.error;
        _message = login.message.isEmpty ? '登录态写入失败' : login.message;
      });
      return;
    }

    await UserProfileStore.instance.syncUid();
    final SsoBootstrapResult sso = await refreshSsoCredential();
    if (!mounted) return;

    if (openVerify && _twoFactorUrl.isNotEmpty) {
      final NavigatorState nav = Navigator.of(context);
      await nav.push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => WebLoginPage(
            initialUrl: _twoFactorUrl,
            initialCookies: session.cookie,
            title: '二次验证',
          ),
        ),
      );
      if (!mounted) return;
    }

    widget.onSuccess(
      '${login.message} · ${Account.instance.describe()}；${sso.message}',
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ColorScheme cs = Theme.of(context).colorScheme;
    return LoginTabBody(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Text(
            '打开手机端「学习通」→ 扫一扫 → 确认登录。\n'
            '登录成功后本机直接保存登录态（不经过网页）。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.5, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          _qrBox(cs),
          const SizedBox(height: 12),
          _statusLine(cs),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: _busy || _session == null ? null : _refreshTicket,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('刷新二维码'),
          ),
        ],
      ),
    );
  }

  Widget _qrBox(ColorScheme cs) {
    final QrLoginTicket? ticket = _ticket;
    return Container(
      width: 220,
      height: 220,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: cs.outlineVariant),
      ),
      alignment: Alignment.center,
      child: ticket == null
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Opacity(
              // 已确认/被拒/出错时把码压暗，避免继续被扫。
              opacity: _state == QrLoginState.waiting || _state == QrLoginState.scanned
                  ? 1
                  : 0.25,
              child: Image.memory(
                ticket.png,
                width: 200,
                height: 200,
                gaplessPlayback: true,
                filterQuality: FilterQuality.none,
              ),
            ),
    );
  }

  Widget _statusLine(ColorScheme cs) {
    final bool bad = _state == QrLoginState.error || _state == QrLoginState.forbidden;
    final Color color = bad ? cs.error : cs.onSurfaceVariant;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (_state == QrLoginState.scanned && _uid.isNotEmpty) ...<Widget>[
          UserAvatar(url: UserProfile.avatarUrlFor(_uid), name: _nickname, size: 22),
          const SizedBox(width: 6),
        ],
        if (bad || _state == QrLoginState.waiting)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Icon(
              bad ? Icons.error_outline : Icons.qr_code_scanner,
              size: 16,
              color: color,
            ),
          ),
        Flexible(
          child: Text(
            _nickname.isNotEmpty && _state == QrLoginState.scanned
                ? '$_nickname：$_message'
                : _message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: color),
          ),
        ),
      ],
    );
  }
}
