import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 原生能力通道（Android 侧 `MainActivity` 实现）。
///
/// 为什么需要：WebView 的登录态在 `android.webkit.CookieManager` 里，
/// HttpOnly 的 `_uid/vc3/uf/p_auth_token` JS 读不到，但 CookieManager 能读全。
/// 通道名：`cx/native`
class NativeChannel {
  NativeChannel._();

  static const MethodChannel _ch = MethodChannel('cx/native');

  /// 只有 Android 有实现（Windows 走 WebView2，未接 cookie API）。
  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// 读某个 URL 下的 cookie（含 HttpOnly）。
  static Future<String> readCookie(String url) async {
    if (!supported) return '';
    try {
      return await _ch.invokeMethod<String>('cookieGet', <String, Object?>{'url': url}) ?? '';
    } catch (_) {
      return '';
    }
  }

  /// 把 `k=v; k2=v2` 写回 CookieManager（WebView 立刻可用）。
  static Future<bool> writeCookie(String url, String cookie) async {
    if (!supported || cookie.isEmpty) return false;
    try {
      return await _ch.invokeMethod<bool>('cookieSet', <String, Object?>{
            'url': url,
            'value': cookie,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> flush() async {
    if (!supported) return;
    try {
      await _ch.invokeMethod<void>('cookieFlush');
    } catch (_) {
      // 忽略
    }
  }

  /// 申请相机权限（已授权直接返回 true；否则弹系统对话框）。
  ///
  /// 清单里声明了 `CAMERA`，系统相机 Intent 要求先拿到运行时授权。
  static Future<bool> requestCameraPermission() async {
    if (!supported) return false;
    try {
      return await _ch.invokeMethod<bool>('requestCameraPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// App 私有目录（放 session.json）。
  static Future<String> filesDir() async {
    if (!supported) return '';
    try {
      return await _ch.invokeMethod<String>('filesDir') ?? '';
    } catch (_) {
      return '';
    }
  }
}