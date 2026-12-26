part of 'notification_handlers.dart';

// ---------------------------------------------------------------------------
// 能力探测 / 状态
// ---------------------------------------------------------------------------
Future<BridgeReply?> _statusBarHeight(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 桌面窗口没有状态栏；页面拿它做顶部留白，回 0 才不会多出一块。
  ctx.log.add(LogKind.info, 'notification:statusBarHeight', '0');
  return const BridgeReply.ok(<String, Object?>{'height': 0});
}

Future<BridgeReply?> _deviceId(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 与 UA 的 schild / SSO 的 device_id 同源（一个安装实例一个 id）。
  ctx.log.add(LogKind.info, 'notification:deviceId', 'uniqueId');
  return BridgeReply.ok(<String, Object?>{
    'deviceId': AppSettings.instance.uniqueId,
    'result': 1,
  });
}

Future<BridgeReply?> _okResult(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  ctx.log.add(LogKind.info, 'notification:$name', '桌面宿主按「已满足」应答');
  return const BridgeReply.ok(<String, Object?>{'result': 1});
}

Future<BridgeReply?> _statusZero(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 无障碍 / 摇一摇 / 断字 / 极速打卡：桌面壳没有这些能力，如实回 0。
  ctx.log.add(LogKind.info, 'notification:$name', '桌面宿主无此能力（回 0）');
  return const BridgeReply.ok(<String, Object?>{'status': 0, 'result': 0});
}

Future<BridgeReply?> _networkStatus(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  bool connected = false;
  try {
    final List<NetworkInterface> list = await NetworkInterface.list(
      includeLoopback: false,
      type: InternetAddressType.IPv4,
    );
    connected = list.isNotEmpty;
  } catch (_) {
    // 拿不到网卡（沙箱/权限）就按「未知但不阻塞」处理
  }
  ctx.log.add(LogKind.info, 'notification:networkStatus', connected ? 'connected' : 'offline');
  return BridgeReply.ok(<String, Object?>{
    'connected': connected,
    'type': connected ? 'wifi' : 'none',
    'result': connected ? 1 : 0,
  });
}

Future<BridgeReply?> _appConfig(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 灰度开关：回空配置 → 页面取自己的默认值（比乱填字段安全）。
  ctx.log.add(LogKind.info, 'notification:appConfig', '回默认（空）配置');
  return const BridgeReply.ok(<String, Object?>{});
}

Future<BridgeReply?> _webPptLifecycleStatus(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  ctx.log.add(LogKind.info, 'notification:pptLifecycle', 'status=1');
  return const BridgeReply.ok(<String, Object?>{'status': 1});
}

Future<BridgeReply?> _everiskInfoCheck(
  String name,
  Map<String, Object?> payload,
  BridgeContext ctx,
) async {
  // 风控自检：回宿主当前的设备指纹（与 env.device 同一份伪造值）。
  ctx.log.add(LogKind.info, 'notification:everisk', '回设备指纹');
  return BridgeReply.ok(ctx.config.devicePayload());
}
