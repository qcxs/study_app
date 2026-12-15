import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/model/account_entry.dart';
import 'package:study_app/core/settings/app_paths.dart';
import 'package:study_app/core/settings/app_store.dart';
import 'package:study_app/core/sign/sign_device_code.dart';

/// 多账号核心行为：uid 去重、切换、退出、按账号 SSO、落盘恢复。
///
/// 全程用合成号段（9 开头），不碰真实账号；WebView 钩子为空时，
/// `_injectAll` 会走 NativeChannel（测试环境没有插件实现，内部吞异常）。
void main() {
  late Directory tmp;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('study_app_account_test');
    AppPaths.debugSetDataDir(tmp.path);
    await AppStore.instance.init();
  });

  tearDownAll(() {
    AppPaths.debugSetDataDir(null);
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {
      // 忽略
    }
  });

  setUp(() async {
    await Account.instance.debugReset();
  });

  String cookie(String uid, {String name = '', String token = 'a'}) {
    final String uname = name.isEmpty ? '' : '_uname=${Uri.encodeComponent(name)}; ';
    return '_uid=$uid; $uname' 'p_auth_token=$token; vc3=$token';
  }

  test('同 uid 再次登录只更新 cookie，不新增账号', () async {
    await Account.instance.save(cookie('900000001', name: '张老师', token: 'a'));
    expect(Account.instance.accounts, hasLength(1));
    expect(Account.instance.uid, '900000001');
    expect(Account.instance.accounts.single.name, '张老师');

    await Account.instance.save(cookie('900000001', name: '张老师', token: 'b'));
    expect(Account.instance.accounts, hasLength(1), reason: 'uid 去重');
    expect(Account.instance.cookie, contains('p_auth_token=b'));
    expect(Account.instance.accounts.single.cookie, contains('p_auth_token=b'));
  });

  test('cookie 入库前按名去重（同名保留最后一次）', () async {
    await Account.instance.save(
      '_uid=900000001; vc3=a; vc3=b; fid=90001; fid=90001',
    );
    final List<String> names = Account.instance.cookie
        .split(';')
        .map((String s) => s.trim().split('=').first)
        .toList();
    expect(names, <String>['_uid', 'vc3', 'fid']);
    expect(Account.parseCookieHeader(Account.instance.cookie)['vc3'], 'b');
  });

  test('同 uid 再次 save 合并字段：只读回一个域也不冲掉其它字段', () async {
    await Account.instance.save(
      '_uid=900000001; vc3=keep; p_auth_token=t1; sso_t=9001',
    );
    await Account.instance.save('_uid=900000001; vc3=new');
    final Map<String, String> m =
        Account.parseCookieHeader(Account.instance.cookie);
    expect(m['vc3'], 'new');
    expect(m['p_auth_token'], 't1', reason: '未出现在本次读回里的字段要保留');
    expect(m['sso_t'], '9001');
  });

  test('两个账号：切换后 cookie 跟着换', () async {
    await Account.instance.save(cookie('900000001', token: 'a'));
    await Account.instance.save(cookie('900000002', token: 'b'));
    expect(Account.instance.accounts, hasLength(2));
    expect(Account.instance.uid, '900000002');

    final bool ok = await Account.instance.switchTo('900000001');
    expect(ok, isTrue);
    expect(Account.instance.uid, '900000001');
    expect(Account.instance.cookie, contains('p_auth_token=a'));
    expect(Account.instance.activeUid, '900000001');
  });

  test('退出当前账号：删除自己并切到剩下的账号', () async {
    await Account.instance.save(cookie('900000001', token: 'a'));
    await Account.instance.save(cookie('900000002', token: 'b'));

    await Account.instance.logoutCurrent();
    expect(Account.instance.accounts, hasLength(1));
    expect(Account.instance.uid, '900000001');
    expect(Account.instance.loggedIn, isTrue);

    await Account.instance.logoutCurrent();
    expect(Account.instance.accounts, isEmpty);
    expect(Account.instance.loggedIn, isFalse);
    expect(Account.instance.cookie, '');
  });

  test('Cookie 登录：替换会话并按 uid 去重', () async {
    await Account.instance.save(cookie('900000001', token: 'a'));

    final CookieLoginResult same = await Account.instance.loginWithCookie(
      cookie('900000001', name: '张老师', token: 'c'),
    );
    expect(same.ok, isTrue);
    expect(same.added, isFalse);
    expect(Account.instance.accounts, hasLength(1));
    expect(Account.instance.cookie, contains('p_auth_token=c'));

    final CookieLoginResult another = await Account.instance.loginWithCookie(
      cookie('900000002', token: 'd'),
    );
    expect(another.ok, isTrue);
    expect(another.added, isTrue);
    expect(Account.instance.accounts, hasLength(2));
    expect(Account.instance.uid, '900000002');
  });

  test('没有 _uid 的 cookie 不算登录（不建账号）', () async {
    final CookieLoginResult r =
        await Account.instance.loginWithCookie('foo=1; bar=2');
    expect(r.ok, isFalse);
    expect(Account.instance.accounts, isEmpty);
  });

  test('SSO 凭据按账号隔离：切号不会串用', () async {
    await Account.instance.save(cookie('900000001', token: 'a'));
    await Account.instance.setSsoCredential(cid: '900000001cid', sc: '900sc001', atMs: 1);
    expect(Account.instance.hasSsoCredential, isTrue);

    await Account.instance.save(cookie('900000002', token: 'b'));
    expect(Account.instance.hasSsoCredential, isFalse, reason: '新账号没有凭据');

    await Account.instance.switchTo('900000001');
    expect(Account.instance.ssoCid, '900000001cid');

    await Account.instance.switchTo('900000002');
    expect(Account.instance.hasSsoCredential, isFalse);
  });

  test('资料写到当前账号上，切号不串资料', () async {
    await Account.instance.save(cookie('900000001', token: 'a'));
    await Account.instance.updateActiveProfile(
      name: '张老师',
      school: '示例大学',
      avatar: 'https://photo.chaoxing.com/p/900000001_120',
    );

    AccountEntry? a = Account.instance.findByUid('900000001');
    expect(a?.name, '张老师');
    expect(a?.school, '示例大学');

    await Account.instance.save(cookie('900000002', token: 'b'));
    final AccountEntry? b = Account.instance.findByUid('900000002');
    expect(b?.name, isEmpty, reason: '新账号不能继承上一个账号的资料');

    await Account.instance.switchTo('900000001');
    a = Account.instance.activeEntry;
    expect(a?.name, '张老师');
  });

  test('落盘后重新加载：账号列表、活跃账号与 SSO 都在', () async {
    await Account.instance.save(cookie('900000001', name: '张老师', token: 'a'));
    await Account.instance.save(cookie('900000002', token: 'b'));
    await Account.instance.setSsoCredential(cid: '900000002cid', sc: '900sc002', atMs: 2);

    await Account.instance.debugReload();
    expect(Account.instance.accounts, hasLength(2));
    expect(Account.instance.activeUid, '900000002');
    expect(Account.instance.uid, '900000002');
    expect(Account.instance.ssoCid, '900000002cid');
    expect(Account.instance.cookie, contains('p_auth_token=b'));
  });

  test('readWebViewCookie：多域合并，且同名只留一份', () async {
    Account.cookieReader = (String url) async {
      if (url.contains('passport2')) return '_uid=900000001; fid=90001; fid=90002';
      if (url.contains('i.chaoxing')) return 'vc3=900token; p_auth_token=900jwt';
      return '';
    };
    addTearDown(() => Account.cookieReader = null);

    final String merged = await Account.instance.readWebViewCookie();
    expect(merged, contains('_uid=900000001'));
    expect(merged, contains('fid=90002'));
    expect(merged, contains('vc3=900token'));
    expect(merged.split('fid=').length - 1, 1, reason: '同名项不能重复出现');
    expect(Account.instance.cookie, isEmpty, reason: '只读方法不应写会话');
    expect(Account.instance.accounts, isEmpty);
  });

  test('签到设备码：随账号生成、切号各自不同、可改可重新随机', () async {
    await Account.instance.save(cookie('900000001', token: 'a'));
    final String code1 = Account.instance.signDeviceCode;
    expect(code1, isNotEmpty);
    expect(SignDeviceCode.isValid(code1), isTrue);

    await Account.instance.save(cookie('900000002', token: 'b'));
    final String code2 = Account.instance.signDeviceCode;
    expect(code2, isNotEmpty);
    expect(code2, isNot(code1), reason: '不同账号必须不同设备码');

    await Account.instance.switchTo('900000001');
    expect(Account.instance.signDeviceCode, code1, reason: '切号要带出各自的码');

    expect(await Account.instance.setSignDeviceCode('not-a-code'), isFalse);
    expect(await Account.instance.setSignDeviceCode('9f0e1d2c3b4a5968'), isTrue);
    expect(
      Account.instance.signDeviceCode,
      '9K+fo6Vi5zsNzSjcwnnv1so+3W2FKfGichnoLiFd2iU=',
    );

    final String regen = await Account.instance.regenerateSignDeviceCode();
    expect(regen, Account.instance.signDeviceCode);
    expect(regen, isNot(code1));
  });

  test('签到设备码落盘：冷启动沿用同一个', () async {
    await Account.instance.save(cookie('900000001', token: 'a'));
    final String code = Account.instance.signDeviceCode;
    await Account.instance.debugReload();
    expect(Account.instance.signDeviceCode, code);
  });

  test('旧数据没有设备码：加载时自动补齐并落盘', () async {
    await AppStore.instance.setAll(<String, Object?>{
      Account.keyList: jsonEncode(<Map<String, Object?>>[
        <String, Object?>{'uid': '900000003', 'cookie': cookie('900000003')},
      ]),
      Account.keyActive: '900000003',
    });

    await Account.instance.debugReload();
    final String code = Account.instance.signDeviceCode;
    expect(code, isNotEmpty, reason: '旧账号要在 load 时补齐');
    expect(SignDeviceCode.isValid(code), isTrue);

    await Account.instance.debugReload();
    expect(Account.instance.signDeviceCode, code, reason: '补齐后要落盘，重载不变');
  });
}
