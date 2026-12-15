import 'package:flutter/material.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/course_info_api.dart';
import 'package:study_app/core/api/course_more.dart';
import 'package:study_app/features/course/course_members_page.dart';
import 'package:study_app/features/course/course_study_record_page.dart';
import 'package:study_app/app/open_page.dart';

/// 课程「更多」面板。
///
/// 列表内容**不写死**：从 v2 课程页的导航里读（`CourseMoreService.fetch`），
/// 所以「资料 / 错题集 / 学习记录 / 课堂笔记 / 班级成员 / 专家答疑 / 班级空间」
/// 这些——有就出现，没有就不出现，一门课一套。
///
/// 点一项 = 用 `pageHeader` 深链到同一个 v2 页面（token 由页面自己补）。
Future<void> showCourseMoreSheet(BuildContext context, CourseItem item) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext sheetContext) => _CourseMoreSheet(item: item),
  );
}

class _CourseMoreSheet extends StatefulWidget {
  const _CourseMoreSheet({required this.item});

  final CourseItem item;

  @override
  State<_CourseMoreSheet> createState() => _CourseMoreSheetState();
}

class _CourseMoreSheetState extends State<_CourseMoreSheet> {
  CourseMoreResult _result = CourseMoreResult.empty;
  CourseInfoResult _info = CourseInfoResult.empty;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    // 两路并行：v2 导航（H5 入口）+ 课程信息（简介/考核标准）。
    final List<Object?> both = await Future.wait<Object?>(<Future<Object?>>[
      CourseMoreService.fetch(widget.item),
      CourseInfoService.fetchDetails(widget.item),
    ]);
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
                    onPressed: _loading ? null : _load,
                    icon: const Icon(Icons.refresh, size: 20),
                  ),
                ],
              ),
            ),
            Flexible(child: _buildBody(context)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    if (_loading && _result.entries.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(28),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_result.error != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
                  onPressed: _loading ? null : _load,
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
      );
    }

    return ListView(
      shrinkWrap: true,
      children: <Widget>[
        // 1) 班级成员（原生页，走 getclassperson / getallteacher_stu）
        ListTile(
          dense: true,
          leading: Icon(Icons.groups_outlined, size: 20, color: cs.onSurfaceVariant),
          title: const Text('班级成员', style: TextStyle(fontSize: 14)),
          subtitle: Text('教师与学生名单（原生）',
              style: TextStyle(fontSize: 10, color: cs.outline)),
          trailing: Icon(Icons.chevron_right, size: 18, color: cs.outline),
          onTap: () {
            Navigator.of(context).pop();
            Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
              builder: (_) => CourseMembersPage(item: widget.item),
            ));
          },
        ),
        const Divider(height: 12),
        // 2) 学习记录（原生摘要，study-record-v3）
        ListTile(
          dense: true,
          leading: Icon(Icons.insights_outlined, size: 20, color: cs.onSurfaceVariant),
          title: const Text('学习记录', style: TextStyle(fontSize: 14)),
          subtitle: Text('章节视频 / 章节测验 / 访问量 / 讨论（原生）',
              style: TextStyle(fontSize: 10, color: cs.outline)),
          trailing: Icon(Icons.chevron_right, size: 18, color: cs.outline),
          onTap: () {
            Navigator.of(context).pop();
            Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
              builder: (_) => CourseStudyRecordPage(item: widget.item),
            ));
          },
        ),
        const Divider(height: 12),
        // 3) v2 导航（资料/错题集/课堂笔记/拓展阅读…，服务端下发多少显示多少）
        for (final CourseMoreEntry e in _result.entries)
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
        // 3) 课程简介 / 考核标准 / 课程时间 / 考试安排（coursedetails-std-client）
        if (_info.ok) ...<Widget>[
          const Divider(height: 12),
          for (final CourseInfoSection s in _info.sections) _infoCard(context, s),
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
      ],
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

  void _openPage(BuildContext context, String title, String url) {
    Navigator.of(context).pop();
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