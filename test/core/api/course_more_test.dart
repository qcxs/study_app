import 'package:flutter_test/flutter_test.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/course_more.dart';

/// 课程「更多」导航的解析 / 深链回归。
///
/// 夹具是从 App 的 WebView 里抓下来的**真实 HTML 片段**
/// （示例课程，v2 课程页 `mooc2-ans/mycourse/stu`），只裁掉了图标和多余空白。
const String _navHtml = '''
<ul>
 <li  openType="0" dataname="ai_workbench" pageHeader="21" id="nav_920000011" data="920000011" needRedirect="0" shownewmark="0">
  <a href="javascript:void(0);" title="AI助教" data-url="https://mooc1.chaoxing.com/course-ans/ai/getStuAiWorkBench?courseId=930000004&clazzId=920000010&cpi=910000001&ut=s">
  <span class="tag_new"><span class="nav_content">AI助教</span></span></a></li>
 <li  openType="0" dataname="hd" pageHeader="0" class="curNav" id="nav_62632" data="62632" needRedirect="0" shownewmark="0">
  <a href="javascript:void(0);" title="任务" data-url="https://mobilelearn.chaoxing.com/page/active/stuActiveList">
  <span class="tag_new"><span class="nav_content">任务</span></span></a></li>
 <li  openType="0" dataname="zj" pageHeader="1" id="nav_62633" data="62633" needRedirect="0" shownewmark="0">
  <a href="javascript:void(0);" title="章节" data-url="/mooc2-ans/mycourse/studentcourse">
  <span class="tag_new"><span class="nav_content">章节</span></span></a></li>
 <li  openType="0" dataname="tl" pageHeader="2" id="nav_62634" data="62634" needRedirect="0" shownewmark="0">
  <a href="javascript:void(0);" title="讨论" data-url="https://groupweb.chaoxing.com/course/topic/topicList">
  <span class="tag_new"><span class="nav_content">讨论</span></span></a></li>
 <li  openType="0" dataname="zy" pageHeader="8" id="nav_62635" data="62635" needRedirect="0" shownewmark="0">
  <a href="javascript:void(0);" title="作业" data-url="https://mooc1.chaoxing.com/mooc2/work/list">
  <span class="tag_new"><span class="nav_content">作业</span></span></a></li>
 <li  openType="0" dataname="ks" pageHeader="9" id="nav_62636" data="62636" needRedirect="0" shownewmark="0">
  <a href="javascript:void(0);" title="考试" data-url="https://mooc1.chaoxing.com/exam-ans/mooc2/exam/exam-list">
  <span class="tag_new"><span class="nav_content">考试</span></span></a></li>
 <li  openType="0" dataname="zl" pageHeader="3" id="nav_62637" data="62637" needRedirect="0" shownewmark="0">
  <a href="javascript:void(0);" title="资料" data-url="/mooc2-ans/coursedata/stu-datalist">
  <span class="tag_new"><span class="nav_content">资料</span></span></a></li>
 <li  openType="0" dataname="ctj" pageHeader="4" id="nav_62638" data="62638" needRedirect="0" shownewmark="0">
  <a href="javascript:void(0);" title="错题集" data-url="/mooc2-ans/wrongque/page">
  <span class="tag_new"><span class="nav_content">错题集</span></span></a></li>
 <li  openType="0" dataname="cj" pageHeader="6" id="nav_62639" data="62639" needRedirect="0" shownewmark="0">
  <a href="javascript:void(0);" title="学习记录" data-url="https://stat2-ans.chaoxing.com/study-data/index">
  <span class="tag_new"><span class="nav_content">学习记录</span></span></a></li>
 <li  openType="1" dataname="zsd" pageHeader="12" id="nav_62640" data="62640" needRedirect="0" shownewmark="0">
  <a href="javascript:void(0);" title="课程图谱" data-url="/topic-ans/knowgraph/index.html#/knowledgeMapTempPage">
  <span class="tag_new"><span class="nav_content">课程图谱</span></span></a></li>
</ul>
''';

const String _v2Base =
    'https://mooc2-ans.chaoxing.com/mooc2-ans/mycourse/stu'
    '?courseid=930000004&clazzid=920000010&cpi=910000001'
    '&enc=54e840579a26d5d0cfd1ec24717eba8c&t=1797146203452&v=2&hideHead=';

void main() {
  group('parseNav（v2 课程页导航）', () {
    test('10 项全解析出来，顺序与服务端一致', () {
      final List<CourseMoreEntry> nav = CourseMoreService.parseNav(_navHtml);
      expect(nav.length, 10);
      expect(nav.map((CourseMoreEntry e) => e.title).toList(), <String>[
        'AI助教', '任务', '章节', '讨论', '作业',
        '考试', '资料', '错题集', '学习记录', '课程图谱',
      ]);
      expect(nav.map((CourseMoreEntry e) => e.dataname).toList(), <String>[
        'ai_workbench', 'hd', 'zj', 'tl', 'zy',
        'ks', 'zl', 'ctj', 'cj', 'zsd',
      ]);
    });

    test('pageHeader 与 data-url 都要带出来（深链和能力判断都靠它）', () {
      final Map<String, CourseMoreEntry> byName = <String, CourseMoreEntry>{
        for (final CourseMoreEntry e in CourseMoreService.parseNav(_navHtml))
          e.dataname: e,
      };
      expect(byName['zl']!.pageHeader, 3);
      expect(byName['zl']!.dataUrl, '/mooc2-ans/coursedata/stu-datalist');
      expect(byName['ctj']!.pageHeader, 4);
      expect(byName['ctj']!.dataUrl, '/mooc2-ans/wrongque/page');
      expect(byName['cj']!.pageHeader, 6);
      expect(byName['cj']!.dataUrl, 'https://stat2-ans.chaoxing.com/study-data/index');
      expect(byName['zy']!.pageHeader, 8);
      expect(byName['ks']!.pageHeader, 9);
    });

    test('没有 title 时退回 nav_content；缺 dataname/pageHeader 的跳过', () {
      const String html = '''
<li dataname="ktbj" pageHeader="5"><a href="javascript:;"><span class="tag_new">
  <span class="nav_content">课堂笔记</span></span></a></li>
<li pageHeader="7"><a title="没有 dataname"></a></li>
<li dataname="x"><a title="没有 pageHeader"></a></li>
''';
      final List<CourseMoreEntry> nav = CourseMoreService.parseNav(html);
      expect(nav.length, 1);
      expect(nav.single.title, '课堂笔记');
      expect(nav.single.pageHeader, 5);
    });

    test('重复的 dataname+pageHeader 只留一条', () {
      const String html = '''
<li dataname="zl" pageHeader="3"><a title="资料"></a></li>
<li dataname="zl" pageHeader="3"><a title="资料（重复）"></a></li>
''';
      expect(CourseMoreService.parseNav(html).length, 1);
    });

    test('不是课程页 HTML → 空表（调用方报错，不猜）', () {
      expect(CourseMoreService.parseNav('<html><body>温馨提示</body></html>'), isEmpty);
      expect(CourseMoreService.parseNav(''), isEmpty);
    });
  });

  group('深链（pageHeader 是 v2 页面的路由）', () {
    test('换 pageHeader 保留全部 token', () {
      final String u = CourseMoreService.deepUrl(_v2Base, 3);
      final Uri uri = Uri.parse(u);
      expect(uri.host, 'mooc2-ans.chaoxing.com');
      expect(uri.queryParameters['pageHeader'], '3');
      expect(uri.queryParameters['enc'], '54e840579a26d5d0cfd1ec24717eba8c');
      expect(uri.queryParameters['courseid'], '930000004');
      expect(uri.queryParameters['clazzid'], '920000010');
      expect(uri.queryParameters['cpi'], '910000001');
      expect(uri.queryParameters['v'], '2');
    });

    test('已有 pageHeader 时被覆盖，不重复叠加', () {
      final String base = '${_v2Base}0';
      final String u = CourseMoreService.deepUrl(base, 4);
      expect(u.split('pageHeader=').length, 2, reason: '只能出现一次');
      expect(Uri.parse(u).queryParameters['pageHeader'], '4');
      // 顺序无关：两个 token 都还在
      expect(u, contains('enc=54e840579a26d5d0cfd1ec24717eba8c'));
    });

    test('stripPageHeader 得到干净基址', () {
      final String base = CourseMoreService.stripPageHeader('${_v2Base}0');
      expect(base.contains('pageHeader'), isFalse);
      expect(base, contains('enc=54e840579a26d5d0cfd1ec24717eba8c'));
    });

    test('base 不是 URL 时原样返回（不抛）', () {
      expect(CourseMoreService.deepUrl('', 3), '');
      expect(CourseMoreService.deepUrl('not a url', 3), 'not a url');
    });
  });

  group('入口地址与取数', () {
    const CourseLinks links = CourseLinks(
      courseId: 930000004,
      clazzId: 920000010,
      cpi: '910000001',
      enc: '286faea09a34ffd0366b8df978376ecf',
      openc: '4b5533e85f1f224b2f90a2deb3e49d3c',
    );

    test('entryUri 打 v2 入口，带 v1 的 enc/openc', () {
      final Uri u = CourseMoreService.entryUri(links);
      expect(u.toString(), contains('mooc-ans/mycourse/studentcourse'));
      expect(u.queryParameters['courseId'], '930000004');
      expect(u.queryParameters['clazzid'], '920000010');
      expect(u.queryParameters['enc'], '286faea09a34ffd0366b8df978376ecf');
      expect(u.queryParameters['openc'], '4b5533e85f1f224b2f90a2deb3e49d3c');
      expect(u.queryParameters['v'], '2');
      expect(u.queryParameters['fromMiddle'], '1');
    });

    test('fetch：未登录直接给原因，不发请求', () async {
      bool called = false;
      final CourseMoreResult r = await CourseMoreService.fetch(
        const CourseItem(clazzId: 1, courseId: 2, courseName: 'n'),
        cookie: '',
        page: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
          called = true;
          return (body: null, finalUri: uri);
        },
      );
      expect(called, isFalse);
      expect(r.error, contains('未登录'));
    });

    test('fetch：302 后的地址作为基址，导航来自 body', () async {
      final CourseMoreResult r = await CourseMoreService.fetch(
        const CourseItem(clazzId: 920000010, courseId: 930000004, courseName: '示例课程'),
        cookie: '_uid=900000001',
        links: links,
        page: (Uri uri, {String? cookie, Map<String, String>? headers}) async {
          expect(uri.toString(), contains('studentcourse'));
          expect(cookie, '_uid=900000001');
          return (body: _navHtml, finalUri: Uri.parse(_v2Base));
        },
      );
      expect(r.ok, isTrue);
      expect(r.v2Base, _v2Base);
      expect(r.entries.length, 10);
      expect(r.entries.first.title, 'AI助教');
    });

    test('fetch：页面没有导航项时给错误，不返回半成品', () async {
      final CourseMoreResult r = await CourseMoreService.fetch(
        const CourseItem(clazzId: 920000010, courseId: 930000004, courseName: 'n'),
        cookie: '_uid=1',
        links: links,
        page: (Uri uri, {String? cookie, Map<String, String>? headers}) async =>
            (body: '<html>温馨提示</html>', finalUri: uri),
      );
      expect(r.ok, isFalse);
      expect(r.error, contains('没有导航项'));
      expect(r.entries, isEmpty);
    });
  });
}