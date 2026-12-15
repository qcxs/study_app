import 'package:flutter/material.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/course_info_api.dart';
import 'package:study_app/app/open_page.dart';
import 'package:study_app/core/ui/cx_image.dart';
import 'package:study_app/core/ui/async_view.dart';

/// 班级成员页（原生）。
///
/// 数据：`teachingClassPhoneManage/phone/getallteacher_stu` + `getclassperson`
/// （见 `core/course_info_api.dart`）。与 APK 的「更多 → 班级成员」
/// 同一套接口：教师一栏、学生一栏（分页），点人进服务端给的 `studyInfo` 页。
class CourseMembersPage extends StatefulWidget {
  const CourseMembersPage({super.key, required this.item});

  final CourseItem item;

  @override
  State<CourseMembersPage> createState() => _CourseMembersPageState();
}

class _CourseMembersPageState extends State<CourseMembersPage> {
  ClassMembersResult _data = ClassMembersResult.empty;
  bool _loading = true;
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _data = ClassMembersResult.empty;
    });
    final ClassMembersResult r = await CourseInfoService.fetchMembers(widget.item);
    if (!mounted) return;
    setState(() {
      _data = r;
      _loading = false;
    });
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_data.hasMore) return;
    setState(() => _loadingMore = true);
    final ClassMembersResult r = await CourseInfoService.fetchStudentsPage(
      widget.item,
      page: _data.page + 1,
      current: _data,
    );
    if (!mounted) return;
    setState(() {
      _data = r;
      _loadingMore = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('班级成员'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(20),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              widget.item.title,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ),
        ),
      ),
      body: RefreshIndicator(onRefresh: _load, child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    return AsyncView(
      loading: _loading,
      error: _data.error != null &&
              _data.students.isEmpty &&
              _data.teachers.isEmpty
          ? _data.error
          : null,
      isEmpty: false,
      onRetry: _load,
      errorTitle: '成员没拉下来',
      builder: (BuildContext context) {
        final List<Widget> children = <Widget>[
          if (_data.teachers.isNotEmpty) ...<Widget>[
            _sectionHeader(context, '教师（${_data.teachers.length} 人）'),
            for (final ClassMember m in _data.teachers) _memberTile(context, m),
          ],
          _sectionHeader(context, '学生（${_data.students.length} 人）'),
          for (final ClassMember m in _data.students) _memberTile(context, m),
          if (_data.hasMore)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Center(
                child: _loadingMore
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : OutlinedButton(
                        onPressed: _loadMore,
                        child: Text(
                            '加载更多（${_data.page}/${_data.pageCount}）'),
                      ),
              ),
            ),
          const SizedBox(height: 16),
        ];
        return ListView(children: children);
      },
    );
  }

  Widget _sectionHeader(BuildContext context, String text) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _memberTile(BuildContext context, ClassMember m) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      leading: CircleAvatar(
        radius: 16,
        backgroundColor: cs.primaryContainer,
        child: m.avatar.isEmpty
            ? Icon(Icons.person_outline, size: 16, color: cs.onPrimaryContainer)
            : ClipOval(
                child: CxImage(
                  url: m.avatar,
                  width: 32,
                  height: 32,
                  fit: BoxFit.cover,
                  // 头像同 photo.chaoxing.com，不强制 Referer，但仍然带上更稳
                  headers: CourseService.imageHeaders,
                  fallback:
                      Icon(Icons.person_outline, size: 16, color: cs.onPrimaryContainer),
                ),
              ),
      ),
      title: Text(m.name, style: const TextStyle(fontSize: 14)),
      subtitle: (m.score.isEmpty || m.score == '0' || m.score == '0.0')
          ? null
          : Text('积分 ${m.score}',
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
      trailing: m.studyUrl.isEmpty
          ? null
          : Icon(Icons.chevron_right, size: 18, color: cs.outline),
      onTap: m.studyUrl.isEmpty
          ? null
          : () => openApkPage(
                context,
                title: '${widget.item.title} · ${m.name}',
                url: m.studyUrl,
              ),
    );
  }
}