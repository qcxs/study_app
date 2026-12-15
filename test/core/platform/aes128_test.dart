import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/platform/aes128.dart';
import 'package:study_app/core/ua/pc_ua_algorithm.dart';

void main() {
  group('Aes128 CBC', () {
    test('NIST SP800-38A F.2.1 单块向量', () {
      // key / iv / plaintext / ciphertext 全部来自标准文档，用于验证实现本身没错。
      final String hex = Aes128.encryptCbcHex(
        key: _hex('2b7e151628aed2a6abf7158809cf4f3c'),
        iv: _hex('000102030405060708090a0b0c0d0e0f'),
        data: _hex('6bc1bee22e409f96e93d7e117393172a'),
      );
      // 标准里只有 1 块（16 字节），这里补了 PKCS#7 的一整块填充，所以是 32 字节。
      expect(hex.startsWith('7649abac8119b246cee98e9b12e9197d'), isTrue,
          reason: '第一块必须等于标准密文：$hex');
      expect(hex.length, 64, reason: '16 字节明文 + 16 字节填充 = 32 字节密文');
    });

    test('PKCS#7：整块明文会额外补一整块', () {
      final String hex = Aes128.encryptCbcHex(
        key: utf8.encode('0123456789abcdef'),
        iv: utf8.encode('0123456789abcdef'),
        data: List<int>.filled(16, 0x41),
      );
      expect(hex.length, 64);
    });

    test('key/iv 长度不对要抛错', () {
      expect(() => Aes128.encryptCbc(key: List<int>.filled(8, 0), iv: List<int>.filled(16, 0), data: <int>[1]), throwsArgumentError);
      expect(() => Aes128.encryptCbc(key: List<int>.filled(16, 0), iv: List<int>.filled(8, 0), data: <int>[1]), throwsArgumentError);
    });
  });

  group('Aes128 ECB（学习通 logininfo）', () {
    test('AES-128-ECB/PKCS7 与实测向量一致', () {
      final String b64 = Aes128.encryptEcbBase64(
        key: utf8.encode('z4ok6lu^oWp4_AES'),
        data: utf8.encode('{"uname":"900000000","code":"test123"}'),
      );
      // 由 .NET Aes(ECB/PKCS7, key=Keys.KEY_26) 对同一明文算出的期望值。
      expect(b64, 'Jjf0475qWFiK6y+cg1I9SnRhF1veeU+ODvoAe0O8eABBFHL5fUScAFDE5KLAThLo');
    });
  });

  group('PC UA 算法（对照 PC 客户端实测值）', () {
    // 测试向量：用真实客户端 addon 跑出来的结果
    const String devId = '00000000000000000000000000000000';
    const String expectedRaw =
        r'osArch_64 (schild:ipL$TkaiEefy1gTQb5XHrdLN0a@7c^cu) (device:x64) '
        r'Language/zh_CN com.chaoxing.cxstudy/ChaoXingStudy_1000371_1.4.6'
        r'_windows_pc_202612041933_258 (@Kalimdor)_'
        '00000000000000000000000000000000';
    const String expectedAesHex =
        'fca695a3029e5caeaaf2e3cb7d042ff8a38d0530aea88db2fc1d84a1991f338e'
        '60e02d48423afac967616b7810c39a1d5924a82f1b1a0792edf6f9ceee550663'
        '5a4a2f8ab7af1af0515596ae5cd0ddb9ba852e497753727566e39edbc87999e'
        '5f626b68ab03f64ae1714d942791534db95a43403ca059f111ca541e9449f5a91'
        '93f2c49bc79901ef400673bb388c99bbd2c0b3050d18b7cd3c07dc0c5275a038'
        '14e42318f19878b0bf9620ca5f844f8c77376183ba2c1cb8a5fd3faa9865fa38'
        'eceeb5c71f78401f69ec3554dca2b200';
    const String expectedSchild = '20be1957c6ccb18dd7018d2f5497efca';

    test('签名原文（含占位 key）逐字节一致', () {
      final String raw = PcUaAlgorithm.buildRaw(version: '1.4.6', devId: devId);
      expect(raw, expectedRaw);
    });

    test('AES 中间值一致（说明 Dart AES 与 Node crypto 同结果）', () {
      final String hex = Aes128.encryptCbcHex(
        key: utf8.encode(PcUaAlgorithm.aesKey),
        iv: utf8.encode(PcUaAlgorithm.aesIv),
        data: utf8.encode(expectedRaw),
      );
      expect(hex, expectedAesHex);
    });

    test('schild 一致', () {
      expect(PcUaAlgorithm.schildOf(expectedRaw), expectedSchild);
    });

    test('buildTail 只替换占位 key，其余原样', () {
      final String tail = PcUaAlgorithm.buildTail(version: '1.4.6', devId: devId);
      expect(tail, expectedRaw.replaceFirst(PcUaAlgorithm.schildKey, expectedSchild));
      expect(tail.contains(PcUaAlgorithm.schildKey), isFalse);
      expect(tail.contains('(schild:$expectedSchild)'), isTrue);
    });

    test('版本变化会带动 schild（不是固定串）', () {
      final String a = PcUaAlgorithm.buildTail(version: '1.4.6', devId: devId);
      final String b = PcUaAlgorithm.buildTail(version: '9.9.9', devId: devId);
      expect(a, isNot(b));
      expect(PcUaAlgorithm.parseVersion(b), '9.9.9');
    });

    test('buildFull = Electron 前缀 + 签名段', () {
      final String ua = PcUaAlgorithm.buildFull(version: '1.4.6', devId: devId);
      expect(ua.startsWith('Mozilla/5.0 (Windows NT 10.0; Win64; x64)'), isTrue);
      expect(ua.contains('osVersion_'), isTrue);
      expect(ua.endsWith('(@Kalimdor)_$devId'), isTrue);
      expect(PcUaAlgorithm.isPcClientUa(ua), isTrue);
    });

    test('parseVersion 能从真实 UA 里取版本', () {
      const String real =
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) '
          'cxstudy/1.4.6 Chrome/128.0.6613.186 Electron/32.2.0 Safari/537.36 osVersion_10.0.22631 '
          r'osArch_64 (schild:20be1957c6ccb18dd7018d2f5497efca) (device:x64) Language/zh_CN '
          'com.chaoxing.cxstudy/ChaoXingStudy_1000371_1.4.6_windows_pc_202612041933_258 '
          '(@Kalimdor)_00000000000000000000000000000000';
      expect(PcUaAlgorithm.parseVersion(real), '1.4.6');
      expect(PcUaAlgorithm.isPcClientUa(real), isTrue);
    });
  });
}

List<int> _hex(String s) {
  final List<int> out = <int>[];
  for (int i = 0; i + 1 < s.length; i += 2) {
    out.add(int.parse(s.substring(i, i + 2), radix: 16));
  }
  return out;
}