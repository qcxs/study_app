import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/qr_login.dart';

/// 扫码登录的纯解析用例（不联网）：
/// 覆盖 PC 登录页 `refreshQRCode` / `getauthstatus/v2` 的字段语义。
void main() {
  group('parseTicket', () {
    test('正常响应取出 uuid/enc', () {
      final ({String uuid, String enc})? t = QrLoginSession.parseTicket(
        <String, Object?>{
          'uuid': '90000000000000000000000000000001',
          'enc': '90000000000000000000000000000002',
        },
      );
      expect(t, isNotNull);
      expect(t!.uuid, '90000000000000000000000000000001');
      expect(t.enc, '90000000000000000000000000000002');
    });

    test('缺字段或非 JSON 返回 null', () {
      expect(QrLoginSession.parseTicket(null), isNull);
      expect(
        QrLoginSession.parseTicket(<String, Object?>{'uuid': '90000000000000000000000000000001'}),
        isNull,
      );
      expect(
        QrLoginSession.parseTicket(<String, Object?>{'uuid': ' ', 'enc': '90000000000000000000000000000002'}),
        isNull,
      );
    });
  });

  group('parsePoll', () {
    test('type=3 且 status=false 视为等待扫码', () {
      final QrLoginPoll p = QrLoginSession.parsePoll(
        <String, Object?>{'mes': '未登录', 'type': '3', 'status': false},
      );
      expect(p.state, QrLoginState.waiting);
      expect(p.message, '未登录');
      expect(p.terminal, isFalse);
    });

    test('type=4 是已扫码，带昵称与 uid', () {
      final QrLoginPoll p = QrLoginSession.parsePoll(
        <String, Object?>{
          'type': '4',
          'status': false,
          'nickname': '张老师',
          'uid': '900000001',
        },
      );
      expect(p.state, QrLoginState.scanned);
      expect(p.nickname, '张老师');
      expect(p.uid, '900000001');
    });

    test('type=2 失效 / 6 取消 / 7 拒登', () {
      expect(
        QrLoginSession.parsePoll(<String, Object?>{'type': '2'}).state,
        QrLoginState.expired,
      );
      expect(
        QrLoginSession.parsePoll(<String, Object?>{'type': '6'}).state,
        QrLoginState.canceled,
      );
      final QrLoginPoll forbidden = QrLoginSession.parsePoll(
        <String, Object?>{'type': '7', 'mes': '非本单位账号不允许登录'},
      );
      expect(forbidden.state, QrLoginState.forbidden);
      expect(forbidden.message, '非本单位账号不允许登录');
      expect(forbidden.terminal, isTrue);
    });

    test('status=true 是登录成功', () {
      final QrLoginPoll p = QrLoginSession.parsePoll(
        <String, Object?>{'mes': '验证通过', 'status': true},
      );
      expect(p.state, QrLoginState.confirmed);
      expect(p.message, '验证通过');
      expect(p.terminal, isTrue);
    });

    test('status=1 这类字符串也按成功处理', () {
      final QrLoginPoll p = QrLoginSession.parsePoll(
        <String, Object?>{'status': 1},
      );
      expect(p.state, QrLoginState.confirmed);
    });

    test('containTwoFactorLogin=true 走二次验证', () {
      final QrLoginPoll p = QrLoginSession.parsePoll(
        <String, Object?>{
          'status': true,
          'containTwoFactorLogin': true,
          'twoFactorLoginPCUrl': 'https://passport2.chaoxing.com/twofactor',
        },
      );
      expect(p.state, QrLoginState.twoFactor);
      expect(p.twoFactorUrl, 'https://passport2.chaoxing.com/twofactor');
    });

    test('null 视为错误，不会当成等待', () {
      final QrLoginPoll p = QrLoginSession.parsePoll(null);
      expect(p.state, QrLoginState.error);
      expect(p.terminal, isTrue);
    });
  });
}
