import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/auth/cookie_codec.dart';

/// Cookie 串归一化的纯函数回归（全部使用 9 开头合成号段）。
void main() {
  group('normalize', () {
    test('同名去重：后出现的值覆盖前面的', () {
      expect(
        CookieCodec.normalize('_uid=900000001; vc3=old; _uid=900000002; vc3=new'),
        '_uid=900000002; vc3=new',
      );
    });

    test('容忍多余分号/空白、值里带 =，丢掉非法片段', () {
      expect(
        CookieCodec.normalize(' ; token=ab=cd ;; bad ; =onlyvalue ; uf="/x/y" ; '),
        'token=ab=cd; uf="/x/y"',
      );
    });

    test('空 / 垃圾输入 → 空串', () {
      expect(CookieCodec.normalize(''), '');
      expect(CookieCodec.normalize('   '), '');
      expect(CookieCodec.normalize(';;;'), '');
      expect(CookieCodec.normalize('noequals'), '');
    });

    test('已归一化的串保持不变（幂等）', () {
      const String s = '_uid=900000001; vc3=abc; uf=%2F';
      expect(CookieCodec.normalize(CookieCodec.normalize(s)), s);
    });
  });

  group('merge', () {
    test('incoming 同名字段覆盖，其余保留', () {
      expect(
        CookieCodec.merge('_uid=1; vc3=keep; uf=/x', '_uid=2; sso_t=9001'),
        '_uid=2; vc3=keep; uf=/x; sso_t=9001',
      );
    });

    test('合并结果天然去重', () {
      final String merged = CookieCodec.merge('a=1; a=2', 'a=3; b=4');
      expect(merged, 'a=3; b=4');
    });
  });
}
