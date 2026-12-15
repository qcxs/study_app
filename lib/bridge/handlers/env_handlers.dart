import 'package:study_app/bridge/bridge_dispatcher.dart';
import 'package:study_app/bridge/handlers/bridge_support.dart';

void registerEnvHandlers(BridgeDispatcher d) {
  // ---------- 环境 / 设备 ----------
  d.register('env.device',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    return BridgeReply.ok(
      ctx.config.fakeDeviceEnv ? ctx.config.devicePayload() : realDevice(),
    );
  });

  d.register('env.app',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    return BridgeReply.ok(ctx.config.appPayload());
  });

  d.register('env.screen',
      (String op, Map<String, dynamic> args, BridgeContext ctx) async {
    return BridgeReply.ok(<String, Object?>{
      'width': ctx.config.screenWidth,
      'height': ctx.config.screenHeight,
      'dpr': ctx.config.screenDpr,
    });
  });

}
