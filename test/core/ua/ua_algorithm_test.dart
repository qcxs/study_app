import 'package:study_app/core/ua/ua_algorithm.dart';
import 'package:flutter_test/flutter_test.dart';

/// 理论校验：Dart 实现必须与独立实现生成的结果一致；测试向量使用合成 uniqueId（9 开头），结构与真实 UA 同形。
void main() {
  group('schild / UA 生成', () {
    // 合成测试向量：6.7.2 UA 与 schild（uniqueId 已替换为 9 开头合成值）。
    test('6.7.2 / SM-N9006 → a473aa85…', () {
      const UaProfile p = UaProfile(
        httpAgent: 'Dalvik/2.1.0 (Linux; U; Android 15; SM-N9006 Build/V417IR)',
        model: 'SM-N9006',
        versionName: '6.7.2',
        versionCode: 10936,
        agentCode: '311',
        uniqueId: '90000000000000000000000000000001',
      );
      expect(UaAlgorithm.schild(UaAlgorithm.buildSuffix(p)),
          'a473aa85a0740e804924d11c794eab93');
      expect(
        UaAlgorithm.build(p),
        'Dalvik/2.1.0 (Linux; U; Android 15; SM-N9006 Build/V417IR) '
        '(schild:a473aa85a0740e804924d11c794eab93) '
        '(device:SM-N9006) Language/zh_CN_#Hans '
        'com.chaoxing.mobile/ChaoXingStudy_3_6.7.2_android_phone_10936_311 '
        '(@Kalimdor)_90000000000000000000000000000001',
      );
    });

    // 合成测试向量：7.0.6 / 2201123C 参数生成（uniqueId 已替换为 9 开头合成值）。
    test('7.0.6 / 2201123C → e0c0f60c…', () {
      const UaProfile p = UaProfile(
        httpAgent: 'Dalvik/2.1.0 (Linux; U; Android 15; 2201123C Build/V417IR)',
        model: '2201123C',
        versionName: '7.0.6',
        versionCode: 10997,
        agentCode: '264',
        uniqueId: '90000000000000000000000000000001',
      );
      expect(UaAlgorithm.schild(UaAlgorithm.buildSuffix(p)),
          'e0c0f60c58d96d28f0454a298dfd54c8');
    });

    // 合成测试向量：Pixel 6 / 7.0.6 / 假 uniqueId（结构与真实 UA 同形）。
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
    test('解析 6.7.2 UA（合成向量）', () {
      final UaFields? f = UaAlgorithm.parse(
        'Dalvik/2.1.0 (Linux; U; Android 15; SM-N9006 Build/V417IR) '
        '(schild:a473aa85a0740e804924d11c794eab93) (device:SM-N9006) '
        'Language/zh_CN_#Hans '
        'com.chaoxing.mobile/ChaoXingStudy_3_6.7.2_android_phone_10936_311 '
        '(@Kalimdor)_90000000000000000000000000000001',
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
        '(schild:e0c0f60c58d96d28f0454a298dfd54c8) (device:2201123C) '
        'Language/zh_CN_#Hans '
        'com.chaoxing.mobile/ChaoXingStudy_3_7.0.6_android_phone_10997_264 '
        '(@Kalimdor)_90000000000000000000000000000001',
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
        '(schild:e0c0f60c58d96d28f0454a298dfd54c8) (device:2201123C) '
        'Language/zh_CN_#Hans '
        'com.chaoxing.mobile/ChaoXingStudy_3_7.0.6_android_phone_10997_264 '
        '(@Kalimdor)_90000000000000000000000000000001';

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