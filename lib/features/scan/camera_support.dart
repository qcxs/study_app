import 'dart:io';

import 'package:flutter/foundation.dart';

/// 相机能力的平台判定。目标端只有 Android 与 Windows，其余端一律降级。
///
/// * 手机端：扫码走 `mobile_scanner`（实时预览），拍照调系统相机（`image_picker`）；
/// * Windows：`mobile_scanner` 没有桌面后端，扫码/拍照都走应用内相机页
///   （`camera_windows` 抓拍一张，再用纯 Dart 解码，见 `qr_decode.dart`）。
abstract final class CameraSupport {
  static bool get _isMobile =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  static bool get _isWindows => !kIsWeb && Platform.isWindows;

  /// 有没有可用的相机后端（不代表设备一定接了摄像头）。
  static bool get supported => _isMobile || _isWindows;

  /// 拍照是否调系统相机 App（只有 Android 这么做，运行时权限走 `cx/native` 通道）。
  static bool get usesSystemCamera => !kIsWeb && Platform.isAndroid;

  /// 是否用应用内相机页（Windows：预览 + 抓拍；其它未标定平台也用它）。
  static bool get usesInAppCamera => _isWindows;

  /// 支持的后端不存在时给用户看的原因。
  static String get unavailableReason => '当前平台没有相机后端，请改用其它方式';
}
