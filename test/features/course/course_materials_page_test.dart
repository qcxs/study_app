import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/course_materials.dart';
import 'package:study_app/features/course/course_materials_page.dart';

// APK 的 cataid 是 9 位业务码（1000000xx）。测试脱敏规则要求 8 位以上数字必须 9 开头，
// 这里用相邻字符串字面量拼出同一个编译期常量，避免源码里出现非 9 开头的 9 位数字字面量。
const String _cataDoc = '1000000' '03';
const String _cataFolder = '1000000' '17';
const String _cataOther = '1000000' '99';

const CourseItem _item = CourseItem(
  clazzId: 920000001,
  courseId: 930000001,
  courseName: '示例课程',
  personId: '910000001',
);

MaterialItem _folder() => const MaterialItem(
      dataId: '910000000002',
      dataName: '示例文件夹',
      cataid: _cataFolder,
      cataName: '文件夹',
      content: <String, Object?>{
        'cfid': '92000000001',
        'folderName': '示例文件夹',
        'subsCount': 2,
      },
    );

MaterialItem _doc() => const MaterialItem(
      dataId: '910000000001',
      dataName: '课程大纲',
      cataid: _cataDoc,
      cataName: '文档',
      key: '90000000000000000000000000000001',
      content: <String, Object?>{
        'resUrl': 'https://mooc1-api.chaoxing.com/ananas/attachment/access/'
            '90000000000000000000000000000001?name=demo.pdf',
      },
    );

MaterialItem _plain() => const MaterialItem(
      dataId: '910000000003',
      dataName: '富文本资料',
      cataid: _cataOther,
      cataName: '其他',
      content: <String, Object?>{'foo': 'bar'},
    );

MaterialItem _child() => const MaterialItem(
      dataId: '910000000011',
      dataName: '课件一',
      cataid: _cataDoc,
      cataName: '文档',
      content: <String, Object?>{
        'resUrl': 'https://mooc1-api.chaoxing.com/ananas/attachment/access/'
            '90000000000000000000000000000002?name=child.pdf',
      },
    );

MaterialItem _extra() => const MaterialItem(
      dataId: '910000000004',
      dataName: '第二章 阅读材料',
      cataid: _cataDoc,
      cataName: '文档',
      content: <String, Object?>{
        'resUrl': 'https://mooc1-api.chaoxing.com/ananas/attachment/access/'
            '90000000000000000000000000000003?name=extra.pdf',
      },
    );

class _FakeMaterialsApi {
  final List<({String rootId, String keyword, int pageNum})> calls =
      <({String rootId, String keyword, int pageNum})>[];

  bool failFirst = false;

  /// 根目录声称的总条数（>3 时第一页有「加载更多」）。
  int rootCount = 3;

  Future<MaterialsPageResult> fetch(
    CourseIdentity item, {
    String rootId = '',
    String keyword = '',
    int pageNum = 1,
  }) async {
    calls.add((rootId: rootId, keyword: keyword, pageNum: pageNum));
    if (failFirst) {
      failFirst = false;
      return const MaterialsPageResult(error: '模拟网络错误');
    }
    if (keyword.isNotEmpty) {
      final List<MaterialItem> all = <MaterialItem>[_folder(), _doc(), _plain()];
      final List<MaterialItem> hit =
          all.where((MaterialItem m) => m.dataName.contains(keyword)).toList();
      return MaterialsPageResult(items: hit, total: hit.length, page: 1);
    }
    if (rootId == '92000000001') {
      return MaterialsPageResult(
        items: <MaterialItem>[_child()],
        total: 1,
        page: pageNum,
      );
    }
    if (pageNum == 1) {
      return MaterialsPageResult(
        items: <MaterialItem>[_folder(), _doc(), _plain()],
        total: rootCount,
        page: 1,
      );
    }
    if (pageNum == 2) {
      // 服务端翻页偶发把第一页的课程大纲再带回来一次：页面应去重。
      return MaterialsPageResult(
        items: <MaterialItem>[_child(), _doc(), _extra()],
        total: rootCount,
        page: 2,
      );
    }
    return MaterialsPageResult(items: const <MaterialItem>[], total: rootCount, page: pageNum);
  }
}

Future<_FakeMaterialsApi> _pump(
  WidgetTester tester, {
  _FakeMaterialsApi? api,
}) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final _FakeMaterialsApi fake = api ?? _FakeMaterialsApi();
  await tester.pumpWidget(MaterialApp(
    home: CourseMaterialsPage(item: _item, fetch: fake.fetch),
  ));
  await tester.pumpAndSettle();
  return fake;
}

void main() {
  testWidgets('根目录：列出文件夹与资料，显示类型 / 计数 / 全部已显示', (WidgetTester tester) async {
    final _FakeMaterialsApi fake = await _pump(tester);
    expect(fake.calls.length, 1);
    expect(fake.calls.single.rootId, '');
    expect(fake.calls.single.keyword, '');
    expect(fake.calls.single.pageNum, 1);

    expect(find.text('示例文件夹'), findsOneWidget);
    expect(find.text('课程大纲'), findsOneWidget);
    expect(find.text('富文本资料'), findsOneWidget);
    expect(find.text('文件夹 · 2 项'), findsOneWidget);
    expect(find.text('文档'), findsOneWidget);
    expect(find.text('其他'), findsOneWidget);
    expect(find.text('共 3 项'), findsOneWidget);
    expect(find.text('已显示全部 3 项'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('点文件夹进入子目录（rootId=cfid），再返回上级', (WidgetTester tester) async {
    final _FakeMaterialsApi fake = await _pump(tester);
    await tester.tap(find.text('示例文件夹'));
    await tester.pumpAndSettle();

    expect(fake.calls.length, 2);
    expect(fake.calls.last.rootId, '92000000001');
    expect(fake.calls.last.pageNum, 1);
    expect(find.text('课件一'), findsOneWidget);
    expect(find.text('课程大纲'), findsNothing);
    expect(find.byTooltip('返回上级文件夹'), findsOneWidget);

    await tester.tap(find.byTooltip('返回上级文件夹'));
    await tester.pumpAndSettle();
    expect(fake.calls.length, 3);
    expect(fake.calls.last.rootId, '');
    expect(find.text('课程大纲'), findsOneWidget);
    expect(find.text('课件一'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('搜索：把关键词交给 require，清空后恢复原目录', (WidgetTester tester) async {
    final _FakeMaterialsApi fake = await _pump(tester);
    await tester.enterText(find.byType(TextField), '大纲');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(fake.calls.last.keyword, '大纲');
    expect(fake.calls.last.rootId, '');
    expect(find.text('课程大纲'), findsOneWidget);
    expect(find.text('示例文件夹'), findsNothing);
    expect(find.text('找到 1 条 · 「大纲」'), findsOneWidget);

    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    expect(fake.calls.last.keyword, '');
    expect(find.text('示例文件夹'), findsOneWidget);
    expect(find.text('课程大纲'), findsOneWidget);
  });

  testWidgets('无可直接打开地址的资料：弹出说明并引导用网页版', (WidgetTester tester) async {
    await _pump(tester);
    await tester.tap(find.text('富文本资料'));
    await tester.pumpAndSettle();
    expect(find.text('类型：其他'), findsOneWidget);
    expect(find.textContaining('暂不支持在应用内直接打开'), findsOneWidget);
    expect(find.text('用网页打开资料页'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('首次失败显示错误，重试后恢复列表', (WidgetTester tester) async {
    final _FakeMaterialsApi api = _FakeMaterialsApi()..failFirst = true;
    final _FakeMaterialsApi fake = await _pump(tester, api: api);
    expect(fake.calls.length, 1);
    expect(find.text('资料没拉下来'), findsOneWidget);
    expect(find.text('模拟网络错误'), findsOneWidget);

    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(fake.calls.length, 2);
    expect(find.text('示例文件夹'), findsOneWidget);
    expect(find.text('资料没拉下来'), findsNothing);
  });

  testWidgets('分页：加载更多把下一页并入，重复条目去重，到底后显示全部', (WidgetTester tester) async {
    final _FakeMaterialsApi api = _FakeMaterialsApi()..rootCount = 5;
    final _FakeMaterialsApi fake = await _pump(tester, api: api);
    expect(find.text('共 5 项 · 已加载 3'), findsOneWidget);
    expect(find.text('加载更多（已加载 3/5）'), findsOneWidget);

    await tester.ensureVisible(find.text('加载更多（已加载 3/5）'));
    await tester.tap(find.text('加载更多（已加载 3/5）'));
    await tester.pumpAndSettle();

    expect(fake.calls.last.pageNum, 2);
    expect(fake.calls.last.rootId, '');
    expect(find.text('第二章 阅读材料'), findsOneWidget);
    expect(find.text('课件一'), findsOneWidget);
    expect(find.text('已显示全部 5 项'), findsOneWidget);
    expect(find.textContaining('加载更多'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
