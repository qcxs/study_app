import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/model/chapter.dart';
import 'package:study_app/core/net/cx_client.dart';
import 'package:study_app/core/net/cx_http.dart';
import 'package:study_app/core/settings/app_store.dart';

export 'package:study_app/core/model/chapter.dart';

/// 一节（knowledge）里的一张卡片。官方 `Knowledge2.cardList` / `KnowledgeCard`。
@immutable
class KnowledgeCardInfo {
  const KnowledgeCardInfo({
    required this.id,
    this.title = '',
    this.order = 0,
  });

  final String id;
  final String title;
  final int order;
}

/// `gas/knowledge` 返回的卡片列表（用于「下一节 / 上一节」在节内多卡片时翻页）。
@immutable
class KnowledgeCardsResult {
  const KnowledgeCardsResult({
    this.knowledgeId = 0,
    this.title = '',
    this.cards = const <KnowledgeCardInfo>[],
    this.error,
  });

  final int knowledgeId;
  final String title;
  final List<KnowledgeCardInfo> cards;
  final String? error;

  bool get ok => error == null;
  int get count => cards.length;
}

/// 章节接口。
class ChapterService {
  ChapterService._();

  /// 章节树（节点 / 任务点 / 视频附件）相对稳定，落 `AppStore` 持久缓存，跨重启复用。
  /// 30 分钟内再次进入直接用缓存；下拉 / 顶栏刷新会 [invalidate] 后强制重拉。
  static const Duration cacheTtl = Duration(minutes: 30);

  static String cacheKey(CourseIdentity item) =>
      'chapter.cache.${Account.instance.uid}:${item.courseId}:${item.clazzId}:${item.personId}';

  /// 读缓存（仅取成功解析的章节树）；没有 / 过期 / 损坏返回 null。
  static ChapterTreeResult? cached(CourseIdentity item, {int? nowMs}) {
    final String raw = AppStore.instance.getString(cacheKey(item), '');
    if (raw.isEmpty) return null;
    try {
      final Object? v = jsonDecode(raw);
      if (v is! Map) return null;
      final int at = (v['at'] as num?)?.toInt() ?? 0;
      final String body = v['body'] is String ? v['body'] as String : '';
      if (body.isEmpty) return null;
      final int now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
      if (at <= 0 || now - at > cacheTtl.inMilliseconds) return null;
      final ChapterTreeResult parsed = parse(body, fetchedAt: at);
      if (!parsed.ok) return null;
      return ChapterTreeResult(
        courseName: parsed.courseName,
        jobCount: parsed.jobCount,
        nodes: parsed.nodes,
        fetchedAt: parsed.fetchedAt,
        httpStatus: 200,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeCache(CourseIdentity item, String body, int at) async {
    if (body.isEmpty) return;
    await AppStore.instance.set(
      cacheKey(item),
      jsonEncode(<String, Object?>{'at': at, 'body': body}),
    );
  }

  /// 作废章节缓存（下拉刷新 / 顶栏刷新 / 换号时用）。
  static Future<void> invalidate(CourseIdentity item) =>
      AppStore.instance.set(cacheKey(item), null);

  /// `gas/clazz` 的 fields 参数。
  ///
  /// **不要照抄 APK 的完整 fields**：那串 540 字符在服务端解析器上会随机 403。
  /// 这里只要章节树 + 任务点计数，248 字符，稳定 200。
  ///
  /// 视频附件**不在这个接口里**（`attachment.data` 恒为空），点开章节时
  /// 再去 `knowledge/cards` 的 `mArg.attachments` 取（见 [VideoService]）。
  static const String _fields =
      'id,name,isfiled,state,'
      'course.fields(id,name,jobcount,knowledge.fields('
      'id,name,indexOrder,parentnodeid,status,isReview,layer,label,'
      'jobcount,finishcount,openlock,unfinishcount,newchapterrule,'
      'attachment.fields(id,type,objectid,extension).type(video)))';

  static Uri treeUri(CourseIdentity item) {
    final String cpi =
        item.personId.isNotEmpty ? item.personId : Account.instance.uid;
    return Uri.parse(
      'https://mooc1-api.chaoxing.com/gas/clazz'
      '?id=${item.clazzId}&personid=$cpi&fields=$_fields&view=json',
    );
  }

  /// 单节详情（含 `card.data[]`）：官方 `g7/g` 用 `gas/knowledge?...&fields=...,card.fields(...).contentcard(all)`。
  /// 只用到卡片数量 / 顺序；`num` 参数就是卡片在该列表里的下标（`KnowledgeCard.position`）。
  static Uri knowledgeUri(CourseIdentity item, int knowledgeId) {
    const String fields =
        'id,parentnodeid,indexorder,label,layer,name,status,'
        'card.fields(id,knowledgeid,title,knowledgeTitile,description,cardorder).contentcard(all)';
    return Uri.parse(
      'https://mooc1-api.chaoxing.com/gas/knowledge'
      '?id=$knowledgeId&courseid=${item.courseId}&fields=$fields&view=json',
    );
  }

  /// 拉某节的卡片列表（纯只读）。失败时返回带 error 的结果；空卡片列表是合法的（暂无内容）。
  static Future<KnowledgeCardsResult> fetchCards(
    CourseIdentity item,
    int knowledgeId, {
    TextGet? get,
    String? cookie,
  }) async {
    final CxResult r = await _client.text(
      knowledgeUri(item, knowledgeId),
      cookie: cookie,
      get: get,
    );
    if (!r.ok) {
      return KnowledgeCardsResult(
        knowledgeId: knowledgeId,
        error: r.errorWith('课程卡片接口没响应'),
      );
    }
    final KnowledgeCardsResult parsed = parseCards(r.body!, knowledgeId: knowledgeId);
    return parsed;
  }

  /// 解析 `gas/knowledge`（纯函数）：`data[0].card.data[]` → 按 `cardorder` 稳定排序。
  static KnowledgeCardsResult parseCards(String body, {int knowledgeId = 0}) {
    final Map<String, Object?>? json = CxHttp.asMap(body);
    if (json == null) {
      return KnowledgeCardsResult(knowledgeId: knowledgeId, error: '卡片响应不是 JSON');
    }
    final Object? data = json['data'];
    if (data is! List || data.isEmpty) {
      return KnowledgeCardsResult(knowledgeId: knowledgeId, error: '卡片响应缺少 data');
    }
    final Object? first = data.first;
    if (first is! Map) {
      return KnowledgeCardsResult(knowledgeId: knowledgeId, error: '卡片响应 data 格式不对');
    }
    final int id = CxHttp.intOf(first['id']);
    final String title = CxHttp.str(first['name']);
    final Object? card = first['card'];
    final List<KnowledgeCardInfo> cards = <KnowledgeCardInfo>[];
    if (card is Map) {
      final Object? rows = card['data'];
      if (rows is List) {
        int seq = 0;
        for (final Object? raw in rows) {
          if (raw is! Map) continue;
          final String cardId = CxHttp.str(raw['id']);
          final int order = CxHttp.intOf(raw['cardorder']);
          cards.add(KnowledgeCardInfo(
            id: cardId,
            title: CxHttp.str(raw['title']).isNotEmpty
                ? CxHttp.str(raw['title'])
                : CxHttp.str(raw['knowledgeTitile']),
            order: order == 0 && raw['cardorder'] == null ? seq : order,
          ));
          seq++;
        }
      }
    }
    // 稳定按 cardorder 排序（order 相同保持服务端原顺序）。
    final List<({int seq, KnowledgeCardInfo card})> indexed =
        <({int seq, KnowledgeCardInfo card})>[
      for (int i = 0; i < cards.length; i++) (seq: i, card: cards[i]),
    ];
    indexed.sort((({int seq, KnowledgeCardInfo card}) a,
            ({int seq, KnowledgeCardInfo card}) b) {
      final int c = a.card.order.compareTo(b.card.order);
      return c != 0 ? c : a.seq.compareTo(b.seq);
    });
    return KnowledgeCardsResult(
      knowledgeId: id == 0 ? knowledgeId : id,
      title: title,
      cards: indexed.map((({int seq, KnowledgeCardInfo card}) e) => e.card).toList(growable: false),
    );
  }

  /// 拉章节树（只认 cookie）。
  ///
  static const CxClient _client = CxClient();

  /// **UA 必须是手机 App 档**：`gas/clazz` 对桌面 UA 直接 403，
  /// 统一由 [CxHeaders.api]（[CxUaScope.apk]）固定，不受全局 UA 影响。
  static Future<ChapterTreeResult> fetch(
    CourseIdentity item, {
    TextGet? get,
    String? cookie,
    bool force = false,
  }) async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    final Uri uri = treeUri(item);
    // 只有默认真实取数才走缓存；单测 / 探针注入 get 或 cookie 时完全绕过。
    final bool useCache = get == null && cookie == null;
    if (useCache && !force) {
      final ChapterTreeResult? hit = cached(item, nowMs: now);
      if (hit != null) return hit;
    }
    // 注入了 [get]（单测/探针）时走注入实现；默认用带状态码的实现，便于诊断。
    if (get != null) {
      final CxResult r = await _client.text(uri, cookie: cookie, get: get);
      if (!r.ok) {
        return ChapterTreeResult(
          error: r.errorWith('章节接口没响应'),
          fetchedAt: now,
        );
      }
      return parse(r.body!, fetchedAt: now);
    }
    final CxResult r = await _client.detailed(uri, cookie: cookie);
    if (r.error != null && r.error!.contains('未登录')) {
      return ChapterTreeResult(error: r.error!, fetchedAt: now);
    }
    final String head = (r.body ?? '').trim();
    if (!r.ok || r.status != 200 || head.isEmpty) {
      final String why = r.status == 0
          ? '连接失败（${r.error ?? '网络错误'}）'
          : r.status == 403
              ? 'HTTP 403：章节接口拒绝该 UA/cookie（需要手机 App UA）'
              : 'HTTP ${r.status}';
      return ChapterTreeResult(
        error: '章节接口没响应：$why',
        fetchedAt: now,
        httpStatus: r.status,
        bodyHead: head.length > 300 ? head.substring(0, 300) : head,
      );
    }
    final ChapterTreeResult parsed = parse(head, fetchedAt: now);
    if (useCache && parsed.ok) {
      await _writeCache(item, head, now);
    }
    return ChapterTreeResult(
      courseName: parsed.courseName,
      jobCount: parsed.jobCount,
      nodes: parsed.nodes,
      error: parsed.error,
      fetchedAt: parsed.fetchedAt,
      httpStatus: r.status,
      bodyHead: head.length > 300 ? head.substring(0, 300) : head,
    );
  }

  /// 解析 `gas/clazz`（纯函数，便于单测）。
  static ChapterTreeResult parse(String body, {int fetchedAt = 0}) {
    final Map<String, Object?>? json = CxHttp.asMap(body);
    if (json == null) {
      return ChapterTreeResult(error: '响应不是 JSON', fetchedAt: fetchedAt);
    }
    final Object? data = json['data'];
    if (data is! List || data.isEmpty) {
      return ChapterTreeResult(error: '响应缺少 data', fetchedAt: fetchedAt);
    }
    final Map<Object?, Object?> clazz = _asMap(data.first) ?? <Object?, Object?>{};
    final Object? courses = clazz['course'];
    final List<Object?> courseList = _list(courses, 'data');
    if (courseList.isEmpty) {
      return ChapterTreeResult(error: '响应缺少 course', fetchedAt: fetchedAt);
    }
    final Map<Object?, Object?> course = _asMap(courseList.first) ?? <Object?, Object?>{};
    final List<Object?> knowledge = _list(course['knowledge'], 'data');
    if (knowledge.isEmpty) {
      return ChapterTreeResult(error: '没有章节数据', fetchedAt: fetchedAt);
    }
    final List<ChapterNode> nodes = <ChapterNode>[];
    for (final Object? raw in knowledge) {
      final ChapterNode? n = _parseNode(raw);
      if (n != null) nodes.add(n);
    }
    if (nodes.isEmpty) {
      return ChapterTreeResult(error: '章节解析为空', fetchedAt: fetchedAt);
    }
    // 服务端有两种形态：嵌套 `knowledge.data` 和**平铺 + parentnodeid**。
    // 平铺时在这里按 parentId 组回树。
    final bool nested = nodes.any((ChapterNode n) => n.children.isNotEmpty);
    final List<ChapterNode> roots = nested ? nodes : _nestFlat(nodes);
    return ChapterTreeResult(
      courseName: CxHttp.str(course['name']),
      jobCount: CxHttp.intOf(course['jobcount']),
      nodes: roots,
      fetchedAt: fetchedAt,
    );
  }

  /// 把平铺的章节列表按 `parentnodeid` 组回层级。
  static List<ChapterNode> _nestFlat(List<ChapterNode> flat) {
    final Map<int, List<ChapterNode>> byParent = <int, List<ChapterNode>>{};
    final Set<int> ids = flat.map((ChapterNode n) => n.id).toSet();
    for (final ChapterNode n in flat) {
      final int p = ids.contains(n.parentId) ? n.parentId : 0;
      byParent.putIfAbsent(p, () => <ChapterNode>[]).add(n);
    }
    List<ChapterNode> build(int parent) {
      final List<ChapterNode> list =
          List<ChapterNode>.of(byParent[parent] ?? const <ChapterNode>[]);
      list.sort((ChapterNode a, ChapterNode b) => a.indexOrder.compareTo(b.indexOrder));
      return list
          .map((ChapterNode n) => n.copyWith(children: build(n.id)))
          .toList();
    }

    return build(0);
  }

  static ChapterNode? _parseNode(Object? raw) {
    final Map<Object?, Object?>? m = _asMap(raw);
    if (m == null) return null;
    final int id = CxHttp.intOf(m['id']);
    final String name = CxHttp.str(m['name']);
    if (id == 0 && name.isEmpty) return null;

    final List<ChapterAttachment> attachments = <ChapterAttachment>[];
    for (final Object? a in _list(m['attachment'], 'data')) {
      final Map<Object?, Object?>? am = _asMap(a);
      if (am == null) continue;
      final String objectId = CxHttp.str(am['objectid']);
      if (objectId.isEmpty) continue;
      attachments.add(ChapterAttachment(
        id: CxHttp.str(am['id']),
        type: CxHttp.str(am['type']),
        objectId: objectId,
        extension: CxHttp.str(am['extension']),
      ));
    }

    final List<ChapterNode> children = <ChapterNode>[];
    for (final Object? c in _list(m['knowledge'], 'data')) {
      final ChapterNode? child = _parseNode(c);
      if (child != null) children.add(child);
    }

    return ChapterNode(
      id: id,
      name: name,
      label: CxHttp.str(m['label']),
      layer: CxHttp.intOf(m['layer']),
      parentId: CxHttp.intOf(m['parentnodeid']),
      indexOrder: CxHttp.intOf(m['indexorder']),
      jobCount: CxHttp.intOf(m['jobcount']),
      finishCount: CxHttp.intOf(m['finishcount']),
      unfinishCount: CxHttp.intOf(m['unfinishcount']),
      isReview: CxHttp.boolOf(m['isreview'] ?? m['isReview']),
      status: CxHttp.str(m['status']),
      attachments: attachments,
      children: children,
    );
  }

  static Map<Object?, Object?>? _asMap(Object? v) {
    if (v is Map) return v;
    return null;
  }

  /// 取 `{"data":[...]}` 里的数组（服务端的字段都套了一层 `data`）。
  static List<Object?> _list(Object? v, String key) {
    if (v is Map) {
      final Object? data = v[key];
      if (data is List) return data;
    }
    if (v is List) return v;
    return const <Object?>[];
  }
}
