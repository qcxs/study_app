import 'package:study_app/bridge/bridge_dispatcher.dart';
import 'package:study_app/bridge/handlers/bridge_support.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/auth/sso_bootstrap.dart';
import 'package:study_app/core/model/user_profile.dart';
import 'package:study_app/diag/bridge_log.dart';

void registerUserHandlers(BridgeDispatcher d) {
  // ---------- 账号（有登录态就如实回答，H5 靠它决定显示什么） ----------
  d.register('user.info',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    return BridgeReply.ok(userPayload());
  });

  // ---------- 页面把「我是谁」推给宿主（头像/昵称落盘） ----------
  //
  // 注入脚本 `cx_bridge.js` 在页面里抓 DOM（学习通没有可用的"取资料"接口，
  // 见 core/user_profile.dart 头注释），抓到家就调这个 op。
  // 页面用法：__CX_SHELL__.invoke('host.user.update', {name, avatar, school, uid}, cb)
  d.register('host.user.update',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    final Map<Object?, Object?> data = <Object?, Object?>{
      ...args,
      if (!args.containsKey('uid')) 'uid': Account.instance.uid,
    };
    final UserProfile p = await UserProfileStore.instance.apply(data);
    if (p.visible) {
      ctx.log.add(LogKind.info, 'user.update', '${p.name} ${p.school}'.trim());
    }
    return BridgeReply.ok(<String, Object?>{
      'uid': p.uid,
      'name': p.name,
      'avatar': p.avatarUrl,
      'school': p.school,
    });
  });

  d.register('host.user.get',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    final UserProfile p = UserProfileStore.instance.profile;
    return BridgeReply.ok(<String, Object?>{
      'uid': p.uid.isEmpty ? Account.instance.uid : p.uid,
      'name': p.name,
      'avatar': UserProfileStore.instance.avatarUrl,
      'school': p.school,
    });
  });

  // ---------- cookie 自查 ----------
  // 只回条数，不回内容（内容等于登录凭据，不该经桥漏给页面）。
  // 用途：页面/探针能自己回答「宿主这边的 cookie 通道通不通」。
  d.register('host.cookie.count',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    final Object? url = args['url'];
    final Future<String> Function(String url)? reader = Account.cookieReader;
    if (reader == null) return const BridgeReply.ok(0);
    final String cookie = await reader(url is String && url.isNotEmpty
        ? url
        : ctx.config.url);
    final int n = cookie.isEmpty
        ? 0
        : cookie.split(';').where((String s) => s.contains('=')).length;
    return BridgeReply.ok(n);
  });

  // ---------- cookie 注入（把已有的会话搬进来，免登录） ----------
  //
  // 场景：用户在浏览器 DevTools 里复制 Cookie 头、或 agent 从别处拿到登录态，
  // 直接丢进 App 即可。**替换**当前会话（不是合并），按 uid 去重保存。
  // 页面用法：__CX_SHELL__.invoke('host.cookie.set', {cookie:'k=v; k2=v2'}, cb)
  d.register('host.cookie.set',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    final Object? raw = args['cookie'] ?? args['text'] ?? args['value'];
    if (raw is! String || raw.trim().isEmpty) {
      return BridgeReply.ok(<String, Object?>{'fields': 0, 'uid': '', 'loggedIn': false});
    }
    final CookieLoginResult r = await Account.instance.loginWithCookie(raw);
    if (!r.ok) {
      return BridgeReply.ok(<String, Object?>{
        'fields': 0,
        'uid': '',
        'loggedIn': false,
        'error': r.message,
      });
    }
    await UserProfileStore.instance.syncUid();
    final SsoBootstrapResult sso = await refreshSsoCredential();
    final int fields = Account.parseCookieHeader(raw).length;
    ctx.log.add(LogKind.info, 'cookie.set',
        '$fields 个字段 → ${Account.instance.describe()}');
    return BridgeReply.ok(<String, Object?>{
      'fields': fields,
      'uid': Account.instance.uid,
      'loggedIn': Account.instance.loggedIn,
      'added': r.added,
      'message': r.message,
      'sso': sso.ok,
      'ssoMessage': sso.message,
    });
  });

  d.register('host.cookie.clear',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    await Account.instance.clear();
    ctx.log.add(LogKind.warn, 'cookie.clear', '已清空全部账号');
    return const BridgeReply.ok(<String, Object?>{'cleared': true});
  });

  // ---------- 多账号 ----------
  // 给页面/agent 一个只读清单和切换入口；删除/退出仍只走 App UI。
  d.register('host.account.list',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    return BridgeReply.ok(Account.instance.accounts
        .map((e) => <String, Object?>{
              'uid': e.uid,
              'name': e.displayName,
              'active': e.uid == Account.instance.activeUid,
              'hasSso': e.hasSso,
            })
        .toList());
  });

  d.register('host.account.switch',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    final String uid = '${args['uid'] ?? ''}'.trim();
    if (uid.isEmpty) {
      return BridgeReply.ok(<String, Object?>{'ok': false, 'error': '缺 uid'});
    }
    final bool ok = await Account.instance.switchTo(uid);
    if (ok) await UserProfileStore.instance.syncUid();
    ctx.log.add(LogKind.info, 'account.switch', '$uid → $ok');
    return BridgeReply.ok(<String, Object?>{
      'ok': ok,
      'uid': Account.instance.uid,
      'account': Account.instance.describe(),
    });
  });

}
