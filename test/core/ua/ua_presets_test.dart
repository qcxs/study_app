import 'package:flutter_test/flutter_test.dart';
import 'package:study_app/core/ua/ua_algorithm.dart';
import 'package:study_app/core/ua/ua_presets.dart';

/// UA 预设库的行为测试（纯数据，不需要平台通道）。
void main() {
  const String uid = '9000000000000000000000000000000d';

  group('手机档预设', () {
    test('默认预设是 7.0.6 / agentCode 343，且能过官方正则解析', () {
      final UaPreset p = UaPresets.byId(UaPresets.mobileDefaultId);
      final String ua = p.build(uid);

      expect(p.kind, UaKind.mobile);
      expect(ua, contains('(schild:'));
      expect(ua, contains('ChaoXingStudy_3_7.0.6_android_phone_10997_343'));
      expect(ua, contains('_$uid'));

      final UaFields? f = UaAlgorithm.parse(ua);
      expect(f, isNotNull);
      expect(f!.versionName, '7.0.6');
      expect(f.versionCode, '10997');
      expect(f.agentCode, '343');
      // 343 ≥ 340 → 页面要求 native 签名（宿主已实现，需 SSO 换到 cid/sc）
      expect(UaAlgorithm.signatureRequired(ua), isTrue);
    });

    test('schild 随 uniqueId 变化（说明哈希材料带上了它）', () {
      final UaPreset p = UaPresets.byId(UaPresets.mobileDefaultId);
      expect(p.build(uid), isNot(p.build('f' * 32)));
    });

    test('三条手机预设都能被解析，agentCode 各不相同', () {
      final Set<String> codes = <String>{};
      for (final UaPreset p in UaPresets.mobilePresets) {
        final UaFields? f = UaAlgorithm.parse(p.build(uid));
        expect(f, isNotNull, reason: p.id);
        codes.add(f!.agentCode);
      }
      expect(codes.length, greaterThan(1));
    });
  });

  group('PC 档预设', () {
    test('电脑客户端 UA 带 chaoxingExamPc_electron 标记', () {
      final String ua = UaPresets.byId(UaPresets.pcDefaultId).build(uid);
      expect(ua, contains('chaoxingExamPc_electron/7.0.6'));
      expect(ua, isNot(contains('ChaoXingStudy_')));
      // 不是 App 形态 → 页面不会要求 native 签名（也不需要）
      expect(UaAlgorithm.signatureRequired(ua), isFalse);
    });

    test('桌面浏览器 UA 不带任何学习通标记（登录页用）', () {
      final String ua = UaPresets.byId('pc-browser').build(uid);
      expect(ua, UaPresets.pcBrowserUa);
      expect(ua, isNot(contains('chaoxing')));
    });
  });

  group('模式解析（只有手机端 / PC 端两档）', () {
    test('只有两个档位，且各自对应一个「端」', () {
      expect(UaMode.values.length, 2);
      expect(UaMode.mobile.surface, CxSurface.mobile);
      expect(UaMode.pc.surface, CxSurface.pc);
      expect(UaMode.pc.label, 'PC 端');
      expect(UaMode.mobile.label, '手机端');
    });

    test('首次启动的默认档按平台定：测试宿主是 android → 手机端', () {
      // flutter_test 的 defaultTargetPlatform 是 android
      expect(UaPresets.deviceIsDesktop, isFalse);
      expect(UaPresets.defaultMode, UaMode.mobile);
    });

    test('mobile 模式忽略 PC 档的 presetId（回落手机档默认）', () {
      final String ua = UaPresets.resolve(
        mode: UaMode.mobile,
        presetId: UaPresets.pcDefaultId,
        uniqueId: uid,
      );
      expect(ua, contains('_android_phone_'));
    });

    test('pc 模式忽略手机档 presetId（回落 PC 档默认）', () {
      final String ua = UaPresets.resolve(
        mode: UaMode.pc,
        presetId: UaPresets.mobileDefaultId,
        uniqueId: uid,
      );
      expect(ua, UaPresets.pcElectronUa);
    });

    test('页面策略优先于全局设置', () {
      // 全局选了 PC，考试页仍然要手机档
      expect(
        UaPresets.resolveForPolicy(
          policy: UaPolicy.mobile,
          mode: UaMode.pc,
          presetId: '',
          uniqueId: uid,
          followUa: UaPresets.pcElectronUa,
        ),
        contains('_android_phone_'),
      );
      // 登录页固定桌面浏览器 UA
      expect(
        UaPresets.resolveForPolicy(
          policy: UaPolicy.pcBrowser,
          mode: UaMode.mobile,
          presetId: '',
          uniqueId: uid,
          followUa: 'whatever',
        ),
        UaPresets.pcBrowserUa,
      );
      // follow 原样返回
      expect(
        UaPresets.resolveForPolicy(
          policy: UaPolicy.follow,
          mode: UaMode.mobile,
          presetId: '',
          uniqueId: uid,
          followUa: 'followed',
        ),
        'followed',
      );
    });

    test('描述文案包含档位与预设名，供设置页/状态条直接显示', () {
      expect(
        UaPresets.describeMode(mode: UaMode.mobile, presetId: ''),
        contains('手机端'),
      );
      expect(
        UaPresets.describeMode(mode: UaMode.pc, presetId: ''),
        contains('PC 端'),
      );
    });
  });

  test('generateUniqueId 输出 32 位小写 hex', () {
    int counter = 0;
    final String id = UaPresets.generateUniqueId((int max) => counter++ % max);
    expect(id.length, 32);
    expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(id), isTrue);
  });
}