import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:study_app/core/settings/app_paths.dart';
import 'package:study_app/core/settings/app_store.dart';
import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/platform/image_cache.dart';
import 'package:study_app/core/ui/cx_image.dart';

/// 缓存层（课程列表 + 图片）的纯数据 / 落盘行为。
///
/// 用临时目录顶替真实数据目录，不碰 `%APPDATA%`；网络一律用注入替身。
void main() {
  late Directory tmp;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('study_app_cache_test');
    AppPaths.debugSetDataDir(tmp.path);
    await AppStore.instance.init();
  });

  tearDownAll(() {
    AppPaths.debugSetDataDir(null);
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {
      // 忽略
    }
  });

  /// 一份最小可解析的课程列表响应（真实接口的裁剪版）。
  String body({int studentCount = 10, String name = '示例课程'}) => '''
{"result":1,"channelList":[
  {"cfid":-1,"content":{
    "id":920000001,"cpi":"910000001","name":"示例班级2301","isstart":true,
    "beginDate":"2026-01-01","studentcount":$studentCount,
    "course":{"data":[{"id":930000001,"name":"$name","teacherfactor":"张老师",
      "schools":"示例大学",
      "imageurl":"https://p.ananas.chaoxing.com/star3/origin/90000000000000000000000000000001.jpg"}]}}}
]}
''';

  group('CourseListResult 落盘与差异', () {
    test('encode/decode 往返保留课程与文件夹', () {
      final CourseListResult parsed = CourseService.parse(body(), fetchedAt: 123);
      expect(parsed.courses, hasLength(1));

      final CourseListResult? back = CourseListResult.decode(parsed.encode());
      expect(back, isNotNull);
      expect(back!.courses, hasLength(1));
      expect(back.courses.first.courseId, 930000001);
      expect(back.courses.first.clazzId, 920000001);
      expect(back.courses.first.title, '示例课程');
      expect(back.courses.first.personId, '910000001');
      expect(back.fetchedAt, 123);
      expect(back.fromCache, isTrue);
    });

    test('坏数据当没缓存（不抛）', () {
      expect(CourseListResult.decode(''), isNull);
      expect(CourseListResult.decode('not json'), isNull);
      expect(CourseListResult.decode('{"courses":1}'), isNull);
    });

    test('diff：新增 / 变更 / 移除按 clazzId 算', () {
      final CourseListResult older =
          CourseService.parse(body(), fetchedAt: 1);
      // 同一门课人数变了 → updated
      final CourseListResult newer =
          CourseService.parse(body(studentCount: 11), fetchedAt: 2);
      final CourseDiff d = newer.diff(older);
      expect(d.updated, <int>[920000001]);
      expect(d.added, isEmpty);
      expect(d.removed, isEmpty);
      expect(d.isEmpty, isFalse);
      expect(d.describe(), contains('变更 1'));

      // 完全相同 → 空 diff（这是「不重建列表」的依据）
      expect(newer.diff(newer).isEmpty, isTrue);

      // 空缓存 → 全算新增
      final CourseDiff first = newer.diff(null);
      expect(first.added, <int>[920000001]);

      // 新结果为空 → 全部移除
      final CourseDiff cleared = CourseListResult.empty.diff(older);
      expect(cleared.removed, <int>[920000001]);
    });

    test('isStale / ageLabel：十分钟内算新鲜', () {
      final int now = DateTime.now().millisecondsSinceEpoch;
      final CourseListResult fresh =
          CourseService.parse(body(), fetchedAt: now).copyWith(fetchedAt: now);
      expect(fresh.isStale, isFalse);
      expect(fresh.ageLabel, '刚刚');

      final CourseListResult old =
          CourseService.parse(body(), fetchedAt: now - 3600 * 1000)
              .copyWith(fetchedAt: now - 3600 * 1000);
      expect(old.isStale, isTrue);
      expect(old.ageLabel, '1 小时前');

      expect(CourseListResult.empty.isStale, isTrue);
    });
  });

  group('CourseService 缓存与增量', () {
    setUp(() async {
      await CourseService.clearCache();
      CourseService.lastResult = null;
    });

    test('第一次走网络，第二次命中缓存（不打网络）', () async {
      int calls = 0;
      Future<String?> get(Uri uri,
          {String? cookie, Map<String, String>? headers}) async {
        calls++;
        return body();
      }

      final CourseListResult first =
          await CourseService.fetch(get: get, cookie: 'x');
      expect(calls, 1);
      expect(first.courses, hasLength(1));
      expect(first.fromCache, isFalse);
      expect(first.changes?.added, <int>[920000001]); // 首次 = 全部新增

      final CourseListResult second =
          await CourseService.fetch(get: get, cookie: 'x');
      expect(calls, 1, reason: '十分钟内应直接命中缓存');
      expect(second.fromCache, isTrue);
    });

    test('force 强刷会再打一次，并把差异算出来', () async {
      int calls = 0;
      String current = body();
      Future<String?> get(Uri uri,
          {String? cookie, Map<String, String>? headers}) async {
        calls++;
        return current;
      }

      await CourseService.fetch(get: get, cookie: 'x');
      expect(calls, 1);

      current = body(studentCount: 12);
      final CourseListResult forced =
          await CourseService.fetch(get: get, cookie: 'x', force: true);
      expect(calls, 2);
      expect(forced.changes?.updated, <int>[920000001]);
      expect(forced.changes?.describe(), contains('变更 1'));
    });

    test('没变化时 diff 为空（UI 据此不重建）', () async {
      await CourseService.fetch(
        get: (Uri u, {String? cookie, Map<String, String>? headers}) async => body(),
        cookie: 'x',
      );
      final CourseListResult again = await CourseService.fetch(
        get: (Uri u, {String? cookie, Map<String, String>? headers}) async => body(),
        cookie: 'x',
        force: true,
      );
      expect(again.changes?.isEmpty, isTrue);
    });

    test('网络失败但手里有缓存 → 保留列表，只挂错误', () async {
      await CourseService.fetch(
        get: (Uri u, {String? cookie, Map<String, String>? headers}) async => body(),
        cookie: 'x',
      );
      final CourseListResult broken = await CourseService.fetch(
        get: (Uri u, {String? cookie, Map<String, String>? headers}) async => null,
        cookie: 'x',
        force: true,
      );
      expect(broken.courses, hasLength(1), reason: '别把界面从有变无');
      expect(broken.error, isNotNull);
      expect(broken.fromCache, isTrue);
    });

    test('未登录（没有 cookie）时不当成"空课表覆盖缓存"', () async {
      await CourseService.fetch(
        get: (Uri u, {String? cookie, Map<String, String>? headers}) async => body(),
        cookie: 'x',
      );
      final CourseListResult none = await CourseService.fetch(force: true);
      expect(none.error, isNotNull);
      expect(none.courses, hasLength(1));
      // 缓存还在，下一次仍能读到
      expect(CourseService.cached()?.courses, hasLength(1));
    });
  });

  // 图片缓存使用成熟依赖（flutter_cache_manager + cached_network_image）。
  // 下载/落盘/淘汰/并发去重都由它负责，这里只验「我们提供的配置」没走样。
  group('图片缓存（成熟依赖）', () {
    setUp(() async {
      AppPaths.debugSetDataDir(
          '${Directory.systemTemp.path}${Platform.pathSeparator}cx_cache_test');
      // 元数据（meta.json）与缓存文件都落在上面这个临时目录，
      // 不碰 path_provider（测试环境没有它的实现）。
      await CxImageCache.init();
    });
    tearDown(() => AppPaths.debugSetDataDir(null));

    test('管理器是单例，配置与常量一致', () {
      final manager = CxImageCache.manager;
      expect(identical(manager, CxImageCache.manager), isTrue);
      expect(manager.config.cacheKey, CxImageCache.cacheKey);
      expect(manager.config.stalePeriod, CxImageCache.stalePeriod);
      expect(manager.config.maxNrOfCacheObjects, CxImageCache.maxObjects);
      // 7 天过期 + 800 个对象：课程封面那种小图约 8MB 上限
      expect(CxImageCache.stalePeriod, const Duration(days: 7));
      expect(CxImageCache.maxObjects, 800);
    });

    test('目录落在 App 数据目录下（不是系统临时目录）', () async {
      final String? dir = await CxImageCache.directoryPath();
      expect(dir, isNotNull);
      expect(dir!.endsWith('imgcache'), isTrue);
      expect(dir, contains('cx_cache_test'));
      expect(Directory(dir).existsSync(), isTrue);
    });

    test('空目录的占用是 0', () async {
      final ({int files, int bytes}) s = await CxImageCache.stats();
      expect(s.files, 0);
      expect(s.bytes, 0);
    });
  });

  group('CxImage 渲染', () {
    testWidgets('关网时直接给 fallback（不发请求）', (WidgetTester tester) async {
      CxImage.networkEnabled = false;
      addTearDown(() => CxImage.networkEnabled = true);
      await tester.pumpWidget(const MaterialApp(
        home: Center(
          child: CxImage(
            url: 'https://example.com/x.png',
            width: 40,
            height: 40,
            fallback: Text('占位'),
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('占位'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });
  });
}
