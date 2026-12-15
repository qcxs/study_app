import 'package:flutter/services.dart';

/// 注入脚本来源（assets/bridge/cx_bridge.js）。
class BridgeAssets {
  static const String path = 'assets/bridge/cx_bridge.js';

  static String? _cached;

  static Future<String> load() async {
    final String? cached = _cached;
    if (cached != null) return cached;
    final String js = await rootBundle.loadString(path);
    _cached = js;
    return js;
  }
}