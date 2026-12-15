import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:study_app/core/platform/aes128.dart';

/// 学习通 **PC 客户端** 的 UA 算法（Electron 1.4.6）。
///
/// 与手机档（[UaAlgorithm]，`(schild:MD5("(schild:"+salt+")"+suffix))`）同构，
/// 但签名原文是**整条 UA 字符串**，且先过一层 AES：
///
/// ```
/// uaWithKey = 'osArch_<osArch> (schild:<UA_SCHILD_KEY>) (device:<appArch>) Language/<language> '
///             'com.chaoxing.cxstudy/ChaoXingStudy_<appId>_<version>_<os>_pc_<buildTime>_<buildNo> '
///             '(@Kalimdor)_<devId>'
/// hex    = AES128CBC(uaWithKey, KEY, IV) → hex       // utf8 → hex，PKCS#7
/// schild = md5(hex)
/// ua     = uaWithKey.replaceFirst(UA_SCHILD_KEY, schild)
/// ```
///
/// 外层前缀（Electron 默认 UA + `osVersion_<kernel>`）不参与签名，可换；
/// 需要冒充"电脑客户端"时拼上即可（[buildFull]）。
class PcUaAlgorithm {
  PcUaAlgorithm._();

  // ---- 常量：来自 node_modules/@cx/cxcore/dist/main/SessionCookie.js:81-85 ----

  /// 占位 key（原样出现在 uaWithKey 里，最后被 md5 顶替）。
  static const String schildKey = r'ipL$TkaiEefy1gTQb5XHrdLN0a@7c^cu';

  /// AES-128 key（16 字节）。
  static const String aesKey = 'D5vZaFb9XK23Qc1R';

  /// AES-128 iv（16 字节）。
  static const String aesIv = 'U2sHnL1zPfD4rE8C';

  /// 产品 id（服务端据此区分产品线）。
  static const String appId = '1000371';

  /// 构建时间戳 / 构建序号：服务端不解析，只需与模板同形。
  static const String defaultBuildTime = '202612041933';
  static const String defaultBuildNo = '258';

  /// 拼出"签名原文"（含占位 key）。
  static String buildRaw({
    required String version,
    required String devId,
    int osArch = 64,
    String appArch = 'x64',
    String os = 'windows',
    String language = 'zh_CN',
    String buildTime = defaultBuildTime,
    String buildNo = defaultBuildNo,
  }) {
    return 'osArch_$osArch (schild:$schildKey) (device:$appArch) '
        'Language/$language com.chaoxing.cxstudy/ChaoXingStudy_${appId}_$version'
        '_${os}_pc_${buildTime}_$buildNo (@Kalimdor)_$devId';
  }

  /// 算 schild：`md5(hex(AES128CBC(raw)))`。
  static String schildOf(String raw) {
    final String hex = Aes128.encryptCbcHex(
      key: utf8.encode(aesKey),
      iv: utf8.encode(aesIv),
      data: utf8.encode(raw),
    );
    return md5.convert(utf8.encode(hex)).toString();
  }

  /// 生成最终 UA 的"签名段"（不含 Electron 前缀）。
  static String buildTail({
    required String version,
    required String devId,
    int osArch = 64,
    String appArch = 'x64',
    String os = 'windows',
    String language = 'zh_CN',
    String buildTime = defaultBuildTime,
    String buildNo = defaultBuildNo,
  }) {
    final String raw = buildRaw(
      version: version,
      devId: devId,
      osArch: osArch,
      appArch: appArch,
      os: os,
      language: language,
      buildTime: buildTime,
      buildNo: buildNo,
    );
    return raw.replaceFirst(schildKey, schildOf(raw));
  }

  /// Electron 客户端的默认前缀（Chromium 自报的那一段）。
  static const String defaultElectronPrefix =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) cxstudy/1.4.6 Chrome/128.0.6613.186 Electron/32.2.0 '
      'Safari/537.36 osVersion_10.0.22631';

  /// 完整 PC 客户端 UA（前缀 + 签名段）——即真实 PC 客户端上报的那一整串。
  static String buildFull({
    required String version,
    required String devId,
    String electronPrefix = defaultElectronPrefix,
    int osArch = 64,
    String appArch = 'x64',
    String os = 'windows',
    String language = 'zh_CN',
    String buildTime = defaultBuildTime,
    String buildNo = defaultBuildNo,
  }) {
    final String tail = buildTail(
      version: version,
      devId: devId,
      osArch: osArch,
      appArch: appArch,
      os: os,
      language: language,
      buildTime: buildTime,
      buildNo: buildNo,
    );
    return '$electronPrefix $tail';
  }

  /// 从任意 UA 里取版本号（`ChaoXingStudy_<pid>_<ver>_`）。
  static String? parseVersion(String ua) {
    final RegExpMatch? m =
        RegExp(r'ChaoXingStudy_\d+_([0-9][0-9.]*?)_').firstMatch(ua);
    return m?.group(1);
  }

  /// 判断一条 UA 是不是"PC 客户端形态"（有 osArch_/pc_ 段）。
  static bool isPcClientUa(String ua) =>
      ua.contains('(schild:') && ua.contains('_pc_') && ua.contains('(@Kalimdor)');
}