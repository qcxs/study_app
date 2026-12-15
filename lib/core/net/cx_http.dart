import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 带 cookie 的极简 HTTP GET（学习通各接口都是「cookie + 一堆 query」的形态）。
///
/// 为什么不用 `package:http`：仓库里没这个依赖，而 `dart:io` 的 HttpClient 在
/// Windows / Android 上都够用（WebView 之外的直连请求都走这里）。
/// 注入式设计（[typedef TextGet]）是为了让解析逻辑能单测，不联网。
typedef TextGet = Future<String?> Function(
  Uri uri, {
  String? cookie,
  Map<String, String>? headers,
});

class CxHttp {
  CxHttp._();

  static const String desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

  /// Cookie 头只允许可见 ASCII。
  ///
  /// 账号里存的 cookie 可能是从日志/聊天里粘来的，中间夹着截断符号（如 `…`）；
  /// `HttpHeaders.set('Cookie', …)` 遇到非 ASCII 会直接抛 `FormatException`，
  /// 整条请求失败（对外只剩「网络错误（接口无响应）」）。服务端本来也不认这类字符，
  /// 丢掉即可 —— WebView 那边不受影响，所以页面看着是好的。
  static String sanitizeCookie(String cookie) {
    if (cookie.isEmpty) return cookie;
    final StringBuffer sb = StringBuffer();
    for (final int cu in cookie.codeUnits) {
      if (cu >= 0x20 && cu <= 0x7E) sb.writeCharCode(cu);
    }
    return sb.toString();
  }

  /// 默认实现：10s 连接 / 20s 读，失败返回 null（调用方按"网络错误"处理）。
  static Future<String?> get(
    Uri uri, {
    String? cookie,
    Map<String, String>? headers,
  }) async {
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final HttpClientRequest req = await client.getUrl(uri);
      req.headers.set('User-Agent', desktopUa);
      req.headers.set('Accept', 'application/json, text/plain, */*');
      if (cookie != null && cookie.isNotEmpty) {
        req.headers.set('Cookie', sanitizeCookie(cookie));
      }
      headers?.forEach(req.headers.set);
      final HttpClientResponse res =
          await req.close().timeout(const Duration(seconds: 20));
      final String body = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) return null;
      return body;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 带状态码/错误原因的 GET（探针用）。
  ///
  /// [get] 在非 200 时直接返回 null，排查「接口没响应」时分不清是 403、
  /// 302 还是网络问题；这里把状态码与前 300 字节 body 带回来。
  static Future<({int status, String? body, String? error})> getDetailed(
    Uri uri, {
    String? cookie,
    Map<String, String>? headers,
  }) async {
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final HttpClientRequest req = await client.getUrl(uri);
      req.headers.set('User-Agent', desktopUa);
      req.headers.set('Accept', 'application/json, text/plain, */*');
      if (cookie != null && cookie.isNotEmpty) {
        req.headers.set('Cookie', sanitizeCookie(cookie));
      }
      headers?.forEach(req.headers.set);
      final HttpClientResponse res =
          await req.close().timeout(const Duration(seconds: 20));
      final String body = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 20));
      return (status: res.statusCode, body: body, error: null);
    } catch (e) {
      return (status: 0, body: null, error: '$e');
    } finally {
      client.close(force: true);
    }
  }

  /// 跟随 302 的 GET，**并把最终地址带回来**。
  ///
  /// 为什么单独一个方法：学习通的课程入口全靠 302 下发 token ——
  /// `mooc1/visit/stucoursemiddle`（v1）与
  /// `mooc1/mooc-ans/mycourse/studentcourse?...&v=2`（v2）都会跳到带 `enc` 的
  /// 目标页，而那个 `enc` 只出现在**跳转后的地址**里，普通 [get] 只回 body，
  /// 拿不到它。
  ///
  /// [TextGet] 的签名保持不动（已有大量单测注入它），这里另开一个 typedef。
  static Future<({String? body, Uri finalUri})> getPage(
    Uri uri, {
    String? cookie,
    Map<String, String>? headers,
  }) async {
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    // 自己维护 cookie 罐：`HttpClient` **不会**把 302 上的 Set-Cookie 带到下一跳，
    // 而学习通的 v2 入口正是「mooc1 → 302 到 mooc2-ans（顺手下发会话 cookie）→ 才算登录」，
    // 交给它自动跳就会一路跳到 passport2 登录页。
    final Map<String, String> jar = _parseCookieHeader(cookie ?? '');
    Uri current = uri;
    try {
      for (int hop = 0; hop < 8; hop++) {
        final HttpClientRequest req = await client.getUrl(current);
        req.followRedirects = false;
        req.headers.set('User-Agent', desktopUa);
        req.headers.set(
          'Accept',
          'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        );
        if (jar.isNotEmpty) {
          req.headers.set(
            'Cookie',
            jar.entries.map((MapEntry<String, String> e) => '${e.key}=${e.value}').join('; '),
          );
        }
        headers?.forEach(req.headers.set);
        final HttpClientResponse res =
            await req.close().timeout(const Duration(seconds: 20));

        res.headers.forEach((String name, List<String> values) {
          if (name.toLowerCase() != 'set-cookie') return;
          for (final String v in values) {
            _absorbSetCookie(jar, v);
          }
        });

        final String? location = res.headers.value('location');
        if (res.isRedirect && location != null && location.isNotEmpty) {
          await res.drain<void>().timeout(const Duration(seconds: 5));
          current = current.resolve(location);
          continue;
        }

        final String body = await res
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 20));
        return (body: res.statusCode == 200 ? body : null, finalUri: current);
      }
      return (body: null, finalUri: current);
    } catch (_) {
      return (body: null, finalUri: current);
    } finally {
      client.close(force: true);
    }
  }

  /// `k=v; k2=v2` → 表。
  static Map<String, String> _parseCookieHeader(String header) {
    final Map<String, String> jar = <String, String>{};
    for (final String part in header.split(';')) {
      final String s = part.trim();
      if (s.isEmpty) continue;
      final int eq = s.indexOf('=');
      if (eq <= 0) continue;
      jar[s.substring(0, eq).trim()] = s.substring(eq + 1).trim();
    }
    return jar;
  }

  /// 吸收一条 `Set-Cookie`：只取 `name=value`，值为空或已过期的删掉。
  static void _absorbSetCookie(Map<String, String> jar, String raw) {
    final String first = raw.split(';').first.trim();
    final int eq = first.indexOf('=');
    if (eq <= 0) return;
    final String name = first.substring(0, eq).trim();
    final String value = first.substring(eq + 1).trim();
    final String lower = raw.toLowerCase();
    final bool expired = lower.contains('max-age=0') ||
        lower.contains('expires=thu, 01 jan 1970') ||
        value.isEmpty;
    if (expired) {
      jar.remove(name);
    } else {
      jar[name] = value;
    }
  }

  /// 宽松解析 JSON 对象（`Map<String, Object?>`）；失败返回 null。
  static Map<String, Object?>? asMap(String? body) {
    if (body == null || body.trim().isEmpty) return null;
    try {
      final Object? v = jsonDecode(body);
      if (v is Map<String, Object?>) return v;
      if (v is Map) return v.cast<String, Object?>();
    } catch (_) {
      return null;
    }
    return null;
  }

  /// 宽松取字符串（null / 数字都转成串，去空白）。
  static String str(Object? v) {
    if (v == null) return '';
    if (v is String) return v.trim();
    if (v is num || v is bool) return '$v';
    return '';
  }

  /// 宽松取 int。
  static int intOf(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim()) ?? 0;
    return 0;
  }

  /// 宽松取 bool（`isstart` 这类字段可能是 true/1/"1"）。
  static bool boolOf(Object? v) {
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) {
      final String s = v.trim().toLowerCase();
      return s == '1' || s == 'true';
    }
    return false;
  }
}