import 'dart:async';

import 'package:flutter/material.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/platform/native_channel.dart';
import 'package:study_app/core/auth/sso_bootstrap.dart';
import 'package:study_app/core/ua/ua_presets.dart';
import 'package:study_app/features/console/web_console_page.dart';

/// App 自己登录（**Web 登录 + 读回 cookie**）。
///
/// 官方客户端的做法（6.2.3 无壳包实证）：
///   * 登录页就是 H5（`passport2.chaoxing.com/login`），WebView 里完成后登录态落在 CookieManager；
///   * 原生侧再读 cookie 复用（`passport2.chaoxing.com/api/cookies`、
///     `cookie.saveCookies`、`PersistentCookieJar` 都指向同一件事）。
///
/// 本页只做两件事：
///   1. 用 **PC UA** 打开登录页（登录页只认 PC UA，App UA 会被重定向到下载页）；
///      设置里选的是 PC 档时**跟随设置**（含 PC 客户端官方 UA / 版本跟随），
///      选的是手机档时退回桌面浏览器 UA（否则登录页直接打不开）；
///   2. 登录完成后自动（或点右上角「读取登录态」）从 CookieManager 捞出 cookie 存起来，
///      全 App（考试/网页等 tab）复用。
class WebLoginPage extends StatefulWidget {
  const WebLoginPage({
    super.key,
    this.onLoggedIn,
    this.initialUrl,
    this.initialCookies = '',
    this.title = '账号登录（网页）',
  });

  final void Function()? onLoggedIn;

  /// 覆盖默认登录页（例如原生登录返回的 `tocheckmessage` 安全验证页）。
  final String? initialUrl;

  /// 首次加载时先写入 WebView 的 cookie（`k=v; k2=v2`）。
  ///
  /// 原生登录的验证挑战会下发 `JSESSIONID/route`，验证页需要它们才能接上同一会话。
  final String initialCookies;

  final String title;

  static const String loginUrl =
      'https://passport2.chaoxing.com/login?fid=&refer=https%3A%2F%2Fi.chaoxing.com';

  /// PC 客户端登录窗加载的就是这条。
  ///
  /// 与 [loginUrl] 的区别：`pcxxtpage=2` 让页面直接进「账号密码」形态，
  /// 且 `refer` 指回电脑端登录完成页，登录后与 PC 客户端行为一致。
  ///
  /// ⚠️ 这条 URL 的 HTML 把 **账号表单和二维码面板都写成 `display:none`**，
  /// 由页面 JS 按 UA 决定显示哪个（`login.html` 的 `$(function(){…})`）：
  /// 只有 UA 带 `ChaoXingStudy_1000371_…`（apiVersion≥154）才会自动点 `.ewmIcon`；
  /// 桌面浏览器 UA 两条自动分支都不命中 → 空白卡（只剩切换图标）。
  /// 所以打开本页必须配 [WebLoginPage.pcUaOverride]。
  static const String pcLoginUrl =
      'https://passport2.chaoxing.com/login?loginType=1&fid=&newversion=true'
      '&refer=https%3A%2F%2Fk.chaoxing.com%2Fres%2Fstudy%2FloginComplete.html'
      '&pcxxtpage=2';

  /// `pcLoginUrl` 专用 UA：官方 PC 客户端形态（`ChaoXingStudy_1000371_…_pc_<build>_<buildNo>`）。
  ///
  /// 页面从这个 UA 解析出 `productid=1000371`、`apiVersion=<buildNo>`：
  /// `isPcXxt()` → 自动切到扫码形态（官方客户端的默认样子）；
  /// `isNeedShowAutoLogin()` → 还会去问「本机上次账号」（桥没回应就只留普通二维码，不影响使用）。
  static String pcUaOverride() => AppSettings.instance.buildPcRequestUa();

  @override
  State<WebLoginPage> createState() => _WebLoginPageState();
}

class _WebLoginPageState extends State<WebLoginPage> {
  bool _busy = false;

  /// 登录页可能是 AJAX 登录（不触发整页 load），所以额外轮询 cookie。
  Timer? _poll;
  bool _loginSaved = false;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _autoCapture());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// 轮询到 `_uid` 就保存（补 `onProgress` 只覆盖整页导航的缺口）。
  ///
  /// 与当前会话完全一致时不写：这样「已登录 A，再打开登录页加 B」时
  /// 不会把 A 当成登录完成而停止轮询。
  Future<void> _autoCapture() async {
    if (!mounted || _busy || _loginSaved) return;
    final String cookie = await Account.instance.readWebViewCookie();
    if (!mounted || _loginSaved) return;
    if (cookie.isEmpty || cookie == Account.instance.cookie) return;
    if (!cookie.contains('_uid=')) return;
    _loginSaved = true;
    await Account.instance.save(cookie);
    final SsoBootstrapResult sso = await refreshSsoCredential();
    if (!mounted) return;
    widget.onLoggedIn?.call();
    if (sso.ok) {
      // 头像/资料已随 SSO 写入账号；按要求直接关掉登录页。
      await _closeAfterLogin();
    } else {
      _toast('已保存登录态；${sso.message}');
    }
  }

  Future<void> _capture() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final String cookie = await Account.instance.captureFromWebView();
      if (!mounted) return;
      if (cookie.isEmpty) {
        _toast('没读到 cookie：先在这个页面登录成功，再点一次');
        return;
      }
      _loginSaved = true;
      // 顺手把考试端签名凭据换回来（同一个 cookie 会话，过时就要重取）。
      final SsoBootstrapResult sso = await refreshSsoCredential();
      if (!mounted) return;
      widget.onLoggedIn?.call();
      if (sso.ok) {
        await _closeAfterLogin();
      } else {
        _toast('已保存登录态；${sso.message}');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _closeAfterLogin() async {
    if (!mounted || _closing) return;
    _closing = true;
    final NavigatorState nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop(true);
      return;
    }
    _toast('已保存登录态：${Account.instance.describe()}');
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );
  }

  /// 登录页的 UA 策略：设置里选 PC 档时跟随设置（能用到 PC 客户端官方 UA / 版本跟随），
  /// 选手机档时仍钉桌面浏览器 —— 登录页只认 PC UA，拿 App UA 会被重定向到下载页。
  UaPolicy get _uaPolicy =>
      AppSettings.instance.uaMode == UaMode.pc ? UaPolicy.follow : UaPolicy.pcBrowser;

  /// `pcLoginUrl` 必须用官方 PC 客户端 UA：页面靠它决定「默认显示二维码」。
  /// 其它入口返回 null（走 [_uaPolicy]）。
  String? get _uaOverride =>
      widget.initialUrl == WebLoginPage.pcLoginUrl ? WebLoginPage.pcUaOverride() : null;

  @override
  Widget build(BuildContext context) {
    return WebConsolePage(
      title: widget.title,
      initialUrl: widget.initialUrl ?? WebLoginPage.loginUrl,
      initialCookies: widget.initialCookies,
      userAgentOverride: _uaOverride,
      // 安全验证页验证完成后发 CLIENT_THIRD_LOGIN；本页负责保存 cookie + 换 SSO 后关闭。
      popOnThirdLogin: true,
      // 登录页必须无状态：清掉上一次 WebView 的 cookie，也不注入当前账号的会话。
      clearCookiesOnStart: true,
      injectAccountCookies: false,
      uaPolicy: _uaPolicy,
      extraActions: <Widget>[
        if (_busy)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          )
        else
          IconButton(
            tooltip: '读取登录态并保存（登录成功后点）',
            icon: const Icon(Icons.key),
            onPressed: _capture,
          ),
        TextButton(
          onPressed: () {
            if (Account.instance.loggedIn) {
              Navigator.of(context).pop(true);
            } else {
              _toast('还没检测到登录态：先在页面里完成登录');
            }
          },
          child: const Text('完成'),
        ),
        if (!NativeChannel.supported)
          const Tooltip(
            message: '当前平台不支持读取 WebView cookie（仅 Android）',
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Icon(Icons.info_outline, size: 18, color: Colors.orange),
            ),
          ),
      ],
    );
  }
}