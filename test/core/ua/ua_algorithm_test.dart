import 'package:study_app/core/ua/ua_algorithm.dart';
import 'package:flutter_test/flutter_test.dart';

/// 理论校验：Dart 实现必须与独立实现生成的结果以及真机/浏览器抓到的真实 UA 逐字节一致。
void main() {
  group('schild / UA 生成', () {
    // 测试向量：学习通 6.7.2 的 UA 与 schild。
    test('6.7.2 / SM-N9006 → 8ebf7ac2…', () {
      const UaProfile p = UaProfile(
        httpAgent: 'Dalvik/2.1.0 (Linux; U; Android 15; SM-N9006 Build/V417IR)',
        model: 'SM-N9006',
        versionName: '6.7.2',
        versionCode: 10936,
        agentCode: '311',
        uniqueId: '4d1e02b018074aeb9548573487cee30e',
      );
      expect(UaAlgorithm.schild(UaAlgorithm.buildSuffix(p)),
          '8ebf7ac24680ad4fcc5d9fc5994f42ef');
      expect(
        UaAlgorithm.build(p),
        'Dalvik/2.1.0 (Linux; U; Android 15; SM-N9006 Build/V417IR) '
        '(schild:8ebf7ac24680ad4fcc5d9fc5994f42ef) '
        '(device:SM-N9006) Language/zh_CN_#Hans '
        'com.chaoxing.mobile/ChaoXingStudy_3_6.7.2_android_phone_10936_311 '
        '(@Kalimdor)_4d1e02b018074aeb9548573487cee30e',
      );
    });

    // 测试向量：MuMu(2201123C/Android 15) 参数生成，已通过服务端考试门校验。
    test('7.0.6 / 2201123C → 43df9c8b…', () {
      const UaProfile p = UaProfile(
        httpAgent: 'Dalvik/2.1.0 (Linux; U; Android 15; 2201123C Build/V417IR)',
        model: '2201123C',
        versionName: '7.0.6',
        versionCode: 10997,
        agentCode: '264',
        uniqueId: '4d1e02b018074aeb9548573487cee30e',
      );
      expect(UaAlgorithm.schild(UaAlgorithm.buildSuffix(p)),
          '43df9c8be4c95109c9e99d25eb4254b0');
    });

    // 证据来源：浏览器实际发出、服务端返回完整考试页那次请求的 User-Agent 头。
    test('Pixel 6 / 7.0.6 / 假 uniqueId → e925474a…', () {
      const UaProfile p = UaProfile(
        httpAgent:
            'Dalvik/2.1.0 (Linux; U; Android 14; Pixel 6 Build/UQ1A.240205.004)',
        model: 'Pixel 6',
        versionName: '7.0.6',
        versionCode: 10997,
        agentCode: '264',
        uniqueId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      );
      expect(UaAlgorithm.schild(UaAlgorithm.buildSuffix(p)),
          'e925474a8c1fc6a1e5033668cddab4e0');
    });

    test('4.7.x 老式 UA 没有 schild', () {
      const UaProfile p = UaProfile(
        httpAgent: 'Dalvik/2.1.0 (Linux; U; Android 9; MI 8 Build/PKQ1)',
        model: 'MI 8',
        versionName: '4.7.3.44',
        versionCode: 900000021,
        agentCode: '1',
        uniqueId: 'ffffffffffffffffffffffffffffffff',
        legacy: true,
      );
      final String ua = UaAlgorithm.build(p);
      expect(ua.contains('(schild:'), isFalse);
      expect(ua.contains('(device:'), isFalse);
      expect(ua.contains('ChaoXingStudy_3_4.7.3.44_android_phone_900000021_1'),
          isTrue);
    });
  });

  group('UA 解析（与页面同一正则）', () {
    test('解析真实 6.7.2 UA', () {
      final UaFields? f = UaAlgorithm.parse(
        'Dalvik/2.1.0 (Linux; U; Android 15; SM-N9006 Build/V417IR) '
        '(schild:8ebf7ac24680ad4fcc5d9fc5994f42ef) (device:SM-N9006) '
        'Language/zh_CN_#Hans '
        'com.chaoxing.mobile/ChaoXingStudy_3_6.7.2_android_phone_10936_311 '
        '(@Kalimdor)_4d1e02b018074aeb9548573487cee30e',
      );
      expect(f, isNotNull);
      expect(f!.tag, '3');
      expect(f.versionName, '6.7.2');
      expect(f.platform, 'android');
      expect(f.deviceType, 'phone');
      expect(f.versionCode, '10936');
      expect(f.agentCode, '311');
    });

    test('解析 7.0.6 / 264', () {
      final UaFields? f = UaAlgorithm.parse(
        'Dalvik/2.1.0 (Linux; U; Android 15; 2201123C Build/V417IR) '
        '(schild:43df9c8be4c95109c9e99d25eb4254b0) (device:2201123C) '
        'Language/zh_CN_#Hans '
        'com.chaoxing.mobile/ChaoXingStudy_3_7.0.6_android_phone_10997_264 '
        '(@Kalimdor)_4d1e02b018074aeb9548573487cee30e',
      );
      expect(f!.versionCode, '10997');
      expect(f.agentCode, '264');
    });

    test('桌面浏览器 UA 解析不出客户端字段', () {
      expect(
        UaAlgorithm.parse(
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36'),
        isNull,
      );
    });
  });

  group('签名开关判定（checkClientSignatureSupport 的等价实现）', () {
    const String ua264 =
        'Dalvik/2.1.0 (Linux; U; Android 15; 2201123C Build/V417IR) '
        '(schild:43df9c8be4c95109c9e99d25eb4254b0) (device:2201123C) '
        'Language/zh_CN_#Hans '
        'com.chaoxing.mobile/ChaoXingStudy_3_7.0.6_android_phone_10997_264 '
        '(@Kalimdor)_4d1e02b018074aeb9548573487cee30e';

    test('agentCode 264 < 340 → 不要求签名（普通表单交卷）', () {
      expect(UaAlgorithm.signatureRequired(ua264), isFalse);
    });

    test('agentCode 340/999 → 要求 native 签名', () {
      final String ua340 = ua264.replaceAll('_10997_264', '_10997_340');
      final String ua999 = ua264.replaceAll('_10997_264', '_10997_999');
      expect(UaAlgorithm.signatureRequired(ua340), isTrue);
      expect(UaAlgorithm.signatureRequired(ua999), isTrue);
    });

    test('非客户端 UA / 解析失败 → 不要求签名', () {
      expect(UaAlgorithm.signatureRequired('some random ua'), isFalse);
    });

    test('阈值可换（6.7.x 时代 311 与 315 的差异）', () {
      final String ua311 = ua264.replaceAll('_10997_264', '_10936_311');
      expect(UaAlgorithm.signatureRequired(ua311, signVersion: 315), isFalse);
      expect(UaAlgorithm.signatureRequired(ua311, signVersion: 300), isTrue);
    });
  });
}