import 'dart:convert';
import 'dart:developer' as developer;

/// 一个 `ext.cxapp.*` 处理器。
typedef CxHandler = Future<developer.ServiceExtensionResponse> Function(
    Map<String, String> params);

/// 一条注册项（名字 + 处理器）。
class CxHandlerEntry {
  const CxHandlerEntry(this.name, this.handler);

  final String name;
  final CxHandler handler;
}

const String cxExtPrefix = 'ext.cxapp.';

/// 注册一条扩展；处理器抛出的异常统一转成 extensionError，外部能看到原因。
void cxRegister(CxHandlerEntry entry) {
  developer.registerExtension(
    '$cxExtPrefix${entry.name}',
    (String method, Map<String, String> params) async {
      try {
        return await entry.handler(params);
      } catch (e) {
        return cxError('$e');
      }
    },
  );
}

/// 回一段 JSON。
developer.ServiceExtensionResponse cxJson(Map<String, Object?> data) =>
    developer.ServiceExtensionResponse.result(jsonEncode(data));

/// 回一条扩展错误。
developer.ServiceExtensionResponse cxError(String message) =>
    developer.ServiceExtensionResponse.error(
      developer.ServiceExtensionResponse.extensionError,
      message,
    );
