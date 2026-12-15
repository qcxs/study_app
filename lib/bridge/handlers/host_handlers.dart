import 'package:flutter/services.dart';

import 'package:study_app/bridge/bridge_dispatcher.dart';
import 'package:study_app/bridge/handlers/bridge_support.dart';
import 'package:study_app/bridge/handlers/notification_handlers.dart';
import 'package:study_app/diag/bridge_log.dart';

void registerHostHandlers(BridgeDispatcher d) {
  // ---------- 剪贴板（考试页的「复制题目」、做题记录导出都会调） ----------
  d.register('host.clipboard.set',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    final Object? text = args['text'] ?? args['value'];
    if (text != null) {
      await Clipboard.setData(ClipboardData(text: '$text'));
      ctx.log.add(LogKind.info, 'clipboard.set', '${'$text'.length} 字符');
    }
    return const BridgeReply.ok(null);
  });

  d.register('host.clipboard.get',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
    return BridgeReply.ok(data?.text ?? '');
  });

  // ---------- 宿主能力 ----------
  d.register('host.log',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    ctx.log.add(LogKind.info, 'host.log', args.toString());
    return const BridgeReply.ok(null);
  });

  d.register('host.toast',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    final Object? text = args['text'] ?? args['msg'];
    if (text != null) ctx.toast(text.toString());
    return const BridgeReply.ok(null);
  });

  d.register('host.openUrl',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    final Object? url = args['url'];
    if (url is String && url.isNotEmpty) ctx.openUrl(url);
    return const BridgeReply.ok(null);
  });

  d.register('host.openWindow',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    final Object? url = args['url'];
    final Object? title = args['title'];
    final String u = absoluteUrl(url);
    if (!isWebUrl(u)) {
      return const BridgeReply.ok(<String, Object?>{'opened': false});
    }
    final void Function(String, String)? open = ctx.openPage;
    if (open == null) {
      // 宿主没提供「新页面」能力（例如测试桩）→ 退化成原地跳转
      ctx.openUrl(u);
      return const BridgeReply.ok(<String, Object?>{'opened': false});
    }
    open(u, title is String ? title : '');
    return const BridgeReply.ok(<String, Object?>{'opened': true});
  });

  d.register('host.exit',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    ctx.exitHost('');
    return const BridgeReply.ok(null);
  });

  d.register('host.storage.set',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    final Object? key = args['key'];
    final Object? value = args['value'];
    if (key != null) ctx.kv[key.toString()] = value?.toString() ?? '';
    return const BridgeReply.ok(null);
  });

  d.register('host.storage.get',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    final Object? key = args['key'];
    return BridgeReply.ok(key == null ? null : ctx.kv[key.toString()]);
  });

  // ---------- 通用桥：先查静态表，兜底 null ----------
  d.registerPrefix('bridge.',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    if (staticBridgeReplies.containsKey(op)) {
      return BridgeReply.ok(staticBridgeReplies[op]);
    }
    return const BridgeReply.ok(null);
  });

  // ---------- 真实通知通道（源自解密后的 CXJSBridge.js） ----------
  // 两条入口都要接：
  //   1) 我们的 shim：jsBridge.postNotification → bridge.notification
  //   2) **页面自带的 CXJSBridge.js** 会覆盖 window.jsBridge，安卓分支直接调
  //      `androidjsbridge.postNotification(name, json)` → bridge.androidjsbridge.postNotification
  //      
  // 这里统一收口，并把 name 记进日志，便于对照官方 CLIENT_* 通知表。
  d.register('bridge.notification',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    return handleClientNotification('${args['name'] ?? ''}', args['userInfo'], ctx);
  });

  d.register('bridge.androidjsbridge.postNotification',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    final Object? rawArgs = args['args'];
    final List<dynamic> list =
        rawArgs is List ? rawArgs : const <dynamic>[];
    final String name = list.isNotEmpty ? '${list[0]}' : '';
    final Object? userInfo = list.length > 1 ? list[1] : null;
    return handleClientNotification(name, userInfo, ctx);
  });

  // 有些页面会直接拿我们的 shim 对象调（不经过上两条）。
  d.register('bridge.jsBridge.postNotification',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    final Object? rawArgs = args['args'];
    final List<dynamic> list =
        rawArgs is List ? rawArgs : const <dynamic>[];
    final String name = list.isNotEmpty ? '${list[0]}' : '';
    final Object? userInfo = list.length > 1 ? list[1] : null;
    return handleClientNotification(name, userInfo, ctx);
  });
}
