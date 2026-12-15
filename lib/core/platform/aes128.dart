import 'dart:convert';
import 'dart:typed_data';

/// 纯 Dart 的 **AES-128 加密**（只做加密，不做解密）。
///
/// PC 端 UA 的 `schild` 需要 `aes-128-cbc`，而依赖里只有 `crypto`（MD5/SHA），
/// 这里不额外引入 pointycastle。实现按 FIPS-197，只有 CBC / ECB + PKCS#7 两条路径。
/// 正确性由 `test/aes128_test.dart` 用测试向量锁定。
class Aes128 {
  Aes128._();

  static const List<int> _sbox = <int>[
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
  ];

  static const List<int> _rcon = <int>[
    0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36,
  ];

  /// AES-128 → 11 组轮密钥（176 字节）。
  static Uint8List _expandKey(List<int> key) {
    if (key.length != 16) {
      throw ArgumentError('AES-128 需要 16 字节 key，收到 ${key.length}');
    }
    final Uint8List w = Uint8List(176);
    for (int i = 0; i < 16; i++) {
      w[i] = key[i] & 0xff;
    }
    int bytesGenerated = 16;
    int rconIndex = 0;
    final Uint8List t = Uint8List(4);
    while (bytesGenerated < 176) {
      for (int i = 0; i < 4; i++) {
        t[i] = w[bytesGenerated - 4 + i];
      }
      if (bytesGenerated % 16 == 0) {
        // RotWord
        final int tmp = t[0];
        t[0] = t[1];
        t[1] = t[2];
        t[2] = t[3];
        t[3] = tmp;
        // SubWord
        for (int i = 0; i < 4; i++) {
          t[i] = _sbox[t[i]];
        }
        t[0] ^= _rcon[rconIndex];
        rconIndex++;
      }
      for (int i = 0; i < 4; i++) {
        w[bytesGenerated] = w[bytesGenerated - 16] ^ t[i];
        bytesGenerated++;
      }
    }
    return w;
  }

  static int _xtime(int x) => ((x << 1) ^ (((x >> 7) & 1) * 0x1b)) & 0xff;

  static void _addRoundKey(Uint8List s, Uint8List rk, int offset) {
    for (int i = 0; i < 16; i++) {
      s[i] ^= rk[offset + i];
    }
  }

  static void _subBytes(Uint8List s) {
    for (int i = 0; i < 16; i++) {
      s[i] = _sbox[s[i]];
    }
  }

  static void _shiftRows(Uint8List s) {
    int t = s[1];
    s[1] = s[5]; s[5] = s[9]; s[9] = s[13]; s[13] = t;
    t = s[2]; s[2] = s[10]; s[10] = t;
    t = s[6]; s[6] = s[14]; s[14] = t;
    t = s[15]; s[15] = s[11]; s[11] = s[7]; s[7] = s[3]; s[3] = t;
  }

  static void _mixColumns(Uint8List s) {
    for (int c = 0; c < 16; c += 4) {
      final int a0 = s[c], a1 = s[c + 1], a2 = s[c + 2], a3 = s[c + 3];
      final int all = a0 ^ a1 ^ a2 ^ a3;
      s[c] = a0 ^ all ^ _xtime(a0 ^ a1);
      s[c + 1] = a1 ^ all ^ _xtime(a1 ^ a2);
      s[c + 2] = a2 ^ all ^ _xtime(a2 ^ a3);
      s[c + 3] = a3 ^ all ^ _xtime(a3 ^ a0);
    }
  }

  static void _encryptBlock(Uint8List block, Uint8List roundKeys) {
    _addRoundKey(block, roundKeys, 0);
    for (int round = 1; round <= 9; round++) {
      _subBytes(block);
      _shiftRows(block);
      _mixColumns(block);
      _addRoundKey(block, roundKeys, round * 16);
    }
    _subBytes(block);
    _shiftRows(block);
    _addRoundKey(block, roundKeys, 160);
  }

  /// CBC 加密 + PKCS#7 填充（与 Node `crypto.createCipheriv('aes-128-cbc', …)` 一致）。
  static Uint8List encryptCbc({
    required List<int> key,
    required List<int> iv,
    required List<int> data,
  }) {
    if (iv.length != 16) {
      throw ArgumentError('AES-CBC 需要 16 字节 iv，收到 ${iv.length}');
    }
    final Uint8List roundKeys = _expandKey(key);

    // PKCS#7
    final int padLen = 16 - (data.length % 16);
    final Uint8List padded = Uint8List(data.length + padLen);
    padded.setRange(0, data.length, data);
    for (int i = data.length; i < padded.length; i++) {
      padded[i] = padLen;
    }

    final Uint8List out = Uint8List(padded.length);
    final Uint8List chain = Uint8List.fromList(iv.map((int e) => e & 0xff).toList());
    final Uint8List block = Uint8List(16);
    for (int off = 0; off < padded.length; off += 16) {
      for (int i = 0; i < 16; i++) {
        block[i] = padded[off + i] ^ chain[i];
      }
      _encryptBlock(block, roundKeys);
      out.setRange(off, off + 16, block);
      chain.setRange(0, 16, block);
    }
    return out;
  }

  /// CBC 加密，输出小写 hex（等价于 Node 的 `update(src,'utf8','hex') + final('hex')`）。
  static String encryptCbcHex({
    required List<int> key,
    required List<int> iv,
    required List<int> data,
  }) {
    final Uint8List ct = encryptCbc(key: key, iv: iv, data: data);
    final StringBuffer sb = StringBuffer();
    for (final int b in ct) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  /// ECB 加密 + PKCS#7 填充。
  ///
  /// 学习通原生登录的 `logininfo` 用 `AES/ECB/PKCS5Padding`：明文是
  /// `{"uname":"<账号>","code":"<密码>"}`，key 是 APK 常量 `Keys.KEY_26`。
  static Uint8List encryptEcb({
    required List<int> key,
    required List<int> data,
  }) {
    final Uint8List roundKeys = _expandKey(key);

    final int padLen = 16 - (data.length % 16);
    final Uint8List padded = Uint8List(data.length + padLen);
    padded.setRange(0, data.length, data);
    for (int i = data.length; i < padded.length; i++) {
      padded[i] = padLen;
    }

    final Uint8List out = Uint8List(padded.length);
    final Uint8List block = Uint8List(16);
    for (int off = 0; off < padded.length; off += 16) {
      block.setRange(0, 16, padded, off);
      _encryptBlock(block, roundKeys);
      out.setRange(off, off + 16, block);
    }
    return out;
  }

  /// ECB 加密 + PKCS#7，输出标准 Base64（Android `Base64.NO_WRAP`）。
  static String encryptEcbBase64({
    required List<int> key,
    required List<int> data,
  }) {
    return base64Encode(encryptEcb(key: key, data: data));
  }
}