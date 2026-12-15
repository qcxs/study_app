import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/sign/sign_device_code.dart';

/// 签到设备码：算法向量与输入规整。
///
/// 向量是**合成值**（按真机同算法算出），不使用任何真实设备号。
void main() {
  group('SignDeviceCode.fromSeed', () {
    test('AES-128-ECB/PKCS5 + Base64（合成向量）', () {
      expect(
        SignDeviceCode.fromSeed('9f0e1d2c3b4a5968'),
        '9K+fo6Vi5zsNzSjcwnnv1so+3W2FKfGichnoLiFd2iU=',
      );
      expect(
        SignDeviceCode.fromSeed('9a8b7c6d5e4f3a2b'),
        'yQbmbany6Pbu3njHAk3+Dso+3W2FKfGichnoLiFd2iU=',
      );
    });

    test('同种子结果稳定（确定性）', () {
      expect(
        SignDeviceCode.fromSeed('9f0e1d2c3b4a5968'),
        SignDeviceCode.fromSeed('9f0e1d2c3b4a5968'),
      );
    });
  });

  group('SignDeviceCode.random', () {
    test('生成 44 字符 Base64，解出 32 字节', () {
      final String code = SignDeviceCode.random();
      expect(code.length, 44);
      expect(code.endsWith('='), isTrue);
      expect(base64.decode(code).length, 32);
      expect(SignDeviceCode.isValid(code), isTrue);
    });

    test('两次生成不相同', () {
      expect(SignDeviceCode.random(), isNot(SignDeviceCode.random()));
    });
  });

  group('SignDeviceCode.normalize', () {
    test('16 位 hex 会转成 AES 后的 Base64', () {
      expect(
        SignDeviceCode.normalize('9f0e1d2c3b4a5968'),
        '9K+fo6Vi5zsNzSjcwnnv1so+3W2FKfGichnoLiFd2iU=',
      );
      expect(
        SignDeviceCode.normalize('  9f0e1d2c3b4a5968  '),
        '9K+fo6Vi5zsNzSjcwnnv1so+3W2FKfGichnoLiFd2iU=',
      );
    });

    test('32 位 hex 也当种子处理（明文 32 字节 → 密文 48 字节）', () {
      final String? out = SignDeviceCode.normalize('00112233445566778899aabbccddeeff');
      expect(out, isNotNull);
      expect(base64.decode(out!).length, 48);
      expect(SignDeviceCode.normalize(out), out, reason: '48 字节 Base64 也要能再次通过');
    });

    test('合法 Base64 原样返回', () {
      const String code = '9K+fo6Vi5zsNzSjcwnnv1so+3W2FKfGichnoLiFd2iU=';
      expect(SignDeviceCode.normalize(code), code);
    });

    test('非法输入返回 null', () {
      expect(SignDeviceCode.normalize(''), isNull);
      expect(SignDeviceCode.normalize('not-a-code'), isNull);
      expect(SignDeviceCode.normalize('abcd'), isNull);
      expect(SignDeviceCode.normalize(base64.encode(<int>[1, 2, 3])), isNull);
    });
  });
}
