import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/chapter_api.dart';

/// 章节树解析回归。
///
/// 夹具来自真机抓包（`gas/clazz`，课程 930000002「示例课程」），
/// 只截取了第一章的两个节点，字段名保持服务端原样（小写 `isreview`/`parentnodeid`）。
const String _treeBody = '''
{"data":[{"id":920000001,"name":"示例班级2301","isfiled":0,
 "course":{"data":[{"id":930000002,"name":"示例课程","jobcount":11,
  "knowledge":{"data":[
    {"id":940000001,"label":"1","name":"引言","layer":1,"parentnodeid":0,
     "jobcount":0,"finishcount":0,"unfinishcount":0,"isreview":0,"status":"open",
     "attachment":{"data":[]},
     "knowledge":{"data":[
       {"id":940000002,"label":"1.1","name":"从面向机器的语言到面向人类的语言",
        "layer":2,"parentnodeid":940000001,"jobcount":1,"finishcount":1,
        "unfinishcount":0,"isreview":0,"status":"open",
        "attachment":{"data":[
          {"id":"a1","type":"video","objectid":"90000000000000000000000000000001","extension":".mp4"}
        ]}}
     ]}}
  ]}}]}}]}
''';

void main() {
  test('解析 gas/clazz：课程名 / 任务点数 / 章-节层级', () {
    final ChapterTreeResult r = ChapterService.parse(_treeBody);
    expect(r.error, isNull);
    expect(r.courseName, '示例课程');
    expect(r.jobCount, 11);
    expect(r.nodes, hasLength(1));

    final ChapterNode chapter = r.nodes.first;
    expect(chapter.id, 940000001);
    expect(chapter.layer, 1);
    expect(chapter.children, hasLength(1));

    final ChapterNode section = chapter.children.first;
    expect(section.id, 940000002);
    expect(section.label, '1.1');
    expect(section.jobCount, 1);
    expect(section.finishCount, 1);
    expect(section.jobDone, isTrue);
    expect(section.hasVideo, isTrue);
    expect(section.firstVideo?.objectId, '90000000000000000000000000000001');

    expect(r.flatten(), hasLength(2));
  });

  test('响应不是 JSON → 错误', () {
    expect(ChapterService.parse('<html>').error, isNotNull);
  });

  test('平铺 + parentnodeid 的响应会组回层级', () {
    const String flat = '''
{"data":[{"name":"默认班级","course":{"data":[{"id":930000001,"name":"课程测试","jobcount":3,
 "knowledge":{"data":[
  {"id":940000003,"label":"1","name":"新建课程目录","layer":1,"parentnodeid":0,
   "indexorder":1,"jobcount":0,"finishcount":0,"unfinishcount":0,"isreview":0,
   "status":"open","attachment":{"data":[]}},
  {"id":940000004,"label":"1.1","name":"视频播放测试","layer":2,"parentnodeid":940000003,
   "indexorder":1,"jobcount":1,"finishcount":0,"unfinishcount":1,"isreview":0,
   "status":"open","attachment":{"data":[]}}
 ]}}]}}]}
''';
    final ChapterTreeResult r = ChapterService.parse(flat);
    expect(r.error, isNull);
    expect(r.nodes, hasLength(1));
    expect(r.nodes.first.children, hasLength(1));
    expect(r.nodes.first.children.first.id, 940000004);
    expect(r.flatten(), hasLength(2));
  });

  test('缺少 data/course → 错误', () {
    expect(ChapterService.parse('{"data":[]}').error, isNotNull);
    expect(
      ChapterService.parse('{"data":[{"course":{"data":[]}}]}').error,
      isNotNull,
    );
  });
}
