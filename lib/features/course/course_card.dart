import 'package:flutter/material.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/ui/cx_image.dart';
import 'package:study_app/core/api/course_detail.dart';
import 'package:study_app/features/course/course_home_page.dart';

/// 课程卡片：**课程封面放左侧**（课程列表的既有布局）：
///
/// ```
/// ┌──────────────────────────────────────────┐
/// │ ┌──────┐  课程名（17 / w600 / 2 行）      │
/// │ │ 封面 │  班级名（14 / 次要色 / 2 行）     │
/// │ │ 80²  │  (头像) 教师 · 学校   [进行中]     │
/// │ └──────┘                                 │
/// │ [文件夹]                        👥 68  📅 03-31 │
/// │ (作业) (考试) (资料)                       │
/// └──────────────────────────────────────────┘
/// ```
///
/// 对应关系（参考 → 课程）：用户行 → 教师行；标题 → 课程名；摘要 → 班级名；
/// 图片区 → 左侧 80² 封面（`BoxFit.cover`）；底部栏 → 文件夹 + 人数/开课日期；
/// 「查看回复」按钮位 → 作业/考试/资料 三个入口。
///
/// 卡片高度随内容变化（标题/班级名行数、文件夹有无），这是瀑布流能错落的前提；
/// 封面尺寸固定，避免高矮失控。
class CourseCard extends StatefulWidget {
  const CourseCard({super.key, required this.item, this.onTap});

  final CourseItem item;

  /// 自定义点击行为（「我教的课」没有班级 id，进不了课程详情页 → 直接开网页）。
  final VoidCallback? onTap;

  /// widget test 里关掉网络（测试环境没有网，走占位块更安静）。
  ///
  /// 转发到 [CxImage.networkEnabled]：卡片封面、教师头像、用户头像共用一个开关。
  static bool get networkEnabled => CxImage.networkEnabled;

  static set networkEnabled(bool value) => CxImage.networkEnabled = value;

  /// 左侧封面边长。
  static const double coverSize = 80;

  @override
  State<CourseCard> createState() => _CourseCardState();
}

class _CourseCardState extends State<CourseCard> {
  CourseItem get item => widget.item;

  @override
  void initState() {
    super.initState();
    // 教师 puid / 头像只有班级详情接口有；卡片出现时按需拉一次
    // （服务内部 3 并发限流 + 按 clazzId 缓存，瀑布流里也只拉可见的那几张）。
    if (!item.isTeaching &&
        CourseCard.networkEnabled &&
        CourseDetailService.instance.of(item.clazzId) == null) {
      CourseDetailService.instance.ensure(item);
    }
  }

  /// 点卡片 = 进课程详情页（入口按钮都搬过去了）。
  void _openCourse() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CourseHomePage(item: item),
    ));
  }

  // ==================== 构建 ====================

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        // 卡片本体 = 课程详情页（作业/考试/资料/章节/更多都搬进去了）；
        // 教师课没有班级，交给外部决定（一般是直接开网页）。
        onTap: widget.onTap ?? _openCourse,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _buildCover(context),
                  const SizedBox(width: 12),
                  Expanded(child: _buildTextBlock(context)),
                ],
              ),
              const SizedBox(height: 8),
              _buildBottomBar(context),
            ],
          ),
        ),
      ),
    );
  }

  // ==================== 左：封面 ====================

  Widget _buildCover(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final double side = CourseCard.coverSize;
    final Key key = ValueKey<String>('course_cover_${item.clazzId}');
    final Widget placeholder = Container(
      key: key,
      width: side,
      height: side,
      decoration: BoxDecoration(
        color: cs.primaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(Icons.menu_book, size: 30, color: cs.onPrimaryContainer),
    );
    if (item.coverUrl.isEmpty || !CourseCard.networkEnabled) {
      return ClipRRect(borderRadius: BorderRadius.circular(8), child: placeholder);
    }
    // 列表先用小图（star4/…/138_78c.jpg，约 2.5KB），失败再试原图，最后退图标。
    // 两者都走磁盘缓存：同一门课的封面只在第一次装/首次出现时下载一次。
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: CxImage(
        url: item.coverThumb,
        key: key,
        width: side,
        height: side,
        fit: BoxFit.cover,
        headers: CourseService.imageHeaders,
        fallback: item.coverUrl.isNotEmpty && item.coverUrl != item.coverThumb
            ? CxImage(
                url: item.coverUrl,
                width: side,
                height: side,
                fit: BoxFit.cover,
                headers: CourseService.imageHeaders,
                fallback: placeholder,
              )
            : placeholder,
      ),
    );
  }

  // ==================== 右：标题 / 班级 / 教师 ====================

  Widget _buildTextBlock(BuildContext context) {
    final String subtitle =
        item.className.isNotEmpty && item.className != item.courseName
            ? item.className
            : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          item.title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, height: 1.3),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (subtitle.isNotEmpty) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 14,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        const SizedBox(height: 8),
        _buildTeacherLine(context),
      ],
    );
  }

  /// 教师行：头像(24) + 「教师 · 学校」 + 状态章（对应导读卡片的信息行）。
  Widget _buildTeacherLine(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool hasLine = item.teacherLine.isNotEmpty;
    return Row(
      children: <Widget>[
        if (hasLine) ...<Widget>[
          _buildTeacherAvatar(context, 24),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              item.teacherLine,
              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 6),
        ] else
          const Spacer(),
        _buildStatusChip(cs),
      ],
    );
  }

  /// 教师头像：puid 来自班级详情接口，头像走 `photo.chaoxing.com`。
  Widget _buildTeacherAvatar(BuildContext context, double side) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Widget fallback = Container(
      width: side,
      height: side,
      decoration: BoxDecoration(color: cs.primaryContainer, shape: BoxShape.circle),
      child: Icon(Icons.person_outline, size: side * 0.55, color: cs.onPrimaryContainer),
    );
    if (!CourseCard.networkEnabled) return fallback;
    return ListenableBuilder(
      listenable: CourseDetailService.instance,
      builder: (BuildContext context, Widget? _) {
        final CourseClassDetail? d = CourseDetailService.instance.of(item.clazzId);
        if (d == null || !d.hasTeacher) return fallback;
        return ClipOval(
          child: CxImage(
            url: d.teacherAvatar,
            width: side,
            height: side,
            fit: BoxFit.cover,
            headers: CourseDetailService.imageHeaders,
            fallback: fallback,
          ),
        );
      },
    );
  }

  Widget _buildStatusChip(ColorScheme cs) {
    final Color color = item.isStart ? cs.primary : cs.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        item.isStart ? '进行中' : '已结束',
        style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600),
      ),
    );
  }

  // ==================== 底部栏：文件夹 + 统计 ====================

  Widget _buildBottomBar(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool hasFolder = item.folderName.isNotEmpty;
    final String date = item.beginDate.isEmpty ? '' : item.beginDate.split(' ').first;
    return Row(
      children: <Widget>[
        Expanded(
          child: hasFolder
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: cs.tertiary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      item.folderName,
                      style: TextStyle(fontSize: 11, color: cs.tertiary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        const SizedBox(width: 8),
        if (item.studentCount > 0)
          _statItem(Icons.people_outline, _formatCount(item.studentCount), cs),
        if (item.studentCount > 0 && date.isNotEmpty) const SizedBox(width: 10),
        if (date.isNotEmpty) _statItem(Icons.event_outlined, date, cs),
      ],
    );
  }

  Widget _statItem(IconData icon, String text, ColorScheme cs) {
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
}