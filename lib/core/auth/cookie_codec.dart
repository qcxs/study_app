/// Cookie 字符串的纯函数工具（无状态、无 IO，便于单测）。
///
/// 学习通的登录态就是一段 `k=v; k2=v2` 的 cookie；这里统一解析口径，
/// [Account] 的公开静态方法只是转发到这里。
class CookieCodec {
  CookieCodec._();

  /// 会话相关的几个域都要写一遍，否则 tab 之间不共享。
  static const List<String> cookieUrls = <String>[
    'https://passport2.chaoxing.com/',
    'https://i.chaoxing.com/',
    'https://mooc1.chaoxing.com/',
    'https://mooc2-ans.chaoxing.com/',
    'https://mobilelearn.chaoxing.com/',
  ];

  /// 解析 `k=v; k2=v2`：容忍多余分号、空白、结尾 `;`，值里允许再出现 `=`（base64）。
  static Map<String, String> parseHeader(String raw) {
    final Map<String, String> out = <String, String>{};
    for (final String part in raw.split(';')) {
      final String s = part.trim();
      if (s.isEmpty) continue;
      final int eq = s.indexOf('=');
      if (eq <= 0) continue;
      final String name = s.substring(0, eq).trim();
      if (name.isEmpty) continue;
      out[name] = s.substring(eq + 1).trim();
    }
    return out;
  }

  /// 取 cookie 里某个键的值（没有返回 null）。
  static String? value(String cookie, String key) {
    return RegExp('(?:^|;\\s*)${RegExp.escape(key)}=([^;]*)')
        .firstMatch(cookie)
        ?.group(1);
  }

  /// 归一化 cookie 串：按名字去重（后出现的覆盖先出现的），丢掉空名/非法片段。
  ///
  /// 同一批 cookie 可能同时以 host-only 和父域 `.chaoxing.com` 两种形态存在，
  /// 读回来会出现同名两项；直接保存/再注入会不断放大重复，且同名会话 cookie
  /// 值冲突时服务端读到哪条不可控。所有入口（保存、注入、读回）都先过这里。
  static String normalize(String raw) {
    final Map<String, String> ordered = parseHeader(raw);
    if (ordered.isEmpty) return '';
    return ordered.entries
        .map((MapEntry<String, String> e) => '${e.key}=${e.value}')
        .join('; ');
  }

  /// 合并两段 cookie：以 [base] 为底，[incoming] 同名字段覆盖。
  static String merge(String base, String incoming) {
    final Map<String, String> merged = parseHeader(base);
    merged.addAll(parseHeader(incoming));
    return merged.entries
        .map((MapEntry<String, String> e) => '${e.key}=${e.value}')
        .join('; ');
  }

  /// 从 cookie 里取 `_uid`（学习通登录态的唯一标识）。
  static String uidFromCookie(String cookie) {
    final String raw = (value(cookie, '_uid') ?? '').trim();
    if (raw.isEmpty) return '';
    return RegExp(r'\d+').firstMatch(raw)?.group(0) ?? '';
  }

  static String decodeComponent(String raw) {
    if (raw.isEmpty) return raw;
    try {
      return Uri.decodeComponent(raw);
    } catch (_) {
      return raw;
    }
  }

  static String displayNameOf(String cookie) =>
      decodeComponent(value(cookie, '_uname') ?? '').trim();
}
