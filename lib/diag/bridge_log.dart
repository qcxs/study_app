import 'package:flutter/foundation.dart';

/// 桥日志级别。
enum LogKind { info, request, reply, probe, warn, error }

class BridgeLogEntry {
  BridgeLogEntry(this.kind, this.title, [this.detail = ''])
      : at = DateTime.now();

  final DateTime at;
  final LogKind kind;
  final String title;
  final String detail;

  String get timeText {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(at.hour)}:${two(at.minute)}:${two(at.second)}';
  }

  String get kindText {
    switch (kind) {
      case LogKind.info:
        return 'INFO';
      case LogKind.request:
        return 'REQ ';
      case LogKind.reply:
        return 'RES ';
      case LogKind.probe:
        return 'PROB';
      case LogKind.warn:
        return 'WARN';
      case LogKind.error:
        return 'ERR ';
    }
  }
}

/// 全局桥日志（内存环形缓冲，最多 800 条）。
class BridgeLog extends ChangeNotifier {
  static const int _capacity = 800;

  final List<BridgeLogEntry> _entries = <BridgeLogEntry>[];
  int _probeCount = 0;
  int _requestCount = 0;
  int _replyCount = 0;
  int _unknownCount = 0;

  List<BridgeLogEntry> get entries => List<BridgeLogEntry>.unmodifiable(_entries);
  int get probeCount => _probeCount;
  int get requestCount => _requestCount;
  int get replyCount => _replyCount;
  int get unknownCount => _unknownCount;

  void add(LogKind kind, String title, [String detail = '']) {
    if (kind == LogKind.probe) _probeCount++;
    if (kind == LogKind.request) _requestCount++;
    if (kind == LogKind.reply) _replyCount++;
    if (kind == LogKind.warn && title.startsWith('unknown')) _unknownCount++;
    _entries.insert(0, BridgeLogEntry(kind, title, detail));
    if (_entries.length > _capacity) _entries.removeLast();
    notifyListeners();
  }

  void clear() {
    _entries.clear();
    _probeCount = 0;
    _requestCount = 0;
    _replyCount = 0;
    _unknownCount = 0;
    notifyListeners();
  }
}