import 'package:flutter/material.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/study_record_api.dart';
import 'package:study_app/app/open_page.dart';
import 'package:study_app/core/ui/cx_image.dart';
import 'package:study_app/core/ui/async_view.dart';

/// 学习记录页（原生）。
///
/// 数据：`phone/moocAnalysis/stu/study-record-v3`（只带 courseId/classId，
/// 不需要 enc/openc），见 `core/study_record_api.dart`。
/// 每行是「图标 + 标题 + 左/右两列数字」，有 `url` 的可以点进明细（H5）。
class CourseStudyRecordPage extends StatefulWidget {
  const CourseStudyRecordPage({super.key, required this.item});

  final CourseItem item;

  @override
  State<CourseStudyRecordPage> createState() => _CourseStudyRecordPageState();
}

class _CourseStudyRecordPageState extends State<CourseStudyRecordPage> {
  StudyRecordResult _data = StudyRecordResult.empty;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final StudyRecordResult r = await StudyRecordService.fetch(widget.item);
    if (!mounted) return;
    setState(() {
      _data = r;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('学习记录'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(20),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(widget.item.title,
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ),
        ),
      ),
      body: RefreshIndicator(onRefresh: _load, child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    return AsyncView(
      loading: _loading,
      error: _data.error,
      isEmpty: _data.items.isEmpty,
      onRetry: _load,
      errorTitle: '学习记录没拉下来',
      emptyTitle: '没有学习记录',
      emptyText: '这门课还没有产生学习记录。',
      extraAction: OutlinedButton.icon(
        onPressed: () => openApkPage(
          context,
          title: '${widget.item.title} · 学习记录（网页）',
          url: StudyRecordService.uri(widget.item).toString(),
        ),
        icon: const Icon(Icons.public, size: 16),
        label: const Text('用网页看'),
      ),
      builder: (BuildContext context) {
        final ColorScheme cs = Theme.of(context).colorScheme;
        return ListView.separated(
          itemCount: _data.items.length,
          separatorBuilder: (BuildContext context, int index) =>
              Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.4)),
          itemBuilder: (BuildContext context, int i) {
            final StudyRecordItem it = _data.items[i];
            return ListTile(
              leading: SizedBox(
                width: 32,
                height: 32,
                child: it.image.isEmpty
                    ? const SizedBox.shrink()
                    : CxImage(
                        url: it.image,
                        fit: BoxFit.contain,
                        headers: CourseService.imageHeaders,
                        fallback: Icon(Icons.circle_outlined,
                            size: 20, color: cs.outlineVariant),
                      ),
              ),
              title: Text(it.type, style: const TextStyle(fontSize: 14)),
              subtitle: it.right.isEmpty
                  ? null
                  : Text(it.right,
                      style: TextStyle(
                          fontSize: 11, color: cs.onSurfaceVariant)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(it.left, style: TextStyle(fontSize: 13, color: cs.primary)),
                  if (it.hasDetail) ...<Widget>[
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right, size: 18, color: cs.outline),
                  ],
                ],
              ),
              onTap: it.hasDetail
                  ? () => openApkPage(
                        context,
                        title: '${widget.item.title} · ${it.type}',
                        url: it.url,
                      )
                  : null,
            );
          },
        );
      },
    );
  }
}