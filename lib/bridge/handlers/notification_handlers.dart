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

part 'notification_handlers_navigation.dart';
part 'notification_handlers_media.dart';
part 'notification_handlers_probe.dart';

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
