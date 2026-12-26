import 'package:flutter/material.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/course_info_api.dart';
import 'package:study_app/core/api/course_more.dart';
import 'package:study_app/features/course/course_materials_page.dart';
import 'package:study_app/features/course/course_members_page.dart';
import 'package:study_app/features/course/course_study_record_page.dart';
import 'package:study_app/app/open_page.dart';

/// 课程「更多」面板（底部弹层入口；课程页「更多」Tab 复用同一个 [CourseMoreView]）。
Future<void> showCourseMoreSheet(BuildContext context, CourseItem item) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext sheetContext) =>
        CourseMoreView(item: item, inSheet: true),
  );
}

/// 课程「更多」内容：固定「资料」入口 + 原生「班级成员 / 学习记录」+ 服务端下发的 v2 导航
/// + 课程简介 / 考核标准 / 课程时间 / 考试安排 + 用网页打开课程首页。
///
/// - 嵌在课程页「更多」Tab 时 [inSheet] 为 false：不画自己的标题栏，不 pop 当前路由；
/// - 从 [showCourseMoreSheet] 弹出时 [inSheet] 为 true：带标题 / 课程名 / 刷新，点项先关弹层再跳转。
class CourseMoreView extends StatefulWidget {
  const CourseMoreView({
    super.key,
    required this.item,
    this.inSheet = false,
  });

  final CourseItem item;
  final bool inSheet;

  /// 清掉本课程「更多」相关缓存（课程页顶栏刷新时用）：v2 导航 + 课程信息。
  static void invalidate(CourseIdentity item) {
    CourseMoreService.invalidate(item);
    CourseInfoService.invalidateDetails(item);
  }

  @override
  State<CourseMoreView> createState() => _CourseMoreViewState();
}

class _CourseMoreViewState extends State<CourseMoreView> {
  CourseMoreResult _result = CourseMoreResult.empty;
  CourseInfoResult _info = CourseInfoResult.empty;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    if (_busy) return;
    _busy = true;
    setState(() => _loading = true);
    // 两路并行：v2 导航（H5 入口）+ 课程信息（简介/考核标准）。
    // 默认先看服务层缓存；下拉 / 重试 / 顶栏刷新 force=true 才重新请求。
    final List<Object?> both = await Future.wait<Object?>(<Future<Object?>>[
      CourseMoreService.fetch(widget.item, force: force),
      CourseInfoService.fetchDetails(widget.item, force: force),
    ]);
    _busy = false;
    if (!mounted) return;
    setState(() {
      _result = both[0] as CourseMoreResult;
      _info = both[1] as CourseInfoResult;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Widget body = RefreshIndicator(
      onRefresh: () => _load(force: true),
      child: _buildBody(context),
    );
    if (!widget.inSheet) return body;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text('更多',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            )),
                        Text(
                          widget.item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '刷新',
                    onPressed: _loading ? null : () => _load(force: true),
                    icon: const Icon(Icons.refresh, size: 20),
                  ),
                ],
              ),
            ),
            Flexible(child: body),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final List<CourseMoreEntry> entries = _result.entries
        .where((CourseMoreEntry e) => e.dataname != 'zl')
        .toList(growable: false);
    final List<Widget> children = <Widget>[
      // 固定首项：资料（原生列表 phon/data/student-datalist）
      ListTile(
        dense: true,
        leading:
            Icon(Icons.folder_outlined, size: 20, color: cs.onSurfaceVariant),
        title: const Text('资料', style: TextStyle(fontSize: 14)),
        subtitle: Text(
          '课程资料 · 文件夹 / 搜索 / 分页（原生）',
          style: TextStyle(fontSize: 10, color: cs.outline),
        ),
        trailing: Icon(Icons.chevron_right, size: 18, color: cs.outline),
        onTap: () => _pushPage(CourseMaterialsPage(item: widget.item)),
      ),
      const Divider(height: 12),
      // 班级成员（原生页，走 getclassperson / getallteacher_stu）
      ListTile(
        dense: true,
        leading:
            Icon(Icons.groups_outlined, size: 20, color: cs.onSurfaceVariant),
        title: const Text('班级成员', style: TextStyle(fontSize: 14)),
        subtitle: Text('教师与学生名单（原生）',
            style: TextStyle(fontSize: 10, color: cs.outline)),
        trailing: Icon(Icons.chevron_right, size: 18, color: cs.outline),
        onTap: () => _pushPage(CourseMembersPage(item: widget.item)),
      ),
      const Divider(height: 12),
      // 学习记录（原生摘要，study-record-v3）
      ListTile(
        dense: true,
        leading:
            Icon(Icons.insights_outlined, size: 20, color: cs.onSurfaceVariant),
        title: const Text('学习记录', style: TextStyle(fontSize: 14)),
        subtitle: Text('章节视频 / 章节测验 / 访问量 / 讨论（原生）',
            style: TextStyle(fontSize: 10, color: cs.outline)),
        trailing: Icon(Icons.chevron_right, size: 18, color: cs.outline),
        onTap: () => _pushPage(CourseStudyRecordPage(item: widget.item)),
      ),
      const Divider(height: 12),
      if (_loading && entries.isEmpty && _info.sections.isEmpty)
        const Padding(
          padding: EdgeInsets.all(28),
          child: Center(child: CircularProgressIndicator()),
        )
      else ...<Widget>[
        if (_result.error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(_result.error!,
                    style: TextStyle(fontSize: 13, color: cs.error)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    FilledButton.tonalIcon(
                      onPressed:
                          _loading ? null : () => _load(force: true),
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('重试'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openPage(context, '课程（网页）',
                          widget.item.pageUrl()),
                      icon: const Icon(Icons.public, size: 16),
                      label: const Text('用网页打开'),
                    ),
                  ],
                ),
              ],
            ),
          )
        else
          for (final CourseMoreEntry e in entries)
            ListTile(
              dense: true,
              leading: Icon(_iconFor(e.dataname),
                  size: 20, color: cs.onSurfaceVariant),
              title: Text(e.title, style: const TextStyle(fontSize: 14)),
              subtitle: Text(
                'pageHeader=${e.pageHeader}',
                style: TextStyle(fontSize: 10, color: cs.outline),
              ),
              trailing: Icon(Icons.chevron_right, size: 18, color: cs.outline),
              onTap: () => _openPage(
                context,
                e.title,
                CourseMoreService.deepUrl(_result.v2Base, e.pageHeader),
              ),
            ),
        if (_info.ok) ...<Widget>[
          const Divider(height: 12),
          for (final CourseInfoSection s in _info.sections) _infoCard(context, s),
        ],
      ],
      const Divider(height: 12),
      ListTile(
        dense: true,
        leading: Icon(Icons.public, size: 20, color: cs.onSurfaceVariant),
        title: const Text('用网页打开课程首页', style: TextStyle(fontSize: 13)),
        subtitle: Text(
          '章节 / 视频 / 讨论等仍在 H5 里',
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        onTap: () => _openPage(context, '课程（网页）', widget.item.pageUrl()),
      ),
      const SizedBox(height: 8),
    ];
    return ListView(
      shrinkWrap: true,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 8),
      children: children,
    );
  }

  /// 「更多」页下半屏那几块（课程简介 / 考核标准 / 课程时间 / 考试安排）。
  Widget _infoCard(BuildContext context, CourseInfoSection s) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(s.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  )),
              const Spacer(),
              if (s.right.isNotEmpty)
                Text(
                  '当前得分：${s.right}',
                  style: TextStyle(fontSize: 13, color: cs.primary),
                ),
            ],
          ),
          for (final CourseInfoLine l in s.lines)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (l.text.isNotEmpty)
                    Text(l.text, style: TextStyle(fontSize: 13, color: cs.onSurface)),
                  if (l.hint.isNotEmpty)
                    Text(l.hint,
                        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 弹层里点一项：先关弹层再跳；课程页 Tab 里点一项：直接压栈，不能 pop 当前课程页。
  void _closeSheetIfNeeded() {
    if (widget.inSheet) Navigator.of(context).pop();
  }

  void _pushPage(Widget page) {
    _closeSheetIfNeeded();
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
      builder: (_) => page,
    ));
  }

  void _openPage(BuildContext context, String title, String url) {
    _closeSheetIfNeeded();
    openApkPage(
      context,
      title: '${widget.item.title} · $title',
      url: url,
      rootNavigator: true,
    );
  }

  /// 图标按服务端 `dataname` 挑（不认识的给个通用箭头）。
  static IconData _iconFor(String dataname) {
    switch (dataname) {
      case 'zl':
        return Icons.folder_outlined;
      case 'ctj':
        return Icons.error_outline;
      case 'cj':
        return Icons.insights_outlined;
      case 'zy':
        return Icons.assignment_outlined;
      case 'ks':
        return Icons.quiz_outlined;
      case 'tl':
        return Icons.forum_outlined;
      case 'zj':
        return Icons.list_alt_outlined;
      case 'hd':
        return Icons.task_alt_outlined;
      case 'ai_workbench':
        return Icons.smart_toy_outlined;
      case 'zsd':
        return Icons.hub_outlined;
      case 'ktbj':
        return Icons.edit_note_outlined;
      case 'bjcy':
        return Icons.groups_outlined;
      case 'bjkj':
        return Icons.public_outlined;
      case 'zjdy':
        return Icons.support_agent_outlined;
      default:
        return Icons.chevron_right;
    }
  }
}
