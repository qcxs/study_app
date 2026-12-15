import 'package:flutter_test/flutter_test.dart';
import 'package:study_app/bridge/bridge_handlers.dart';
import 'package:study_app/core/auth/account.dart';

/// 桥的「账号事实」：页面读 user.info 决定显示与请求，
/// 固定返回未登录会让有登录态的页面走错分支。
void main() {
  tearDown(() async {
    await Account.instance.clear();
  });

  group('userPayload()', () {
    test('无登录态：安全空值 + loggedIn=false', () {
      final Map<String, Object?> p = userPayload();
      expect(p['uid'], '');
      expect(p['loggedIn'], isFalse);
      expect(p['name'], '');
    });

    test('有 cookie：解析 uid / name（百分号编码）/ fid / token', () async {
      await Account.instance.save(
        '_uid=900000009; _uname=%E5%BC%A0%E4%B8%89; fid=8888; p_auth_token=abc.def',
      );
      final Map<String, Object?> p = userPayload();
      expect(p['uid'], '900000009');
      expect(p['loggedIn'], isTrue);
      expect(p['name'], '张三');
      expect(p['schoolId'], '8888');
      expect(p['token'], 'abc.def');
    });

    test('cookie 里没有 _uid：loggedIn 仍为 false（但其它字段照常给）', () async {
      await Account.instance.save('_uname=guest; fid=1');
      final Map<String, Object?> p = userPayload();
      expect(p['loggedIn'], isFalse);
      expect(p['name'], 'guest');
    });
  });

  test('通知覆盖表：名字合法且不含重复', () {
    expect(kHandledNotifications.isNotEmpty, isTrue);
    expect(kHandledNotifications.toSet().length, kHandledNotifications.length);
    for (final String n in kHandledNotifications) {
      // 官方协议名以 `CLIENT_` 为主，另有少量历史命名（`FAST_PUNCH_STATUS` 等），
      // 统一要求「大写 + 下划线」即可。
      expect(RegExp(r'^[A-Z][A-Z0-9_]+$').hasMatch(n), isTrue, reason: n);
    }
    // 考试最关键的两条必须在
    expect(kHandledNotifications, contains('CLIENT_LOGIN_STATUS'));
    expect(kHandledNotifications, contains('CLIENT_FORM_SIGN'));
  });

  // 设置页展示的清单和派发注册表必须是同一份，漂了就说明有一边忘了改。
  test('kHandledNotifications 与 clientNotificationHandlers 一致', () {
    expect(
      kHandledNotifications.toSet(),
      clientNotificationHandlers.keys.toSet(),
    );
  });
}