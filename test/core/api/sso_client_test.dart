import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/sso_client.dart';

void main() {
  test('deviceInfo JSON 字段与 native 一致（18 项）', () {
    final String raw = SsoClient.buildDeviceInfoJson(
      deviceId: '90000000000000000000000000000001',
      appVer: '7.0.6',
      nowMs: 1790000000000,
    );
    final Map<String, Object?> obj = jsonDecode(raw) as Map<String, Object?>;
    expect(obj.keys.length, 18);
    for (final String k in <String>[
      'platform',
      'app_name',
      'app_ver',
      'mediaDrmId',
      'cdtype',
      'os_name',
      'os_ver',
      'os_lang',
      'cpu_ar',
      'resolution',
      'brand',
      'hardware',
      'board',
      'dpi',
      'device_id',
      'oaid',
      'cdid',
      'time_stamp',
    ]) {
      expect(obj.containsKey(k), isTrue, reason: k);
    }
    expect(obj['platform'], 'android');
    expect(obj['device_id'], '90000000000000000000000000000001');
    expect(obj['time_stamp'], 1790000000000);
  });

  test('deviceInfo 加密：每块 128B，块数 = ceil(len/117)', () {
    final String json = SsoClient.buildDeviceInfoJson(
      deviceId: '90000000000000000000000000000001',
    );
    final String data = SsoClient.encryptDeviceInfo(json);
    final List<int> cipher = base64Decode(data);
    expect(cipher.length % 128, 0);
    final int blocks = (utf8.encode(json).length + 116) ~/ 117;
    expect(cipher.length, blocks * 128);
  });

  test('同一 deviceInfo 两次加密结果不同（随机填充）', () {
    final String json = SsoClient.buildDeviceInfoJson(
      deviceId: '90000000000000000000000000000001',
      nowMs: 1790000000000,
    );
    expect(SsoClient.encryptDeviceInfo(json),
        isNot(SsoClient.encryptDeviceInfo(json)));
  });

  test('parseClientId 对脏数据返回 null', () {
    expect(SsoClient.parseClientId(''), isNull);
    expect(SsoClient.parseClientId('not-base64-***'), isNull);
    // 长度不是 128 的倍数
    expect(SsoClient.parseClientId(base64Encode(List<int>.filled(64, 0))), isNull);
    // 长度对但填充不是 00 01
    expect(SsoClient.parseClientId(base64Encode(List<int>.filled(128, 7))), isNull);
  });

  test('SsoLoginResult.ok 只认 credential', () {
    const SsoLoginResult fail = SsoLoginResult(error: 'x');
    expect(fail.ok, isFalse);
    const SsoLoginResult ok = SsoLoginResult(
      credential: SsoCredential(cid: '900', sc: '900', issuedAtMs: 1),
    );
    expect(ok.ok, isTrue);
    expect(ok.credential!.maskedCid, '900');
  });
}
