import 'dart:convert';

import 'package:study_app/core/settings/app_store.dart';

/// 一条浏览历史。
///
/// 为什么要有它：网页 tab 现在**默认总是打开首页**（`i.chaoxing.com`），
/// 不自动恢复上次停留的页面：回到旧页由用户在「历史」里选择。
class WebHistoryEntry {
  const WebHistoryEntry({
    required this.url,
    required this.title,
    required this.visitedAt,
    this.surface = '',
  });

  final String url;
  final String title;
  final DateTime visitedAt;

  /// 这一页打开时用的端：`mobile`（手机 App UA）/ `pc` / 空（老数据，未知）。
  ///
  /// 只记端不记整条 UA：同一端里换机型/版本属于用户设置，重开时跟当前设置走即可。
  final String surface;

  /// 列表里显示的标题：页面标题优先，没有就用域名。
  String get displayTitle {
    final String t = title.trim();
    if (t.isNotEmpty) return t;
    final Uri? uri = Uri.tryParse(url);
    return uri?.host.isNotEmpty == true ? uri!.host : url;
  }

  /// 列表里显示的地址：去掉时间戳这类易变参数，免得一屏全是 `?t=1797132…`。
  String get displayUrl => WebHistory.dedupeKey(url);

  /// 「3 分钟前 / 2 小时前 / 06-11」——列表里够用即可。
  String get ageText {
    final Duration d = DateTime.now().difference(visitedAt);
    if (d.inMinutes < 1) return '刚刚';
    if (d.inHours < 1) return '${d.inMinutes} 分钟前';
    if (d.inDays < 1) return '${d.inHours} 小时前';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(visitedAt.month)}-${two(visitedAt.day)}';
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'url': url,
        'title': title,
        'at': visitedAt.toIso8601String(),
        if (surface.isNotEmpty) 'surface': surface,
      };

  static WebHistoryEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final Object? url = json['url'];
    if (url is! String || url.isEmpty) return null;
    DateTime at;
    try {
      at = DateTime.parse('${json['at']}');
    } catch (_) {
      at = DateTime.fromMillisecondsSinceEpoch(0);
    }
    return WebHistoryEntry(
      url: url,
      title: (json['title'] as String?) ?? '',
      visitedAt: at,
      surface: (json['surface'] as String?) ?? '',
    );
  }
}

/// 浏览历史的存取（`AppStore` 的 `web.history` 键，JSON 数组）。
///
/// 规则：
///   * 只记 http/https（内置的 `cx://bridge-test` 不记）；
///   * **按「去掉易变参数后的地址」去重** —— 学习通每个页面都带一个
///     `?t=<毫秒时间戳>`（`i.chaoxing.com/base?t=1797132698874`），
///     同一页每打开一次就是一条新记录，历史里全是同一行；
///   * 去重键忽略：fragment、时间戳类参数（见 [volatileParams]）、参数顺序；
///   * 最多 [maxEntries] 条（默认 200），先进先出。
class WebHistory {
  WebHistory._();

  static const String storeKey = 'web.history';

  /// 上限。200 条基本覆盖「翻得到」的范围，再多用户也不会往下翻。
  static const int maxEntries = 200;

  /// 易变参数：每次访问都会重新生成，不代表「另一个页面」。
  ///
  /// 只收时间戳/随机数这类**纯防缓存**参数；像 `id`、`courseid` 这种真参数一律保留。
  static const Set<String> volatileParams = <String>{
    't',
    '_t',
    'ts',
    '_ts',
    'time',
    '_time',
    'timestamp',
    '_timestamp',
    '_dc',
    'nocache',
    '_nocache',
    'rand',
    '_rand',
    'rnd',
    '_rnd',
    'nonce',
    '_nonce',
  };

  static bool isRecordable(String url) =>
      url.startsWith('http://') || url.startsWith('https://');

  /// 去重键：同一个页面的不同「防缓存」变体算同一条。
  ///
  /// ```
  /// https://i.chaoxing.com/base?t=1797132698874
  /// https://i.chaoxing.com/base?t=1797132614572
  /// → 都是 https://i.chaoxing.com/base
  /// ```
  static String dedupeKey(String url) {
    final String raw = url.trim();
    final Uri? uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty) return raw;

    final List<MapEntry<String, String>> kept = <MapEntry<String, String>>[];
    uri.queryParameters.forEach((String k, String v) {
      if (volatileParams.contains(k.toLowerCase())) return;
      kept.add(MapEntry<String, String>(k, v));
    });
    kept.sort((MapEntry<String, String> a, MapEntry<String, String> b) =>
        a.key == b.key ? a.value.compareTo(b.value) : a.key.compareTo(b.key));

    final StringBuffer sb = StringBuffer()
      ..write('${uri.scheme}://${uri.host.toLowerCase()}');
    if (uri.hasPort) sb.write(':${uri.port}');
    sb.write(uri.path.isEmpty ? '/' : uri.path);
    if (kept.isNotEmpty) {
      sb.write('?');
      sb.write(kept.map((MapEntry<String, String> e) => '${e.key}=${e.value}').join('&'));
    }
    return sb.toString();
  }

  /// 全部历史（时间倒序）。读取时按 [dedupeKey] 收敛一次，
  /// 同一页的多条记录会自动合成一条。
  static List<WebHistoryEntry> all() {
    final String raw = AppStore.instance.getString(storeKey, '');
    if (raw.isEmpty) return <WebHistoryEntry>[];
    try {
      final Object? json = jsonDecode(raw);
      if (json is! List) return <WebHistoryEntry>[];
      final List<WebHistoryEntry> list = <WebHistoryEntry>[
        for (final Object? item in json)
          if (WebHistoryEntry.fromJson(item) case final WebHistoryEntry e) e,
      ];
      list.sort((WebHistoryEntry a, WebHistoryEntry b) =>
          b.visitedAt.compareTo(a.visitedAt));
      final Set<String> seen = <String>{};
      final List<WebHistoryEntry> out = <WebHistoryEntry>[];
      for (final WebHistoryEntry e in list) {
        if (seen.add(dedupeKey(e.url))) out.add(e);
      }
      return out;
    } catch (_) {
      return <WebHistoryEntry>[];
    }
  }

  /// 记一条；**同一个页面（忽略时间戳等易变参数）只留最新的一条**。
  static Future<void> record({
    required String url,
    String title = '',
    String surface = '',
  }) async {
    final String clean = url.trim();
    if (!isRecordable(clean)) return;
    final String key = dedupeKey(clean);
    final List<WebHistoryEntry> list = all()
        .where((WebHistoryEntry e) => dedupeKey(e.url) != key)
        .toList();
    list.insert(
      0,
      WebHistoryEntry(
        url: clean,
        title: title.trim(),
        visitedAt: DateTime.now(),
        surface: surface,
      ),
    );
    await _save(list.take(maxEntries).toList());
  }

  /// 删一条：入参可以是存下来的 URL，也可以是去重键（历史列表里显示的那个）。
  static Future<void> remove(String url) async {
    final String key = dedupeKey(url);
    final List<WebHistoryEntry> list =
        all().where((WebHistoryEntry e) => dedupeKey(e.url) != key).toList();
    await _save(list);
  }

  static Future<void> clear() async => _save(<WebHistoryEntry>[]);

  static Future<void> _save(List<WebHistoryEntry> list) => AppStore.instance.set(
        storeKey,
        jsonEncode(list.map((WebHistoryEntry e) => e.toJson()).toList()),
      );
}