import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/settings/app_paths.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/settings/app_store.dart';
import 'package:study_app/features/console/history.dart';

/// Cookie 登录（解析 / 合并注入）与浏览历史的纯数据层回归。
///
/// 用临时目录顶替数据目录，不碰用户 `%APPDATA%`；`cookieWriter` 用假的收集器，
/// 不依赖真实 WebView（真机/真窗口里的行为由端到端测试验证）。
void main() {
  late Directory tmp;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('study_app_cookie_test');
    AppPaths.debugSetDataDir(tmp.path);
    await AppStore.instance.init();
    await AppSettings.instance.load();
  });

  tearDownAll(() {
    AppPaths.debugSetDataDir(null);
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {
      // 忽略
    }
  });

  group('cookie 解析', () {
    test('基本 k=v，多个字段', () {
      final Map<String, String> m = Account.parseCookieHeader('_uid=123; vc3=abc');
      expect(m['_uid'], '123');
      expect(m['vc3'], 'abc');
      expect(m.length, 2);
    });

    test('值里带 = / 引号 / 多余空白', () {
      final Map<String, String> m =
          Account.parseCookieHeader('  token=ab=cd ; ;  uf="/x/y" ');
      expect(m['token'], 'ab=cd');
      expect(m['uf'], '"/x/y"');
      expect(m.length, 2);
    });

    test('垃圾输入 → 空表', () {
      expect(Account.parseCookieHeader(''), isEmpty);
      expect(Account.parseCookieHeader('   '), isEmpty);
      expect(Account.parseCookieHeader(';;;'), isEmpty);
      expect(Account.parseCookieHeader('noequals'), isEmpty);
      expect(Account.parseCookieHeader('=onlyvalue'), isEmpty);
    });
  });

  group('cookie 注入', () {
    setUp(() async {
      Account.cookieWriter = null;
      Account.cookieClearer = null;
      await Account.instance.clear();
    });

    tearDown(() {
      Account.cookieWriter = null;
      Account.cookieClearer = null;
    });

    test('只写一份（父域落盘，不再按 5 个域各写一遍），并回读 uid', () async {
      final List<String> written = <String>[];
      Account.cookieWriter = (String url, String cookie) async {
        written.add('$url|$cookie');
      };

      final int n = await Account.instance.inject('_uid=900000001; vc3=abc');

      expect(n, 2);
      expect(Account.instance.uid, '900000001');
      expect(Account.instance.loggedIn, isTrue);
      expect(written.length, 1, reason: '宿主会按父域写，一份就够');
      expect(
        written.single,
        '${Account.cookieUrls.first}|_uid=900000001; vc3=abc',
      );
    });

    test('再注一次：同名覆盖，其余保留', () async {
      Account.cookieWriter = (String url, String cookie) async {};
      await Account.instance.inject('_uid=1; vc3=keep');
      final int n = await Account.instance.inject('_uid=2; uf=/x');

      expect(n, 2);
      final Map<String, String> merged = Account.parseCookieHeader(Account.instance.cookie);
      expect(merged['_uid'], '2');
      expect(merged['vc3'], 'keep');
      expect(merged['uf'], '/x');
    });

    test('没有 k=v 时不写任何东西', () async {
      final List<String> written = <String>[];
      Account.cookieWriter = (String url, String cookie) async {
        written.add(url);
      };

      expect(await Account.instance.inject(''), 0);
      expect(await Account.instance.inject('   '), 0);
      expect(await Account.instance.inject('nokey'), 0);
      expect(written, isEmpty);
    });

    test('clear 会调用 cookieClearer（清 WebView cookie）', () async {
      int cleared = 0;
      Account.cookieClearer = () async => cleared++;
      Account.cookieWriter = (String url, String cookie) async {};
      await Account.instance.inject('_uid=9');

      await Account.instance.clear();

      expect(cleared, 1);
      expect(Account.instance.cookie, isEmpty);
      expect(Account.instance.loggedIn, isFalse);
    });
  });

  group('浏览历史', () {
    setUp(() async => WebHistory.clear());

    test('记录 + 去重（同 URL 提到最前，标题更新）', () async {
      await WebHistory.record(url: 'https://a.example/1', title: 'A');
      await WebHistory.record(url: 'https://b.example/2', title: 'B');
      await WebHistory.record(url: 'https://a.example/1', title: 'A2');

      final List<WebHistoryEntry> list = WebHistory.all();
      expect(list.length, 2);
      expect(list.first.url, 'https://a.example/1');
      expect(list.first.title, 'A2');
      expect(list.last.url, 'https://b.example/2');
    });

    test('只记 http(s)：内置桥测试页 / about:blank 不记', () async {
      await WebHistory.record(url: kBridgeTestUrlForTest);
      await WebHistory.record(url: 'about:blank');
      await WebHistory.record(url: '');
      expect(WebHistory.all(), isEmpty);
    });

    test('标题为空时用域名兜底', () async {
      await WebHistory.record(url: 'https://i.chaoxing.com/base', title: '');
      expect(WebHistory.all().first.displayTitle, 'i.chaoxing.com');
    });

    test('删除单条与清空', () async {
      await WebHistory.record(url: 'https://a.example/1');
      await WebHistory.record(url: 'https://b.example/2');
      await WebHistory.remove('https://a.example/1');
      expect(WebHistory.all().map((WebHistoryEntry e) => e.url), <String>['https://b.example/2']);

      await WebHistory.clear();
      expect(WebHistory.all(), isEmpty);
    });

    test('⚠ 时间戳变化算同一条（学习通每页都带 ?t=毫秒）', () async {
      // 重复来源示例：i.chaoxing.com/base?t=1797132698874 每开一次换一个 t
      await WebHistory.record(url: 'https://i.chaoxing.com/base?t=1797132614572', title: '个人空间');
      await WebHistory.record(url: 'https://i.chaoxing.com/base?t=1797132698874', title: '个人空间');

      final List<WebHistoryEntry> list = WebHistory.all();
      expect(list.length, 1, reason: '只差时间戳不该留两条');
      expect(list.first.url, 'https://i.chaoxing.com/base?t=1797132698874',
          reason: '留最新的 URL（带上最新 t，打开照旧）');
      expect(list.first.displayUrl, 'https://i.chaoxing.com/base',
          reason: '列表里显示的地址去掉时间戳');
    });

    test('参数顺序不同算同一条；真参数不同是两条', () async {
      await WebHistory.record(url: 'https://a.example/p?x=1&y=2');
      await WebHistory.record(url: 'https://a.example/p?y=2&x=1');
      expect(WebHistory.all().length, 1);

      await WebHistory.record(url: 'https://a.example/p?courseid=1');
      await WebHistory.record(url: 'https://a.example/p?courseid=2');
      expect(WebHistory.all().length, 3, reason: 'courseid 是真参数，不能合并');
    });

    test('dedupeKey：忽略 fragment / 时间戳 / 参数顺序，保留真参数', () {
      String k(String u) => WebHistory.dedupeKey(u);
      expect(k('https://i.chaoxing.com/base?t=1'), 'https://i.chaoxing.com/base');
      expect(k('https://i.chaoxing.com/base?t=2#/x/y'), 'https://i.chaoxing.com/base');
      expect(k('HTTPS://I.ChaoXing.com/base'), 'https://i.chaoxing.com/base');
      expect(k('https://i.chaoxing.com'), 'https://i.chaoxing.com/');
      expect(k('https://i.chaoxing.com/base?_time=1&ts=2&rnd=3&uid=9'),
          'https://i.chaoxing.com/base?uid=9');
      expect(k('https://a.example/p?b=2&a=1'), k('https://a.example/p?a=1&b=2'));
      expect(k('https://a.example:8443/p'), 'https://a.example:8443/p');
    });

    test('最多存 200 条（默认上限，多的先进先出）', () async {
      expect(WebHistory.maxEntries, 200);
      for (int i = 0; i < 205; i++) {
        await WebHistory.record(url: 'https://a.example/p?i=$i', title: '$i');
      }
      final List<WebHistoryEntry> list = WebHistory.all();
      expect(list.length, 200);
      expect(list.first.url, contains('i=204'), reason: '最新在最前');
      expect(list.any((WebHistoryEntry e) => e.url.contains('i=0')), isFalse,
          reason: '最早的 5 条被挤掉');
    });
  });
}

const String kBridgeTestUrlForTest = 'cx://bridge-test';