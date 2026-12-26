import 'package:flutter/material.dart';

import 'package:study_app/app/open_page.dart';
import 'package:study_app/core/api/course_api.dart';
import 'package:study_app/core/api/course_tasks.dart';
import 'package:study_app/core/auth/account.dart';
import 'package:study_app/core/settings/course_task_reads.dart';
import 'package:study_app/core/ui/async_view.dart';
import 'package:study_app/core/ui/cx_image.dart';

/// 任务取数函数签名（页面可注入，测试不联网）。
typedef TasksFetch = Future<CourseTaskList> Function(CourseIdentity item);

/// 点开一条任务的方式（测试可注入；默认走 [openApkPage]）。
typedef TaskOpen = Future<void> Function(BuildContext context, CourseTask task);

Future<void> _defaultTaskOpen(BuildContext context, CourseTask task) =>
    openApkPage(context, title: task.nameOne, url: task.url);

/// 课程「任务」页（原生列表）。
///
/// 数据：`mobilelearn.chaoxing.com/ppt/activeAPI/taskactivelist`
/// （见 `core/api/course_tasks.dart`）。对应官方客户端课程页「任务」Tab 里
/// **按服务器返回动态生成的那部分**：签到、分组任务、课堂活动等；
/// 顶部固定的「讨论 / 作业·考试」不在这条接口里，本 App 仍用首页的固定入口。
///
/// 每条任务点开后直接用服务端给的 `url`（签到 `newsign/preSign`、分组任务
/// `widget/renwu/attendRenwu` 等，参数已由服务端拼全）进现有网页壳，
/// 签到继续走已内置的页面桥（定位 / 拍照 / 扫码）。
///
/// 点击行为对齐官方 6.2.3 `StudentMissionFragment.V8` + `x8` + `H8`：
///   1. 500ms 防重复（这里用 `_opening` 互斥）；
///   2. 未读任务先写本地已读（官方 `H8` → `TaskRedCountDatabase`，**不调服务端**），红点立刻消失；
///   3. 用「客户端工具开启的 WebView」打开服务端 `url`（`useClientTool=1` ↔ 本 App 的网页壳 + 页面桥）；
///   4. 从活动页返回后重新拉一次列表，签到 / 分组任务的状态能及时刷新。
class CourseTasksPage extends StatefulWidget {
  const CourseTasksPage({
    super.key,
    required this.item,
    this.fetch,
    this.open,
    this.reads,
    this.embedded = false,
  });

  final CourseItem item;

  /// 测试注入；为空时走 [CourseTaskService.fetch]。
  final TasksFetch? fetch;

  /// 测试注入；为空时用 [openApkPage] 打开任务地址。
  final TaskOpen? open;

  /// 本地已读记录（测试可注入内存实现）；为空时按当前账号 + 课程 + 班级创建。
  final CourseTaskReads? reads;

  /// 嵌入课程页 Tab 时为 true：不画自己的 Scaffold / AppBar，只留可刷新的任务列表。
  final bool embedded;

  @override
  State<CourseTasksPage> createState() => _CourseTasksPageState();
}

class _CourseTasksPageState extends State<CourseTasksPage> {
  CourseTaskList _data = CourseTaskList.empty;
  bool _loading = true;
  late final CourseTaskReads _reads;
  Set<String> _readIds = <String>{};

  /// 正在打开任务（官方 500ms 防重复点击的等价实现）。
  bool _opening = false;

  /// 请求序号：刷新时旧请求回来直接丢弃。
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _reads = widget.reads ??
        CourseTaskReads(
          scope: '${Account.instance.uid}:${widget.item.courseId}:${widget.item.clazzId}',
        );
    _readIds = _reads.load();
    _reload();
  }

  Future<void> _reload({bool force = false}) async {
    final int seq = ++_seq;
    setState(() => _loading = true);
    final CourseTaskList r = widget.fetch != null
        ? await widget.fetch!(widget.item)
        : await CourseTaskService.fetch(widget.item, force: force);
    if (!mounted || seq != _seq) return;
    setState(() {
      _data = r;
      _loading = false;
      _readIds = _reads.load();
    });
  }

  Future<void> _openTask(CourseTask t) async {
    if (_opening) return;
    _opening = true;
    final TaskOpen open = widget.open ?? _defaultTaskOpen;
    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    bool opened = false;

    try {
      // 点开即已读：官方 V8 在分发前先 H8 写本地 TaskRedCount(read=1)。
      if (t.isUnreadAt(nowMs: nowMs, localRead: _readIds.contains(t.id)) &&
          t.id.isNotEmpty) {
        await _reads.markRead(t.id);
        if (!mounted) return;
        setState(() => _readIds = _reads.load());
      }

      if (!t.hasOpenUrl) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('这个任务暂时没有可打开的入口')),
        );
        return;
      }

      opened = true;
      await open(context, t);
    } finally {
      if (mounted) {
        _opening = false;
        if (opened) {
          // 官方重新进入任务 Tab 时会 G8(true) 刷新；这里从活动页返回就刷新，
          // 签到完成 / 分组任务提交后状态与图标能及时更新。
          _reload(force: true);
        }
      }
    }
  }

  Widget _buildRefreshable(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () => _reload(force: true),
      child: _buildContentAt(context, DateTime.now().millisecondsSinceEpoch),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _buildRefreshable(context);
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('任务'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(22),
          child: Padding(
            padding: const EdgeInsets.only(left: 16, right: 16, bottom: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                widget.item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ),
          ),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新任务',
            onPressed: _loading ? null : () => _reload(force: true),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _buildRefreshable(context),
    );
  }

  Widget _buildContentAt(BuildContext context, int nowMs) {
    final bool firstLoading = _loading && _data.tasks.isEmpty;
    final String? error =
        (!_loading && _data.tasks.isEmpty) ? _data.error : null;
    return AsyncView(
      loading: firstLoading,
      error: error,
      isEmpty: !_loading && error == null && _data.tasks.isEmpty,
      onRetry: () => _reload(force: true),
      errorTitle: '任务没拉下来',
      emptyTitle: '这门课暂时没有任务',
      emptyText: '老师发布签到、分组任务等活动后会显示在这里。',
      builder: (BuildContext context) => ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _data.tasks.length + 2,
        itemBuilder: (BuildContext context, int index) {
          if (index == 0) return _buildHeader(context, nowMs);
          if (index == _data.tasks.length + 1) return _buildFooter(context);
          return _buildItem(context, _data.tasks[index - 1], nowMs);
        },
      ),
    );
  }

  int _unreadCount(int nowMs) => _data.tasks
      .where((CourseTask t) =>
          t.isUnreadAt(nowMs: nowMs, localRead: _readIds.contains(t.id)))
      .length;

  Widget _buildHeader(BuildContext context, int nowMs) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final int total =
        _data.total > _data.tasks.length ? _data.total : _data.tasks.length;
    final int unread = _unreadCount(nowMs);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: <Widget>[
          Icon(Icons.task_alt_outlined, size: 15, color: cs.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              unread > 0 ? '共 $total 项任务 · $unread 条未读' : '共 $total 项任务',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ),
          if (_loading)
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ],
      ),
    );
  }

  Widget _buildFooter(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    if (_data.tasks.isEmpty) return const SizedBox(height: 12);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
      child: Text(
        '签到、分组任务等由老师发布，这里按服务端返回的顺序显示',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 11.5, color: cs.outline),
      ),
    );
  }

  Widget _buildItem(BuildContext context, CourseTask t, int nowMs) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String title = t.nameOne.isEmpty ? '未命名任务' : t.nameOne;
    final bool hasSub = t.nameTwo.isNotEmpty || t.nameFour.isNotEmpty;
    final bool unread =
        t.isUnreadAt(nowMs: nowMs, localRead: _readIds.contains(t.id));
    return ListTile(
      key: ValueKey<String>('task:${t.id}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: SizedBox(width: 44, height: 44, child: _buildIcon(context, t)),
      title: Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500),
      ),
      subtitle: !hasSub
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (t.nameTwo.isNotEmpty)
                    Text(
                      t.nameTwo,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  if (t.nameFour.isNotEmpty)
                    Text(
                      t.nameFour,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (unread)
            Tooltip(
              message: '有新动态',
              child: Container(
                key: ValueKey<String>('task-unread:${t.id}'),
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: cs.error,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right,
              size: 18, color: cs.onSurfaceVariant.withValues(alpha: 0.65)),
        ],
      ),
      onTap: () => _openTask(t),
    );
  }

  Widget _buildIcon(BuildContext context, CourseTask t) {
    final Widget badge = _TaskBadge(task: t);
    final String pic = t.picUrl.trim();
    final String lower = pic.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      // 官方图标（图里带「签到」「分组任务」等字样）；加载失败时回退到本地徽标。
      return CxImage(
        url: pic,
        width: 44,
        height: 44,
        fit: BoxFit.contain,
        fallback: badge,
      );
    }
    return badge;
  }
}

/// 本地兜底徽标：官方图标拿不到时按类型 / 状态画一个同风格的色块。
class _TaskBadge extends StatelessWidget {
  const _TaskBadge({required this.task});

  final CourseTask task;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Color bg;
    if (task.isSignIn) {
      bg = task.isEnded ? const Color(0xFFB3BCC6) : const Color(0xFF1FB6A6);
    } else if (task.isGroupTask) {
      bg = task.isEnded ? const Color(0xFF8FA6BE) : const Color(0xFF2F9BF0);
    } else {
      bg = cs.primary;
    }
    return Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        task.badgeText,
        textAlign: TextAlign.center,
        maxLines: 2,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          height: 1.1,
        ),
      ),
    );
  }
}
