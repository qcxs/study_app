import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';

import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/features/course/course_card.dart';

/// 课程瀑布流（导读式卡片网格）。
///
/// 断点 / 间距 / 单列退化规则：
///
/// * 列数：`>=900` → 3 列，`>=600` → 2 列，其余 1 列；
/// * 间距：多列 8，单列 0（单列用 `SliverList` + 每项 8/4 内边距）；
/// * 多列用 `SliverMasonryGrid.count`（真瀑布流：每列各自堆叠，高度不齐也不留空洞）。
///
/// 与参考实现的差异只有一处、且是业务需要：课程有「文件夹」（官方接口的分组），
/// 分组标题在瀑布流里没有位置，所以使用顶部可横滚的筛选胶囊（全部 / 各文件夹 + 数量），
/// 卡片底部栏再标一次所属文件夹——筛选与定位都不丢。
class CourseGrid extends StatefulWidget {
  const CourseGrid({
    super.key,
    required this.courses,
    required this.folders,
    this.teaching = const <CourseItem>[],
    this.onTeachingTap,
  });

  final List<CourseItem> courses;

  /// 出现过的文件夹名（接口顺序）。空列表 = 全是未分组课程，不显示筛选条。
  final List<String> folders;

  /// 「我教的课」（教师视角）。与学生课来自不同接口，卡片单独一段。
  final List<CourseItem> teaching;

  /// 教师课卡片点击（没有班级 id，交给调用方开网页）。
  final void Function(CourseItem item)? onTeachingTap;

  /// 列数（与参考一致：900 / 600 两个断点）。
  static int columnsFor(double width) {
    if (width >= 900) return 3;
    if (width >= 600) return 2;
    return 1;
  }

  /// 多列间距（与参考一致：窄屏 0，宽屏 8）。
  static double spacingFor(double width) => width >= 600 ? 8 : 0;

  @override
  State<CourseGrid> createState() => _CourseGridState();
}

class _CourseGridState extends State<CourseGrid> {
  /// 当前筛选的文件夹；空串 = 全部。
  String _folder = '';

  List<CourseItem> get _visible => _folder.isEmpty
      ? widget.courses
      : widget.courses.where((CourseItem c) => c.folderName == _folder).toList();

  int _countOf(String folder) => folder.isEmpty
      ? widget.courses.length
      : widget.courses.where((CourseItem c) => c.folderName == folder).length;

  @override
  void didUpdateWidget(CourseGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 刷新后该文件夹可能已经不存在（课程退课 / 换分组）→ 回到「全部」
    if (_folder.isNotEmpty && !widget.folders.contains(_folder)) {
      _folder = '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<CourseItem> items = _visible;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final int columns = CourseGrid.columnsFor(constraints.maxWidth);
        final double spacing = CourseGrid.spacingFor(constraints.maxWidth);
        return CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            if (widget.teaching.isNotEmpty) ...<Widget>[
              SliverToBoxAdapter(
                  child: _sectionTitle(context, '我教的课', widget.teaching.length)),
              if (columns <= 1)
                _buildListSliver(widget.teaching, teaching: true)
              else
                _buildGridSliver(widget.teaching, columns, spacing, teaching: true),
            ],
            if (widget.courses.isNotEmpty) ...<Widget>[
              if (widget.teaching.isNotEmpty)
                SliverToBoxAdapter(
                    child: _sectionTitle(context, '我学的课', widget.courses.length)),
              if (widget.folders.isNotEmpty)
                SliverToBoxAdapter(child: _buildFolderBar(context)),
              if (items.isEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: Text('这个文件夹里没有课程')),
                  ),
                )
              else if (columns <= 1)
                _buildListSliver(items)
              else
                _buildGridSliver(items, columns, spacing),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
          ],
        );
      },
    );
  }

  // ==================== 单列（= 参考实现的单列退化）====================

  Widget _buildListSliver(List<CourseItem> items, {bool teaching = false}) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (BuildContext context, int index) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: CourseCard(
              // 教师课 clazzId 恒为 0，用 courseId 作 key 才不会撞
              key: ValueKey<String>(
                  '${teaching ? 'teach' : 'course'}_${items[index].isTeaching ? items[index].courseId : items[index].clazzId}'),
              item: items[index],
              onTap: teaching ? () => widget.onTeachingTap?.call(items[index]) : null,
            ),
          ),
          childCount: items.length,
        ),
      ),
    );
  }

  // ==================== 多列瀑布流 ====================

  Widget _buildGridSliver(
    List<CourseItem> items,
    int columns,
    double spacing, {
    bool teaching = false,
  }) {
    return SliverPadding(
      padding: EdgeInsets.all(spacing),
      sliver: SliverMasonryGrid.count(
        crossAxisCount: columns,
        mainAxisSpacing: spacing,
        crossAxisSpacing: spacing,
        itemBuilder: (BuildContext context, int index) => CourseCard(
          key: ValueKey<String>(
              '${teaching ? 'teach' : 'course'}_${items[index].isTeaching ? items[index].courseId : items[index].clazzId}'),
          item: items[index],
          onTap: teaching ? () => widget.onTeachingTap?.call(items[index]) : null,
        ),
        childCount: items.length,
      ),
    );
  }

  /// 分段标题（「我教的课」/「我学的课」）。
  Widget _sectionTitle(BuildContext context, String title, int count) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: Row(
        children: <Widget>[
          Text(title,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(width: 6),
          Text('$count',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        ],
      ),
    );
  }

  // ==================== 文件夹筛选胶囊 ====================

  Widget _buildFolderBar(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final List<String> tabs = <String>['', ...widget.folders];
    return SizedBox(
      height: 42,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: tabs.map((String f) {
            final String label = f.isEmpty ? '全部' : f;
            final bool selected = _folder == f;
            return GestureDetector(
              onTap: () => setState(() => _folder = f),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: selected ? cs.onSurfaceVariant.withValues(alpha: 0.1) : null,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$label ${_countOf(f)}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

/// 加载骨架：与瀑布流同列数、同间距，卡片轮廓与 [CourseCard] 对齐
/// （信息行 / 标题 / 摘要 / 140 高封面 / 底部栏），避免数据回来时页面跳动。
class CourseGridSkeleton extends StatelessWidget {
  const CourseGridSkeleton({super.key, this.count = 6});

  final int count;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final int columns = CourseGrid.columnsFor(constraints.maxWidth);
        final double spacing = CourseGrid.spacingFor(constraints.maxWidth);
        Widget card(int index) => Padding(
              padding: EdgeInsets.symmetric(
                horizontal: spacing == 0 ? 8 : 0,
                vertical: spacing == 0 ? 4 : 0,
              ),
              child: _SkeletonCard(colorScheme: cs),
            );
        return CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            if (columns <= 1)
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (BuildContext context, int index) => card(index),
                  childCount: count,
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.all(spacing),
                sliver: SliverMasonryGrid.count(
                  crossAxisCount: columns,
                  mainAxisSpacing: spacing,
                  crossAxisSpacing: spacing,
                  itemBuilder: (BuildContext context, int index) => card(index),
                  childCount: count,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard({required this.colorScheme});

  final ColorScheme colorScheme;

  Widget _box(double w, double h, double r) => Container(
        width: w == double.infinity ? null : w,
        height: h,
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(r),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                _box(36, 36, 18),
                const SizedBox(width: 8),
                _box(80, 12, 4),
                const Spacer(),
                _box(46, 12, 4),
              ],
            ),
            const SizedBox(height: 10),
            _box(double.infinity, 16, 4),
            const SizedBox(height: 4),
            _box(double.infinity, 12, 4),
            const SizedBox(height: 8),
            _box(double.infinity, 140, 6),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                _box(52, 12, 4),
                const Spacer(),
                _box(40, 12, 4),
                const SizedBox(width: 10),
                _box(60, 12, 4),
              ],
            ),
          ],
        ),
      ),
    );
  }
}