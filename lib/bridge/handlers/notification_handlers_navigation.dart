part of 'notification_handlers.dart';

// 导航 / 账号 / 页面通用动作。

// ---------------------------------------------------------------------------
// 单协议实现
// ---------------------------------------------------------------------------
Future<BridgeReply?> _openUrl(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  final Object? url = payload['webUrl'] ?? payload['url'];
  // 课程首页（widget-course）这类 H5 给的是协议相对地址
  // （`//mooc1.chaoxing.com/work/task-list?…`，见 `openTeaWork()`），
  // 必须先补协议，否则会被当成无效链接静默丢弃 —— 表现就是「点了没反应」。
  final String target = absoluteUrl(url);
  if (isWebUrl(target)) {
    // 官方语义是「native 再开一个 WebView 容器」（带 title/toolbar 参数），
    // 所以优先压新页面；没有新页面能力（测试桩）时退回原地跳转。
    final void Function(String, String)? open = ctx.openPage;
    if (open != null) {
      final Object? title = payload['title'];
      open(target, title is String ? title : '');
    } else {
      ctx.openUrl(target);
    }
    ctx.log.add(LogKind.info, 'notification:openUrl', target);
  } else {
    ctx.log.add(LogKind.warn, 'notification:openUrl', '忽略无效链接 ${url ?? ''}');
  }
  return null;
}

Future<BridgeReply?> _exitLevel(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 页面要求退出一层容器（native 侧 pop 一个 WebView）。
  // 把页面给的 message 一并交给宿主：考试页锁考/停考时就是这条，宿主会先弹确认再关。
  final String message = '${payload['message'] ?? ''}';
  ctx.log.add(LogKind.warn, 'notification:exitLevel', '${payload['level'] ?? 1} $message');
  ctx.exitHost(message);
  return null;
}

Future<BridgeReply?> _webExtraInfo(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  ctx.log.add(LogKind.info, 'notification:extraInfo', '${payload['typeflag'] ?? ''}');
  return null;
}

Future<BridgeReply?> _displayMessage(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 页面用它弹原生 toast（签到成功 / 失败原因 / 验证码提示都走这条）。
  final String message = '${payload['message'] ?? ''}'.trim();
  if (message.isNotEmpty) {
    ctx.toast(message);
    ctx.log.add(LogKind.info, 'notification:displayMessage', message);
  }
  return null;
}

Future<BridgeReply?> _userLocation(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 位置签到：页面等宿主回 {result:1, longitude, latitude, address}。
  final Map<String, Object?>? loc = await ctx.pickSignLocation?.call();
  if (loc == null) {
    ctx.toast('已取消位置选择');
    return const BridgeReply.ok(<String, Object?>{'result': 0});
  }
  ctx.log.add(
    LogKind.info,
    'notification:userLocation',
    '${loc['latitude']},${loc['longitude']} ${loc['address'] ?? ''}',
  );
  return BridgeReply.ok(loc);
}


Future<BridgeReply?> _userInfo(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 单向通知：页面靠 trigger 回调取数据；这里记一条便于与 user.info 对照
  ctx.log.add(LogKind.info, 'notification:userInfo', '${userPayload()}');
  return null;
}

Future<BridgeReply?> _userInfoQuery(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 官方 Lrsi：签到页 `getCurrentApplyUserInfo` 读 object.name / object.fid
  // 填「姓名 / 单位 id」（不填会变成空串 / 0）。
  ctx.log.add(LogKind.info, 'notification:getUserInfo', 'name/fid');
  return BridgeReply.ok(<String, Object?>{
    'name': ctx.config.signUserName,
    'fid': ctx.config.signFid,
  });
}

Future<BridgeReply?> _loginStatus(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 登录确认页（passport2/toauthlogin）点「登录」：页面先 `bind` 再
  // `postNotification('CLIENT_LOGIN_STATUS')` 问 native 登录态，**只有回 `{status:1}`
  // 才会 POST /authlogin**；否则走 `CLIENT_LOGIN` 回退登录页（桌面壳没这一步 → 点了没反应）。
  // 页面自带的 CXJSBridge.js 会顶掉壳注入的桥，cx_bridge.js 里「bind 时主动推 status」
  // 那条路在这类页面上走不到，所以应答只能在这里给。
  final int loginStatus = ctx.config.assumeLoggedIn ? 1 : 0;
  ctx.log.add(LogKind.info, 'notification:loginStatus', 'status=$loginStatus');
  return BridgeReply.ok(<String, Object?>{'status': loginStatus});
}

Future<BridgeReply?> _lastUserLoginRes(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // PC 登录页（`pcxxtpage=2`）用它显示「本机上次账号」。
  // 我们打开的是**无状态**登录页（clearCookiesOnStart），没有可回的本机账号；
  // 回 `{ok:true}` 会被页面当成"空账号" → 它 `reScan()` 切回账号表单，
  // 于是桌面 UA 下就看不到默认的二维码。这里静默不回，保持官方客户端的扫码形态。
  ctx.log.add(LogKind.info, 'notification:lastUserLoginRes', '未实现，保持扫码形态');
  return const BridgeReply.silent();
}

Future<BridgeReply?> _clipboard(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  final Object? text = payload['text'] ?? payload['content'] ?? payload['value'];
  if (text != null) {
    await Clipboard.setData(ClipboardData(text: '$text'));
    ctx.log.add(LogKind.info, 'notification:clipboard', '${'$text'.length} 字符');
  }
  return null;
}

Future<BridgeReply?> _scanRequest(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 页面自己发起的通用扫码：宿主不弹窗，只记一条便于排查
  ctx.log.add(
    LogKind.warn,
    'notification:scan',
    '通用扫码事件未接相机；请用签到页的 CLIENT_BARCODE_SCANNER 或手动粘贴内容',
  );
  return null;
}

Future<BridgeReply?> _barcodeScanner(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 二维码签到：页面 `qiandao()` 调起宿主「扫一扫」，等 `{message, cancelFlag}`
  // 回包后自己走 `sacn_callback`（校验 aid == #activeId 才提交 stuSignajax）。
  // 手机端实时扫码；Windows 端抓拍一张离线解码；两条路都保留「粘贴二维码内容」。
  final String? scanText = await ctx.readScanCode?.call();
  if (scanText == null || scanText.trim().isEmpty) {
    ctx.log.add(LogKind.info, 'notification:scan', '用户取消扫码');
    return const BridgeReply.ok(<String, Object?>{'cancelFlag': 1});
  }
  ctx.log.add(
    LogKind.info,
    'notification:scan',
    '扫码内容 ${scanText.length} 字符',
  );
  return BridgeReply.ok(<String, Object?>{'message': scanText, 'cancelFlag': 0});
}

Future<BridgeReply?> _downloadOrOpenApp(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  ctx.log.add(
    LogKind.warn,
    'notification:$name',
    '桌面宿主不处理：${payload['url'] ?? payload['pkg'] ?? ''}',
  );
  return null;
}

Future<BridgeReply?> _thirdLogin(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 安全验证页（tocheckmessage）验证通过后的原生回调。
  // 此时 cookie 已经在 WebView 里，但页面不会自己跳转；必须由宿主读回并收尾。
  final String loginUrl = '${payload['loginUrl'] ?? ''}';
  ctx.log.add(
    LogKind.info,
    'notification:thirdLogin',
    loginUrl.isEmpty ? '无 loginUrl' : 'loginUrl ${loginUrl.length} 字符',
  );
  final String cookie = await Account.instance.captureFromWebView();
  if (cookie.isEmpty) {
    ctx.log.add(LogKind.warn, 'notification:thirdLogin', '没读到 cookie');
    return null;
  }
  final SsoBootstrapResult sso = await refreshSsoCredential();
  ctx.log.add(
    LogKind.info,
    'notification:thirdLogin',
    '已保存登录态；${sso.message}',
  );
  await ctx.onLoginComplete?.call();
  return null;
}


Future<BridgeReply?> _login(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 官方 y0a：`{loginId}` → 打开登录页。桌面壳的登录走 App 自己的账号入口，
  // 这里只记录，避免页面卡在"等 native 跳登录"。
  ctx.log.add(LogKind.warn, 'notification:login', '${payload['loginId'] ?? 0}');
  return null;
}

Future<BridgeReply?> _handledInJs(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  ctx.log.add(LogKind.info, 'notification:jsSide', '$name 由注入脚本回包');
  return const BridgeReply.silent();
}

// ---------------------------------------------------------------------------
// 退出 / 导航 / 账号
// ---------------------------------------------------------------------------
Future<BridgeReply?> _swipeExit(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 官方 Lp07：只读 `forbiddenFlag` 去开关「侧滑返回」（`WebAppViewerFragment.b9(Z)`），
  // 不关闭任何容器。答题页加载时立刻发 `{forbiddenFlag:1}`，
  // 以前误挂成退出处理 → 一进答题页就把自己关掉。
  final int forbidden = int.tryParse('${payload['forbiddenFlag'] ?? ''}') ?? 0;
  ctx.log.add(
    LogKind.info,
    'notification:swipeExit',
    'forbiddenFlag=$forbidden（仅设置，不关页）',
  );
  return BridgeReply.ok(<String, Object?>{'result': 1, 'forbiddenFlag': forbidden});
}

Future<BridgeReply?> _goHome(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 官方语义：父容器是 HubFragment → `onBackPressed()` 退一层；没有 goHome 能力时退化成退出本页。
  ctx.log.add(LogKind.info, 'notification:backHome', name);
  final void Function()? go = ctx.goHome;
  if (go == null) {
    ctx.exitHost('');
    return null;
  }
  go();
  return null;
}

Future<BridgeReply?> _logout(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 官方的退出登录；会清本地登录态，属于破坏性动作 → 先让用户确认。
  ctx.log.add(LogKind.warn, 'notification:logout', '页面请求退出登录');
  final Future<bool> Function(String, String)? confirm = ctx.confirmAction;
  if (confirm != null) {
    final bool ok = await confirm('退出登录？', '页面请求退出当前账号（本地登录态会被清空）。');
    if (!ok) {
      ctx.log.add(LogKind.info, 'notification:logout', '用户取消');
      return null;
    }
  }
  await Account.instance.clear();
  ctx.toast('已退出登录');
  final void Function()? go = ctx.goHome;
  if (go != null) {
    go();
  } else {
    ctx.exitHost('');
  }
  return null;
}

Future<BridgeReply?> _openLogList(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  ctx.log.add(LogKind.info, 'notification:openLogList', '打开控制台日志');
  ctx.openLog?.call();
  return null;
}
