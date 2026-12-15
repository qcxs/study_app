import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/native_login.dart';
import 'package:study_app/core/api/sso_client.dart';

/// 原生登录的纯逻辑：`logininfo` 加密口径 + SSO 资料字段映射。
///
/// 全部用 9 开头的合成号段；不发起网络请求。
void main() {
  test('logininfo：JSON + AES-ECB/PKCS7 与实测向量一致', () {
    expect(
      NativeLoginClient.buildLoginInfo(username: '900000000', password: 'test123'),
      'Jjf0475qWFiK6y+cg1I9SnRhF1veeU+ODvoAe0O8eABBFHL5fUScAFDE5KLAThLo',
    );
  });

  test('账号或密码为空：直接失败，不发请求', () async {
    final NativeLoginResult noUser = await NativeLoginClient.loginWithPassword(
      username: '  ',
      password: 'x',
      userAgent: 'ua',
    );
    expect(noUser.ok, isFalse);
    expect(noUser.message, contains('账号'));

    final NativeLoginResult noPass = await NativeLoginClient.loginWithPassword(
      username: '900000000',
      password: '',
      userAgent: 'ua',
    );
    expect(noPass.ok, isFalse);
    expect(noPass.message, contains('密码'));
  });

  test('失败文案里的安全验证识别', () {
    expect(NativeLoginClient.looksLikeVerify('请输入验证码'), isTrue);
    expect(NativeLoginClient.looksLikeVerify('短信验证'), isTrue);
    expect(NativeLoginClient.looksLikeVerify('captcha required'), isTrue);
    expect(NativeLoginClient.looksLikeVerify('账号或密码错误'), isFalse);
    expect(NativeLoginClient.looksLikeVerify('验证通过'), isFalse);
  });

  group('loginregister 响应解析', () {
    test('status=true + _uid → 登录成功', () {
      final NativeLoginResult r = NativeLoginClient.parseResponse(
        statusCode: 200,
        body: '{"status":true,"url":"https://sso.chaoxing.com/apis/login/userLogin4Uname.do"}',
        cookies: <String>['JSESSIONID=x', '_uid=900000001', 'vc3=y'],
      );
      expect(r.ok, isTrue);
      expect(r.cookie, contains('_uid=900000001'));
      expect(r.nextUrl, contains('userLogin4Uname'));
    });

    test('webUrl（新设备验证）→ needVerify，不能当成功', () {
      final NativeLoginResult r = NativeLoginClient.parseResponse(
        statusCode: 200,
        body: '{"webUrl":"https://passport2.chaoxing.com/v11/tocheckmessage?uid=900000001&enc=9000","type":1,"status":true}',
        cookies: <String>['JSESSIONID=x', 'route=y'],
      );
      expect(r.ok, isFalse);
      expect(r.needVerify, isTrue);
      expect(r.verifyUrl, contains('tocheckmessage'));
    });

    test('status=true 但没有 _uid → needVerify', () {
      final NativeLoginResult r = NativeLoginClient.parseResponse(
        statusCode: 200,
        body: '{"status":true}',
        cookies: <String>['JSESSIONID=x', 'route=y'],
      );
      expect(r.ok, isFalse);
      expect(r.needVerify, isTrue);
      expect(r.message, contains('_uid'));
    });

    test('status=false + 验证码文案 → needVerify', () {
      final NativeLoginResult r = NativeLoginClient.parseResponse(
        statusCode: 200,
        body: '{"status":false,"mes":"请输入验证码"}',
        cookies: const <String>[],
      );
      expect(r.ok, isFalse);
      expect(r.needVerify, isTrue);
    });

    test('status=false + 密码错误 → 普通失败', () {
      final NativeLoginResult r = NativeLoginClient.parseResponse(
        statusCode: 200,
        body: '{"status":false,"mes":"账号或密码错误"}',
        cookies: const <String>[],
      );
      expect(r.ok, isFalse);
      expect(r.needVerify, isFalse);
    });
  });

  group('SSO 响应里的用户资料', () {
    test('uid 取 puid，personId 取 uid，字段映射正确', () {
      final Map<String, Object?> p = SsoClient.profileFromMessage(<Object?, Object?>{
        'puid': 900000001,
        'uid': 910000001,
        'name': '张老师',
        'nick': '张老师',
        'pic': 'https://photo.chaoxing.com/p/900000001_120',
        'schoolname': '示例大学',
        'uname': '900000001',
        'fid': 920000001,
        'phone': '90000000001',
        'sex': -1,
        'isCertify': 1,
        'unitConfigInfos': <Object?>[],
      });

      expect(p['uid'], '900000001');
      expect(p['personId'], '910000001');
      expect(p['name'], '张老师');
      expect(p['avatar'], contains('/p/900000001_120'));
      expect(p['school'], '示例大学');
      expect(p['uname'], '900000001');
      expect(p['fid'], '920000001');
      expect(p['sex'], -1);
    });

    test('缺字段不抛，空值回空串', () {
      final Map<String, Object?> p =
          SsoClient.profileFromMessage(<Object?, Object?>{});
      expect(p['uid'], '');
      expect(p['name'], '');
      expect(p['avatar'], '');
    });
  });
}
