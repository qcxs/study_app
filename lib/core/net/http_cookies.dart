import 'dart:io';

/// 把原始 `Set-Cookie` header 值拆成 `k=v` 列表。
///
/// Dart 的 `HttpHeaders` 可能把多条 `Set-Cookie` 合成**一个逗号分隔的字符串**；
/// 不能按 `;` 取第一段，否则只会拿到第一个 cookie（登录响应就只剩 `JSESSIONID`）。
/// 逗号也可能是 `Expires=Wed, 13-Jan-2027…` 里的日期，所以用 lookahead：
/// 只拆“逗号后面紧跟 `name=`”的位置。
List<String> parseSetCookieValues(Iterable<String> rawValues) {
  final Map<String, String> jar = <String, String>{};
  for (final String raw in rawValues) {
    final Iterable<String> parts = raw.split(RegExp(r',\s*(?=[^;=,\s]+=)'));
    for (final String part in parts) {
      final String first = part.split(';').first.trim();
      final int eq = first.indexOf('=');
      if (eq <= 0) continue;
      final String name = first.substring(0, eq).trim();
      if (name.isEmpty) continue;
      jar[name] = first.substring(eq + 1).trim();
    }
  }
  return jar.entries
      .map((MapEntry<String, String> e) => '${e.key}=${e.value}')
      .toList();
}

/// 从 [HttpClientResponse] 里收集 `Set-Cookie`（`k=v` 列表）。
///
/// 先按原始 header 拆（兼容 Dart 把多条 Set-Cookie 合成一条），
/// 再用 `response.cookies` 覆盖（值可能已去引号）。
List<String> cookiesFromResponse(HttpClientResponse response) {
  final Map<String, String> jar = <String, String>{};

  for (final String kv in parseSetCookieValues(
    response.headers[HttpHeaders.setCookieHeader] ?? const <String>[],
  )) {
    final int eq = kv.indexOf('=');
    if (eq <= 0) continue;
    jar[kv.substring(0, eq)] = kv.substring(eq + 1);
  }

  for (final Cookie c in response.cookies) {
    if (c.name.isEmpty) continue;
    jar[c.name] = c.value;
  }

  return jar.entries
      .map((MapEntry<String, String> e) => '${e.key}=${e.value}')
      .toList();
}
