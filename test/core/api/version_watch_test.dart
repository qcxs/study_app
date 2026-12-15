import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/ua/ua_presets.dart';
import 'package:study_app/core/api/version_watch.dart';

/// 真实响应样本
const String _pcBody = '''
{"msg":"获取成功","result":1,"data":{"reason":"Nothing happened",
"onLineVersionInfo":{"showedversion":"1.4.6","isForcedTooltip":0,"needTooltip":0,
"certificate":"{}","downloadurl":"https://x.ananas.chaoxing.com/win/study_x64_1.4.6_202601010000.exe",
"tooltipUrl":"","name":"PC学习通windows64位","message":"解决了一些已知问题","type":"windows",
"apkId":"com.chaoxing.cxstudy.x64windows","version":"1.4.6","downNum":4030569},
"type":"NO_POP","reasonType":"latest",
"currInfo":{"productId":"1000371","systemType":"windows","currentVersion":"1.4.6"}}}
''';

const String _apkBody = '''
{"msg":{"apkInfo_part":{"partLimitNum":1000,"partmessage":"修复已知bug","partversion":"6.7.2001"},
"apkInfo":{"showedversion":"7.0.6",
"downloadurl":"https://x.ananas.chaoxing.com/apk/release/study_7.0.6_90000011.apk",
"apkId":"com.chaoxing.mobile","name":"学习通（市场版）","type":"android","version":"4.3.7",
"isForcedUpdate":0,"downNum":900000020}},"result":1}
''';

void main() {
  group('VersionWatch.check', () {
    test('两条渠道都成功：取对字段', () async {
      final List<Uri> hits = <Uri>[];
      final UaVersionInfo info = await VersionWatch.check(
        pcUa: 'ua',
        nowMs: 1700000000000,
        httpGet: (Uri uri, {Map<String, String>? headers}) async {
          hits.add(uri);
          if (uri.host == 'k.chaoxing.com') {
            expect(headers?['User-Agent'], 'ua');
            return _pcBody;
          }
          return _apkBody;
        },
      );
      expect(info.pcVersion, '1.4.6');
      expect(info.apkVersion, '7.0.6');
      expect(info.pcDownloadUrl, contains('study_x64_1.4.6'));
      expect(info.apkDownloadUrl, contains('study_7.0.6_90000011.apk'));
      expect(info.checkedAt, 1700000000000);
      expect(info.error, isNull);
      expect(info.hasAny, isTrue);
      expect(hits.length, 2);
      expect(hits.first.queryParameters['appMode'], 'cxstudy');
    });

    test('APK 只在 showedversion 缺位时才回落 version', () async {
      const String body = '{"result":1,"msg":{"apkInfo":{"version":"5.1.0"}}}';
      final UaVersionInfo info = await VersionWatch.check(
        pcUa: 'ua',
        httpGet: (Uri uri, {Map<String, String>? headers}) async =>
            uri.host == 'k.chaoxing.com' ? _pcBody : body,
      );
      expect(info.apkVersion, '5.1.0');
    });

    test('PC 接口被拒（result:0）要能报错但不影响 APK', () async {
      const String denied = '{"result":0,"errorMsg":"请求异常，请使用PC学习通[0]"}';
      final UaVersionInfo info = await VersionWatch.check(
        pcUa: 'ua',
        httpGet: (Uri uri, {Map<String, String>? headers}) async =>
            uri.host == 'k.chaoxing.com' ? denied : _apkBody,
      );
      expect(info.pcVersion, isNull);
      expect(info.apkVersion, '7.0.6');
      expect(info.error, contains('请求异常'));
    });

    test('全失败：hasAny=false 且带错误', () async {
      final UaVersionInfo info = await VersionWatch.check(
        pcUa: 'ua',
        httpGet: (Uri uri, {Map<String, String>? headers}) async => null,
      );
      expect(info.hasAny, isFalse);
      expect(info.error, isNotNull);
    });

    test('非法 JSON 不抛异常', () async {
      final UaVersionInfo info = await VersionWatch.check(
        pcUa: 'ua',
        httpGet: (Uri uri, {Map<String, String>? headers}) async => '<html>oops',
      );
      expect(info.hasAny, isFalse);
    });
  });

  group('UaVersionInfo 序列化', () {
    test('round-trip', () {
      const UaVersionInfo a = UaVersionInfo(
        pcVersion: '1.4.6',
        apkVersion: '7.0.6',
        pcDownloadUrl: 'https://x/a.exe',
        apkDownloadUrl: 'https://x/b.apk',
        checkedAt: 123,
        error: null,
      );
      final UaVersionInfo b = UaVersionInfo.decode(a.encode());
      expect(b.pcVersion, a.pcVersion);
      expect(b.apkVersion, a.apkVersion);
      expect(b.checkedAt, a.checkedAt);
      expect(b.toJson(), a.toJson());
    });

    test('脏数据回落 empty', () {
      expect(UaVersionInfo.decode('').hasAny, isFalse);
      expect(UaVersionInfo.decode('{oops').hasAny, isFalse);
      expect(UaVersionInfo.decode('[]').hasAny, isFalse);
      expect(UaVersionInfo.decode(jsonEncode(<String, Object?>{'pcVersion': '  '})).pcVersion,
          isNull);
    });

    test('summary / checkedAtLabel', () {
      const UaVersionInfo a = UaVersionInfo(pcVersion: '1.4.6', apkVersion: '7.0.6');
      expect(a.summary, 'PC 1.4.6 · APK 7.0.6');
      expect(a.checkedAtLabel, '');
      expect(UaVersionInfo.empty.summary, '未检测过');
    });
  });

  group('工具函数', () {
    test('compareVersion', () {
      expect(VersionWatch.compareVersion('1.4.6', '1.4.6'), 0);
      expect(VersionWatch.compareVersion('1.4.6', '1.10.0'), -1);
      expect(VersionWatch.compareVersion('2.0', '1.9.9'), 1);
      expect(VersionWatch.compareVersion('1.4', '1.4.0'), 0);
    });

    test('isStale 按 24 小时判定（一天一次）', () {
      final int now = DateTime.now().millisecondsSinceEpoch;
      expect(VersionWatch.isStale(UaVersionInfo.empty, nowMs: now), isTrue);
      expect(
        VersionWatch.isStale(
          UaVersionInfo(checkedAt: now - const Duration(hours: 1).inMilliseconds),
          nowMs: now,
        ),
        isFalse,
      );
      expect(
        VersionWatch.isStale(
          UaVersionInfo(checkedAt: now - const Duration(hours: 25).inMilliseconds),
          nowMs: now,
        ),
        isTrue,
      );
    });

    test('端点常量与文档一致', () {
      expect(VersionWatch.pcUri().toString(),
          contains('k.chaoxing.com/apis/study/checkVersionInfo'));
      expect(VersionWatch.apkUri().toString(),
          contains('apps.chaoxing.com/apis/apk/apkInfos.jspx?apkid=com.chaoxing.mobile'));
    });
  });

  group('UaPresets 版本注入', () {
    test('PC 客户端档用传入版本算 schild', () {
      final UaPreset p = UaPresets.byId(UaPresets.pcClientId);
      final String ua = p.build('9000000000000000000000000000000d', version: '9.9.9');
      expect(ua.contains('ChaoXingStudy_1000371_9.9.9_'), isTrue);
      expect(ua.contains('(@Kalimdor)_9000000000000000000000000000000d'), isTrue);
    });

    test('手机档用 apkVersion 覆盖 versionName，versionCode/agentCode 不变', () {
      final UaPreset p = UaPresets.byId(UaPresets.mobileDefaultId);
      final String ua = p.build('9000000000000000000000000000000d', version: '7.2.0');
      expect(ua.contains('ChaoXingStudy_3_7.2.0_android_phone_10997_343'), isTrue,
          reason: 'versionCode 必须保持验证过的 10997；agentCode 是构建常量（7.0.6=343）');
    });

    test('resolve 会把 pcVersion / apkVersion 分别喂给对应档', () {
      const String id = '9000000000000000000000000000000d';
      final String pc = UaPresets.resolve(
        mode: UaMode.pc,
        presetId: UaPresets.pcClientId,
        uniqueId: id,
        pcVersion: '1.5.0',
        apkVersion: '7.1.0',
      );
      expect(pc.contains('_1.5.0_windows_pc_'), isTrue);

      final String mobile = UaPresets.resolve(
        mode: UaMode.mobile,
        presetId: UaPresets.mobileDefaultId,
        uniqueId: id,
        pcVersion: '1.5.0',
        apkVersion: '7.1.0',
      );
      expect(mobile.contains('_7.1.0_android_phone_'), isTrue);
    });

    test('不给版本时用预设自带值（向后兼容）', () {
      final UaPreset p = UaPresets.byId(UaPresets.mobileDefaultId);
      expect(p.build('9000000000000000000000000000000d').contains('_7.0.6_'), isTrue);
    });

    test('固定串预设忽略版本参数', () {
      final UaPreset p = UaPresets.byId(UaPresets.pcDefaultId);
      expect(p.build('x', version: '9.9.9'), UaPresets.pcElectronUa);
    });
  });
}