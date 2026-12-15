import 'package:flutter/foundation.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/net/cx_client.dart';
import 'package:study_app/core/net/cx_http.dart';

/// 学习记录（原生摘要）。
///
/// 接口路径：
/// `phone/moocAnalysis/stu/study-record-v3?courseId=%s&classId=%s`），
/// 返回 JSON（**不需要 enc/openc**）：
///
/// ```json
/// {"result":1,"msg":"success","data":[
///   {"type":"奖励","left":"分数 0","right":"","image":"…/zy_11.png"},
///   {"type":"章节视频","left":"完成 67/67","right":"","image":"…/zy_04.png",
///    "url":"…/phone/moocAnalysis/stu-video-progress?courseId=…&classId=…"},
///   {"type":"章节测验","left":"完成 67/67","right":"平均分 100","url":"…/stu-chaptwork?…"},
///   {"type":"访问量","left":"本月 0","right":"共计 161","url":"…/visitStatistic_user?…"},
///   {"type":"讨论","left":"发话题 0","right":"回复 0"}]}
/// ```
///
/// 也就是说「学习记录」页在 APK 里就是一张**条目卡片表**：图标 + 标题 + 左右两列数字，
/// 有 `url` 的点进去看明细（明细页同样是 H5，只带 courseId/classId）。
@immutable
class StudyRecordItem {
  const StudyRecordItem({
    required this.type,
    this.left = '',
    this.right = '',
    this.image = '',
    this.url = '',
  });

  /// 条目标题（奖励 / 章节视频 / 章节测验 / 访问量 / 讨论 …）。
  final String type;

  /// 左侧数值文案（例：`完成 67/67`、`本月 0`）。
  final String left;

  /// 右侧数值文案（例：`平均分 100`、`共计 161`），可能为空。
  final String right;

  final String image;

  /// 明细页（H5，已带好 courseId/classId），空表示没有下钻。
  final String url;

  bool get hasDetail => url.isNotEmpty;

  Map<String, Object?> toJson() => <String, Object?>{
        'type': type,
        'left': left,
        'right': right,
        'image': image,
        'url': url,
      };
}

@immutable
class StudyRecordResult {
  const StudyRecordResult({this.items = const <StudyRecordItem>[], this.error});

  final List<StudyRecordItem> items;
  final String? error;

  bool get ok => error == null && items.isNotEmpty;

  static const StudyRecordResult empty = StudyRecordResult();
}

class StudyRecordService {
  StudyRecordService._();

  static const CxClient _client =
      CxClient(referer: 'https://i.chaoxing.com/');

  static Uri uri(CourseIdentity item) => Uri.parse(
        'https://mooc1-api.chaoxing.com/phone/moocAnalysis/stu/study-record-v3'
        '?courseId=${item.courseId}&classId=${item.clazzId}',
      );

  /// 解析（纯函数，夹具见 `test/study_record_test.dart`）。
  static StudyRecordResult parse(String body) {
    final Map<String, Object?>? json = CxHttp.asMap(body);
    if (json == null) return const StudyRecordResult(error: '响应不是 JSON');
    if (CxHttp.intOf(json['result']) != 1) {
      return const StudyRecordResult(error: '接口返回失败（result≠1）');
    }
    final Object? data = json['data'];
    if (data is! List) return const StudyRecordResult(error: '响应缺少 data');
    final List<StudyRecordItem> items = <StudyRecordItem>[];
    for (final Object? raw in data) {
      if (raw is! Map) continue;
      final String type = CxHttp.str(raw['type']);
      if (type.isEmpty) continue;
      items.add(StudyRecordItem(
        type: type,
        left: CxHttp.str(raw['left']),
        right: CxHttp.str(raw['right']),
        image: CxHttp.str(raw['image']),
        url: CxHttp.str(raw['url']),
      ));
    }
    if (items.isEmpty) return const StudyRecordResult(error: '没有学习记录');
    return StudyRecordResult(items: items);
  }

  static Future<StudyRecordResult> fetch(
    CourseIdentity item, {
    String? cookie,
    TextGet? get,
  }) async {
    final CxResult r =
        await _client.text(uri(item), cookie: cookie, get: get);
    if (!r.ok) {
      return StudyRecordResult(error: r.errorWith('学习记录接口没响应'));
    }
    return parse(r.body!);
  }
}