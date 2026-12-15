import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/bridge/bridge_dispatcher.dart';
import 'package:study_app/bridge/bridge_handlers.dart';
import 'package:study_app/core/settings/host_config.dart';
import 'package:study_app/diag/bridge_log.dart';

/// 新窗口：`target=_blank` / `window.open` → 宿主里新开一个页面。
///
/// 注入脚本（cx_bridge.js）拦到之后调 `host.openWindow`，这里验 op 的分流：
///   有 openPage 能力 → 压新页面；没有 → 退化成原地跳转；非 http 一律不接。
void main() {
  late BridgeLog log;
  late BridgeDispatcher dispatcher;
  late HostConfig config;

  setUp(() {
    log = BridgeLog();
    config = HostConfig(url: 'https://example.test/', userAgent: 'ua-test');
    dispatcher = BridgeDispatcher(log: log, configProvider: () => config);
    registerBuiltinHandlers(dispatcher);
  });

  BridgeContext makeCtx({
    void Function(String url, String title)? openPage,
    void Function(String url)? openUrl,
  }) {
    return BridgeContext(
      config: config,
      log: log,
      toast: (String text) {},
      openUrl: openUrl ?? (String url) {},
      openPage: openPage,
      exitHost: (String message) {},
    );
  }

  String raw(String op, Map<String, Object?> args) => jsonEncode(<String, Object?>{
        't': 'req',
        'id': 'c1',
        'op': op,
        'args': args,
      });

  test('host.openWindow：有容器能力时压新页面', () async {
    final List<List<String>> opened = <List<String>>[];
    final String? reply = await dispatcher.handleRaw(
      raw('host.openWindow', <String, Object?>{
        'url': 'https://mooc2-ans.chaoxing.com/mooc2-ans/mycourse/stu?courseid=1',
        'title': '课程测试',
      }),
      makeCtx(openPage: (String u, String t) => opened.add(<String>[u, t])),
    );
    expect(opened.length, 1);
    expect(opened.first[0], contains('mooc2-ans'));
    expect(opened.first[1], '课程测试');
    expect(reply, contains('"opened":true'));
  });

  test('host.openWindow：没有新页面能力 → 退化成原地跳转', () async {
    final List<String> opened = <String>[];
    final String? reply = await dispatcher.handleRaw(
      raw('host.openWindow', <String, Object?>{'url': 'https://a.test/x'}),
      makeCtx(openUrl: opened.add),
    );
    expect(opened, <String>['https://a.test/x']);
    expect(reply, contains('"opened":false'));
  });

  test('host.openWindow：非 http(s)（javascript:/intent:）直接丢弃', () async {
    final List<List<String>> opened = <List<String>>[];
    final List<String> fallback = <String>[];
    final String? reply = await dispatcher.handleRaw(
      raw('host.openWindow', <String, Object?>{'url': 'javascript:alert(1)'}),
      makeCtx(
        openPage: (String u, String t) => opened.add(<String>[u, t]),
        openUrl: fallback.add,
      ),
    );
    expect(opened, isEmpty);
    expect(fallback, isEmpty);
    expect(reply, contains('"opened":false'));
  });

  test('host.openWindow：协议相对地址（`//host/…`）补 https 后压新页面', () async {
    final List<List<String>> opened = <List<String>>[];
    final String? reply = await dispatcher.handleRaw(
      raw('host.openWindow', <String, Object?>{
        'url': '//mooc1.chaoxing.com/work/task-list?courseId=1&classId=2',
      }),
      makeCtx(openPage: (String u, String t) => opened.add(<String>[u, t])),
    );
    expect(opened.length, 1);
    expect(opened.first[0],
        'https://mooc1.chaoxing.com/work/task-list?courseId=1&classId=2');
    expect(reply, contains('"opened":true'));
  });

  // 课程首页（widget-course）的任务列表用 `openTeaWork()` 发这条通知，
  // webUrl 是协议相对地址，补不出协议就会「点了没反应」。
  test('CLIENT_OPEN_URL：协议相对 webUrl 补 https 后压新页面', () async {
    final List<List<String>> opened = <List<String>>[];
    final String? reply = await dispatcher.handleRaw(
      raw('bridge.jsBridge.postNotification', <String, Object?>{
        'args': <Object?>[
          'CLIENT_OPEN_URL',
          jsonEncode(<String, Object?>{
            'loadType': '1',
            'webUrl': '//mooc1.chaoxing.com/work/task-list?courseId=1&classId=2',
            'toolbarType': '2',
          }),
        ],
      }),
      makeCtx(openPage: (String u, String t) => opened.add(<String>[u, t])),
    );
    expect(opened.length, 1);
    expect(opened.first[0],
        'https://mooc1.chaoxing.com/work/task-list?courseId=1&classId=2');
    // 只做本地动作的协议不回包（官方也不回；多回一次会让页面误判）
    expect(reply, isNull);
  });

  test('注入配置默认开启 newWindowAsPage', () {
    expect(config.newWindowAsPage, isTrue);
    expect(config.toJsConfig()['newWindowAsPage'], isTrue);
  });
}