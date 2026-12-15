import 'package:study_app/bridge/bridge_dispatcher.dart';
import 'package:study_app/bridge/handlers/env_handlers.dart';
import 'package:study_app/bridge/handlers/host_handlers.dart';
import 'package:study_app/bridge/handlers/sign_handlers.dart';
import 'package:study_app/bridge/handlers/user_handlers.dart';

export 'package:study_app/bridge/handlers/bridge_support.dart'
    show isWebUrl, kHandledNotifications, userPayload;
export 'package:study_app/bridge/handlers/notification_handlers.dart'
    show clientNotificationHandlers;

/// 注册全部内置桥处理器（按域拆在 `handlers/` 下）。
void registerBuiltinHandlers(BridgeDispatcher d) {
  registerEnvHandlers(d);
  registerSignHandlers(d);
  registerUserHandlers(d);
  registerHostHandlers(d);
}
