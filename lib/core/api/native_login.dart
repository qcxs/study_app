import 'dart:convert';
import 'dart:io';

import 'package:study_app/core/platform/aes128.dart';
import 'package:study_app/core/net/http_cookies.dart';

/// 原生账号密码登录的结果。
class NativeLoginResult {
  const NativeLoginResult({
    required this.ok,
    this.cookie = '',
    this.message = '',
    this.nextUrl = '',
    this.cookies = const <String>[],
    this.needVerify = false,
    this.verifyUrl = '',
  });

  final bool ok;

  /// 登录接口返回的核心 cookie（`k=v; k2=v2`），可直接交给 `Account`。
  final String cookie;

  final String message;

  /// 服务端给的下一步地址（通常是 `sso.../userLogin4Uname.do`）。
  final String nextUrl;

  final List<String> cookies;

  /// 服务端要求安全验证（短信/滑块/运营商一键登录等）。
  ///
  /// 原生接口目前没有复刻这些验证流程；调用方应引导用户改用网页登录。
  final bool needVerify;

  /// 服务端下发的验证页地址（`webUrl`，例如 `passport2.chaoxing.com/v11/tocheckmessage`）。
  ///
  /// 含 uid/enc，**不要打印或落盘**；目前 UI 只用它判断“是否为验证挑战”。
  final String verifyUrl;

  static const NativeLoginResult failed = NativeLoginResult(ok: false, message: '登录失败');
}

/// 学习通 APK 的**账号密码登录**（不经过网页）。
///
/// 口径来自 7.0.6 `com.chaoxing.study.account`（smali `i7.d`）与
/// `com.chaoxing.mobile.secrets.Keys`：
///
/// ```
/// JSON  {"uname":"<手机号/学号>","code":"<密码>"}
///   → AES/ECB/PKCS5Padding(key = "z4ok6lu^oWp4_AES")
///   → Base64(NO_WRAP) = logininfo
/// POST https://passport2-api.chaoxing.com/v11/loginregister?cx_xxt_passport=json
///   form: logininfo=<...>&loginType=1&roleSelect=true&entype=1
///   ← Set-Cookie: fid/_uid/UID/vc3/uf/p_auth_token/xxtenc/...（核心登录态）
///   ← {"status":true,"url":"https://sso.chaoxing.com/apis/login/userLogin4Uname.do?_from=passport"}
/// ```
///
/// 登录成功后还要用这批 cookie 走一次 SSO（`SsoClient.login`）才能拿 `cxcid/cxSecret`；
/// 密码只用于本次请求，不落盘。
class NativeLoginClient {
  NativeLoginClient._();

  static const String endpoint =
      'https://passport2-api.chaoxing.com/v11/loginregister?cx_xxt_passport=json';

  /// APK 里 `Keys.KEY_26`（AES-128 key，16 字节）。
  static const String loginInfoKey = 'z4ok6lu^oWp4_AES';

  /// 生成 `logininfo`（与 APK 的 `JSONObject{"uname","code"} → AES/ECB → Base64` 一致）。
  ///
  /// 注意：JSON 的键顺序保持 `uname` → `code`，与测试向量对齐。
  static String buildLoginInfo({required String username, required String password}) {
    final String json = jsonEncode(<String, String>{
      'uname': username,
      'code': password,
    });
    return Aes128.encryptEcbBase64(
      key: utf8.encode(loginInfoKey),
      data: utf8.encode(json),
    );
  }

  /// 账号密码登录：成功返回核心 cookie 串，失败返回服务端提示。
  static Future<NativeLoginResult> loginWithPassword({
    required String username,
    required String password,
    required String userAgent,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final String uname = username.trim();
    if (uname.isEmpty || password.isEmpty) {
      return const NativeLoginResult(
        ok: false,
        message: '账号和密码都要填',
      );
    }

    final String logininfo = buildLoginInfo(username: uname, password: password);
    final String body = 'logininfo=${Uri.encodeQueryComponent(logininfo)}'
        '&loginType=1&roleSelect=true&entype=1';

    final HttpClient client = HttpClient()..connectionTimeout = timeout;
    try {
      final HttpClientRequest req = await client.postUrl(Uri.parse(endpoint));
      req.headers.set(HttpHeaders.userAgentHeader, userAgent);
      req.headers.set(HttpHeaders.acceptLanguageHeader, 'zh_CN');
      req.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/x-www-form-urlencoded',
      );
      req.add(utf8.encode(body));
      final HttpClientResponse res = await req.close().timeout(timeout);
      final String text =
          await res.transform(utf8.decoder).join().timeout(timeout);

      final List<String> cookies = cookiesFromResponse(res);
      return parseResponse(
        statusCode: res.statusCode,
        body: text,
        cookies: cookies,
      );
    } catch (e) {
      return NativeLoginResult(ok: false, message: '$e');
    } finally {
      client.close(force: true);
    }
  }

  /// 解析 `loginregister` 的响应（纯函数，便于单测）。
  ///
  /// 关键：服务端 **status=true 不等于登录完成**。新设备/风控会返回：
  /// `{"webUrl":"https://passport2.chaoxing.com/v11/tocheckmessage?...","status":true}`
  /// 这时只有 `JSESSIONID/route`，没有 `_uid`；必须当成“需要安全验证”，
  /// 否则后续 SSO 会回「非法请求,请重新登录」。
  static NativeLoginResult parseResponse({
    required int statusCode,
    required String body,
    required List<String> cookies,
  }) {
    if (statusCode != 200) {
      return NativeLoginResult(
        ok: false,
        message: 'HTTP $statusCode',
        cookies: cookies,
      );
    }

    final Object? obj;
    try {
      obj = jsonDecode(body);
    } catch (_) {
      return NativeLoginResult(
        ok: false,
        message: '登录响应不是 JSON',
        cookies: cookies,
      );
    }
    if (obj is! Map) {
      return NativeLoginResult(
        ok: false,
        message: '登录响应不是 JSON',
        cookies: cookies,
      );
    }

    final String webUrl = '${obj['webUrl'] ?? ''}'.trim();
    if (webUrl.isNotEmpty) {
      return NativeLoginResult(
        ok: false,
        message: '需要安全验证（新设备/短信验证）',
        needVerify: true,
        verifyUrl: webUrl,
        cookies: cookies,
      );
    }

    final bool status =
        obj['status'] == true || '${obj['status']}'.toLowerCase() == 'true';
    if (!status) {
      final String mes = '${obj['mes'] ?? obj['message'] ?? obj['msg'] ?? '登录失败'}';
      return NativeLoginResult(
        ok: false,
        message: mes,
        cookies: cookies,
        needVerify: looksLikeVerify(mes),
      );
    }

    final bool hasUid = cookies.any(
      (String c) => c.toLowerCase().startsWith('_uid='),
    );
    if (!hasUid) {
      return NativeLoginResult(
        ok: false,
        message: '登录未完成（缺少 _uid，可能需要安全验证）',
        needVerify: true,
        cookies: cookies,
      );
    }

    return NativeLoginResult(
      ok: true,
      cookie: cookies.join('; '),
      message: '登录成功',
      nextUrl: '${obj['url'] ?? ''}'.trim(),
      cookies: cookies,
    );
  }

  /// 登录失败文案里是否在要“安全验证”（短信/滑块/运营商）。
  ///
  /// 只在 `status != true` 时调用，所以不会把“验证通过”误判成需要验证。
  static bool looksLikeVerify(String message) {
    final String s = message.toLowerCase();
    const List<String> keys = <String>[
      '验证码',
      '安全验证',
      '身份验证',
      '短信验证',
      '二次验证',
      '滑块',
      'captcha',
      'verify',
      '风险',
      '频繁',
    ];
    return keys.any(s.contains);
  }
}
