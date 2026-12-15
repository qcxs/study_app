import 'dart:io';

import 'package:flutter/services.dart';

import 'package:study_app/bridge/bridge_dispatcher.dart';
import 'package:study_app/bridge/handlers/bridge_support.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/auth/sso_bootstrap.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/sign/sign_face.dart';
import 'package:study_app/core/sign/sign_photo.dart';
import 'package:study_app/diag/bridge_log.dart';

/// 一条 `CLIENT_*` 通知的处理函数。
///
/// 返回值语义（对标官方 `ProtocolTable` + `Lf2.execute`）：
///   * 返回 null        → 本协议只做本地动作（打开页面、记日志…），**不回包**；
///   * 返回 [BridgeReply] → 回包，宿主会把 `data` 合并回入参 payload 再
///     `jsBridge.trigger(name, …)`（官方执行器就是在原 payload 上补字段）；
///   * 返回 [BridgeReply.silent] → 明确不回包（回包由 JS 侧自己完成时用）。
typedef ClientNotificationHandler = Future<BridgeReply?> Function(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
);

/// 协议名 → 处理函数。
///
/// 对应官方 7.0.6 `com/chaoxing/mobile/webapp/table/ProtocolTable_Impl`
/// （`HashMap<String, Class>`，349 条，一协议一执行器）。这里只登记我们真的实现的；
/// **没登记的名字回 `{protocolUnavailable:1}`**（官方语义），页面走它自己的降级分支，
/// 而不是拿到一个它不认识的 `{accepted:true}`。未登记就是"待补清单"。
final Map<String, ClientNotificationHandler> clientNotificationHandlers =
    <String, ClientNotificationHandler>{
  'CLIENT_OPEN_URL': _openUrl,
  'CLIENT_EXIT_LEVEL': _exitLevel,
  'CLIENT_WEB_EXTRAINFO': _webExtraInfo,
  'CLIENT_DISPLAY_MESSAGE': _displayMessage,
  'CLIENT_USER_LOCATION': _userLocation,
  'CLIENT_FACE_RECOGNITION_BLINK': _faceRecognitionBlink,
  'CLIENT_USER_INFO': _userInfo,
  'CLIENT_GET_USER_INFO': _userInfo,
  'CLIENT_GET_USERINFO': _userInfoQuery,
  'CLIENT_LOGIN_STATUS': _loginStatus,
  'CLIENT_GET_LAST_USER_LOGINRES': _lastUserLoginRes,
  'CLIENT_SET_CLIPBOARD': _clipboard,
  'CLIENT_COPY_TEXT': _clipboard,
  'CLIENT_QRCODE_SCAN': _scanRequest,
  'CLIENT_SCAN': _scanRequest,
  'CLIENT_BARCODE_SCANNER': _barcodeScanner,
  'CLIENT_DOWNLOAD': _downloadOrOpenApp,
  'CLIENT_OPEN_APP': _downloadOrOpenApp,
  'CLIENT_THIRD_LOGIN': _thirdLogin,
  'CLIENT_LIMIT_KEYBOARD': _limitKeyboard,
  'CLIENT_SCREEN_MONITOR_STATUS': _screenMonitorStatus,
  'CLIENT_DEVICE_FLAG': _deviceFlag,
  'CLIENT_OPEN_CHAPTER_VIDEO': _openChapterVideo,
  'CLIENT_SEGMENT_CONTROL': _segmentControl,
  'CLIENT_LOGIN': _login,
  // 以下两条的**回包在 JS 侧完成**（签名计算、异步选图上传都在那边，Dart 拿不到中间态），
  // 这里登记成 silent，避免宿主再回一次导致页面收到两遍结果。
  'CLIENT_FORM_SIGN': _handledInJs,
  'CLIENT_CHOOSE_IMAGE': _handledInJs,

  // —— 退出 / 导航 / 账号：复用宿主已有动作 ——
  // 注意 `CLIENT_SWIPE_EXIT` 名字像"退出"，其实是**设置项**（禁/允侧滑返回），
  // 千万别挂到 `_exitLevel`：答题页一加载就发它，挂错会把刚打开的答题页关掉。
  'CLIENT_SWIPE_EXIT': _swipeExit,
  'CLIENT_EXIT_WEBAPP': _exitLevel,
  'CLIENT_EXIT_ALL': _goHome,
  'CLIENT_BACK_HOME': _goHome,
  'CLIENT_GOTO_HOME_TAB': _goHome,
  'CLIENT_LOGOUT': _logout,
  'CLIENT_OPEN_LOG_LIST': _openLogList,
  'LOCATION_INFO': _userLocation,

  // —— 能力探测 / 状态类：桌面壳按「没有该能力」或「已满足」如实应答 ——
  'CLIENT_STATUS_BAR_HEIGHT': _statusBarHeight,
  'CLIENT_DEVICE_ID': _deviceId,
  'DEVICE_ONLY_ID_ENC': _deviceId,
  'CLIENT_FORCE_ORIENTATION': _okResult,
  'CLIENT_SHOW_KEYBOARD': _okResult,
  'CLIENT_SHOW_CUSTOM_KEYBOARD': _okResult,
  'CLIENT_ANDROID_INPUT_MODE': _okResult,
  'CLIENT_VOLUME_CONTROL': _okResult,
  'CLIENT_REFRESH_STATUS': _okResult,
  'CLIENT_REFRESH_CERTIFY_STATUS': _okResult,
  'CLIENT_SETTING_CONFIG': _okResult,
  'CLIENT_SAFE_FLAGS': _okResult,
  'CLIENT_ABANDON_FLAG': _okResult,
  'CLIENT_CLOSE_KETANGFEEDBACK': _okResult,
  'SET_FAST_PUNCH_ENABLED': _okResult,
  'CLIENT_ANDROID_BACK_INTERCEPT': _okResult,
  'CLIENT_ACCESSIBILITY_STATUS': _statusZero,
  'CLIENT_SHAKE_STATUS': _statusZero,
  'CLIENT_HYPHENATE_STATUS': _statusZero,
  'FAST_PUNCH_STATUS': _statusZero,
  'CLIENT_NETWORK_STATUS': _networkStatus,
  'CLIENT_APP_CONFIG': _appConfig,
  'CLIENT_WEB_PPTLIFECYCLE_STATUS': _webPptLifecycleStatus,
  'CLIENT_EVERISK_INFO_CHECK': _everiskInfoCheck,
};

/// 处理一条官方 `CLIENT_*` 通知（两条桥入口共用）。
Future<BridgeReply> handleClientNotification(
  String name,
  Object? userInfo,
  BridgeContext ctx,
) async {
  final String label = 'notification $name';
  ctx.log.add(
    LogKind.request,
    label,
    userInfo is String ? userInfo : '$userInfo',
  );

  final Map<String, Object?> payload = decodeUserInfo(userInfo);
  // 页面级旁路：章节页用它接 CLIENT_OPEN_CHAPTER_VIDEO（视频 / PPT 等）。
  ctx.onNotification?.call(name, payload);

  final ClientNotificationHandler? handler = clientNotificationHandlers[name];
  if (handler == null) {
    // 官方：找不到执行器 → `{"protocolUnavailable":1}`，页面据此降级。
    ctx.log.add(LogKind.warn, 'notification:unimplemented', name);
    return const BridgeReply.ok(<String, Object?>{'protocolUnavailable': 1});
  }

  final BridgeReply? reply = await handler(name, payload, ctx);
  if (reply == null) {
    // 只做本地动作的协议：官方不回包，我们也不回（多余的 trigger 会让页面误判）。
    return const BridgeReply.silent();
  }
  if (reply.silent || !reply.ok) return reply;
  final Object? data = reply.data;
  if (data is! Map) return reply;
  // 官方执行器是「在入参 payload 上补业务字段再 trigger」；这里照做，
  // 页面既能拿到自己要的字段，也不会因为缺字段判成"未登录/未切换"。
  return BridgeReply.ok(<String, Object?>{
    ...payload,
    ...Map<String, Object?>.from(data),
  });
}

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

Future<BridgeReply?> _faceRecognitionBlink(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 人脸签到：页面请求 funTag=3（定位后采集人脸）。用「选择照片」代替相机，
  // 上传后按协议公式签 faceResult，页面会自己调 check-face-result 换 enc。
  final int funTag = int.tryParse('${payload['funTag'] ?? ''}') ?? 0;
  if (funTag != 3) {
    return const BridgeReply.ok(<String, Object?>{'result': 0});
  }
  final String? picked = await ctx.pickFacePhoto?.call();
  if (picked == null || picked.trim().isEmpty) {
    ctx.toast('已取消人脸照片');
    return const BridgeReply.ok(<String, Object?>{'result': 0});
  }
  final File file = File(picked);
  if (!file.existsSync()) {
    return BridgeReply.fail('找不到人脸照片：$picked');
  }
  final String cid = ctx.config.cxcid;
  final String sc = ctx.config.cxSecret;
  if (cid.isEmpty || sc.isEmpty) {
    return const BridgeReply.fail('缺少签名凭据，请先在 设置 → 账号 刷新');
  }
  final bytes = await file.readAsBytes();
  if (bytes.length > 8 * 1024 * 1024) {
    return const BridgeReply.fail('人脸照片超过 8MB');
  }
  ctx.toast('正在上传人脸照片…');
  final Map<String, dynamic> json = await SignPhoto.upload(
    bytes: bytes,
    filename: picked.split(Platform.pathSeparator).last,
    uid: Account.instance.uid,
    cookie: Account.instance.cookie,
    userAgent: ctx.config.userAgent,
    fromMobilelearn: false,
  );
  final Object? objectId = json['objectId'];
  if (objectId is! String || objectId.isEmpty) {
    return BridgeReply.fail('人脸照片上传失败：${json['msg'] ?? json}');
  }
  final Map<String, Object?> face = SignFace.buildFaceResult(
    currentFaceId: objectId,
    cid: cid,
    sc: sc,
  );
  ctx.log.add(LogKind.info, 'sign.face', 'currentFaceId=$objectId');
  ctx.toast('人脸照片已上传');
  return BridgeReply.ok(face);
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

Future<BridgeReply?> _limitKeyboard(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 考试页：页面 bind 后立刻 post，等 native 回 {result:1} 才认为「已在用学习通输入法」，
  // 否则弹「考试需选择使用学习通输入法」。桌面壳没有该输入法，按「已满足」应答。
  ctx.log.add(LogKind.info, 'notification:limitKeyboard', '已满足（回 result=1）');
  return const BridgeReply.ok(<String, Object?>{'result': 1});
}

Future<BridgeReply?> _screenMonitorStatus(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 考试页等 `{result:1,status:1}` 免得卡「请开启屏幕录制」；桌面壳没有屏录，
  // 按「已开启」应答（与官方回执同形）。
  ctx.log.add(LogKind.info, 'notification:screenMonitor', '已满足（回 result=1,status=1）');
  return const BridgeReply.ok(<String, Object?>{'result': 1, 'status': 1});
}

Future<BridgeReply?> _deviceFlag(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 官方 Lzu4：把设备唯一号 AES 后 base64 塞进 `flagInfo` 回推。
  // 我们按账号维度持久化的签到设备码（HostConfig.signDeviceCode）同形回。
  ctx.log.add(LogKind.info, 'notification:deviceFlag', 'flagInfo');
  return BridgeReply.ok(<String, Object?>{'flagInfo': ctx.config.signDeviceCode});
}

Future<BridgeReply?> _openChapterVideo(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 由页面级 onNotification 接管（VideoPage）；这里只记一条，便于确认桥通了。
  ctx.log.add(
    LogKind.info,
    'notification:chapterVideo',
    '${payload['objectId'] ?? payload['objectid'] ?? ''}',
  );
  return null;
}

Future<BridgeReply?> _segmentControl(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 页面要求顶栏画「作业 / 考试」这类分段切换（APK 里是 `WebTitleTabView`）。
  // 选中后要在页面里执行对应 option，所以只把数据交给宿主，由宿主渲染 + 回调。
  final Object? rawSegments = payload['segments'];
  final List<({String title, String option})> segments =
      <({String title, String option})>[
    if (rawSegments is List)
      for (final Object? raw in rawSegments)
        if (raw is Map && '${raw['title'] ?? ''}'.trim().isNotEmpty)
          (
            title: '${raw['title'] ?? ''}'.trim(),
            option: '${raw['option'] ?? ''}'.trim(),
          ),
  ];
  if (segments.isEmpty) return null;
  final Object? rawIndex = payload['defaultIndex'];
  final int index = rawIndex is int ? rawIndex : 0;
  ctx.log.add(
    LogKind.info,
    'notification:segment',
    '${segments.map((({String title, String option}) s) => s.title).join(' / ')}'
        '（默认 ${index.clamp(0, segments.length - 1)}）',
  );
  ctx.onSegmentControl?.call(segments, index);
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

// ---------------------------------------------------------------------------
// 能力探测 / 状态
// ---------------------------------------------------------------------------
Future<BridgeReply?> _statusBarHeight(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 桌面窗口没有状态栏；页面拿它做顶部留白，回 0 才不会多出一块。
  ctx.log.add(LogKind.info, 'notification:statusBarHeight', '0');
  return const BridgeReply.ok(<String, Object?>{'height': 0});
}

Future<BridgeReply?> _deviceId(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 与 UA 的 schild / SSO 的 device_id 同源（一个安装实例一个 id）。
  ctx.log.add(LogKind.info, 'notification:deviceId', 'uniqueId');
  return BridgeReply.ok(<String, Object?>{
    'deviceId': AppSettings.instance.uniqueId,
    'result': 1,
  });
}

Future<BridgeReply?> _okResult(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  ctx.log.add(LogKind.info, 'notification:$name', '桌面宿主按「已满足」应答');
  return const BridgeReply.ok(<String, Object?>{'result': 1});
}

Future<BridgeReply?> _statusZero(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 无障碍 / 摇一摇 / 断字 / 极速打卡：桌面壳没有这些能力，如实回 0。
  ctx.log.add(LogKind.info, 'notification:$name', '桌面宿主无此能力（回 0）');
  return const BridgeReply.ok(<String, Object?>{'status': 0, 'result': 0});
}

Future<BridgeReply?> _networkStatus(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  bool connected = false;
  try {
    final List<NetworkInterface> list = await NetworkInterface.list(
      includeLoopback: false,
      type: InternetAddressType.IPv4,
    );
    connected = list.isNotEmpty;
  } catch (_) {
    // 拿不到网卡（沙箱/权限）就按「未知但不阻塞」处理
  }
  ctx.log.add(LogKind.info, 'notification:networkStatus', connected ? 'connected' : 'offline');
  return BridgeReply.ok(<String, Object?>{
    'connected': connected,
    'type': connected ? 'wifi' : 'none',
    'result': connected ? 1 : 0,
  });
}

Future<BridgeReply?> _appConfig(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 灰度开关：回空配置 → 页面取自己的默认值（比乱填字段安全）。
  ctx.log.add(LogKind.info, 'notification:appConfig', '回默认（空）配置');
  return const BridgeReply.ok(<String, Object?>{});
}

Future<BridgeReply?> _webPptLifecycleStatus(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  ctx.log.add(LogKind.info, 'notification:pptLifecycle', 'status=1');
  return const BridgeReply.ok(<String, Object?>{'status': 1});
}

Future<BridgeReply?> _everiskInfoCheck(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 风控自检：回宿主当前的设备指纹（与 env.device 同一份伪造值）。
  ctx.log.add(LogKind.info, 'notification:everisk', '回设备指纹');
  return BridgeReply.ok(ctx.config.devicePayload());
}
