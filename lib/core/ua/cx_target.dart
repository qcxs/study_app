import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/ua/ua_presets.dart';

/// 一个「逻辑入口」= 标题 + **两端链接**。
///
/// 为什么必须成对（[CxSurface] 的说明也见 `ua_presets.dart`）：
/// 学习通的网页分三套入口 —— PC 旧端（`mooc1.chaoxing.com`）、PC 新端
/// （`mooc2-ans`）、移动端（`mobilelearn.chaoxing.com` 那一套）。
/// 它们**互不通用**：只换 UA 不换链接，要么被 302 回首页，要么拿到「温馨提示」
/// 拦截页。所以凡是开网页的地方都走 [CxTarget]，由打开时的档位一次性决定
/// 「用哪条链接 + 配哪条 UA」。
///
/// 现状（诚实标注）：目前只有**移动端任务面板**是验证过可打开的独立页；
/// 其余入口（作业/考试/资料…）在移动端还没有验证过的对应 URL，
/// 这时 [isFallback] 为 true —— 沿用 PC 链、UA 仍按档切，界面上会明确标注。
/// 以后在真机上验出移动端 URL，直接往 [CxTargets] 里补 `mobileUrl` 即可。
class CxTarget {
  const CxTarget({
    required this.key,
    required this.title,
    required this.pcUrl,
    String? mobileUrl,
    this.note = '',
  }) : _mobileUrl = mobileUrl ?? '';

  /// 稳定标识（日志 / 调试面板 / 收藏项用）。
  final String key;

  /// 页面标题（拿不到网页标题前显示它）。
  final String title;

  /// PC 端链接。
  final String pcUrl;

  final String _mobileUrl;

  /// 补充说明（显示在入口提示里，例如「移动端无对应页」）。
  final String note;

  /// 移动端是否有**验证过的**独立页面。
  bool get hasMobilePage => _mobileUrl.isNotEmpty;

  /// 两端是否真的成对（否则移动端会沿用 PC 链）。
  bool get paired => hasMobilePage;

  /// 该端要打开的链接。
  String urlFor(CxSurface surface) {
    if (surface.isPc) return pcUrl;
    return hasMobilePage ? _mobileUrl : pcUrl;
  }

  /// 打开这一端时，是否其实是「借用了另一端的链接」。
  bool isFallback(CxSurface surface) => !surface.isPc && !hasMobilePage;

  Map<String, Object?> toJson() => <String, Object?>{
        'key': key,
        'title': title,
        'pcUrl': pcUrl,
        'mobileUrl': _mobileUrl,
        'paired': paired,
      };

  @override
  String toString() => 'CxTarget($key, paired=$paired)';
}

/// 入口表：**改链接只改这里**。
///
/// ## 两端链接从哪里来
///
/// **手机端**（`mooc1.chaoxing.com/...` 的 phone / task-list 一套）**纯参数可拼**，
/// 只要 `courseId` + `classId`(=我们的 `clazzId`) + `cpi`：
///
/// | 入口 | 说明 |
/// |---|---|
/// | 作业 `mooc-ans/work/task-list` | `cpi` 可填 0 |
/// | 考试 `exam-ans/exam/phone/task-list` | `cpi=0` |
/// | 资料 `phone/data` | 返回课程名 |
/// | 课程首页 `widget-course.chaoxing.com/widget/weixin/stucourse/index` | 需要 `courseName` |
///
/// **PC 端只留 v1**（`mooc1.chaoxing.com` + `enc`/`openc`）：作业/考试/资料标题正确。
/// 新版（`mooc2-ans/mycourse/tch`）**拼不出来** —— 它要 v2 自己签发的 `enc` 和 v2 的 `cpi`，
/// 拿 v1 的 `enc` 拼过去直接回「参数验证不通过」。那种页面只能从 v2 门户里点。
class CxTargets {
  CxTargets._();

  /// PC 端首页（新版门户）。
  static const String pcHome = 'https://i.chaoxing.com';

  /// PC 端个人空间（主机把昵称/头像推给宿主的地方）。
  static const String pcPersonal = 'https://i.chaoxing.com/base';

  /// 移动端课程列表（带桥的手机端页面，必须手机 App UA；与 PC 的 mooc2-ans 是两套）。
  /// 手机 UA 下的课程首页等价物；`mooc-ans/` 前缀可有可无，取短地址。
  static const String mobileCourseList =
      'https://mooc1.chaoxing.com/course/phone/courselisthead';

  /// 移动端任务面板（可独立打开的移动端页面）。
  static String mobileTaskPanel(CourseIdentity c) =>
      'https://mobilelearn.chaoxing.com/widget/pcpick/stu/index'
      '?courseId=${c.courseId}&jclassId=${c.clazzId}';

  /// 「学习通首页」：**两端不同页**。
  ///
  /// PC 是门户（`i.chaoxing.com`）；移动端是 phone 版课程列表 ——
  /// `i.chaoxing.com` 在手机 UA 下不会自己变成移动版布局，必须换地址
  /// （这正是「切 UA 必须连链接一起切」的第一个场景）。
  static const CxTarget home = CxTarget(
    key: 'home',
    title: '学习通',
    pcUrl: pcHome,
    mobileUrl: mobileCourseList,
    note: 'PC 门户 / 移动端 phone 课程列表，两套页面',
  );

  /// 课程列表：**两端都有独立页面**，是「UA 必须连链接一起切」最好的例子。
  static const CxTarget courseList = CxTarget(
    key: 'course-list',
    title: '课程',
    pcUrl: pcHome,
    mobileUrl: mobileCourseList,
    note: 'PC 端是 i.chaoxing.com 门户，移动端是 mooc-ans 的 phone 版列表（两套页面）',
  );

  static const CxTarget personal = CxTarget(
    key: 'personal',
    title: '个人空间',
    pcUrl: pcPersonal,
  );

  static CxTarget tasks(CourseIdentity c) => CxTarget(
        key: 'tasks',
        title: '任务',
        pcUrl: pcPersonal,
        mobileUrl: mobileTaskPanel(c),
        note: '移动端特有入口（任务面板）',
      );

  /// 课程首页：PC 走 v1 `visit/stucoursemiddle`，手机走 APK 那个 widget 页。
  ///
  /// 手机端那条要 `courseName`（URL 编码）与 `cpi`，两者课程列表接口都给。
  static CxTarget courseHome(CourseItem item) => CxTarget(
        key: 'course-home',
        title: '${item.title} · 首页',
        pcUrl: item.pageUrl(),
        mobileUrl: _mobileCourseHome(item),
        note: '手机端是 widget-course 的 stucourse 页（APK 内课程首页）',
      );

  /// 作业：手机 `mooc-ans/work/task-list`（`cpi` 可 0），PC v1 `work/getAllWork`。
  static CxTarget work(CourseLinks l) => CxTarget(
        key: 'work',
        title: '作业',
        pcUrl: l.work,
        mobileUrl: 'https://mooc1.chaoxing.com/mooc-ans/work/task-list'
            '?courseId=${l.courseId}&classId=${l.clazzId}'
            '&cpi=${l.cpi.isEmpty ? '0' : l.cpi}&vx=1&curTop=1',
      );

  /// 考试：手机 `exam-ans/exam/phone/task-list`（`cpi` 恒填 0），PC v1 `exam-ans/exam/test`。
  static CxTarget exam(CourseLinks l) => CxTarget(
        key: 'exam',
        title: '考试',
        pcUrl: l.exam,
        mobileUrl: 'https://mooc1.chaoxing.com/exam-ans/exam/phone/task-list'
            '?courseId=${l.courseId}&classId=${l.clazzId}&cpi=0&vx=1&curTop=2',
      );

  /// 资料：手机 `phone/data`（不需要 cpi），PC v1 `mooc-ans/coursedata`。
  static CxTarget data(CourseLinks l) => CxTarget(
        key: 'data',
        title: '资料',
        pcUrl: l.data,
        mobileUrl: 'https://mooc1.chaoxing.com/phone/data'
            '?courseId=${l.courseId}&classId=${l.clazzId}&dataId=&ut=s',
      );

  static CxTarget discuss(CourseLinks l) =>
      CxTarget(key: 'discuss', title: '讨论', pcUrl: l.discuss);

  static CxTarget notice(CourseLinks l) =>
      CxTarget(key: 'notice', title: '通知', pcUrl: l.notice);

  static CxTarget stats(CourseLinks l) =>
      CxTarget(key: 'stats', title: '学习统计', pcUrl: l.stats);

  /// `widget-course` 的课程首页（APK 内那套）：`courseName` 必填且要 URL 编码。
  static String _mobileCourseHome(CourseItem item) {
    final String name = item.title;
    return 'https://widget-course.chaoxing.com/widget/weixin/stucourse/index'
        '?courseId=${item.courseId}&backType=1&classId=${item.clazzId}&from='
        '&courseName=${Uri.encodeQueryComponent(name)}'
        '&cpi=${item.personId}';
  }
}
