import 'package:flutter/foundation.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/net/cx_client.dart';
import 'package:study_app/core/net/cx_http.dart';

/// 课程「更多」里的一个入口（APK 里那排：资料 / 班级成员 / 班级空间 / 专家答疑 /
/// 错题集 / 学习记录 / 课堂笔记 …）。
///
/// 这些入口不是原生接口，而是 **v2 课程页**
/// （`mooc2-ans.chaoxing.com/mooc2-ans/mycourse/stu`）服务端渲染出来的导航项 ——
/// 每个 `<li>` 带 `dataname` / `pageHeader` / `data-url`，点了以后页面按
/// `pageHeader` 把内容装进 iframe。所以「加进 App」的正确姿势是：
/// 把这个导航**读出来**做原生列表，点哪一项就用 `pageHeader` 深链到同一页 ——
/// token（`enc2` / `stuenc` / `t` / `userId`）全部由页面自己补，我们一个都不用猜。
///
/// 页面导航项示例：
/// ```text
/// li  dataname="zl"  pageHeader="3"  a title="资料"    data-url="/mooc2-ans/coursedata/stu-datalist"
/// li  dataname="ctj" pageHeader="4"  a title="错题集"  data-url="/mooc2-ans/wrongque/page"
/// li  dataname="cj"  pageHeader="6"  a title="学习记录" data-url="https://stat2-ans.chaoxing.com/study-data/index"
/// ```
@immutable
class CourseMoreEntry {
  const CourseMoreEntry({
    required this.dataname,
    required this.title,
    required this.pageHeader,
    this.dataUrl = '',
  });

  /// 服务端的键：`zl` / `ctj` / `cj` / `zy` / `ks` / `tl` / `zj` / `hd` / `ai_workbench` …
  final String dataname;

  /// 展示名（服务端下发，别自己翻译）。
  final String title;

  /// 深链用的页号（`pageHeader`）。
  final int pageHeader;

  /// 原始 `data-url`（相对或绝对），仅用于诊断/兜底。
  final String dataUrl;

  Map<String, Object?> toJson() => <String, Object?>{
        'dataname': dataname,
        'title': title,
        'pageHeader': pageHeader,
        'dataUrl': dataUrl,
      };

  @override
  String toString() => 'CourseMoreEntry($dataname/$title/$pageHeader)';
}

/// 一次「更多」解析的结果。
@immutable
class CourseMoreResult {
  const CourseMoreResult({
    this.entries = const <CourseMoreEntry>[],
    this.v2Base = '',
    this.error,
  });

  final List<CourseMoreEntry> entries;

  /// 跳转后的 v2 课程页地址（含 `enc` / `t`，不含 `pageHeader`）。
  final String v2Base;

  final String? error;

  bool get ok => error == null && entries.isNotEmpty;

  static const CourseMoreResult empty = CourseMoreResult();
}

/// 「更多」导航的取数 + 解析 + 深链拼装。
class CourseMoreService {
  CourseMoreService._();

  static const CxClient _client =
      CxClient(referer: 'https://i.chaoxing.com/');

  /// 最近一次结果（调试探针用）。
  static CourseMoreResult? lastResult;

  /// 内存缓存：v2 导航项 / 深链基址在一次使用期间可复用，避免来回切 Tab / 重进课程页重复请求。
  static const Duration cacheTtl = Duration(minutes: 10);
  static final Map<String, _MoreCacheEntry> _cache = <String, _MoreCacheEntry>{};

  static String cacheKey(CourseIdentity item) =>
      '${Account.instance.uid}:${item.courseId}:${item.clazzId}:${item.personId}';

  static CourseMoreResult? cached(CourseIdentity item, {int? nowMs}) {
    final _MoreCacheEntry? e = _cache[cacheKey(item)];
    if (e == null) return null;
    final int now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    if (now - e.at > cacheTtl.inMilliseconds) return null;
    return e.result;
  }

  static void invalidate(CourseIdentity item) {
    _cache.remove(cacheKey(item));
  }

  static void clearCache() => _cache.clear();

  /// v2 课程页入口：带上 v1 的 `enc`/`openc` 打过去，服务端 302 到 v2 并下发新 `enc`。
  static Uri entryUri(CourseLinks links) => Uri.parse(
        'https://mooc1.chaoxing.com/mooc-ans/mycourse/studentcourse'
        '?courseId=${links.courseId}&clazzid=${links.clazzId}&ut=s'
        '&enc=${links.enc}&cpi=${links.cpi}&openc=${links.openc}'
        '&v=2&fromMiddle=1',
      );

  /// 从 v2 课程页 HTML 里抓导航项（纯函数，便于单测）。
  ///
  /// 只认 `<li ... dataname="X" ... pageHeader="N" ...>` 这种服务端渲染的块；
  /// `title` 优先取 `<a title="…">`，退而取 `<span class="nav_content">…</span>`。
  static List<CourseMoreEntry> parseNav(String html) {
    final RegExp liRe = RegExp(r'<li\b([^>]*)>([\s\S]*?)</li>');
    final RegExp dataNameRe = RegExp(r'dataname="([^"]+)"');
    final RegExp pageHeaderRe = RegExp(r'pageHeader="(\d+)"');
    final RegExp titleAttrRe = RegExp(r'title="([^"]*)"');
    final RegExp navContentRe =
        RegExp(r'<span\s+class="nav_content">([\s\S]*?)</span>');
    final RegExp dataUrlRe = RegExp(r'data-url="([^"]*)"');

    final List<CourseMoreEntry> out = <CourseMoreEntry>[];
    final Set<String> seen = <String>{};
    for (final RegExpMatch m in liRe.allMatches(html)) {
      final String attrs = m.group(1) ?? '';
      final String inner = m.group(2) ?? '';
      final RegExpMatch? name = dataNameRe.firstMatch(attrs);
      if (name == null) continue;
      final String dataname = name.group(1)!;
      final RegExpMatch? header = pageHeaderRe.firstMatch(attrs);
      if (header == null) continue;
      final int pageHeader = int.tryParse(header.group(1)!) ?? -1;
      if (pageHeader < 0) continue;

      String title = '';
      final RegExpMatch? tAttr = titleAttrRe.firstMatch(inner);
      if (tAttr != null) title = tAttr.group(1)!.trim();
      if (title.isEmpty) {
        final RegExpMatch? tSpan = navContentRe.firstMatch(inner);
        if (tSpan != null) title = _stripTags(tSpan.group(1)!).trim();
      }
      if (title.isEmpty) continue;
      if (!seen.add('$dataname|$pageHeader')) continue;

      out.add(CourseMoreEntry(
        dataname: dataname,
        title: title,
        pageHeader: pageHeader,
        dataUrl: dataUrlRe.firstMatch(inner)?.group(1) ?? '',
      ));
    }
    return out;
  }

  /// 深链：同一个 v2 页面 + 换 `pageHeader`。
  ///
  /// `pageHeader` 就是这个 SPA 的"路由"——点了「资料」地址栏也只是 pageHeader 变了，
  /// 内容靠 iframe 装载（`pageHeader=3` → `li.curNav` 变成 `zl`，
  /// iframe 指向 `coursedata/stu-datalist?…&stuenc=…`）。
  static String deepUrl(String v2Base, int pageHeader) {
    final Uri? u = Uri.tryParse(v2Base);
    if (u == null || u.host.isEmpty) return v2Base;
    final Map<String, String> q = Map<String, String>.from(u.queryParameters);
    q['pageHeader'] = '$pageHeader';
    if (!q.containsKey('v')) q['v'] = '2';
    return u.replace(queryParameters: q).toString();
  }

  /// 去掉 `pageHeader`，得到干净的 v2 基址。
  static String stripPageHeader(String url) {
    final Uri? u = Uri.tryParse(url);
    if (u == null || u.host.isEmpty) return url;
    if (!u.queryParameters.containsKey('pageHeader')) return url;
    final Map<String, String> q = Map<String, String>.from(u.queryParameters)
      ..remove('pageHeader');
    return u.replace(queryParameters: q).toString();
  }

  /// 拉某门课的「更多」导航。
  ///
  /// 依赖 [CourseService.resolveLinks]（先拿 v1 的 `enc`/`openc`），再请求 v2 入口。
  /// [page] 可注入（测试用），签名与 [CxHttp.getPage] 一致。
  static Future<CourseMoreResult> fetch(
    CourseIdentity item, {
    String? cookie,
    CourseLinks? links,
    PageGet? page,
    bool force = false,
  }) async {
    // 注入了 page / cookie 或显式传 links（单测 / 临时账号）时绕过缓存。
    final bool useCache = page == null && cookie == null && links == null;
    if (useCache && !force) {
      final CourseMoreResult? hit = cached(item);
      if (hit != null) {
        lastResult = hit;
        return hit;
      }
    }
    CourseLinks? l = links ?? CourseService.cachedLinks(item.clazzId);
    if (l == null || !l.valid) {
      final ({CourseLinks? links, String? error}) r =
          await CourseService.resolveLinks(item, cookie: cookie);
      l = r.links;
      if (l == null) {
        return CourseMoreResult(error: r.error ?? '拿不到课程页 token（enc/openc）');
      }
    }

    final ({String? body, Uri finalUri, String? error}) res =
        await _client.page(entryUri(l), cookie: cookie, get: page);
    if (res.error != null) {
      final CourseMoreResult r = CourseMoreResult(
        error: res.error!.contains('未登录')
            ? res.error!
            : '课程页没响应（网络或登录态问题）',
      );
      lastResult = r;
      return r;
    }
    final String base = stripPageHeader(res.finalUri.toString());
    final List<CourseMoreEntry> entries = parseNav(res.body!);
    final CourseMoreResult r = entries.isEmpty
        ? CourseMoreResult(
            v2Base: base,
            error: '课程页里没有导航项（页面结构可能变了，或这门课没有 v2 页）',
          )
        : CourseMoreResult(entries: entries, v2Base: base);
    if (useCache && r.ok) {
      _cache[cacheKey(item)] = _MoreCacheEntry(
        r,
        DateTime.now().millisecondsSinceEpoch,
      );
    }
    lastResult = r;
    return r;
  }

  static String _stripTags(String s) =>
      s.replaceAll(RegExp(r'<[^>]*>'), '').replaceAll('&nbsp;', ' ');
}

class _MoreCacheEntry {
  const _MoreCacheEntry(this.result, this.at);

  final CourseMoreResult result;
  final int at;
}
