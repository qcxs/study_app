import 'package:flutter/foundation.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/net/cx_client.dart';
import 'package:study_app/core/net/cx_http.dart';

/// 课程「资料」里**文件夹**的固定类型码（官方客户端按它区分文件夹与普通资料）。
const String kMaterialFolderCataId = '100000017';

/// 一条课程资料（文件 / 文件夹 / 视频 / 笔记 / 网页链接…）。
///
/// 接口：`GET mooc1-api.chaoxing.com/phone/data/student-datalist`
/// 响应：`{result, count, _from_, data:[…]}`。
/// 每条 `data` 的字段与官方模型一致：
/// `dataId / dataName / cataid / cataName / key / content / coverImg / …`，
/// 其中 `content` 是**按类型不同而不同**的 JSON 对象（文件夹是 `{cfid, folderName, subsCount…}`，
/// 网页类是 `{resUrl, resTitle…}`，视频类是 `{title, imgUrl…}` …），
/// 个别版本会把它编码成字符串，两种都兼容。
@immutable
class MaterialItem {
  const MaterialItem({
    required this.dataId,
    required this.dataName,
    this.cataid = '',
    this.cataName = '',
    this.key = '',
    this.id = '',
    this.coverImg = '',
    this.owner = '',
    this.forbidDownload = 0,
    this.content = const <String, Object?>{},
  });

  /// 资料在本课程里的记录 id（列表展示、分页去重都用它）。
  final String dataId;

  /// 展示名（文件夹名在 `content.folderName`，这里与 `dataName` 相同）。
  final String dataName;

  /// 类型码。`100000017` = 文件夹。
  final String cataid;

  /// 服务端给的类型名（文档 / 视频 / 网页 …），可能为空。
  final String cataName;

  /// 打开类资源用的业务 key（官方点开时主要拿它拼地址）。
  final String key;

  /// 服务端主键（`id`），部分接口用 `dataId` 而不是它。
  final String id;

  final String coverImg;
  final String owner;
  final int forbidDownload;

  /// 解析后的 `content`（永远是 Map，不会为 null）。
  final Map<String, Object?> content;

  /// 文件夹：官方 `CourseResourceDataAdapter.s(I)Z` 只看 `cataid == "100000017"`。
  bool get isFolder => cataid == kMaterialFolderCataId;

  /// 进入该文件夹时传给 `rootId` 的值（官方读 `content.cfid`，long）。
  String get folderRootId {
    final String cfid = CxHttp.str(content['cfid']);
    if (cfid.isNotEmpty && cfid != '0') return cfid;
    return dataId;
  }

  /// 文件夹展示名（优先 `content.folderName`）。
  String get folderName {
    final String name = CxHttp.str(content['folderName']);
    return name.isEmpty ? dataName : name;
  }

  /// 文件夹内条目数（`content.subsCount`，未知为 0）。
  int get subsCount => CxHttp.intOf(content['subsCount']);

  /// 列表副标题用的类型名。
  String get typeLabel {
    if (cataName.isNotEmpty) return cataName;
    return isFolder ? '文件夹' : '资料';
  }

  /// 可直接在应用内打开的地址（只有 http/https 才算）。
  ///
  /// 不同 `cataid` 的 content 字段不同，这里按官方各内容模型的字段并集依次找：
  /// 网页 `resUrl`、笔记 `shareUrl`、微课 `url`、云盘 `downPath`、附件 `appUrl` …
  String get openUrl {
    const List<String> keys = <String>[
      'resUrl',
      'url',
      'shareUrl',
      'downPath',
      'appUrl',
      'preview',
      'videoItemUrl',
    ];
    for (final String k in keys) {
      final String v = CxHttp.str(content[k]);
      final String lower = v.toLowerCase();
      if (lower.startsWith('http://') || lower.startsWith('https://')) return v;
    }
    return '';
  }

  /// `content` 既可能是对象，也可能是 JSON 字符串；统一成 Map。
  static Map<String, Object?> decodeContent(Object? raw) {
    if (raw is Map) return raw.cast<String, Object?>();
    if (raw is String && raw.trim().isNotEmpty) {
      final Map<String, Object?>? m = CxHttp.asMap(raw);
      if (m != null) return m;
    }
    return const <String, Object?>{};
  }

  /// 单条解析（纯函数）。
  static MaterialItem parseItem(Map<Object?, Object?> raw) {
    final Map<String, Object?> m = raw.cast<String, Object?>();
    return MaterialItem(
      dataId: CxHttp.str(m['dataId']),
      dataName: CxHttp.str(m['dataName']),
      cataid: CxHttp.str(m['cataid']),
      cataName: CxHttp.str(m['cataName']),
      key: CxHttp.str(m['key']),
      id: CxHttp.str(m['id']),
      coverImg: CxHttp.str(m['coverImg']),
      owner: CxHttp.str(m['owner']),
      forbidDownload: CxHttp.intOf(m['forbidDownload']),
      content: decodeContent(m['content']),
    );
  }

  /// 列表去重用的稳定键。
  String get listKey => dataId.isNotEmpty ? dataId : '$id|$key|$dataName';

  Map<String, Object?> toJson() => <String, Object?>{
        'dataId': dataId,
        'dataName': dataName,
        'cataid': cataid,
        'cataName': cataName,
        'key': key,
        'content': content,
      };

  @override
  String toString() => 'MaterialItem($dataId/$dataName/$cataid)';
}

/// 一页资料列表（或已累计多页的列表）。
@immutable
class MaterialsPageResult {
  const MaterialsPageResult({
    this.items = const <MaterialItem>[],
    this.total = 0,
    this.page = 1,
    this.from = '',
    this.error,
  });

  /// 已累计的条目（第一页就是本页条目）。
  final List<MaterialItem> items;

  /// 服务端 `count`（该目录/搜索条件下的总条数，未知为 0）。
  final int total;

  /// 当前已加载到的页码。
  final int page;

  /// 服务端 `_from_`（回显的搜索/来源标记，诊断用）。
  final String from;

  /// 失败原因（成功为 null）。
  final String? error;

  bool get ok => error == null;

  /// 是否还有下一页：只在知道总数且已加载数小于总数时为真。
  bool get hasMore => error == null && total > items.length;

  MaterialsPageResult copyWith({
    List<MaterialItem>? items,
    int? total,
    int? page,
    String? from,
    String? error,
  }) =>
      MaterialsPageResult(
        items: items ?? this.items,
        total: total ?? this.total,
        page: page ?? this.page,
        from: from ?? this.from,
        error: error,
      );

  static const MaterialsPageResult empty = MaterialsPageResult();
}

/// 课程资料的原生接口（学生视角）。
///
/// 官方调用链（6.2.3 可读 smali）：
///   `StudentCourseDataFragment.F8(rootId, courseId, searchKey, clazzId, personId)`
///   → `l7.a.U1(...)` 拼 URL → `CourseResourceDataListResponse`
///   → 文件夹项点进去是 `FolderChildListActivity(rootId = FolderInfo.cfid)`，
///     其它类型交给 `com.chaoxing.mobile.resource.p.i(...)`。
/// 7.0.6 的等价拼装是 `mi0.X1(courseId, rootId, searchKey, pageIndex, classId, cpi, microTopicId)`，
/// URL 多了 `microTopicId=`（留空即可）。
class CourseMaterialsService {
  CourseMaterialsService._();

  static const CxClient _client =
      CxClient(referer: 'https://i.chaoxing.com/');

  static const String host = 'https://mooc1-api.chaoxing.com';
  static const String path = '/phone/data/student-datalist';

  /// 资料列表地址。
  ///
  /// [rootId] 为空表示课程资料根目录（发送 `-1`）；进入文件夹时传该文件夹的
  /// `MaterialItem.folderRootId`。[keyword] 对应 `require`（官方搜索框的 key）。
  static Uri listUri(
    CourseIdentity item, {
    String rootId = '',
    String keyword = '',
    int pageNum = 1,
    String microTopicId = '',
    String? cpi,
  }) {
    final String root = rootId.trim().isEmpty ? '-1' : rootId.trim();
    final String person = (cpi ?? item.personId).trim();
    final Map<String, String> q = <String, String>{
      'courseId': '${item.courseId}',
      'rootId': root,
      'require': keyword.trim(),
      'pageNum': '$pageNum',
      'classId': '${item.clazzId}',
      if (person.isNotEmpty) 'cpi': person,
      'microTopicId': microTopicId.trim(),
    };
    return Uri.parse('$host$path').replace(queryParameters: q);
  }

  /// 解析响应（纯函数）。
  static MaterialsPageResult parse(String body, {int pageNum = 1}) {
    final Map<String, Object?>? json = CxHttp.asMap(body);
    if (json == null) {
      return MaterialsPageResult(page: pageNum, error: '响应不是 JSON');
    }
    if (CxHttp.intOf(json['result']) != 1) {
      final String msg = CxHttp.str(json['msg']);
      final String errMsg = CxHttp.str(json['errorMsg']);
      final String detail = errMsg.isNotEmpty ? errMsg : msg;
      return MaterialsPageResult(
        page: pageNum,
        error: detail.isEmpty || detail == 'success'
            ? '接口返回失败（result≠1）'
            : detail,
      );
    }
    final Object? raw = json['data'];
    final List<Object?> rows;
    if (raw == null) {
      rows = const <Object?>[];
    } else if (raw is List) {
      rows = raw;
    } else {
      return MaterialsPageResult(page: pageNum, error: '响应缺少 data');
    }
    final List<MaterialItem> items = <MaterialItem>[];
    for (final Object? row in rows) {
      if (row is! Map) continue;
      final MaterialItem m = MaterialItem.parseItem(row);
      if (m.dataName.isEmpty) continue;
      items.add(m);
    }
    final int total = CxHttp.intOf(json['count']);
    return MaterialsPageResult(
      items: items,
      total: total < 0 ? 0 : total,
      page: pageNum,
      from: CxHttp.str(json['_from_']),
    );
  }

  /// 取一页资料。
  static Future<MaterialsPageResult> fetch(
    CourseIdentity item, {
    String rootId = '',
    String keyword = '',
    int pageNum = 1,
    String? cookie,
    TextGet? get,
  }) async {
    final CxResult r = await _client.text(
      listUri(item, rootId: rootId, keyword: keyword, pageNum: pageNum),
      cookie: cookie,
      get: get,
    );
    if (!r.ok) {
      return MaterialsPageResult(
        page: pageNum,
        error: r.errorWith('资料接口没响应'),
      );
    }
    return parse(r.body!, pageNum: pageNum);
  }

  /// 把下一页并进当前结果（纯函数，供页面「加载更多」用）。
  ///
  /// [incoming] 若带错误：保留已有条目与原错误语义，直接返回把错误挂在当前结果上的副本。
  static MaterialsPageResult appendPage(
    MaterialsPageResult current,
    MaterialsPageResult incoming,
  ) {
    if (incoming.error != null) {
      return current.copyWith(error: incoming.error);
    }
    final Set<String> seen = <String>{
      for (final MaterialItem i in current.items) i.listKey,
    };
    final List<MaterialItem> merged = <MaterialItem>[...current.items];
    for (final MaterialItem i in incoming.items) {
      if (seen.add(i.listKey)) merged.add(i);
    }
    return MaterialsPageResult(
      items: merged,
      total: incoming.total > 0 ? incoming.total : current.total,
      page: incoming.page,
      from: incoming.from.isNotEmpty ? incoming.from : current.from,
    );
  }
}
