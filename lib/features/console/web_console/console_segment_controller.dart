import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:study_app/diag/bridge_log.dart';
import 'package:study_app/features/console/web_console/console_format.dart';
import 'package:study_app/web/web_host.dart';

/// 网页控制台的顶栏分段切换（`CLIENT_SEGMENT_CONTROL`，作业 / 考试这类）。
///
/// 有些页面（`mooc-ans/work/task-list`）自己就画了「作业/考试」（`div.top-div`），
/// 这时再画原生控件就会重复显示；所以下发时先问页面一句，自带就不画。
///
/// 状态和 WebView 探测都收在这里，[WebConsoleState] 只负责把变更反映到 UI。
class ConsoleSegmentController {
  ConsoleSegmentController({
    required this.host,
    required this.log,
    required this.onChanged,
  });

  final WebHost host;
  final BridgeLog log;
  final VoidCallback onChanged;

  List<({String title, String option})> _segments =
      const <({String title, String option})>[];
  int _index = 0;
  bool _disposed = false;

  List<({String title, String option})> get segments => _segments;
  int get index => _index;
  bool get isEmpty => _segments.isEmpty;

  /// 清掉上一页的分段状态（新文档开始加载时调用；由调用方在自己的 setState 里刷新 UI）。
  void clear() {
    _segments = const <({String title, String option})>[];
    _index = 0;
  }

  void dispose() {
    _disposed = true;
  }

  /// 处理页面下发的分段控件。
  Future<void> apply(
    List<({String title, String option})> segments,
    int defaultIndex,
  ) async {
    if (_disposed || segments.isEmpty) return;
    final bool pageHasOwn = await _pageHasOwnSegmentSwitch(segments);
    if (_disposed) return;
    if (pageHasOwn) {
      log.add(LogKind.info, 'segment', '页面自带切换，跳过原生控件');
      _segments = const <({String title, String option})>[];
      _index = 0;
      onChanged();
      return;
    }
    _segments = segments;
    _index = defaultIndex.clamp(0, segments.length - 1);
    onChanged();
  }

  /// 页面里是否已经有同一组文字的可见切换条（有就别叠原生控件）。
  Future<bool> _pageHasOwnSegmentSwitch(
    List<({String title, String option})> segments,
  ) async {
    final String titles = jsonEncode(
      <String>[for (final ({String title, String option}) s in segments) s.title],
    );
    final String js = '''
(function (titles) {
  var norm = function (s) { return (s || '').replace(/\\s+/g, '').trim(); };
  var want = titles.map(norm).join('');
  var all = document.querySelectorAll('div,ul,li,span');
  for (var i = 0; i < all.length; i++) {
    var e = all[i];
    if (e.children.length > 8) continue;
    if (norm(e.innerText) !== want) continue;
    var r = e.getBoundingClientRect();
    var cs = getComputedStyle(e);
    if (cs.display === 'none' || cs.visibility === 'hidden') continue;
    if (r.height > 0 && r.height < 80 && r.width < 640) return '1';
  }
  return '0';
})($titles)
''';
    try {
      return unwrapJsString(await host.runJsResult(js)).trim() == '1';
    } catch (_) {
      return false;
    }
  }

  /// 选中某个分段：执行页面给的 option（APK 里就是 `evaluateJavascript(option)`）。
  Future<void> select(int index) async {
    if (_disposed || index < 0 || index >= _segments.length) return;
    _index = index;
    onChanged();
    final String js = _segments[index].option.trim();
    if (js.isEmpty) return;
    try {
      await host.runJs(js);
      log.add(LogKind.info, 'segment', '${_segments[index].title} → $js');
    } catch (e) {
      log.add(LogKind.error, 'segment', '$e');
    }
  }
}
