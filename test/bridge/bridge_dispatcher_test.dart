import 'dart:convert';

import 'package:study_app/bridge/bridge_dispatcher.dart';
import 'package:study_app/bridge/bridge_handlers.dart';
import 'package:study_app/core/settings/host_config.dart';
import 'package:study_app/diag/bridge_log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late BridgeDispatcher dispatcher;
  late BridgeLog log;
  late BridgeContext ctx;
  final HostConfig config = HostConfig.defaults();

  setUp(() {
    log = BridgeLog();
    ctx = BridgeContext(
      config: config,
      log: log,
      toast: (String text) {},
      openUrl: (String url) {},
      exitHost: (String message) {},
    );
    dispatcher = BridgeDispatcher(log: log, configProvider: () => config);
    registerBuiltinHandlers(dispatcher);
  });

  Future<Map<String, dynamic>> call(String op,
      [Map<String, dynamic> args = const <String, dynamic>{}]) async {
    final String raw = jsonEncode(<String, Object?>{
      't': 'req',
      'id': 't1',
      'op': op,
      'args': args,
    });
    final String? reply = await dispatcher.handleRaw(raw, ctx);
    expect(reply, isNotNull, reason: '$op 必须有应答');
    return jsonDecode(reply!) as Map<String, dynamic>;
  }

  test('env.device 返回伪造真机指纹', () async {
    final Map<String, dynamic> res = await call('env.device');
    expect(res['ok'], isTrue);
    final Map<String, dynamic> data = res['data'] as Map<String, dynamic>;
    expect(data['model'], '23049RAD8C');
    expect(data['sdkInt'], 33);
    expect(data['isRooted'], isFalse);
  });

  test('androidjsbridge：getFirstImage/getTitle 静态空，postNotification 走通知通道', () async {
    for (final String m in <String>['getFirstImage', 'getTitle']) {
      final Map<String, dynamic> res =
          await call('bridge.androidjsbridge.$m', <String, dynamic>{'args': <String>['x']});
      expect(res['ok'], isTrue);
      expect(res['data'], isNull);
    }
    // 页面自带的 CXJSBridge.js 会直接调这个方法；必须进通知通道，不能当静态 null 吞掉。
    // 回包形态对齐官方：在入参 payload 上补业务字段（这里补 status），而不是自造 ack。
    config.assumeLoggedIn = true;
    final Map<String, dynamic> note = await call(
      'bridge.androidjsbridge.postNotification',
      <String, dynamic>{
        'args': <String>['CLIENT_LOGIN_STATUS', '{"accountKey":"u1"}'],
      },
    );
    expect(note['ok'], isTrue);
    final Map<String, dynamic> data = note['data'] as Map<String, dynamic>;
    expect(data['status'], 1);
    expect(data['accountKey'], 'u1');
  });

  test('未登记的协议回 protocolUnavailable（官方语义，页面自己降级）', () async {
    final Map<String, dynamic> note = await call(
      'bridge.androidjsbridge.postNotification',
      <String, dynamic>{
        'args': <String>['CLIENT_NOT_REGISTERED_YET', '{}'],
      },
    );
    expect(note['ok'], isTrue);
    expect((note['data'] as Map)['protocolUnavailable'], 1);
  });

  test('javaJs.onPasteEvent 返回空串（H5 侧按字符串处理）', () async {
    final Map<String, dynamic> res = await call('bridge.javaJs.onPasteEvent');
    expect(res['data'], '');
  });

  test('javaJs.getScrollTop 返回 0（int 语义）', () async {
    final Map<String, dynamic> res = await call('bridge.javaJs.getScrollTop');
    expect(res['data'], 0);
  });

  test('未知方法默认返回 null 且不抛异常', () async {
    final Map<String, dynamic> res =
        await call('bridge.unknownBridge.someMethod');
    expect(res['ok'], isTrue);
    expect(res['data'], isNull);
  });

  test('strict 模式下未知方法失败', () async {
    config.strictUnknownBridge = true;
    final Map<String, dynamic> res = await call('no.such.op');
    expect(res['ok'], isFalse);
    config.strictUnknownBridge = false;
  });

  test('非 req 报文（log/probe）不产生应答', () async {
    expect(
      await dispatcher.handleRaw('{"t":"probe","name":"visibilitychange"}', ctx),
      isNull,
    );
    expect(await dispatcher.handleRaw('not-json', ctx), isNull);
    expect(log.probeCount, 1);
  });

  test('CLIENT_GET_LAST_USER_LOGINRES 静默不回包（避免 PC 登录页切回账号表单）', () async {
    final String raw = jsonEncode(<String, Object?>{
      't': 'req',
      'id': 't-silent',
      'op': 'bridge.notification',
      'args': <String, Object?>{
        'name': 'CLIENT_GET_LAST_USER_LOGINRES',
        'userInfo': '{}',
      },
    });
    expect(await dispatcher.handleRaw(raw, ctx), isNull);
  });

  test('host.storage 往返', () async {
    await call('host.storage.set', <String, dynamic>{'key': 'k', 'value': 'v'});
    final Map<String, dynamic> res =
        await call('host.storage.get', <String, dynamic>{'key': 'k'});
    expect(res['data'], 'v');
  });

  // 作业/考试页的顶部分段切换：页面发 CLIENT_SEGMENT_CONTROL，宿主画控件，
  // 选中项要在页面里执行对应 option（例：openExamCallBack()）。
  test('CLIENT_SEGMENT_CONTROL：解析 segments / defaultIndex 交给宿主', () async {
    List<({String title, String option})>? seen;
    int? defaultIndex;
    final BridgeContext segCtx = BridgeContext(
      config: config,
      log: log,
      toast: (String text) {},
      openUrl: (String url) {},
      exitHost: (String message) {},
      onSegmentControl:
          (List<({String title, String option})> segments, int index) {
        seen = segments;
        defaultIndex = index;
      },
    );
    final String raw = jsonEncode(<String, Object?>{
      't': 'req',
      'id': 's1',
      'op': 'bridge.androidjsbridge.postNotification',
      'args': <String, Object?>{
        'args': <Object?>[
          'CLIENT_SEGMENT_CONTROL',
          jsonEncode(<String, Object?>{
            'defaultIndex': 0,
            'segments': <Object?>[
              <String, Object?>{'title': '作业', 'option': 'openWorkCallBack();'},
              <String, Object?>{'title': '考试', 'option': 'openExamCallBack()'},
            ],
          }),
        ],
      },
    });
    final String? reply = await dispatcher.handleRaw(raw, segCtx);
    // 分段切换只通知宿主，不回包
    expect(reply, isNull);
    expect(seen, isNotNull);
    expect(
      seen!.map((({String title, String option}) s) => s.title).toList(),
      <String>['作业', '考试'],
    );
    expect(seen!.last.option, 'openExamCallBack()');
    expect(defaultIndex, 0);
  });

  // 能力探测 / 状态类：桌面壳要给出「语义正确」的应答，而不是 protocolUnavailable。
  group('能力探测类协议', () {
    Future<String?> notif(String name) => dispatcher.handleRaw(
          jsonEncode(<String, Object?>{
            't': 'req',
            'id': 'n-$name',
            'op': 'bridge.notification',
            'args': <String, Object?>{'name': name, 'userInfo': '{}'},
          }),
          ctx,
        );

    test('CLIENT_FORCE_ORIENTATION 回 result=1', () async {
      final String? reply = await notif('CLIENT_FORCE_ORIENTATION');
      expect(jsonDecode(reply!)['data']['result'], 1);
    });

    test('CLIENT_STATUS_BAR_HEIGHT 回 height=0（桌面没有状态栏）', () async {
      final String? reply = await notif('CLIENT_STATUS_BAR_HEIGHT');
      expect(jsonDecode(reply!)['data']['height'], 0);
    });

    test('CLIENT_SHAKE_STATUS 回 status=0（没有该能力）', () async {
      final String? reply = await notif('CLIENT_SHAKE_STATUS');
      expect(jsonDecode(reply!)['data']['status'], 0);
    });

    // 名字像"退出"，实际是**设置项**（禁/允侧滑返回）。答题页一加载就发，
    // 曾经误挂到退出处理 → 一进答题页就把自己关掉。
    test('CLIENT_SWIPE_EXIT 只回设置、不关页', () async {
      bool exited = false;
      final BridgeContext swipeCtx = BridgeContext(
        config: config,
        log: log,
        toast: (String text) {},
        openUrl: (String url) {},
        exitHost: (String message) => exited = true,
      );
      final String? reply = await dispatcher.handleRaw(
        jsonEncode(<String, Object?>{
          't': 'req',
          'id': 'swipe',
          'op': 'bridge.notification',
          'args': <String, Object?>{
            'name': 'CLIENT_SWIPE_EXIT',
            'userInfo': '{"forbiddenFlag":1}',
          },
        }),
        swipeCtx,
      );
      expect(exited, isFalse);
      final Map<String, dynamic> data = jsonDecode(reply!)['data'] as Map<String, dynamic>;
      expect(data['forbiddenFlag'], 1);
      expect(data['result'], 1);
    });

    test('CLIENT_BACK_HOME 触发宿主回首页且不回包', () async {
      bool home = false;
      final BridgeContext homeCtx = BridgeContext(
        config: config,
        log: log,
        toast: (String text) {},
        openUrl: (String url) {},
        exitHost: (String message) {},
        goHome: () => home = true,
      );
      final String? reply = await dispatcher.handleRaw(
        jsonEncode(<String, Object?>{
          't': 'req',
          'id': 'home',
          'op': 'bridge.notification',
          'args': <String, Object?>{'name': 'CLIENT_BACK_HOME', 'userInfo': '{}'},
        }),
        homeCtx,
      );
      expect(home, isTrue);
      expect(reply, isNull);
    });
  });

  // 二维码签到：页面 `qiandao()` 调起扫一扫后等 {message, cancelFlag} 回包，
  // 拿到内容才走 sacn_callback（校验 aid == #activeId 后提交 stuSignajax）。
  group('CLIENT_BARCODE_SCANNER', () {
    Future<Map<String, dynamic>?> scan(String? code) async {
      final BridgeContext scanCtx = BridgeContext(
        config: config,
        log: log,
        toast: (String text) {},
        openUrl: (String url) {},
        exitHost: (String message) {},
        readScanCode: () async => code,
      );
      final String raw = jsonEncode(<String, Object?>{
        't': 'req',
        'id': 'b1',
        'op': 'bridge.androidjsbridge.postNotification',
        'args': <String, Object?>{
          'args': <Object?>['CLIENT_BARCODE_SCANNER', '{}'],
        },
      });
      final String? reply = await dispatcher.handleRaw(raw, scanCtx);
      if (reply == null) return null;
      return (jsonDecode(reply) as Map<String, dynamic>)['data']
          as Map<String, dynamic>?;
    }

    test('拿到内容：回 message + cancelFlag=0', () async {
      const String code = 'SIGNIN:aid=9000000001&source=15&Code=1&enc=ABC';
      final Map<String, dynamic>? data = await scan(code);
      expect(data?['message'], code);
      expect(data?['cancelFlag'], 0);
    });

    test('取消：回 cancelFlag=1 让页面自己退出', () async {
      final Map<String, dynamic>? data = await scan(null);
      expect(data?['cancelFlag'], 1);
      expect(data?.containsKey('message'), isFalse);
    });
  });
}