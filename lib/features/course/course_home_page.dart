import 'package:flutter/material.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/course_detail.dart';
import 'package:study_app/core/api/course_info_api.dart';
import 'package:study_app/core/ua/cx_target.dart';
import 'package:study_app/core/ui/screen_size_ext.dart';
import 'package:study_app/core/ui/cx_image.dart';
import 'package:study_app/core/ui/ui_kit.dart';
import 'package:study_app/features/course/chapter_page.dart';
import 'package:study_app/features/course/course_more_sheet.dart';
import 'package:study_app/app/open_page.dart';
import 'package:study_app/core/settings/app_settings.dart';

/// 课程详情页（课程卡片点进来的那一页）。
///
/// 版式与外壳一致：窄屏单列，宽屏（>=900）左栏固定 360 放课程信息、
/// 右栏放入口与「课程简介 / 考核标准」。
/// 入口从卡片搬到这里：作业 / 考试 / 资料 / 章节 / 更多。
class CourseHomePage extends StatefulWidget {
  const CourseHomePage({super.key, required this.item});

  final CourseItem item;

  /// 入口卡片的分列规则（自适应）。
  ///
  /// 以前窄窗口也一列一个卡片，右边留一大片空白；
  /// 这里按**可用宽度**铺满：≥980 四列、≥680 三列、≥330 两列，再窄才单列。
  static int actionColumns(double width) {
    if (width >= 980) return 4;
    if (width >= 680) return 3;
    if (width >= 330) return 2;
    return 1;
  }

  @override
  State<CourseHomePage> createState() => _CourseHomePageState();
}

class _CourseHomePageState extends State<CourseHomePage> {
  CourseInfoResult _info = CourseInfoResult.empty;
  bool _loadingInfo = false;

  /// 正在解析入口（'work' / 'exam' / 'data'），null 表示空闲。
  String? _resolving;

  @override
  void initState() {
    super.initState();
    if (CourseDetailService.instance.of(widget.item.clazzId) == null) {
      CourseDetailService.instance.ensure(widget.item);
    }
    _loadInfo();
  }

  Future<void> _loadInfo() async {
    if (_loadingInfo) return;
    setState(() => _loadingInfo = true);
    final CourseInfoResult r = await CourseInfoService.fetchDetails(widget.item);
    if (!mounted) return;
    setState(() {
      _info = r;
      _loadingInfo = false;
    });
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

  void _openChapter() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ChapterPage(item: widget.item),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final CourseItem item = widget.item;
    return Scaffold(
      appBar: AppBar(
        title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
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
            tooltip: '刷新课程信息',
            onPressed: _loadingInfo ? null : _loadInfo,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final bool wide = context.isWide;
          final Widget info = _buildInfo(context);
          final Widget actions = _buildActions(context);
          if (wide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  width: 360,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 8, 24),
                    child: _buildHeader(context),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(8, 16, 16, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[actions, const SizedBox(height: 6), info],
                    ),
                  ),
                ),
              ],
            );
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _buildHeader(context),
                const SizedBox(height: 12),
                actions,
                const SizedBox(height: 6),
                info,
              ],
            ),
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------ 课程信息卡

  Widget _buildHeader(BuildContext context) {
    final CourseItem item = widget.item;
    final ColorScheme cs = Theme.of(context).colorScheme;
    final CourseClassDetail? detail =
        CourseDetailService.instance.of(item.clazzId);
    final int students = (detail != null && detail.studentCount > 0)
        ? detail.studentCount
        : item.studentCount;
    final String date = item.beginDate.isEmpty ? '' : item.beginDate.split(' ').first;
    return SectionCard(
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _cover(context, 88),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    item.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                  if (item.className.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        item.className,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                      ),
                    ),
                  if (item.teacherLine.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        item.teacherLine,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            _chip(context, item.isStart ? '进行中' : '已结束',
                item.isStart ? cs.primary : cs.onSurfaceVariant),
            if (item.folderName.isNotEmpty)
              _chip(context, item.folderName, cs.tertiary),
            if (students > 0)
              _meta(context, Icons.people_outline, _formatCount(students)),
            if (date.isNotEmpty) _meta(context, Icons.event_outlined, date),
          ],
        ),
      ],
    );
  }

  Widget _cover(BuildContext context, double size) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String url = widget.item.coverUrl;
    final Widget fallback = Container(
      width: size,
      height: size,
      color: cs.surfaceContainerHighest,
      child: Icon(Icons.school_outlined, color: cs.onSurfaceVariant),
    );
    if (url.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      // 走磁盘缓存（同一门课的封面在列表页已经下过，这里直接命中）
      child: CxImage(
        url: url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        headers: CourseDetailService.imageHeaders,
        fallback: fallback,
      ),
    );
  }

  Widget _chip(BuildContext context, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _meta(BuildContext context, IconData icon, String text) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 14, color: cs.onSurfaceVariant),
        const SizedBox(width: 3),
        Text(text, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
      ],
    );
  }

  String _formatCount(int count) {
    if (count >= 10000) return '${(count / 10000).toStringAsFixed(1)}w';
    if (count >= 1000) return '${(count / 1000).toStringAsFixed(1)}k';
    return count.toString();
  }

  // ---------------------------------------------------------------- 入口

  Widget _buildActions(BuildContext context) {
    final List<_Action> actions = <_Action>[
      _Action('work', Icons.assignment_outlined, '作业',
          () => _openEntry('work', '作业', CxTargets.work)),
      _Action('exam', Icons.quiz_outlined, '考试',
          () => _openEntry('exam', '考试', CxTargets.exam)),
      _Action('data', Icons.folder_outlined, '资料',
          () => _openEntry('data', '资料', CxTargets.data)),
      _Action('chapter', Icons.menu_book_outlined, '章节', _openChapter),
      _Action('notice', Icons.notifications_none, '通知',
          () => _openEntry('notice', '通知', CxTargets.notice)),
      _Action('home', Icons.public, '课程首页', _openCourseWeb),
      _Action('more', Icons.more_horiz, '更多',
          () => showCourseMoreSheet(context, widget.item)),
    ];
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        const double gap = 10;
        final int cols = CourseHomePage.actionColumns(constraints.maxWidth);
        final double width =
            (constraints.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: actions
              .map((_Action a) => SizedBox(
                    width: width,
                    child: _ActionTile(
                      icon: a.icon,
                      label: a.label,
                      busy: _resolving == a.id,
                      onTap: a.onTap,
                    ),
                  ))
              .toList(),
        );
      },
    );
  }

  // ------------------------------------------------------------ 课程简介等

  Widget _buildInfo(BuildContext context) {
    if (_loadingInfo && _info.sections.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(28),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_info.error != null) {
      return InfoBanner(
        icon: Icons.info_outline,
        title: '课程信息没拉下来',
        text: _info.error!,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _info.sections.map((CourseInfoSection s) {
        return SectionCard(
          title: s.title,
          icon: Icons.chevron_right,
          trailing: s.right.isEmpty
              ? null
              : Text(s.right,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          children: s.lines
              .map((CourseInfoLine l) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (l.text.isNotEmpty)
                          Text(l.text, style: const TextStyle(fontSize: 13)),
                        if (l.hint.isNotEmpty)
                          Text(
                            l.hint,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ))
              .toList(),
        );
      }).toList(),
    );
  }
}

class _Action {
  const _Action(this.id, this.icon, this.label, this.onTap);

  final String id;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool busy;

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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: cs.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: busy
                    ? const Padding(
                        padding: EdgeInsets.all(8),
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(icon, size: 17, color: cs.primary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w500),
                ),
              ),
              Icon(Icons.chevron_right,
                  size: 16, color: cs.onSurfaceVariant.withValues(alpha: 0.6)),
            ],
          ),
        ),
      ),
    );
  }
}
