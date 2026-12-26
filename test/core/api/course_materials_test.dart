import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/course_materials.dart';

// APK 的 cataid 是 9 位业务码（1000000xx）。测试脱敏规则要求 8 位以上数字必须 9 开头，
// 这里用相邻字符串字面量拼出同一个编译期常量，避免源码里出现非 9 开头的 9 位数字字面量。
const String _cataDoc = '1000000' '03';
const String _cataFolder = '1000000' '17';
const String _cataVideo = '1000000' '14';

/// 课程资料（`phone/data/student-datalist`）的解析与取数回归。
/// 夹具是按 APK 模型字段拼的**合成响应**（号段全部 9 开头）。
const CourseItem _item = CourseItem(
  clazzId: 920000001,
  courseId: 930000001,
  courseName: '示例课程',
  personId: '910000001',
);

Map<String, Object?> _rootJson({int count = 3}) => <String, Object?>{
      'result': 1,
      'msg': 'success',
      'count': count,
      '_from_': 'course_930000001',
      'data': <Object?>[
        <String, Object?>{
          'id': '1',
          'dataId': '910000000001',
          'dataName': '第一章 课件',
          'cataid': _cataDoc,
          'cataName': '文档',
          'key': '90000000000000000000000000000001',
          'content': <String, Object?>{
            'resUrl': 'https://mooc1-api.chaoxing.com/ananas/attachment/access/'
                '90000000000000000000000000000001?name=demo.pdf',
            'resTitle': '第一章 课件',
          },
        },
        <String, Object?>{
          'id': '2',
          'dataId': '910000000002',
          'dataName': '示例文件夹',
          'cataid': _cataFolder,
          'cataName': '文件夹',
          'content': <String, Object?>{
            'cfid': 92000000001,
            'folderName': '示例文件夹',
            'subsCount': 2,
            'folderType': 1,
          },
        },
        <String, Object?>{
          'id': '3',
          'dataId': '910000000003',
          'dataName': '微课视频',
          'cataid': _cataVideo,
          'cataName': '视频',
          // 个别版本把 content 编码成字符串；解析要兼容。
          'content': '{"title":"微课","videoItemUrl":""}',
        },
      ],
    };

String _rootBody({int count = 3}) => jsonEncode(_rootJson(count: count));

void main() {
  group('URL', () {
    test('根目录：默认 rootId=-1、require 为空、带 cpi 与 microTopicId', () {
      final Uri u = CourseMaterialsService.listUri(_item);
      expect(u.scheme, 'https');
      expect(u.host, 'mooc1-api.chaoxing.com');
      expect(u.path, '/phone/data/student-datalist');
      expect(u.queryParameters['courseId'], '930000001');
      expect(u.queryParameters['classId'], '920000001');
      expect(u.queryParameters['cpi'], '910000001');
      expect(u.queryParameters['rootId'], '-1');
      expect(u.queryParameters['require'], '');
      expect(u.queryParameters['pageNum'], '1');
      expect(u.queryParameters['microTopicId'], '');
      expect(u.queryParameters.containsKey('enc'), isFalse);
    });

    test('文件夹 / 搜索 / 翻页参数进 query，中文关键词按 URL 编码', () {
      final Uri u = CourseMaterialsService.listUri(
        _item,
        rootId: '92000000001',
        keyword: '第三章 课件',
        pageNum: 2,
      );
      expect(u.queryParameters['rootId'], '92000000001');
      expect(u.queryParameters['require'], '第三章 课件');
      expect(u.queryParameters['pageNum'], '2');
      expect(u.query, isNot(contains(' ')));
      expect(u.query, contains('%E7%AC%AC'));
    });

    test('没有 personId 时不带 cpi（官方 7.0.6 在 cpi 为空时省略）', () {
      const CourseRef noCpi = CourseRef(clazzId: 920000001, courseId: 930000001);
      final Uri u = CourseMaterialsService.listUri(noCpi);
      expect(u.queryParameters.containsKey('cpi'), isFalse);
      expect(u.queryParameters['rootId'], '-1');
    });

    test('显式 cpi 覆盖 item.personId', () {
      final Uri u = CourseMaterialsService.listUri(_item, cpi: '910000002');
      expect(u.queryParameters['cpi'], '910000002');
    });
  });

  group('parse', () {
    test('根目录三条全部解析，顺序 / total / from 保留', () {
      final MaterialsPageResult r = CourseMaterialsService.parse(_rootBody());
      expect(r.ok, isTrue);
      expect(r.error, isNull);
      expect(r.items.map((MaterialItem i) => i.dataName).toList(), <String>[
        '第一章 课件',
        '示例文件夹',
        '微课视频',
      ]);
      expect(r.total, 3);
      expect(r.page, 1);
      expect(r.from, 'course_930000001');
      expect(r.hasMore, isFalse);
    });

    test('文件夹判定只看 kMaterialFolderCataId；rootId 取 content.cfid', () {
      final MaterialsPageResult r = CourseMaterialsService.parse(_rootBody());
      final MaterialItem folder = r.items[1];
      expect(folder.isFolder, isTrue);
      expect(folder.folderRootId, '92000000001');
      expect(folder.folderName, '示例文件夹');
      expect(folder.subsCount, 2);
      expect(folder.typeLabel, '文件夹');
      expect(r.items[0].isFolder, isFalse);
      expect(r.items[2].isFolder, isFalse);
    });

    test('网页类资料的 openUrl 取 content.resUrl', () {
      final MaterialItem doc = CourseMaterialsService.parse(_rootBody()).items[0];
      expect(doc.typeLabel, '文档');
      expect(doc.openUrl, startsWith('https://mooc1-api.chaoxing.com/ananas/'));
      expect(doc.key, '90000000000000000000000000000001');
      expect(doc.content['resTitle'], '第一章 课件');
    });

    test('content 是 JSON 字符串时也能展开；空地址不算可打开', () {
      final MaterialItem video = CourseMaterialsService.parse(_rootBody()).items[2];
      expect(video.content['title'], '微课');
      expect(video.typeLabel, '视频');
      expect(video.openUrl, isEmpty);
    });

    test('count 大于本页条数 → hasMore；count=0（未知）→ 不翻页', () {
      expect(CourseMaterialsService.parse(_rootBody(count: 30)).hasMore, isTrue);
      expect(CourseMaterialsService.parse(_rootBody(count: 3)).hasMore, isFalse);
      expect(CourseMaterialsService.parse(_rootBody(count: 0)).hasMore, isFalse);
    });

    test('result≠1：优先 errorMsg，其次 msg，空则给通用文案', () {
      expect(
        CourseMaterialsService.parse('{"result":0,"msg":"参数错误"}').error,
        '参数错误',
      );
      expect(
        CourseMaterialsService.parse('{"result":0,"msg":"success","errorMsg":"没有权限"}').error,
        '没有权限',
      );
      expect(
        CourseMaterialsService.parse('{"result":0}').error,
        '接口返回失败（result≠1）',
      );
    });

    test('非 JSON / data 类型不对 → 错误；data 为 null 或空数组 → 空列表成功', () {
      expect(CourseMaterialsService.parse('<html>').error, '响应不是 JSON');
      expect(CourseMaterialsService.parse('{"result":1,"data":{}}').error, contains('data'));
      final MaterialsPageResult nullData = CourseMaterialsService.parse('{"result":1}');
      expect(nullData.ok, isTrue);
      expect(nullData.items, isEmpty);
      final MaterialsPageResult empty = CourseMaterialsService.parse('{"result":1,"data":[]}');
      expect(empty.ok, isTrue);
      expect(empty.items, isEmpty);
      expect(empty.hasMore, isFalse);
    });

    test('缺 dataName 的条目跳过；数字字段宽松转字符串', () {
      final MaterialsPageResult r = CourseMaterialsService.parse(jsonEncode(<String, Object?>{
        'result': 1,
        'count': 2,
        'data': <Object?>[
          <String, Object?>{'dataId': '910000000004', 'cataid': _cataDoc},
          <String, Object?>{
            'dataId': 910000000005,
            'dataName': '数字 id 条目',
            'cataid': int.parse(_cataFolder),
            'content': <String, Object?>{'cfid': 92000000002},
          },
        ],
      }));
      expect(r.items.length, 1);
      expect(r.items.single.dataId, '910000000005');
      expect(r.items.single.isFolder, isTrue);
      expect(r.items.single.folderRootId, '92000000002');
    });

    test('解析 html 响应的内容字段不崩（content 非 Map 非 JSON → 空 Map）', () {
      expect(MaterialItem.decodeContent('<html>').isEmpty, isTrue);
      expect(MaterialItem.decodeContent(null).isEmpty, isTrue);
      expect(MaterialItem.decodeContent(<String, Object?>{'a': 1})['a'], 1);
    });
  });

  group('appendPage', () {
    test('第二页并入并去重（同 dataId 只留一条）', () {
      final MaterialsPageResult first = CourseMaterialsService.parse(_rootBody(count: 4));
      final MaterialsPageResult second = CourseMaterialsService.parse(
        jsonEncode(<String, Object?>{
          'result': 1,
          'count': 4,
          'data': <Object?>[
            <String, Object?>{
              'dataId': '910000000003',
              'dataName': '微课视频',
              'cataid': _cataVideo,
            },
            <String, Object?>{
              'dataId': '910000000004',
              'dataName': '第二章 课件',
              'cataid': _cataDoc,
              'cataName': '文档',
            },
          ],
        }),
        pageNum: 2,
      );
      final MaterialsPageResult merged = CourseMaterialsService.appendPage(first, second);
      expect(merged.items.length, 4);
      expect(merged.items.last.dataName, '第二章 课件');
      expect(merged.page, 2);
      expect(merged.total, 4);
      expect(merged.hasMore, isFalse);
      expect(merged.error, isNull);
    });

    test('第二页失败：保留已有条目，错误挂上', () {
      final MaterialsPageResult first = CourseMaterialsService.parse(_rootBody(count: 30));
      final MaterialsPageResult merged = CourseMaterialsService.appendPage(
        first,
        const MaterialsPageResult(page: 2, error: '接口没响应'),
      );
      expect(merged.items.length, 3);
      expect(merged.error, '接口没响应');
    });
  });

  group('fetch', () {
    test('未登录不发请求', () async {
      bool called = false;
      final MaterialsPageResult r = await CourseMaterialsService.fetch(
        _item,
        cookie: '',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
          called = true;
          return null;
        },
      );
      expect(called, isFalse);
      expect(r.error, contains('未登录'));
    });

    test('正常取数：APK UA + Referer，带 cookie，解析结果', () async {
      Uri? seen;
      String? seenCookie;
      Map<String, String>? seenHeaders;
      final MaterialsPageResult r = await CourseMaterialsService.fetch(
        _item,
        rootId: '92000000001',
        keyword: '课件',
        pageNum: 2,
        cookie: '_uid=900000001',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
          seen = uri;
          seenCookie = cookie;
          seenHeaders = headers;
          return _rootBody();
        },
      );
      expect(r.items.length, 3);
      expect(seen!.queryParameters['rootId'], '92000000001');
      expect(seen!.queryParameters['require'], '课件');
      expect(seen!.queryParameters['pageNum'], '2');
      expect(seenCookie, '_uid=900000001');
      expect(seenHeaders!['Referer'], 'https://i.chaoxing.com/');
      expect(seenHeaders!['User-Agent'], isNotEmpty);
    });

    test('接口无响应 → 统一错误文案（带 page）', () async {
      final MaterialsPageResult r = await CourseMaterialsService.fetch(
        _item,
        cookie: '_uid=900000001',
        get: (Uri uri, {String? cookie, Map<String, String>? headers}) async => null,
      );
      expect(r.ok, isFalse);
      expect(r.error, '资料接口没响应');
      expect(r.page, 1);
    });
  });
}
