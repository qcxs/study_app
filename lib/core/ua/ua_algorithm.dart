import 'dart:convert';

import 'package:crypto/crypto.dart';

/// 学习通 UA 算法的 Dart 实现。
///
/// 算法（6.x / 7.x）：
/// ```
/// suffix = " (device:<MODEL>) Language/<locale> <pkg>/ChaoXingStudy_<tag>_<verName>"
///          "_android_phone_<verCode>_<agentCode> (<channel>)_<uniqueId>"
/// buf    = "(schild:" + SALT + ")" + suffix
/// hex    = md5(buf)                       // 32 位小写
/// ua     = httpAgent + " (schild:" + hex + ")" + suffix
/// ```
/// 4.7.x 及更早没有 `(schild:)`，suffix 也没有 ` (device:) Language/..` 前缀。
///
/// 坑：参与哈希的是带 `(schild:` 与 `)` 两个字面量的串，不是 `suffix + SALT`。
class UaAlgorithm {
  UaAlgorithm._();

  /// `libsecuritylib.so` 的 `.rodata`；6.2.3 / 6.7.2 / 7.0.6 完全一致。
  static const String salt = r'ipL$TkeiEmfy1gTXb2XHrdLN0a@7c^vu';

  /// 客户端会用它判断「App 是否支持 native 签名」（`AppUtils.isNewVersionNew(340)`）。
  static const int defaultSignVersion = 340;

  /// 构造 suffix。
  static String buildSuffix(UaProfile p) {
    final String core =
        '${p.packageName}/ChaoXingStudy_${p.tag}_${p.versionName}_android_phone_'
        '${p.versionCode}_${p.agentCode} (${p.channel})_${p.uniqueId}';
    if (p.legacy) return ' $core';
    return ' (device:${p.model}) Language/${p.locale} $core';
  }

  /// 生成 schild（32 位小写 MD5）。
  static String schild(String suffix) {
    final String buf = '(schild:$salt)$suffix';
    return md5.convert(utf8.encode(buf)).toString();
  }

  /// 生成完整 UA。
  static String build(UaProfile p) {
    final String suffix = buildSuffix(p);
    if (p.legacy) return '${p.httpAgent} $suffix'.trim();
    return '${p.httpAgent} (schild:${schild(suffix)})$suffix';
  }

  /// 按官方正则解析 UA（与页面里 `AppUtils.isNewVersionNew` 用的同一个正则）。
  static UaFields? parse(String ua) {
    final RegExp re = RegExp(UaFields.officialPattern);
    final RegExpMatch? m = re.firstMatch(ua);
    if (m == null || m.groupCount < 7) return null;
    final String rest = m.group(5) ?? '';
    final List<String> parts = rest.split('_');
    final String agentCode = parts.length > 1 ? parts[1] : '';
    return UaFields(
      tag: m.group(1) ?? '',
      versionName: m.group(2) ?? '',
      platform: m.group(3) ?? '',
      deviceType: m.group(4) ?? '',
      versionCode: parts.isNotEmpty ? parts[0] : '',
      agentCode: agentCode,
      channel: (m.group(6) ?? '').trim().replaceAll(RegExp(r'^\(|\)$'), ''),
    );
  }

  /// 页面会据此决定走不走 native 签名：
  /// `checkClientSignatureSupport() == 1` ⟺ `appExamClientSign == 'true' && agentCode >= 340`。
  static bool signatureRequired(String ua, {int signVersion = defaultSignVersion}) {
    final UaFields? f = parse(ua);
    if (f == null) return false;
    final int? code = int.tryParse(f.agentCode);
    if (code == null) return false;
    return code >= signVersion;
  }
}

/// UA 的构造参数。
class UaProfile {
  const UaProfile({
    required this.httpAgent,
    required this.model,
    required this.versionName,
    required this.versionCode,
    required this.agentCode,
    this.locale = 'zh_CN_#Hans',
    this.packageName = 'com.chaoxing.mobile',
    this.tag = '3',
    this.channel = '@Kalimdor',
    this.uniqueId = '',
    this.legacy = false,
  });

  final String httpAgent;
  final String model;
  final String locale;
  final String packageName;
  final String tag;
  final String versionName;
  final int versionCode;
  final String agentCode;
  final String channel;
  final String uniqueId;
  final bool legacy;
}

/// UA 里能解析出的字段。
class UaFields {
  const UaFields({
    required this.tag,
    required this.versionName,
    required this.platform,
    required this.deviceType,
    required this.versionCode,
    required this.agentCode,
    required this.channel,
  });

  /// 与 `app.utils2.js` 里 `isNewVersionNew` 完全相同的正则。
  static const String officialPattern =
      r'.*ChaoXingStudy_(\d+)_(\d+[^_]*)_([^_]*)_([^_]*)_([^ ]*)?( \([^)]*\))?.*_.*(-?\d+).*';

  final String tag;
  final String versionName;
  final String platform;
  final String deviceType;
  final String versionCode;
  final String agentCode;
  final String channel;

  Map<String, Object?> toJson() => <String, Object?>{
        'tag': tag,
        'versionName': versionName,
        'platform': platform,
        'deviceType': deviceType,
        'versionCode': versionCode,
        'agentCode': agentCode,
        'channel': channel,
      };
}