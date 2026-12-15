import 'dart:async';

import 'package:flutter/material.dart';

import 'package:study_app/app/study_app.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/settings/app_store.dart';
import 'package:study_app/core/platform/image_cache.dart';
import 'package:study_app/debug/cx_control.dart';
import 'package:study_app/debug/vm_service_beacon.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 设置层先就位：UA 预设/主题模式/桥开关都从这里取，
  // 初始化失败只影响「记住上次选择」，不该阻塞启动。
  try {
    await AppStore.instance.init();
    await AppSettings.instance.load();
  } catch (e) {
    debugPrint('settings init failed: $e');
  }

  // 图片缓存的落点在 App 数据目录（而不是系统临时目录），要先算一次路径。
  // 失败只影响"图存哪儿"，不该阻塞启动（见 core/image_cache.dart）。
  try {
    await CxImageCache.init();
  } catch (e) {
    debugPrint('image cache init failed: $e');
  }

  // 调试专用：注册 ext.cxapp.* 控制面（切 tab / 开页面 / 读状态 / 改设置），release 为空操作。
  CxControl.install();

  // 调试专用：把 VM Service 地址写入 App 私有目录，便于外部调试工具免 logcat 直接 attach。
  unawaited(writeVmServiceBeacon());

  // 版本探测（UA 自动跟随线上最新版）：不阻塞首帧，失败也只影响"版本号是否最新"。
  // 结果落盘，一天只请求一次（见 VersionWatch.staleAfter = 24h）。
  unawaited(() async {
    try {
      await AppSettings.instance.refreshVersions();
    } catch (e) {
      debugPrint('refreshVersions failed: $e');
    }
  }());

  runApp(const StudyApp());
}
