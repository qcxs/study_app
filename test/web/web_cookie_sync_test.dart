import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/web/active_web_hosts.dart';
import 'package:study_app/web/web_cookie_sync.dart';
import 'package:study_app/web/web_host.dart';

/// 内存版网页宿主：只实现 cookie 相关能力，用来验证同步策略（不碰真 WebView）。
///
/// 用一个"名字 → 值"的表模拟 cookie store；[duplicateNames] 用来模拟
/// host-only 与父域两份同名 cookie 的旧现场（读回时出现重复项）。
class _FakeWebHost implements WebHost {
  final Map<String, String> store = <String, String>{};
  final Set<String> duplicateNames = <String>{};
  int clearCalls = 0;
  int setCalls = 0;

  @override
  Future<String> readCookies(String url) async {
    final List<String> parts = <String>[];
    for (final MapEntry<String, String> e in store.entries) {
      parts.add('${e.key}=${e.value}');
      if (duplicateNames.contains(e.key)) parts.add('${e.key}=${e.value}');
    }
    return parts.join('; ');
  }

  @override
  Future<void> setCookie(String url, String cookie) async {
    setCalls++;
    for (final String part in cookie.split(';')) {
      final int eq = part.indexOf('=');
      if (eq <= 0) continue;
      store[part.substring(0, eq).trim()] = part.substring(eq + 1).trim();
    }
  }

  @override
  Future<void> clearCookiesForUrls(Iterable<String> urls) async {
    clearCalls++;
    store.clear();
    duplicateNames.clear();
  }

  @override
  Future<void> clearCookies() async {
    clearCalls++;
    store.clear();
  }

  // 其余接口本测试用不到
  @override
  Widget buildView(BuildContext context) => const SizedBox.shrink();

  @override
  Future<void> load(String url) async {}

  @override
  Future<void> loadHtml(String html, {String? baseUrl}) async {}

  @override
  Future<void> setUserAgent(String userAgent) async {}

  @override
  Future<void> runJs(String javascript) async {}

  @override
  Future<String> runJsResult(String javascript) async => 'null';

  @override
  Future<void> setInitScript(String javascript) async {}

  @override
  Future<void> reload() async {}

  @override
  Future<void> goBack() async {}

  @override
  Future<bool> canGoBack() async => false;

  @override
  Future<void> goForward() async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  const String url = 'https://mooc1.chaoxing.com/mooc-ans/work/task-list';
  const String active = '_uid=900000001; vc3=new; uf=/x';

  test('isChaoxingHost：只认 chaoxing.com 及子域', () {
    expect(WebCookieSync.isChaoxingHost('chaoxing.com'), isTrue);
    expect(WebCookieSync.isChaoxingHost('mooc1.chaoxing.com'), isTrue);
    expect(WebCookieSync.isChaoxingHost('notchaoxing.com'), isFalse);
    expect(WebCookieSync.isChaoxingHost('chaoxing.com.evil.test'), isFalse);
    expect(WebCookieSync.isChaoxingHost(''), isFalse);
  });

  test('hasDuplicateNames：同名出现两次即判重', () {
    expect(WebCookieSync.hasDuplicateNames('a=1; b=2'), isFalse);
    expect(WebCookieSync.hasDuplicateNames('a=1; b=2; a=1'), isTrue);
    expect(WebCookieSync.hasDuplicateNames(''), isFalse);
  });

  group('sync', () {
    test('空 store：直接把归一化后的 cookie 写进去（不清理）', () async {
      final _FakeWebHost host = _FakeWebHost();
      await WebCookieSync.sync(host, url, '_uid=900000001; vc3=a;  vc3=b ;');
      expect(host.clearCalls, 0);
      expect(host.store['_uid'], '900000001');
      expect(host.store['vc3'], 'b');
    });

    test('同身份：保留页面会话 cookie，只补齐/更新活跃账号字段', () async {
      final _FakeWebHost host = _FakeWebHost()
        ..store.addAll(<String, String>{
          '_uid': '900000001',
          'vc3': 'old',
          'JSESSIONID': 'session-from-page',
        });
      await WebCookieSync.sync(host, url, active);
      expect(host.clearCalls, 0, reason: '同账号不该清掉页面会话');
      expect(host.store['vc3'], 'new');
      expect(host.store['JSESSIONID'], 'session-from-page');
    });

    test('身份不同（换号）：先清超星各域再写新会话', () async {
      final _FakeWebHost host = _FakeWebHost()
        ..store.addAll(<String, String>{'_uid': '900000009', 'vc3': 'old'});
      await WebCookieSync.sync(host, url, active);
      expect(host.clearCalls, 1);
      expect(host.store['_uid'], '900000001');
      expect(host.store.containsKey('vc3'), isTrue);
      expect(host.store.length, 3, reason: '只剩新会话字段');
    });

    test('旧现场存在同名重复项：清一次再写一份', () async {
      final _FakeWebHost host = _FakeWebHost()
        ..store.addAll(<String, String>{'_uid': '900000001', 'vc3': 'old'})
        ..duplicateNames.addAll(<String>{'_uid', 'vc3'});
      await WebCookieSync.sync(host, url, active);
      expect(host.clearCalls, 1);
      final String readBack = await host.readCookies(url);
      expect(WebCookieSync.hasDuplicateNames(readBack), isFalse);
    });

    test('未登录但页面残留带 _uid 的旧会话 → 清掉', () async {
      final _FakeWebHost host = _FakeWebHost()
        ..store.addAll(<String, String>{'_uid': '900000009', 'vc3': 'old'});
      await WebCookieSync.sync(host, url, '');
      expect(host.clearCalls, 1);
      expect(host.store, isEmpty);
      expect(host.setCalls, 0);
    });

    test('未登录且没有旧会话 → 什么都不做', () async {
      final _FakeWebHost host = _FakeWebHost()
        ..store.addAll(<String, String>{'temp': '1'});
      await WebCookieSync.sync(host, url, '');
      expect(host.clearCalls, 0);
      expect(host.store['temp'], '1');
    });

    test('forceClear：即使同身份也先清再写', () async {
      final _FakeWebHost host = _FakeWebHost()
        ..store.addAll(<String, String>{
          '_uid': '900000001',
          'vc3': 'old',
          'JSESSIONID': 'stale',
        });
      await WebCookieSync.sync(host, url, active, forceClear: true);
      expect(host.clearCalls, 1);
      expect(host.store.containsKey('JSESSIONID'), isFalse);
      expect(host.store['vc3'], 'new');
    });

    test('非超星站点：不读不写不清', () async {
      final _FakeWebHost host = _FakeWebHost();
      await WebCookieSync.sync(host, 'https://example.invalid/page', active);
      expect(host.clearCalls, 0);
      expect(host.setCalls, 0);
      expect(host.store, isEmpty);
    });
  });

  group('ActiveWebHosts', () {
    setUp(ActiveWebHosts.debugClear);
    tearDown(ActiveWebHosts.debugClear);

    test('多页叠加：pop 顶层后底层宿主仍是当前', () {
      final _FakeWebHost a = _FakeWebHost();
      final _FakeWebHost b = _FakeWebHost();
      ActiveWebHosts.add(a);
      ActiveWebHosts.add(b);
      expect(ActiveWebHosts.current, same(b));
      expect(ActiveWebHosts.count, 2);

      ActiveWebHosts.remove(b);
      expect(ActiveWebHosts.current, same(a));
      ActiveWebHosts.remove(a);
      expect(ActiveWebHosts.current, isNull);
    });

    test('重复 add 同一宿主：只保留一份，当前指向它', () {
      final _FakeWebHost a = _FakeWebHost();
      final _FakeWebHost b = _FakeWebHost();
      ActiveWebHosts.add(a);
      ActiveWebHosts.add(b);
      ActiveWebHosts.add(a);
      expect(ActiveWebHosts.count, 2);
      expect(ActiveWebHosts.current, same(a));
    });
  });
}
