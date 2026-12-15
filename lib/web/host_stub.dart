import 'package:flutter/material.dart';

import 'package:study_app/web/web_host.dart';

/// 非 Windows / 非移动端（含 Web）的占位后端。
class StubWebHost implements WebHost {
  StubWebHost({required this.reason});

  final String reason;

  @override
  Widget buildView(BuildContext context) => ColoredBox(
        color: const Color(0xFFF5F5F5),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.devices_other, size: 48),
                const SizedBox(height: 12),
                Text(reason, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                const Text(
                  'Android / iOS / Windows 下可用；桥接层逻辑与平台无关。',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
      );

  @override
  Future<void> load(String url) async => debugPrint('stub load $url');

  @override
  Future<void> loadHtml(String html, {String? baseUrl}) async =>
      debugPrint('stub loadHtml ${html.length}B');

  @override
  Future<void> setUserAgent(String userAgent) async {}

  @override
  Future<void> runJs(String javascript) async {}

  @override
  Future<String> runJsResult(String javascript) async => 'null';

  @override
  Future<void> setInitScript(String javascript) async {}

  @override
  Future<void> reload() async {}

  @override
  Future<void> goBack() async {}

  @override
  Future<bool> canGoBack() async => false;

  @override
  Future<void> goForward() async {}

  @override
  Future<void> setCookie(String url, String cookie) async {}

  @override
  Future<void> clearCookies() async {}

  @override
  Future<void> clearCookiesForUrls(Iterable<String> urls) async {}

  @override
  Future<String> readCookies(String url) async => '';

  @override
  Future<void> dispose() async {}
}