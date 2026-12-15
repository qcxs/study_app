import 'package:flutter/material.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/auth/sso_bootstrap.dart';
import 'package:study_app/core/ui/screen_size_ext.dart';
import 'package:study_app/features/account/login_methods.dart';
import 'package:study_app/features/account/tabs/cookie_login_panel.dart';
import 'package:study_app/features/account/tabs/password_login_panel.dart';
import 'package:study_app/features/account/tabs/qr_login_panel.dart';
import 'package:study_app/features/account/tabs/web_login_tab.dart';

/// 统一「登录」页：全屏 `Scaffold` + 4 个方式 Tab。
///
///   * 宽屏（`context.isWide`）：TabBar 放在 AppBar 标题行右侧（图标 + 文字）；
///   * 窄屏：TabBar 放在 `AppBar.bottom`，四等分、图标在上文字在下；
///   * 内容区 `TabBarView`，各面板自行保活（切走再切回不丢输入）；
///   * 扫码 tab 只在被选中时轮询，离开即停。
///
/// 登录成功的统一出口：toast + `Navigator.pop(true)`；
/// 调用方（「我的」/ 账号弹窗 / 设置）收到 `true` 后自动跳课程 tab。
class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    this.initial = LoginMethod.qr,
    this.webPc = false,
  });

  /// 初始选中的登录方式。
  final LoginMethod initial;

  /// 「网页」tab 里是否默认高亮 PC 账号密码登录。
  final bool webPc;

  static Future<bool?> open(
    BuildContext context, {
    LoginMethod initial = LoginMethod.qr,
    bool webPc = false,
  }) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => LoginPage(initial: initial, webPc: webPc),
      ),
    );
  }

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage>
    with SingleTickerProviderStateMixin<LoginPage> {
  late final TabController _tab;
  late int _index;
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    _index = widget.initial.index;
    _tab = TabController(
      length: kLoginMethods.length,
      initialIndex: _index,
      vsync: this,
    )..addListener(_onTabChanged);
  }

  void _onTabChanged() {
    if (_tab.index == _index) return;
    setState(() => _index = _tab.index);
  }

  @override
  void dispose() {
    _tab.removeListener(_onTabChanged);
    _tab.dispose();
    super.dispose();
  }

  /// 登录成功统一出口：toast + 返回 `true`。
  void _finish(String msg) {
    if (!mounted || _finishing) return;
    _finishing = true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
    final NavigatorState nav = Navigator.of(context);
    if (nav.canPop()) nav.pop(true);
  }

  /// Cookie 登录成功后先换 SSO 凭据，再走统一出口。
  Future<void> _onCookieSuccess(int count) async {
    if (_finishing) return;
    final SsoBootstrapResult sso = await refreshSsoCredential();
    if (!mounted) return;
    _finish('已写入 $count 个字段 · ${Account.instance.describe()}；${sso.message}');
  }

  @override
  Widget build(BuildContext context) {
    final bool wide = context.isWide;
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: '关闭',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        titleSpacing: 0,
        title: wide
            ? Row(
                children: <Widget>[
                  const Text('登录'),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: _buildTabBar(cs, wide: true),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
              )
            : const Text('登录'),
        bottom: wide
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(48),
                child: _buildTabBar(cs, wide: false),
              ),
      ),
      body: NotificationListener<ScrollStartNotification>(
        onNotification: (ScrollStartNotification n) {
          // 横向滑动切换 tab 时收起键盘（纵向滚动由输入框自己处理）。
          if (n.metrics.axis == Axis.horizontal && n.dragDetails != null) {
            FocusScope.of(context).unfocus();
          }
          return false;
        },
        child: TabBarView(
          controller: _tab,
          children: <Widget>[
            QrLoginPanel(
              active: _index == LoginMethod.qr.index,
              onSuccess: _finish,
            ),
            PasswordLoginPanel(onSuccess: _finish),
            WebLoginTab(initialPc: widget.webPc, onSuccess: _finish),
            CookieLoginPanel(onSuccess: _onCookieSuccess),
          ],
        ),
      ),
    );
  }

  Widget _buildTabBar(ColorScheme cs, {required bool wide}) {
    return TabBar(
      controller: _tab,
      isScrollable: wide,
      dividerHeight: 0,
      labelColor: cs.primary,
      unselectedLabelColor: cs.onSurfaceVariant,
      labelStyle: TextStyle(
        fontSize: wide ? 12 : 11,
        fontWeight: FontWeight.w600,
      ),
      unselectedLabelStyle: TextStyle(fontSize: wide ? 12 : 11),
      labelPadding: wide
          ? const EdgeInsets.symmetric(horizontal: 12)
          : const EdgeInsets.symmetric(horizontal: 2),
      tabs: <Widget>[
        for (final LoginMethodSpec s in kLoginMethods)
          Tab(
            height: wide ? 44 : 48,
            iconMargin: EdgeInsets.zero,
            icon: Icon(s.icon, size: wide ? 16 : 20),
            text: s.label,
          ),
      ],
    );
  }
}
