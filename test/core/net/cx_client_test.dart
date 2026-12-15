import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/net/cx_client.dart';

void main() {
  const CxClient client = CxClient(referer: 'https://example.test/');
  final Uri uri = Uri.parse('https://example.test/api');

  setUp(() async {
    await AppSettings.instance.load();
  });

  test('未登录直接失败，且不发请求', () async {
    bool called = false;
    final CxResult r = await client.text(
      uri,
      cookie: '',
      get: (Uri u, {String? cookie, Map<String, String>? headers}) async {
        called = true;
        return 'x';
      },
    );
    expect(called, isFalse);
    expect(r.ok, isFalse);
    expect(r.error, contains('未登录'));
    expect(r.errorWith('课程接口没响应'), contains('未登录'));
  });

  test('空响应统一映射成调用方文案', () async {
    final CxResult r = await client.text(
      uri,
      cookie: 'a=1',
      get: (Uri u, {String? cookie, Map<String, String>? headers}) async => '',
    );
    expect(r.ok, isFalse);
    expect(r.errorWith('课程接口没响应'), '课程接口没响应');
  });

  test('headers 默认 APK 档，可追加覆盖', () async {
    String? ua;
    String? referer;
    String? extra;
    final CxResult r = await client.text(
      uri,
      cookie: 'a=1',
      headers: <String, String>{'X-Test': '1'},
      get: (Uri u, {String? cookie, Map<String, String>? headers}) async {
        ua = headers?['User-Agent'];
        referer = headers?['Referer'];
        extra = headers?['X-Test'];
        return '{"ok":true}';
      },
    );
    expect(r.ok, isTrue);
    expect(ua, contains('ChaoXingStudy_'));
    expect(referer, 'https://example.test/');
    expect(extra, '1');
  });

  test('page 跟随 302 的 finalUri 原样带回', () async {
    final ({String? body, Uri finalUri, String? error}) r = await client.page(
      uri,
      cookie: 'a=1',
      get: (Uri u, {String? cookie, Map<String, String>? headers}) async =>
          (body: '<html></html>', finalUri: Uri.parse('https://x.test/y')),
    );
    expect(r.error, isNull);
    expect(r.body, '<html></html>');
    expect(r.finalUri.toString(), 'https://x.test/y');
  });
}
