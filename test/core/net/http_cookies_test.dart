import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/net/http_cookies.dart';

void main() {
  group('parseSetCookieValues', () {
    test('多条 Set-Cookie 被合并成一个字符串时也要拆全', () {
      final List<String> values = parseSetCookieValues(<String>[
        'JSESSIONID=abc; Path=/; HttpOnly, '
            'fid=90001; Domain=.chaoxing.com; Expires=Wed, 13-Jan-2027 08:43:43 GMT; Path=/, '
            '_uid=900000001; Path=/',
        'route=xyz; Path=/',
      ]);
      expect(values, contains('JSESSIONID=abc'));
      expect(values, contains('fid=90001'));
      expect(values, contains('_uid=900000001'));
      expect(values, contains('route=xyz'));
      expect(values.length, 4, reason: 'Expires 里的逗号不能被当成 cookie 分隔');
    });

    test('值里可以出现 =（base64/JWT）', () {
      final List<String> values = parseSetCookieValues(<String>[
        'demo_token=abc123456789==; Path=/, demo_cookie=xyz==; Path=/',
      ]);
      expect(values, contains('demo_token=abc123456789=='));
      expect(values, contains('demo_cookie=xyz=='));
    });

    test('空串 / 非法片段跳过，不抛', () {
      expect(parseSetCookieValues(const <String>[]), isEmpty);
      expect(parseSetCookieValues(<String>['', ';', 'no-equals']), isEmpty);
    });
  });
}
