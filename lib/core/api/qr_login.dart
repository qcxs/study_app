import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:study_app/core/net/http_cookies.dart';

/// 扫码登录（本机出二维码，手机端 App 扫码确认）的状态。
///
/// 口径来自学习通 PC 端登录页（`passport2.chaoxing.com/login?...&pcxxtpage=2`）
/// 的 `refreshQRCode / createqr / getauthstatus/v2` 三个接口。
enum QrLoginState {
  /// 二维码已展示，还没人扫。
  waiting,

  /// 手机已扫码，等待机主在手机上点确认。
  scanned,

  /// 已确认：本会话已拿到登录 cookie。
  confirmed,

  /// 二维码/会话失效，需要重新取码。
  expired,

  /// 手机端点了取消。
  canceled,

  /// 非本单位账号等原因被拒（服务端给 `mes`）。
  forbidden,

  /// 需要二次验证：本机 cookie 已到位，但要先完成验证页。
  twoFactor,

  /// 网络/解析失败。
  error,
}

/// 一次「取码」的产物：uuid/enc 用于轮询，[png] 直接贴到界面上。
class QrLoginTicket {
  const QrLoginTicket({
    required this.uuid,
    required this.enc,
    required this.png,
  });

  final String uuid;
  final String enc;
  final Uint8List png;
}

/// 一次轮询的语义结果。
class QrLoginPoll {
  const QrLoginPoll({
    required this.state,
    this.message = '',
    this.nickname = '',
    this.uid = '',
    this.twoFactorUrl = '',
  });

  final QrLoginState state;

  /// 服务端/本地文案（`mes`，或固定的中文提示）。
  final String message;

  /// [QrLoginState.scanned] 时手机端账号的昵称（页面用它显示“已扫码”）。
  final String nickname;

  /// [QrLoginState.scanned] 时手机端账号的 uid（头像用）。
  final String uid;

  /// [QrLoginState.twoFactor] 时的验证页地址（`twoFactorLoginPCUrl`）。
  final String twoFactorUrl;

  bool get terminal =>
      state == QrLoginState.confirmed ||
      state == QrLoginState.forbidden ||
      state == QrLoginState.twoFactor ||
      state == QrLoginState.error;
}

/// 学习通「扫码登录」的协议复刻（本机**出码 + 轮询**，手机用官方 App 扫）。
///
/// 链路（PC 登录页的原始实现）：
///
/// ```
/// GET  /login?...&pcxxtpage=2        → 拿 JSESSIONID/route（会话归属的凭据）
/// POST /refreshQRCode               → {uuid, enc}
/// GET  /createqr?uuid=&fid=-1       → 二维码 PNG（内含 toauthlogin?uuid&enc）
/// POST /getauthstatus/v2 {enc,uuid} → type=3 未扫 / 4 已扫 / 2 失效 / 6 取消 / 7 拒登
///                                    status=true → 本会话 Set-Cookie 下发登录态
/// ```
///
/// 关键点：**轮询必须与取码同一条会话**（服务端会校验会话归属，
/// 不一致只会一直回 `type=2`），所以这里自己维护 cookie 罐，
/// 而不是每次新建 `HttpClient`。
class QrLoginSession {
  QrLoginSession({
    this.userAgent = pcUa,
    this.timeout = const Duration(seconds: 20),
  });

  /// PC 登录页的域名（登录页里的 `_CP_` 就是空串，即同源）。
  static const String host = 'https://passport2.chaoxing.com';

  /// 登录页只认 PC UA（App UA 会被重定向到下载页），这里用桌面 Chrome。
  static const String pcUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';

  final String userAgent;
  final Duration timeout;

  final HttpClient _client = HttpClient();
  final Map<String, String> _jar = <String, String>{};

  String _uuid = '';
  String _enc = '';

  String get uuid => _uuid;

  String get enc => _enc;

  /// 当前会话 cookie（`k=v; k2=v2`）；登录成功后就是可保存的登录态。
  String get cookie => _jar.entries
      .map((MapEntry<String, String> e) => '${e.key}=${e.value}')
      .join('; ');

  /// 打开登录页 + 取第一张二维码。
  Future<QrLoginTicket> start() async {
    // 只为拿会话 cookie：不关心页面内容，也不跟 302。
    await _send(
      'GET',
      '/login?loginType=1&fid=&newversion=true'
      '&refer=https%3A%2F%2Fk.chaoxing.com%2Fres%2Fstudy%2FloginComplete.html'
      '&pcxxtpage=2',
    );
    return refresh();
  }

  /// 重新取一张二维码（过期/取消后调用）。
  Future<QrLoginTicket> refresh() async {
    final _QrResponse qr = await _send('POST', '/refreshQRCode', form: const <String, String>{});
    if (qr.status != 200) {
      throw QrLoginException('取二维码失败（HTTP ${qr.status}）');
    }
    final Map<String, Object?>? json = _json(qr.text);
    final ({String uuid, String enc})? ticket = parseTicket(json);
    if (ticket == null) {
      throw const QrLoginException('取二维码失败（响应格式不对）');
    }

    final _QrResponse png = await _send(
      'GET',
      '/createqr?uuid=${Uri.encodeQueryComponent(ticket.uuid)}&fid=-1',
    );
    if (png.status != 200 || png.bytes.length < 8) {
      throw QrLoginException('取二维码图片失败（HTTP ${png.status}）');
    }

    _uuid = ticket.uuid;
    _enc = ticket.enc;
    return QrLoginTicket(uuid: ticket.uuid, enc: ticket.enc, png: png.bytes);
  }

  /// 轮询一次授权状态；成功后 [cookie] 即为登录态。
  Future<QrLoginPoll> poll() async {
    if (_uuid.isEmpty || _enc.isEmpty) {
      return const QrLoginPoll(state: QrLoginState.error, message: '二维码还没生成');
    }
    final _QrResponse res = await _send(
      'POST',
      '/getauthstatus/v2',
      form: <String, String>{'enc': _enc, 'uuid': _uuid},
    );
    if (res.status != 200) {
      return QrLoginPoll(
        state: QrLoginState.error,
        message: '轮询失败（HTTP ${res.status}）',
      );
    }
    final QrLoginPoll poll = parsePoll(_json(res.text));
    if (poll.state == QrLoginState.confirmed &&
        !_jar.keys.any((String k) => k == '_uid')) {
      // 服务端说成功但没下发登录 cookie：当作失败，避免存进一份空会话。
      return const QrLoginPoll(
        state: QrLoginState.error,
        message: '登录成功但没拿到登录态（cookie 缺 _uid）',
      );
    }
    return poll;
  }

  void close() => _client.close(force: true);

  // ---------------------------------------------------------------------------
  // 纯解析（单测覆盖，不联网）
  // ---------------------------------------------------------------------------

  /// `refreshQRCode` 的响应 → `{uuid, enc}`；缺字段返回 null。
  static ({String uuid, String enc})? parseTicket(Map<String, Object?>? json) {
    if (json == null) return null;
    final String uuid = '${json['uuid'] ?? ''}'.trim();
    final String enc = '${json['enc'] ?? ''}'.trim();
    if (uuid.isEmpty || enc.isEmpty) return null;
    return (uuid: uuid, enc: enc);
  }

  /// `getauthstatus/v2` 的响应 → [QrLoginPoll]。
  ///
  /// 页面里的判定顺序：
  ///   * `status=true` → 成功（再看 `containTwoFactorLogin`）；
  ///   * `type=4` 已扫码（带 `nickname/uid`）；
  ///   * `type=2` 二维码/会话失效；`6` 手机端取消；`7` 禁止登录（`mes`）；
  ///   * 其它（含 `type=3`）＝还在等扫码。
  static QrLoginPoll parsePoll(Map<String, Object?>? json) {
    if (json == null) {
      return const QrLoginPoll(state: QrLoginState.error, message: '状态响应不是 JSON');
    }
    final String mes = '${json['mes'] ?? ''}'.trim();
    final bool ok = _bool(json['status']);
    if (ok) {
      final bool twoFactor = _bool(json['containTwoFactorLogin']);
      if (twoFactor) {
        return QrLoginPoll(
          state: QrLoginState.twoFactor,
          message: mes.isEmpty ? '需要二次验证' : mes,
          twoFactorUrl: '${json['twoFactorLoginPCUrl'] ?? ''}'.trim(),
        );
      }
      return QrLoginPoll(
        state: QrLoginState.confirmed,
        message: mes.isEmpty ? '登录成功' : mes,
      );
    }

    final String type = '${json['type'] ?? ''}'.trim();
    switch (type) {
      case '4':
        return QrLoginPoll(
          state: QrLoginState.scanned,
          message: mes.isEmpty ? '已扫码，请在手机上确认' : mes,
          nickname: '${json['nickname'] ?? ''}'.trim(),
          uid: '${json['uid'] ?? ''}'.trim(),
        );
      case '2':
        return QrLoginPoll(
          state: QrLoginState.expired,
          message: mes.isEmpty ? '二维码已失效' : mes,
        );
      case '6':
        return QrLoginPoll(
          state: QrLoginState.canceled,
          message: mes.isEmpty ? '手机端已取消登录' : mes,
        );
      case '7':
        return QrLoginPoll(
          state: QrLoginState.forbidden,
          message: mes.isEmpty ? '该账号不允许登录' : mes,
        );
      default:
        return QrLoginPoll(
          state: QrLoginState.waiting,
          message: mes.isEmpty ? '等待扫码' : mes,
        );
    }
  }

  static bool _bool(Object? v) {
    if (v is bool) return v;
    final String s = '${v ?? ''}'.trim().toLowerCase();
    return s == 'true' || s == '1';
  }

  static Map<String, Object?>? _json(String body) {
    if (body.trim().isEmpty) return null;
    try {
      final Object? v = jsonDecode(body);
      if (v is Map) return v.cast<String, Object?>();
    } catch (_) {
      return null;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // HTTP（同一会话）
  // ---------------------------------------------------------------------------

  Future<_QrResponse> _send(
    String method,
    String path, {
    Map<String, String>? form,
  }) async {
    final Uri uri = Uri.parse('$host$path');
    final HttpClientRequest req = await _client.openUrl(method, uri);
    req.followRedirects = false;
    req.headers.set(HttpHeaders.userAgentHeader, userAgent);
    req.headers.set(HttpHeaders.refererHeader, '$host/login');
    req.headers.set(
      HttpHeaders.acceptHeader,
      'application/json, text/plain, text/html, */*',
    );
    if (_jar.isNotEmpty) req.headers.set(HttpHeaders.cookieHeader, cookie);
    if (form != null) {
      req.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/x-www-form-urlencoded; charset=UTF-8',
      );
      req.add(utf8.encode(_formEncode(form)));
    }

    final HttpClientResponse res = await req.close().timeout(timeout);
    for (final String kv in cookiesFromResponse(res)) {
      final int eq = kv.indexOf('=');
      if (eq <= 0) continue;
      _jar[kv.substring(0, eq)] = kv.substring(eq + 1);
    }
    final BytesBuilder buf = BytesBuilder(copy: false);
    await for (final List<int> chunk in res.timeout(timeout)) {
      buf.add(chunk);
    }
    final Uint8List bytes = buf.takeBytes();
    return _QrResponse(
      status: res.statusCode,
      bytes: bytes,
      text: utf8.decode(bytes, allowMalformed: true),
    );
  }

  static String _formEncode(Map<String, String> form) => form.entries
      .map((MapEntry<String, String> e) =>
          '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
      .join('&');
}

class _QrResponse {
  const _QrResponse({required this.status, required this.bytes, required this.text});

  final int status;
  final Uint8List bytes;
  final String text;
}

/// 扫码登录过程中的可读错误（UI 直接展示）。
class QrLoginException implements Exception {
  const QrLoginException(this.message);

  final String message;

  @override
  String toString() => message;
}
