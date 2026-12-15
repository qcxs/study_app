import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/platform/scan_content.dart';

/// 扫码内容的链接提取（纯函数）。所有 uuid/enc 都是 9 开头合成值。
void main() {
  group('extractUrlFromQr', () {
    test('纯链接原样返回', () {
      const String url = 'https://passport2.chaoxing.com/toauthlogin?uuid=90000000000000000000000000000001&enc=90000000000000000000000000000002';
      expect(extractUrlFromQr(url), url);
    });

    test('包在别的文本/协议里也能抠出来', () {
      expect(
        extractUrlFromQr('cxstudy://open?url=https%3A%2F%2Fa.com%2Fb'),
        isNull,
        reason: 'URL 编码过的不是字面链接，交给页面自己处理',
      );
      expect(
        extractUrlFromQr('扫码结果: https://i.chaoxing.com/base 请打开'),
        'https://i.chaoxing.com/base',
      );
    });

    test('只有 uuid + enc 时拼成登录确认地址', () {
      const String raw = 'uuid=90000000000000000000000000000003&enc=90000000000000000000000000000004';
      expect(
        extractUrlFromQr(raw),
        'https://passport2.chaoxing.com/toauthlogin'
        '?uuid=90000000000000000000000000000003&enc=90000000000000000000000000000004',
      );
    });

    test('签到二维码 / 看不懂的内容返回 null', () {
      expect(extractUrlFromQr('SIGNIN:aid=9000000000000001&source=15&Code=9008'), isNull);
      expect(extractUrlFromQr('hello world'), isNull);
      expect(extractUrlFromQr('   '), isNull);
    });
  });
}
