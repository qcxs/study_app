import 'dart:convert';
import 'dart:math';

import 'package:study_app/core/platform/aes128.dart';

/// 签到设备码 `deviceCode`（**按账号**保存的设备身份）。
///
/// 服务端用它判断「是不是同一台设备」：同一个签到活动，同一台设备只能签一次。
/// 因此这个值必须**跟随账号**，不能全 App 共用一个，否则多账号签同一活动会被拒。
///
/// 算法来自 7.0.6 反编译（`zu4.smali` 的 `CLIENT_DEVICE_FLAG`）：
///
/// ```text
/// deviceCode = Base64( AES-128-ECB/PKCS5Padding( key = "QrCbNY@MuK1X8HGw",
///                                              plaintext = uniqueId ) )
/// ```
///
/// 真机上的 `uniqueId` 是 16 位 hex（Android ID 形态）；这里默认也生成 16 位 hex。
/// 明文长度 16 → PKCS5 补满整块 → 密文 32 字节 → Base64 44 字符。
class SignDeviceCode {
  SignDeviceCode._();

  /// 反编译常量（`zu4.smali` 的 `I()` 返回的 16 字节 key）。
  static const String aesKey = 'QrCbNY@MuK1X8HGw';

  static final RegExp _hex16 = RegExp(r'^[0-9a-fA-F]{16}$');
  static final RegExp _hex32 = RegExp(r'^[0-9a-fA-F]{32}$');

  /// 用明文种子（设备号）算出最终 deviceCode。
  static String fromSeed(String seed) => Aes128.encryptEcbBase64(
        key: ascii.encode(aesKey),
        data: utf8.encode(seed),
      );

  /// 随机生成一个设备码（16 位 hex 种子 → AES → Base64）。
  static String random() {
    final Random r = Random.secure();
    final StringBuffer sb = StringBuffer();
    for (int i = 0; i < 16; i++) {
      sb.write(r.nextInt(16).toRadixString(16));
    }
    return fromSeed(sb.toString());
  }

  /// 把用户输入规整成最终 Base64；不支持的值返回 `null`。
  ///
  /// 接受三种输入：
  ///   * Base64（解出 16 的整数倍字节，常见 32/48）→ 原样；
  ///   * 16 位 hex（默认的种子形态）→ AES 加密；
  ///   * 32 位 hex（16 字节种子）→ AES 加密。
  static String? normalize(String input) {
    final String raw = input.trim();
    if (raw.isEmpty) return null;
    if (_hex16.hasMatch(raw) || _hex32.hasMatch(raw)) {
      return fromSeed(raw.toLowerCase());
    }
    try {
      final List<int> bytes = base64.decode(base64.normalize(raw));
      if (bytes.isNotEmpty && bytes.length % 16 == 0) {
        return base64.encode(bytes);
      }
    } catch (_) {
      // 不是合法 Base64：下面统一返回 null
    }
    return null;
  }

  /// 是否是合法的 deviceCode（Base64 或可转成 Base64 的种子）。
  static bool isValid(String code) => normalize(code) != null;

  /// 展示用：只露后 12 位，避免设置页整串太长。
  static String masked(String code) {
    final String s = code.trim();
    if (s.length <= 12) return s;
    return '…${s.substring(s.length - 12)}';
  }
}
