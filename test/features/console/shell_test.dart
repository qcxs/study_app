import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/ua/cx_target.dart';
import 'package:study_app/core/ua/ua_presets.dart';
import 'package:study_app/features/course/course_tab.dart';
import 'package:study_app/features/profile/profile_tab.dart';
import 'package:study_app/features/console/bridge_test_page.dart';
import 'package:study_app/features/console/favorites.dart';

/// UI 结构测试：只测不依赖真 WebView 的部分（纯 Widget / 纯数据）。
/// 网页控制台要真 WebView 后端，放进 layout_test（注入 StubWebHost）与命令行探针。
void main() {
  group('网页入口：分端成对（UA 与链接一起切）', () {
    test('首页与课程列表都声明了 PC / 手机两套链接', () {
      expect(CxTargets.home.pcUrl, 'https://i.chaoxing.com');
      // 首页也是两端不同页：PC 门户 / 移动端 phone 版课程列表（同域不会自动变移动版）
      expect(CxTargets.home.paired, isTrue);
      expect(
        CxTargets.home.urlFor(CxSurface.mobile),
        'https://mooc1.chaoxing.com/course/phone/courselisthead',
      );
      expect(CxTargets.home.urlFor(CxSurface.mobile),
          isNot(CxTargets.home.urlFor(CxSurface.pc)));
      // 移动端课程列表是独立页面（带桥的 phone 版），PC 端是门户
      expect(CxTargets.courseList.paired, isTrue);
      expect(CxTargets.courseList.urlFor(CxSurface.pc), 'https://i.chaoxing.com');
      expect(
        CxTargets.courseList.urlFor(CxSurface.mobile),
        contains('/course/phone/courselisthead'),
      );
    });

    test('没有移动端页的入口如实标成 fallback（沿用 PC 链，不假装成对）', () {
      final CxTarget discuss = CxTargets.discuss(
        const CourseLinks(
          courseId: 930000001,
          clazzId: 920000001,
          cpi: '910000001',
          enc: '90000000000000000000000000000001',
          openc: '90000000000000000000000000000002',
        ),
      );
      expect(discuss.paired, isFalse);
      expect(discuss.isFallback(CxSurface.mobile), isTrue);
      expect(discuss.urlFor(CxSurface.mobile), discuss.urlFor(CxSurface.pc));
      expect(discuss.urlFor(CxSurface.pc), contains('/bbscircle/grouptopic'));
    });

    test('课程内四入口：PC 留 v1，手机端纯参数可拼', () {
      const CourseLinks links = CourseLinks(
        courseId: 930000001,
        clazzId: 920000001,
        cpi: '910000001',
        enc: '90000000000000000000000000000001',
        openc: '90000000000000000000000000000002',
      );

      // 作业：PC = v1 getAllWork；手机 = mooc-ans/work/task-list（curTop=1）
      final CxTarget work = CxTargets.work(links);
      expect(work.paired, isTrue);
      expect(work.urlFor(CxSurface.pc), contains('/work/getAllWork'));
      expect(work.urlFor(CxSurface.mobile), contains('/mooc-ans/work/task-list'));
      expect(work.urlFor(CxSurface.mobile), contains('classId=920000001'));
      expect(work.urlFor(CxSurface.mobile), contains('curTop=1'));

      // 考试：PC = v1 exam-ans/test；手机 = exam/phone/task-list（cpi 恒 0，curTop=2）
      final CxTarget exam = CxTargets.exam(links);
      expect(exam.paired, isTrue);
      expect(exam.urlFor(CxSurface.pc), contains('/exam-ans/exam/test'));
      expect(exam.urlFor(CxSurface.mobile), contains('/exam-ans/exam/phone/task-list'));
      expect(exam.urlFor(CxSurface.mobile), contains('cpi=0'));
      expect(exam.urlFor(CxSurface.mobile), contains('curTop=2'));

      // 资料：PC = v1 coursedata；手机 = phone/data（不带 cpi）
      final CxTarget data = CxTargets.data(links);
      expect(data.paired, isTrue);
      expect(data.urlFor(CxSurface.pc), contains('/mooc-ans/coursedata'));
      expect(data.urlFor(CxSurface.mobile), contains('/phone/data'));
      expect(data.urlFor(CxSurface.mobile), contains('ut=s'));
      expect(data.urlFor(CxSurface.mobile), isNot(contains('cpi=')));
    });

    test('课程首页：PC 走 v1 万能入口，手机走 widget-course（courseName 要编码）', () {
      const CourseItem item = CourseItem(
        clazzId: 920000001,
        courseId: 930000001,
        courseName: '示例课程',
        personId: '910000001',
      );
      final CxTarget home = CxTargets.courseHome(item);
      expect(home.paired, isTrue);
      expect(home.urlFor(CxSurface.pc), contains('/visit/stucoursemiddle'));
      final String mobile = home.urlFor(CxSurface.mobile);
      expect(mobile, contains('widget-course.chaoxing.com'));
      expect(mobile, contains('classId=920000001'));
      expect(mobile, contains('cpi=910000001'));
      // 课程名要 URL 编码，不能出现裸中文
      expect(mobile, isNot(contains('示例课程')));
      expect(Uri.parse(mobile).queryParameters['courseName'], '示例课程');
    });

    test('任务面板是移动端独立页（两端链接不同）', () {
      final CxTarget tasks = CxTargets.tasks(
        const CourseRef(clazzId: 920000001, courseId: 930000001),
      );
      expect(tasks.paired, isTrue);
      expect(tasks.urlFor(CxSurface.mobile), contains('mobilelearn.chaoxing.com'));
      expect(tasks.urlFor(CxSurface.pc), isNot(contains('mobilelearn')));
    });

    test('内置收藏：首页 + 手机端网页 + 桥测试页', () {
      final List<WebFavorite> items = WebFavorites.defaults();
      expect(
        items.map((WebFavorite f) => f.id),
        <String>['home', 'phone-list', 'bridge-test'],
      );
      // 首页跟随全局设置；手机端网页钉死手机档；桥测试页是伪地址，走 loadHtml
      expect(items.first.policy, UaPolicy.follow);
      expect(items.first.url, 'https://i.chaoxing.com');
      final WebFavorite phone =
          items.firstWhere((WebFavorite f) => f.id == 'phone-list');
      expect(phone.title, '手机端网页');
      expect(phone.policy, UaPolicy.mobile);
      expect(items.last.url, kBridgeTestUrl);
    });

    test('内置收藏不可删、URL 语义明确', () {
      for (final WebFavorite f in WebFavorites.defaults()) {
        expect(f.fixed, isTrue, reason: f.id);
        expect(f.title.isNotEmpty, isTrue);
        // 内置测试页是伪地址（走 loadHtml），其余必须是 https
        if (f.url == kBridgeTestUrl) continue;
        expect(f.url, startsWith('https://'), reason: f.id);
      }
    });

    test('收藏项 JSON 往返一致（含 policy / icon）', () {
      const WebFavorite f = WebFavorite(
        id: 'exam-pc',
        title: '考试（PC 版）',
        url: 'https://mooc1.chaoxing.com/example',
        icon: 'desktop_windows',
        policy: UaPolicy.pcExam,
        fixed: true,
      );
      final WebFavorite? back = WebFavorite.fromJson(f.toJson());
      expect(back, isNotNull);
      expect(back!.id, f.id);
      expect(back.policy, UaPolicy.pcExam);
      expect(back.icon, f.icon);
      expect(back.fixed, isTrue);
    });

    test('坏数据不会崩：fromJson 对非 Map / 缺 url 返回 null', () {
      expect(WebFavorite.fromJson(null), isNull);
      expect(WebFavorite.fromJson('x'), isNull);
      expect(WebFavorite.fromJson(<String, Object?>{'title': 'x'}), isNull);
    });

    test('收藏当前页不再崩：空列表也能 add，且按 URL 去重', () async {
      // 回归：曾经 userFavorites() 返回 const 空列表 → add() 里 insert 抛
      // Unsupported operation: Cannot add to an unmodifiable list
      const String url = 'https://example.com/regression-add';
      await WebFavorites.add(title: '测试', url: url);
      final List<WebFavorite> afterFirst = WebFavorites.userFavorites();
      expect(afterFirst.where((WebFavorite f) => f.url == url).length, 1);

      await WebFavorites.add(title: '测试2', url: url); // 同 URL 应被忽略
      expect(WebFavorites.userFavorites().where((WebFavorite f) => f.url == url).length, 1);

      final WebFavorite added =
          WebFavorites.userFavorites().firstWhere((WebFavorite f) => f.url == url);
      await WebFavorites.remove(added.id);
      expect(WebFavorites.userFavorites().any((WebFavorite f) => f.url == url), isFalse);
    });

    test('内置桥测试页在收藏夹里（走 loadHtml 的伪地址）', () {
      final WebFavorite? page = WebFavorites.defaults()
          .where((WebFavorite f) => f.url == kBridgeTestUrl)
          .firstOrNull;
      expect(page, isNotNull);
      expect(page!.title, contains('桥测试页'));
      expect(page.fixed, isTrue);
    });
  });

  group('我的（登录 + 设置入口）', () {
    testWidgets('未登录：给登录入口 + 设置入口，设置内容不在本页', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(500, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: ProfileTab()));
      await tester.pumpAndSettle();

      expect(find.text('未登录'), findsOneWidget);
      expect(find.text('登录'), findsWidgets);
      expect(find.text('设置'), findsOneWidget);
      // 设置已抽成独立页：本页不该再平铺分组
      expect(find.text('客户端身份（UA）'), findsNothing);
      expect(find.textContaining('agentCode'), findsNothing);
    });

    testWidgets('点「设置」进独立页：分组齐全，UA 只有两端', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(500, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: ProfileTab()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();

      expect(find.text('账号'), findsWidgets);
      expect(find.text('客户端身份（UA）'), findsOneWidget);
      expect(find.text('网页与登录'), findsOneWidget);
      expect(find.text('运行环境'), findsOneWidget);
      expect(find.text('能力矩阵'), findsOneWidget);

      // 进 UA 分组：只剩手机端 / PC 端
      await tester.tap(find.text('客户端身份（UA）'));
      await tester.pumpAndSettle();
      expect(find.text('手机端'), findsWidgets);
      expect(find.text('PC 端'), findsWidgets);
      expect(find.text('自动'), findsNothing, reason: '「自动」档已取消');
      expect(find.text('自定义'), findsNothing, reason: '「自定义」档已取消');
    });
  });

  group('课程（原生页）', () {
    testWidgets('没登录时不发请求，直接引导去「我的」登录', (WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: CourseTab()));
      await tester.pump();
      expect(find.text('先登录'), findsOneWidget);
      expect(find.text('去我的登录'), findsOneWidget);
      expect(find.text('网页版课程'), findsOneWidget);
      expect(find.textContaining('未登录'), findsWidgets);
      expect(find.textContaining('规划中'), findsNothing);
    });
  });
}
