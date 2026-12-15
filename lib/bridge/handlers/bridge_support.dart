import 'dart:convert';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/model/user_profile.dart';

/// 宿主会主动应答的 `CLIENT_*` 通知名（设置页展示 + 单测校验）。
///
/// **必须与 `notification_handlers.dart` 的 `clientNotificationHandlers` 一致**
/// （`test/bridge/bridge_handlers_test.dart` 会比对这个集合，漂了就会红）。
/// 官方同一份清单是 `ProtocolTable_Impl` 的 349 条；这里是"我们已实现"的子集。
const List<String> kHandledNotifications = <String>[
  'CLIENT_LOGIN',
  'CLIENT_LOGIN_STATUS',
  'CLIENT_THIRD_LOGIN',
  'CLIENT_FORM_SIGN',
  'CLIENT_OPEN_URL',
  'CLIENT_EXIT_LEVEL',
  'CLIENT_WEB_EXTRAINFO',
  'CLIENT_USER_INFO',
  'CLIENT_GET_USER_INFO',
  'CLIENT_GET_USERINFO',
  'CLIENT_GET_LAST_USER_LOGINRES',
  'CLIENT_SET_CLIPBOARD',
  'CLIENT_COPY_TEXT',
  'CLIENT_QRCODE_SCAN',
  'CLIENT_SCAN',
  'CLIENT_BARCODE_SCANNER',
  'CLIENT_DOWNLOAD',
  'CLIENT_OPEN_APP',
  'CLIENT_SEGMENT_CONTROL',
  'CLIENT_DISPLAY_MESSAGE',
  'CLIENT_USER_LOCATION',
  'CLIENT_FACE_RECOGNITION_BLINK',
  'CLIENT_LIMIT_KEYBOARD',
  'CLIENT_SCREEN_MONITOR_STATUS',
  'CLIENT_DEVICE_FLAG',
  'CLIENT_OPEN_CHAPTER_VIDEO',
  'CLIENT_CHOOSE_IMAGE',
  // 退出 / 导航 / 账号
  'CLIENT_EXIT_WEBAPP',
  'CLIENT_EXIT_ALL',
  'CLIENT_SWIPE_EXIT',
  'CLIENT_BACK_HOME',
  'CLIENT_GOTO_HOME_TAB',
  'CLIENT_LOGOUT',
  'CLIENT_OPEN_LOG_LIST',
  'LOCATION_INFO',
  // 能力探测 / 状态（桌面壳如实应答）
  'CLIENT_STATUS_BAR_HEIGHT',
  'CLIENT_DEVICE_ID',
  'DEVICE_ONLY_ID_ENC',
  'CLIENT_FORCE_ORIENTATION',
  'CLIENT_SHOW_KEYBOARD',
  'CLIENT_SHOW_CUSTOM_KEYBOARD',
  'CLIENT_ANDROID_INPUT_MODE',
  'CLIENT_VOLUME_CONTROL',
  'CLIENT_REFRESH_STATUS',
  'CLIENT_REFRESH_CERTIFY_STATUS',
  'CLIENT_SETTING_CONFIG',
  'CLIENT_SAFE_FLAGS',
  'CLIENT_ABANDON_FLAG',
  'CLIENT_CLOSE_KETANGFEEDBACK',
  'SET_FAST_PUNCH_ENABLED',
  'CLIENT_ANDROID_BACK_INTERCEPT',
  'CLIENT_ACCESSIBILITY_STATUS',
  'CLIENT_SHAKE_STATUS',
  'CLIENT_HYPHENATE_STATUS',
  'FAST_PUNCH_STATUS',
  'CLIENT_NETWORK_STATUS',
  'CLIENT_APP_CONFIG',
  'CLIENT_WEB_PPTLIFECYCLE_STATUS',
  'CLIENT_EVERISK_INFO_CHECK',
];

/// 已确认/常用的桥方法静态应答。
/// key = `bridge.<桥对象名>.<方法名>`，与 cx_bridge.js 的上报格式一致。
const Map<String, Object?> staticBridgeReplies = <String, Object?>{
  // 官方 androidjsbridge：全部为 void，不需要返回值
  'bridge.androidjsbridge.getFirstImage': null,
  'bridge.androidjsbridge.getTitle': null,

  // javaJs 少数有返回值的方法（反编译确认返回类型）
  'bridge.javaJs.onPasteEvent': '',
  'bridge.javaJs.getScrollTop': 0,

  // 其它渲染桥（存在即可，应答 null）
  'bridge.CXJSBridge.invoke': null,
  'bridge.CXJSBridge.ready': null,
  'bridge.JsBridge.callback': null,
  'bridge.nativebridge.receiveEvent': null,
  'bridge.nbsJsBridge.invoke': null,
};

/// 页面给的链接可能是**协议相对**形式（`//mooc1.chaoxing.com/...`）。
///
/// 学习通 H5 普遍这么写（`widget-course` 课程首页的 `openTeaWork()` 就是），
/// 直接 `startsWith('http')` 判会把它当无效链接丢掉，表现成「点击没反应」。
String absoluteUrl(Object? raw) {
  final String v = raw is String ? raw.trim() : '';
  if (v.startsWith('//')) return 'https:$v';
  return v;
}

/// 是否是可交给宿主打开的网页地址（`//` 已由 [absoluteUrl] 补全）。
bool isWebUrl(String url) =>
    url.startsWith('http://') || url.startsWith('https://');

/// 从登录态 cookie 里拼出页面要的 `user.info`。
///
/// 为什么必须如实回答：考试页拿 `uid` 请求题目、拿 `name` 显示考生信息。
/// 固定返回「未登录」会让有登录态的页面走错分支。
Map<String, Object?> userPayload() {
  final String cookie = Account.instance.cookie;
  if (cookie.isEmpty) {
    return <String, Object?>{
      'uid': '',
      'name': '',
      'token': '',
      'schoolId': '',
      'loggedIn': false,
    };
  }
  final String uid = Account.instance.uid;
  final UserProfile profile = UserProfileStore.instance.profile;
  final String cookieName = decodeCookie(cookie, '_uname');
  return <String, Object?>{
    'uid': uid,
    // 页面推上来的昵称优先（cookie 里通常没有 `_uname`，可能为空串）
    'name': profile.name.isNotEmpty ? profile.name : cookieName,
    'token': decodeCookie(cookie, 'p_auth_token'),
    'schoolId': decodeCookie(cookie, 'fid'),
    'avatar': UserProfileStore.instance.avatarUrl,
    'school': profile.school,
    'loggedIn': uid.isNotEmpty,
  };
}

String decodeCookie(String cookie, String key) {
  final RegExpMatch? m =
      RegExp('(?:^|;\\s*)${RegExp.escape(key)}=([^;]*)').firstMatch(cookie);
  final String raw = m?.group(1) ?? '';
  if (raw.isEmpty) return '';
  try {
    return Uri.decodeComponent(raw);
  } catch (_) {
    return raw;
  }
}

/// `userInfo` 通常是 JSON 串；解析失败就当空对象，保证桥永不抛。
Map<String, Object?> decodeUserInfo(Object? userInfo) {
  if (userInfo is Map) return Map<String, Object?>.from(userInfo);
  if (userInfo is String && userInfo.isNotEmpty) {
    try {
      final Object? v = jsonDecode(userInfo);
      if (v is Map) return Map<String, Object?>.from(v);
    } catch (_) {
      // 忽略：有些通知的 payload 是纯文本
    }
  }
  return <String, Object?>{};
}

Map<String, Object?> realDevice() => <String, Object?>{
      'brand': 'unknown',
      'model': 'unknown',
      'isEmulator': false,
      'isRooted': false,
    };