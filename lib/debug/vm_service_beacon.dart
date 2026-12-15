import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:study_app/core/settings/app_paths.dart';
import 'package:study_app/core/platform/native_channel.dart';

/// debug 包把 **Dart VM Service 地址**写到 App 私有目录，便于外部调试工具免 logcat 直接 attach。
///
/// 为什么需要：Android 的 logcat 环形缓冲在 MIUI 上只有 128 KiB~几 MB，
/// App 启动打印的 VM Service 行几十秒就会被刷掉；之后再想 attach 就只能重启 App。
/// 这里在 main() 启动时把 `http://127.0.0.1:<port>/<token>/` 落成文件，
/// 调试工具可用 `adb shell run-as <pkg> cat files/cx_vm_service.txt` 直接读（debug 包才有 run-as），
/// 顺带校验 pid，避免拿到上一次进程的旧地址。
///
/// release 包里什么都不做（没有 VM Service）。
Future<void> writeVmServiceBeacon() async {
  if (!kDebugMode) return;
  try {
    final developer.ServiceProtocolInfo info = await developer.Service.getInfo();
    final Uri? uri = info.serverUri;
    if (uri == null) return;
    final String dir = NativeChannel.supported
        ? await NativeChannel.filesDir()
        : await AppPaths.dataDir();
    if (dir.isEmpty) return;
    final File file = File('$dir${Platform.pathSeparator}cx_vm_service.txt');
    // 三行：地址 / pid / 时间戳（用来判断是不是当前进程）
    file.writeAsStringSync(
      '${uri.toString()}\n$pid\n${DateTime.now().millisecondsSinceEpoch}\n',
      flush: true,
    );
  } catch (e) {
    debugPrint('writeVmServiceBeacon failed: $e');
  }
}
