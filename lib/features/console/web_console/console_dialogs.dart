import 'package:flutter/material.dart';

import 'package:study_app/core/settings/host_config.dart';
import 'package:study_app/core/ui/screen_size_ext.dart';

/// 「桥设置」对话框的输入结果。
class ConsoleBridgeSettings {
  const ConsoleBridgeSettings({required this.ua, required this.cookie});

  final String ua;
  final String cookie;
}

/// 桥设置（单次验证参数：本页 UA / 附加 cookie / 各项开关）。
///
/// 开关直接改 [config]（与原实现一致），文本框内容通过返回值交给调用方。
Future<ConsoleBridgeSettings?> showConsoleBridgeSettingsDialog(
  BuildContext context, {
  required HostConfig config,
  required String currentUa,
}) async {
  final TextEditingController uaController = TextEditingController(text: currentUa);
  final TextEditingController cookieController =
      TextEditingController(text: config.cookie);
  final double dialogWidth = (context.screenSize.width * 0.92).clamp(280.0, 520.0);

  final bool? saved = await showDialog<bool>(
    context: context,
    builder: (BuildContext context) {
      return StatefulBuilder(
        builder: (BuildContext context, StateSetter setInner) {
          return AlertDialog(
            title: const Text('桥设置'),
            content: SizedBox(
              width: dialogWidth,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    TextField(
                      controller: uaController,
                      minLines: 2,
                      maxLines: 3,
                      style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
                      decoration: const InputDecoration(
                        labelText: 'User-Agent（本页覆盖）',
                        helperText: '想按档位切换请用顶栏指纹图标',
                        helperMaxLines: 2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: cookieController,
                      style: const TextStyle(fontSize: 12),
                      decoration: const InputDecoration(
                        labelText: '附加 Cookie（name=value; name2=value2）',
                      ),
                    ),
                    const SizedBox(height: 12),
                    _switchTile(
                      '伪装设备环境（env.* 应答真机指纹）',
                      config.fakeDeviceEnv,
                      (bool v) => setInner(() => config.fakeDeviceEnv = v),
                    ),
                    _switchTile(
                      '吞掉切屏/失焦事件（visibilitychange / blur）',
                      config.suppressVisibilityEvents,
                      (bool v) => setInner(() => config.suppressVisibilityEvents = v),
                    ),
                    _switchTile(
                      '解除复制粘贴/右键限制',
                      config.allowCopyPaste,
                      (bool v) => setInner(() => config.allowCopyPaste = v),
                    ),
                    _switchTile(
                      '遮蔽自动化特征（webdriver / devtools 尺寸差）',
                      config.maskAutomation,
                      (bool v) => setInner(() => config.maskAutomation = v),
                    ),
                    _switchTile(
                      '伪造屏幕参数（screen.* / devicePixelRatio）',
                      config.fakeScreenMetrics,
                      (bool v) => setInner(() => config.fakeScreenMetrics = v),
                    ),
                    _switchTile(
                      '未知桥方法直接失败（strict）',
                      config.strictUnknownBridge,
                      (bool v) => setInner(() => config.strictUnknownBridge = v),
                    ),
                  ],
                ),
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('应用并重载'),
              ),
            ],
          );
        },
      );
    },
  );

  final String typedUa = uaController.text.trim();
  final String typedCookie = cookieController.text.trim();
  uaController.dispose();
  cookieController.dispose();
  if (saved != true) return null;
  return ConsoleBridgeSettings(ua: typedUa, cookie: typedCookie);
}

Widget _switchTile(String title, bool value, ValueChanged<bool> onChanged) {
  return SwitchListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    title: Text(title, style: const TextStyle(fontSize: 13)),
    value: value,
    onChanged: onChanged,
  );
}
