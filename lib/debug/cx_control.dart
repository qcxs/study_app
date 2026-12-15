import 'package:flutter/foundation.dart';

import 'package:study_app/debug/cx_control/cx_handler.dart';
import 'package:study_app/debug/cx_control/handlers_app.dart';
import 'package:study_app/debug/cx_control/handlers_courses.dart';
import 'package:study_app/debug/cx_control/handlers_probe.dart';
import 'package:study_app/debug/cx_control/handlers_state.dart';

/// **debug 专用**控制面：把「切 tab / 开页面 / 读状态 / 改设置」注册成 VM service 扩展。
///
/// 为什么需要：`app_eval` 只能求值，拿不到 `BuildContext`，没法驱动导航；
/// 注册成 `ext.cxapp.*` 之后，外部调试工具就能像调 API 一样操作 App：
///
/// ```
/// app_vm_call {"method":"ext.cxapp.state"}
/// app_vm_call {"method":"ext.cxapp.tab","params":{"tab":"设置"}}
/// app_vm_call {"method":"ext.cxapp.open","params":{"url":"https://i.chaoxing.com"}}
/// ```
///
/// 处理器按域拆在 `debug/cx_control/` 下（state / app / courses / probe）；
/// release 构建里 [install] 直接返回（`kDebugMode == false`），扩展不会被注册。
class CxControl {
  CxControl._();

  static bool _installed = false;

  static final List<CxHandlerEntry> _handlers = <CxHandlerEntry>[
    ...cxStateHandlers,
    ...cxAppHandlers,
    ...cxCourseHandlers,
    ...cxProbeHandlers,
  ];

  static void install() {
    if (!kDebugMode || _installed) return;
    _installed = true;
    try {
      for (final CxHandlerEntry h in _handlers) {
        cxRegister(h);
      }
      final String names =
          _handlers.map((CxHandlerEntry h) => h.name).join(',');
      debugPrint('CxControl: 已注册 ext.cxapp.{$names}');
    } catch (e) {
      debugPrint('CxControl.install failed: $e');
    }
  }
}
