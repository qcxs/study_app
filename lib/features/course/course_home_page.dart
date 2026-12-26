import 'package:flutter/material.dart';

import 'package:study_app/app/open_page.dart';
import 'package:study_app/core/api/chapter_api.dart';
import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/course_detail.dart';
import 'package:study_app/core/api/course_tasks.dart';
import 'package:study_app/core/api/work_exam_api.dart';
import 'package:study_app/core/settings/app_settings.dart';
import 'package:study_app/core/ua/cx_target.dart';
import 'package:study_app/core/ui/ui_kit.dart';
import 'package:study_app/features/course/chapter_page.dart';
import 'package:study_app/features/course/course_more_view.dart';
import 'package:study_app/features/course/course_tasks_page.dart';

/// 课程页（课程卡片点进来的那一页），仿 APK 的三 Tab 版式：
///
///   * 顶部只有课程标题 + 菜单栏（在浏览器中打开课程首页 / 当前 UA 档位 / 刷新）；
///   * **任务**：固定「作业」「考试」按钮 + 内嵌动态任务列表（签到 / 分组任务等）；
///   * **章节**：内嵌原生章节列表；
///   * **更多**：资料入口 + 班级成员 / 学习记录 / 服务端下发的 v2 导航 / 课程简介等。
///
/// 懒加载：初始只请求当前「任务」Tab；「章节」「更多」只有第一次切到对应 Tab 才创建并取数。
/// 已访问过的 Tab 用 [AutomaticKeepAliveClientMixin] 保持状态；服务层再按各自 TTL 缓存
/// （任务 60 秒内存、章节 30 分钟持久、更多 / 课程信息 10 分钟内存），刷新按钮 / 下拉才强制重拉。
class CourseHomePage extends StatefulWidget {
  const CourseHomePage({super.key, required this.item, this.redpointFetcher});

  final CourseItem item;

  /// 作业 / 考试红点取数（测试注入）；为空时走 [WorkExamService.fetchRedpoint]。
  final Future<WorkExamRedpoint> Function(CourseIdentity item)? redpointFetcher;

  @override
  State<CourseHomePage> createState() => _CourseHomePageState();
}

class _CourseHomePageState extends State<CourseHomePage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  /// 已经访问过的 Tab（0 任务 / 1 章节 / 2 更多）；未访问的不创建页面、不发请求。
  final Set<int> _visited = <int>{0};

  /// 作业 / 考试红点数（0 = 不显示角标）。
  int _redpoint = 0;

  /// 正在解析入口（'work' / 'exam'），null 表示空闲。
  String? _resolving;

  /// 顶栏刷新的代号：变化时用新 key 重建所有**已访问**的 Tab，触发强制重拉。
  int _epoch = 0;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _tabs.addListener(_onTabChanged);
    if (CourseDetailService.instance.of(widget.item.clazzId) == null) {
      CourseDetailService.instance.ensure(widget.item);
    }
    _loadRedpoint();
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    super.dispose();
  }

  void _markVisited(int index) {
    if (_visited.contains(index)) return;
    setState(() => _visited.add(index));
  }

  void _onTabChanged() {
    // 点击 Tab 或左右滑动切换时都会走到这里；第一次访问才 setState 并创建页面。
    _markVisited(_tabs.index);
  }

  /// 作业 / 考试红点：失败或未登录就不显示角标，不打扰页面其它内容。
  Future<void> _loadRedpoint() async {
    final WorkExamRedpoint r = widget.redpointFetcher != null
        ? await widget.redpointFetcher!(widget.item)
        : await WorkExamService.fetchRedpoint(widget.item);
    if (!mounted || !r.ok) return;
    setState(() => _redpoint = r.redpoint);
  }

  Future<void> _openEntry(
    String which,
    String label,
    CxTarget Function(CourseLinks) pick,
  ) async {
    if (_resolving != null) return;
    setState(() => _resolving = which);
    final ({CourseLinks? links, String? error}) r =
        await CourseService.resolveLinks(widget.item);
    if (!mounted) return;
    setState(() => _resolving = null);
    if (r.links == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('打不开：${r.error ?? '未知原因'}'),
        duration: const Duration(seconds: 4),
      ));
      return;
    }
    // 分端入口：UA 与链接在打开这一刻一起定（见 core/cx_target.dart）。
    await openCxTarget(context, pick(r.links!));
  }

  /// 课程首页（网页版）：PC 走 v1 `visit/stucoursemiddle`，手机档走 widget-course 的
  /// APK 课程首页 —— 两套页面，由 `CxTargets.courseHome` 成对声明。
  void _openCourseWeb() {
    openCxTarget(context, CxTargets.courseHome(widget.item));
  }

  /// 顶栏刷新：作废三个 Tab 的服务层缓存 → 重建已访问的 Tab（强制重拉）+ 重取红点。
  /// 没访问过的 Tab 不创建也不发请求；等第一次切过去时自然会取最新数据。
  Future<void> _refreshAll() async {
    CourseTaskService.invalidate(widget.item);
    CourseMoreView.invalidate(widget.item);
    await ChapterService.invalidate(widget.item);
    if (!mounted) return;
    setState(() => _epoch++);
    _loadRedpoint();
  }

  Widget _tasksTab() {
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Column(
            children: <Widget>[
              _FixedTaskRow(
                icon: Icons.assignment_outlined,
                label: '作业',
                busy: _resolving == 'work',
                badge: _redpoint,
                onTap: () => _openEntry('work', '作业', CxTargets.work),
              ),
              const SizedBox(height: 8),
              _FixedTaskRow(
                icon: Icons.quiz_outlined,
                label: '考试',
                busy: _resolving == 'exam',
                badge: _redpoint,
                onTap: () => _openEntry('exam', '考试', CxTargets.exam),
              ),
            ],
          ),
        ),
        Expanded(
          child: CourseTasksPage(
            key: ValueKey<String>('tasks-$_epoch'),
            item: widget.item,
            embedded: true,
          ),
        ),
      ],
    );
  }

  /// 懒加载的关键：没访问过的 Tab 只返回占位，不创建真正的页面 State。
  Widget _tabChild(int index) {
    if (!_visited.contains(index)) return const SizedBox.shrink();
    switch (index) {
      case 0:
        return _KeepAliveTab(key: const ValueKey<String>('tab-wrap-0'), child: _tasksTab());
      case 1:
        return _KeepAliveTab(
          key: const ValueKey<String>('tab-wrap-1'),
          child: ChapterPage(
            key: ValueKey<String>('chapters-$_epoch'),
            item: widget.item,
            embedded: true,
          ),
        );
      default:
        return _KeepAliveTab(
          key: const ValueKey<String>('tab-wrap-2'),
          child: CourseMoreView(
            key: ValueKey<String>('more-$_epoch'),
            item: widget.item,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final CourseItem item = widget.item;
    return Scaffold(
      appBar: AppBar(
        title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          // 原「课程首页」卡片挪到顶栏菜单：在浏览器（网页壳）中打开
          IconButton(
            tooltip: '在浏览器中打开课程首页',
            icon: const Icon(Icons.public),
            onPressed: _openCourseWeb,
          ),
          // 当前档位决定「入口打开哪一端」的页面，摆出来省得排查时靠猜
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Center(
              child: StatusChip(
                text: AppSettings.instance.uaSurface.label,
                icon: AppSettings.instance.uaSurface.isPc
                    ? Icons.desktop_windows
                    : Icons.smartphone,
              ),
            ),
          ),
          IconButton(
            tooltip: '刷新课程页',
            onPressed: () {
              _refreshAll();
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          onTap: _markVisited,
          tabs: const <Widget>[
            Tab(text: '任务'),
            Tab(text: '章节'),
            Tab(text: '更多'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: <Widget>[
          _tabChild(0),
          _tabChild(1),
          _tabChild(2),
        ],
      ),
    );
  }
}

/// 包一层 AutomaticKeepAliveClientMixin：TabBarView 滑走后保留 State，切回不重新请求。
class _KeepAliveTab extends StatefulWidget {
  const _KeepAliveTab({super.key, required this.child});

  final Widget child;

  @override
  State<_KeepAliveTab> createState() => _KeepAliveTabState();
}

class _KeepAliveTabState extends State<_KeepAliveTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// 任务 Tab 顶部的固定入口（仿 APK 的列表行：青绿色圆角图标 + 文案 + 红点 + 右箭头）。
class _FixedTaskRow extends StatelessWidget {
  const _FixedTaskRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.busy = false,
    this.badge = 0,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool busy;

  /// 右上角红点数字（作业 / 考试共用服务端给的一个红点数）。
  final int badge;

  static const Color _teal = Color(0xFF1FB6A6);

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: <Widget>[
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: _teal,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: busy
                    ? const Padding(
                        padding: EdgeInsets.all(9),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(icon, size: 19, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w500),
                ),
              ),
              if (badge > 0) ...<Widget>[
                const SizedBox(width: 6),
                Tooltip(
                  message: '作业 / 考试红点',
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    constraints: const BoxConstraints(minWidth: 18),
                    decoration: BoxDecoration(
                      color: cs.error,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      '$badge',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: cs.onError,
                      ),
                    ),
                  ),
                ),
              ],
              Icon(Icons.chevron_right,
                  size: 18, color: cs.onSurfaceVariant.withValues(alpha: 0.6)),
            ],
          ),
        ),
      ),
    );
  }
}
