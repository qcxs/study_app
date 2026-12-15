/// 扫到的二维码内容 → 可打开的链接。
///
/// 兼容三种常见形态：
///   1. 纯链接（`https://passport2.chaoxing.com/toauthlogin?uuid=…&enc=…`）；
///   2. 包在别的协议/文本里（学习通老版本用 `cxstudy://…?url=…`）；
///   3. 只给了 `uuid` + `enc`（电脑端登录确认二维码的裸内容）。
///
/// 解析不出来返回 `null`（调用方只提供「复制」）。
String? extractUrlFromQr(String raw) {
  final String s = raw.trim();
  if (s.isEmpty) return null;
  if (s.startsWith('http://') || s.startsWith('https://')) return s;
  final RegExp re = RegExp(r'https?://[^\s"<>]+');
  final RegExpMatch? m = re.firstMatch(s);
  if (m != null) return m.group(0);
  // 只给了 uuid/enc 的情况：拼成标准确认地址
  final RegExp uuidRe = RegExp(r'uuid=([0-9a-fA-F]{32})');
  final RegExp encRe = RegExp(r'enc=([0-9a-fA-F]{32})');
  final RegExpMatch? u = uuidRe.firstMatch(s);
  final RegExpMatch? e = encRe.firstMatch(s);
  if (u != null && e != null) {
    return 'https://passport2.chaoxing.com/toauthlogin'
        '?uuid=${u.group(1)}&enc=${e.group(1)}';
  }
  return null;
}
