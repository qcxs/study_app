import 'dart:convert';

import 'package:study_app/core/settings/host_config.dart';
import 'package:study_app/diag/bridge_log.dart';

/// 桥应答。
class BridgeReply {
  const BridgeReply.ok([this.data])
      : ok = true,
        error = null,
        silent = false;
  const BridgeReply.fail(this.error)
      : ok = false,
        data = null,
        silent = false;

  /// 「不回复」：页面 `jsBridge.bind` 的事件**不要**被触发。
  ///
  /// 用于我们没实现的 native **请求**（例如 PC 登录页的 `CLIENT_GET_LAST_USER_LOGINRES`）：
  /// 统一回 `{ok:true}` 会被页面当成"本机账号为空"而去走失败分支（切回账号表单）。
  const BridgeReply.silent()
      : ok = true,
        data = null,
        error = null,
        silent = true;

  final bool ok;
  final Object? data;
  final String? error;

  /// true = 只记日志，不回包、也不 trigger 页面事件。
  final bool silent;

  Map<String, Object?> toJson() => <String, Object?>{
        'ok': ok,
        'data': data,
        if (error != null) 'error': error,
      };
}

/// 处理器可用的宿主能力。
class BridgeContext {
  BridgeContext({
    required this.config,
    required this.log,
    required this.toast,
    required this.openUrl,
    required this.exitHost,
    this.openPage,
    this.goHome,
    this.openLog,
    this.confirmAction,
    this.onNotification,
    this.onLoginComplete,
    this.onSegmentControl,
    this.pickSignPhoto,
    this.pickSignLocation,
    this.pickFacePhoto,
    this.readScanCode,
  });

  final HostConfig config;
  final BridgeLog log;
  final void Function(String text) toast;
  final void Function(String url) openUrl;
  /// 页面要求关闭本容器（`CLIENT_EXIT_LEVEL` / `host.exit`）。
  ///
  /// [message] 是页面带的原因（可能为空），宿主会先做二次确认再关，
  /// 不再"静默退出"（考试页在锁考/停考时正是走这条）。
  final void Function(String message) exitHost;

  /// 需要用户确认的破坏性动作（退出登录等）：返回 false 表示用户取消。
  final Future<bool> Function(String title, String message)? confirmAction;

  /// 页面要**新开一个宿主页面**（`target=_blank` / `window.open` 被注入脚本拦住后走这里）。
  ///
  /// 与 [openUrl] 的区别：`openUrl` 是当前视图原地跳转；这里是压一个新的
  /// `WebConsolePage`（独立 WebView + 独立历史），感官上仍在 App 内。
  final void Function(String url, String title)? openPage;

  /// 页面要求回首页（`CLIENT_BACK_HOME` / `CLIENT_GOTO_HOME_TAB`）：
  /// 关掉所有网页容器回到根页面（官方是 `HubFragment.onBackPressed()`）。
  final void Function()? goHome;

  /// 页面要求「看日志」（`CLIENT_OPEN_LOG_LIST`）：打开控制台日志面板。
  final void Function()? openLog;

  /// `CLIENT_*` 通知的旁路回调（页面自己处理，例：章节页接 CLIENT_OPEN_CHAPTER_VIDEO）。
  final void Function(String name, Map<String, Object?> payload)? onNotification;

  /// 页面完成「第三方登录/安全验证」（`CLIENT_THIRD_LOGIN`）后的宿主动作。
  ///
  /// 由登录页传入：保存 cookie + 换 SSO 后，关闭当前 WebView 页面。
  final Future<void> Function()? onLoginComplete;

  /// 页面要求宿主在顶栏画「分段切换」（`CLIENT_SEGMENT_CONTROL`）。
  ///
  /// APK 语义（`iwf`）：`segments=[{title, option}]`，选中某项时在页面里执行
  /// 对应的 `option`（例如作业页的 `openExamCallBack()` 就是跳去考试列表）；
  /// `defaultIndex` 是初始选中项。
  final void Function(
          List<({String title, String option})> segments, int defaultIndex)?
      onSegmentControl;

  /// 拍照签到：让用户选一张本地图片（宿主弹窗 + 文件选择器）。
  /// 返回 null 表示取消；没有 UI（测试桩）时为 null，调用方退回默认照片。
  final Future<String?> Function()? pickSignPhoto;

  /// 位置签到：页面 `CLIENT_USER_LOCATION` 时让用户从「位置库」选一个。
  /// 返回 `{result:1, longitude, latitude, address}`；取消返回 null。
  final Future<Map<String, Object?>?> Function()? pickSignLocation;

  /// 人脸签到：页面 `CLIENT_FACE_RECOGNITION_BLINK` 时让用户选一张自拍。
  /// 返回本地图片路径；取消返回 null。
  final Future<String?> Function()? pickFacePhoto;

  /// 二维码签到：页面 `CLIENT_BARCODE_SCANNER` 时要宿主「扫一扫」。
  /// 返回二维码内容（`SIGNIN:aid=…&enc=…`）；取消返回 null。
  final Future<String?> Function()? readScanCode;

  final Map<String, String> kv = <String, String>{};
}

typedef BridgeHandler = Future<BridgeReply> Function(
  String op,
  Map<String, dynamic> args,
  BridgeContext ctx,
);

/// 解析 JS 上报报文 → 调用处理器 → 返回给 JS 的应答 JSON。
class BridgeDispatcher {
  BridgeDispatcher({required this.log, required this.configProvider});

  final BridgeLog log;
  final HostConfig Function() configProvider;

  final Map<String, BridgeHandler> _exact = <String, BridgeHandler>{};
  final Map<String, BridgeHandler> _prefix = <String, BridgeHandler>{};

  /// 未知方法的兜底处理器（默认返回 null 并记日志）。
  BridgeHandler? fallback;

  void register(String op, BridgeHandler handler) => _exact[op] = handler;

  void registerPrefix(String prefix, BridgeHandler handler) =>
      _prefix[prefix] = handler;

  bool hasHandler(String op) =>
      _exact.containsKey(op) ||
      _prefix.keys.any((String p) => op.startsWith(p));

  BridgeContext makeContext(BridgeContext ctx) => ctx;

  /// 收到一条 JS 报文，返回需要回传给 JS 的应答 JSON（可能为 null：无需应答）。
  Future<String?> handleRaw(String raw, BridgeContext ctx) async {
    Map<String, dynamic> msg;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      msg = decoded;
    } catch (e) {
      log.add(LogKind.error, 'bad json', raw.length > 200 ? raw.substring(0, 200) : raw);
      return null;
    }

    final String type = (msg['t'] as String?) ?? '';

    if (type == 'log') {
      log.add(LogKind.info, 'js:${msg['level'] ?? 'log'}', '${msg['msg'] ?? ''}');
      return null;
    }

    if (type == 'probe') {
      log.add(LogKind.probe, '${msg['name'] ?? 'probe'}', _short(msg['payload']));
      return null;
    }

    if (type != 'req') return null;

    final String id = (msg['id'] as String?) ?? '';
    final String op = (msg['op'] as String?) ?? '';
    final Map<String, dynamic> args = msg['args'] is Map<String, dynamic>
        ? msg['args'] as Map<String, dynamic>
        : <String, dynamic>{};

    log.add(LogKind.request, op, _short(args));

    BridgeReply reply;
    try {
      final BridgeHandler? handler = _resolve(op);
      if (handler != null) {
        reply = await handler(op, args, ctx);
      } else if (configProvider().strictUnknownBridge) {
        log.add(LogKind.warn, 'unknown:$op', '未注册方法（strict 模式直接失败）');
        reply = BridgeReply.fail('no handler for $op');
      } else {
        log.add(LogKind.warn, 'unknown:$op', '未注册方法，返回 null');
        reply = const BridgeReply.ok(null);
      }
    } catch (e) {
      log.add(LogKind.error, 'handler:$op', '$e');
      reply = BridgeReply.fail('$e');
    }

    log.add(
      LogKind.reply,
      op,
      reply.silent ? 'SILENT（不回包）' : (reply.ok ? _short(reply.data) : 'FAIL ${reply.error}'),
    );

    // silent：只记日志，不回复 → 页面 bind 的事件不会被 trigger
    if (reply.silent) return null;

    return jsonEncode(<String, Object?>{
      'id': id,
      'op': op,
      ...reply.toJson(),
    });
  }

  BridgeHandler? _resolve(String op) {
    final BridgeHandler? exact = _exact[op];
    if (exact != null) return exact;
    for (final MapEntry<String, BridgeHandler> e in _prefix.entries) {
      if (op.startsWith(e.key)) return e.value;
    }
    return fallback;
  }

  String _short(Object? v) {
    if (v == null) return 'null';
    String s;
    try {
      s = v is String ? v : jsonEncode(v);
    } catch (_) {
      s = v.toString();
    }
    return s.length > 320 ? '${s.substring(0, 320)}…' : s;
  }
}