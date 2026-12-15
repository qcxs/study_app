import 'package:flutter/foundation.dart';

/// 章节树 + 任务点。
///
/// ```
/// # 章节树（课程 + 班级 + 知识点，含每个知识点的任务点计数与附件）
/// GET mooc1-api.chaoxing.com/gas/clazz?id=<clazzId>&personid=<cpi>
///     &fields=...,course.fields(...,knowledge.fields(
///         id,name,indexOrder,parentnodeid,status,isReview,layer,label,
///         jobcount,finishcount,unfinishcount,openlock,
///         attachment.fields(id,type,objectid,extension).type(video)))
///     &view=json
/// ```
///
/// 响应结构：`data[0].course.data[0].knowledge.data[]`，每个节点再用
/// `knowledge.data[]` 挂子节点（layer=1 章 / layer=2 节）。
@immutable
class ChapterAttachment {
  const ChapterAttachment({
    required this.id,
    required this.type,
    required this.objectId,
    this.extension = '',
  });

  final String id;

  /// `video` / `document` / …（本接口只请求 `type(video)`，所以基本都是 video）。
  final String type;

  final String objectId;
  final String extension;

  bool get isVideo => type == 'video' && objectId.isNotEmpty;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'type': type,
        'objectId': objectId,
        'extension': extension,
      };
}

/// 一个章节节点（章 / 节）。
@immutable
class ChapterNode {
  const ChapterNode({
    required this.id,
    required this.name,
    this.label = '',
    this.layer = 0,
    this.parentId = 0,
    this.indexOrder = 0,
    this.jobCount = 0,
    this.finishCount = 0,
    this.unfinishCount = 0,
    this.isReview = false,
    this.status = '',
    this.attachments = const <ChapterAttachment>[],
    this.children = const <ChapterNode>[],
  });

  /// 知识点 id（打开视频/H5 时要的 `knowledgeid`）。
  final int id;

  final String name;

  /// 章节序号，例如 `1.3`。
  final String label;

  /// 1 = 章，2 = 节。
  final int layer;

  final int parentId;
  final int indexOrder;

  /// 任务点总数 / 已完成 / 未完成（服务端按当前用户计算）。
  final int jobCount;
  final int finishCount;
  final int unfinishCount;

  /// 服务端 `isReview`：该节点已结课、只能是复习。
  final bool isReview;

  /// `open` / `close` / …
  final String status;

  final List<ChapterAttachment> attachments;
  final List<ChapterNode> children;

  /// 是否有可播放的视频任务点。
  bool get hasVideo => attachments.any((ChapterAttachment a) => a.isVideo);

  ChapterAttachment? get firstVideo {
    for (final ChapterAttachment a in attachments) {
      if (a.isVideo) return a;
    }
    return null;
  }

  /// 任务点进度文本；没有任务点时为空。
  String get jobText =>
      jobCount > 0 ? '$finishCount/$jobCount' : '';

  bool get jobDone => jobCount > 0 && finishCount >= jobCount;

  /// 深度优先展开（用于列表渲染）。
  List<ChapterNode> flatten() {
    final List<ChapterNode> out = <ChapterNode>[];
    void walk(ChapterNode n) {
      out.add(n);
      for (final ChapterNode c in n.children) {
        walk(c);
      }
    }

    walk(this);
    return out;
  }

  ChapterNode copyWith({List<ChapterNode>? children}) => ChapterNode(
        id: id,
        name: name,
        label: label,
        layer: layer,
        parentId: parentId,
        indexOrder: indexOrder,
        jobCount: jobCount,
        finishCount: finishCount,
        unfinishCount: unfinishCount,
        isReview: isReview,
        status: status,
        attachments: attachments,
        children: children ?? this.children,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'label': label,
        'layer': layer,
        'parentId': parentId,
        'indexOrder': indexOrder,
        'jobCount': jobCount,
        'finishCount': finishCount,
        'unfinishCount': unfinishCount,
        'isReview': isReview,
        'status': status,
        'attachments': attachments.map((ChapterAttachment a) => a.toJson()).toList(),
        'children': children.map((ChapterNode c) => c.toJson()).toList(),
      };
}

/// 一次章节树请求的结果。
@immutable
class ChapterTreeResult {
  const ChapterTreeResult({
    this.courseName = '',
    this.jobCount = 0,
    this.nodes = const <ChapterNode>[],
    this.error,
    this.fetchedAt = 0,
    this.httpStatus = 0,
    this.bodyHead = '',
  });

  final String courseName;

  /// 课程级任务点总数。
  final int jobCount;

  /// 顶层章节。
  final List<ChapterNode> nodes;

  final String? error;
  final int fetchedAt;

  /// 诊断用：HTTP 状态码（0 = 连接失败）。
  final int httpStatus;

  /// 诊断用：响应前 300 字符。
  final String bodyHead;

  bool get ok => error == null;
  bool get isEmpty => nodes.isEmpty;

  /// 拍平成一行行（缩进由 [ChapterNode.layer] 决定）。
  List<ChapterNode> flatten() {
    final List<ChapterNode> out = <ChapterNode>[];
    for (final ChapterNode n in nodes) {
      out.addAll(n.flatten());
    }
    return out;
  }

  static const ChapterTreeResult empty = ChapterTreeResult();
}
