// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:convert';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/sign/sign_location.dart';
import 'package:study_app/diag/bridge_log.dart';
import 'package:study_app/features/console/web_console/console_format.dart';
import 'package:study_app/web/page_advisor.dart';
import 'package:study_app/web/web_host.dart';

/// 页面智能提示控制器。
///
/// 加载完成后按时间补扫（`window.__cxPageAdvice()`）几次，命中规则就在网页顶部
/// 挂一条可关闭的提示；同时负责「从网页读位置」（位置库/位置签到用）。
class ConsoleAdviceController {
  ConsoleAdviceController({
    required WebHost host,
    required BridgeLog log,
    required String Function() currentUrl,
    required String Function() fallbackUrl,
    required String Function() userAgent,
    required bool Function() isMounted,
    required void Function() onChanged,
  })  : _host = host,
        _log = log,
        _currentUrl = currentUrl,
        _fallbackUrl = fallbackUrl,
        _userAgent = userAgent,
        _isMounted = isMounted,
        _onChanged = onChanged;

  final WebHost _host;
  final BridgeLog _log;
  final String Function() _currentUrl;
  final String Function() _fallbackUrl;
  final String Function() _userAgent;
  final bool Function() _isMounted;
  final void Function() _onChanged;

  PageAdvice? _advice;

  /// 用户关掉过的提示（id|url），同一页不再自动弹出。
  final Set<String> _dismissed = <String>{};

  /// 扫描代次：换页后旧定时器自动作废。
  int _generation = 0;

  final List<Timer> _timers = <Timer>[];

  PageAdvice? get advice => _advice;

  String get _url => _currentUrl().isNotEmpty ? _currentUrl() : _fallbackUrl();

  /// 新文档开始加载：上一页的提示作废（调用方负责包在 setState 里）。
  void clearOnLoadStart() {
    _advice = null;
  }

  /// 不依赖 onProgress 的补扫（部分页面进度停在 0.9x）。
  void scheduleScans() {
    for (final Timer t in _timers) {
      t.cancel();
    }
    _timers.clear();
    final int gen = ++_generation;
    for (final int ms in <int>[300, 1200, 2500]) {
      _timers.add(Timer(Duration(milliseconds: ms), () {
        if (gen != _generation) return;
        scan();
      }));
    }
  }

  void dispose() {
    for (final Timer t in _timers) {
      t.cancel();
    }
    _timers.clear();
  }

  /// 从当前网页读位置（结果页的 #latitude/#longitude/#title，或地图 marker）。
  Future<PageLocationData?> readPageLocation() async {
    try {
      final String raw = await _host.runJsResult(
        'window.__cxReadPageLocation ? window.__cxReadPageLocation() : ""',
      );
      final String text = unwrapJsString(raw).trim();
      if (text.isEmpty) return null;
      return PageLocationData.fromJson(jsonDecode(text));
    } catch (e) {
      _log.add(LogKind.warn, 'location.read', '$e');
      return null;
    }
  }

  /// 加载完成后问页面一句：是不是「限制了参与终端 / 环境异常 / 已结束」。
  Future<void> scan() async {
    try {
      final String raw = await _host.runJsResult(
        'window.__cxPageAdvice ? window.__cxPageAdvice() : ""',
      );
      final String text = unwrapJsString(raw).trim();
      if (text.isEmpty || !_isMounted()) return;
      final Object? decoded = jsonDecode(text);
      if (decoded is! Map) return;
      final Map<String, Object?> flags = <String, Object?>{};
      for (final MapEntry<dynamic, dynamic> e in decoded.entries) {
        flags['${e.key}'] = e.value;
      }
      final String url = _url;
      // `_mobilewx_fromMyCourse` 是页面后写的 cookie，可能还没进 Account 的快照；
      // 缺课程上下文时再用本页 WebView 的 cookie 兜一次。
      String cookie = Account.instance.cookie;
      if (!cookie.contains('_mobilewx_fromMyCourse')) {
        try {
          final String fromHost = await _host.readCookies(url);
          if (fromHost.isNotEmpty) cookie = fromHost;
        } catch (_) {
          // 读不到就用账号 cookie
        }
      }
      if (!_isMounted()) return;
      final String ua = _userAgent();
      final String uaSurface =
          (ua.contains('Android') || ua.contains('com.chaoxing.mobile'))
              ? 'mobile'
              : 'pc';
      final PageAdvice? advice = PageAdvisor.analyze(AdviceContext(
        url: url,
        cookie: cookie,
        flags: flags,
        uaSurface: uaSurface,
      ));
      if (!_isMounted()) return;
      if (advice == null) {
        if (_advice != null) {
          _advice = null;
          _onChanged();
        }
        return;
      }
      if (_dismissed.contains(advice.dismissalKey(url))) return;
      if (_advice?.id == advice.id && _advice?.actionUrl == advice.actionUrl) {
        return;
      }
      _log.add(LogKind.info, 'advice', '${advice.id} → ${advice.title}');
      _advice = advice;
      _onChanged();
    } catch (e) {
      _log.add(LogKind.warn, 'advice', '$e');
    }
  }

  /// 用户关掉当前提示：记住（id|url），同一页不再弹。
  void dismiss(PageAdvice advice) {
    _dismissed.add(advice.dismissalKey(_url));
    _advice = null;
    _onChanged();
  }
}
